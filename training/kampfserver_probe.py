"""Probe und Messung des Kampfservers (L-020).

Startet den kopflosen Godot-Kampfserver (`kern/lernen/kampfserver.gd`), spielt Kämpfe aus
`data/pruefarmeen.json` mit **Zufallszügen unter der Maske** für die Lernseite gegen die Regel `wert` und misst,
was L-020 verlangt: Schritte und Kämpfe je Sekunde eines Prozesses, ungültige Züge (müssen 0 sein), Siegquote des
Zufalls als erste Grundlinie. Dazu zwei Gegenproben des Protokolls: ein Kampf ohne Lernseite läuft ohne einen
einzigen Zug-Austausch durch, und derselbe Seed mit denselben Zügen ergibt denselben Kampf.

  uv run kampfserver_probe.py [--kaempfe 200] [--port 47811] [--beide] [--godot <Pfad zur Konsole>]

Die Godot-Konsole wird gesucht: `--godot`, dann KAMPFKERN_GODOT, dann `werkzeuge/godot/` im Repo, dann `godot` im PATH
oder – in einem git-Worktree – in den Ordnern darüber. Nur Standardbibliothek: die Probe läuft auch ohne `uv sync`.
"""
from __future__ import annotations

import argparse
import json
import random
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from kampfenv.server import PROJEKT, Kampfserver as _Leitung, godot_finden  # noqa: E402


class Kampfserver(_Leitung):
    """Die Leitung aus `kampfenv.server`; die Probe zeigt nur zusätzlich die Bereit-Zeile."""

    def __init__(self, godot, port):
        super().__init__(godot, port)
        print("  " + self.bereit_zeile)


def kampf(server: Kampfserver, paar: dict, seed: int, lernseiten: list, waehler, max_aktionen: int = 600) -> dict:
    """Einen Kampf spielen; `waehler(nachricht) -> Nummer`. Liefert die Schlussnachricht mit Zusätzen."""
    server.senden({"befehl": "reset", "armee_a": paar["a"], "armee_b": paar["b"], "seed": seed,
                   "lernseiten": lernseiten, "gegner": "wert", "max_aktionen": max_aktionen})
    schritte = 0
    zuege = []
    summe = {0: 0.0, 1: 0.0}
    while True:
        n = server.lesen()
        if n["art"] == "zug":
            summe[int(n["seite"])] += float(n["r"])
            aktion = waehler(n)
            zuege.append(aktion)
            server.senden({"befehl": "step", "aktion": aktion})
            schritte += 1
        elif n["art"] == "ende":
            for s, r in n["r"].items():
                summe[int(s)] += float(r)
            n["schritte"] = schritte
            n["zuege"] = zuege
            n["belohnung_client"] = summe
            return n
        else:
            raise SystemExit("Server: " + json.dumps(n, ensure_ascii=False))


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--kaempfe", type=int, default=200)
    ap.add_argument("--port", type=int, default=47811)
    ap.add_argument("--beide", action="store_true", help="beide Seiten ziehen zufällig (Selbstspiel-Leitung prüfen)")
    ap.add_argument("--godot")
    a = ap.parse_args()

    godot = godot_finden(a.godot)
    paare = json.load(open(PROJEKT / "data" / "pruefarmeen.json", encoding="utf-8"))["training"]
    print("== Kampfserver-Probe (L-020) ==")
    server = Kampfserver(godot, a.port)
    fehler = 0
    try:
        info = server.info
        print(f"  Beobachtung Fassung {info['beobachtung_fassung']} mit {info['laenge']} Zahlen, "
              f"Aktionen Fassung {info['aktionen_fassung']} mit {info['aktionen']} Nummern")

        rng = random.Random(1)
        laenge_ok = True

        def zufall(n: dict) -> int:
            nonlocal laenge_ok
            if len(n["b"]) != info["laenge"] or not n["erlaubt"] or max(n["erlaubt"]) >= info["aktionen"]:
                laenge_ok = False
            return rng.choice(n["erlaubt"])

        # Gegenprobe 1: ohne Lernseite kein Zug-Austausch, der Kampf läuft im Server durch
        e0 = kampf(server, paare[8], 7, [], zufall)
        ok = e0["schritte"] == 0 and e0["sieger"] in (0, 1)
        print(f"  {'ok  ' if ok else 'FAIL'} ohne Lernseite: 0 Schritte, Sieger {e0['sieger']} nach {e0['aktionen']} Zügen")
        fehler += 0 if ok else 1

        # Gegenprobe 2: gleicher Seed, gleiche Züge -> gleicher Kampf
        e1 = kampf(server, paare[9], 11, [0], zufall)
        wieder = iter(e1["zuege"])
        e2 = kampf(server, paare[9], 11, [0], lambda n: next(wieder))
        ok = (e1["sieger"], e1["aktionen"], e1["wert"], e1["summe"]) == (e2["sieger"], e2["aktionen"], e2["wert"], e2["summe"])
        print(f"  {'ok  ' if ok else 'FAIL'} gleicher Seed und gleiche Züge: derselbe Kampf ({e1['schritte']} Schritte, Sieger {e1['sieger']})")
        fehler += 0 if ok else 1

        # Gegenprobe 3: eine ungültige Nummer wird gezählt, der Kampf läuft weiter
        e3 = kampf(server, paare[9], 11, [0], lambda n: 9999)
        ok = e3["ungueltig"] == e3["schritte"] > 0
        print(f"  {'ok  ' if ok else 'FAIL'} ungültige Nummern: {e3['ungueltig']} gezählt, Kampf endet trotzdem")
        fehler += 0 if ok else 1

        # Messung
        lernseiten = [0, 1] if a.beide else [0]
        schritte = siege = ungueltig = abbrueche = 0
        belohnung = 0.0
        abweichung = 0.0
        t0 = time.perf_counter()
        for i in range(a.kaempfe):
            e = kampf(server, paare[i % len(paare)], 1000 + i, lernseiten, zufall)
            schritte += e["schritte"]
            ungueltig += e["ungueltig"]
            abbrueche += 1 if e["abgebrochen"] else 0
            siege += 1 if e["sieger"] == 0 else 0
            belohnung += e["belohnung_client"][0]
            abweichung = max(abweichung, abs(e["belohnung_client"][0] - float(e["summe"]["0"])))
        dauer = time.perf_counter() - t0
        print(f"  {a.kaempfe} Kämpfe, {schritte} Schritte in {dauer:.1f} s: {schritte / dauer:.0f} Schritte/s, "
              f"{a.kaempfe / dauer:.1f} Kämpfe/s ({'beide Seiten' if a.beide else 'Seite 0'} zufällig gegen 'wert')")
        print(f"  Siege der Seite 0: {siege} von {a.kaempfe} ({100.0 * siege / a.kaempfe:.1f} %), "
              f"mittlere Belohnung {belohnung / a.kaempfe:+.3f}, Abbrüche {abbrueche}")
        for name, bedingung in [("keine ungültige Aktion unter der Maske", ungueltig == 0),
                                ("Vektorlänge und Nummern wie in der Info", laenge_ok),
                                ("Belohnungen summieren sich beim Client wie im Server", abweichung < 1e-3),
                                ("Durchsatz über 100 Schritte/s", schritte / dauer > 100)]:
            print(f"  {'ok  ' if bedingung else 'FAIL'} {name}")
            fehler += 0 if bedingung else 1
    finally:
        server.schliessen()
    print(f"Kampfserver-Probe: {7 - fehler} von 7 bestanden")
    return 1 if fehler else 0


if __name__ == "__main__":
    sys.exit(main())
