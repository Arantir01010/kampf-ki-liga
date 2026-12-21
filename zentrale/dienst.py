"""Auftragsdienst und Steuerung des verteilten Trainings (Prototyp, ein Rechner).

    python zentrale/dienst.py --lauf <ordner mit lauf.json> [--port 8765] [--adresse 127.0.0.1]

Der Dienst hält eine SQLite-Datenbank mit Paketen und vergibt sie über HTTP an Arbeiter (`arbeiter.py`):

    GET  /auftrag?arbeiter=<name>      nächstes Paket (JSON) oder 204; {"ende": true}, wenn der Lauf fertig ist
    GET  /netz/<hash>                  ein Kampfnetz (kampfnetz.json), über seinen Hash
    POST /ergebnis/<id>?arbeiter=<name> Ergebnis eines Pakets (JSON; Suchzüge als npz in Base64)
    GET  /stand                        Lage des Laufs als JSON (zum Nachsehen)

Jedes Paket hat eine Frist. Meldet sich der Arbeiter bis dahin nicht, wird es neu vergeben. Ein Ergebnis zählt, solange
das Paket noch nicht fertig ist – gleich, wer es liefert.

Die Steuerung (ein Faden im selben Prozess) fährt je Linie Runden: Suchpakete auf frisch gewürfelten Armeen →
Lerner-Schritt (zentrale/lerner.py, NVIDIA-Karte wenn vorhanden) → Vorliga des neuen Netzes gegen den Champion und gegen
`wert` auf zurückgehaltenen Armeen → das Netz wird das beste der Linie nur, wenn es in der Vorliga besser ist. Ein
kleiner Anteil der Suchpakete wird doppelt vergeben und verglichen (Doppelprüfung). Zur festen Endzeit folgt die
Abschlussmessung, der Bericht und die ZIP-Datei. Der ganze Zustand liegt in der Datenbank und in Dateien: nach einem
Absturz setzt ein Neustart fort.

Gegen Trainings-Plateaus (docs/helden/recherche.md), alles abschaltbar, Vorgabe = altes Verhalten:
- `lernen.ziel: "weich"` je Linie (zentrale/lerner.py, mit `beta`, `lam`),
- `gegner: {"art": "pfsp", …}` je Linie: die Suchkämpfe gehen gegen einen Gegnermix aus Regeln und alten Ständen der
  Linie, gewichtet nach Niederlagenquote (PFSP, training/kampfenv/pfsp.py); die Gegenprobe gegen `wert` bleibt,
- `pbt: {…}` im Lauf: alle n Runden übernimmt die schwächste Linie das beste bestätigte Netz und variiert Lernrate,
  KL, k und m um einen Faktor (Population Based Training).
"""
from __future__ import annotations

import argparse
import base64
import copy
import ctypes
import hashlib
import io
import json
import math
import os
import shutil
import sqlite3
import subprocess
import sys
import threading
import time
import traceback
import zipfile
from datetime import datetime, timedelta
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

import numpy as np

HIER = Path(__file__).resolve().parent
WURZEL = HIER.parent
sys.path.insert(0, str(WURZEL / "training"))
sys.path.insert(0, str(WURZEL / "liga"))
sys.path.insert(0, str(HIER))

SAMMEL_SEED_AB = 3_000_000          # fern von Sammeln (200 000 ff.), Abnahme (1001 ff.), Validierung (5001 ff.)
VORLIGA_KEIM = 20_261_220
VORLIGA_SEED_AB = 7_000_000
Z95 = 1.959964
KAND_MAX = 6                         # wie zentrale/suche.py: k ≤ 5 plus Vorschlag der Heuristik
PBT_VORGABE = {"alle_runden": 3, "faktoren": [0.8, 1.2], "variieren": ["lernen.lernrate", "lernen.kl", "k", "m"],
               "mindest_abstand": 0.02, "nur_bestaetigt": True, "keim": 0, "k_grenzen": [1, KAND_MAX - 1],
               "m_grenzen": [1, 16]}
PFSP_VORGABE = {"regeln": ["wert", "gierig"], "alte_staende": 4, "champion": True, "exponent": 2.0, "mindest": 0.05,
                "fenster": 200}


def jetzt() -> float:
    return time.time()


def zeit(t: float) -> str:
    return datetime.fromtimestamp(t).strftime("%d.%m.%Y %H:%M")


def zahl(v) -> str:
    """Kurz fürs Protokoll: Kommazahlen mit drei gültigen Stellen (Lernrate 0.000287 statt 0.00028665446399999995)."""
    return f"{v:.3g}" if isinstance(v, float) else str(v)


def protokoll(lauf: Path, text: str) -> None:
    zeile = f"{datetime.now().strftime('%Y-%m-%d %H:%M:%S')} {text}"
    print(zeile, flush=True)
    with open(lauf / "steuerung.log", "a", encoding="utf-8") as f:
        f.write(zeile + "\n")


def wach_halten() -> None:
    """Windows: System bleibt wach, solange dieser Faden lebt (ES_CONTINUOUS | ES_SYSTEM_REQUIRED)."""
    if os.name == "nt":
        ctypes.windll.kernel32.SetThreadExecutionState(0x80000000 | 0x00000001)


