"""Armeewürfel für den Lehrplan (L-040): zufällige Armeepaare aus `data/creatures.json`.

Gelernt wird auf gewürfelten Armeen, gemessen auf den festen Prüfarmeen (`data/pruefarmeen.json`, L-090) – so lernt
das Netz nicht die Paare auswendig, an denen es gemessen wird. Der Würfel liest aus den Spieldaten nur `Power`,
`CreatureTier` und `Upgrade` [Daten: creatures.json]; er kennt keine Regel. Die Stapelgröße folgt derselben Formel wie
bei den Prüfarmeen: count = max(1, round(Anteil am Budget / Power)).

    wuerfel = Armeewuerfel()
    env = KampfEnv(paare=wuerfel)             # KampfEnv ruft wuerfel(rng) je Kampf
"""
from __future__ import annotations

import json
import math
from pathlib import Path

import numpy as np

from .server import PROJEKT

FRAKTIONEN = ["Haven", "Inferno", "Necropolis", "Preserve", "Dungeon", "Academy", "Dwarf", "Orcs"]
# L-310: Strategie-Szenarien aus dem Strategiewissen (PR 150), Seite a spielt die Taktik
STRATEGIE = Path(__file__).resolve().parent.parent / "szenarien" / "strategie_szenarien.json"
# L-290: die Heldenklassen des Kerns (rules/hero.gd, Rules_Hero.CLASSES) – der Server lehnt eine unbekannte ab
KLASSEN = ["Knight", "Ranger", "Wizard", "Warlock", "Necromancer", "DemonLord", "Runemage", "Barbarian"]


def _schluessel(paar: dict) -> tuple[frozenset, frozenset]:
    return frozenset(e["key"] for e in paar["a"]), frozenset(e["key"] for e in paar["b"])


def probe_schluessel() -> list[tuple[frozenset, frozenset]]:
    """L-290: die Kreaturen der Begegnungen von `koeder_messen.py`, je Begegnung in beiden Richtungen."""
    from koeder_messen import BEGEGNUNGEN
    aus = []
    for _, a, b in BEGEGNUNGEN:
        ka, kb = frozenset(k for k, _ in a), frozenset(k for k, _ in b)
        aus += [(ka, kb), (kb, ka)]
    return aus


# Helden-Stufe 1: Fraktion der Kreaturenschlüssel -> Fraktion in heroes.json (Rules_Hero.CLASSES)
HELD_FRAKTION = {"Haven": "Haven", "Inferno": "Inferno", "Necropolis": "Necromancy", "Preserve": "Preserve",
                 "Dungeon": "Dungeon", "Academy": "Academy", "Dwarf": "Dwarves", "Orcs": "Stronghold"}
MASCHINEN = ["ballista", "first_aid_tent", "ammo_cart"]


