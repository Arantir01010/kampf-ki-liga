"""Prüfnetz und Prüflagen für den Regeltest von `Rules_KI_Netz` (L-160).

  uv run pruefnetz_bauen.py            schreibt kern/tests/daten/ki_netz_probe.json
  uv run pruefnetz_bauen.py --stapel   schreibt kern/tests/daten/ki_netz_probe_stapel.json (L-120)

Der Regeltest des Ports soll beweisen, dass GDScript dasselbe rechnet wie PyTorch – ohne an einem trainierten Modell zu
hängen, das nicht im Repository liegt. Deshalb ein **kleines Prüfnetz** mit festem Seed (383-16-16-196, tanh; dieselbe
Bauart wie das echte, nur schmal) und **100 echte Kampflagen** aus KampfEnv, jede mit den Aktionswerten, die PyTorch
für sie ausrechnet, und der Nummer, die unter der Maske gewinnt. Die Gewichte werden erst gerundet (wie beim Export) und
dann in das Netz **zurückgeladen** – PyTorch rechnet also mit genau den Zahlen, die in der Datei stehen.

Neu bauen nur, wenn sich Beobachtung oder Nummerierung ändern (`FASSUNG` in `ki_beobachtung.gd` / `ki_aktionen.gd`);
die Datei ist versioniert und klein. Mit `--stapel` dasselbe für das Stapelnetz (Dateiformat 2, `kampfenv/stapelnetz.py`):
ein schmales Stapelnetz (h = c = 8) mit festem Seed, dieselben Lagen.
"""
from __future__ import annotations

import json
import sys
from datetime import date

import numpy as np
import torch

from export_kampfnetz import STELLEN
from kampfenv import KampfEnv
from kampfenv.server import PROJEKT

ZIEL = PROJEKT / "tests" / "daten" / "ki_netz_probe.json"
ZIEL_STAPEL = PROJEKT / "tests" / "daten" / "ki_netz_probe_stapel.json"
LAGEN = 100
JEDE = 7                                  # nur jede siebte Lage – so kommen viele verschiedene Kämpfe zusammen


def main() -> int:
    stapel = "--stapel" in sys.argv[1:]
    ziel = ZIEL_STAPEL if stapel else ZIEL
    torch.manual_seed(7)
    env = KampfEnv(lernseite="wechselnd")
    info = env.info_server
    ein, aus = int(info["laenge"]), int(info["aktionen"])
    schichten, module = [], {}
    if stapel:
        from kampfenv.stapelnetz import StapelNetz, module_laden, module_lesen
        stapelnetz = StapelNetz(h=8, c=8)
        with torch.no_grad():
            for par in stapelnetz.parameters():
                par.mul_(3.0)                             # wie unten: die tanh-Schichten nicht nur im fast linearen Teil
        module = module_lesen(stapelnetz, STELLEN)
        module_laden(stapelnetz, module)                 # PyTorch rechnet mit den gerundeten Zahlen der Datei

        def netz(x):
            return stapelnetz.forward_actor(x)
    else:
        netz = torch.nn.Sequential(torch.nn.Linear(ein, 16), torch.nn.Tanh(), torch.nn.Linear(16, 16), torch.nn.Tanh(),
                                   torch.nn.Linear(16, aus))
    with torch.no_grad():
        for lin in ([] if stapel else [m for m in netz if isinstance(m, torch.nn.Linear)]):
            lin.weight.mul_(3.0)                  # breitere Werte: die tanh-Schichten arbeiten nicht nur im fast linearen Teil
            w = np.round(lin.weight.numpy().astype(np.float64), STELLEN)
            b = np.round(lin.bias.numpy().astype(np.float64), STELLEN)
            lin.weight.copy_(torch.as_tensor(w, dtype=torch.float32))
            lin.bias.copy_(torch.as_tensor(b, dtype=torch.float32))
            schichten.append({"ein": int(w.shape[1]), "aus": int(w.shape[0]),
                              "w": [float(x) for x in w.reshape(-1)], "b": [float(x) for x in b]})

    rng = np.random.default_rng(11)
    lagen, schritt = [], 0
    b, z = env.reset(seed=11)
    while len(lagen) < LAGEN:
        maske = env.action_masks()
        if schritt % JEDE == 0:
            # I-520: die Lage wird mit vier Stellen gespeichert -- PyTorch rechnet deshalb auf genau diesen Werten, sonst
            # weicht GDScript (das die gespeicherte Lage liest) um bis zu 2e-4 ab (seit L-150 kommt b ungerundet als f32).
            b_gespeichert = np.round(b, 4).astype(np.float32)
            with torch.no_grad():
                y = netz(torch.as_tensor(b_gespeichert[None]))[0].double().numpy()
            besetzt = np.flatnonzero(b)
            lagen.append({"i": [int(i) for i in besetzt], "v": [round(float(b_gespeichert[i]), 4) for i in besetzt],
                          "erlaubt": [int(n) for n in np.flatnonzero(maske)],
                          "werte": [round(float(v), 6) for v in y],
                          "nummer": int(np.argmax(np.where(maske, y, -np.inf)))})
        schritt += 1
        b, r, ende, abbruch, z = env.step(int(rng.choice(z["erlaubt"])))
        if ende or abbruch:
            b, z = env.reset()
    env.close()

    doc = {"_quelle": "training/pruefnetz_bauen.py (L-160): Prüfnetz mit festem Seed, 100 echte Kampflagen aus KampfEnv, "
                      "Aktionswerte von PyTorch (float32) – kein trainiertes Netz, nur der Beweis, dass GDScript gleich rechnet",
           "_erzeugt": date.today().isoformat(),
           "netz": {"_quelle": "Prüfnetz", "fassung": 1, "freigabe": "ungeprueft",
                    "beobachtung_fassung": int(info["beobachtung_fassung"]), "aktionen_fassung": int(info["aktionen_fassung"]),
                    "eingang": ein, "ausgang": aus, "aktivierung": "tanh", "schichten": schichten},
           "lagen": lagen}
    if stapel:
        from kampfenv.stapelnetz import dokument_gewichte
        doc["_quelle"] = doc["_quelle"].replace("Prüfnetz mit", "Prüf-Stapelnetz (h = c = 8, L-120) mit")
        del doc["netz"]["schichten"]
        doc["netz"].update({"_quelle": "Prüf-Stapelnetz", "fassung": 2, "architektur": "stapel", "module": module})
    gewichte = dokument_gewichte(module) if stapel else sum(len(s["w"]) + len(s["b"]) for s in schichten)
    ziel.parent.mkdir(parents=True, exist_ok=True)
    with open(ziel, "w", encoding="utf-8", newline="\n") as f:
        json.dump(doc, f, ensure_ascii=False, separators=(",", ":"))
        f.write("\n")
    verschiedene = len({l["nummer"] for l in lagen})
    print(f"{ziel}: {len(lagen)} Lagen, {verschiedene} verschiedene gewählte Nummern, "
          f"{gewichte} Gewichte, {ziel.stat().st_size / 1024:.0f} KB")
    return 0


if __name__ == "__main__":
    sys.exit(main())
