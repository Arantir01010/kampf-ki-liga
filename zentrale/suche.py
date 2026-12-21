"""Die Arbeit eines Pakets – ohne PyTorch, nur NumPy und der Kampfkern (Godot).

Paket "suchen": wie `training/expertenschleife.py` (Sucher.kampf mit folge_suche=False): Kämpfe mit dem Netz gegen
`wert`; an einem Anteil der Entscheidungen werden die k wahrscheinlichsten Züge je m-mal mit frischen Würfeln bis zum
Kampfende ausgespielt (Nachspielen der Zugfolge, dann Kampfserver-Option "wuerfel"). Ergebnis je Suchzug: Lage, Maske,
Zug des Netzes, Kandidaten, mittlere Siegquote und Restwert je Kandidat.

Linie mit Heuristik (`heuristik: "wert"`): Der Zug, den die geschriebene Regel-KI `wert` in derselben Lage wählen würde,
kommt immer mit in die Kandidaten (Regelwissen als Vorschlag für die Suche). Die Suche entscheidet weiterhin nur nach
ausgespielten Kämpfen – die Heuristik kann also nichts erzwingen, sie verhindert nur, dass die Suche einen guten Zug
übersieht, den das Netz für unwahrscheinlich hält.

Gegnermix (PFSP, Linieneinstellung `gegner` in zentrale/dienst.py): Trägt ein Kampf des Pakets ein Feld "gegner"
("wert", "gierig" oder "netz:<datei>"), spielt das Netz diesen Kampf – samt aller Ausspielungen der Suche – gegen
diesen Gegner; ohne das Feld gegen `wert` wie bisher. Die Kennzahl `je_gegner` meldet je Gegner [Kämpfe, Siege] zurück
(daraus rechnet der Dienst die PFSP-Gewichte der nächsten Runde).

Paket "messen": das Netz spielt feste Paare (Seeds, beide Seiten) gegen einen Gegner ("wert", "gierig" oder
"netz:<datei>") – für die Vorliga. Ergebnis je Kampf 1 / 0,5 / 0.

Zustand sichern (Schalter `zustand`, Auftragsschlüssel "zustand" oder Umgebungsvariable KAMPF_SUCHE_ZUSTAND=1; Vorgabe
aus): Statt für jede der k·m Ausspielungen den Kampf von Beginn an mit der Zugfolge nachzuspielen, hält die Simulation
die Hauptlinie als Sicherung im Kampfserver ("sichern"/"laden", lernen/zustand_kopie.gd): je Suchzug wird die letzte
Sicherung geladen, nur die Züge seitdem nachgespielt und neu gesichert; jede Ausspielung lädt diese Sicherung. Der Kampf
nach dem Laden ist bitgleich derselbe wie nach dem Nachspielen (docs/helden/zustand.md) – die Suchzüge bleiben gleich,
nur `schritte` (gezählte Simulationsschritte) wird kleiner.

Alle Zufallszahlen hängen nur am Paket (Kampf-Seeds, Keim): dasselbe Paket mit demselben Netz liefert dieselben
Suchzüge (Grundlage der Doppelprüfung – `python zentrale/doppelpruefung.py`).
"""
from __future__ import annotations

import os
import sys
import time
from pathlib import Path

import numpy as np

WURZEL = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(WURZEL / "training"))
sys.path.insert(0, str(Path(__file__).resolve().parent))

from netz import Netz  # noqa: E402


def ausgang(info: dict, seite: int) -> tuple[float, float]:
    """(Sieg 0/1, eigener minus fremder Restwert-Anteil) – wie Sucher.ausgang."""
    anfang = info.get("anfang", {})
    a0 = float(anfang.get(str(seite), 0.0)) or 1.0
    a1 = float(anfang.get(str(1 - seite), 0.0)) or 1.0
    return (1.0 if int(info["sieger"]) == seite else 0.0,
            float(info["wert"][str(seite)]) / a0 - float(info["wert"][str(1 - seite)]) / a1)


