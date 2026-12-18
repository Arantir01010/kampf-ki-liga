"""pytest für KampfEnv (L-030). Braucht die Godot-Konsole (KAMPFKERN_GODOT oder werkzeuge/godot/) – ohne sie werden die Tests
übersprungen, nicht rot. Aufruf im Ordner training:  uv run pytest -q
"""
from __future__ import annotations

import hashlib

import numpy as np
import pytest

from kampfenv import KampfEnv
from kampfenv.grundlinien import Heuristik, zufall
from kampfenv.server import godot_finden

try:
    godot_finden()
    GODOT_FEHLT = False
except FileNotFoundError:
    GODOT_FEHLT = True

pytestmark = pytest.mark.skipif(GODOT_FEHLT, reason="Godot-Konsole nicht gefunden (KAMPFKERN_GODOT oder werkzeuge/godot/)")


@pytest.fixture(scope="module")
def env():
    e = KampfEnv()
    yield e
    e.close()


def test_raeume_kommen_vom_server(env):
    info = env.info_server
    assert env.observation_space.shape == (info["laenge"],) == (383,)        # Beobachtung Fassung 2 (L-240)
    assert env.action_space.n == info["aktionen"] == 196
    assert info["beobachtung_fassung"] == 2 and info["aktionen_fassung"] == 2   # I-520: Kreaturzauber; L-240: Zugleiste
    assert len(info["merkmale"]) * 2 * info["plaetze"] + len(info["global"]) == info["laenge"]
    assert info["feld_ab"] + info["spalten"] * info["zeilen"] == info["zauber_ab"]
    assert info["zauber_ab"] + info["zauber_slots"] * info["zauber_ziele"] == info["aktionen"]


def test_env_checker(env):
    from gymnasium.utils.env_checker import check_env

    check_env(env, skip_render_check=True)


def test_beobachtung_und_maske(env):
    obs, info = env.reset(seed=3)
    assert obs.dtype == np.float32 and obs.shape == (383,)
    assert np.all(obs >= 0.0) and np.all(obs <= 2.0)
    maske = env.action_masks()
    assert maske.dtype == bool and maske.shape == (196,)
    assert maske[0], "verteidigen gilt immer"
    assert sorted(np.flatnonzero(maske).tolist()) == sorted(info["erlaubt"])


def _verlauf(env, seed: int) -> str:
    """Ein Kampf mit einer festen Regel (immer die kleinste erlaubte Nummer über 1, sonst 0) als Prüfsumme."""
    h = hashlib.sha256()
    obs, info = env.reset(seed=seed)
    fertig = False
    while not fertig:
        h.update(obs.tobytes())
        kandidaten = [a for a in info["erlaubt"] if a > 1]
        obs, r, ende, abbruch, info = env.step(kandidaten[0] if kandidaten else 0)
        h.update(np.float64(r).tobytes())
        fertig = ende or abbruch
    h.update(str((info["sieger"], info["aktionen"], info["wert"])).encode())
    return h.hexdigest()


def test_gleicher_seed_gleicher_kampf(env):
    assert _verlauf(env, 17) == _verlauf(env, 17)
    assert _verlauf(env, 17) != _verlauf(env, 18)


def test_tausend_zufallskaempfe_ohne_ungueltige_aktion(env):
    rng = np.random.default_rng(5)
    ungueltig = siege = abgebrochen = schritte = 0
    for i in range(1000):
        obs, info = env.reset(seed=20_000 + i)
        fertig = False
        while not fertig:
            obs, r, ende, abbruch, info = env.step(zufall(rng, info["erlaubt"]))
            schritte += 1
            fertig = ende or abbruch
        ungueltig += info["ungueltig"]
        siege += 1 if info["gewonnen"] else 0
        abgebrochen += 1 if info["abgebrochen"] else 0
    print(f"\n1000 Zufallskämpfe: {schritte} Schritte, {siege} Siege, {abgebrochen} Abbrüche, {ungueltig} ungültige Aktionen")
    assert ungueltig == 0
    assert siege < 200, "der Zufall darf gegen 'wert' nicht oft gewinnen – sonst stimmt etwas an der Leitung nicht"


