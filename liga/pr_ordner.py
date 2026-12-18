"""Welcher Einreichungsordner steht in einem Pull Request? Liest die geänderten Dateien (eine je Zeile) von stdin.

  git diff --name-only BASIS...HEAD | python liga/pr_ordner.py <github-name>

Erlaubt ist genau ein Ordner einreichungen/<github-name>/<netzname>/ mit kampfnetz.json, steckbrief.json, rezept.md.
Gibt `ordner=<pfad>` aus (für $GITHUB_OUTPUT) oder bricht mit Ausgang 1 und Begründung ab.
"""
from __future__ import annotations

import sys

ERLAUBT = {"kampfnetz.json", "steckbrief.json", "rezept.md"}


def main() -> int:
    autor = sys.argv[1].lower()
    dateien = [z.strip() for z in sys.stdin if z.strip()]
    fehler, ordner = [], set()
    for d in dateien:
        teile = d.split("/")
        if len(teile) != 4 or teile[0] != "einreichungen" or teile[3] not in ERLAUBT:
            fehler.append(f"{d}: In einer Einreichung sind nur einreichungen/<name>/<netz>/{{kampfnetz.json, steckbrief.json, rezept.md}} erlaubt. Code-Änderungen bitte als eigenen Pull Request.")
            continue
        if teile[1].lower() != autor:
            fehler.append(f"{d}: Der Ordner muss deinen GitHub-Namen tragen ({autor}).")
        ordner.add("/".join(teile[:3]))
    if len(ordner) > 1:
        fehler.append("Bitte nur ein Netz je Pull Request: " + ", ".join(sorted(ordner)))
    if not ordner and not fehler:
        fehler.append("Keine Einreichung gefunden.")
    if fehler:
        print("\n".join(fehler), file=sys.stderr)
        return 1
    print(f"ordner={ordner.pop()}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
