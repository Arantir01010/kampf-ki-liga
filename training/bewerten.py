"""Abnahmemessung für einen gelernten Kampfagenten (L-040): Siegquote gegen die Kampf-KI des Ports auf den Prüfarmeen.

  uv run bewerten.py --name lauf1 [--modell bestes.zip] [--gegner wert gierig]
  uv run bewerten.py --politik lehrer          (Gegenprobe: `wert` über Nummern gegen `wert` – soll bei 50 % liegen)
  uv run bewerten.py --politik zufall          (Gegenprobe: der Zufall – soll weit darunter liegen)
  uv run bewerten.py --politik kampfnetz [--datei ../kern/data/kampfnetz.json] [--name lauf1]
                                                (das ausgeschriebene Netz des Ports, in numpy nachgerechnet – L-210)

Jedes Paar wird mit jedem Seed auf beiden Seiten gespielt (siehe kampfenv/bewertung.py): 24 Trainingspaare × 11 Seeds
× 2 Seiten = 528 Kämpfe, 8 Rückhaltpaare × 32 Seeds × 2 Seiten = 512 Kämpfe, seit L-210 dazu die große Rückhaltmenge
`rueckhalt_gross` (128 gewürfelte Paare aus festem Keim, `rueckhalt_bauen.py`) × 4 Seeds × 2 Seiten = 1 024 Kämpfe –
Standardabweichung der Siegquote 1,6 Punkte statt 2,2, und die Paare sind eine Stichprobe der Trainingsverteilung
statt acht handgewählter Begegnungen. Die Seeds beginnen bei 1001 – weder das
Training (gewürfelte Seeds) noch die Auswahl des besten Zwischenstands (Seeds 1 bis 4) hat sie gesehen. Auf dem
**Rückhalt** hat das Netz zudem nie gelernt: andere Kreaturen (erste Aufwertungen), anderes Budget.

Mit `--name` wandert das Ergebnis nach `laeufe/<name>/bericht.json` unter `bewertung` (INV-3: Datum, Zahl der Kämpfe).
Im gestuften Ablauf ruft `ablauf.py abnahme` dieselbe Funktion `messen` – es gibt nur eine Art zu messen.
"""
from __future__ import annotations

import argparse
import json
import os
import sys
from datetime import datetime
from pathlib import Path

HIER = Path(__file__).resolve().parent
SEED_AB = 1001
SEEDS = {"training": 11, "rueckhalt": 32, "rueckhalt_gross": 4}
MENGEN = ["training", "rueckhalt", "rueckhalt_gross"]          # L-210: alle drei werden gemessen und berichtet


def kern_info() -> dict:
    """Die Info-Nachricht des Kampfservers: Fassungen und Größen der Schnittstelle (ein Serverstart, rund eine Sekunde)."""
    from kampfenv.server import Kampfserver
    with Kampfserver() as server:
        return dict(server.info)


def fassung_pruefen(aktionen: int, was: str, aktionen_fassung: int | None = None, beobachtung_fassung: int | None = None) -> None:
    """I-520: ein Netz, das für eine andere Nummerierung oder Beobachtung gelernt wurde, kann der Kern nicht messen --
    lieber eine klare Meldung als ein Formfehler mitten im Kampf. Ein neuer Lauf nach ABLAUF.md erzeugt ein passendes.
    Helden-Stufe 2: Der Kern liest mehrere Fassungen der Beobachtung (`beobachtung_fassungen`)."""
    info = kern_info()
    if beobachtung_fassung is not None and int(beobachtung_fassung) in [int(f) for f in info.get("beobachtung_fassungen", [])]:
        info = dict(info, beobachtung_fassung=int(beobachtung_fassung))
    passt = int(aktionen) == int(info["aktionen"])
    if aktionen_fassung is not None and int(aktionen_fassung) != int(info["aktionen_fassung"]): passt = False
    if beobachtung_fassung is not None and int(beobachtung_fassung) != int(info["beobachtung_fassung"]): passt = False
    if not passt:
        raise SystemExit(f"{was}: {aktionen} Nummern (Nummerierung Fassung {aktionen_fassung}, Beobachtung Fassung {beobachtung_fassung}) "
                         f"passen nicht zum Kern ({info['aktionen']} Nummern, Fassung {info['aktionen_fassung']} / {info['beobachtung_fassung']}). "
                         "Ein Netz aus einer älteren Fassung lässt sich nicht mehr messen -- neuer Lauf nach ABLAUF.md (I-520).")


def politik_bauen(art: str, modellpfad: Path | None = None):
    """(Politik, Lehrername für die Umgebung)."""
    from kampfenv.bewertung import politik_lehrer, politik_modell, politik_zufall
    if art == "modell":
        from sb3_contrib import MaskablePPO
        modell = MaskablePPO.load(modellpfad, device="cpu")
        fassung_pruefen(int(modell.action_space.n), f"Modell {modellpfad}")
        return politik_modell(modell), ""
    if art == "lehrer":
        return politik_lehrer(), "wert"
    if art == "kampfnetz":
        return politik_kampfnetz(modellpfad), ""
    return politik_zufall(7), ""


