"""KampfVecEnv – viele Kampfumgebungen in einem Python-Prozess (L-150).

Bis L-150 lief jede Umgebung in einem eigenen Python-Prozess (`SubprocVecEnv`): acht Umgebungen waren acht
Python-Prozesse, acht Godot-Server und der Lerner, und jeder Schritt ging zweimal durch eine Pipe und einmal über TCP.
Die Rechenarbeit liegt aber fast ganz in den Godot-Servern; Python leitet nur weiter. Diese Klasse hält deshalb alle
Umgebungen im Hauptprozess und nutzt die zwei Hälften von `KampfEnv` (`step_senden`/`step_empfangen`,
`reset_senden`/`reset_empfangen`): erst bekommt jeder Server seine Nachricht, dann werden die Antworten abgeholt.
Die Server rechnen so gleichzeitig, ohne dass Python-Prozesse dazwischen stehen – auch die Neustarts fertiger Kämpfe.

Sonst verhält sie sich wie `DummyVecEnv` von stable-baselines3 (davon abgeleitet): dieselbe Rückgabe, automatischer
Neustart mit `terminal_observation` in `info`, `env_method("action_masks")` für MaskablePPO.

    from kampfenv import KampfEnv
    from kampfenv.vecenv import KampfVecEnv
    venv = KampfVecEnv([lambda: KampfEnv(lernseite="wechselnd") for _ in range(16)])
"""
from __future__ import annotations

from copy import deepcopy

import numpy as np
from stable_baselines3.common.vec_env import DummyVecEnv
from stable_baselines3.common.vec_env.base_vec_env import VecEnvObs, VecEnvStepReturn


class KampfVecEnv(DummyVecEnv):
    """`DummyVecEnv` mit überlappender Leitung: alle Server rechnen zugleich (L-150)."""

    def step_wait(self) -> VecEnvStepReturn:
        n = self.num_envs
        for i in range(n):
            self.envs[i].step_senden(self.actions[i])
        neu: list[int] = []
        for i in range(n):
            obs, self.buf_rews[i], terminated, truncated, self.buf_infos[i] = self.envs[i].step_empfangen()
            self.buf_dones[i] = terminated or truncated
            self.buf_infos[i]["TimeLimit.truncated"] = truncated and not terminated
            if self.buf_dones[i]:
                self.buf_infos[i]["terminal_observation"] = obs
                self.envs[i].reset_senden()
                neu.append(i)
            else:
                self._save_obs(i, obs)
        for i in neu:
            obs, self.reset_infos[i] = self.envs[i].reset_empfangen()
            self._save_obs(i, obs)
        return self._obs_from_buf(), np.copy(self.buf_rews), np.copy(self.buf_dones), deepcopy(self.buf_infos)

    def reset(self) -> VecEnvObs:
        for i in range(self.num_envs):
            optionen = {"options": self._options[i]} if self._options[i] else {}
            self.envs[i].reset_senden(seed=self._seeds[i], **optionen)
        for i in range(self.num_envs):
            obs, self.reset_infos[i] = self.envs[i].reset_empfangen()
            self._save_obs(i, obs)
        self._reset_seeds()
        self._reset_options()
        return self._obs_from_buf()


# ---------------------------------------------------------------- L-180: Sammeln ohne Gleichtakt
# Im Gleichschritt (KampfVecEnv.step_wait) wartet jeder Vektorschritt auf die langsamste Umgebung – Kampfbeginn, lange
# Gegnerzüge; L-150 maß 1 366 Schritte/s gegen 1 780 frei laufend (32 Umgebungen, 23.09.2026). Hier läuft jede Umgebung
# für sich: Sobald ein Server antwortet, steht seine Umgebung zur Wahl; das Netz entscheidet stapelweise über alle, die
# gerade warten (wie Sample Factory / EnvPool asynchron). Jede Umgebung liefert genau `n` aufeinanderfolgende Übergänge
# ihrer eigenen Kämpfe in ihre Spalte des Puffers – PPO bleibt PPO, keine Spalte mischt Umgebungen.


