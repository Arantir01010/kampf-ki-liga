"""Prüft eine Einreichung, bevor sie in die Liga darf: Form, Größe, Rechnung, Steckbrief, Rezept, Beinahe-Kopie.

  python liga/einreichung_pruefen.py einreichungen/<github-name>/<netzname>

Braucht nur Python und NumPy, keinen Kampfkern. Ein Netz ist reine Zahlen (JSON) und wird nie als Code ausgeführt.
Ausgang 0 = in Ordnung, 1 = abgelehnt (die Gründe stehen in der Ausgabe).
"""
from __future__ import annotations

import json
import math
import re
import sys
from pathlib import Path

import numpy as np

WURZEL = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(WURZEL / "training"))

from kampfenv.netzrechnung import AKTIONEN, FASSUNGEN, MODULE, aufteilung, laenge, vorwaerts_stapel  # noqa: E402

CHAMPION = WURZEL / "kern" / "data" / "kampfnetz.json"
MAX_BYTES = 5 * 1024 * 1024
MAX_GEWICHTE = 150_000                   # über rund 150 000 Gewichten wird die Rechnung im Spiel zu langsam
NAME = re.compile(r"^[A-Za-z0-9][A-Za-z0-9_.-]{0,63}$")
KOPIE_ABSTAND = 0.01                     # relativer Abstand der Gewichte unter 1 % gilt als Beinahe-Kopie
STECKBRIEF_PFLICHT = ["name", "autor", "ausgangspunkt", "kurzbeschreibung", "lizenz_zugestimmt"]


def gewichte_vektor(doc: dict) -> np.ndarray:
    teile = []
    if int(doc.get("fassung", 1)) == 2:
        for name in MODULE:
            for s in doc["module"][name]:
                teile += [np.asarray(s["w"], np.float64), np.asarray(s["b"], np.float64)]
    else:
        for s in doc["schichten"]:
            teile += [np.asarray(s["w"], np.float64), np.asarray(s["b"], np.float64)]
    return np.concatenate(teile)


def vorwaerts(doc: dict, x: np.ndarray) -> np.ndarray:
    if int(doc.get("fassung", 1)) == 2:
        return vorwaerts_stapel(doc["module"], x)
    a = x
    for k, s in enumerate(doc["schichten"]):
        a = np.asarray(s["w"], np.float64).reshape(s["aus"], s["ein"]) @ a + np.asarray(s["b"], np.float64)
        if k < len(doc["schichten"]) - 1:
            a = np.tanh(a)
    return a


def netz_pruefen(pfad: Path) -> tuple[list[str], dict | None]:
    fehler: list[str] = []
    if not pfad.is_file():
        return [f"{pfad.name} fehlt"], None
    if pfad.stat().st_size > MAX_BYTES:
        return [f"{pfad.name} ist größer als {MAX_BYTES // 1024 // 1024} MB"], None
    try:
        doc = json.loads(pfad.read_text(encoding="utf-8"))
    except (ValueError, UnicodeDecodeError) as e:
        return [f"{pfad.name} ist kein gültiges JSON: {e}"], None
    champion = json.loads(CHAMPION.read_text(encoding="utf-8"))
    if doc.get("aktionen_fassung") != champion.get("aktionen_fassung"):
        fehler.append(f"aktionen_fassung ist {doc.get('aktionen_fassung')!r}, der Kern erwartet {champion.get('aktionen_fassung')!r}")
    # Helden-Stufe 2: der Kern liest die Beobachtung in Fassung 2 und 3 (Fassung 3 nur als Stapelnetz)
    bf = doc.get("beobachtung_fassung")
    if bf not in FASSUNGEN:
        fehler.append(f"beobachtung_fassung ist {bf!r}, der Kern liest {sorted(FASSUNGEN)}")
    if int(doc.get("fassung", -1)) not in (1, 2):
        fehler.append("fassung muss 1 (Perzeptron) oder 2 (Stapelnetz) sein")
    elif bf == 3 and int(doc.get("fassung", -1)) != 2:
        fehler.append("Beobachtung Fassung 3 gibt es nur für das Stapelnetz (fassung 2)")
    if not fehler and int(doc.get("fassung", -1)) == 2:
        try:
            if aufteilung(doc["module"]) != FASSUNGEN[bf]:
                fehler.append(f"Die Breiten des Netzes {aufteilung(doc['module'])} passen nicht zur Beobachtung Fassung {bf} "
                              f"{FASSUNGEN[bf]} (Merkmale je Stapel, globale Zahlen)")
        except (KeyError, TypeError, IndexError) as e:
            fehler.append(f"Module unvollständig: {e}")
    if fehler:
        return fehler, None
    try:
        w = gewichte_vektor(doc)
    except (KeyError, TypeError, ValueError) as e:
        return [f"Schichten unvollständig oder falsch geformt: {e}"], None
    if w.size > MAX_GEWICHTE:
        fehler.append(f"{w.size} Gewichte, erlaubt sind höchstens {MAX_GEWICHTE}")
    if not np.all(np.isfinite(w)):
        fehler.append("Gewichte enthalten NaN oder Unendlich")
    if int(doc.get("gewichte", w.size)) != w.size:
        fehler.append(f"Feld gewichte sagt {doc.get('gewichte')}, gezählt sind {w.size}")
    rng = np.random.default_rng(7)
    try:
        for _ in range(4):
            y = vorwaerts(doc, rng.uniform(-1, 1, laenge(bf)))
            if y.shape != (AKTIONEN,):
                fehler.append(f"Ausgabe hat Form {y.shape}, erwartet ({AKTIONEN},)")
                break
            if not np.all(np.isfinite(y)):
                fehler.append("Ausgabe enthält NaN oder Unendlich")
                break
    except (KeyError, TypeError, ValueError) as e:
        fehler.append(f"Rechnung scheitert: {e}")
    return fehler, doc


