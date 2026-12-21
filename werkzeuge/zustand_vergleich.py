"""Zustand sichern: Ist ein geladener Kampf derselbe wie ein nachgespielter? Und wie viel schneller ist die Suche?

Modus `env` (Gleichheit, ohne Netz): Kämpfe aus `Armeewuerfel(helden=True)` (gut zwei Drittel mit Helden, Zaubern,
Artefakten, Maschinen). Die Lernseite zieht zufällig unter den erlaubten Nummern (fester Keim je Kampf). Umgebung B
sichert an jeder `alle`-ten Entscheidung und spielt von dort `m` Ausspielungen mit frischen Würfeln ("wuerfel") nach
dem Laden; Umgebung A spielt dieselben Ausspielungen durch Nachspielen von Kampfbeginn. Verglichen werden jede
Beobachtung (Bytes), jede Maske, jede Belohnung und das Ende (Sieger, Aktionen, Restwerte, Summen). Danach setzt B die
Hauptlinie durch Laden fort; auch sie muss dem ungestörten Kampf in A gleichen.

Modus `suche`: dasselbe Suchpaket (zentrale/suche.py) mit und ohne `zustand` – die Arrays müssen gleich sein; gemessen
wird die Dauer. Fassung 3 mit einem zufälligen Stapelnetz der Fassung 3, Fassung 2 mit dem Champion.

    python werkzeuge/zustand_vergleich.py env --kaempfe 40 --fassung 3
    python werkzeuge/zustand_vergleich.py suche --kaempfe 8 --fassung 2 --k 3 --m 4
"""
from __future__ import annotations

import argparse
import json
import sys
import time
from pathlib import Path

import numpy as np

WURZEL = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(WURZEL / "training"))
sys.path.insert(0, str(WURZEL / "zentrale"))


def _paare(n: int, keim: int) -> list[dict]:
    from kampfenv.armeen import Armeewuerfel
    w = Armeewuerfel(helden=True)
    rng = np.random.default_rng(keim)
    return [w(rng) for _ in range(n)]


def _spur(env, b, r, e1, e2, info) -> tuple:
    if e1 or e2:
        return ("ende", int(info["sieger"]), int(info["aktionen"]), json.dumps(info["wert"], sort_keys=True), round(r, 5))
    return ("zug", b.tobytes(), tuple(info["erlaubt"]), round(r, 5))


def _ausspielen(env, b, info, rng: np.random.Generator, erster: int | None = None, max_zuege: int = 400) -> list:
    """Bis zum Ende: zufällige erlaubte Züge. Liefert die Spur (jede Antwort des Servers)."""
    spur = []
    for _ in range(max_zuege):
        erlaubt = info["erlaubt"]
        a = int(erster) if erster is not None else int(erlaubt[int(rng.integers(len(erlaubt)))])
        erster = None
        b, r, e1, e2, info = env.step(a)
        spur.append(_spur(env, b, r, e1, e2, info))
        if e1 or e2:
            return spur
    raise RuntimeError("Kampf endet nicht")


