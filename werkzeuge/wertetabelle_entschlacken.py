"""Macht aus den Regeldaten des Ports die öffentliche Wertetabelle des Kampfkerns.

Behalten werden nur Zahlen, Kennungen und Regelangaben, die der Kampf braucht. Entfernt werden Beschreibungstexte,
übersetzte Anzeigenamen und Verweise auf Grafik- und Spieldateien. Einmalig von Hand gelaufen, als Beleg im Repo:

  python werkzeuge/wertetabelle_entschlacken.py <Ordner mit den Port-Daten> kern/data
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

DATEIEN = ["creatures.json", "heroes.json", "skills.json", "spells.json", "towns.json", "angriffsmuster.json",
           "artifacts.json"]
TEXT_SCHLUESSEL = {"desc", "desc_de", "desc_en", "_description", "bio_de", "beschreibung", "beschreibung_klasse"}
NAME_SCHLUESSEL = {"name_de", "name_en", "name_tt", "spec_de", "spec_en"}
PFAD_SCHLUESSEL = {"_icon128", "_character", "Visual", "MonsterShared", "flybySequence", "PatternAttack", "datei", "shared"}


def _leeren(v):
    """Texte leeren, Form (Liste, Wörterbuch nach Stufe oder Klasse) behalten."""
    if isinstance(v, dict):
        return {k: _leeren(w) for k, w in v.items()}
    if isinstance(v, list):
        return [""] * len(v)
    return ""


def entschlacken(o, eltern_id: str = ""):
    if isinstance(o, dict):
        eigene_id = str(o.get("id") or o.get("_id") or o.get("spec_id") or eltern_id)
        neu = {}
        for k, v in o.items():
            if k in PFAD_SCHLUESSEL or k == "_quelle":
                continue
            if k in TEXT_SCHLUESSEL:
                neu[k] = _leeren(v)
            elif k in NAME_SCHLUESSEL:
                neu[k] = [eigene_id] * len(v) if isinstance(v, list) else eigene_id
            else:
                neu[k] = entschlacken(v, eigene_id)
        return neu
    if isinstance(o, list):
        return [entschlacken(v, eltern_id) for v in o]
    return o


def main() -> int:
    quelle, ziel = Path(sys.argv[1]), Path(sys.argv[2])
    ziel.mkdir(parents=True, exist_ok=True)
    for name in DATEIEN:
        d = json.loads((quelle / name).read_text(encoding="utf-8"))
        if name == "creatures.json":
            for c in d.values():
                if isinstance(c, dict) and "_id" in c:
                    c["_name"] = c["_id"]                       # Anzeigename -> interne Kennung
        if name == "towns.json":
            for t in d.values():
                if isinstance(t, dict):
                    t["name"] = str(t.get("town_id", ""))
                    for b in t.get("buildings", []):
                        b["name"] = str(b.get("id", ""))
        d = entschlacken(d)
        (ziel / name).write_text(json.dumps(d, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
        print(f"{name}: {len(json.dumps(d))} Zeichen")
    return 0


if __name__ == "__main__":
    sys.exit(main())
