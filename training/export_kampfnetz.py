"""Das gelernte Politiknetz für den Port ausschreiben (L-040 → L-100): `training/laeufe/export/kampfnetz.json`.

  uv run export_kampfnetz.py --name lauf1 [--modell bestes.zip] [--ziel <Pfad>] [--ohne-pruefung]

Im gestuften Ablauf schreibt `ablauf.py abnahme` die Datei (mit dem Feld `freigabe` aus der Abnahmemessung) – von Hand
nur zum Ausprobieren und dann mit `--ziel` außerhalb von `data/`.

Godot hat keine ONNX-Laufzeit (L-080); das Netz ist deshalb ein kleines Perzeptron, dessen Gewichte als Zahlenlisten in
einer JSON-Datei stehen. GDScript rechnet es so nach:

    a = beobachtung                                  (Rules_KI_Beobachtung.vektor, Fassung siehe Datei)
    je Schicht:  y[j] = b[j] + Σ_i w[j * ein + i] * a[i];   a = tanh(y)   – in der letzten Schicht ohne tanh
    Zug = die erlaubte Nummer (Rules_KI_Aktionen.maske) mit dem größten y

Exportiert wird nur der Politikteil (`mlp_extractor.policy_net` und `action_net`), nicht der Wertkopf. Vor dem
Schreiben wird das Dokument so, wie GDScript es läse, mit numpy nachgerechnet: auf echten Kampflagen aus KampfEnv muss
dieselbe Nummer herauskommen wie beim Modell – sonst bricht der Export ab und lässt keine Datei zurück.

L-120: Ein Stapelnetz (`kampfenv/stapelnetz.py`, gleiche Gewichte für jeden Stapel) wird als **Dateiformat 2**
geschrieben – `"architektur": "stapel"` und statt `schichten` die Schichten je Modul (`module`); die Rechnung steht in
`kampfenv.stapelnetz.vorwaerts_stapel` und in `Rules_KI_Netz` (GDScript). Das Perzeptron bleibt Format 1.
"""
from __future__ import annotations

import argparse
import json
import sys
from datetime import date
from pathlib import Path

import numpy as np

HIER = Path(__file__).resolve().parent
ZIEL = HIER / "laeufe" / "export" / "kampfnetz.json"   # eigene Netze landen hier, nie auf dem Champion
STELLEN = 5
FREIGABEN = ("erreicht", "besser_als_lehrer", "unter_der_latte", "ungeprueft")


def schichten_lesen(modell) -> list[dict]:
    import torch
    teile = [m for m in modell.policy.mlp_extractor.policy_net if isinstance(m, torch.nn.Linear)]
    teile.append(modell.policy.action_net)
    aktivierungen = {type(m).__name__ for m in modell.policy.mlp_extractor.policy_net if not isinstance(m, torch.nn.Linear)}
    assert aktivierungen == {"Tanh"}, f"erwartet tanh, gefunden {aktivierungen}"
    schichten = []
    for lin in teile:
        w = lin.weight.detach().cpu().numpy().astype(np.float64)          # [aus, ein]
        b = lin.bias.detach().cpu().numpy().astype(np.float64)
        schichten.append({"ein": int(w.shape[1]), "aus": int(w.shape[0]),
                          "w": [round(float(x), STELLEN) for x in w.reshape(-1)],
                          "b": [round(float(x), STELLEN) for x in b]})
    return schichten


def vorwaerts(schichten: list[dict], b: np.ndarray) -> np.ndarray:
    """Dieselbe Rechnung wie später in GDScript – aus dem geschriebenen Dokument, nicht aus dem Modell."""
    a = b.astype(np.float64)
    for k, s in enumerate(schichten):
        w = np.asarray(s["w"], np.float64).reshape(s["aus"], s["ein"])
        a = w @ a + np.asarray(s["b"], np.float64)
        if k < len(schichten) - 1:
            a = np.tanh(a)
    return a


def vorwaerts_dokument(doc: dict, b: np.ndarray) -> np.ndarray:
    """Die Aktionswerte aus dem Dokument – Format 1 (Perzeptron) oder 2 (Stapelnetz)."""
    if int(doc.get("fassung", 1)) == 2:
        from kampfenv.netzrechnung import vorwaerts_stapel
        return vorwaerts_stapel(doc["module"], b)
    return vorwaerts(doc["schichten"], b)


def nachrechnen(doc: dict, modell, lagen: int) -> dict:
    from kampfenv import KampfEnv
    env = KampfEnv(lernseite="wechselnd", beobachtung=int(doc.get("beobachtung_fassung", 2)))
    gleich = n = 0
    b, info = env.reset(seed=11)
    while n < lagen:
        maske = env.action_masks()
        y = vorwaerts_dokument(doc, b)
        eigene = int(np.argmax(np.where(maske, y, -np.inf)))
        vom_modell, _ = modell.predict(b, action_masks=maske, deterministic=True)
        gleich += 1 if eigene == int(vom_modell) else 0
        n += 1
        b, r, ende, abbruch, info = env.step(int(vom_modell))
        if ende or abbruch:
            b, info = env.reset()
    env.close()
    return {"lagen": n, "gleiche_nummer": gleich}


