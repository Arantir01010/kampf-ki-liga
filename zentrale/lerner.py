"""Lerner-Schritt: ein Kampfnetz (kampfnetz.json) auf die Suchzüge einer Linie nachlernen und als neue Datei ausgeben.

    python zentrale/lerner.py --start kern/data/kampfnetz.json --daten a.npz b.npz … --ausgabe neu.json [--geraet auto]

Wie `training/expertenschleife.py lernen` (hartes Ziel): Ziel ist der gesuchte Zug, wenn er in der Siegquote um
`--marge` vorn liegt (oder bei gleicher Siegquote im Restwert um `--marge-rest`), sonst der Zug des Netzes; dazu die
Nähe zum Startnetz (KL, Gewicht `--kl`). Startnetz ist in `zentrale/` der letzte Stand der Linie (fortlaufendes Lernen);
`--champion` protokolliert den Gewichtsabstand zum Champion (die Liga lehnt unter 1 % als Beinahe-Kopie ab). Gelernt wird direkt auf dem Stapelnetz des Dokuments (nur der Politikteil,
den das Spiel rechnet) – ohne MaskablePPO-Datei. `--geraet auto` nimmt die NVIDIA-Karte, wenn PyTorch sie sieht.
"""
from __future__ import annotations

import argparse
import copy
import json
import sys
import time
from datetime import date
from pathlib import Path

import numpy as np

WURZEL = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(WURZEL / "training"))


def ziele_bauen(d: dict, marge: float, marge_rest: float) -> tuple[np.ndarray, int]:
    ziel = d["netz"].copy()
    besser = 0
    for i in range(len(ziel)):
        kand = [int(x) for x in d["kand"][i] if x >= 0]
        best, netz = int(d["bester"][i]), int(d["netz"][i])
        if netz not in kand or best == netz:
            continue
        jb, jn = kand.index(best), kand.index(netz)
        ds = float(d["sieg"][i][jb] - d["sieg"][i][jn])
        dr = float(d["rest"][i][jb] - d["rest"][i][jn])
        if ds >= marge or (ds >= 0 and dr >= marge_rest):
            ziel[i] = best
            besser += 1
    return ziel, besser


def gewichte(doc: dict) -> np.ndarray:
    return np.concatenate([np.asarray(s[k], np.float64) for name in sorted(doc["module"]) for s in doc["module"][name]
                           for k in ("w", "b")])


def abstand(doc: dict, bezug: dict) -> float:
    """Relativer Gewichtsabstand wie in liga/einreichung_pruefen.kopie_von (unter 0,01 gilt dort als Beinahe-Kopie)."""
    w, v = gewichte(doc), gewichte(bezug)
    return float(np.linalg.norm(w - v) / max(1e-9, np.linalg.norm(v)))


