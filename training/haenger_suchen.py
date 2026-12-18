"""Hänger im Regelkern suchen (L-040): viele Kämpfe mit einer würfelnden Politik, jeder Befehl wird mitgeschrieben.

  uv run haenger_suchen.py --name lauf1 [--modell vortraining.zip] [--prozesse 8] [--minuten 10] [--frist 20]
  uv run haenger_suchen.py --fall laeufe/haenger/fall_0.json           (einen gefundenen Fall noch einmal spielen)

Anlass: der erste PPO-Lauf brach nach zwei Minuten ab, weil ein Kampfserver länger als 60 s auf einen Zug nicht
antwortete. `max_aktionen` begrenzt die Zahl der Handlungen, nicht die Dauer einer einzelnen – eine Endlosschleife in
einer Handlung oder in der Bewertung der Gegner-KI hängt den Server auf (und fröre im Port das Spiel ein).

Antwortet ein Server nicht innerhalb der Frist, steht der Fall – Armeen, Seed, Lernseite, alle Züge bis dahin – als
JSON unter `laeufe/haenger/`; der Kampf ist damit wiederholbar (der Kern ist deterministisch, L-020).
"""
from __future__ import annotations

import argparse
import json
import multiprocessing as mp
import socket
import sys
import time
from pathlib import Path

import numpy as np

HIER = Path(__file__).resolve().parent
ABLAGE = HIER / "laeufe" / "haenger"


def _spiele(auftrag: tuple) -> dict:
    rang, modellpfad, sekunden, frist, seed = auftrag
    import torch
    from sb3_contrib import MaskablePPO

    from kampfenv.armeen import Armeewuerfel
    from kampfenv.server import Kampfserver
    from lernen_ppo import wuerfel_bauen

    torch.set_num_threads(1)
    modell = MaskablePPO.load(modellpfad, device="cpu") if modellpfad else None
    wuerfel = wuerfel_bauen() if modellpfad else Armeewuerfel()
    rng = np.random.default_rng(seed)
    server = Kampfserver()
    server.sock.settimeout(frist)
    aktionen_n = int(server.info["aktionen"])
    kaempfe = zuege = 0
    faelle = []
    ende_um = time.time() + sekunden
    while time.time() < ende_um:
        paar = wuerfel(rng)
        befehl = {"befehl": "reset", "armee_a": paar["a"], "armee_b": paar["b"], "seed": int(rng.integers(1, 2**31 - 1)),
                  "lernseiten": [int(rng.integers(2))], "gegner": "wert", "max_aktionen": 300}
        gespielt: list[int] = []
        try:
            server.senden(befehl)
            n = server.lesen()
            while n["art"] == "zug":
                maske = np.zeros(aktionen_n, bool)
                maske[n["erlaubt"]] = True
                if modell is not None:
                    a, _ = modell.predict(np.asarray(n["b"], np.float32), action_masks=maske, deterministic=False)
                    a = int(a)
                else:
                    a = int(rng.choice(n["erlaubt"]))
                gespielt.append(a)
                zuege += 1
                server.senden({"befehl": "step", "aktion": a})
                n = server.lesen()
            kaempfe += 1
        except (socket.timeout, TimeoutError, ConnectionError, OSError) as fehler:
            fall = {"befehl": befehl, "zuege": gespielt, "fehler": repr(fehler), "frist_s": frist}
            ABLAGE.mkdir(parents=True, exist_ok=True)
            ziel = ABLAGE / f"fall_{rang}_{len(faelle)}.json"
            with open(ziel, "w", encoding="utf-8", newline="\n") as f:
                json.dump(fall, f, ensure_ascii=False, indent=1)
            faelle.append(str(ziel))
            server.prozess.kill()
            server = Kampfserver()
            server.sock.settimeout(frist)
    server.schliessen()
    return {"kaempfe": kaempfe, "zuege": zuege, "faelle": faelle}


def fall_spielen(pfad: Path, frist: float) -> int:
    from kampfenv.server import Kampfserver
    fall = json.load(open(pfad, encoding="utf-8"))
    server = Kampfserver()
    server.sock.settimeout(frist)
    t0 = time.perf_counter()
    try:
        server.senden(fall["befehl"])
        n = server.lesen()
        for i, a in enumerate(fall["zuege"]):
            assert n["art"] == "zug", f"Kampf endete vor Zug {i}"
            server.senden({"befehl": "step", "aktion": a})
            n = server.lesen()
        print(f"Der Fall lief durch ({time.perf_counter() - t0:.1f} s), letzte Nachricht: {n['art']}")
        server.schliessen()
        return 0
    except (socket.timeout, TimeoutError):
        print(f"Hänger bestätigt: keine Antwort nach {frist:.0f} s, nach {len(fall['zuege'])} Zügen")
        print("Ausgabe des Servers:\n" + "\n".join(list(server.ausgabe)[-15:]))
        server.prozess.kill()
        return 1


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--name", default="")
    ap.add_argument("--modell", default="vortraining.zip")
    ap.add_argument("--prozesse", type=int, default=8)
    ap.add_argument("--minuten", type=float, default=10.0)
    ap.add_argument("--frist", type=float, default=20.0)
    ap.add_argument("--fall", default="")
    a = ap.parse_args()
    if a.fall:
        return fall_spielen(Path(a.fall), a.frist)
    modellpfad = str(HIER / "laeufe" / a.name / a.modell) if a.name else ""
    auftraege = [(i, modellpfad, a.minuten * 60.0, a.frist, 9000 + i) for i in range(a.prozesse)]
    print(f"== Hänger suchen: {a.prozesse} Prozesse, {a.minuten:.0f} min, Frist {a.frist:.0f} s, "
          f"Politik: {'würfelndes Modell ' + a.modell if modellpfad else 'Zufall'} ==", flush=True)
    with mp.get_context("spawn").Pool(a.prozesse) as pool:
        teile = pool.map(_spiele, auftraege)
    faelle = [f for t in teile for f in t["faelle"]]
    print(f"   {sum(t['kaempfe'] for t in teile)} Kämpfe, {sum(t['zuege'] for t in teile)} Züge, {len(faelle)} Hänger")
    for f in faelle:
        print("   " + f)
    return 1 if faelle else 0


if __name__ == "__main__":
    sys.exit(main())
