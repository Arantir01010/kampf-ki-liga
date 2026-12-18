"""Training auf der Grafikkarte messen (I-410): lohnt die Radeon RX 7800 XT fuer das Kampfnetz?

Laeuft in einer EIGENEN Umgebung mit AMDs ROCm-PyTorch fuer Windows -- nicht in `.venv` (torch+cpu), damit die
Laeufe lauf1/lauf2 reproduzierbar bleiben. Die Umgebung legt `training/rocm_einrichten.sh` an
(Python 3.12, Wheels von repo.radeon.com, rocm-rel-7.2.1), unversioniert (INV-9):

    <python mit ROCm-Torch> training/gpu_pruefen.py [--lauf lauf1] [--epochen 3]

Gemessen wird, was 11_lernen wirklich rechnet: das Politik- und Wertnetz von lernen_ppo.py (NETZ = 128/128, Tanh
wie die sb3-MlpPolicy) als reines PyTorch nachgebaut -- ohne sb3, das in der ROCm-Umgebung fehlt --, und der
Vortrainingsschritt (Kreuzentropie unter der Aktionsmaske + 0,5 * MSE des Werts) auf den Lehrerdaten des Laufs.
Dazu das Matrixprodukt als Rohmass. Jede Zahl mit Datum, Paketfassung und Geraet (INV-3); das Ergebnis landet in
`laeufe/<lauf>/gpu_messung.json`.
"""
from __future__ import annotations

import argparse
import json
import platform
import time
from datetime import datetime
from pathlib import Path

import numpy as np
import torch
from torch import nn

HIER = Path(__file__).resolve().parent


class Kampfnetz(nn.Module):
    """Nachbau der sb3-MlpPolicy aus lernen_ppo.py: getrennte Politik- und Wertkoepfe, je 128/128, Tanh."""

    def __init__(self, ein: int, aus: int, breite: int = 128):
        super().__init__()
        self.pi = nn.Sequential(nn.Linear(ein, breite), nn.Tanh(), nn.Linear(breite, breite), nn.Tanh())
        self.vf = nn.Sequential(nn.Linear(ein, breite), nn.Tanh(), nn.Linear(breite, breite), nn.Tanh())
        self.aktion = nn.Linear(breite, aus)
        self.wert = nn.Linear(breite, 1)

    def forward(self, b):
        return self.aktion(self.pi(b)), self.wert(self.vf(b)).squeeze(-1)


def verlust(netz, b, m, l, g):
    logits, wert = netz(b)
    logits = logits.masked_fill(~m, -1e8)
    return nn.functional.cross_entropy(logits, l) + 0.5 * nn.functional.mse_loss(wert, g)


def synchron(geraet):
    if geraet.type == "cuda":
        torch.cuda.synchronize()


def matmul_ms(geraet, n=2048, runden=20):
    a = torch.randn(n, n, device=geraet)
    b = torch.randn(n, n, device=geraet)
    a @ b
    synchron(geraet)
    t = time.perf_counter()
    for _ in range(runden):
        a @ b
    synchron(geraet)
    return (time.perf_counter() - t) / runden * 1000


def training(geraet, daten, stapel, epochen, saat=3):
    torch.manual_seed(saat)
    b, m, l, g = (x.to(geraet) for x in daten)
    netz = Kampfnetz(b.shape[1], m.shape[1]).to(geraet)
    opt = torch.optim.Adam(netz.parameters(), lr=3e-4)
    n = len(l)
    gen = torch.Generator(device="cpu").manual_seed(saat)
    # ein Aufwaermstapel, damit Kernel-Kompilierung und Speicheranlage nicht in die Messung fallen
    idx = torch.arange(min(stapel, n))
    verlust(netz, b[idx], m[idx], l[idx], g[idx]).backward()
    opt.zero_grad()
    synchron(geraet)
    t = time.perf_counter()
    schritte = 0
    for _ in range(epochen):
        reihe = torch.randperm(n, generator=gen).to(geraet)
        for i in range(0, n, stapel):
            j = reihe[i:i + stapel]
            v = verlust(netz, b[j], m[j], l[j], g[j])
            opt.zero_grad()
            v.backward()
            opt.step()
            schritte += 1
    synchron(geraet)
    dauer = time.perf_counter() - t
    with torch.no_grad():
        endverlust = float(verlust(netz, b[:20000], m[:20000], l[:20000], g[:20000]))
    return {"sekunden": round(dauer, 2), "schritte": schritte, "ms_je_schritt": round(dauer / schritte * 1000, 3),
            "zuege_je_s": round(schritte * stapel / dauer), "endverlust": round(endverlust, 4)}


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--lauf", default="lauf1")
    ap.add_argument("--epochen", type=int, default=2)
    ap.add_argument("--stapel", type=int, nargs="*", default=[1024, 8192])
    a = ap.parse_args()

    ordner = HIER / "laeufe" / a.lauf
    d = np.load(ordner / "lehrerdaten.npz")
    daten = (torch.as_tensor(d["b"].astype(np.float32)), torch.as_tensor(d["m"]),
             torch.as_tensor(d["l"].astype(np.int64)), torch.as_tensor(d["g"].astype(np.float32)))
    gpu = torch.device("cuda") if torch.cuda.is_available() else None
    cpu = torch.device("cpu")
    bericht = {
        "datum": datetime.now().isoformat(timespec="seconds"), "aufgabe": "I-410",
        "torch": torch.__version__, "hip": getattr(torch.version, "hip", None), "python": platform.python_version(),
        "cpu_threads": torch.get_num_threads(), "gpu": torch.cuda.get_device_name(0) if gpu else None,
        "daten": {"lauf": a.lauf, "zuege": int(len(daten[2])), "beobachtung": int(daten[0].shape[1]),
                  "aktionen": int(daten[1].shape[1])},
        "matmul_2048_ms": {"cpu": round(matmul_ms(cpu, runden=5), 2)},
        "training": {},
    }
    if gpu:
        bericht["matmul_2048_ms"]["gpu"] = round(matmul_ms(gpu), 3)
        x = torch.randn(4096, 383)                     # Beobachtung Fassung 2 (L-240)
        netz = Kampfnetz(383, 136)
        with torch.no_grad():
            ref = netz(x)[0]
            netz_g = netz.to(gpu)
            abw = float((netz_g(x.to(gpu))[0].cpu() - ref).abs().max())
        bericht["abweichung_vorwaerts_gpu_cpu"] = abw
    for s in a.stapel:
        eintrag = {"cpu": training(cpu, daten, s, a.epochen)}
        if gpu:
            eintrag["gpu"] = training(gpu, daten, s, a.epochen)
            eintrag["beschleunigung"] = round(eintrag["cpu"]["sekunden"] / eintrag["gpu"]["sekunden"], 2)
        bericht["training"][str(s)] = eintrag
        print(f"Stapel {s}: {json.dumps(eintrag, ensure_ascii=False)}", flush=True)
    (ordner / "gpu_messung.json").write_text(json.dumps(bericht, indent=1, ensure_ascii=False), encoding="utf-8")
    print(json.dumps({k: v for k, v in bericht.items() if k != "training"}, ensure_ascii=False))


if __name__ == "__main__":
    main()