# ---------------------------------------------------------------- Datenbank
class Lager:
    def __init__(self, pfad: Path):
        self.db = sqlite3.connect(str(pfad), check_same_thread=False, isolation_level=None, timeout=30)
        self.sperre = threading.RLock()
        self.db.execute("PRAGMA journal_mode=WAL")
        self.db.executescript("""
        CREATE TABLE IF NOT EXISTS pakete (
            id INTEGER PRIMARY KEY, typ TEXT, linie TEXT, runde INTEGER, zweck TEXT, netz TEXT, daten TEXT,
            prio INTEGER DEFAULT 0, zustand TEXT DEFAULT 'offen', arbeiter TEXT, frist REAL, versuche INTEGER DEFAULT 0,
            ergebnis TEXT, datei TEXT, doppel_von INTEGER, erstellt REAL, fertig_zeit REAL);
        CREATE INDEX IF NOT EXISTS ix_zustand ON pakete(zustand, prio, id);
        CREATE INDEX IF NOT EXISTS ix_runde ON pakete(linie, runde, zweck);
        CREATE TABLE IF NOT EXISTS zustand (schluessel TEXT PRIMARY KEY, wert TEXT);
        CREATE TABLE IF NOT EXISTS arbeiter (name TEXT PRIMARY KEY, zuletzt REAL, pakete INTEGER DEFAULT 0, schritte INTEGER DEFAULT 0);
        """)
        spalten = {r[1] for r in self.db.execute("PRAGMA table_info(pakete)")}
        if "vergeben_um" not in spalten:                    # ältere Datenbanken (Lauf 2) weiterlesen
            self.db.execute("ALTER TABLE pakete ADD COLUMN vergeben_um REAL")

    def lesen(self, schluessel: str, vorgabe=None):
        with self.sperre:
            r = self.db.execute("SELECT wert FROM zustand WHERE schluessel=?", (schluessel,)).fetchone()
        return json.loads(r[0]) if r else vorgabe

    def schreiben(self, schluessel: str, wert) -> None:
        with self.sperre:
            self.db.execute("INSERT OR REPLACE INTO zustand VALUES (?, ?)", (schluessel, json.dumps(wert, ensure_ascii=False)))

    def anlegen(self, typ: str, linie: str, runde: int, zweck: str, netz: str, daten: dict, prio: int = 0,
                doppel_von: int | None = None) -> int:
        with self.sperre:
            c = self.db.execute("INSERT INTO pakete (typ, linie, runde, zweck, netz, daten, prio, doppel_von, erstellt) "
                                "VALUES (?,?,?,?,?,?,?,?,?)", (typ, linie, runde, zweck, netz, json.dumps(daten), prio,
                                                                doppel_von, jetzt()))
            return int(c.lastrowid)

    def vergeben(self, arbeiter: str, frist: dict) -> dict | None:
        with self.sperre:
            self.db.execute("INSERT OR IGNORE INTO arbeiter (name, zuletzt) VALUES (?, ?)", (arbeiter, jetzt()))
            self.db.execute("UPDATE arbeiter SET zuletzt=? WHERE name=?", (jetzt(), arbeiter))
            r = self.db.execute("SELECT id, typ, netz, daten, linie, runde, zweck FROM pakete WHERE zustand='offen' "
                                "ORDER BY prio DESC, id LIMIT 1").fetchone()
            if r is None:
                return None
            versuche = self.db.execute("SELECT versuche FROM pakete WHERE id=?", (r[0],)).fetchone()[0]
            dauer = self.frist_fuer(r[1], r[4], float(frist.get(r[1], 1800)), r[3]) * (1 + int(versuche))
            self.db.execute("UPDATE pakete SET zustand='vergeben', arbeiter=?, frist=?, vergeben_um=?, versuche=versuche+1 "
                            "WHERE id=?", (arbeiter, jetzt() + dauer, jetzt(), r[0]))
            return {"id": r[0], "typ": r[1], "netz": r[2], "daten": json.loads(r[3]), "linie": r[4], "runde": r[5], "zweck": r[6]}

    @staticmethod
    def aufwand(typ: str, daten: str | dict | None) -> float:
        """Grobe Rechenmenge eines Pakets: Suchen ∝ Kämpfe · k · m, Messen ∝ Paare · Seeds; unbekannt = 1."""
        try:
            d = json.loads(daten) if isinstance(daten, str) else daten
            if typ == "suchen":
                return float(max(1, len(d["kaempfe"])) * max(1, int(d["k"])) * max(1, int(d["m"])))
            if typ == "messen":
                return float(max(1, len(d["paare"])) * max(1, len(d["seeds"])))
        except (TypeError, KeyError, ValueError):
            pass
        return 1.0

    def frist_fuer(self, typ: str, linie: str, vorgabe: float, daten: str | dict | None = None) -> float:
        """Frist aus der gemessenen Dauer: das Vierfache des Medians der letzten 30 fertigen Pakete derselben Art und
        Linie, mindestens 10 min, höchstens 4 h; ohne genug Messungen die Vorgabe aus lauf.json. Ein neu vergebenes
        Paket bekommt je früherem Versuch eine Frist mehr (Lauf 2: ein langes Paket wurde doppelt gerechnet).

        Mit `daten` (dem Paket) zählt die Dauer je Aufwandseinheit (`aufwand`), mal dem Aufwand dieses Pakets: PBT ändert
        k und m einer Linie (bis zum Vierfachen der Rechnung, wenn sie das Netz einer Linie mit größerer Suche übernimmt);
        ohne diese Umrechnung liefen die ersten Pakete danach in die Frist und würden doppelt gerechnet."""
        rows = self.db.execute("SELECT fertig_zeit - vergeben_um, daten FROM pakete WHERE typ=? AND linie=? AND "
                               "zustand='fertig' AND vergeben_um IS NOT NULL ORDER BY id DESC LIMIT 30", (typ, linie)).fetchall()
        if len(rows) < 5:
            return vorgabe
        if daten is None:
            median = float(np.median([x[0] for x in rows]))
        else:
            median = float(np.median([x[0] / self.aufwand(typ, x[1]) for x in rows])) * self.aufwand(typ, daten)
        return float(min(4 * 3600.0, max(600.0, 4.0 * median)))

    def abgelaufen_zuruecklegen(self) -> int:
        with self.sperre:
            return self.db.execute("UPDATE pakete SET zustand='offen', arbeiter=NULL WHERE zustand='vergeben' AND frist<?",
                                   (jetzt(),)).rowcount

    def fertig_melden(self, pid: int, arbeiter: str, ergebnis: dict, datei: str | None, schritte: int) -> bool:
        with self.sperre:
            r = self.db.execute("SELECT zustand FROM pakete WHERE id=?", (pid,)).fetchone()
            if r is None or r[0] in ("fertig", "verworfen"):
                return False
            self.db.execute("UPDATE pakete SET zustand='fertig', arbeiter=?, ergebnis=?, datei=?, fertig_zeit=? WHERE id=?",
                            (arbeiter, json.dumps(ergebnis), datei, jetzt(), pid))
            self.db.execute("UPDATE arbeiter SET pakete=pakete+1, schritte=schritte+?, zuletzt=? WHERE name=?",
                            (int(schritte), jetzt(), arbeiter))
            return True

    def pakete(self, linie: str, runde: int, zweck: str) -> list[dict]:
        with self.sperre:
            rows = self.db.execute("SELECT id, zustand, ergebnis, datei, doppel_von, daten FROM pakete "
                                   "WHERE linie=? AND runde=? AND zweck=? ORDER BY id", (linie, runde, zweck)).fetchall()
        return [{"id": r[0], "zustand": r[1], "ergebnis": json.loads(r[2]) if r[2] else None, "datei": r[3],
                 "doppel_von": r[4], "daten": json.loads(r[5])} for r in rows]

    def verwerfen_offene(self) -> int:
        with self.sperre:
            return self.db.execute("UPDATE pakete SET zustand='verworfen' WHERE zustand IN ('offen','vergeben')").rowcount

    def zaehlen(self) -> dict:
        with self.sperre:
            z = dict(self.db.execute("SELECT zustand, COUNT(*) FROM pakete GROUP BY zustand").fetchall())
            arb = self.db.execute("SELECT name, zuletzt, pakete, schritte FROM arbeiter ORDER BY name").fetchall()
        return {"pakete": z, "arbeiter": [{"name": a[0], "zuletzt": zeit(a[1]) if a[1] else "", "pakete": a[2],
                                           "schritte": a[3]} for a in arb]}


# ---------------------------------------------------------------- Statistik
def auswerten(kaempfe: list[dict]) -> dict:
    """Wie liga.auswerten: Einheit ist die Doppelpartie (Paar, Seed, beide Seiten) – gepaart, Standardfehler daraus."""
    doppel: dict[tuple, list[float]] = {}
    for k in kaempfe:
        doppel.setdefault((k["paar"], k["seed"]), []).append(k["punkte"])
    werte = np.array([np.mean(v) for v in doppel.values()], np.float64)
    n = len(werte)
    s = float(werte.mean()) if n else 0.5
    se = float(werte.std(ddof=1) / math.sqrt(n)) if n > 1 else 0.5

    def elo(x):
        x = min(max(x, 1e-4), 1 - 1e-4)
        return 400.0 * math.log10(x / (1.0 - x))
    return {"kaempfe": len(kaempfe), "doppelpartien": n, "punktquote": round(s, 4), "se": round(se, 4),
            "elo": round(elo(s), 1), "elo_unten": round(elo(s - Z95 * se), 1), "elo_oben": round(elo(s + Z95 * se), 1)}


def gepaart(a: list[dict], b: list[dict]) -> dict:
    """Unterschied zweier Netze auf denselben Kämpfen (gleiche Paare, Seeds, Seiten): Mittel und Standardfehler."""
    ka = {(k["paar"], k["seed"], k["seite"]): k["punkte"] for k in a}
    kb = {(k["paar"], k["seed"], k["seite"]): k["punkte"] for k in b}
    gem = sorted(set(ka) & set(kb))
    d = np.array([ka[x] - kb[x] for x in gem], np.float64)
    if len(d) < 2:
        return {"n": len(d), "diff": 0.0, "se": 1.0}
    return {"n": len(d), "diff": round(float(d.mean()), 4), "se": round(float(d.std(ddof=1) / math.sqrt(len(d))), 4)}