def test_heuristik_schlaegt_den_zufall(env):
    spieler = Heuristik(env.info_server)
    rng = np.random.default_rng(9)
    ergebnis = {}
    for name in ["zufall", "heuristik"]:
        summe = 0.0
        for i in range(96):
            obs, info = env.reset(seed=30_000 + i)
            fertig = False
            while not fertig:
                a = zufall(rng, info["erlaubt"]) if name == "zufall" else spieler(obs, info["erlaubt"])
                obs, r, ende, abbruch, info = env.step(a)
                summe += r
                fertig = ende or abbruch
        ergebnis[name] = summe / 96
    print(f"\nmittlere Belohnung je Kampf: Zufall {ergebnis['zufall']:+.3f}, Heuristik {ergebnis['heuristik']:+.3f}")
    assert ergebnis["heuristik"] > ergebnis["zufall"]


# ---------------------------------------------------------------- L-150: viele Umgebungen in einem Prozess
def test_protokoll_2_binaer(env):
    """KampfEnv holt die Beobachtung als float32 (Protokoll 2); ein Client ohne Angabe bekommt weiter die Liste."""
    assert env.info_server["protokoll"] == 2 and env.info_server["format"] == "f32"
    from kampfenv.server import Kampfserver

    with Kampfserver() as alt:
        assert alt.info["format"] == "liste"


def test_vecenv_spielt_wie_einzelne_umgebungen():
    """KampfVecEnv (Senden an alle, dann Abholen) ergibt dieselben Kämpfe wie einzeln geführte KampfEnv mit denselben
    Seeds – samt automatischem Neustart nach dem Ende eines Kampfes."""
    from kampfenv.vecenv import KampfVecEnv

    def regel(masken):
        return np.array([next((a for a in np.flatnonzero(m) if a > 1), 0) for m in masken])

    def verlauf_vec() -> list[str]:
        venv = KampfVecEnv([lambda: KampfEnv(lernseite="wechselnd") for _ in range(3)])
        venv.seed(40)
        h = [hashlib.sha256() for _ in range(3)]
        obs = venv.reset()
        for _ in range(60):
            for i in range(3):
                h[i].update(obs[i].tobytes())
            obs, r, fertig, _ = venv.step(regel(venv.env_method("action_masks")))
            for i in range(3):
                h[i].update(np.float32(r[i]).tobytes() + bytes([bool(fertig[i])]))    # VecEnv hält float32
        venv.close()
        return [x.hexdigest() for x in h]

    def verlauf_einzeln(i: int) -> str:
        e = KampfEnv(lernseite="wechselnd")
        h = hashlib.sha256()
        obs, _ = e.reset(seed=40 + i)
        for _ in range(60):
            h.update(obs.tobytes())
            obs, r, ende, abbruch, _ = e.step(regel([e.action_masks()])[0])
            h.update(np.float32(r).tobytes() + bytes([bool(ende or abbruch)]))
            if ende or abbruch:
                obs, _ = e.reset()
        e.close()
        return h.hexdigest()

    assert verlauf_vec() == [verlauf_einzeln(i) for i in range(3)]


def test_liga_gegner_netz(tmp_path):
    """L-120: ein eingefrorenes Netz als Gegner ("netz:<Datei>") spielt; ohne Pool bleibt der Befehl bei der Regel."""
    import json as _json
    from kampfenv.server import PROJEKT

    # I-520: data/kampfnetz.json kann aus einer älteren Fassung stammen (dann lehnt der Kern es ab) -- der Test nimmt das
    # Prüfnetz der Regeltests, das pruefnetz_bauen.py immer zur aktuellen Nummerierung baut.
    probe = _json.load(open(PROJEKT / "tests" / "daten" / "ki_netz_probe.json", encoding="utf-8"))["netz"]
    netz = tmp_path / "pruefnetz.json"
    netz.write_text(_json.dumps(probe), encoding="utf-8")
    e = KampfEnv(lernseite=0)
    e.reset(seed=5)
    assert e._befehl["gegner"] == "wert"
    e.gegner_pool, e.anteil_regel = [str(netz.resolve())], 0.0
    e.reset(seed=5)
    assert e._befehl["gegner"].startswith("netz:")
    fertig, info = False, {}
    while not fertig:
        _, _, a, b, info = e.step(0)
        fertig = a or b
    assert info["sieger"] in (0, 1, -1)
    e.close()


