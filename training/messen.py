"""Messungen zu KampfEnv (L-030): Siegquoten der Grundlinien und Durchsatz mit mehreren Prozessen.

  uv run messen.py grundlinien [--kaempfe 480]      Zufall und Heuristik gegen 'wert', beide Seiten, alle Trainingspaare
  uv run messen.py durchsatz [--sekunden 30] [--envs 1 8 16 32]
                                                    Schritte/s je Zahl der Umgebungen (KampfVecEnv wie im Training, L-150)
  uv run messen.py sammeln [--sekunden 60] [--envs 32] [--n-schritte 512]
                                                    Rollouts des Trainings mit dem Netz: Gleichschritt gegen frei (L-180)

Jede Zahl, die hier herauskommt, gehört mit Datum ins README (INV-3).
"""
from __future__ import annotations

import argparse
import sys
import time

import numpy as np

from kampfenv import KampfEnv
from kampfenv.grundlinien import Heuristik, zufall


def grundlinien(kaempfe: int) -> None:
    print(f"== Grundlinien gegen 'wert': {kaempfe} Kämpfe je Zeile, Trainingspaare reihum ==")
    for name in ["zufall", "heuristik"]:
        for seite in [0, 1]:
            env = KampfEnv(lernseite=seite, reihum=True)
            spieler = Heuristik(env.info_server)
            rng = np.random.default_rng(1)
            siege = abgebrochen = ungueltig = schritte = 0
            belohnung = 0.0
            t0 = time.perf_counter()
            for i in range(kaempfe):
                obs, info = env.reset(seed=1000 + i)
                fertig = False
                while not fertig:
                    a = zufall(rng, info["erlaubt"]) if name == "zufall" else spieler(obs, info["erlaubt"])
                    obs, r, ende, abbruch, info = env.step(a)
                    belohnung += r
                    schritte += 1
                    fertig = ende or abbruch
                siege += 1 if info["gewonnen"] else 0
                abgebrochen += 1 if info["abgebrochen"] else 0
                ungueltig += info["ungueltig"]
            dauer = time.perf_counter() - t0
            env.close()
            print(f"  {name:<10} als Seite {seite}: {siege:4d} von {kaempfe} Siegen ({100.0 * siege / kaempfe:5.1f} %), "
                  f"mittlere Belohnung {belohnung / kaempfe:+.3f}, Abbrüche {abgebrochen}, ungültig {ungueltig}, "
                  f"{schritte / dauer:.0f} Schritte/s")


def _fabrik(rang: int):
    def bauen():
        return KampfEnv(lernseite="wechselnd")
    return bauen


def durchsatz(sekunden: float, stufen: list[int]) -> None:
    from kampfenv.vecenv import KampfVecEnv

    print(f"== Durchsatz: Zufallszüge unter der Maske, je Stufe {sekunden:.0f} s, KampfVecEnv ==")
    for n in stufen:
        venv = KampfVecEnv([_fabrik(i) for i in range(n)])
        rng = np.random.default_rng(n)
        venv.reset()
        schritte = kaempfe = 0
        t0 = time.perf_counter()
        while time.perf_counter() - t0 < sekunden:
            masken = venv.env_method("action_masks")
            aktionen = np.array([int(rng.choice(np.flatnonzero(m))) for m in masken])
            _, _, fertig, _ = venv.step(aktionen)
            schritte += n
            kaempfe += int(np.sum(fertig))
        dauer = time.perf_counter() - t0
        venv.close()
        print(f"  {n} Umgebung{'en' if n > 1 else ''}: {schritte / dauer:6.0f} Schritte/s, {kaempfe / dauer:5.1f} Kämpfe/s "
              f"({schritte} Schritte, {kaempfe} Kämpfe in {dauer:.1f} s)")


def sammeln(sekunden: float, stufen: list[int], n_schritte: int) -> None:
    """Das Sammeln des Trainings ohne das Lernen: MaskablePPO.collect_rollouts (Gleichschritt) gegen FreiesPPO (L-180),
    mit dem ungelernten Netz aus lernen_ppo.modell_bauen, VecMonitor wie in lernen_ppo.ppo."""
    from stable_baselines3.common.vec_env import VecMonitor

    from kampfenv.vecenv import KampfVecEnv
    from lernen_ppo import modell_bauen

    print(f"== Sammeln: Rollouts zu {n_schritte} Schritten je Umgebung mit dem Netz, je Stufe und Art {sekunden:.0f} s ==")
    for n in stufen:
        for art in ("gleich", "frei"):
            venv = VecMonitor(KampfVecEnv([_fabrik(i) for i in range(n)]))
            modell = modell_bauen(venv, argparse.Namespace(sammeln=art, lernrate=1e-4, n_schritte=n_schritte,
                                                          stapel=512, epochen_ppo=4, entropie=0.003, clip=0.2,
                                                          ziel_kl=0.03))
            _, rueckruf = modell._setup_learn(10**9, None)
            rueckruf.on_training_start(locals(), globals())
            rollouts = 0
            t0 = time.perf_counter()
            while time.perf_counter() - t0 < sekunden:
                modell.collect_rollouts(modell.env, rueckruf, modell.rollout_buffer, n_schritte)
                rollouts += 1
            dauer = time.perf_counter() - t0
            schritte = rollouts * n_schritte * n
            kaempfe = len(modell.ep_info_buffer)
            venv.close()
            print(f"  {n} Umgebung{'en' if n > 1 else ''}, {art:6s}: {schritte / dauer:6.0f} Schritte/s "
                  f"({rollouts} Rollouts, {schritte} Schritte in {dauer:.1f} s, zuletzt {kaempfe} Kämpfe im Monitor)",
                  flush=True)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("was", choices=["grundlinien", "durchsatz", "sammeln"])
    ap.add_argument("--kaempfe", type=int, default=480)
    ap.add_argument("--sekunden", type=float, default=30.0)
    ap.add_argument("--envs", type=int, nargs="+", default=None, help="Vorgabe: durchsatz 1 8 16 32, sammeln 32")
    ap.add_argument("--n-schritte", dest="n_schritte", type=int, default=512)
    a = ap.parse_args()
    if a.was == "grundlinien":
        grundlinien(a.kaempfe)
    elif a.was == "sammeln":
        sammeln(a.sekunden, a.envs or [32], a.n_schritte)
    else:
        durchsatz(a.sekunden, a.envs or [1, 8, 16, 32])
    return 0


if __name__ == "__main__":
    sys.exit(main())