class Politik:
    """Was das Sammeln vom Netz braucht: Aktionen, Werte und log-Wahrscheinlichkeiten für einen Stapel Beobachtungen unter
    ihren Masken, und Werte allein (Endwert, Ertrag bei Zeitabbruch). Der Test setzt eine feste Politik ein."""

    def __init__(self, modell):
        self.modell = modell

    def waehlen(self, obs: np.ndarray, masken: np.ndarray):
        import torch as th
        from stable_baselines3.common.utils import obs_as_tensor
        with th.no_grad():
            a, v, lp = self.modell.policy(obs_as_tensor(obs, self.modell.device), action_masks=masken)
        return a.cpu().numpy(), v.cpu().numpy().reshape(-1), lp.cpu().numpy().reshape(-1)

    def werte(self, obs: np.ndarray) -> np.ndarray:
        import torch as th
        from stable_baselines3.common.utils import obs_as_tensor
        with th.no_grad():
            return self.modell.policy.predict_values(obs_as_tensor(obs, self.modell.device)).cpu().numpy().reshape(-1)


def basis_venv(env):
    """Die KampfVecEnv unter Wrappern wie VecMonitor."""
    while hasattr(env, "venv"):
        env = env.venv
    return env


def frei_sammeln(venv: "KampfVecEnv", puffer, n: int, politik: Politik, gamma: float, obs: np.ndarray,
                 starts: np.ndarray, beim_uebergang=None) -> dict:
    """Füllt `puffer` (MaskableRolloutBuffer, `n` × Zahl der Umgebungen) frei laufend. `obs`/`starts`: letzte Beobachtung
    und Episodenanfang je Umgebung (wie `_last_obs`/`_last_episode_starts`). `beim_uebergang(i, info, fertig)` sieht jeden
    Übergang (Episodenstatistik, Rückrufe). Gibt {obs, starts, letzte_werte} zurück; Erträge und Vorteile sind gerechnet."""
    import select
    import time as _time

    import torch as th

    anzahl = venv.num_envs
    envs = venv.envs
    obs = np.array(obs, copy=True)
    starts = np.array(starts, dtype=np.float32, copy=True)
    t = np.zeros(anzahl, dtype=int)
    wartet = list(range(anzahl))           # hat eine Beobachtung und braucht eine Aktion
    unterwegs: dict[int, str] = {}         # Umgebung -> "schritt" | "reset"
    offen: dict[int, tuple] = {}           # Umgebung -> (obs, start, aktion, wert, logp, maske) des laufenden Schritts
    # Episodenstatistik wie VecMonitor (das frei laufende Sammeln geht an ihm vorbei); über Rollouts hinweg an der venv
    if getattr(venv, "_frei_ep", None) is None:
        venv._frei_ep = (np.zeros(anzahl), np.zeros(anzahl, dtype=int), _time.time())
    ep_r, ep_l, t0 = venv._frei_ep

    def bereit(i: int) -> bool:
        srv = envs[i].server
        return getattr(envs[i], "_sendefehler", None) is not None or b"\n" in srv.puffer

    while wartet or unterwegs:
        wahl = [i for i in wartet if t[i] < n]
        if wahl:
            masken = np.stack([envs[i].action_masks() for i in wahl])
            aktionen, werte, logps = politik.waehlen(obs[wahl], masken)
            for k, i in enumerate(wahl):
                offen[i] = (obs[i].copy(), starts[i], int(np.asarray(aktionen[k]).reshape(-1)[0]), float(werte[k]),
                            float(logps[k]), masken[k].copy())
                envs[i].step_senden(offen[i][2])
                unterwegs[i] = "schritt"
            wartet = [i for i in wartet if i not in wahl]
        if not unterwegs:
            break
        fertige = [i for i in unterwegs if bereit(i)]
        if not fertige:
            socks = {envs[i].server.sock: i for i in unterwegs}
            lesbar, _, kaputt = select.select(list(socks), [], list(socks), 1.0)
            fertige = sorted({socks[s] for s in lesbar} | {socks[s] for s in kaputt})
        for i in fertige:
            if unterwegs.pop(i) == "reset":
                obs[i], _ = envs[i].reset_empfangen()
                starts[i] = 1.0
                wartet.append(i)
                continue
            neu, r, beendet, abgebrochen, info = envs[i].step_empfangen()
            fertig = bool(beendet or abgebrochen)
            info["TimeLimit.truncated"] = bool(abgebrochen and not beendet)
            o_alt, s_alt, a, v, lp, m = offen.pop(i)
            ep_r[i] += r
            ep_l[i] += 1
            if fertig:
                info["terminal_observation"] = neu
                info["episode"] = {"r": float(ep_r[i]), "l": int(ep_l[i]), "t": round(_time.time() - t0, 6)}
                ep_r[i], ep_l[i] = 0.0, 0
                if info["TimeLimit.truncated"]:
                    r = float(r) + gamma * float(politik.werte(neu[None, :])[0])   # wie MaskablePPO (GitHub #633)
            s = t[i]
            puffer.observations[s, i] = o_alt
            puffer.actions[s, i] = np.asarray(a).reshape(puffer.actions.shape[2:])
            puffer.rewards[s, i] = r
            puffer.episode_starts[s, i] = s_alt
            puffer.values[s, i] = v
            puffer.log_probs[s, i] = lp
            puffer.action_masks[s, i] = m.reshape(puffer.action_masks.shape[2:])
            t[i] += 1
            if beim_uebergang is not None:
                beim_uebergang(i, info, fertig)
            if fertig:
                # Wie KampfVecEnv: sofort neu starten, die Beobachtung danach ist die des neuen Kampfs – auch für eine
                # Umgebung, die ihre n Übergänge schon hat (sie ist dann die letzte Beobachtung des Rollouts).
                envs[i].reset_senden()
                unterwegs[i] = "reset"
            else:
                obs[i] = neu
                starts[i] = 0.0
                wartet.append(i)
    puffer.pos = puffer.buffer_size
    puffer.full = True
    letzte = politik.werte(obs)
    puffer.compute_returns_and_advantage(last_values=th.as_tensor(letzte), dones=starts)
    return {"obs": obs, "starts": starts, "letzte_werte": letzte}


