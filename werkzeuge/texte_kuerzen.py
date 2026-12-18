"""Ersetzt lange Meldungstexte im Regelcode (Abenteuerkarte, Dialoge) durch kurze Platzhalter.

Der Kampfkern braucht diese Texte nicht; sie stammen teils aus der Spieloberfläche. Die Formatplatzhalter (%s, %d …)
bleiben in derselben Reihenfolge erhalten, damit der Code weiter übersetzt. Einmalig von Hand gelaufen:

  python werkzeuge/texte_kuerzen.py kern/rules kern/scripts
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

PLATZHALTER = re.compile(r"%(?:%|[-+ 0#]*\d*(?:\.\d+)?[sdfiexXc])")


MINDESTLAENGE = 70


def ersatz(text: str) -> str | None:
    if len(text) < MINDESTLAENGE or " " not in text or text.startswith("res://"):
        return None
    ph = [p for p in PLATZHALTER.findall(text) if p != "%%"]
    return " ".join(["[Text]"] + ph)


def zeile_kuerzen(z: str) -> str:
    """Geht die Zeile Zeichen für Zeichen durch: echte Zeichenketten in "…", Kommentare nach # außerhalb davon."""
    aus, i, n = [], 0, len(z)
    while i < n:
        c = z[i]
        if c == "#":
            aus.append(z[i:])
            break
        if c in "\"'":
            j, inhalt = i + 1, []
            while j < n and z[j] != c:
                if z[j] == "\\" and j + 1 < n:
                    inhalt.append(z[j:j + 2]); j += 2; continue
                inhalt.append(z[j]); j += 1
            text = "".join(inhalt)
            neu = ersatz(text) if c == '"' else None
            aus.append(c + (neu if neu is not None else text) + (c if j < n else ""))
            i = j + 1
            continue
        aus.append(c)
        i += 1
    return "".join(aus)


def main() -> int:
    n = 0
    for ordner in sys.argv[1:]:
        for p in sorted(Path(ordner).glob("*.gd")):
            zeilen = p.read_text(encoding="utf-8").split("\n")
            neu = []
            for z in zeilen:
                if z.lstrip().startswith("#"):
                    neu.append(z)
                    continue
                z2 = zeile_kuerzen(z)
                n += z2 != z
                neu.append(z2)
            p.write_text("\n".join(neu), encoding="utf-8")
    print(f"{n} Zeilen gekürzt")
    return 0


if __name__ == "__main__":
    sys.exit(main())