def lernen(a: argparse.Namespace) -> dict:
    import torch

    from kampfenv.stapelnetz import StapelNetz, dokument_gewichte, module_laden, module_lesen
    t0 = time.perf_counter()
    geraet = a.geraet
    if geraet == "auto":
        geraet = "cuda" if torch.cuda.is_available() else "cpu"
    start = json.loads(Path(a.start).read_text(encoding="utf-8"))
    teile = [np.load(p) for p in a.daten]
    teile = [t for t in teile if len(t["netz"])]
    d = {k: np.concatenate([t[k] for t in teile]) for k in ["b", "m", "netz", "bester", "kand", "sieg", "rest"]}
    n = len(d["netz"])
    ziel, besser = ziele_bauen(d, a.marge, a.marge_rest)
    print(f"{n} Suchzüge aus {len(teile)} Paketen, {besser} Ziele anders als das Netz; Gerät {geraet}", flush=True)
    torch.manual_seed(a.keim)
    netz = StapelNetz(h=int(start["breite_stapel"]), c=int(start["breite_lage"]))
    module_laden(netz, start["module"])
    netz.to(geraet)
    tb = torch.as_tensor(d["b"], device=geraet)
    tm = torch.as_tensor(d["m"], device=geraet)
    tz = torch.as_tensor(ziel, device=geraet)
    tnetz = torch.as_tensor(d["netz"], device=geraet)

    def logp_alle(idx):
        y = netz.forward_actor(tb[idx]).masked_fill(~tm[idx], -1e9)
        return torch.log_softmax(y, 1)

    with torch.no_grad():
        alt = torch.cat([logp_alle(torch.arange(i, min(n, i + 4096), device=geraet)) for i in range(0, n, 4096)])
    params = [p for mod in netz.politik_module() for p in mod.parameters()]
    opt = torch.optim.Adam(params, lr=a.lernrate)
    rng = np.random.default_rng(a.keim)
    verlauf = []
    for epoche in range(a.epochen):
        reihe = torch.as_tensor(rng.permutation(n), device=geraet)
        summe = 0.0
        for i in range(0, n, a.stapel):
            idx = reihe[i:i + a.stapel]
            lp = logp_alle(idx)
            nll = -lp.gather(1, tz[idx, None]).squeeze(1)
            pa = alt[idx].exp()
            kl = (pa * (alt[idx] - lp)).masked_fill(~tm[idx], 0.0).sum(1)
            verlust = nll.mean() + a.kl * kl.mean()
            opt.zero_grad()
            verlust.backward()
            torch.nn.utils.clip_grad_norm_(params, 0.5)
            opt.step()
            summe += float(verlust.detach()) * len(idx)
        with torch.no_grad():
            wahl = torch.cat([logp_alle(torch.arange(i, min(n, i + 4096), device=geraet)).argmax(1)
                              for i in range(0, n, 4096)])
        z = {"epoche": epoche + 1, "verlust": round(summe / n, 4), "ziel_getroffen": round(float((wahl == tz).float().mean()), 4),
             "wie_vorher": round(float((wahl == tnetz).float().mean()), 4)}
        verlauf.append(z)
        print(f"   Epoche {z['epoche']}: Verlust {z['verlust']}, Ziel getroffen {100 * z['ziel_getroffen']:.1f} %, "
              f"wie vorher {100 * z['wie_vorher']:.1f} %", flush=True)
    netz.to("cpu")
    doc = copy.deepcopy(start)
    doc["module"] = module_lesen(netz, 5)
    doc["gewichte"] = dokument_gewichte(doc["module"])
    doc["_erzeugt"] = date.today().isoformat()
    doc["_quelle"] = f"zentrale/lerner.py ({a.name or Path(a.ausgabe).stem})"
    doc["freigabe"] = "ungeprueft"
    doc["bericht"] = {"lauf": a.name or Path(a.ausgabe).stem, "start": str(a.start), "suchzuege": n,
                      "ziele_anders": besser, "lernen": verlauf, "geraet": geraet,
                      "einstellungen": {"marge": a.marge, "marge_rest": a.marge_rest, "kl": a.kl, "lernrate": a.lernrate,
                                        "epochen": a.epochen, "stapel": a.stapel}}
    Path(a.ausgabe).parent.mkdir(parents=True, exist_ok=True)
    tmp = Path(str(a.ausgabe) + ".tmp")
    tmp.write_text(json.dumps(doc, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf-8")
    tmp.replace(a.ausgabe)
    ergebnis = {"suchzuege": n, "ziele_anders": besser, "geraet": geraet, "dauer_s": round(time.perf_counter() - t0, 1),
                "letzte_epoche": verlauf[-1] if verlauf else {},
                "abstand_start": round(abstand(doc, start), 5)}
    if a.champion:
        ergebnis["abstand_champion"] = round(abstand(doc, json.loads(Path(a.champion).read_text(encoding="utf-8"))), 5)
    if a.ergebnis:
        Path(a.ergebnis).write_text(json.dumps(ergebnis), encoding="utf-8")
    print(json.dumps(ergebnis), flush=True)
    return ergebnis


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--start", required=True)
    ap.add_argument("--daten", nargs="+", required=True)
    ap.add_argument("--ausgabe", required=True)
    ap.add_argument("--name", default="")
    ap.add_argument("--marge", type=float, default=0.25)
    ap.add_argument("--marge-rest", dest="marge_rest", type=float, default=0.1)
    ap.add_argument("--kl", type=float, default=1.0)
    ap.add_argument("--lernrate", type=float, default=3e-5)
    ap.add_argument("--epochen", type=int, default=4)
    ap.add_argument("--stapel", type=int, default=256)
    ap.add_argument("--keim", type=int, default=3)
    ap.add_argument("--geraet", default="auto")
    ap.add_argument("--champion", default="", help="nur zum Protokoll: Gewichtsabstand des Ergebnisses zu diesem Netz")
    ap.add_argument("--ergebnis", default="", help="Kennzahlen des Schritts als JSON hierhin")
    lernen(ap.parse_args())
    return 0


if __name__ == "__main__":
    sys.exit(main())