def freies_ppo():
    """MaskablePPO, das an einer KampfVecEnv frei laufend sammelt (L-180); an jeder anderen Umgebung wie MaskablePPO.
    Als Funktion, damit `import kampfenv.vecenv` ohne sb3-contrib geht."""
    from sb3_contrib import MaskablePPO

    class FreiesPPO(MaskablePPO):
        def collect_rollouts(self, env, callback, rollout_buffer, n_rollout_steps: int, use_masking: bool = True) -> bool:
            if not (use_masking and isinstance(basis_venv(env), KampfVecEnv)):
                return super().collect_rollouts(env, callback, rollout_buffer, n_rollout_steps, use_masking)
            self.policy.set_training_mode(False)
            rollout_buffer.reset()
            callback.on_rollout_start()
            venv = basis_venv(env)
            zaehler = {"n": 0, "abbruch": False}

            def beim_uebergang(i, info, fertig):
                self.num_timesteps += 1
                self._update_info_buffer([info], np.array([fertig]))
                zaehler["n"] += 1
                if zaehler["n"] % venv.num_envs == 0:          # ein Rückruf je Vektorschritt wie im Gleichschritt
                    callback.update_locals({"infos": [info], "dones": np.array([fertig])})
                    if not callback.on_step():
                        zaehler["abbruch"] = True
            erg = frei_sammeln(venv, rollout_buffer, n_rollout_steps, Politik(self), self.gamma, self._last_obs,
                               self._last_episode_starts, beim_uebergang)
            self._last_obs = erg["obs"]
            self._last_episode_starts = erg["starts"]
            callback.on_rollout_end()
            return not zaehler["abbruch"]

    return FreiesPPO