# ---------------------------------------------------------------- Steuerung
class Steuerung:
    def __init__(self, lauf: Path, lager: Lager, plan: dict):
        self.lauf, self.lager, self.plan = lauf, lager, plan
        self.netze: dict[str, Path] = {}
        self.champion = self.netz_merken(WURZEL / plan.get("start_netz", "kern/data/kampfnetz.json"))
        (lauf / "netze").mkdir(exist_ok=True)
        (lauf / "suche").mkdir(exist_ok=True)
        start = lager.lesen("start")
        if start is None:
            start = jetzt()
            lager.schreiben("start", start)
        self.start = float(start)
        self.ende = self.start + float(plan["stunden"]) * 3600.0
        self.abschluss_ab = self.ende - float(plan.get("abschluss_min", 90)) * 60.0
        from kampfenv.armeen import Armeewuerfel
        self.wuerfel = Armeewuerfel(**plan.get("armeen", {}))
        rng = np.random.default_rng(VORLIGA_KEIM)
        vl = plan["vorliga"]
        self.vorliga_paare = [{"name": f"vorliga {i + 1:03d}", **self.wuerfel(rng)} for i in range(int(vl["paare"]))]
        self.vorliga_seeds = [VORLIGA_SEED_AB + i for i in range(int(vl["seeds"]))]
        self.halt = threading.Event()

    def netz_merken(self, pfad: Path) -> str:
        h = hashlib.sha256(Path(pfad).read_bytes()).hexdigest()[:16]
        self.netze[h] = Path(pfad)
        return h

    def netz_pfad(self, h: str) -> Path | None:
        if h in self.netze:
            return self.netze[h]
        for p in list((self.lauf / "netze").glob("*.json")) + [WURZEL / "kern" / "data" / "kampfnetz.json"]:
            if hashlib.sha256(p.read_bytes()).hexdigest()[:16] == h:
                self.netze[h] = p
                return p
        return None

    # ---------------- Pakete anlegen
    def keim(self, *teile) -> int:
        return int(hashlib.sha256(":".join(str(t) for t in (self.plan["name"], *teile)).encode()).hexdigest()[:8], 16)

    def suchen_anlegen(self, name: str, linie: dict, runde: int, netz_hash: str, kaempfe_n: int,
                       gegner: tuple[list[str], list[float]] | None = None) -> None:
        """Frisch gewürfelte Armeen je Runde (Keim aus Linie und Runde – fortsetzbar und wiederholbar). Mit `gegner`
        (Pool, Gewichte) bekommt jeder Kampf einen Gegner aus dem Pool, gezogen mit eigenem Keim – die Armeen bleiben
        dieselben wie ohne Gegnermix."""
        keim = self.keim(name, runde)
        rng = np.random.default_rng(keim)
        je = int(linie["kaempfe_je_paket"])
        basis = SAMMEL_SEED_AB + (ord(name[0]) - 65) * 1_000_000 + runde * 10_000
        kaempfe = [{"paar": self.wuerfel(rng), "seite": int(rng.integers(2)), "seed": basis + i} for i in range(kaempfe_n)]
        if gegner:
            pool, w = gegner
            w = np.asarray(w, np.float64)
            g_rng = np.random.default_rng(self.keim(name, runde, "gegner"))
            for f in kaempfe:
                f["gegner"] = pool[int(g_rng.choice(len(pool), p=w / w.sum()))]
        doppel_rng = np.random.default_rng(keim + 1)
        for i in range(0, kaempfe_n, je):
            daten = {"k": linie["k"], "m": linie["m"], "anteil": linie["anteil"], "heuristik": linie.get("heuristik", ""),
                     "keim": keim + i, "kaempfe": kaempfe[i:i + je]}
            pid = self.lager.anlegen("suchen", name, runde, "suchen", netz_hash, daten, prio=0)
            if doppel_rng.random() < float(self.plan.get("doppel_anteil", 0.0)):
                # gleiche Priorität wie das Original – sonst käme die Doppelprüfung bei voller Schlange nie dran
                self.lager.anlegen("suchen", name, runde, "suchen", netz_hash, daten, prio=0, doppel_von=pid)

    def messen_anlegen(self, linie: str, runde: int, zweck: str, netz_hash: str, gegner: str, paare: list[dict],
                       seeds: list[int], je: int, prio: int = 5) -> None:
        for i in range(0, len(paare), je):
            self.lager.anlegen("messen", linie, runde, zweck, netz_hash,
                               {"gegner": gegner, "paare": paare[i:i + je], "seeds": seeds}, prio=prio)

    @staticmethod
    def fertig(pakete: list[dict]) -> bool:
        haupt = [p for p in pakete if p["doppel_von"] is None]
        return bool(haupt) and all(p["zustand"] == "fertig" for p in haupt)

    @staticmethod
    def kaempfe(pakete: list[dict]) -> list[dict]:
        return [k for p in pakete if p["doppel_von"] is None and p["ergebnis"] for k in p["ergebnis"]["kaempfe"]]

    def menge(self, name: str, runde: int, art: str) -> tuple[list[dict], list[int]]:
        """Eine frische, zurückgehaltene Menge je Linie, Runde und Art (auswahl / bestaetigung): eigener Keim, eigene
        Seeds – keine Runde wird zweimal auf denselben Armeen ausgesucht (Lauf 2: Auswahlfehler)."""
        vl = self.plan["vorliga"]
        rng = np.random.default_rng(self.keim(name, runde, art))
        paare = [{"name": f"{art} {name}{runde} {i + 1:03d}", **self.wuerfel(rng)} for i in range(int(vl["paare"]))]
        seeds = [int(x) for x in rng.integers(VORLIGA_SEED_AB, VORLIGA_SEED_AB + 1_000_000, int(vl["seeds"]))]
        return paare, seeds

    def champion_pfad(self) -> Path:
        return self.netze[self.champion]

    # ---------------- Einstellungen, Gegnermix (PFSP), Population Based Training
    def einst_wirksam(self, einst: dict, z: dict | None) -> dict:
        """Die Einstellungen der Linie aus lauf.json, darüber die von PBT gesetzten Werte (`z["pbt_einst"]`:
        k, m, lernen.lernrate, lernen.kl). `weiter_von`/`suche_mit` gelten je Linie, sonst aus dem Lauf."""
        e = copy.deepcopy(einst)
        for k in ("weiter_von", "suche_mit"):
            e.setdefault(k, self.plan.get(k, "letztes"))
        for k, v in ((z or {}).get("pbt_einst") or {}).items():
            if isinstance(v, dict):
                e.setdefault(k, {}).update(v)
            else:
                e[k] = v
        return e

    def netz_name(self, h: str) -> str:
        if h == self.champion:
            return "Champion"
        p = self.netz_pfad(h)
        return p.stem if p is not None else h[:8]

    def gegner_name(self, g: str) -> str:
        return self.netz_name(g.split(":", 1)[1]) if g.startswith("netzhash:") else g

    def pfsp_pool(self, einst: dict, z: dict, such_netz: str) -> list[str]:
        """Gegner der Suche: die Regeln, der Champion und die letzten `alte_staende` Stände der Linie (ohne das Netz,
        das selbst sucht) – als "netzhash:<h>", den der Arbeiter über /netz/<h> holt."""
        cfg = {**PFSP_VORGABE, **einst["gegner"]}
        pool = [str(r) for r in cfg["regeln"]]
        netze = ([self.champion] if cfg.get("champion", True) else []) + [h for h in z.get("staende", [])]
        alt = [h for h in dict.fromkeys(reversed(netze)) if h != such_netz]
        champ = [h for h in alt if h == self.champion]
        stand = [h for h in alt if h != self.champion][: int(cfg["alte_staende"])]
        return pool + ["netzhash:" + h for h in champ + list(reversed(stand))]

    def pfsp_gewichte(self, einst: dict, z: dict, pool: list[str]) -> list[float]:
        from kampfenv.pfsp import PfspStand
        cfg = {**PFSP_VORGABE, **einst["gegner"]}
        stand = PfspStand.aus_optionen(pool, {k: cfg[k] for k in ("exponent", "mindest", "fenster")})
        stand.laden({"ergebnisse": z.get("pfsp", {})})
        return stand.gewichte()

    def pfsp_eintragen(self, einst: dict, z: dict, je_gegner: dict) -> None:
        """Siege je Gegner aus den Suchpaketen einer Runde ins Fenster der Linie (letzte `fenster` Kämpfe je Gegner)."""
        fenster = int({**PFSP_VORGABE, **einst["gegner"]}["fenster"])
        erg = z.setdefault("pfsp", {})
        for g, (n, siege) in je_gegner.items():
            n, siege = int(n), int(round(float(siege)))
            erg[g] = (erg.get(g, []) + [1] * siege + [0] * (n - siege))[-fenster:]

    @staticmethod
    def staerke(z: dict | None):
        return None if not z else z.get("staerke")

    def pbt_pruefen(self, name: str, z: dict) -> dict | None:
        """Population Based Training (Jaderberg u. a. 2017), asynchron: Eine Linie, die gerade ihre `alle_runden`-te
        Runde beendet hat und die schwächste ist (Stärke = Punktquote ihres besten Netzes gegen wert in der letzten
        Messung), übernimmt das beste Netz der stärksten Linie (nur bestätigte Netze, wenn `nur_bestaetigt`), wenn der
        Abstand mindestens `mindest_abstand` ist. Dazu deren Lernrate, KL, k und m, je mit einem Faktor aus `faktoren`
        variiert (Würfel aus Lauf, `keim`, Linie und Runde – wiederholbar). Rückgabe: der Protokolleintrag oder None."""
        cfg = {**PBT_VORGABE, **(self.plan.get("pbt") or {})}
        alle = int(cfg["alle_runden"])
        if alle <= 0 or int(z["runde"]) % alle != 0:
            return None
        zustaende = {n: (z if n == name else self.lager.lesen(f"linie:{n}")) for n in self.plan["linien"]}
        st = {n: self.staerke(zz) for n, zz in zustaende.items() if self.staerke(zz) is not None}
        if name not in st or len(st) < 2:
            return None
        schwaechste = min(st, key=lambda n: (st[n], n))
        if schwaechste != name:
            return None
        spender = [n for n in st if n != name and (not cfg["nur_bestaetigt"] or zustaende[n].get("bestes_bestaetigt")
                                                    or int(zustaende[n].get("bestes_runde", -1)) >= 0)]
        if not spender:
            protokoll(self.lauf, f"Linie {name}: PBT – schwächste Linie, aber keine andere hat ein bestätigtes Netz")
            return None
        von = max(spender, key=lambda n: (st[n], n))
        if st[von] - st[name] < float(cfg["mindest_abstand"]):
            protokoll(self.lauf, f"Linie {name}: PBT – schwächste Linie ({100 * st[name]:.1f} % gegen wert), Linie {von} "
                                 f"nur {100 * (st[von] - st[name]):+.1f} Punkte besser – kein Wechsel")
            return None
        zv = zustaende[von]
        vorher = self.einst_wirksam(self.plan["linien"][name], z)
        basis = self.einst_wirksam(self.plan["linien"][von], zv)
        rng = np.random.default_rng(self.keim("pbt", cfg["keim"], name, z["runde"]))
        neu: dict = {}
        faktoren = {}
        for schluessel in cfg["variieren"]:
            f = float(rng.choice([float(x) for x in cfg["faktoren"]]))
            faktoren[schluessel] = f
            if schluessel in ("k", "m"):
                alt = int(basis[schluessel])
                lo, hi = (int(x) for x in cfg[f"{schluessel}_grenzen"])
                wert = int(round(alt * f))
                if wert == alt:                                # ganze Zahl: wenigstens einen Schritt in Richtung f
                    wert = alt + (1 if f > 1 else -1)
                neu[schluessel] = int(min(hi, max(lo, wert)))
            else:
                teil, k = schluessel.split(".", 1)
                neu.setdefault(teil, {})[k] = float(basis.get(teil, {}).get(k, {"lernrate": 3e-5, "kl": 1.0}.get(k, 1.0))) * f
        eintrag = {"runde": int(z["runde"]), "zeit": datetime.now().isoformat(timespec="seconds"), "von": von,
                   "netz": zv["bestes"], "netz_name": self.netz_name(zv["bestes"]), "staerke_vorher": st[name],
                   "staerke_spender": st[von], "bestes_vorher": z["bestes"], "faktoren": faktoren,
                   "vorher": {"k": vorher["k"], "m": vorher["m"], "lernrate": vorher.get("lernen", {}).get("lernrate"),
                              "kl": vorher.get("lernen", {}).get("kl")},
                   "nachher": {"k": neu.get("k", basis["k"]), "m": neu.get("m", basis["m"]),
                               "lernrate": neu.get("lernen", {}).get("lernrate", basis.get("lernen", {}).get("lernrate")),
                               "kl": neu.get("lernen", {}).get("kl", basis.get("lernen", {}).get("kl"))}}
        z["bestes"] = z["letztes"] = zv["bestes"]
        z["bestes_runde"] = int(zv.get("bestes_runde", -1))
        z["bestes_bestaetigt"] = bool(zv.get("bestes_bestaetigt") or int(zv.get("bestes_runde", -1)) >= 0)
        z["bestes_von"] = von
        z["staerke"] = st[von]
        z["pbt_einst"] = neu
        z.setdefault("pbt", []).append(eintrag)
        # Zeitschätzung der nächsten Runde: wird die Suche teurer, die gemessene Rundendauer mit hochrechnen (vorsichtig –
        # lieber eine Runde weniger, als dass sie am Abschluss abgebrochen wird)
        verh = (eintrag["nachher"]["k"] * eintrag["nachher"]["m"]) / max(1, int(vorher["k"]) * int(vorher["m"]))
        if z.get("dauer_letzte"):
            z["dauer_letzte"] = float(z["dauer_letzte"]) * max(1.0, verh)
        protokoll(self.lauf, f"Linie {name}: PBT – schwächste Linie ({100 * st[name]:.1f} % gegen wert) übernimmt das beste "
                             f"Netz von Linie {von} ({eintrag['netz_name']}, {100 * st[von]:.1f} %); variiert: "
                             + ", ".join(f"{k} {zahl(eintrag['vorher'][k])} → {zahl(eintrag['nachher'][k])}" for k in ("k", "m", "lernrate", "kl"))
                             + f" (Faktoren {', '.join(f'{k} ×{v}' for k, v in faktoren.items())})")
        return eintrag

    # ---------------- Doppelprüfung
    def doppel_pruefen(self) -> None:
        geprueft = self.lager.lesen("doppel", {})
        with self.lager.sperre:
            rows = self.lager.db.execute(
                "SELECT d.id, d.doppel_von, d.datei, h.datei, d.arbeiter, h.arbeiter FROM pakete d JOIN pakete h "
                "ON d.doppel_von=h.id WHERE d.zustand='fertig' AND h.zustand='fertig'").fetchall()
        neu = False
        for did, hid, dd, hd, da, ha in rows:
            if str(did) in geprueft:
                continue
            a, b = np.load(self.lauf / dd), np.load(self.lauf / hd)
            gleich = all(np.array_equal(a[k], b[k], equal_nan=True) for k in a.files)
            geprueft[str(did)] = {"paket": hid, "gleich": bool(gleich), "arbeiter": [ha, da]}
            protokoll(self.lauf, f"Doppelprüfung Paket {hid} ({ha}) gegen {did} ({da}): {'gleich' if gleich else 'VERSCHIEDEN'}")
            neu = True
        if neu:
            self.lager.schreiben("doppel", geprueft)

    # ---------------- Linien
    def linie_schritt(self, name: str, einst: dict, darf_neu: bool) -> bool:
        """Ein Schritt der Linie: suchen → lernen → auswahl → bestaetigung → nächste Runde.
        Rückgabe True, wenn die Linie wartet (keine neue Runde mehr bis zum Abschluss).

        Fortlaufendes Lernen: Suche und Lerner gehen vom letzten Stand der Linie aus (`letztes`), nicht jede Runde vom
        Champion. Das beste Netz (`bestes`) wechselt nur, wenn der Kandidat es auf einer frischen Auswahlmenge mit
        Untergrenze des 95-%-Bereichs über 0 schlägt und eine zweite frische Menge das bestätigt (wie die Liga)."""
        z = self.lager.lesen(f"linie:{name}")
        if z is None:
            z = {"runde": 0, "phase": "suchen", "letztes": self.champion, "bestes": self.champion, "bestes_runde": -1,
                 "verlauf": []}
        z.setdefault("letztes", z["bestes"])
        einst = self.einst_wirksam(einst, z)
        r = int(z["runde"])
        je = int(self.plan["vorliga"].get("paare_je_paket", 8))
        if z["phase"] == "suchen":
            pk = self.lager.pakete(name, r, "suchen")
            if not pk:
                dauer = float(z.get("dauer_letzte", 0.0))
                rest = self.abschluss_ab - jetzt()
                anteil = 1.0 if dauer <= 0 else min(1.0, rest / (1.1 * dauer))
                if not darf_neu or anteil < float(self.plan.get("kleinste_runde", 0.25)):
                    if not z.get("wartet"):
                        protokoll(self.lauf, f"Linie {name}: keine neue Runde mehr – selbst eine verkürzte wäre vor dem "
                                             f"Abschluss nicht fertig (letzte Runde {dauer / 60:.0f} min)")
                        z["wartet"] = True
                        self.lager.schreiben(f"linie:{name}", z)
                    return True
                n = max(int(einst["kaempfe_je_paket"]), int(round(int(einst["kaempfe_je_runde"]) * anteil)))
                z["runde_start"], z["runde_kaempfe"] = jetzt(), n
                z["einst_runde"] = {"k": einst["k"], "m": einst["m"], "ziel": einst.get("lernen", {}).get("ziel", "hart"),
                                    "lernrate": einst.get("lernen", {}).get("lernrate"), "kl": einst.get("lernen", {}).get("kl")}
                start = z["bestes"] if einst.get("suche_mit") == "bestes" else z["letztes"]
                gegner, mix_text = None, ""
                if (einst.get("gegner") or {}).get("art") == "pfsp":
                    pool = self.pfsp_pool(einst, z, start)
                    gegner = (pool, self.pfsp_gewichte(einst, z, pool))
                    z["pfsp_gewichte"] = {self.gegner_name(g): round(w, 4) for g, w in zip(*gegner)}
                    mix_text = "; Gegner PFSP: " + ", ".join(f"{g} {100 * w:.0f} %" for g, w in z["pfsp_gewichte"].items())
                self.suchen_anlegen(name, einst, r, start, n, gegner)
                protokoll(self.lauf, f"Linie {name}: Runde {r + 1} – {n} Kämpfe{' (verkürzt auf die Restzeit)' if anteil < 1 else ''} "
                                     f"auf frisch gewürfelten Armeen, Suche k={einst['k']} m={einst['m']}"
                                     f"{' + Heuristik ' + einst['heuristik'] if einst.get('heuristik') else ''}{mix_text}")
            elif self.fertig(pk):
                if (einst.get("gegner") or {}).get("art") == "pfsp":
                    je_gegner: dict[str, list] = {}
                    for p in pk:
                        if p["doppel_von"] is None and p["ergebnis"]:
                            for g, (n, siege) in (p["ergebnis"].get("je_gegner") or {}).items():
                                je_gegner.setdefault(g, [0, 0.0])
                                je_gegner[g][0] += int(n)
                                je_gegner[g][1] += float(siege)
                    self.pfsp_eintragen(einst, z, je_gegner)
                    z["gegner_runde"] = {self.gegner_name(g): v for g, v in je_gegner.items()}
                z["phase"] = "lernen"
        if z["phase"] == "lernen":
            ziel = self.lauf / "netze" / f"{name}_r{r}.json"
            erg_datei = ziel.with_suffix(".lern.json")
            if not (ziel.is_file() and erg_datei.is_file()):
                if not darf_neu:
                    return False
                lp = dict(einst.get("lernen", {}))
                runden_zurueck = int(lp.pop("daten_runden", 2))
                dateien = []
                with self.lager.sperre:
                    for (d,) in self.lager.db.execute("SELECT datei FROM pakete WHERE linie=? AND zweck='suchen' AND "
                                                      "zustand='fertig' AND doppel_von IS NULL AND runde<=? AND runde>? "
                                                      "ORDER BY id", (name, r, r - runden_zurueck)).fetchall():
                        dateien.append(str(self.lauf / d))
                py = self.plan.get("lerner_python") or sys.executable
                befehl = [py, str(HIER / "lerner.py"), "--start", str(self.netz_pfad(z["letztes"])), "--ausgabe", str(ziel),
                          "--champion", str(self.champion_pfad()), "--ergebnis", str(erg_datei),
                          "--name", f"{self.plan['name']}_{name}_r{r}", "--daten", *dateien]
                for k, v in lp.items():
                    befehl += [f"--{k.replace('_', '-')}", str(v)]
                protokoll(self.lauf, f"Linie {name}: Runde {r + 1} – nachlernen vom letzten Stand auf {len(dateien)} Paketen "
                                     f"(Runden {max(1, r + 2 - runden_zurueck)}–{r + 1})")
                with open(self.lauf / "lerner.log", "a", encoding="utf-8") as log:
                    log.write(f"\n=== {datetime.now().isoformat(timespec='seconds')} {name} r{r}\n")
                    log.flush()
                    erg = subprocess.run(befehl, stdout=log, stderr=subprocess.STDOUT, cwd=str(WURZEL),
                                         env=dict(os.environ, PYTHONUTF8="1"))
                if erg.returncode != 0 or not ziel.is_file():
                    protokoll(self.lauf, f"Linie {name}: Lerner-Schritt fehlgeschlagen (Code {erg.returncode}) – nächster Versuch gleich")
                    time.sleep(30)
                    return False
            z["lern"] = json.loads(erg_datei.read_text(encoding="utf-8"))
            z["kandidat"] = self.netz_merken(ziel)
            z.setdefault("staende", []).append(z["kandidat"])          # Pool alter Stände für den Gegnermix
            if einst.get("weiter_von", "letztes") == "letztes":
                z["letztes"] = z["kandidat"]
            z["phase"] = "auswahl"
            self.lager.schreiben(f"linie:{name}", z)
        if z["phase"] == "auswahl":
            pb = self.lager.pakete(name, r, "auswahl_bestes")
            if not pb:
                if not darf_neu:
                    return False
                paare, seeds = self.menge(name, r, "auswahl")
                self.messen_anlegen(name, r, "auswahl_bestes", z["kandidat"], "netzhash:" + z["bestes"], paare, seeds, je)
                if z["bestes"] != self.champion:
                    self.messen_anlegen(name, r, "auswahl_champion", z["kandidat"], "netzhash:" + self.champion, paare, seeds, je)
                self.messen_anlegen(name, r, "auswahl_wert", z["kandidat"], "wert", paare, seeds, je)
                self.messen_anlegen(name, r, "auswahl_wert_bezug", z["bestes"], "wert", paare, seeds, je)
            else:
                teile = {k: self.lager.pakete(name, r, k) for k in
                         ("auswahl_bestes", "auswahl_champion", "auswahl_wert", "auswahl_wert_bezug")}
                if all(self.fertig(v) for k, v in teile.items() if v):
                    kb = self.kaempfe(teile["auswahl_bestes"])
                    ab = auswerten(kb)
                    ac = auswerten(self.kaempfe(teile["auswahl_champion"])) if teile["auswahl_champion"] else ab
                    aw = auswerten(self.kaempfe(teile["auswahl_wert"]))
                    gw = gepaart(self.kaempfe(teile["auswahl_wert"]), self.kaempfe(teile["auswahl_wert_bezug"]))
                    bw = auswerten(self.kaempfe(teile["auswahl_wert_bezug"]))
                    weiter = ab["elo_unten"] > float(self.plan.get("auswahl_grenze", 0)) and gw["diff"] > -float(self.plan.get("gegenprobe_toleranz", 0.03))
                    eintrag = self.eintrag_bauen(name, r, z, ab, ac, aw, gw)
                    eintrag["bestes_gegen_wert"] = bw
                    z["offen"] = eintrag
                    protokoll(self.lauf, f"Linie {name}: Runde {r + 1} Auswahl gegen das beste Netz {100 * ab['punktquote']:.1f} % "
                                         f"(Elo {ab['elo']:+.0f} [{ab['elo_unten']:+.0f} … {ab['elo_oben']:+.0f}]), gegen den Champion "
                                         f"{100 * ac['punktquote']:.1f} %, gegen wert gepaart zum besten {100 * gw['diff']:+.1f} ± {100 * gw['se']:.1f}"
                                         f"; Abstand zum Champion {100 * z['lern'].get('abstand_champion', 0):.2f} % → "
                                         f"{'Bestätigung' if weiter else 'nicht behalten'}")
                    z["kb_auswahl"] = kb if weiter else []
                    if weiter:
                        z["phase"] = "bestaetigung"
                    else:
                        self.runde_beenden(name, z, behalten=False)
        if z["phase"] == "bestaetigung":
            pk = self.lager.pakete(name, r, "bestaetigung")
            if not pk:
                if not darf_neu:
                    return False
                paare, seeds = self.menge(name, r, "bestaetigung")
                self.messen_anlegen(name, r, "bestaetigung", z["kandidat"], "netzhash:" + z["bestes"], paare, seeds, je)
            elif self.fertig(pk):
                k2 = self.kaempfe(pk)
                a2, zusammen = auswerten(k2), auswerten(z["kb_auswahl"] + k2)
                behalten = a2["punktquote"] > 0.5 and zusammen["elo_unten"] > float(self.plan.get("behalten_grenze", 0))
                z["offen"]["bestaetigung"], z["offen"]["zusammen"] = a2, zusammen
                protokoll(self.lauf, f"Linie {name}: Runde {r + 1} Bestätigung {100 * a2['punktquote']:.1f} % (Elo {a2['elo']:+.0f}), "
                                     f"beide zusammen Elo {zusammen['elo']:+.0f} [{zusammen['elo_unten']:+.0f} … {zusammen['elo_oben']:+.0f}] → "
                                     f"{'neues bestes Netz der Linie' if behalten else 'nicht behalten'}")
                if behalten:
                    z["bestes"], z["bestes_runde"], z["bestes_bestaetigt"] = z["kandidat"], r, True
                    z.pop("bestes_von", None)
                self.runde_beenden(name, z, behalten)
        self.lager.schreiben(f"linie:{name}", z)
        return False

    def eintrag_bauen(self, name: str, r: int, z: dict, ab: dict, ac: dict, aw: dict, gw: dict) -> dict:
        suche = [p["ergebnis"] for p in self.lager.pakete(name, r, "suchen") if p["doppel_von"] is None]
        return {"runde": r + 1, "zeit": datetime.now().isoformat(timespec="seconds"),
                "kaempfe": sum(s["kaempfe"] for s in suche), "suchzuege": sum(s["suchzuege"] for s in suche),
                "anders": sum(s["anders"] for s in suche), "vorschlag_neu": sum(s.get("vorschlag_neu", 0) for s in suche),
                "vorschlag_gewaehlt": sum(s.get("vorschlag_gewaehlt", 0) for s in suche),
                "lernen": z.get("lern", {}), "gegen_bestes": ab, "gegen_champion": ac, "gegen_wert": aw,
                "wert_gegen_bestes": gw, "bestes_vorher": z["bestes"], "netz": f"netze/{name}_r{r}.json",
                "einstellungen": {k: v for k, v in z.get("einst_runde", {}).items()},
                "gegner": z.get("gegner_runde"), "pfsp_gewichte": z.get("pfsp_gewichte")}

    def runde_beenden(self, name: str, z: dict, behalten: bool) -> None:
        e = z.pop("offen")
        e["behalten"] = behalten
        z["verlauf"].append(e)
        z.pop("kb_auswahl", None)
        if z.get("runde_start"):
            # auf volle Rundengröße hochgerechnet, damit eine verkürzte Runde die nächste Schätzung nicht verfälscht
            z["dauer_letzte"] = (jetzt() - float(z["runde_start"])) * max(1.0, 1.0 / max(0.05, z.get("runde_kaempfe", 1) /
                                max(1, int(self.plan["linien"][name]["kaempfe_je_runde"]))))
        z["runde"], z["phase"] = int(z["runde"]) + 1, "suchen"
        # Stärke der Linie = ihr bestes Netz gegen wert in der letzten Messung (für PBT): der neue Stand, wenn behalten
        if e.get("gegen_wert") and e.get("bestes_gegen_wert"):
            z["staerke"] = float((e["gegen_wert"] if behalten else e["bestes_gegen_wert"])["punktquote"])
        z.pop("gegner_runde", None)
        if self.plan.get("pbt"):
            self.pbt_pruefen(name, z)

    # ---------------- Basis, Abschluss
    def basis(self) -> bool:
        """Champion gegen wert auf der Vorliga-Menge – der Bezug für die Gegenprobe jeder Runde."""
        if self.lager.lesen("basis_wert"):
            return True
        pk = self.lager.pakete("basis", 0, "vorliga_wert")
        if not pk:
            self.messen_anlegen("basis", 0, "vorliga_wert", self.champion, "wert", self.vorliga_paare, self.vorliga_seeds,
                                int(self.plan["vorliga"].get("paare_je_paket", 8)), prio=10)
            protokoll(self.lauf, "Basis: Champion gegen wert auf der Vorliga-Menge")
            return False
        if self.fertig(pk):
            k = self.kaempfe(pk)
            a = auswerten(k)
            self.lager.schreiben("basis_wert", {"auswertung": a, "kaempfe": k})
            protokoll(self.lauf, f"Basis: Champion gegen wert {100 * a['punktquote']:.1f} % auf {a['kaempfe']} Kämpfen")
            return True
        return False

    def abschluss(self) -> bool:
        """Abschlussmessung: Champion und bestes Netz jeder Linie gegen wert und gierig auf rueckhalt_gross (Seeds ab 1001)."""
        from kampfenv import pruefarmeen
        z = self.lager.lesen("abschluss", {"phase": "anlegen"})
        kandidaten = {"Champion": self.champion}
        for name in self.plan["linien"]:
            l = self.lager.lesen(f"linie:{name}")
            if l and l["bestes"] not in kandidaten.values():       # nach PBT können Linien dasselbe Netz haben
                herkunft = f", von Linie {l['bestes_von']}" if l.get("bestes_von") else ""
                kandidaten[f"Linie {name} (Runde {l['bestes_runde'] + 1}{herkunft})"] = l["bestes"]
        paare = pruefarmeen("rueckhalt_gross")[: int(self.plan.get("abschluss_paare", 128))]
        seeds = [1001 + i for i in range(int(self.plan.get("abschluss_seeds", 4)))]
        if z["phase"] == "anlegen":
            n = self.lager.verwerfen_offene()
            protokoll(self.lauf, f"Abschluss: {n} offene Pakete verworfen; messe {', '.join(kandidaten)} auf rueckhalt_gross")
            for i, (titel, h) in enumerate(kandidaten.items()):
                for g in self.plan.get("abschluss_gegner", ["wert"]):
                    self.messen_anlegen("abschluss", i, f"gross_{g}", h, g, paare, seeds, 4, prio=20)
            z = {"phase": "messen", "kandidaten": kandidaten}
            self.lager.schreiben("abschluss", z)
        if z["phase"] == "messen":
            erg = {}
            for i, (titel, h) in enumerate(z["kandidaten"].items()):
                for g in self.plan.get("abschluss_gegner", ["wert"]):
                    pk = self.lager.pakete("abschluss", i, f"gross_{g}")
                    if not self.fertig(pk):
                        return False
                    erg.setdefault(titel, {})[g] = self.kaempfe(pk)
            z["ergebnis"] = erg
            z["phase"] = "bericht"
            self.lager.schreiben("abschluss", z)
        if z["phase"] == "bericht":
            self.bericht_und_zip(z)
            z["phase"] = "fertig"
            self.lager.schreiben("abschluss", z)
        return True

    def bericht_und_zip(self, z: dict) -> None:
        aus = self.lauf / "ergebnis"
        aus.mkdir(exist_ok=True)
        erg = z["ergebnis"]
        champ = erg["Champion"]
        zeilen = [f"# Verteiltes Training, erster Aufschlag: {self.plan['name']}", "",
                  f"Rechner: {os.environ.get('COMPUTERNAME', '?')}, Start {zeit(self.start)}, Ende geplant {zeit(self.ende)}, "
                  f"Bericht {datetime.now().strftime('%d.%m.%Y %H:%M')}.",
                  f"Startnetz und Champion: `{self.plan.get('start_netz', 'kern/data/kampfnetz.json')}`.", "",
                  "## Abschlussmessung (rueckhalt_gross, 128 Paare × Seeds ab 1001 × beide Seiten)", "",
                  "| Netz | Gegner | Kämpfe | Siegquote | Standardfehler | Unterschied zum Champion (gepaart) |",
                  "|---|---|---|---|---|---|"]
        bestes, beste_diff = None, -1.0
        for titel, je in erg.items():
            for g, k in je.items():
                a = auswerten(k)
                siege = sum(1 for x in k if x["punkte"] == 1.0) / max(1, len(k))
                d = gepaart(k, champ[g]) if titel != "Champion" else {"diff": 0.0, "se": 0.0}
                zeilen.append(f"| {titel} | {g} | {len(k)} | {100 * siege:.1f} % | {100 * a['se']:.1f} | "
                              f"{100 * d['diff']:+.1f} ± {100 * d['se']:.1f} |")
                if titel != "Champion" and g == "wert" and d["diff"] > beste_diff:
                    bestes, beste_diff = titel, d["diff"]
        basis = self.lager.lesen("basis_wert") or {}
        vl = self.plan["vorliga"]
        zeilen += ["", "## Runden je Linie", "",
                   f"Je Runde zwei frische, zurückgehaltene Mengen aus {vl['paare']} gewürfelten Paaren × {vl['seeds']} Seeds × beide "
                   "Seiten. Auswahl: der Kandidat gegen das bisher beste Netz der Linie, dazu gegen den Champion und gegen wert "
                   "(gepaart zum besten Netz auf denselben Kämpfen). Weiter zur Bestätigung nur mit Untergrenze des "
                   "95-%-Bereichs über 0 und höchstens "
                   f"{100 * float(self.plan.get('gegenprobe_toleranz', 0.03)):.0f} Punkten Verlust gegen wert; behalten, wenn auch "
                   "die zweite Menge über 50 % liegt und beide zusammen eine Untergrenze über 0 haben. Champion gegen wert auf "
                   f"der Basis-Menge: {100 * basis.get('auswertung', {}).get('punktquote', 0):.1f} %.", ""]
        for name, einst in self.plan["linien"].items():
            l = self.lager.lesen(f"linie:{name}") or {"verlauf": []}
            lp = einst.get("lernen", {})
            zeilen += [f"### Linie {name}: {einst.get('titel', '')}", "",
                       f"k={einst['k']}, m={einst['m']}, Anteil {einst['anteil']}, {einst['kaempfe_je_runde']} Kämpfe je Runde"
                       f"{', Heuristik ' + einst['heuristik'] if einst.get('heuristik') else ''}; lernen fortlaufend vom letzten Stand "
                       f"(KL {lp.get('kl', 1.0)}, Lernrate {lp.get('lernrate', 3e-5)}, Daten der letzten {lp.get('daten_runden', 2)} Runden).", "",
                       "| Runde | Kämpfe | Suchzüge | Ziele anders | Abstand zum Champion | gg. bestes | Elo (95 %) | gg. Champion | wert gepaart zum besten | Bestätigung | behalten |",
                       "|---|---|---|---|---|---|---|---|---|---|---|"]
            for e in l["verlauf"]:
                b_, c, gw, ln = e["gegen_bestes"], e["gegen_champion"], e["wert_gegen_bestes"], e.get("lernen", {})
                bs = e.get("bestaetigung")
                bs_text = f"{100 * bs['punktquote']:.1f} %" if bs else "–"
                zeilen.append(f"| {e['runde']} | {e['kaempfe']} | {e['suchzuege']} | {ln.get('ziele_anders', '?')} | "
                              f"{100 * ln.get('abstand_champion', 0):.2f} % | {100 * b_['punktquote']:.1f} % ± {100 * b_['se']:.1f} | "
                              f"{b_['elo']:+.0f} [{b_['elo_unten']:+.0f} … {b_['elo_oben']:+.0f}] | {100 * c['punktquote']:.1f} % | "
                              f"{100 * gw['diff']:+.1f} ± {100 * gw['se']:.1f} | "
                              f"{bs_text} | "
                              f"{'ja' if e['behalten'] else 'nein'} |")
            if einst.get("heuristik"):
                vn = sum(e.get("vorschlag_neu", 0) for e in l["verlauf"])
                vg = sum(e.get("vorschlag_gewaehlt", 0) for e in l["verlauf"])
                zeilen += ["", f"Heuristik: {vn} Mal brachte `{einst['heuristik']}` einen Zug in die Kandidaten, den das Netz nicht "
                               f"unter seinen {einst['k']} wahrscheinlichsten hatte; {vg} Mal gewann ein Vorschlag der Regel gegen den Zug des Netzes."]
            if lp.get("ziel") == "weich":
                zeilen += ["", f"Weiches Lernziel: beta {lp.get('beta', 8.0)}, lam {lp.get('lam', 1.0)}."]
            if (einst.get("gegner") or {}).get("art") == "pfsp":
                gw_ = l.get("pfsp_gewichte") or {}
                zeilen += ["", "Gegnermix der Suche (PFSP), Gewichte der letzten Runde: "
                           + (", ".join(f"{g} {100 * w:.0f} %" for g, w in gw_.items()) or "–")
                           + ". Siegquote je Gegner im Fenster: "
                           + (", ".join(f"{self.gegner_name(g)} {100 * sum(e_) / max(1, len(e_)):.0f} % (n {len(e_)})"
                                        for g, e_ in (l.get("pfsp") or {}).items()) or "–") + "."]
            for pb in l.get("pbt", []):
                zeilen += ["", f"PBT nach Runde {pb['runde']}: Netz von Linie {pb['von']} ({pb['netz_name']}, "
                               f"{100 * pb['staerke_spender']:.1f} % gegen wert statt {100 * pb['staerke_vorher']:.1f} %) übernommen; "
                               + ", ".join(f"{k} {zahl(pb['vorher'][k])} → {zahl(pb['nachher'][k])}" for k in ("k", "m", "lernrate", "kl")
                                           if pb['vorher'][k] is not None and pb['nachher'][k] is not None)]
            zeilen.append("")
        doppel = self.lager.lesen("doppel", {})
        gleich = sum(1 for v in doppel.values() if v["gleich"])
        zaehl = self.lager.zaehlen()
        zeilen += ["## Doppelprüfung", "",
                   f"{len(doppel)} Suchpakete doppelt gerechnet, davon {gleich} bitgleich. Gleiches Paket und gleiches Netz "
                   "liefern dieselben Suchzüge: Ergebnisse fremder Rechner lassen sich stichprobenweise nachrechnen.", "",
                   "## Arbeiter", "", "| Arbeiter | Pakete | Simulationsschritte |", "|---|---|---|"]
        zeilen += [f"| {a['name']} | {a['pakete']} | {a['schritte']} |" for a in zaehl["arbeiter"]]
        zeilen += ["", f"Pakete: {zaehl['pakete']}", ""]
        if bestes:
            quelle = self.netz_pfad(z["kandidaten"][bestes])
            shutil.copyfile(quelle, aus / "kampfnetz.json")
            zeilen += [f"**Bestes Netz nach der Abschlussmessung gegen wert:** {bestes} ({100 * beste_diff:+.1f} Punkte gepaart zum "
                       f"Champion) → `kampfnetz.json` in dieser ZIP-Datei. Kein Netz wurde ins Repo übernommen; der Weg in die Liga "
                       "ist `python liga/liga.py <ordner>` und ein Pull Request.", ""]
        (aus / "bericht.md").write_text("\n".join(zeilen) + "\n", encoding="utf-8")
        (aus / "zustand.json").write_text(json.dumps({"linien": {n: self.lager.lesen(f"linie:{n}") for n in self.plan["linien"]},
                                                      "basis": basis.get("auswertung"), "abschluss": {t: {g: auswerten(k) for g, k in je.items()}
                                                                                                      for t, je in erg.items()},
                                                      "doppel": doppel}, ensure_ascii=False, indent=1), encoding="utf-8")
        protokoll(self.lauf, "Bericht geschrieben: " + str(aus / "bericht.md"))
        ziel = Path(self.plan.get("zip_ziel", str(Path.home() / "Desktop"))) / f"kampf-ki-ergebnis2_{datetime.now().strftime('%Y-%m-%d_%H%M')}.zip"
        with zipfile.ZipFile(ziel, "w", zipfile.ZIP_DEFLATED) as zf:
            for p in [aus / "bericht.md", aus / "zustand.json", aus / "kampfnetz.json", self.lauf / "lauf.json",
                      self.lauf / "steuerung.log", self.lauf / "lerner.log"]:
                if p.is_file():
                    zf.write(p, p.name)
            for p in sorted((self.lauf / "netze").glob("*.json")):
                zf.write(p, "netze/" + p.name)
            for p in sorted((self.lauf / "logs").glob("*.log")) if (self.lauf / "logs").is_dir() else []:
                zf.write(p, "protokolle/" + p.name)
        protokoll(self.lauf, f"ZIP: {ziel}")

    # ---------------- Hauptschleife
    def laufen(self) -> None:
        letzte_wache = 0.0
        while not self.halt.is_set():
            try:
                if jetzt() - letzte_wache > 60:
                    wach_halten()
                    letzte_wache = jetzt()
                n = self.lager.abgelaufen_zuruecklegen()
                if n:
                    protokoll(self.lauf, f"{n} Pakete nach Fristablauf neu vergeben")
                self.doppel_pruefen()
                fertig = self.lager.lesen("abschluss", {}).get("phase") == "fertig"
                if fertig:
                    self.nachlauf()
                    self.halt.wait(60)
                    continue
                if jetzt() >= self.abschluss_ab:
                    self.abschluss()
                elif self.lager.lesen("abschluss", {}).get("phase") not in (None, "anlegen"):
                    self.abschluss()
                elif self.basis():
                    warten = [self.linie_schritt(name, einst, darf_neu=True) for name, einst in self.plan["linien"].items()]
                    if all(warten):
                        protokoll(self.lauf, "Alle Linien warten – Abschluss beginnt vorzeitig")
                        self.abschluss()
            except Exception:
                protokoll(self.lauf, "Fehler in der Steuerung:\n" + traceback.format_exc())
            self.halt.wait(5)

    def nachlauf(self) -> None:
        """Einmal nach dem Abschluss: Energieeinstellungen zurück, Wächteraufgabe entfernen, Merker setzen."""
        merker = self.lauf / "FERTIG"
        if merker.is_file():
            return
        for befehl in self.plan.get("nachlauf", []):
            try:
                r = subprocess.run(befehl, capture_output=True, text=True, timeout=120)
                protokoll(self.lauf, f"Nachlauf {' '.join(befehl)}: Code {r.returncode} {(r.stdout or '').strip()[:200]} {(r.stderr or '').strip()[:200]}")
            except Exception as e:
                protokoll(self.lauf, f"Nachlauf {befehl}: {e}")
        merker.write_text(datetime.now().isoformat(timespec="seconds"), encoding="utf-8")
        if os.name == "nt":
            ctypes.windll.kernel32.SetThreadExecutionState(0x80000000)

    def stand(self) -> dict:
        return {"lauf": self.plan["name"], "start": zeit(self.start), "abschluss_ab": zeit(self.abschluss_ab),
                "ende": zeit(self.ende), "jetzt": zeit(jetzt()), "basis": (self.lager.lesen("basis_wert") or {}).get("auswertung"),
                "linien": {n: {k: v for k, v in (self.lager.lesen(f"linie:{n}") or {}).items() if k not in ("verlauf", "pfsp")}
                           | {"runden": [{"runde": e["runde"], "gegen_bestes": e["gegen_bestes"]["punktquote"],
                                          "gegen_champion": e["gegen_champion"]["punktquote"],
                                          "abstand_champion": e.get("lernen", {}).get("abstand_champion"), "behalten": e["behalten"]}
                                         for e in (self.lager.lesen(f"linie:{n}") or {}).get("verlauf", [])]}
                           for n in self.plan["linien"]},
                "abschluss": (self.lager.lesen("abschluss") or {}).get("phase"), **self.lager.zaehlen()}