def exportieren(ordner: Path, modellname: str = "bestes.zip", ziel: Path = ZIEL, lagen: int = 2000,
                pruefen: bool = True, freigabe: str = "ungeprueft") -> dict:
    """Schreibt das Politiknetz eines Laufs nach `ziel`. Wirft `RuntimeError`, wenn es nicht wie das Modell spielt.

    `freigabe` sagt dem Port (L-100), was die Abnahme ergab: "erreicht" (über der Latte), "besser_als_lehrer",
    "unter_der_latte" oder "ungeprueft" – die Regel "gelernt" darf nur mit "erreicht" zur Vorgabe werden.
    """
    from sb3_contrib import MaskablePPO

    from kampfenv.server import Kampfserver
    assert freigabe in FREIGABEN, freigabe
    from kampfenv.stapelnetz import AKTIONEN, StapelNetz, dokument_gewichte, module_lesen
    modell = MaskablePPO.load(ordner / modellname, device="cpu")
    stapel = isinstance(modell.policy.mlp_extractor, StapelNetz)
    fassung = int(getattr(modell.policy.mlp_extractor, "fassung", 2)) if stapel else None   # Helden-Stufe 2
    with Kampfserver(beobachtung=fassung) as server:   # die Fassungen von Beobachtung und Nummern nennt der Server
        info = server.info
    if stapel:
        netz = modell.policy.mlp_extractor
        module = module_lesen(netz, STELLEN)
        passt = netz.laenge == int(info["laenge"]) and AKTIONEN == int(info["aktionen"])
        gewichte = dokument_gewichte(module)
    else:
        schichten = schichten_lesen(modell)
        passt = schichten[0]["ein"] == int(info["laenge"]) and schichten[-1]["aus"] == int(info["aktionen"])
        gewichte = sum(len(s["w"]) + len(s["b"]) for s in schichten)
    assert passt, "das Netz passt nicht zu Beobachtung und Aktionsraum des Servers"
    # L-080: unter 100 000 Gewichten; Helden-Stufe 2: Fassung 3 bis zur Grenze der Liga (liga/einreichung_pruefen.py)
    assert gewichte < (150_000 if fassung == 3 else 100_000), "zu viele Gewichte für den Port"
    bericht = json.load(open(ordner / "bericht.json", encoding="utf-8")) if (ordner / "bericht.json").is_file() else {}
    kurz = {"lauf": ordner.name, "modell": modellname}
    for teil in ["sammeln", "vortraining", "ppo"]:
        if teil in bericht:
            kurz[teil] = {k: v for k, v in bericht[teil].items() if k not in ("verlauf", "einstellungen")}
    if "hardware" in bericht:
        kurz["hardware"] = bericht["hardware"]
    if bericht.get("bewertung"):
        letzte = bericht["bewertung"][-1]
        kurz["bewertung"] = {"datum": letzte["datum"], "seed_ab": letzte["seed_ab"], "messungen": [
            {k: m[k] for k in ["gegner", "menge", "kaempfe", "siege", "siegquote", "erhalten", "abbrueche", "je_seite"]}
            for m in letzte["messungen"]]}
    doc = {"_quelle": f"training/export_kampfnetz.py aus training/laeufe/{ordner.name}/{modellname} (L-040); gelesen von L-100",
           "_erzeugt": date.today().isoformat(), "fassung": 2 if stapel else 1, "freigabe": freigabe,
           "beobachtung_fassung": int(info["beobachtung_fassung"]), "aktionen_fassung": int(info["aktionen_fassung"]),
           "eingang": int(info["laenge"]), "ausgang": int(info["aktionen"]), "aktivierung": "tanh",
           "gewichte": gewichte, "bericht": kurz}
    if stapel:
        doc.update({"architektur": "stapel", "breite_stapel": netz.h, "breite_lage": netz.c, "module": module})
    else:
        doc["schichten"] = schichten
    ergebnis = {"pfad": str(ziel), "gewichte": gewichte, "freigabe": freigabe}
    if pruefen:
        p = nachrechnen(json.loads(json.dumps(doc)), modell, lagen)
        ergebnis["nachgerechnet"] = p
        if p["gleiche_nummer"] < p["lagen"] * 0.999:
            raise RuntimeError(f"Die ausgeschriebenen Gewichte spielen nicht wie das Modell: {p}")
        doc["bericht"]["nachgerechnet"] = p
    ziel = Path(ziel)
    ziel.parent.mkdir(parents=True, exist_ok=True)
    with open(ziel, "w", encoding="utf-8", newline="\n") as f:
        json.dump(doc, f, ensure_ascii=False, separators=(",", ":"))
        f.write("\n")
    ergebnis["kb"] = round(ziel.stat().st_size / 1024)
    return ergebnis


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--name", required=True)
    ap.add_argument("--modell", default="bestes.zip")
    ap.add_argument("--ziel", default=str(ZIEL))
    ap.add_argument("--lagen", type=int, default=2000)
    ap.add_argument("--ohne-pruefung", dest="ohne_pruefung", action="store_true")
    a = ap.parse_args()
    try:
        e = exportieren(HIER / "laeufe" / a.name, a.modell, Path(a.ziel), a.lagen, not a.ohne_pruefung)
    except RuntimeError as fehler:
        print("ABBRUCH: " + str(fehler))
        return 1
    if "nachgerechnet" in e:
        n = e["nachgerechnet"]
        print(f"Nachgerechnet: {n['gleiche_nummer']} von {n['lagen']} Lagen mit derselben Nummer wie das Modell")
    print(f"{e['pfad']}: {e['gewichte']} Gewichte, {e['kb']} KB, Freigabe: {e['freigabe']}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