class Sucher:
    def __init__(self, netz: Netz, k: int, m: int, heuristik: str = "", max_aktionen: int = 300, zustand: bool = False):
        from kampfenv import KampfEnv
        self.netz, self.k, self.m = netz, int(k), int(m)
        self.zustand = bool(zustand)
        self._linie: tuple[int, int] | None = None                  # (Kennung, Länge des Präfixes) der Hauptlinie
        self.heuristik = heuristik
        f = int(netz.doc.get("beobachtung_fassung", 2))            # Helden-Stufe 2: Fassung des Netzes
        self.haupt = KampfEnv(paare=[], gegner="wert", max_aktionen=max_aktionen, lehrer=heuristik, beobachtung=f)
        self.sim = KampfEnv(paare=[], gegner="wert", max_aktionen=max_aktionen, beobachtung=f)
        self.schritte = 0

    def schliessen(self) -> None:
        self.haupt.close()
        self.sim.close()

    def _zu_ende(self, env, b, info) -> dict:
        fertig = False
        while not fertig:
            b, _, e1, e2, info = env.step(self.netz.wahl(b, env.action_masks()))
            self.schritte += 1
            fertig = e1 or e2
        return info

    def _linie_bis(self, opt: dict, praefix: list[int]) -> int:
        """Zustand sichern: die Hauptlinie im Simulationsserver bis zu dieser Entscheidung bringen und sichern."""
        if self._linie is None:
            self.sim.reset(options=opt)
            ab, alt = 0, None
        else:
            alt, ab = self._linie
            self.sim.laden(alt)
        for z in praefix[ab:]:
            _, _, e1, e2, _ = self.sim.step(z)
            self.schritte += 1
            if e1 or e2:
                raise RuntimeError("Nachspielen endete vor der Entscheidung – Kern nicht deterministisch?")
        neu = self.sim.sichern()
        if alt is not None:
            self.sim.freigeben(alt)
        self._linie = (neu, len(praefix))
        return neu

    def _linie_weg(self) -> None:
        if self._linie is not None:
            self.sim.freigeben(self._linie[0])
            self._linie = None

    def suchen(self, opt: dict, praefix: list[int], b, maske, keim: int, vorschlag: int):
        p = self.netz.wahrscheinlichkeiten(b, maske)
        kandidaten = [int(i) for i in np.argsort(-p, kind="stable")[: self.k] if maske[i]]
        if vorschlag >= 0 and maske[vorschlag] and vorschlag not in kandidaten:
            kandidaten.append(int(vorschlag))
        werte = []
        seite = int(opt["lernseite"])
        kennung = self._linie_bis(opt, praefix) if self.zustand else None
        for a in kandidaten:
            s_sieg = s_rest = 0.0
            for j in range(self.m):
                if kennung is not None:
                    bs, info = self.sim.laden(kennung)
                else:
                    bs, info = self.sim.reset(options=opt)
                    for z in praefix:
                        bs, _, e1, e2, info = self.sim.step(z)
                        self.schritte += 1
                        if e1 or e2:
                            raise RuntimeError("Nachspielen endete vor der Entscheidung – Kern nicht deterministisch?")
                self.sim.wuerfel = (1_000_003 * (len(praefix) + 1) + 104_729 * j + keim) % (2**31 - 1)
                bs, _, e1, e2, info = self.sim.step(a)
                self.schritte += 1
                if not (e1 or e2):
                    info = self._zu_ende(self.sim, bs, info)
                sieg, rest = ausgang(info, seite)
                s_sieg += sieg / self.m
                s_rest += rest / self.m
            werte.append((s_sieg, s_rest))
        return kandidaten, werte, [float(p[a]) for a in kandidaten]

    def kampf(self, paar: dict, seite: int, seed: int, anteil: float, rng: np.random.Generator,
              gegner: str | None = None) -> dict:
        from kampfenv.env import KampfOhneZug
        opt = {"paar": paar, "lernseite": int(seite), "kampf_seed": int(seed)}
        if gegner:
            opt["gegner"] = str(gegner)
        proben: list[dict] = []
        self._linie_weg()
        try:
            b, info = self.haupt.reset(options=opt)
        except KampfOhneZug:
            return {"ohne_zug": True, "proben": proben}
        praefix: list[int] = []
        fertig = False
        while not fertig:
            maske = self.haupt.action_masks()
            zug = self.netz.wahl(b, maske)
            if int(maske.sum()) > 1 and rng.random() < anteil:
                vorschlag = int(info.get("lehrer", -1)) if self.heuristik else -1
                kand, werte, p = self.suchen(opt, praefix, b, maske, int(seed), vorschlag)
                bester = kand[max(range(len(kand)), key=lambda i: werte[i])]
                proben.append({"b": b.astype(np.float32), "m": maske.astype(bool), "netz": zug, "bester": bester,
                               "kand": kand, "sieg": [w[0] for w in werte], "rest": [w[1] for w in werte], "p": p,
                               "t": len(praefix), "vorschlag": vorschlag})
            praefix.append(zug)
            b, _, e1, e2, info = self.haupt.step(zug)
            self.schritte += 1
            fertig = e1 or e2
        sieg, rest = ausgang(info, int(seite))
        return {"ohne_zug": False, "sieg": sieg, "rest": rest, "proben": proben}


