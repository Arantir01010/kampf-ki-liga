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
    Mit held_anteil = 0 und ohne_probe = False (Vorgabe) wird nichts zusätzlich gewürfelt: Seeds und Kämpfe wie zuvor.
    Ebenso mit strategie_anteil = gleich_anteil = 0 (Vorgabe).
    """

    def __init__(self, budget: tuple[int, int] = (3000, 30000), max_stapel: int = 7, ungleich: float = 0.15,
                 spiegel: float = 0.2, feste_paare: list[dict] | None = None, fest_anteil: float = 0.0,
                 mischen: float = 0.0, held_anteil: float = 0.0, held_stufe: tuple[int, int] = (1, 12),
                 held_klassen: list[str] | None = None, koeder: bool = False, ohne_probe: bool = False,
                 strategie_anteil: float = 0.0, gleich_anteil: float = 0.0, gleich_stapel: tuple[int, int] = (2, 4)):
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
        if self.held_anteil > 0.0 and rng.random() < self.held_anteil:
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
