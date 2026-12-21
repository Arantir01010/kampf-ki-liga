"""Fingerabdruck des Kampfkerns: feste Kämpfe, Kampf für Kampf festgehalten (Helden-Stufe 1, Konzept Heldenstrategien).

Spielt 704 Kämpfe ohne Helden (88 Paare aus `rueckhalt_gross` × 4 Seeds × beide Seiten) und 64 Kämpfe mit Helden nach
dem alten Schlüssel `held_neu_a/b` ({klasse, stufe}, L-270). Die Lernseite spielt der Champion `kern/data/kampfnetz.json`
(NumPy-Rechnung aus zentrale/netz.py, Argmax), die andere Seite `wert`. Festgehalten werden je Kampf die gewählten Züge,
ein Hash aller Beobachtungen und das Ende (Sieger, Aktionen, Restwerte). Zwei Stände des Kerns sind gleich, wenn alle
Einträge gleich sind – so lässt sich prüfen, dass neue Schlüssel und eine neue Beobachtungsfassung Kämpfe ohne sie nicht
verändern.

    python werkzeuge/kampf_fingerabdruck.py --aus vorher.json
    python werkzeuge/kampf_fingerabdruck.py --aus nachher.json --vergleich vorher.json
"""
from __future__ import annotations

import argparse
import hashlib
import json
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np

WURZEL = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(WURZEL / "training"))
sys.path.insert(0, str(WURZEL / "zentrale"))

KLASSEN = ["Knight", "Ranger", "Wizard", "Warlock", "Necromancer", "DemonLord", "Runemage", "Barbarian"]


def kaempfe() -> list[dict]:
    from kampfenv import pruefarmeen
    paare = pruefarmeen("rueckhalt_gross")[:88]
    aus = []
    for i, p in enumerate(paare):
        for seed in range(4):
            for seite in (0, 1):
                aus.append({"nr": len(aus), "a": p["a"], "b": p["b"], "seed": 5000 + seed, "seite": seite})
    for i in range(64):                                   # alter Heldenschlüssel L-270
        p = paare[i]
        aus.append({"nr": len(aus), "a": p["a"], "b": p["b"], "seed": 7000 + i, "seite": i % 2,
                    "held_neu_a": {"klasse": KLASSEN[i % 8], "stufe": 1 + (i * 7) % 20},
                    "held_neu_b": {"klasse": KLASSEN[(i * 3 + 1) % 8], "stufe": 1 + (i * 11) % 20}})
    return aus


def spielen(teil: list[dict]) -> list[dict]:
    from kampfenv.server import Kampfserver
    from netz import Netz
    netz = Netz(WURZEL / "kern" / "data" / "kampfnetz.json")
    aus = []
    with Kampfserver() as s:
        s.senden({"befehl": "info"})
        info = s.lesen()
        for k in teil:
            r = {"befehl": "reset", "armee_a": k["a"], "armee_b": k["b"], "seed": k["seed"], "lernseiten": [k["seite"]],
                 "gegner": "wert", "max_aktionen": 600}
            for sl in ("held_neu_a", "held_neu_b"):
                if sl in k:
                    r[sl] = k[sl]
            s.senden(r)
            h = hashlib.sha256()
            zuege = []
            while True:
                n = s.lesen()
                if n.get("art") == "fehler":
                    raise RuntimeError(f"Kampf {k['nr']}: {n}")
                if n.get("art") == "ende":
                    break
                b = np.asarray(n["b"], np.float32)
                h.update(b.tobytes())
                maske = np.zeros(int(info["aktionen"]), bool)
                maske[n["erlaubt"]] = True
                z = netz.wahl(b, maske)
                zuege.append(z)
                s.senden({"befehl": "step", "aktion": z})
            aus.append({"nr": k["nr"], "zuege": zuege, "beob": h.hexdigest()[:16], "sieger": n["sieger"],
                        "aktionen": n["aktionen"], "wert": n["wert"], "laenge": int(info["laenge"])})
    return aus


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--aus", required=True)
    ap.add_argument("--vergleich", default="")
    ap.add_argument("--prozesse", type=int, default=6)
    a = ap.parse_args()
    ks = kaempfe()
    teile = [ks[i::a.prozesse] for i in range(a.prozesse)]
    with ProcessPoolExecutor(a.prozesse) as ex:
        erg = sorted([e for t in ex.map(spielen, teile) for e in t], key=lambda e: e["nr"])
    Path(a.aus).write_text(json.dumps(erg), encoding="utf-8")
    ohne = sum(1 for k in ks if "held_neu_a" not in k)
    print(f"{len(erg)} Kämpfe ({ohne} ohne Helden), Siege Lernseite {sum(1 for e, k in zip(erg, ks) if e['sieger'] == k['seite'])}")
    if a.vergleich:
        alt = json.loads(Path(a.vergleich).read_text(encoding="utf-8"))
        anders = [e["nr"] for e, v in zip(erg, alt) if e != v]
        print(f"Vergleich mit {a.vergleich}: {len(erg) - len(anders)} gleich, {len(anders)} anders"
              + (f" (erste: {anders[:10]})" if anders else ""))
        sys.exit(1 if anders else 0)


if __name__ == "__main__":
    main()