def kopie_von(doc: dict, eigener_ordner: Path) -> str:
    """Name eines bekannten Netzes, dem dieses fast gleicht ('' = keins)."""
    w = gewichte_vektor(doc)
    kandidaten = [CHAMPION] + sorted((WURZEL / "einreichungen").glob("*/*/kampfnetz.json"))
    for k in kandidaten:
        if k.parent.resolve() == eigener_ordner.resolve():
            continue
        try:
            v = gewichte_vektor(json.loads(k.read_text(encoding="utf-8")))
        except Exception:
            continue
        if v.shape == w.shape and np.linalg.norm(w - v) <= KOPIE_ABSTAND * max(1e-9, np.linalg.norm(v)):
            return k.parent.relative_to(WURZEL).as_posix()
    return ""


def pruefen(ordner: Path) -> list[str]:
    fehler: list[str] = []
    try:
        rel = ordner.resolve().relative_to((WURZEL / "einreichungen").resolve())
    except ValueError:
        return ["Einreichungen liegen unter einreichungen/<github-name>/<netzname>/"]
    if len(rel.parts) != 2 or not all(NAME.match(p) for p in rel.parts):
        return ["Ordner muss einreichungen/<github-name>/<netzname>/ heißen (Buchstaben, Ziffern, _ . -)"]
    erlaubt = {"kampfnetz.json", "steckbrief.json", "rezept.md", "ergebnis.json"}
    fremd = sorted(p.name for p in ordner.iterdir() if p.name not in erlaubt)
    if fremd:
        fehler.append("nicht erlaubte Dateien: " + ", ".join(fremd) + " (Code gehört in einen eigenen Pull Request)")
    netzfehler, doc = netz_pruefen(ordner / "kampfnetz.json")
    fehler += netzfehler
    sb = ordner / "steckbrief.json"
    if not sb.is_file():
        fehler.append("steckbrief.json fehlt (Vorlage: einreichungen/VORLAGE/steckbrief.json)")
    else:
        try:
            s = json.loads(sb.read_text(encoding="utf-8"))
            for feld in STECKBRIEF_PFLICHT:
                if feld not in s or s[feld] in ("", None):
                    fehler.append(f"steckbrief.json: Feld {feld} fehlt oder ist leer")
            if s.get("lizenz_zugestimmt") is not True:
                fehler.append("steckbrief.json: lizenz_zugestimmt muss true sein (Netz unter CC BY-SA 4.0)")
            if str(s.get("autor", "")).lower() != rel.parts[0].lower():
                fehler.append(f"steckbrief.json: autor ({s.get('autor')}) passt nicht zum Ordner ({rel.parts[0]})")
            if str(s.get("name", "")) != rel.parts[1]:
                fehler.append(f"steckbrief.json: name ({s.get('name')}) passt nicht zum Ordner ({rel.parts[1]})")
        except ValueError as e:
            fehler.append(f"steckbrief.json ist kein gültiges JSON: {e}")
    rz = ordner / "rezept.md"
    if not rz.is_file() or len(rz.read_text(encoding="utf-8").strip()) < 200:
        fehler.append("rezept.md fehlt oder ist kürzer als 200 Zeichen (wie wurde trainiert?)")
    if doc is not None and not netzfehler:
        k = kopie_von(doc, ordner)
        if k:
            fehler.append(f"Beinahe-Kopie von {k} (Gewichte weniger als 1 % entfernt)")
    return fehler


def main() -> int:
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    schlecht = 0
    for arg in sys.argv[1:]:
        ordner = Path(arg)
        fehler = pruefen(ordner)
        if fehler:
            schlecht += 1
            print(f"ABGELEHNT {ordner}:")
            for f in fehler:
                print(f"  - {f}")
        else:
            print(f"IN ORDNUNG {ordner}")
    return 1 if schlecht else 0


if __name__ == "__main__":
    sys.exit(main())
