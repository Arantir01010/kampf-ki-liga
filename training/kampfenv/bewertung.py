"""Bewertung einer Politik auf festen Armeepaaren (L-040) – dieselbe Messung für das Training und für `bewerten.py`.

Jedes Paar wird mit jedem Seed auf **beiden** Seiten gespielt: die Prüfarmeen sind nicht seitenneutral (gemessen in
L-030: `wert` gegen `wert` gewinnt als Angreifer 35,6 %, als Verteidiger 64,4 %), im Mittel beider Seiten liegt eine
Politik, die so gut spielt wie der Gegner, deshalb bei 50 %. Das ist die Zahl, gegen die eine Siegquote zu lesen ist.

Neben der Siegquote steht der **erhaltene Anteil**: eigener Restwert am Ende durch eigenen Restwert zu Beginn, 0 bei
einer Niederlage – er unterscheidet einen knappen von einem billigen Sieg. (Der Anteil am Gesamtwert beider Seiten
taugt dafür nicht: am Ende hat der Verlierer nichts mehr, er wäre immer 0 oder 1.)

Eine Politik ist eine Funktion `(beobachtung, maske, info) -> Nummer`.
"""
from __future__ import annotations

import time
from typing import Callable

import numpy as np

from .env import KampfEnv, KampfOhneZug

Politik = Callable[[np.ndarray, np.ndarray, dict], int]


def politik_zufall(seed: int = 1) -> Politik:
    rng = np.random.default_rng(seed)
    return lambda b, maske, info: int(rng.choice(np.flatnonzero(maske)))


def politik_lehrer() -> Politik:
    """Spielt die Nummer des Lehrers – die Umgebung muss mit `lehrer=…` gebaut sein."""
    return lambda b, maske, info: int(info["lehrer"]) if int(info.get("lehrer", -1)) >= 0 else 0


def politik_modell(modell, deterministisch: bool = True) -> Politik:
    """Ein MaskablePPO-Modell (sb3-contrib)."""
    def wahl(b: np.ndarray, maske: np.ndarray, info: dict) -> int:
        a, _ = modell.predict(b, action_masks=maske, deterministic=deterministisch)
        return int(a)
    return wahl


def bewerte(politik: Politik, paare: list[dict], seeds: list[int] | None = None, gegner: str = "wert",
            seiten: tuple[int, ...] = (0, 1), env: KampfEnv | None = None, lehrer: str = "",
            max_aktionen: int = 300) -> dict:
    """Spielt jedes Paar mit jedem Seed auf jeder Seite. `seeds=None` nimmt die Seeds, die am Paar stehen."""
    eigene = env is None
    if env is None:
        env = KampfEnv(paare=paare, gegner=gegner, max_aktionen=max_aktionen, lehrer=lehrer)
    t0 = time.perf_counter()
    je_seite = {s: {"kaempfe": 0, "siege": 0, "abbrueche": 0, "erhalten": 0.0} for s in seiten}
    je_paar: dict[str, dict] = {}
    ungueltig = schritte = ohne_zug = durchgriffe = 0
    for i, paar in enumerate(paare):
        name = str(paar.get("name", f"Paar {i}"))
        zeile = je_paar.setdefault(name, {"kaempfe": 0, "siege": 0})
        for seed in (seeds if seeds is not None else paar.get("seeds", [1])):
            for seite in seiten:
                try:
                    b, info = env.reset(options={"paar": paar, "lernseite": seite, "kampf_seed": int(seed)})
                    fertig = False
                    while not fertig:
                        b, r, ende, abbruch, info = env.step(politik(b, env.action_masks(), info))
                        schritte += 1
                        fertig = ende or abbruch
                    sieger, wert, abgebrochen, anfang = info["sieger"], info["wert"], info["abgebrochen"], info["anfang"]
                    ungueltig += info["ungueltig"]
                    durchgriffe += int(info.get("durchgriffe", 0))
                except KampfOhneZug as e:
                    sieger, wert, abgebrochen = int(e.ende["sieger"]), e.ende["wert"], bool(e.ende["abgebrochen"])
                    anfang = e.ende.get("anfang", {})
                    ohne_zug += 1
                    durchgriffe += int(e.ende.get("durchgriffe", 0))
                beginn = float(anfang.get(str(seite), 0.0))
                s = je_seite[seite]
                s["kaempfe"] += 1
                s["siege"] += 1 if sieger == seite else 0
                s["abbrueche"] += 1 if abgebrochen else 0
                s["erhalten"] += min(1.0, float(wert[str(seite)]) / beginn) if beginn > 0 and sieger == seite else 0.0
                zeile["kaempfe"] += 1
                zeile["siege"] += 1 if sieger == seite else 0
    if eigene:
        env.close()
    kaempfe = sum(s["kaempfe"] for s in je_seite.values())
    siege = sum(s["siege"] for s in je_seite.values())
    for s in je_seite.values():
        s["siegquote"] = round(s["siege"] / max(1, s["kaempfe"]), 4)
        s["erhalten"] = round(s["erhalten"] / max(1, s["kaempfe"]), 4)
    return {"gegner": gegner, "kaempfe": kaempfe, "siege": siege, "siegquote": round(siege / max(1, kaempfe), 4),
            "erhalten": round(float(np.mean([s["erhalten"] for s in je_seite.values()])), 4),
            "abbrueche": sum(s["abbrueche"] for s in je_seite.values()), "ungueltig": ungueltig, "durchgriffe": durchgriffe,
            "ohne_zug": ohne_zug, "schritte": schritte, "dauer_s": round(time.perf_counter() - t0, 1),
            "je_seite": {str(k): v for k, v in je_seite.items()}, "je_paar": je_paar}


def zeile(name: str, e: dict) -> str:
    a, v = e["je_seite"].get("0", {}), e["je_seite"].get("1", {})
    return (f"{name:<22} {e['siege']:4d} von {e['kaempfe']:4d} = {100 * e['siegquote']:5.1f} %  "
            f"(Angreifer {100 * a.get('siegquote', 0):5.1f} %, Verteidiger {100 * v.get('siegquote', 0):5.1f} %), "
            f"erhalten {100 * e['erhalten']:5.1f} %, Abbrüche {e['abbrueche']}, ungültig {e['ungueltig']}"
            + (f", Durchgriffe {e['durchgriffe']}" if e.get("durchgriffe") else "") + f", {e['dauer_s']:.0f} s")
