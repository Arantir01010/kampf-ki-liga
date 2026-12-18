"""Prüft die Lernumgebung (L-010), ohne den Port anzufassen.

  uv run pruefen.py          (im Ordner training; `uv sync` legt die Umgebung vorher an)

Drei Fragen, jede mit Messung:
  1. Rechnet PyTorch auf diesem Rechner vor- und rückwärts? Smart App Control blockiert die unsignierten DLLs von
     PyTorch beim ERSTEN Laden nach der Installation mit WinError 4551 (09_spielagent/40_lernen.md, Nachtrag
     20.09.2026); ein zweiter Versuch wenige Sekunden später gelingt. Deshalb wird hier bis zu dreimal versucht
     und gesagt, wie oft es gebraucht hat -- gemessen, nicht vorausgesetzt.
  2. Läuft Gymnasium mit einer Umgebung, die eine Aktionsmaske liefert?
  3. Lernt MaskablePPO (sb3-contrib) mit dieser Maske messbar besser als Zufall?

Die Spielzeug-Umgebung ist ein Bandit mit verdeckten Werten und einer Maske: je Schritt sind nur einige der k
Karten erlaubt, die Belohnung ist der Wert der gewählten Karte, eine gesperrte Karte kostet 1. Der Agent muss
lernen, den größten erlaubten Wert zu nehmen -- genau die Fähigkeit, die im Kampf gebraucht wird (2312 Aktionen
bei MMAI, davon meist unter 2 % gültig; notizen/02_ki-recherche).

Ausgabe wie der Regeltestlauf: "Lernumgebung: N Pruefungen, M fehlgeschlagen"; Rückgabewert 1 bei Fehlschlag.
"""
import sys
import time

import gymnasium as gym
import numpy as np
from gymnasium import spaces

_t = 0
_f = 0


def _pruefe(cond: bool, name: str, detail: str = "") -> None:
    global _t, _f
    _t += 1
    if cond:
        print("  ok   " + name)
    else:
        _f += 1
        print("  FAIL " + name + (f"  ({detail})" if detail else ""))


def _torch_laden():
    """import torch mit Wiederholung: WinError 4551 (Anwendungssteuerung) beim ersten Laden ist bekannt."""
    versuche = 0
    while True:
        versuche += 1
        try:
            import torch  # noqa: F401
            return torch, versuche
        except OSError as e:
            if "4551" not in str(e) or versuche >= 3:
                raise
            print(f"    Versuch {versuche}: WinError 4551 (Smart App Control) -- warte 5 s und versuche es noch einmal")
            time.sleep(5)


def pruefe_torch() -> None:
    print("-- PyTorch: vorwärts und rückwärts auf der CPU")
    try:
        torch, versuche = _torch_laden()
    except OSError as e:
        _pruefe(False, "import torch", str(e)[:120])
        return
    _pruefe(True, f"torch {torch.__version__} geladen (Versuch {versuche})")
    t0 = time.perf_counter()
    a = torch.randn(512, 512)
    b = torch.randn(512, 512)
    c = a @ b
    ms = (time.perf_counter() - t0) * 1000
    _pruefe(c.shape == (512, 512), f"Matrixprodukt 512×512 in {ms:.1f} ms, {torch.get_num_threads()} Threads")
    conv = torch.nn.Conv2d(3, 8, 3)
    x = torch.randn(2, 3, 32, 32, requires_grad=True)
    y = conv(x).sum()
    y.backward()
    _pruefe(x.grad is not None and conv.weight.grad is not None and float(conv.weight.grad.abs().sum()) > 0,
            "Conv2d: Gradienten nach backward() vorhanden")
    _pruefe(not torch.cuda.is_available(), "keine CUDA-Karte (erwartet: Radeon RX 7800 XT, Rechnen auf der CPU)")