KAND_MAX = 6          # k ≤ 5 plus Vorschlag der Heuristik


def suchen_paket(netz: Netz, auftrag: dict) -> tuple[dict, dict[str, np.ndarray]]:
    """Ein Paket vom Typ "suchen". Rückgabe: (Kennzahlen, Arrays für die npz-Datei)."""
    t0 = time.perf_counter()
    zustand = auftrag.get("zustand")
    if zustand is None:
        zustand = os.environ.get("KAMPF_SUCHE_ZUSTAND", "") == "1"
    s = Sucher(netz, auftrag["k"], auftrag["m"], auftrag.get("heuristik", ""), zustand=bool(zustand))
    rng = np.random.default_rng(int(auftrag["keim"]))
    proben, siege = [], []
    je_gegner: dict[str, list] = {}
    try:
        for f in auftrag["kaempfe"]:
            r = s.kampf(f["paar"], f["seite"], f["seed"], float(auftrag["anteil"]), rng, f.get("gegner"))
            if not r["ohne_zug"]:
                siege.append(r["sieg"])
                g = je_gegner.setdefault(str(f.get("name_gegner", f.get("gegner", "wert"))), [0, 0.0])
                g[0] += 1
                g[1] += float(r["sieg"])
            proben += r["proben"]
    finally:
        s.schliessen()

    def pad(xs, fuell):
        return list(xs) + [fuell] * (KAND_MAX - len(xs))
    n = len(proben)
    arrays = {
        "b": np.stack([p["b"] for p in proben]) if n else np.zeros((0, 383), np.float32),
        "m": np.stack([p["m"] for p in proben]) if n else np.zeros((0, 196), bool),
        "netz": np.array([p["netz"] for p in proben], np.int64),
        "bester": np.array([p["bester"] for p in proben], np.int64),
        "vorschlag": np.array([p["vorschlag"] for p in proben], np.int64),
        "kand": np.array([pad(p["kand"], -1) for p in proben], np.int64).reshape(n, KAND_MAX),
        "sieg": np.array([pad(p["sieg"], np.nan) for p in proben], np.float32).reshape(n, KAND_MAX),
        "rest": np.array([pad(p["rest"], np.nan) for p in proben], np.float32).reshape(n, KAND_MAX),
        "p": np.array([pad(p["p"], 0.0) for p in proben], np.float32).reshape(n, KAND_MAX),
        "t": np.array([p["t"] for p in proben], np.int64)}
    kennzahlen = {"kaempfe": len(siege), "siege": float(sum(siege)), "suchzuege": n,
                  "anders": int(sum(int(p["bester"] != p["netz"]) for p in proben)),
                  "vorschlag_neu": int(sum(int(p["vorschlag"] >= 0 and p["vorschlag"] == p["kand"][-1]
                                               and len(p["kand"]) > int(auftrag["k"])) for p in proben)),
                  "vorschlag_gewaehlt": int(sum(int(p["vorschlag"] >= 0 and p["bester"] == p["vorschlag"]
                                                    and p["bester"] != p["netz"]) for p in proben)),
                  "je_gegner": je_gegner, "schritte": s.schritte, "dauer_s": round(time.perf_counter() - t0, 1)}
    return kennzahlen, arrays


def messen_paket(netz: Netz, auftrag: dict) -> dict:
    """Ein Paket vom Typ "messen": je Kampf {paar, seed, seite, punkte}."""
    from kampfenv.env import KampfEnv, KampfOhneZug
    t0 = time.perf_counter()
    gegner = str(auftrag["gegner"])
    env = KampfEnv(paare=[], gegner=gegner, max_aktionen=300, beobachtung=int(netz.doc.get("beobachtung_fassung", 2)))
    aus, schritte = [], 0
    try:
        for paar in auftrag["paare"]:
            for seed in auftrag["seeds"]:
                for seite in (0, 1):
                    try:
                        b, info = env.reset(options={"paar": paar, "lernseite": seite, "kampf_seed": int(seed)})
                        fertig = False
                        while not fertig:
                            b, _, e1, e2, info = env.step(netz.wahl(b, env.action_masks()))
                            schritte += 1
                            fertig = e1 or e2
                        sieger = int(info["sieger"])
                    except KampfOhneZug as e:
                        sieger = int(e.ende["sieger"])
                    punkte = 1.0 if sieger == seite else (0.0 if sieger == 1 - seite else 0.5)
                    aus.append({"paar": paar["name"], "seed": int(seed), "seite": seite, "punkte": punkte})
    finally:
        env.close()
    return {"kaempfe": aus, "schritte": schritte, "dauer_s": round(time.perf_counter() - t0, 1)}
