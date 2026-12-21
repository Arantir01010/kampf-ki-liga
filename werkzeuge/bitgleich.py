"""Bitgleichheit über Rechner: ein kurzer, fester Prüflauf mit einer Prüfsumme (Anleitung: docs/helden/bitgleich.md).

Die Zentrale verteilt Suchpakete an Arbeitsrechner und vergleicht Ergebnisse doppelt gerechneter Pakete. Das geht nur,
wenn jeder Rechner dieselben Kämpfe Bit für Bit gleich rechnet – Godot (Regelkern, float32-Rechnung, Würfel) und NumPy
(Netz, Argmax, Suche). Dieses Werkzeug rechnet eine feste kleine Menge (rund 1–3 Minuten, ein Kampfserver zur Zeit):

  A  24 Kämpfe ohne Helden (rueckhalt_gross), der Champion `kern/data/kampfnetz.json` gegen `wert`, Beobachtung als
     ungerundetes float32 (Fassung 2) – Hash aller Beobachtungen, Züge, Ende
  B  12 Kämpfe mit Helden aus `Armeewuerfel(helden=True)` (Fertigkeiten, Zauber, Artefakte, Maschinen), Beobachtung
     Fassung 3, die Lernseite spielt den Zug des Lehrers `wert` – Hash aller Beobachtungen, Züge, Ende
  C  ein kleines Suchpaket (zentrale/suche.py, k=2, m=2) mit dem Champion: frische Würfel, NumPy-Rechnung, Suchzüge

Ausgabe: eine Datei mit den Einzelwerten je Kampf und Teil und eine Prüfsumme (sha256 über die Einzelwerte, ohne
Rechnerangaben und Zeiten). Zwei Rechner sind gleich, wenn die Prüfsummen gleich sind; sonst zeigt `--vergleich`, wo.

    python werkzeuge/bitgleich.py --aus bitgleich_RECHNER.json
    python werkzeuge/bitgleich.py --aus bitgleich_neu.json --vergleich docs/helden/bitgleich_referenz.json
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import platform
import subprocess
import sys
import time
from pathlib import Path

import numpy as np

WURZEL = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(WURZEL / "training"))
sys.path.insert(0, str(WURZEL / "zentrale"))

FASSUNG = 1          # Fassung dieses Prüflaufs: eine andere Menge ist ein anderer Prüflauf (Prüfsumme nicht vergleichbar)


def _kaempfe_a() -> list[dict]:
    from kampfenv import pruefarmeen
    paare = pruefarmeen("rueckhalt_gross")
    return [{"paar": paare[(i * 5) % len(paare)], "seite": i % 2, "seed": 9100 + i} for i in range(24)]


def _kaempfe_b() -> list[dict]:
    from kampfenv.armeen import Armeewuerfel
    w = Armeewuerfel(helden=True, helden_anteil=1.0)
    rng = np.random.default_rng(9200)
    return [{"paar": w(rng), "seite": i % 2, "seed": 9200 + i} for i in range(12)]


def _ende(info: dict) -> dict:
    return {"sieger": int(info["sieger"]), "aktionen": int(info["aktionen"]),
            "wert": {k: float(v).hex() for k, v in sorted(info["wert"].items())}}


def teil_a() -> list[dict]:
    from kampfenv import KampfEnv
    from kampfenv.env import KampfOhneZug
    from netz import Netz
    netz = Netz(WURZEL / "kern" / "data" / "kampfnetz.json")
    env = KampfEnv(paare=[], gegner="wert", max_aktionen=300, beobachtung=2)
    aus = []
    try:
        for i, k in enumerate(_kaempfe_a()):
            h, zuege = hashlib.sha256(), []
            try:
                b, info = env.reset(options={"paar": k["paar"], "lernseite": k["seite"], "kampf_seed": k["seed"]})
                while True:
                    h.update(b.tobytes())
                    z = netz.wahl(b, env.action_masks())
                    zuege.append(int(z))
                    b, _, e1, e2, info = env.step(z)
                    if e1 or e2:
                        break
                ende = _ende(info)
            except KampfOhneZug as e:
                ende = {"ohne_zug": int(e.ende["sieger"])}
            aus.append({"nr": i, "beob": h.hexdigest(), "zuege": zuege, **ende})
    finally:
        env.close()
    return aus


def teil_b() -> list[dict]:
    from kampfenv import KampfEnv
    from kampfenv.env import KampfOhneZug
    env = KampfEnv(paare=[], gegner="wert", max_aktionen=300, beobachtung=3, lehrer="wert")
    aus = []
    try:
        for i, k in enumerate(_kaempfe_b()):
            h, zuege = hashlib.sha256(), []
            try:
                b, info = env.reset(options={"paar": k["paar"], "lernseite": k["seite"], "kampf_seed": k["seed"]})
                while True:
                    h.update(b.tobytes())
                    z = int(info.get("lehrer", -1))
                    if z not in info["erlaubt"]:
                        z = int(info["erlaubt"][0])
                    zuege.append(z)
                    b, _, e1, e2, info = env.step(z)
                    if e1 or e2:
                        break
                ende = _ende(info)
            except KampfOhneZug as e:
                ende = {"ohne_zug": int(e.ende["sieger"])}
            aus.append({"nr": i, "beob": h.hexdigest(), "zuege": zuege, **ende})
    finally:
        env.close()
    return aus


def teil_c() -> dict:
    from netz import Netz
    from suche import suchen_paket
    netz = Netz(WURZEL / "kern" / "data" / "kampfnetz.json")
    paare = _kaempfe_a()
    auftrag = {"k": 2, "m": 2, "anteil": 0.25, "keim": 9300, "heuristik": "wert",
               "kaempfe": [{"paar": paare[i]["paar"], "seite": i % 2, "seed": 9300 + i} for i in range(3)]}
    kz, arr = suchen_paket(netz, auftrag)
    return {"suchzuege": int(kz["suchzuege"]), "siege": float(kz["siege"]),
            "arrays": {k: hashlib.sha256(np.ascontiguousarray(v).tobytes()).hexdigest() for k, v in sorted(arr.items())}}


def pruefsumme(ergebnis: dict) -> str:
    kern = {k: ergebnis[k] for k in ("fassung", "a", "b", "c")}
    return hashlib.sha256(json.dumps(kern, sort_keys=True, separators=(",", ":")).encode("utf-8")).hexdigest()


def _rechner() -> dict:
    from kampfenv.server import godot_finden
    cpu = platform.processor()
    if os.name == "nt":
        try:
            cpu = subprocess.run(["powershell", "-NoProfile", "-Command", "(Get-CimInstance Win32_Processor).Name"],
                                 capture_output=True, text=True, timeout=30).stdout.strip() or cpu
        except (OSError, subprocess.SubprocessError):
            pass
    try:
        godot = subprocess.run([str(godot_finden()), "--version"], capture_output=True, text=True, timeout=60).stdout.strip()
    except (OSError, subprocess.SubprocessError, FileNotFoundError):
        godot = "?"
    try:
        stand = subprocess.run(["git", "-C", str(WURZEL), "rev-parse", "--short", "HEAD"], capture_output=True, text=True,
                               timeout=30).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        stand = "?"
    return {"cpu": cpu, "system": platform.platform(), "python": platform.python_version(),
            "numpy": np.__version__, "godot": godot, "stand": stand}


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--aus", required=True, help="Ergebnisdatei (JSON)")
    ap.add_argument("--vergleich", default="", help="Ergebnisdatei eines anderen Rechners")
    a = ap.parse_args()
    t0 = time.perf_counter()
    erg = {"fassung": FASSUNG}
    for name, f in (("a", teil_a), ("b", teil_b), ("c", teil_c)):
        t = time.perf_counter()
        erg[name] = f()
        print(f"Teil {name.upper()}: {time.perf_counter() - t:.0f} s", flush=True)
    summe = pruefsumme(erg)
    erg["pruefsumme"] = summe
    erg["rechner"] = _rechner()
    erg["dauer_s"] = round(time.perf_counter() - t0, 1)
    Path(a.aus).write_text(json.dumps(erg, ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"Prüfsumme: {summe}  ({erg['dauer_s']} s, {erg['rechner']['cpu']})")
    if a.vergleich:
        alt = json.loads(Path(a.vergleich).read_text(encoding="utf-8"))
        if alt.get("fassung") != FASSUNG:
            print(f"Vergleich: andere Fassung des Prüflaufs ({alt.get('fassung')} statt {FASSUNG}) – nicht vergleichbar")
            return 2
        if alt.get("pruefsumme") == summe:
            print(f"Vergleich mit {a.vergleich} ({alt.get('rechner', {}).get('cpu', '?')}): GLEICH")
            return 0
        for t in ("a", "b"):
            anders = [e["nr"] for e, v in zip(erg[t], alt[t]) if e != v]
            if anders:
                print(f"  Teil {t.upper()}: {len(anders)} Kämpfe anders (erste: {anders[:8]})")
        if erg["c"] != alt["c"]:
            print("  Teil C (Suche): anders – " + ", ".join(k for k in erg["c"]["arrays"]
                                                         if erg["c"]["arrays"][k] != alt["c"]["arrays"].get(k)))
        print(f"Vergleich mit {a.vergleich}: UNGLEICH")
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