def politik_kampfnetz(pfad: Path):
    """Das ausgeschriebene Netz (data/kampfnetz.json) als Politik: dieselbe Rechnung wie export_kampfnetz.nachrechnen
    und wie rules/ki_netz.gd – größte Ausgabe unter der Maske. So lässt sich das Netz des Ports auf einer neuen Menge
    messen, auch wenn der Laufordner mit bestes.zip fehlt (L-210)."""
    import numpy as np
    from export_kampfnetz import vorwaerts_dokument
    doc = json.load(open(pfad, encoding="utf-8"))
    # L-120: Perzeptron (Format 1, `schichten`) oder Stapelnetz (Format 2, `module`) -- die Rechnung wählt das Dokument
    ausgang = int(doc["ausgang"]) if "ausgang" in doc else int(doc["schichten"][-1]["aus"])
    fassung_pruefen(ausgang, f"Netz {pfad}", doc.get("aktionen_fassung"), doc.get("beobachtung_fassung"))
    if int(doc.get("beobachtung_fassung", 2)) != 2:                 # Helden-Stufe 2: Umgebungen in der Fassung des Netzes
        os.environ["KAMPF_BEOBACHTUNG"] = str(int(doc["beobachtung_fassung"]))

    def wahl(b, maske, info) -> int:
        return int(np.argmax(np.where(maske, vorwaerts_dokument(doc, b), -np.inf)))
    return wahl


def messen(politik, lehrer: str = "", gegner: list[str] | None = None, mengen: list[str] | None = None,
           seeds_je_paar: int = 0, leise: bool = False, name: str = "", durchgriff: list[str] | None = None) -> list[dict]:
    """Die Abnahmemessung: je Gegner und Menge ein Eintrag (siehe kampfenv.bewertung.bewerte), dazu die Spiegelpaare.
    `durchgriff` (I-520, nur mit `lehrer`): Arten ohne Nummer (faehigkeit, kreaturzauber, bauwerk, gating), die der Server
    als Wahl der Regel ausführt statt der Nummer – misst, was eine Lücke der Nummerierung kostet."""
    from kampfenv import KampfEnv, pruefarmeen
    from kampfenv.bewertung import bewerte, zeile

    messungen = []
    for g in (gegner or ["wert"]):
        for menge in (mengen or MENGEN):
            paare = pruefarmeen(menge)
            n = seeds_je_paar or SEEDS.get(menge, 11)
            env = KampfEnv(paare=paare, gegner=g, max_aktionen=300, lehrer=lehrer, lehrer_durchgriff=durchgriff) if durchgriff else None
            e = bewerte(politik, paare, seeds=list(range(SEED_AB, SEED_AB + n)), gegner=g, lehrer=lehrer, env=env)
            if env is not None:
                env.close()
                e["durchgriff"] = list(durchgriff)
            e["menge"], e["seeds_je_paar"] = menge, n
            spiegel = {str(p.get("name")) for p in paare
                       if json.dumps(p["a"], sort_keys=True) == json.dumps(p["b"], sort_keys=True)}
            if spiegel:
                sk = sum(v["kaempfe"] for k, v in e["je_paar"].items() if k in spiegel)
                ss = sum(v["siege"] for k, v in e["je_paar"].items() if k in spiegel)
                e["spiegelpaare"] = {"kaempfe": sk, "siege": ss, "siegquote": round(ss / max(1, sk), 4)}
            if not leise:
                print(zeile(f"{name} | {g} | {menge}", e), flush=True)
                if spiegel:
                    s = e["spiegelpaare"]
                    print(f"{'':<22} davon Spiegelpaare (dieselbe Armee beidseits): {s['siege']} von {s['kaempfe']} = "
                          f"{100.0 * s['siegquote']:.1f} %", flush=True)
            messungen.append(e)
    return messungen


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--name", default="", help="Lauf unter laeufe/ (für --politik modell)")
    ap.add_argument("--modell", default="bestes.zip")
    ap.add_argument("--politik", choices=["modell", "lehrer", "zufall", "kampfnetz"], default="modell")
    ap.add_argument("--datei", default=str(HIER.parent / "kern" / "data" / "kampfnetz.json"),
                    help="für --politik kampfnetz: das ausgeschriebene Netz")
    ap.add_argument("--gegner", nargs="+", default=["wert"])
    ap.add_argument("--mengen", nargs="+", default=MENGEN)
    ap.add_argument("--seeds", type=int, default=0, help="Seeds je Paar (Vorgabe: 11 für training, 32 für rueckhalt, 4 für rueckhalt_gross)")
    ap.add_argument("--durchgriff", nargs="*", default=None, choices=["faehigkeit", "kreaturzauber", "bauwerk", "gating"],
                    help="nur --politik lehrer (I-520): diese Arten ohne Nummer spielt der Server als Wahl der Regel")
    a = ap.parse_args()

    ordner = HIER / "laeufe" / a.name if a.name else None
    if a.politik == "modell" and ordner is None:
        ap.error("--politik modell braucht --name")
    politik, lehrer = politik_bauen(a.politik, Path(a.datei) if a.politik == "kampfnetz" else (ordner / a.modell if ordner else None))
    ergebnis = {"datum": datetime.now().isoformat(timespec="seconds"), "politik": a.politik,
                "modell": a.modell if a.politik == "modell" else (a.datei if a.politik == "kampfnetz" else ""), "seed_ab": SEED_AB,
                "durchgriff": a.durchgriff or [],
                "messungen": messen(politik, lehrer, a.gegner, a.mengen, a.seeds, name=a.politik + (("+" + "+".join(a.durchgriff)) if a.durchgriff else ""),
                                    durchgriff=a.durchgriff)}
    if ordner is not None and ordner.is_dir():
        p = ordner / "bericht.json"
        bericht = json.load(open(p, encoding="utf-8")) if p.is_file() else {}
        bericht.setdefault("bewertung", []).append(ergebnis)
        with open(p, "w", encoding="utf-8", newline="\n") as f:
            json.dump(bericht, f, ensure_ascii=False, indent=1)
            f.write("\n")
        print(f"→ {p}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
