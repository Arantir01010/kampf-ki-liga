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
"""
from __future__ import annotations

import argparse
import base64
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


def jetzt() -> float:
    return time.time()


def zeit(t: float) -> str:
    return datetime.fromtimestamp(t).strftime("%d.%m.%Y %H:%M")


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
            self.db.execute("UPDATE pakete SET zustand='vergeben', arbeiter=?, frist=?, versuche=versuche+1 WHERE id=?",
                            (arbeiter, jetzt() + float(frist.get(r[1], 1800)), r[0]))
            return {"id": r[0], "typ": r[1], "netz": r[2], "daten": json.loads(r[3]), "linie": r[4], "runde": r[5], "zweck": r[6]}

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
    def suchen_anlegen(self, name: str, linie: dict, runde: int, netz_hash: str) -> None:
        """Frisch gewürfelte Armeen je Runde (Keim aus Linie und Runde – fortsetzbar und wiederholbar)."""
        keim = int(hashlib.sha256(f"{self.plan['name']}:{name}:{runde}".encode()).hexdigest()[:8], 16)
        rng = np.random.default_rng(keim)
        n, je = int(linie["kaempfe_je_runde"]), int(linie["kaempfe_je_paket"])
        basis = SAMMEL_SEED_AB + (ord(name[0]) - 65) * 1_000_000 + runde * 10_000
        kaempfe = [{"paar": self.wuerfel(rng), "seite": int(rng.integers(2)), "seed": basis + i} for i in range(n)]
        doppel_rng = np.random.default_rng(keim + 1)
        for i in range(0, n, je):
            daten = {"k": linie["k"], "m": linie["m"], "anteil": linie["anteil"], "heuristik": linie.get("heuristik", ""),
                     "keim": keim + i, "kaempfe": kaempfe[i:i + je]}
            pid = self.lager.anlegen("suchen", name, runde, "suchen", netz_hash, daten, prio=0)
            if doppel_rng.random() < float(self.plan.get("doppel_anteil", 0.0)):
                self.lager.anlegen("suchen", name, runde, "suchen", netz_hash, daten, prio=0, doppel_von=pid)   # gleiche Reihe wie das Original, sonst nie vor dem Abschluss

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

    def vorliga_anlegen(self, linie: str, runde: int, netz_hash: str) -> None:
        je = int(self.plan["vorliga"].get("paare_je_paket", 8))
        champ = "netzhash:" + self.champion             # der Arbeiter holt das Gegnernetz selbst über /netz/<hash>
        self.messen_anlegen(linie, runde, "vorliga_champion", netz_hash, champ, self.vorliga_paare, self.vorliga_seeds, je)
        self.messen_anlegen(linie, runde, "vorliga_wert", netz_hash, "wert", self.vorliga_paare, self.vorliga_seeds, je)

    def champion_pfad(self) -> Path:
        return self.netze[self.champion]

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
        """Ein Schritt der Linie. Rückgabe True, wenn die Linie wartet (keine neue Runde mehr bis zum Abschluss)."""
        z = self.lager.lesen(f"linie:{name}")
        if z is None:
            z = {"runde": 0, "phase": "suchen", "bestes": self.champion, "bestes_quote": 0.5, "bestes_runde": -1,
                 "verlauf": []}
        r = int(z["runde"])
        if z["phase"] == "suchen":
            pk = self.lager.pakete(name, r, "suchen")
            if not pk:
                dauer = float(z.get("dauer_letzte", 0.0))
                if not darf_neu or jetzt() + 1.1 * dauer > self.abschluss_ab:
                    if not z.get("wartet"):
                        protokoll(self.lauf, f"Linie {name}: keine neue Runde mehr – sie würde vor dem Abschluss nicht fertig "
                                             f"(letzte Runde {dauer / 60:.0f} min)")
                        z["wartet"] = True
                        self.lager.schreiben(f"linie:{name}", z)
                    return True
                z["runde_start"] = jetzt()
                self.suchen_anlegen(name, einst, r, z["bestes"])
                protokoll(self.lauf, f"Linie {name}: Runde {r + 1} – {einst['kaempfe_je_runde']} Kämpfe auf frisch gewürfelten "
                                     f"Armeen, Suche k={einst['k']} m={einst['m']}{' + Heuristik ' + einst['heuristik'] if einst.get('heuristik') else ''}")
            elif self.fertig(pk):
                z["phase"] = "lernen"
        if z["phase"] == "lernen":
            ziel = self.lauf / "netze" / f"{name}_r{r}.json"
            if not ziel.is_file():
                if not darf_neu:
                    return False
                dateien = []
                with self.lager.sperre:
                    for (d,) in self.lager.db.execute("SELECT datei FROM pakete WHERE linie=? AND zweck='suchen' AND "
                                                      "zustand='fertig' AND doppel_von IS NULL AND runde<=? ORDER BY id",
                                                      (name, r)).fetchall():
                        dateien.append(str(self.lauf / d))
                lp = einst.get("lernen", {})
                py = self.plan.get("lerner_python") or sys.executable
                befehl = [py, str(HIER / "lerner.py"), "--start", str(self.champion_pfad()), "--ausgabe", str(ziel),
                          "--name", f"{self.plan['name']}_{name}_r{r}", "--daten", *dateien]
                for k, v in lp.items():
                    befehl += [f"--{k.replace('_', '-')}", str(v)]
                protokoll(self.lauf, f"Linie {name}: Runde {r + 1} – nachlernen auf {len(dateien)} Paketen")
                with open(self.lauf / "lerner.log", "a", encoding="utf-8") as log:
                    log.write(f"\n=== {datetime.now().isoformat(timespec='seconds')} {name} r{r}\n")
                    log.flush()
                    erg = subprocess.run(befehl, stdout=log, stderr=subprocess.STDOUT, cwd=str(WURZEL),
                                         env=dict(os.environ, PYTHONUTF8="1"))
                if erg.returncode != 0 or not ziel.is_file():
                    protokoll(self.lauf, f"Linie {name}: Lerner-Schritt fehlgeschlagen (Code {erg.returncode}) – nächster Versuch gleich")
                    time.sleep(30)
                    return False
            z["kandidat"] = self.netz_merken(ziel)
            z["phase"] = "vorliga"
            self.lager.schreiben(f"linie:{name}", z)
        if z["phase"] == "vorliga":
            pc, pw = self.lager.pakete(name, r, "vorliga_champion"), self.lager.pakete(name, r, "vorliga_wert")
            if not pc:
                if not darf_neu:
                    return False
                self.vorliga_anlegen(name, r, z["kandidat"])
            elif self.fertig(pc) and self.fertig(pw):
                kc, kw = self.kaempfe(pc), self.kaempfe(pw)
                ac, aw = auswerten(kc), auswerten(kw)
                basis = self.lager.lesen("basis_wert")
                gw = gepaart(kw, basis["kaempfe"]) if basis else {"diff": 0.0, "se": 1.0}
                suche = [p["ergebnis"] for p in self.lager.pakete(name, r, "suchen") if p["doppel_von"] is None]
                with open(self.lauf / "lerner.log", encoding="utf-8") as f:
                    letzte = [json.loads(x) for x in f if x.startswith("{")]
                lern = letzte[-1] if letzte else {}
                besser = ac["punktquote"] > float(z["bestes_quote"]) and gw["diff"] > -0.03
                eintrag = {"runde": r + 1, "zeit": datetime.now().isoformat(timespec="seconds"),
                           "kaempfe": sum(s["kaempfe"] for s in suche), "suchzuege": sum(s["suchzuege"] for s in suche),
                           "anders": sum(s["anders"] for s in suche), "vorschlag_neu": sum(s.get("vorschlag_neu", 0) for s in suche),
                           "vorschlag_gewaehlt": sum(s.get("vorschlag_gewaehlt", 0) for s in suche),
                           "netz_siegquote_suche": round(sum(s["siege"] for s in suche) / max(1, sum(s["kaempfe"] for s in suche)), 4),
                           "lernen": lern, "vorliga_champion": ac, "vorliga_wert": aw, "wert_gegen_champion": gw,
                           "behalten": besser, "netz": f"netze/{name}_r{r}.json"}
                z["verlauf"].append(eintrag)
                if besser:
                    z["bestes"], z["bestes_quote"], z["bestes_runde"] = z["kandidat"], ac["punktquote"], r
                protokoll(self.lauf, f"Linie {name}: Runde {r + 1} Vorliga gegen Champion {100 * ac['punktquote']:.1f} % "
                                     f"(±{100 * ac['se']:.1f}), gegen wert {100 * aw['punktquote']:.1f} % "
                                     f"(gepaart zum Champion {100 * gw['diff']:+.1f} ± {100 * gw['se']:.1f}) → "
                                     f"{'neues bestes Netz der Linie' if besser else 'verworfen'}")
                z["runde"], z["phase"] = r + 1, "suchen"
                if z.get("runde_start"):
                    z["dauer_letzte"] = jetzt() - float(z["runde_start"])
        self.lager.schreiben(f"linie:{name}", z)
        return False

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
            if l and l["bestes"] != self.champion:
                kandidaten[f"Linie {name} (Runde {l['bestes_runde'] + 1})"] = l["bestes"]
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
        zeilen += ["", "## Vorliga je Runde", "",
                   f"Vorliga-Menge: {len(self.vorliga_paare)} frisch gewürfelte, zurückgehaltene Paare × {len(self.vorliga_seeds)} Seeds × "
                   f"beide Seiten. Champion gegen wert dort: {100 * basis.get('auswertung', {}).get('punktquote', 0):.1f} %. "
                   "Ein Netz wird das beste seiner Linie, wenn es gegen den Champion mehr Punkte holt als das bisherige beste "
                   "und gegen wert höchstens 3 Punkte schlechter ist als der Champion.", ""]
        for name, einst in self.plan["linien"].items():
            l = self.lager.lesen(f"linie:{name}") or {"verlauf": []}
            zeilen += [f"### Linie {name}: {einst.get('titel', '')}", "",
                       f"k={einst['k']}, m={einst['m']}, Anteil {einst['anteil']}, {einst['kaempfe_je_runde']} Kämpfe je Runde"
                       f"{', Heuristik ' + einst['heuristik'] if einst.get('heuristik') else ''}.", "",
                       "| Runde | Kämpfe | Suchzüge | anders | Ziele anders | Vorliga gg. Champion | Elo (95 %) | gg. wert | wert gepaart zum Champion | behalten |",
                       "|---|---|---|---|---|---|---|---|---|---|"]
            for e in l["verlauf"]:
                c, w, gw = e["vorliga_champion"], e["vorliga_wert"], e["wert_gegen_champion"]
                zeilen.append(f"| {e['runde']} | {e['kaempfe']} | {e['suchzuege']} | {e['anders']} | {e['lernen'].get('ziele_anders', '?')} | "
                              f"{100 * c['punktquote']:.1f} % ± {100 * c['se']:.1f} | {c['elo']:+.0f} [{c['elo_unten']:+.0f} … {c['elo_oben']:+.0f}] | "
                              f"{100 * w['punktquote']:.1f} % | {100 * gw['diff']:+.1f} ± {100 * gw['se']:.1f} | {'ja' if e['behalten'] else 'nein'} |")
            if einst.get("heuristik"):
                vn = sum(e.get("vorschlag_neu", 0) for e in l["verlauf"])
                vg = sum(e.get("vorschlag_gewaehlt", 0) for e in l["verlauf"])
                zeilen += ["", f"Heuristik: {vn} Mal brachte `{einst['heuristik']}` einen Zug in die Kandidaten, den das Netz nicht "
                               f"unter seinen {einst['k']} wahrscheinlichsten hatte; {vg} Mal gewann ein Vorschlag der Regel gegen den Zug des Netzes."]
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
                protokoll(self.lauf, f"Nachlauf {' '.join(befehl)}: Code {r.returncode} {r.stdout.strip()[:200]} {r.stderr.strip()[:200]}")
            except Exception as e:
                protokoll(self.lauf, f"Nachlauf {befehl}: {e}")
        merker.write_text(datetime.now().isoformat(timespec="seconds"), encoding="utf-8")
        if os.name == "nt":
            ctypes.windll.kernel32.SetThreadExecutionState(0x80000000)

    def stand(self) -> dict:
        return {"lauf": self.plan["name"], "start": zeit(self.start), "abschluss_ab": zeit(self.abschluss_ab),
                "ende": zeit(self.ende), "jetzt": zeit(jetzt()), "basis": (self.lager.lesen("basis_wert") or {}).get("auswertung"),
                "linien": {n: {k: v for k, v in (self.lager.lesen(f"linie:{n}") or {}).items() if k != "verlauf"}
                           | {"runden": [{"runde": e["runde"], "vorliga_champion": e["vorliga_champion"]["punktquote"],
                                          "vorliga_wert": e["vorliga_wert"]["punktquote"], "behalten": e["behalten"]}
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
