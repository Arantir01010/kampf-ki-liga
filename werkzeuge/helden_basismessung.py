"""Helden-Stufe 1, Basismessung: der Champion gegen `wert` in Kämpfen mit Helden und auf denselben Armeen ohne Helden.

256 Armeepaare aus dem Armeewürfel mit Heldenwürfel (`Armeewuerfel(helden=True, helden_anteil=1.0)`, davon etwa 30 %
gleich starke Heldenpaare), je 2 Seeds und beide Seiten = 1024 Kämpfe mit Helden; dieselben 1024 Kämpfe noch einmal ohne
die Helden. Die Lernseite spielt das Netz (NumPy, Argmax), den Heldenzug spielt in beiden Fällen die Regel (`held_wahl`).

    python werkzeuge/helden_basismessung.py [--netz kern/data/kampfnetz.json] [--aus ergebnis.json]
"""
from __future__ import annotations

import argparse
import json
import sys
import time
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np

WURZEL = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(WURZEL / "training"))
sys.path.insert(0, str(WURZEL / "zentrale"))


def paare(n: int, keim: int) -> list[dict]:
    from kampfenv.armeen import Armeewuerfel
    w = Armeewuerfel(helden=True, helden_anteil=1.0, helden_gleich=0.3)
    rng = np.random.default_rng(keim)
    aus = []
    for i in range(n):
        p = w(rng)
        p["name"] = f"held{i:03d}"
        a, b = p["held_neu_a"], p["held_neu_b"]
        p["_gleich"] = a["stufe"] == b["stufe"] and a["kriegsmaschinen"] == b["kriegsmaschinen"]
        aus.append(p)
    return aus


def rechnen(arg) -> list[dict]:
    from netz import Netz
    from suche import messen_paket
    netz_pfad, teil, seeds, gegner = arg
    erg = messen_paket(Netz(netz_pfad), {"gegner": gegner, "paare": teil, "seeds": seeds})
    return erg["kaempfe"]


def main() -> None:
    from dienst import auswerten, gepaart
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--netz", default=str(WURZEL / "kern" / "data" / "kampfnetz.json"))
    ap.add_argument("--gegner", default="wert")
    ap.add_argument("--paare", type=int, default=256)
    ap.add_argument("--keim", type=int, default=20261221)
    ap.add_argument("--prozesse", type=int, default=7)
    ap.add_argument("--aus", default="")
    a = ap.parse_args()
    seeds = [91001, 91002]
    mit = paare(a.paare, a.keim)
    ohne = [{k: v for k, v in p.items() if k not in ("held_neu_a", "held_neu_b")} for p in mit]
    t0 = time.perf_counter()
    auftraege = []
    for menge in (mit, ohne):
        sauber = [{k: v for k, v in p.items() if not k.startswith("_")} for p in menge]
        auftraege += [(a.netz, sauber[i::a.prozesse * 4], seeds, a.gegner) for i in range(a.prozesse * 4)]
    with ProcessPoolExecutor(a.prozesse) as ex:
        teile = list(ex.map(rechnen, auftraege))
    h = len(teile) // 2
    k_mit = [k for t in teile[:h] for k in t]
    k_ohne = [k for t in teile[h:] for k in t]
    gleich = {p["name"] for p in mit if p["_gleich"]}
    zeilen = {
        "mit Helden": auswerten(k_mit),
        "ohne Helden (dieselben Armeen)": auswerten(k_ohne),
        "mit Helden, gleich starke Paare": auswerten([k for k in k_mit if k["paar"] in gleich]),
        "mit Helden, ungleiche Paare": auswerten([k for k in k_mit if k["paar"] not in gleich]),
    }
    diff = gepaart(k_mit, k_ohne)
    erg = {"netz": a.netz, "gegner": a.gegner, "paare": a.paare, "seeds": seeds, "keim": a.keim, "zeilen": zeilen,
           "mit_minus_ohne": diff, "dauer_min": round((time.perf_counter() - t0) / 60, 1)}
    for name, z in zeilen.items():
        print(f"{name:34s} {100 * z['punktquote']:5.1f} %  ({z['doppelpartien'] * 2} Kämpfe, Elo {z['elo']:+.0f} "
              f"[{z['elo_unten']:+.0f} … {z['elo_oben']:+.0f}])")
    print(f"mit − ohne gepaart: {100 * diff['diff']:+.1f} ± {100 * diff['se']:.1f} Punkte je Kampf "
          f"({diff['n']} Kämpfe), {erg['dauer_min']} min")
    if a.aus:
        Path(a.aus).write_text(json.dumps(erg, ensure_ascii=False, indent=1), encoding="utf-8")


if __name__ == "__main__":
    main()