def env_vergleich(args) -> int:
    from kampfenv import KampfEnv
    from kampfenv.env import KampfOhneZug
    a_env = KampfEnv(paare=[], gegner="wert", max_aktionen=300, beobachtung=args.fassung)
    b_env = KampfEnv(paare=[], gegner="wert", max_aktionen=300, beobachtung=args.fassung)
    fehler = proben = kaempfe = mit_held = 0
    t_nach = t_laden = 0.0
    try:
        for i, paar in enumerate(_paare(args.kaempfe, args.keim)):
            opt = {"paar": paar, "lernseite": i % 2, "kampf_seed": 1000 + i}
            try:
                b, info = a_env.reset(options=opt)
            except KampfOhneZug:
                continue
            kaempfe += 1
            mit_held += int("held_neu_a" in paar or "held_neu_b" in paar)
            # A: der ungestörte Kampf mit zufälligen Zügen (Keim des Kampfs) – die Hauptlinie
            rng = np.random.default_rng(args.keim * 7919 + i)
            haupt_spur, zuege, beob = [], [], [b.tobytes()]
            while True:
                erlaubt = info["erlaubt"]
                z = int(erlaubt[int(rng.integers(len(erlaubt)))])
                zuege.append(z)
                b, r, e1, e2, info = a_env.step(z)
                haupt_spur.append(_spur(a_env, b, r, e1, e2, info))
                if e1 or e2:
                    break
                beob.append(b.tobytes())
            # B: Hauptlinie mit Sichern an jeder `alle`-ten Entscheidung, Ausspielungen nach dem Laden
            b, info = b_env.reset(options=opt)
            b_spur = []
            for t, z in enumerate(zuege):
                if b.tobytes() != beob[t]:
                    raise AssertionError(f"Kampf {i}: Hauptlinie weicht bei Entscheidung {t} ab")
                if t % args.alle == 0:
                    kennung = b_env.sichern()
                    for j in range(args.m):
                        w = (1_000_003 * (t + 1) + 104_729 * j + i) % (2**31 - 1)
                        # B: laden
                        t0 = time.perf_counter()
                        bl, il = b_env.laden(kennung)
                        b_env.wuerfel = w
                        sp_b = [("start", bl.tobytes(), tuple(il["erlaubt"]))] + _ausspielen(
                            b_env, bl, il, np.random.default_rng([i, t, j]))
                        t_laden += time.perf_counter() - t0
                        # A: nachspielen
                        t0 = time.perf_counter()
                        ba, ia = a_env.reset(options=opt)
                        for zz in zuege[:t]:
                            ba, _, e1, e2, ia = a_env.step(zz)
                        a_env.wuerfel = w
                        sp_a = [("start", ba.tobytes(), tuple(ia["erlaubt"]))] + _ausspielen(
                            a_env, ba, ia, np.random.default_rng([i, t, j]))
                        t_nach += time.perf_counter() - t0
                        proben += 1
                        if sp_a != sp_b:
                            fehler += 1
                            ab = next((x for x in range(min(len(sp_a), len(sp_b))) if sp_a[x] != sp_b[x]), -1)
                            print(f"ABWEICHUNG Kampf {i} (Held: {'held_neu_a' in paar}) Entscheidung {t} Ausspielung {j}: "
                                  f"ab Schritt {ab}, {len(sp_a)} gegen {len(sp_b)}")
                    b, info = b_env.laden(kennung)       # die Hauptlinie geht nach dem Laden weiter
                    b_env.freigeben(kennung)
                b, r, e1, e2, info = b_env.step(z)
                b_spur.append(_spur(b_env, b, r, e1, e2, info))
            if b_spur != haupt_spur:
                fehler += 1
                print(f"ABWEICHUNG Kampf {i}: fortgesetzte Hauptlinie ungleich")
            if args.ausgabe_je_kampf:
                print(f"Kampf {i}: {len(zuege)} Entscheidungen, Proben bisher {proben}, Fehler {fehler}", flush=True)
    finally:
        a_env.close()
        b_env.close()
    print(f"Fassung {args.fassung}: {kaempfe} Kämpfe ({mit_held} mit Held), {proben} Ausspielungen verglichen, "
          f"abweichend {fehler}; Ausspielung nachgespielt {1000 * t_nach / max(1, proben):.1f} ms, "
          f"geladen {1000 * t_laden / max(1, proben):.1f} ms")
    return 1 if fehler else 0


def suche_vergleich(args) -> int:
    from netz import Netz
    from suche import suchen_paket
    if args.fassung == 3:
        sys.path.insert(0, str(WURZEL / "training" / "tests"))
        from test_fassung3 import _doc
        netz = Netz(_doc(3, h=32, c=32, seed=5))
    else:
        netz = Netz(WURZEL / "kern" / "data" / "kampfnetz.json")
    kaempfe = [{"paar": p, "seite": i % 2, "seed": 2000 + i} for i, p in enumerate(_paare(args.kaempfe, args.keim))]
    auftrag = {"k": args.k, "m": args.m, "anteil": args.anteil, "keim": args.keim, "heuristik": "wert", "kaempfe": kaempfe}
    erg = {}
    for zustand in ([False, True] if not args.nur_zustand else [True]):
        t0 = time.perf_counter()
        kz, arr = suchen_paket(netz, {**auftrag, "zustand": zustand})
        erg[zustand] = (kz, arr, time.perf_counter() - t0)
        print(f"zustand={zustand}: {kz['suchzuege']} Suchzüge, {kz['schritte']} Schritte, {erg[zustand][2]:.1f} s", flush=True)
    if len(erg) < 2:
        return 0
    a, b = erg[False][1], erg[True][1]
    gleich = a.keys() == b.keys() and all(np.array_equal(a[k], b[k], equal_nan=(a[k].dtype.kind == "f")) for k in a)
    ka = {k: v for k, v in erg[False][0].items() if k not in ("schritte", "dauer_s")}
    kb = {k: v for k, v in erg[True][0].items() if k not in ("schritte", "dauer_s")}
    gleich = gleich and ka == kb
    print(f"Fassung {args.fassung}, k={args.k} m={args.m} anteil={args.anteil}: Ergebnis {'GLEICH' if gleich else 'UNGLEICH'}; "
          f"Tempo {erg[False][2]:.1f} s -> {erg[True][2]:.1f} s (x{erg[False][2] / max(1e-9, erg[True][2]):.2f})")
    return 0 if gleich else 1


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("modus", choices=["env", "suche"])
    ap.add_argument("--kaempfe", type=int, default=20)
    ap.add_argument("--fassung", type=int, default=2)
    ap.add_argument("--keim", type=int, default=11)
    ap.add_argument("--alle", type=int, default=4, help="env: an jeder n-ten Entscheidung sichern")
    ap.add_argument("--m", type=int, default=2)
    ap.add_argument("--k", type=int, default=3)
    ap.add_argument("--anteil", type=float, default=0.5)
    ap.add_argument("--nur-zustand", action="store_true")
    ap.add_argument("--ausgabe-je-kampf", action="store_true")
    args = ap.parse_args()
    return env_vergleich(args) if args.modus == "env" else suche_vergleich(args)


if __name__ == "__main__":
    raise SystemExit(main())
