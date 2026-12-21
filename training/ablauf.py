"""Der gestufte Lernlauf mit Schranken (L-110): wer einen Kampfagenten trainiert, ruft nur dieses Werkzeug.

  uv run ablauf.py alles       --name lauf2 [--plan standard]     alle Stufen, hält an der ersten gefallenen Schranke
  uv run ablauf.py <stufe>     --name lauf2 [--plan standard]     eine Stufe: umgebung, gegenprobe, sammeln,
                                                                  vortraining, ppo, experte, abnahme
  uv run ablauf.py ppo         --name lauf2 --losgeloest          die lange Stufe als eigener Prozess, der das Ende der
                                                                  Sitzung überlebt; Protokoll in laeufe/lauf2/ppo.log
  uv run ablauf.py experte     --name lauf2 --losgeloest          ebenso die Expertenschleife (L-230), nur in Plänen
                                                                  mit dem Feld "experte"; sonst entfällt die Stufe
  uv run ablauf.py stand       --name lauf2                       wo steht der Lauf? (liest nur)
  uv run ablauf.py alles       --name probe --plan probe          Trockenlauf des ganzen Ablaufs in wenigen Minuten

**Der Gedanke:** Die Stufen *erzeugen Daten* (`laeufe/<name>/bericht.json`), die Schranken *urteilen über Daten*. Die
Schranken stehen mit Grenze, Quelle und Bedeutung im Plan (`plaene/<plan>.json`, versioniert); dieses Werkzeug rechnet
nur nach. So hängt die Güte eines Laufs nicht davon ab, wer ihn fährt:

- Eine Stufe läuft erst, wenn die vorige **mit demselben Plan** bestanden ist (Prüfsumme der Plandatei im Bericht).
- Jeder Befehl ist wiederholbar: was schon bestanden ist, wird übersprungen; ein abgebrochener PPO-Lauf setzt fort.
- Jede Stufe endet mit genau einer Zeile `STUFE <name>: BESTANDEN` oder `STUFE <name>: NICHT BESTANDEN – …`
  (Rückgabewert 0 oder 1; 2 heißt: Vorbedingung fehlt). Was dann zu tun ist, steht in ABLAUF.md – nicht hier raten.
- Die Abnahme misst auf Seeds und Armeen, die das Training nie sah, ordnet das Ergebnis nach fester Regel ein
  (`freigabe`) und schreibt den Bericht als Text (`berichte/<name>.md`). Keine Zahl wird von Hand übertragen.
- `data/kampfnetz.json` wird nur ersetzt, wenn das neue Netz auf dem Rückhalt besser ist als das vorhandene – seit L-210
  auf der großen Rückhaltmenge `rueckhalt_gross` (128 gewürfelte Paare, `rueckhalt_bauen.py`); die Abnahme misst dafür
  auch das vorhandene Netz einmal auf dieser Menge nach, wenn sein Bericht sie noch nicht kennt.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import shutil
import subprocess
import sys
import time
from datetime import datetime
from pathlib import Path
from types import SimpleNamespace

HIER = Path(__file__).resolve().parent
LAEUFE = HIER / "laeufe"
PLAENE = HIER / "plaene"
BERICHTE = HIER / "berichte"
STUFEN = ["umgebung", "gegenprobe", "sammeln", "vortraining", "ppo", "experte", "abnahme"]
PULS_FRISCH_S = 300.0


def stufen_des_plans(plan: dict) -> list[str]:
    """Die Stufen, die dieser Plan kennt: `experte` (L-230) nur, wenn der Plan das Feld hat – alle älteren Pläne
    laufen wie vorher (PPO, dann Abnahme)."""
    return [s for s in STUFEN if s != "experte" or "experte" in plan]


class LaeuftSchon(RuntimeError):
    """Die PPO-Stufe dieses Laufs rechnet gerade (frischer Puls) – ein zweiter Start würde denselben Ordner zerstören."""


# ---------------------------------------------------------------- Plan, Bericht, Urteil
def plan_laden(name: str) -> tuple[dict, str]:
    pfad = PLAENE / f"{name}.json"
    roh = pfad.read_bytes()
    return json.loads(roh.decode("utf-8")), hashlib.sha256(roh.replace(b"\r\n", b"\n")).hexdigest()[:12]


def beobachtung_setzen(plan: dict) -> None:
    """Helden-Stufe 2: `beobachtung` (Plan, oberste Ebene) wählt die Fassung der Beobachtung für alle Umgebungen dieses
    Laufs, auch in Unterprozessen (KampfEnv liest KAMPF_BEOBACHTUNG). Ältere Pläne haben das Feld nicht: Fassung 2."""
    if plan.get("beobachtung") is not None:
        os.environ["KAMPF_BEOBACHTUNG"] = str(int(plan["beobachtung"]))
    else:
        os.environ.pop("KAMPF_BEOBACHTUNG", None)


def bericht_lesen(ordner: Path) -> dict:
    p = ordner / "bericht.json"
    return json.load(open(p, encoding="utf-8")) if p.is_file() else {}


def bericht_schreiben(ordner: Path, bericht: dict) -> None:
    with open(ordner / "bericht.json", "w", encoding="utf-8", newline="\n") as f:
        json.dump(bericht, f, ensure_ascii=False, indent=1)
        f.write("\n")


def urteil(schranke: dict, wert: float) -> tuple[bool, str]:
    art, grenze = schranke["art"], schranke["grenze"]
    if art == "min":
        return wert >= grenze, f"{wert:g} ≥ {grenze:g}" if wert >= grenze else f"{wert:g} < {grenze:g}"
    if art == "max":
        return wert <= grenze, f"{wert:g} ≤ {grenze:g}" if wert <= grenze else f"{wert:g} > {grenze:g}"
    if art == "bereich":
        drin = grenze[0] <= wert <= grenze[1]
        return drin, f"{wert:g} {'in' if drin else 'außerhalb'} [{grenze[0]:g}, {grenze[1]:g}]"
    raise ValueError(f"unbekannte Schrankenart: {art}")


def stufe_abschliessen(ordner: Path, stufe: str, werte: dict, plan: dict, plan_name: str, pruefsumme: str,
                       dauer_s: float, fest: dict | None = None) -> bool:
    """Misst `werte` an den Schranken des Plans, schreibt das Urteil in den Bericht und druckt die Schlusszeile."""
    schranken = dict(fest or {})
    schranken.update(plan.get("schranken", {}).get(stufe, {}))
    zeilen, gefallen = [], []
    for name, schranke in schranken.items():
        if name not in werte:
            zeilen.append({"schranke": name, "wert": None, "bestanden": False, "text": "kein Wert gemessen"})
            gefallen.append(f"{name}: kein Wert gemessen")
            continue
        ok, text = urteil(schranke, float(werte[name]))
        zeilen.append({"schranke": name, "wert": werte[name], "grenze": schranke["grenze"], "art": schranke["art"],
                       "bestanden": ok, "text": text})
        if not ok:
            gefallen.append(f"{name}: {text}")
    bestanden = not gefallen
    bericht = bericht_lesen(ordner)
    bericht.setdefault("stufen", {})[stufe] = {"bestanden": bestanden, "datum": datetime.now().isoformat(timespec="seconds"),
                                                "plan": plan_name, "plan_pruefsumme": pruefsumme,
                                                "dauer_s": round(dauer_s, 1), "schranken": zeilen}
    bericht_schreiben(ordner, bericht)
    for z in zeilen:
        print(f"   {'✓' if z['bestanden'] else '✗'} {z['schranke']}: {z['text']}", flush=True)
    if bestanden:
        print(f"STUFE {stufe}: BESTANDEN", flush=True)
    else:
        print(f"STUFE {stufe}: NICHT BESTANDEN – " + "; ".join(gefallen), flush=True)
        print(f"   Was jetzt zu tun ist, steht in training/ABLAUF.md, Abschnitt 5 („Wenn eine Schranke fällt“), Zeile „{stufe}“.", flush=True)
    return bestanden


def schon_bestanden(ordner: Path, stufe: str, pruefsumme: str) -> bool:
    s = bericht_lesen(ordner).get("stufen", {}).get(stufe, {})
    return bool(s.get("bestanden")) and s.get("plan_pruefsumme") == pruefsumme


def je_million(anzahl: int, zuege: int) -> float:
    return round(1_000_000.0 * anzahl / max(1, zuege), 2)


# ---------------------------------------------------------------- die Stufen
def stufe_umgebung(ordner: Path, plan: dict) -> dict:
    """Ist das Werkzeug gesund? Kampfserver-Probe und (im Standardplan) die pytest-Suite."""
    probe = subprocess.run([sys.executable, str(HIER / "kampfserver_probe.py"), "--kaempfe", "40"], cwd=HIER,
                           capture_output=True, text=True, encoding="utf-8", errors="replace")
    zeile = [z for z in probe.stdout.splitlines() if "bestanden" in z]
    print("   " + (zeile[-1].strip() if zeile else "Kampfserver-Probe: keine Ergebniszeile"), flush=True)
    werte = {"kampfserver_probe": 1 if probe.returncode == 0 else 0}
    fest = {"kampfserver_probe": {"art": "min", "grenze": 1}}
    if plan.get("umgebung", {}).get("pytest", True):
        test = subprocess.run([sys.executable, "-m", "pytest", "-q", "-x"], cwd=HIER, capture_output=True, text=True,
                              encoding="utf-8", errors="replace")
        schluss = [z for z in test.stdout.splitlines() if " passed" in z or " failed" in z or " error" in z]
        print("   pytest: " + (schluss[-1].strip() if schluss else "keine Ergebniszeile"), flush=True)
        werte["pytest"] = 1 if test.returncode == 0 else 0
        fest["pytest"] = {"art": "min", "grenze": 1}
    return {"werte": werte, "fest": fest}


def stufe_gegenprobe(ordner: Path, plan: dict) -> dict:
    """Misst der Harness richtig? Der Lehrer über Nummern liegt bei 50 %, der Zufall weit darunter."""
    from bewerten import messen, politik_bauen
    n = int(plan.get("abnahme", {}).get("seeds_je_paar", 0))
    ergebnis = {}
    for art in ["lehrer", "zufall"]:
        politik, lehrer = politik_bauen(art)
        ergebnis[art] = messen(politik, lehrer, ["wert"], ["training"], n, name=art)[0]
    bericht = bericht_lesen(ordner)
    bericht["gegenprobe"] = {"datum": datetime.now().isoformat(timespec="seconds"),
                             **{art: {k: e[k] for k in ["kaempfe", "siege", "siegquote", "abbrueche", "ungueltig", "je_seite"]}
                                for art, e in ergebnis.items()}}
    bericht_schreiben(ordner, bericht)
    return {"werte": {"lehrer_siegquote": ergebnis["lehrer"]["siegquote"], "zufall_siegquote": ergebnis["zufall"]["siegquote"],
                      "ungueltig": ergebnis["lehrer"]["ungueltig"] + ergebnis["zufall"]["ungueltig"]}}


def stufe_sammeln(ordner: Path, plan: dict) -> dict:
    import lernen_ppo
    if not ((ordner / "lehrerdaten.npz").is_file() and "sammeln" in bericht_lesen(ordner)):
        # L-290: `armeen` (Plan, oberste Ebene) – Helden und Köder im Armeewürfel; ältere Pläne haben es nicht
        lernen_ppo.sammeln(SimpleNamespace(**plan["sammeln"], armeen=plan.get("armeen")), ordner)
    s = bericht_lesen(ordner)["sammeln"]
    return {"werte": {"zuege_anteil": round(s["zuege"] / plan["sammeln"]["proben"], 4),
                      "haenger_je_million": je_million(int(s.get("haenger", 0)), int(s["zuege"]))}}


def netz_felder(plan: dict) -> dict:
    """L-250: Gerät und Netzbreiten aus dem Plan (oberste Ebene). Ältere Pläne haben die Felder nicht – dann CPU und das
    Netz des Ports, wie bisher."""
    return {"geraet": plan.get("geraet", "cpu"), "stapel_netz": plan.get("stapel_netz"),
            "forschung": bool(plan.get("forschung", False))}


def stufe_vortraining(ordner: Path, plan: dict) -> dict:
    import lernen_ppo
    if not ((ordner / "vortraining.zip").is_file() and "vortraining" in bericht_lesen(ordner)):
        # L-120: `netz` (Plan, oberste Ebene) wählt das Politiknetz für Vortraining und PPO: "mlp" (Vorgabe) oder "stapel"
        lernen_ppo.vortraining(SimpleNamespace(**plan["vortraining"], netz=plan.get("netz", "mlp"), **netz_felder(plan)), ordner)
    bericht = bericht_lesen(ordner)
    if "nachahmer" not in bericht["vortraining"]:
        from sb3_contrib import MaskablePPO

        from kampfenv import pruefarmeen
        from kampfenv.bewertung import bewerte, politik_modell, zeile
        modell = MaskablePPO.load(ordner / "vortraining.zip", device="cpu")
        e = bewerte(politik_modell(modell), pruefarmeen("training"), seeds=plan["ppo"]["pruef_seeds"], gegner="wert")
        print("   " + zeile("Nachahmer gegen wert", e), flush=True)
        bericht = bericht_lesen(ordner)
        bericht["vortraining"]["nachahmer"] = {k: e[k] for k in ["kaempfe", "siege", "siegquote", "erhalten", "abbrueche", "ungueltig"]}
        bericht_schreiben(ordner, bericht)
    v = bericht["vortraining"]
    return {"werte": {"uebereinstimmung": v["verlauf"][-1]["treffer"], "nachahmer_siegquote": v["nachahmer"]["siegquote"]}}


def stufe_ppo(ordner: Path, plan: dict) -> dict:
    import lernen_ppo
    p = plan["ppo"]
    fertig = int(bericht_lesen(ordner).get("ppo", {}).get("schritte", 0)) >= int(p["schritte"])
    puls = ordner / "puls.json"
    if not fertig and puls.is_file():
        stand_puls = json.load(open(puls, encoding="utf-8"))
        if time.time() - float(stand_puls["zeit"]) < PULS_FRISCH_S and int(stand_puls["schritte"]) < int(stand_puls["ziel"]):
            raise LaeuftSchon(f"PPO läuft bereits ({stand_puls['schritte']} von {stand_puls['ziel']} Schritten, letzter Puls vor "
                              f"{time.time() - float(stand_puls['zeit']):.0f} s). Nicht ein zweites Mal starten – warten und mit "
                              f"'uv run ablauf.py stand --name {ordner.name}' nachsehen.")
    if not fertig:
        a = SimpleNamespace(von="", ohne_vortraining=False, fortsetzen=(ordner / "letzter.zip").is_file(),
                            netz=plan.get("netz", "mlp"), armeen=plan.get("armeen"), **netz_felder(plan), **p)
        lernen_ppo.ppo(a, ordner)
    b = bericht_lesen(ordner)["ppo"]
    letzte = b["verlauf"][-1] if b.get("verlauf") else {"abbrueche": 0, "kaempfe": 1}
    return {"werte": {"schritte_anteil": round(min(1.0, b["schritte"] / p["schritte"]), 4),
                      "haenger_je_million": je_million(int(b.get("haenger", 0)), int(b["schritte"])),
                      "abbrueche_anteil": round(letzte["abbrueche"] / max(1, letzte["kaempfe"]), 4)}}


def experte_lernparameter(lp: dict) -> dict:
    """Einstellungen von `expertenschleife.lernen` aus dem Plan-Feld experte.lernen. `ziel` ist "hart" (Vorgabe, wie
    bisher: bester Zug bei Vorsprung, sonst der des Netzes) oder "weich" (Netz × exp(beta · (Sieg + lam · Rest)) über
    die Kandidaten, Recherche zu Trainings-Plateaus); `beta` und `lam` gelten nur für das weiche Ziel."""
    ziel = str(lp.get("ziel", "hart"))
    if ziel not in ("hart", "weich"):
        raise ValueError(f"experte.lernen.ziel muss 'hart' oder 'weich' sein, nicht {ziel!r}")
    return {"marge": float(lp.get("marge", 0.25)), "marge_rest": float(lp.get("marge_rest", 0.05)),
            "kl": float(lp.get("kl", 1.0)), "lernrate": float(lp.get("lernrate", 3e-5)),
            "epochen": int(lp.get("epochen", 4)), "stapel": int(lp.get("stapel", 256)),
            "ziel": ziel, "beta": float(lp.get("beta", 8.0)), "lam": float(lp.get("lam", 1.0))}


def stufe_experte(ordner: Path, plan: dict) -> dict:
    """Die Expertenschleife (L-230, `expertenschleife.py`): `runden` Mal Suchzüge mit frischen Würfeln auf dem
    Armeewürfel des Trainings sammeln und das Netz darauf nachlernen. Beginnt beim besten PPO-Stand (`bestes.zip`, bleibt
    als `ppo_bestes.zip` liegen), jede Runde sucht mit dem Stand der vorigen; der letzte Stand wird `bestes.zip` – ihn
    misst die Abnahme. Setzt nach einem Abbruch bei der ersten Runde ohne `experte/nach_r<n>.zip` fort."""
    import threading

    import expertenschleife as ex
    p = plan["experte"]
    lp = p.get("lernen", {})
    unter = ordner / "experte"
    unter.mkdir(exist_ok=True)
    start = ordner / "ppo_bestes.zip"
    if not start.is_file():
        shutil.copyfile(ordner / "bestes.zip", start)
    runden = int(p["runden"])
    puls = ordner / "experte_puls.json"
    lage = {"runde": 0}
    halt = threading.Event()

    def pulsen() -> None:
        while True:
            with open(puls, "w", encoding="utf-8") as f:
                json.dump({"zeit": time.time(), "runde": lage["runde"], "runden": runden}, f)
            if halt.wait(60.0):
                return

    if puls.is_file():
        alt = json.load(open(puls, encoding="utf-8"))
        if time.time() - float(alt["zeit"]) < PULS_FRISCH_S and int(alt["runde"]) < int(alt["runden"]):
            raise LaeuftSchon(f"Die Expertenschleife läuft bereits (Runde {int(alt['runde']) + 1} von {alt['runden']}). Nicht ein "
                              f"zweites Mal starten – warten und mit 'uv run ablauf.py stand --name {ordner.name}' nachsehen.")
    waechter = threading.Thread(target=pulsen, daemon=True)
    waechter.start()
    modell = start
    fertig = 0
    try:
        for r in range(runden):
            lage["runde"] = r
            ziel = unter / f"nach_r{r}.zip"
            if not ziel.is_file():
                if not (unter / f"suche_{r}.npz").is_file():
                    print(f"   Runde {r + 1} von {runden}: Suchzüge sammeln mit {modell.name}", flush=True)
                    ex.sammeln(SimpleNamespace(ordner=str(unter), name="", runde=r, kaempfe=int(p["kaempfe"]),
                                               anteil=float(p["anteil"]), k=int(p["k"]), m=int(p["m"]),
                                               prozesse=int(p["prozesse"]), modell=str(modell),
                                               armeen=plan.get("armeen")))
                print(f"   Runde {r + 1} von {runden}: nachlernen", flush=True)
                # Plan-Feld lernen.ab: "start" = jede Runde vom PPO-Stand aus auf allen Suchzügen (L-230: so hob es die
                # Validierung), "letzter" = vom Stand der vorigen Runde aus
                basis = start if lp.get("ab", "letzter") == "start" else modell
                ex.lernen(SimpleNamespace(ordner=str(unter), name="", modell=str(basis), ausgabe=ziel.name,
                                          **experte_lernparameter(lp)))
            modell = ziel
            fertig += 1
    finally:
        lage["runde"] = runden if fertig == runden else lage["runde"]
        halt.set()
        waechter.join(5.0)
        with open(puls, "w", encoding="utf-8") as f:
            json.dump({"zeit": time.time(), "runde": lage["runde"], "runden": runden}, f)
    shutil.copyfile(modell, ordner / "bestes.zip")
    log = [json.loads(z) for z in open(unter / "sammeln.log", encoding="utf-8") if z.strip()] if (unter / "sammeln.log").is_file() else []
    suchzuege = sum(int(e["suchzuege"]) for e in log)
    bericht = bericht_lesen(ordner)
    bericht["experte"] = {"datum": datetime.now().isoformat(timespec="seconds"), "runden": runden, "fertig": fertig,
                          "sammeln": log, "einstellungen": p}
    bericht_schreiben(ordner, bericht)
    return {"werte": {"runden_anteil": round(fertig / max(1, runden), 4),
                      "suchzuege_je_kampf": round(suchzuege / max(1, sum(int(e["kaempfe"]) for e in log)), 2),
                      "anders_anteil": round(sum(int(e["anders"]) for e in log) / max(1, suchzuege), 4)}}


def lehrerschwelle(latte: dict, kaempfe: int) -> float:
    """Die Schwelle „gesichert besser als der Lehrer": fest (Zahl im Plan) oder seit L-210 `"2sigma"` – 50 % plus zwei
    Standardabweichungen der Siegquote bei dieser Zahl von Kämpfen, sqrt(0,25 / N): 528 Kämpfe → 54,4 %, 1024 → 53,1 %."""
    b = latte["besser_als_lehrer"]
    if b == "2sigma":
        return 0.5 + 2.0 * (0.25 / max(1, int(kaempfe))) ** 0.5
    return float(b)


def einordnen(messungen: list[dict], latte: dict, mengen: list[str] | None = None) -> tuple[str, str]:
    """Die feste Regel der Abnahme. Es zählt der Gegner `wert`, und es zählt die schwächste der zählenden Mengen
    (`mengen`, seit L-210 im Plan `abnahme.freigabe_mengen`: training und rueckhalt_gross; ohne Angabe alle gemessenen).
    Andere gemessene Mengen stehen nachrichtlich im Text."""
    wert = [m for m in messungen if m["gegner"] == "wert"]
    zaehlend = [m for m in wert if not mengen or m["menge"] in mengen] or wert
    namen = {m["menge"] for m in zaehlend}
    text = ", ".join(f"{m['menge']} {100 * m['siegquote']:.1f} %" + ("" if m["menge"] in namen else " (nachrichtlich)") for m in wert)
    if all(m["siegquote"] >= latte["siegquote"] for m in zaehlend):
        return "erreicht", f"gegen wert: {text} – alle zählenden Mengen über der Latte von {100 * latte['siegquote']:.0f} %"
    schwellen = ", ".join(f"{m['menge']} {100 * lehrerschwelle(latte, m.get('kaempfe', 512)):.1f} %" for m in zaehlend)
    if all(m["siegquote"] >= lehrerschwelle(latte, m.get("kaempfe", 512)) for m in zaehlend):
        return "besser_als_lehrer", (f"gegen wert: {text} – über dem Lehrer (50 % plus zwei Standardabweichungen: {schwellen}), "
                                     f"aber unter der Latte von {100 * latte['siegquote']:.0f} %")
    return "unter_der_latte", (f"gegen wert: {text} – nicht gesichert besser als der Lehrer (Schwellen {schwellen}; "
                               f"Latte {100 * latte['siegquote']:.0f} %)")


def stufe_abnahme(ordner: Path, plan: dict, plan_name: str, pruefsumme: str) -> dict:
    if plan.get("forschung"):
        # L-250: ein Forschungsplan (Netz über der Grenze aus L-080) kommt nie in den Port – gemessen wird mit
        # `bewerten.py --name <lauf>`, die Abnahme mit Export und Ersetzen entfällt
        raise LaeuftSchon(f"der Plan {plan_name} ist ein Forschungsplan (Feld \"forschung\", L-250) – keine Abnahme; "
                          f"messen mit: uv run bewerten.py --name {ordner.name} --gegner wert gierig")
    from bewerten import SEED_AB, messen, politik_bauen
    from export_kampfnetz import ZIEL, exportieren
    ab = plan["abnahme"]
    politik, _ = politik_bauen("modell", ordner / "bestes.zip")
    mengen = list(ab.get("mengen", ["training", "rueckhalt"]))
    messungen = messen(politik, "", ab["gegner"], mengen, int(ab.get("seeds_je_paar", 0)), name="bestes.zip")
    freigabe, grund = einordnen(messungen, plan["latte"], ab.get("freigabe_mengen"))
    if not plan.get("nur_probe"):
        bestand_nachmessen(ZIEL, mengen, int(ab.get("seeds_je_paar", 0)), json.load(open(ordner / "kampfnetz.json", encoding="utf-8"))
                           if (ordner / "kampfnetz.json").is_file() else None)
    bericht = bericht_lesen(ordner)
    bericht.setdefault("bewertung", []).append({"datum": datetime.now().isoformat(timespec="seconds"), "politik": "modell",
                                                 "modell": "bestes.zip", "seed_ab": SEED_AB, "messungen": messungen})
    bericht["freigabe"] = {"stufe": freigabe, "grund": grund}
    bericht_schreiben(ordner, bericht)
    print(f"   Einordnung: {freigabe} – {grund}", flush=True)
    werte = {"kaempfe_je_menge": min(m["kaempfe"] for m in messungen), "ungueltig": sum(m["ungueltig"] for m in messungen)}
    try:
        e = exportieren(ordner, "bestes.zip", ordner / "kampfnetz.json", int(ab.get("lagen_nachrechnen", 2000)), True, freigabe)
        werte["nachgerechnet_anteil"] = round(e["nachgerechnet"]["gleiche_nummer"] / max(1, e["nachgerechnet"]["lagen"]), 4)
        werte["gewichte"] = e["gewichte"]
    except RuntimeError as fehler:
        print("   Export: " + str(fehler), flush=True)
        werte["nachgerechnet_anteil"] = 0.0
    summen = {s.get("plan_pruefsumme") for name, s in bericht_lesen(ordner).get("stufen", {}).items() if name != "abnahme"}
    werte["plan_unveraendert"] = 1 if summen == {pruefsumme} else 0
    return {"werte": werte, "freigabe": freigabe, "ziel": ZIEL}


def quote_im_dokument(doc: dict, menge: str) -> float:
    """Siegquote gegen `wert` auf `menge` aus dem Bericht eines ausgeschriebenen Netzes (Abnahme oder Nachmessung), sonst -1."""
    b = doc.get("bericht", {})
    for m in list(b.get("bewertung", {}).get("messungen", [])) + list(b.get("bewertung_gross", {}).get("messungen", [])):
        if m.get("gegner") == "wert" and m.get("menge") == menge:
            return float(m["siegquote"])
    return -1.0


def fassung_passt(alt: dict, neu: dict) -> bool:
    """I-520: gleiche Nummerierung und Beobachtung? Sonst kann der Kern das alte Netz nicht mehr laden, und ein Vergleich
    der Siegquoten wäre einer zwischen einem spielbaren und einem toten Netz."""
    for k in ["aktionen_fassung", "beobachtung_fassung"]:
        a, n = alt.get(k), neu.get(k)
        if a is not None and n is not None and int(a) != int(n):
            return False
    return True


def bestand_nachmessen(ziel: Path, mengen: list[str], seeds_je_paar: int = 0, neu: dict | None = None) -> None:
    """L-210: Kennt der Bericht des vorhandenen Netzes die große Rückhaltmenge noch nicht, misst die Abnahme es dort nach
    (dieselbe Messung, numpy-Rechnung wie rules/ki_netz.gd) und schreibt das Ergebnis als `bericht.bewertung_gross` in
    die Datei – so vergleicht `netz_einsetzen` beide Netze auf derselben Menge. Die Gewichte bleiben unangetastet."""
    if "rueckhalt_gross" not in mengen or not ziel.is_file():
        return
    doc = json.load(open(ziel, encoding="utf-8"))
    if quote_im_dokument(doc, "rueckhalt_gross") >= 0:
        return
    if neu is None:
        # Das neue Netz ist zu diesem Zeitpunkt noch nicht ausgeschrieben (Export folgt nach der Messung): die Fassungen
        # des Kerns sagt der Kampfserver selbst.
        from bewerten import kern_info
        info = kern_info()
        neu = {"aktionen_fassung": info["aktionen_fassung"], "beobachtung_fassung": info["beobachtung_fassung"]}
    if not fassung_passt(doc, neu):
        print(f"   Bestand: das vorhandene Netz ({doc.get('bericht', {}).get('lauf', '?')}) hat Nummerierung Fassung "
              f"{doc.get('aktionen_fassung')} / Beobachtung {doc.get('beobachtung_fassung')} -- der Kern lädt es nicht mehr, keine Nachmessung", flush=True)
        return
    from bewerten import SEED_AB, messen, politik_bauen
    print(f"   Bestand: das vorhandene Netz ({doc.get('bericht', {}).get('lauf', '?')}) kennt rueckhalt_gross noch nicht – nachmessen", flush=True)
    politik, _ = politik_bauen("kampfnetz", ziel)
    messungen = messen(politik, "", ["wert"], ["rueckhalt_gross"], seeds_je_paar, name="bestand")
    doc.setdefault("bericht", {})["bewertung_gross"] = {
        "datum": datetime.now().isoformat(timespec="seconds"), "seed_ab": SEED_AB, "quelle": "ablauf.py abnahme, Nachmessung L-210",
        "messungen": [{k: m[k] for k in ["gegner", "menge", "kaempfe", "siege", "siegquote", "erhalten", "abbrueche", "je_seite"]}
                      for m in messungen]}
    with open(ziel, "w", encoding="utf-8", newline="\n") as f:
        json.dump(doc, f, ensure_ascii=False, separators=(",", ":"))
        f.write("\n")


def netz_einsetzen(ordner: Path, ziel: Path) -> str:
    """Setzt `laeufe/<name>/kampfnetz.json` nach `data/` – nur, wenn es auf dem Rückhalt besser ist als das vorhandene:
    seit L-210 auf `rueckhalt_gross`, sobald beide Berichte die Menge kennen, sonst auf dem alten `rueckhalt`."""
    neu = json.load(open(ordner / "kampfnetz.json", encoding="utf-8"))
    # Der Zielordner (laeufe/export/) fehlt in einem frischen Klon: anlegen statt beim Schreiben abzustürzen (champ1)
    ziel.parent.mkdir(parents=True, exist_ok=True)
    if ziel.is_file():
        alt = json.load(open(ziel, encoding="utf-8"))
        if not fassung_passt(alt, neu):
            # I-520: ein Netz einer älteren Fassung kann der Kern nicht mehr laden -- es zählt nicht als Bestand.
            ziel.write_bytes((ordner / "kampfnetz.json").read_bytes())
            return (f"data/kampfnetz.json ersetzt: das vorhandene Netz ({alt.get('bericht', {}).get('lauf', '?')}) hatte Nummerierung Fassung "
                    f"{alt.get('aktionen_fassung')} / Beobachtung {alt.get('beobachtung_fassung')}, das neue {neu.get('aktionen_fassung')} / "
                    f"{neu.get('beobachtung_fassung')} wie der Kern; Freigabe {neu.get('freigabe')}")
        menge = "rueckhalt_gross" if min(quote_im_dokument(alt, "rueckhalt_gross"), quote_im_dokument(neu, "rueckhalt_gross")) >= 0 else "rueckhalt"
        if quote_im_dokument(alt, menge) >= quote_im_dokument(neu, menge):
            return (f"data/kampfnetz.json bleibt: das vorhandene Netz ({alt.get('bericht', {}).get('lauf', '?')}) hat auf {menge} "
                    f"{100 * quote_im_dokument(alt, menge):.1f} %, dieses {100 * quote_im_dokument(neu, menge):.1f} %")
    else:
        menge = "rueckhalt_gross" if quote_im_dokument(neu, "rueckhalt_gross") >= 0 else "rueckhalt"
    ziel.write_bytes((ordner / "kampfnetz.json").read_bytes())
    return f"data/kampfnetz.json ersetzt: {menge} {100 * quote_im_dokument(neu, menge):.1f} %, Freigabe {neu.get('freigabe')}"


# ---------------------------------------------------------------- Bericht als Text
def bericht_text(ordner: Path, plan_name: str, pruefsumme: str, einsatz: str) -> str:
    b = bericht_lesen(ordner)
    tag = datetime.now().strftime("%d.%m.%Y")
    hw = b.get("hardware", {})
    z = [f"# Lernlauf `{ordner.name}` – Bericht", "",
         f"_Erzeugt von `ablauf.py abnahme` am {tag}. Nicht von Hand ändern: jede Zahl stammt aus "
         f"`training/laeufe/{ordner.name}/bericht.json` (unversioniert, INV-9)._", "",
         f"- **Plan:** `plaene/{plan_name}.json`, Prüfsumme `{pruefsumme}`",
         f"- **Hardware:** {hw.get('cpu', '?')}, {hw.get('kerne_logisch', '?')} logische Kerne, torch {hw.get('torch', '?')} auf {hw.get('geraet', '?')}",
         f"- **Freigabe:** **{b.get('freigabe', {}).get('stufe', '?')}** – {b.get('freigabe', {}).get('grund', '')}",
         f"- **Netz im Port:** {einsatz}", "", "## Stufen", "", "| Stufe | Urteil | Dauer | Schranken |", "|---|---|---|---|"]
    for stufe in STUFEN:
        s = b.get("stufen", {}).get(stufe)
        if s:
            schranken = "; ".join(f"{x['schranke']}: {x['text']}" for x in s["schranken"])
            z.append(f"| {stufe} | {'bestanden' if s['bestanden'] else '**nicht bestanden**'} | {s['dauer_s'] / 60:.1f} min | {schranken} |")
    if b.get("bewertung"):
        letzte = b["bewertung"][-1]
        z += ["", f"## Abnahmemessung [Messung {tag}]", "",
              f"Modell `{letzte['modell']}`, Seeds ab {letzte['seed_ab']} (vom Training und von der Auswahl des besten Stands nie gesehen), "
              "jedes Paar auf beiden Seiten. 50 % heißt: so gut wie der Gegner.", "",
              "| Gegner | Menge | Kämpfe | Siege | Siegquote | als Angreifer | als Verteidiger | erhalten | Abbrüche |", "|---|---|---|---|---|---|---|---|---|"]
        for m in letzte["messungen"]:
            z.append(f"| {m['gegner']} | {m['menge']} | {m['kaempfe']} | {m['siege']} | **{100 * m['siegquote']:.1f} %** | "
                     f"{100 * m['je_seite']['0']['siegquote']:.1f} % | {100 * m['je_seite']['1']['siegquote']:.1f} % | "
                     f"{100 * m['erhalten']:.1f} % | {m['abbrueche']} |")
    g = b.get("gegenprobe")
    if g:
        z += ["", f"Gegenprobe desselben Harness [Messung {g['datum'][:10]}]: Lehrer über Nummern {100 * g['lehrer']['siegquote']:.1f} % "
              f"auf {g['lehrer']['kaempfe']} Kämpfen, Zufall {100 * g['zufall']['siegquote']:.1f} % auf {g['zufall']['kaempfe']}."]
    if "sammeln" in b and "vortraining" in b:
        s, v = b["sammeln"], b["vortraining"]
        z += ["", "## Lehrerdaten und Vortraining", "",
              f"- {s['zuege']} Züge aus {s['kaempfe']} Kämpfen in {s['dauer_s'] / 60:.1f} min, Lehrer `{s['lehrer']}`, ε = {s['epsilon']}, Armeen: {s['armeen']}",
              f"- Netz {v['netz']} mit {v['gewichte_politik']} Gewichten, {v['epochen']} Epochen in {v['dauer_s'] / 60:.1f} min: "
              f"Übereinstimmung mit dem Lehrer {100 * v['verlauf'][-1]['treffer']:.1f} %"]
        if "nachahmer" in v:
            z.append(f"- Der Nachahmer allein gegen `wert`: {100 * v['nachahmer']['siegquote']:.1f} % auf {v['nachahmer']['kaempfe']} Kämpfen")
    if "ppo" in b:
        p = b["ppo"]
        z += ["", "## PPO", "",
              f"- {p['schritte']} Schritte mit {p['umgebungen']} Umgebungen gegen `{p['gegner']}` in {p['dauer_s'] / 60:.0f} min "
              f"({p['schritte_je_s']:.0f} Schritte/s), Hänger: {p.get('haenger', 0)}",
              f"- Einstellungen: {json.dumps(p['einstellungen'], ensure_ascii=False)}", "",
              f"Verlauf auf den Trainingspaaren (Seeds {p['pruef_seeds']}, beide Seiten) – danach wurde `bestes.zip` gewählt:", "",
              "| Schritte | Siegquote | Angreifer | Verteidiger | erhalten | Abbrüche |", "|---|---|---|---|---|---|"]
        for e in p["verlauf"]:
            z.append(f"| {e['schritte']} | {100 * e['siegquote']:.1f} % | {100 * e['angreifer']:.1f} % | {100 * e['verteidiger']:.1f} % | "
                     f"{100 * e.get('erhalten', 0):.1f} % | {e['abbrueche']} |")
    return "\n".join(z) + "\n"


# ---------------------------------------------------------------- Stand
def stand(ordner: Path) -> int:
    b = bericht_lesen(ordner)
    print(f"== Stand von {ordner.name} ==")
    for stufe in STUFEN:
        s = b.get("stufen", {}).get(stufe)
        if s is None and stufe == "experte" and not (ordner / "experte").is_dir():
            continue                                   # Plan ohne Expertenschleife (L-230)
        if s is None:
            print(f"   {stufe:<12} offen")
        else:
            print(f"   {stufe:<12} {'BESTANDEN' if s['bestanden'] else 'NICHT BESTANDEN'}  ({s['datum']}, Plan {s['plan']} {s['plan_pruefsumme']})")
            for x in s["schranken"]:
                if not x["bestanden"]:
                    print(f"      ✗ {x['schranke']}: {x['text']}")
    puls = ordner / "puls.json"
    if puls.is_file():
        p = json.load(open(puls, encoding="utf-8"))
        alter = time.time() - float(p["zeit"])
        fertig = int(p["schritte"]) >= int(p["ziel"])
        lage = "fertig" if fertig else ("läuft" if alter < PULS_FRISCH_S else "STEHT – denselben ppo-Befehl noch einmal geben, er setzt fort")
        print(f"   PPO: {p['schritte']} von {p['ziel']} Schritten, {p['bewertungen']} Bewertungen, beste Siegquote im Verlauf "
              f"{100 * p['beste_siegquote']:.1f} %, letzter Puls vor {alter:.0f} s → {lage}")
    epuls = ordner / "experte_puls.json"
    if epuls.is_file():
        p = json.load(open(epuls, encoding="utf-8"))
        alter = time.time() - float(p["zeit"])
        fertig = int(p["runde"]) >= int(p["runden"])
        lage = "fertig" if fertig else ("läuft" if alter < PULS_FRISCH_S else "STEHT – denselben experte-Befehl noch einmal geben, er setzt fort")
        print(f"   Expertenschleife: Runde {min(int(p['runde']) + (0 if fertig else 1), int(p['runden']))} von {p['runden']}, "
              f"letzter Puls vor {alter:.0f} s → {lage}")
    if "freigabe" in b:
        print(f"   Freigabe: {b['freigabe']['stufe']} – {b['freigabe']['grund']}")
    return 0


# ---------------------------------------------------------------- losgelöst starten
def losgeloest_starten(ordner: Path, stufe: str, plan_name: str) -> int:
    """Startet `ablauf.py <stufe>` als eigenen Prozess und kehrt sofort zurück (L-130).

    Ein Hintergrundprozess des Werkzeugs hängt an der Sitzung und endet mit ihr. Dieser hier bekommt eine eigene
    Prozessgruppe ohne Konsole und – wo Windows es erlaubt – verlässt er den Job der Sitzung. Seine Ausgabe steht in
    `laeufe/<name>/<stufe>.log`; ob er lebt, sagt `ablauf.py stand` (Puls). Ein zweiter Start wird hier schon
    abgewiesen, nicht erst im Kindprozess.
    """
    puls = ordner / ("experte_puls.json" if stufe == "experte" else "puls.json")
    if puls.is_file():
        p = json.load(open(puls, encoding="utf-8"))
        laeuft = (int(p["runde"]) < int(p["runden"])) if stufe == "experte" else (int(p["schritte"]) < int(p["ziel"]))
        if time.time() - float(p["zeit"]) < PULS_FRISCH_S and laeuft:
            print(f"STUFE {stufe}: NICHT BEGONNEN – läuft bereits (Puls vor {time.time() - float(p['zeit']):.0f} s).", flush=True)
            return 2
    befehl = [sys.executable, str(HIER / "ablauf.py"), stufe, "--name", ordner.name, "--plan", plan_name]
    umgebung = dict(os.environ, PYTHONIOENCODING="utf-8", PYTHONUNBUFFERED="1")
    protokoll = open(ordner / f"{stufe}.log", "a", encoding="utf-8")
    schalter = [0]
    if os.name == "nt":
        grund = subprocess.DETACHED_PROCESS | subprocess.CREATE_NEW_PROCESS_GROUP
        schalter = [grund | 0x01000000, grund]          # erst mit CREATE_BREAKAWAY_FROM_JOB, sonst ohne
    kind = None
    for flags in schalter:
        try:
            kind = subprocess.Popen(befehl, cwd=HIER, stdout=protokoll, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL,
                                    creationflags=flags, env=umgebung, close_fds=True)
            break
        except OSError:
            continue                                   # der Job der Sitzung erlaubt kein Verlassen – dann eben ohne
    if kind is None:
        print(f"STUFE {stufe}: NICHT BEGONNEN – der Prozess ließ sich nicht starten.", flush=True)
        return 2
    print(f"STUFE {stufe}: LOSGELÖST GESTARTET – Prozess {kind.pid}, Protokoll training/laeufe/{ordner.name}/{stufe}.log. "
          f"Nachsehen mit: uv run ablauf.py stand --name {ordner.name}", flush=True)
    return 0


# ---------------------------------------------------------------- Aufruf
def eine_stufe(stufe: str, ordner: Path, plan: dict, plan_name: str, pruefsumme: str, neu: bool) -> int:
    # I-530: ein Laufordner, dessen Stufen mit einem anderen Plan bestanden wurden, wird nicht weitergerechnet -- die
    # Abnahme lehnte ihn ohnehin ab (plan_unveraendert), und nach einer neuen Fassung der Schnittstelle stünde darin ein
    # Modell, das der Kern nicht mehr kennt. Der Trockenlauf-Ordner ist Wegwerfware und wird geleert.
    fremd = {str(s.get("plan_pruefsumme")) for s in bericht_lesen(ordner).get("stufen", {}).values()} - {pruefsumme}
    if fremd:
        if plan.get("nur_probe"):
            print(f"   Trockenlauf: {ordner.name} wurde mit einem anderen Plan ({', '.join(sorted(fremd))}) gerechnet -- der Ordner wird geleert.", flush=True)
            shutil.rmtree(ordner)
            ordner.mkdir(parents=True, exist_ok=True)
        else:
            print(f"STUFE {stufe}: NICHT BEGONNEN – {ordner.name} wurde mit einem anderen Plan ({', '.join(sorted(fremd))}) gerechnet; "
                  "ein geänderter Plan heißt neuer Lauf mit neuem Namen (ABLAUF.md, Abschnitt 5, plan_unveraendert).", flush=True)
            return 2
    if stufe != "abnahme" and not neu and schon_bestanden(ordner, stufe, pruefsumme):
        print(f"STUFE {stufe}: BESTANDEN (schon erledigt, übersprungen)", flush=True)
        return 0
    stufen = stufen_des_plans(plan)
    if stufe not in stufen:
        print(f"STUFE {stufe}: ENTFÄLLT – der Plan {plan_name} hat keine Expertenschleife (Feld \"experte\", L-230).", flush=True)
        return 0
    i = stufen.index(stufe)
    if i > 0 and not schon_bestanden(ordner, stufen[i - 1], pruefsumme):
        print(f"STUFE {stufe}: NICHT BEGONNEN – die Stufe davor ({stufen[i - 1]}) ist mit diesem Plan nicht bestanden. "
              f"Erst: uv run ablauf.py {stufen[i - 1]} --name {ordner.name} --plan {plan_name}", flush=True)
        return 2
    print(f"== Stufe {stufe} ({ordner.name}, Plan {plan_name} {pruefsumme}) ==", flush=True)
    if neu:                                          # --neu: die Daten dieser Stufe neu erzeugen, nicht nur neu urteilen
        for datei in {"sammeln": ["lehrerdaten.npz"], "vortraining": ["vortraining.zip", "vortraining.pt"]}.get(stufe, []):
            (ordner / datei).unlink(missing_ok=True)
    t0 = time.perf_counter()
    try:
        if stufe == "abnahme":
            e = stufe_abnahme(ordner, plan, plan_name, pruefsumme)
        else:
            e = {"umgebung": stufe_umgebung, "gegenprobe": stufe_gegenprobe, "sammeln": stufe_sammeln,
                 "vortraining": stufe_vortraining, "ppo": stufe_ppo, "experte": stufe_experte}[stufe](ordner, plan)
    except LaeuftSchon as hinweis:
        print(f"STUFE {stufe}: NICHT BEGONNEN – {hinweis}", flush=True)
        return 2
    ok = stufe_abschliessen(ordner, stufe, e["werte"], plan, plan_name, pruefsumme, time.perf_counter() - t0, e.get("fest"))
    if stufe == "abnahme" and ok:
        if plan.get("nur_probe"):
            print("   Trockenlauf: kein Bericht, data/kampfnetz.json bleibt unberührt.", flush=True)
        else:
            einsatz = netz_einsetzen(ordner, e["ziel"])
            print("   " + einsatz, flush=True)
            BERICHTE.mkdir(exist_ok=True)
            with open(BERICHTE / f"{ordner.name}.md", "w", encoding="utf-8", newline="\n") as f:
                f.write(bericht_text(ordner, plan_name, pruefsumme, einsatz))
            print(f"   Bericht: training/berichte/{ordner.name}.md (versionieren – mit data/kampfnetz.json, falls ersetzt)", flush=True)
    return 0 if ok else 1


def main() -> int:
    ap = argparse.ArgumentParser(description="Der gestufte Lernlauf mit Schranken (ABLAUF.md)")
    ap.add_argument("was", choices=STUFEN + ["alles", "stand"])
    ap.add_argument("--name", required=True, help="Name des Laufs unter laeufe/")
    ap.add_argument("--plan", default="standard")
    ap.add_argument("--neu", action="store_true", help="die Stufe wiederholen: sammeln und vortraining erzeugen ihre Daten neu")
    ap.add_argument("--losgeloest", action="store_true", help="nur ppo: als eigener Prozess starten, der die Sitzung überlebt")
    a = ap.parse_args()
    ordner = LAEUFE / a.name
    if a.was == "stand":
        return stand(ordner)
    ordner.mkdir(parents=True, exist_ok=True)
    plan, pruefsumme = plan_laden(a.plan)
    beobachtung_setzen(plan)
    if a.losgeloest:
        if a.was not in ("ppo", "experte"):
            ap.error("--losgeloest gibt es nur für die Stufen ppo und experte (die anderen dauern Minuten und laufen im Vordergrund)")
        stufen = stufen_des_plans(plan)
        if a.was not in stufen:
            print(f"STUFE {a.was}: ENTFÄLLT – der Plan {a.plan} hat keine Expertenschleife (Feld \"experte\", L-230).", flush=True)
            return 0
        davor = stufen[stufen.index(a.was) - 1]
        if not schon_bestanden(ordner, davor, pruefsumme):
            print(f"STUFE {a.was}: NICHT BEGONNEN – die Stufe davor ({davor}) ist mit diesem Plan nicht bestanden.", flush=True)
            return 2
        return losgeloest_starten(ordner, a.was, a.plan)
    for stufe in (stufen_des_plans(plan) if a.was == "alles" else [a.was]):
        code = eine_stufe(stufe, ordner, plan, a.plan, pruefsumme, a.neu)
        if code != 0:
            return code
    return 0


if __name__ == "__main__":
    sys.exit(main())
