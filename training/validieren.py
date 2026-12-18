"""Validierungsmenge für Entwürfe des Kampfagenten (L-120): vergleicht Modelle gepaart auf gewürfelten Armeen, die weder
im Training noch in der Auswahl noch in einer Rückhaltmenge stehen.

    uv run validieren.py laeufe/a/letzter.zip laeufe/b/letzter.zip [--n 128] [--seeds 4] [--keim 250925]
    uv run validieren.py laeufe/a/letzter.zip laeufe/angreifer/letzter.zip+laeufe/verteidiger/letzter.zip

**Warum:** Welcher Entwurf eines Laufs lohnt, darf nicht der Rückhalt entscheiden – er ist die Abnahme und nie
Wegweiser (ABLAUF.md 6). Diese Menge trägt die Entscheidungen der Entwurfsarbeit: derselbe Würfel wie im Training
(`kampfenv.armeen.Armeewuerfel`), eigener Keim, wörtlich disjunkt zu Trainingspaaren, altem Rückhalt, Auswahlpaaren
(Keim 777) und großer Rückhaltmenge; Kampf-Seeds ab 5001 (Abnahme ab 1001, PPO-Prüfung 1–4, Planer 61000 ff.).

Ein Modell ist eine `.zip` von MaskablePPO oder zwei mit `+` verbunden: das erste spielt den Angreifer, das zweite den
Verteidiger (getrennte Netze je Seite). Je Modell: Siegquote gesamt und je Seite, erhaltener Anteil, Abbrüche. Zwischen
dem ersten und jedem weiteren Modell der gepaarte Vergleich – derselbe Kampf (Paar, Seite, Seed): gewonnen, verloren,
einseitiger Vorzeichentest. Schreibt nichts ins Repository.
"""
from __future__ import annotations

import argparse
import json
import math
import sys
import time
from pathlib import Path

import numpy as np

HIER = Path(__file__).resolve().parent
sys.path.insert(0, str(HIER))

KEIM = 250925
N = 128
SEED_AB = 5001


def paare_bauen(n: int = N, keim: int = KEIM) -> list[dict]:
    """n gewürfelte Paare, wörtlich disjunkt zu allen Mengen, an denen gelernt, gewählt oder abgenommen wird."""
    from kampfenv.armeen import Armeewuerfel
    from kampfenv.server import PROJEKT
    from rueckhalt_bauen import schluessel, verbotene
    tabu, _ = verbotene()
    gross = json.load(open(PROJEKT / "data" / "pruefarmeen_gross.json", encoding="utf-8"))["rueckhalt_gross"]
    tabu |= {schluessel(p) for p in gross}
    w, rng = Armeewuerfel(), np.random.default_rng(keim)
    paare: list[dict] = []
    gesehen: set[str] = set()
    while len(paare) < n:
        p = w(rng)
        k = schluessel(p)
        if k in tabu or k in gesehen:
            continue
        gesehen.add(k)
        paare.append({"name": f"Validierung {len(paare) + 1:03d}", "a": p["a"], "b": p["b"]})
    return paare


def spielen(angabe: str, paare: list[dict], seeds: list[int], env) -> dict[str, tuple[int, float, int]]:
    """Je Kampf (Paar|Seed|Seite): (Sieg, erhaltener Anteil, abgebrochen)."""
    from sb3_contrib import MaskablePPO

    from kampfenv.env import KampfOhneZug
    teile = angabe.split("+")
    modelle = [MaskablePPO.load(HIER / t if not Path(t).is_absolute() else t, device="cpu") for t in teile]
    je_seite = modelle if len(modelle) == 2 else modelle * 2
    aus: dict[str, tuple[int, float, int]] = {}
    for paar in paare:
        for seed in seeds:
            for seite in (0, 1):
                modell = je_seite[seite]
                try:
                    b, info = env.reset(options={"paar": paar, "lernseite": seite, "kampf_seed": int(seed)})
                    fertig = False
                    while not fertig:
                        a, _ = modell.predict(b, action_masks=env.action_masks(), deterministic=True)
                        b, _, e1, e2, info = env.step(int(a))
                        fertig = e1 or e2
                    sieger, wert, anfang, abbruch = info["sieger"], info["wert"], info["anfang"], bool(info["abgebrochen"])
                except KampfOhneZug as e:
                    sieger, wert, abbruch = int(e.ende["sieger"]), e.ende["wert"], bool(e.ende["abgebrochen"])
                    anfang = e.ende.get("anfang", {})
                beg = float(anfang.get(str(seite), 0.0))
                er = min(1.0, float(wert[str(seite)]) / beg) if sieger == seite and beg > 0 else 0.0
                aus[f"{paar['name']}|{seed}|{seite}"] = (int(sieger == seite), er, int(abbruch))
    return aus