class Maskenbandit(gym.Env):
    """k Karten mit Werten in [0,1], je Schritt eine Zufallsmaske erlaubter Karten; eine Episode ist ein Schritt."""

    metadata = {"render_modes": []}

    def __init__(self, k: int = 8, seed: int = 0):
        super().__init__()
        self.k = k
        self.rng = np.random.default_rng(seed)
        self.observation_space = spaces.Box(0.0, 1.0, (2 * k,), np.float32)
        self.action_space = spaces.Discrete(k)
        self._neu()

    def _neu(self) -> None:
        self.werte = self.rng.random(self.k).astype(np.float32)
        self.maske = self.rng.random(self.k) < 0.5
        if not self.maske.any():
            self.maske[self.rng.integers(self.k)] = True

    def _obs(self) -> np.ndarray:
        return np.concatenate([self.werte, self.maske.astype(np.float32)])

    def reset(self, seed=None, options=None):
        super().reset(seed=seed)
        if seed is not None:
            self.rng = np.random.default_rng(seed)
        self._neu()
        return self._obs(), {}

    def action_masks(self) -> np.ndarray:
        return self.maske.copy()

    def step(self, a):
        a = int(a)
        r = float(self.werte[a]) if self.maske[a] else -1.0
        self._neu()
        return self._obs(), r, True, False, {}


def pruefe_gymnasium_und_ppo() -> None:
    print("-- Gymnasium und MaskablePPO: Bandit mit Aktionsmaske")
    from sb3_contrib import MaskablePPO

    env = Maskenbandit(k=8, seed=1)
    obs, _ = env.reset(seed=1)
    _pruefe(obs.shape == (16,) and env.action_masks().dtype == bool, f"gymnasium {gym.__version__}: Beobachtung und Maske")

    # Vergleichswerte: Zufall unter den erlaubten Karten und das Optimum (größter erlaubter Wert), 2000 Episoden
    rng = np.random.default_rng(7)
    zufall, optimum = [], []
    for _ in range(2000):
        o, _ = env.reset()
        m = env.action_masks()
        w = o[: env.k]
        zufall.append(float(w[rng.choice(np.flatnonzero(m))]))
        optimum.append(float(w[m].max()))
    zufall_m, optimum_m = float(np.mean(zufall)), float(np.mean(optimum))

    lern_env = Maskenbandit(k=8, seed=3)
    modell = MaskablePPO("MlpPolicy", lern_env, n_steps=256, batch_size=64, learning_rate=3e-3, seed=0, verbose=0, device="cpu")
    schritte = 12_000
    t0 = time.perf_counter()
    modell.learn(total_timesteps=schritte)
    dauer = time.perf_counter() - t0

    test_env = Maskenbandit(k=8, seed=11)
    erloese, gesperrt = [], 0
    for _ in range(1000):
        o, _ = test_env.reset()
        m = test_env.action_masks()
        a, _ = modell.predict(o, action_masks=m, deterministic=True)
        if not m[int(a)]:
            gesperrt += 1
        _, r, _, _, _ = test_env.step(a)
        erloese.append(r)
    agent_m = float(np.mean(erloese))
    print(f"    Belohnung je Episode: Zufall {zufall_m:.3f}, Agent {agent_m:.3f}, Optimum {optimum_m:.3f}; "
          f"{schritte} Schritte in {dauer:.1f} s ({schritte / dauer:.0f} Schritte/s)")
    _pruefe(gesperrt == 0, "die Maske hält: keine gesperrte Aktion gewählt", f"{gesperrt} von 1000")
    _pruefe(agent_m > (zufall_m + optimum_m) / 2, "MaskablePPO lernt: näher am Optimum als am Zufall")
    _pruefe(schritte / dauer > 200, "Durchsatz über 200 Schritte/s auf der CPU")


def main() -> int:
    print("== Lernumgebung (training, L-010) ==")
    print(f"Python {sys.version.split()[0]}")
    pruefe_torch()
    pruefe_gymnasium_und_ppo()
    print(f"Lernumgebung: {_t} Pruefungen, {_f} fehlgeschlagen")
    return 1 if _f else 0


if __name__ == "__main__":
    sys.exit(main())