# ---------------------------------------------------------------- L-180: Sammeln ohne Gleichtakt
class _FestePolitik:
    """Deterministische Politik für den Vergleich: erste erlaubte Aktion über 1, Wert und log-Wahrscheinlichkeit aus der
    Beobachtung – unabhängig davon, in welchem Stapel eine Beobachtung ankommt."""

    def waehlen(self, obs, masken):
        a = np.array([next((x for x in np.flatnonzero(m) if x > 1), 0) for m in masken])
        return a, self.werte(obs), -np.asarray(obs, np.float64).mean(axis=1)

    def werte(self, obs):
        return np.asarray(obs, np.float64) @ np.linspace(-0.01, 0.01, np.asarray(obs).shape[1])


def test_freies_sammeln_gleicht_dem_gleichschritt():
    """Frei laufend gesammelt steht im Rollout-Puffer Zeile für Zeile dasselbe wie im Gleichschritt von MaskablePPO:
    Beobachtungen, Aktionen, Belohnungen (samt Ertrag bei Zeitabbruch), Episodenanfänge, Werte, Masken, Vorteile, Erträge."""
    import torch as th
    from gymnasium import spaces
    from sb3_contrib.common.maskable.buffers import MaskableRolloutBuffer

    from kampfenv.vecenv import KampfVecEnv, frei_sammeln

    n, anzahl, gamma = 40, 3, 0.99
    pol = _FestePolitik()

    def umgebungen():
        # die dritte mit knapper Reißleine: Zeitabbrüche mitten im Rollout (Ertrag über den Wert der Endbeobachtung)
        venv = KampfVecEnv([lambda k=k: KampfEnv(lernseite="wechselnd", max_aktionen=14 if k == 2 else 300)
                            for k in range(anzahl)])
        venv.seed(50)
        return venv, venv.reset()

    def puffer(venv):
        return MaskableRolloutBuffer(n, venv.observation_space, spaces.Discrete(venv.action_space.n), device="cpu",
                                     gamma=gamma, gae_lambda=0.95, n_envs=anzahl)

    # Gleichschritt wie MaskablePPO.collect_rollouts
    venv, obs = umgebungen()
    ref = puffer(venv)
    starts = np.ones(anzahl)
    abbrueche = 0
    for _ in range(n):
        masken = np.stack(venv.env_method("action_masks"))
        a, v, lp = pol.waehlen(obs, masken)
        neu, r, fertig, infos = venv.step(a)
        r = r.astype(np.float64)
        for i in range(anzahl):
            if fertig[i] and infos[i].get("TimeLimit.truncated"):
                r[i] += gamma * pol.werte(infos[i]["terminal_observation"][None, :])[0]
                abbrueche += 1
        ref.add(obs, a.reshape(-1, 1), r, starts, th.as_tensor(v), th.as_tensor(lp), action_masks=masken)
        obs, starts = neu, fertig.astype(np.float64)
    ref.compute_returns_and_advantage(last_values=th.as_tensor(pol.werte(obs)), dones=starts)
    venv.close()
    ref_obs, ref_starts = obs, starts
    assert abbrueche > 0, "kein Zeitabbruch im Rollout – der Fall bleibt ungeprüft"

    venv, obs = umgebungen()
    frei = puffer(venv)
    erg = frei_sammeln(venv, frei, n, pol, gamma, obs, np.ones(anzahl))
    venv.close()

    for feld in ("observations", "actions", "rewards", "episode_starts", "values", "log_probs", "action_masks",
                 "advantages", "returns"):
        np.testing.assert_allclose(getattr(frei, feld), getattr(ref, feld), rtol=1e-6, atol=1e-6, err_msg=feld)
    np.testing.assert_array_equal(erg["obs"], ref_obs)
    np.testing.assert_array_equal(erg["starts"], ref_starts)