def zusammenfassen(folge: dict[str, tuple[int, float, int]]) -> dict:
    def teil(seite: str | None) -> dict:
        w = [v for k, v in folge.items() if seite is None or k.endswith("|" + seite)]
        return {"kaempfe": len(w), "siege": sum(x[0] for x in w), "siegquote": round(sum(x[0] for x in w) / max(1, len(w)), 4),
                "erhalten": round(sum(x[1] for x in w) / max(1, len(w)), 4), "abbrueche": sum(x[2] for x in w)}
    return {"gesamt": teil(None), "angreifer": teil("0"), "verteidiger": teil("1")}


def vergleich(alt: dict, neu: dict, seite: str | None = None) -> dict:
    """Gepaart: Kämpfe, die `neu` gewinnt und `alt` verliert (gewonnen), und umgekehrt; einseitiger Vorzeichentest."""
    g = v = 0
    for k, x in neu.items():
        if seite is not None and not k.endswith("|" + seite):
            continue
        y = alt[k][0]
        g += int(x[0] > y)
        v += int(y > x[0])
    n = g + v
    p = sum(math.comb(n, i) for i in range(g, n + 1)) / 2 ** n if n else 1.0
    return {"gewonnen": g, "verloren": v, "netto": g - v, "p": round(p, 4)}


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("modelle", nargs="+", help="MaskablePPO-.zip, oder Angreifer.zip+Verteidiger.zip")
    ap.add_argument("--n", type=int, default=N)
    ap.add_argument("--seeds", type=int, default=4)
    ap.add_argument("--keim", type=int, default=KEIM)
    ap.add_argument("--gegner", default="wert")
    ap.add_argument("--json", default="", help="Ergebnis zusätzlich als JSON hierhin (z. B. laeufe/validierung_x.json)")
    a = ap.parse_args()
    from kampfenv import KampfEnv
    paare = paare_bauen(a.n, a.keim)
    seeds = list(range(SEED_AB, SEED_AB + a.seeds))
    env = KampfEnv(paare=paare, gegner=a.gegner, max_aktionen=300)
    ergebnisse = {}
    try:
        for angabe in a.modelle:
            t0 = time.perf_counter()
            folge = spielen(angabe, paare, seeds, env)
            z = zusammenfassen(folge)
            ergebnisse[angabe] = {"zusammenfassung": z, "folge": folge}
            g, an, ve = z["gesamt"], z["angreifer"], z["verteidiger"]
            print(f"{angabe}: {g['siege']}/{g['kaempfe']} = {100 * g['siegquote']:.1f} % (Angreifer {100 * an['siegquote']:.1f} %, "
                  f"Verteidiger {100 * ve['siegquote']:.1f} %), erhalten {100 * g['erhalten']:.1f} %, Abbrüche {g['abbrueche']}, "
                  f"{time.perf_counter() - t0:.0f} s", flush=True)
            if len(ergebnisse) > 1:
                erst = ergebnisse[a.modelle[0]]["folge"]
                print(f"   gegen {a.modelle[0]}: gesamt {vergleich(erst, folge)}, Angreifer {vergleich(erst, folge, '0')}, "
                      f"Verteidiger {vergleich(erst, folge, '1')}", flush=True)
    finally:
        env.close()
    if a.json:
        with open(a.json, "w", encoding="utf-8", newline="\n") as f:
            json.dump({"keim": a.keim, "n": a.n, "seeds": seeds, "gegner": a.gegner,
                       "modelle": {k: v["zusammenfassung"] for k, v in ergebnisse.items()}}, f, ensure_ascii=False, indent=1)
    return 0


if __name__ == "__main__":
    sys.exit(main())