class Heldenwuerfel:
    """Helden-Stufe 1: würfelt einen Helden, wie er auf der Karte vorkommt – als Schlüssel für `held_neu_a/b`; den
    Helden baut der Kampfserver (`_held_bauen`), Python legt keine Regel fest.

    - ein benannter Held aus `data/heroes.json` (damit mit Spezialisierung und Startfertigkeiten), mit Anteil
      `fraktion_passend` aus der Fraktion der eigenen Armee, sonst aus allen
    - Stufe gleichverteilt in `stufe`; je gewonnener Stufe zieht der Kern ein Angebot nach class_probs (`aufstieg`)
    - Magiergilde der Heldenfraktion bis Stufe `stufe // 4 + {0, 1}` (höchstens 5, Bastion keine), Akademie mit
      Bibliothek zur Hälfte [Annahme: Ausbau der Stadt wächst mit der Heldenstufe]
    - Artefakte nach Wert: Budget `artefakt_gold` × Stufe × U(0,5; 1,5) Gold, zufällige anlegbare Stücke, die ins Budget
      und in einen freien Platz passen; Relikte erst ab Stufe 10; ab Stufe 8 mit Anteil `satz_anteil` zuerst 2–4 Teile
      eines Satzes [Annahme: Werte aus kern/data/artifacts.json, Wahrscheinlichkeiten geschätzt]
    - Kriegsmaschinen je Stück mit 0,2 + 0,03 × Stufe [Annahme: Gold für Maschinen wächst mit der Stufe]

    `gleich(rng, vorlage)` würfelt einen gleich starken Gegner: dieselbe Stufe, Gilde, dasselbe Artefaktbudget und
    dieselben Maschinen, aber eigener Held, eigene Artefakte.
    """
    PLAETZE = {"weapon": 1, "shield": 1, "head": 1, "chest": 1, "neck": 1, "finger": 2, "feet": 1, "shoulders": 1,
               "misc": 4}

    def __init__(self, stufe: tuple[int, int] = (1, 20), fraktion_passend: float = 0.8, artefakt_gold: float = 1500.0,
                 satz_anteil: float = 0.15):
        self.stufe = (int(stufe[0]), int(stufe[1]))
        self.fraktion_passend = float(fraktion_passend)
        self.artefakt_gold = float(artefakt_gold)
        self.satz_anteil = float(satz_anteil)
        self.helden = json.load(open(PROJEKT / "data" / "heroes.json", encoding="utf-8"))["heroes"]
        daten = json.load(open(PROJEKT / "data" / "artifacts.json", encoding="utf-8"))
        self.artefakte = {k: v for k, v in sorted(daten["artifacts"].items())
                          if v.get("generated") and v.get("slot") in self.PLAETZE and v.get("class") != "grail"}
        self.saetze = {k: [t for t in v["parts"] if t in self.artefakte] for k, v in sorted(daten["sets"].items())}
        self.saetze = {k: v for k, v in self.saetze.items() if len(v) >= 2}

    def held(self, rng: np.random.Generator, armee: list[dict] | None = None) -> dict:
        frak = HELD_FRAKTION.get(armee[0]["key"].split("/")[0], "") if armee else ""
        if frak and rng.random() < self.fraktion_passend:
            wahl = [h for h in self.helden if h["faction"] == frak]
        else:
            wahl = self.helden
        h = wahl[int(rng.integers(len(wahl)))]
        stufe = int(rng.integers(self.stufe[0], self.stufe[1] + 1))
        gilde = 0 if h["faction"] == "Stronghold" else min(5, stufe // 4 + int(rng.integers(2)))
        budget = self.artefakt_gold * stufe * float(rng.uniform(0.5, 1.5))
        maschinen = [m for m in MASCHINEN if rng.random() < 0.2 + 0.03 * stufe]
        return self._spec(rng, h, stufe, gilde, budget, maschinen)

    def gleich(self, rng: np.random.Generator, vorlage: dict, armee: list[dict] | None = None) -> dict:
        frak = HELD_FRAKTION.get(armee[0]["key"].split("/")[0], "") if armee else ""
        wahl = [h for h in self.helden if h["faction"] == frak] if frak else self.helden
        h = wahl[int(rng.integers(len(wahl)))]
        gilde = 0 if h["faction"] == "Stronghold" else (vorlage["gilde"] or min(5, vorlage["stufe"] // 4))
        return self._spec(rng, h, vorlage["stufe"], gilde, vorlage["_budget"], list(vorlage.get("kriegsmaschinen", [])))

    def _spec(self, rng, h: dict, stufe: int, gilde: int, budget: float, maschinen: list[str]) -> dict:
        spec = {"name": h["name"], "stufe": stufe, "aufstieg": True, "gilde": gilde,
                "artefakte": self.artefakte_wuerfeln(rng, stufe, budget), "kriegsmaschinen": maschinen, "_budget": budget}
        if h["faction"] == "Academy" and rng.random() < 0.5:
            spec["bibliothek"] = True
        return spec

    def artefakte_wuerfeln(self, rng: np.random.Generator, stufe: int, budget: float) -> list[str]:
        frei = dict(self.PLAETZE)
        aus: list[str] = []

        def nehmen(k: str) -> bool:
            nonlocal budget
            v = self.artefakte[k]
            if k in aus or frei[v["slot"]] <= 0 or v["cost"] > budget or (v["class"] == "relic" and stufe < 10):
                return False
            aus.append(k)
            frei[v["slot"]] -= 1
            budget -= v["cost"]
            return True

        if stufe >= 8 and self.saetze and rng.random() < self.satz_anteil:
            namen = list(self.saetze)
            teile = self.saetze[namen[int(rng.integers(len(namen)))]]
            budget *= 1.5                                    # ein Satz ist eine Anschaffung über dem Schnitt
            for i in rng.permutation(len(teile))[: int(rng.integers(2, min(4, len(teile)) + 1))]:
                nehmen(teile[int(i)])
        kandidaten = list(self.artefakte)
        for i in rng.permutation(len(kandidaten)):
            if budget < 3000:
                break
            nehmen(kandidaten[int(i)])
        return aus


class Armeewuerfel:
    """Würfelt je Aufruf ein Armeepaar.

    budget        (von, bis) Power je Armee, logarithmisch gleichverteilt [Annahme: die Prüfarmeen liegen mit 11 000 bis
                  15 000 mitten darin]
    max_stapel    größte Stapelzahl je Armee (1 bis 7) – der Lehrplan kann sie wachsen lassen
    ungleich      größte Abweichung des zweiten Budgets vom ersten (0.15 = ±15 %)
    spiegel       Anteil der Kämpfe mit derselben Armee auf beiden Seiten
    feste_paare   Liste fester Paare, die mit Anteil `fest_anteil` statt eines Wurfs kommen (die Trainingspaare)
    mischen       Anteil der Armeen, deren Stapelreihenfolge gewürfelt wird (L-070). Die Reihenfolge bestimmt den
                  Platz jedes Stapels in Beobachtung und Aktionen (bis K-840 auch sein Feld); ohne Mischen kommt jede
                  Armee nach Stufe sortiert, und ein Netz lernt nur diese eine Reihenfolge. 0 (Vorgabe): nichts wird
                  zusätzlich gewürfelt, Seeds und Kämpfe bleiben wie zuvor.
    held_anteil   L-290: Anteil der Kämpfe, in denen beide Seiten einen Helden haben (`held_neu_a`/`held_neu_b` im Paar,
                  der Kampfserver baut ihn, L-270): Klasse aus `held_klassen`, Stufe gleichverteilt in `held_stufe`.
    koeder        L-290: in Kämpfen mit Helden steht `"koeder": "lernseite"` im Paar – KampfEnv schickt dann
                  `koeder: [Lernseite]`, und der Kern stellt Köder-Splitter auf, wo seine Regel greift (K-954).
    ohne_probe    L-290: Paare mit denselben Kreaturen wie eine Begegnung von `koeder_messen.py` (gleich welche Anzahl,
                  gleich welche Seite) werden neu gewürfelt – sonst misst die Probe Auswendiggelerntes.
    strategie_anteil  L-310: Anteil der Kämpfe mit einer Aufstellung aus `szenarien/strategie_szenarien.json` (die
                  12 Taktik-Szenarien, PR 150); die Lernseite wird wie sonst gelost, spielt also beide Rollen.
    gleich_anteil L-310: Anteil der Würfe nach Art von K-893 (kombinationen.py): beide Armeen mit genau demselben Budget,
                  je Stapel dieselbe Power, Fraktion je Seite aus allen acht, `gleich_stapel` Stapel.
    helden        Helden-Stufe 1: ein `Heldenwuerfel` (oder True für die Vorgaben). Dann tragen `helden_anteil` der Kämpfe
                  auf beiden Seiten einen realistisch gewürfelten Helden (benannt, Stufe, Aufstieg, Gilde, Artefakte,
                  Maschinen), davon `helden_gleich` gleich starke Paare; der Rest bleibt ohne Helden. Ersetzt
                  held_anteil.
    Mit held_anteil = 0 und ohne_probe = False (Vorgabe) wird nichts zusätzlich gewürfelt: Seeds und Kämpfe wie zuvor.
    Ebenso mit strategie_anteil = gleich_anteil = 0 und helden = None (Vorgabe).
    """

    def __init__(self, budget: tuple[int, int] = (3000, 30000), max_stapel: int = 7, ungleich: float = 0.15,
                 spiegel: float = 0.2, feste_paare: list[dict] | None = None, fest_anteil: float = 0.0,
                 mischen: float = 0.0, held_anteil: float = 0.0, held_stufe: tuple[int, int] = (1, 12),
                 held_klassen: list[str] | None = None, koeder: bool = False, ohne_probe: bool = False,
                 strategie_anteil: float = 0.0, gleich_anteil: float = 0.0, gleich_stapel: tuple[int, int] = (2, 4),
                 helden: "Heldenwuerfel | bool | None" = None, helden_anteil: float = 0.8, helden_gleich: float = 0.3):
        kreaturen = json.load(open(PROJEKT / "data" / "creatures.json", encoding="utf-8"))
        self.tabelle: dict[tuple[str, int], list[tuple[str, int]]] = {}
        for key, d in kreaturen.items():
            fraktion = key.split("/")[0]
            power = int(d.get("Power", 0))
            stufe = int(d.get("CreatureTier", 0))
            if fraktion in FRAKTIONEN and power > 0 and 1 <= stufe <= 7:
                self.tabelle.setdefault((fraktion, stufe), []).append((key, power))
        for f in FRAKTIONEN:
            for s in range(1, 8):
                assert (f, s) in self.tabelle, f"keine Kreatur für {f} Stufe {s}"
        self.budget = budget
        self.max_stapel = max(1, min(7, int(max_stapel)))
        self.ungleich = float(ungleich)
        self.spiegel = float(spiegel)
        self.feste_paare = feste_paare or []
        self.fest_anteil = float(fest_anteil) if self.feste_paare else 0.0
        self.mischen = float(mischen)
        self.held_anteil = float(held_anteil)
        self.held_stufe = (int(held_stufe[0]), int(held_stufe[1]))
        self.held_klassen = list(held_klassen or KLASSEN)
        self.koeder = bool(koeder)
        self.ausschluss = probe_schluessel() if ohne_probe else []
        self.strategie_anteil = float(strategie_anteil)
        self.strategie = strategie_paare(kreaturen) if self.strategie_anteil > 0.0 else []
        if not self.strategie:
            self.strategie_anteil = 0.0
        self.gleich_anteil = float(gleich_anteil)
        self.gleich_stapel = (max(1, int(gleich_stapel[0])), min(7, int(gleich_stapel[1])))
        self.helden = Heldenwuerfel() if helden is True else (helden or None)
        self.helden_anteil = float(helden_anteil)
        self.helden_gleich = float(helden_gleich)

    def armee(self, rng: np.random.Generator, budget: float) -> list[dict]:
        fraktion = FRAKTIONEN[int(rng.integers(len(FRAKTIONEN)))]
        k = int(rng.integers(1, self.max_stapel + 1))
        stufen = sorted(rng.choice(np.arange(1, 8), size=k, replace=False).tolist())
        anteile = rng.dirichlet(np.full(k, 4.0))            # ungleich große Stapel, aber keiner verschwindend klein
        armee = []
        for stufe, anteil in zip(stufen, anteile):
            varianten = self.tabelle[(fraktion, int(stufe))]
            key, power = varianten[int(rng.integers(len(varianten)))]
            armee.append({"key": key, "count": max(1, int(round(budget * float(anteil) / power)))})
        return armee

    def armee_gleich(self, rng: np.random.Generator, budget: float) -> list[dict]:
        """L-310: Armee wie K-893 (kombinationen.armee): jeder Stapel trägt denselben Anteil am Budget.
        Nur Kreaturen mit Power <= Anteil / 3 (mindestens drei Stück je Stapel) – sonst verfälscht das Runden der
        Stückzahl die gleiche Stärke (ein Drache auf 1500 Power Anteil wöge das Dreifache)."""
        fraktion = FRAKTIONEN[int(rng.integers(len(FRAKTIONEN)))]
        k = int(rng.integers(self.gleich_stapel[0], self.gleich_stapel[1] + 1))
        teil = budget / k
        wahl = []
        for stufe in rng.permutation(np.arange(1, 8)).tolist():
            varianten = [v for v in self.tabelle[(fraktion, int(stufe))] if v[1] * 3 <= teil]
            if varianten:
                wahl.append((int(stufe), varianten[int(rng.integers(len(varianten)))]))
            if len(wahl) == k:
                break
        wahl.sort()
        teil = budget / max(1, len(wahl))
        return [{"key": key, "count": max(1, int(round(teil / power)))} for _, (key, power) in wahl]

    def __call__(self, rng: np.random.Generator) -> dict:
        paar = self._wurf(rng)
        while self.ausschluss and _schluessel(paar) in self.ausschluss:
            paar = self._wurf(rng)
        if self.mischen > 0.0:
            for k in ("a", "b"):
                if len(paar[k]) > 1 and rng.random() < self.mischen:
                    paar[k] = [paar[k][int(i)] for i in rng.permutation(len(paar[k]))]
        if self.helden is not None:
            if rng.random() < self.helden_anteil:
                a = self.helden.held(rng, paar["a"])
                b = self.helden.gleich(rng, a, paar["b"]) if rng.random() < self.helden_gleich else self.helden.held(rng, paar["b"])
                paar["held_neu_a"] = {k: v for k, v in a.items() if not k.startswith("_")}
                paar["held_neu_b"] = {k: v for k, v in b.items() if not k.startswith("_")}
                if self.koeder:
                    paar["koeder"] = "lernseite"
        elif self.held_anteil > 0.0 and rng.random() < self.held_anteil:
            for k in ("held_neu_a", "held_neu_b"):
                paar[k] = {"klasse": self.held_klassen[int(rng.integers(len(self.held_klassen)))],
                           "stufe": int(rng.integers(self.held_stufe[0], self.held_stufe[1] + 1))}
            if self.koeder:
                paar["koeder"] = "lernseite"
        return paar

    def _wurf(self, rng: np.random.Generator) -> dict:
        if self.fest_anteil > 0.0 and rng.random() < self.fest_anteil:
            p = self.feste_paare[int(rng.integers(len(self.feste_paare)))]
            return {"a": p["a"], "b": p["b"]}
        if self.strategie_anteil > 0.0 and rng.random() < self.strategie_anteil:      # L-310
            p = self.strategie[int(rng.integers(len(self.strategie)))]
            return {"a": json.loads(json.dumps(p["a"])), "b": json.loads(json.dumps(p["b"]))}
        von, bis = self.budget
        budget = math.exp(rng.uniform(math.log(von), math.log(bis)))
        if self.gleich_anteil > 0.0 and rng.random() < self.gleich_anteil:            # L-310
            return {"a": self.armee_gleich(rng, budget), "b": self.armee_gleich(rng, budget)}
        a = self.armee(rng, budget)
        if rng.random() < self.spiegel:
            return {"a": a, "b": json.loads(json.dumps(a))}
        return {"a": a, "b": self.armee(rng, budget * (1.0 + rng.uniform(-self.ungleich, self.ungleich)))}


def strategie_paare(kreaturen: dict | None = None) -> list[dict]:
    """L-310: die Aufstellungen der Strategie-Szenarien als Paare {a, b} (nur Kreaturen, die der Kern kennt)."""
    if not STRATEGIE.is_file():
        return []
    if kreaturen is None:
        kreaturen = json.load(open(PROJEKT / "data" / "creatures.json", encoding="utf-8"))
    aus = []
    for sz in json.loads(STRATEGIE.read_text(encoding="utf-8"))["szenarien"]:
        a = [{"key": e["key"], "count": int(e["count"])} for e in sz["a"]]
        b = [{"key": e["key"], "count": int(e["count"])} for e in sz["b"]]
        if all(e["key"] in kreaturen for e in a + b):
            aus.append({"a": a, "b": b, "name": "strategie_" + sz["id"]})
    return aus