# ---------------------------------------------------------------- HTTP
def handler_bauen(st: Steuerung, lager: Lager, geheim: str):
    class H(BaseHTTPRequestHandler):
        def log_message(self, *a):
            pass

        def _senden(self, code: int, daten: bytes = b"", art: str = "application/json") -> None:
            self.send_response(code)
            self.send_header("Content-Type", art)
            self.send_header("Content-Length", str(len(daten)))
            self.end_headers()
            if daten:
                self.wfile.write(daten)

        def _erlaubt(self) -> bool:
            if geheim and self.headers.get("X-Geheim") != geheim:
                self._senden(403)
                return False
            return True

        def do_GET(self):
            if not self._erlaubt():
                return
            u = urlparse(self.path)
            q = parse_qs(u.query)
            if u.path == "/auftrag":
                if lager.lesen("abschluss", {}).get("phase") == "fertig":
                    return self._senden(200, b'{"ende": true}')
                p = lager.vergeben(q.get("arbeiter", ["?"])[0], st.plan.get("frist_s", {}))
                return self._senden(204) if p is None else self._senden(200, json.dumps(p).encode())
            if u.path.startswith("/netz/"):
                pfad = st.netz_pfad(u.path.split("/")[-1])
                return self._senden(404) if pfad is None else self._senden(200, pfad.read_bytes())
            if u.path == "/stand":
                return self._senden(200, json.dumps(st.stand(), ensure_ascii=False, indent=1).encode("utf-8"))
            self._senden(404)

        def do_POST(self):
            if not self._erlaubt():
                return
            u = urlparse(self.path)
            q = parse_qs(u.query)
            if not u.path.startswith("/ergebnis/"):
                return self._senden(404)
            pid = int(u.path.split("/")[-1])
            daten = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))))
            datei = None
            if "npz_b64" in daten:
                roh = base64.b64decode(daten.pop("npz_b64"))
                np.load(io.BytesIO(roh))                       # nur annehmen, was sich lesen lässt
                datei = f"suche/{pid}.npz"
                (st.lauf / datei).write_bytes(roh)
            ok = lager.fertig_melden(pid, q.get("arbeiter", ["?"])[0], daten, datei, int(daten.get("schritte", 0)))
            self._senden(200, json.dumps({"angenommen": ok}).encode())
    return H


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--lauf", required=True, type=Path)
    ap.add_argument("--port", type=int, default=8765)
    ap.add_argument("--adresse", default="127.0.0.1", help="0.0.0.0 für Arbeiter im Netz (dann --geheim setzen)")
    ap.add_argument("--geheim", default=os.environ.get("ZENTRALE_GEHEIM", ""))
    a = ap.parse_args()
    lauf = a.lauf.resolve()
    plan = json.loads((lauf / "lauf.json").read_text(encoding="utf-8"))
    lager = Lager(lauf / "zentrale.db")
    st = Steuerung(lauf, lager, plan)
    wach_halten()
    protokoll(lauf, f"Dienst startet auf {a.adresse}:{a.port}; Ende {zeit(st.ende)}, Abschluss ab {zeit(st.abschluss_ab)}")
    faden = threading.Thread(target=st.laufen, daemon=True)
    faden.start()
    server = ThreadingHTTPServer((a.adresse, a.port), handler_bauen(st, lager, a.geheim))
    try:
        server.serve_forever()
    finally:
        st.halt.set()
    return 0


if __name__ == "__main__":
    sys.exit(main())
