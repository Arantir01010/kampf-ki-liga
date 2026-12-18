"""Große Rückhaltmenge für die Abnahme des Kampfagenten (L-210) – gewürfelte Armeepaare aus festem Keim nach
`kern/data/pruefarmeen_gross.json`, Menge `rueckhalt_gross`.

  uv run rueckhalt_bauen.py [--n 128] [--keim 240924] [--probe]

**Warum:** Der Rückhalt aus L-090 hat 8 Paare zu je 64 Kämpfen – die Latte von 60 % misst damit acht Begegnungen, und
welcher Lauf besser ist, hängt davon ab, welche acht es sind (L-120, drei Entwürfe mit 49–57 % Rückhalt). Diese Menge
nimmt den Armeewürfel des Trainings (`kampfenv.armeen.Armeewuerfel`, dieselbe Verteilung wie die gelernten Kämpfe:
Budget 3 000–30 000 Power logarithmisch, 1–7 Stapel, 20 % Spiegelpaare, ±15 % Ungleichgewicht) mit festem Keim und
wirft jedes Paar weg, das wörtlich in den Trainingspaaren, im alten Rückhalt oder in den 24 Auswahlpaaren von
`lernen_ppo.auswahlpaare` (Keim 777) steht. Gleicher Keim, gleiche Paare – die Datei ist reproduzierbar und wird
versioniert wie `pruefarmeen.json`.

**Gemessen** wird sie von `bewerten.py` und `ablauf.py abnahme` als Menge `rueckhalt_gross`: jedes Paar mit den Seeds
ab 1001 auf beiden Seiten (vier Seeds je Paar: 128 × 4 × 2 = 1 024 Kämpfe, Standardabweichung der Siegquote bei 50 %:
sqrt(0,25 / 1024) = 1,56 Punkte). Die Seeds an den Paaren sind nur der Rückfall für `bewerte()` ohne Seed-Liste.
"""
from __future__ import annotations

import argparse
import json
import sys
from collections import Counter
from datetime import date
from pathlib import Path

import numpy as np

HIER = Path(__file__).resolve().parent
sys.path.insert(0, str(HIER))

from kampfenv.armeen import Armeewuerfel  # noqa: E402
from kampfenv.server import PROJEKT  # noqa: E402

ZIEL = PROJEKT / "data" / "pruefarmeen_gross.json"
QUELLE = PROJEKT / "data" / "pruefarmeen.json"
MENGE = "rueckhalt_gross"
KEIM = 240924
N = 128
SEEDS = [1001, 1002, 1003, 1004]


def schluessel(paar: dict) -> str:
    return json.dumps({"a": paar["a"], "b": paar["b"]}, sort_keys=True)


def verbotene() -> tuple[set[str], dict[str, int]]:
    """Alle Paare, die die neue Menge nicht enthalten darf: Trainingspaare, alter Rückhalt, Auswahlpaare (Keim 777)."""
    import lernen_ppo
    alt = json.load(open(QUELLE, encoding="utf-8"))
    mengen = {"training": alt["training"], "rueckhalt": alt["rueckhalt"], "auswahl_777": lernen_ppo.auswahlpaare()}
    return {schluessel(p) for m in mengen.values() for p in m}, {k: len(v) for k, v in mengen.items()}


def bauen(n: int = N, keim: int = KEIM) -> tuple[list[dict], dict]:
    wuerfel = Armeewuerfel()
    rng = np.random.default_rng(keim)
    tabu, zahlen = verbotene()
    paare: list[dict] = []
    gesehen: set[str] = set()
    verworfen = 0
    while len(paare) < n:
        p = wuerfel(rng)
        k = schluessel(p)
        if k in tabu or k in gesehen:
            verworfen += 1
            continue
        gesehen.add(k)
        paare.append({"name": f"Rückhalt groß {len(paare) + 1:03d}", "a": p["a"], "b": p["b"], "seeds": list(SEEDS)})
    spiegel = sum(1 for p in paare if schluessel({"a": p["a"], "b": p["a"]}) == schluessel(p))
    stapel = Counter(len(p["a"]) for p in paare)
    fraktionen = Counter(p["a"][0]["key"].split("/")[0] for p in paare)
    bericht = {"paare": len(paare), "verworfen_doppelt_oder_tabu": verworfen, "spiegelpaare": spiegel,
               "stapel_je_armee_a": dict(sorted(stapel.items())), "fraktion_a": dict(sorted(fraktionen.items())),
               "disjunkt_zu": zahlen}
    return paare, bericht


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--n", type=int, default=N)
    ap.add_argument("--keim", type=int, default=KEIM)
    ap.add_argument("--probe", action="store_true", help="nur bauen und zählen, nichts schreiben")
    a = ap.parse_args()
    paare, bericht = bauen(a.n, a.keim)
    print(json.dumps(bericht, ensure_ascii=False))
    if a.probe:
        return 0
    doc = {"_quelle": "training/rueckhalt_bauen.py – kampfenv.armeen.Armeewuerfel (Budget 3000–30000, 1–7 Stapel, Spiegel 0,2, "
                      "ungleich 0,15) über data/creatures.json [Daten]; L-210",
           "_erzeugt": date.today().isoformat(), "_keim": a.keim,
           "_regel": "gewürfelt wie im Training (kampfenv/armeen.py), wörtlich disjunkt zu training, rueckhalt und den "
                     "Auswahlpaaren von lernen_ppo.auswahlpaare (Keim 777); gemessen mit Seeds ab 1001 auf beiden Seiten "
                     "(bewerten.py), die Seeds am Paar sind nur der Rückfall",
           "_zusammensetzung": bericht, MENGE: paare}
    with open(ZIEL, "w", encoding="utf-8", newline="\n") as f:
        json.dump(doc, f, ensure_ascii=False, indent=1)
        f.write("\n")
    print(f"→ {ZIEL} ({len(paare)} Paare, Keim {a.keim})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
