"""Der erste gelernte Kampfagent (L-040): Vortraining am Lehrer, dann MaskablePPO gegen die Kampf-KI des Ports.

  uv run lernen_ppo.py sammeln     --name lauf1 [--proben 300000] [--prozesse 8] [--epsilon 0.1]
  uv run lernen_ppo.py vortraining --name lauf1 [--epochen 12]
  uv run lernen_ppo.py ppo         --name lauf1 [--schritte 3000000] [--envs 8] [--gegner wert] [--fortsetzen]
  uv run lernen_ppo.py alles       --name lauf1                       (alle drei nacheinander)

Alles landet unter `laeufe/<name>/` (unversioniert, INV-9): `lehrerdaten.npz`, `vortraining.pt`, `modell.zip`,
`bestes.zip`, `letzter.zip`, `verlauf.jsonl`, `puls.json` und `bericht.json` (Datum, Schritte, Dauer, Hardware – INV-3).

Wer den Lauf nicht selbst entwirft, ruft nicht dieses Skript, sondern **`ablauf.py`** (Stufen mit Schranken, ABLAUF.md).
Der PPO-Lauf dauert länger als ein Werkzeugaufruf: er schreibt nach jeder Sammelrunde `puls.json` (Zeit, Schritte) und
bei jeder Bewertung `letzter.zip`; `--fortsetzen` macht dort weiter, wo ein abgebrochener Lauf stand.

**Warum ein Lehrer:** der Aktionsraum hat 136 Nummern, davon 120 Felder; eine zufällige Politik läuft fast nur herum
und gewinnt gegen `wert` 1,5 % bis 7,5 % der Kämpfe (L-030). PPO von dort aus bräuchte Millionen Kämpfe, um überhaupt
anzugreifen. Der Server nennt deshalb auf Wunsch je Zug die Nummer, die `Rules_KI_Kampf.wahl` hier nähme; das Netz lernt
zuerst, den Lehrer nachzuahmen (Kreuzentropie unter der Maske, dazu der Wertkopf auf die erlebten Erträge), und PPO
verbessert von dort aus. Gesammelt wird mit einer ε-Beimischung zufälliger Züge, damit das Netz auch Lagen sieht, in
die der Lehrer selbst nie käme.

**Das Netz** (L-080): Perzeptron 369-128-128-136 mit tanh, 81 416 Gewichte; der Wertkopf ist ein zweites, getrenntes
Perzeptron und wird nicht exportiert. Vorwärtslauf in reinem GDScript: 1,6 ms [Messung 21.09.2026, Ryzen 7 9800X3D].
"""
from __future__ import annotations

import argparse
import json
import multiprocessing as mp
import os
import platform
import sys
import time
from datetime import datetime
from pathlib import Path
from types import SimpleNamespace

import numpy as np

HIER = Path(__file__).resolve().parent
LAEUFE = HIER / "laeufe"
NETZ = dict(pi=[128, 128], vf=[128, 128])
GAMMA = 0.995
FEST_ANTEIL = 0.25            # Anteil der festen Trainingspaare neben den gewürfelten Armeen [Annahme]


# ---------------------------------------------------------------- Hilfen
def hardware(geraet: str = "cpu") -> dict:
    cpu = platform.processor()
    try:
        import winreg
        with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, r"HARDWARE\DESCRIPTION\System\CentralProcessor\0") as k:
            cpu = str(winreg.QueryValueEx(k, "ProcessorNameString")[0]).strip()
    except OSError:
        pass
    import torch
    hw = {"cpu": cpu, "kerne_logisch": os.cpu_count(), "system": platform.platform(),
          "python": platform.python_version(), "torch": torch.__version__, "geraet": geraet}
    if geraet != "cpu" and torch.cuda.is_available():          # L-250: ROCm-PyTorch meldet die Radeon als "cuda"
        hw["gpu"] = torch.cuda.get_device_name(0)
        hw["hip"] = getattr(torch.version, "hip", None)
    return hw


def geraet_von(a) -> str:
    """L-250: Planfeld `geraet` ("cpu", Vorgabe wie bisher, oder "cuda" = Grafikkarte über ROCm-PyTorch)."""
    return str(getattr(a, "geraet", None) or "cpu")


def bericht_lesen(ordner: Path) -> dict:
    p = ordner / "bericht.json"
    return json.load(open(p, encoding="utf-8")) if p.is_file() else {}


def bericht_schreiben(ordner: Path, bericht: dict) -> None:
    with open(ordner / "bericht.json", "w", encoding="utf-8", newline="\n") as f:
        json.dump(bericht, f, ensure_ascii=False, indent=1)
        f.write("\n")


def wuerfel_bauen(fest_anteil: float = FEST_ANTEIL, mischen: float = 0.0, armeen: dict | None = None):
    """`armeen` (L-290, Plan-Feld oberster Ebene): weitere Schlüssel für den Würfel – held_anteil, held_stufe,
    held_klassen, koeder, ohne_probe (kampfenv.armeen). Ohne das Feld wie bisher."""
    from kampfenv import pruefarmeen
    from kampfenv.armeen import Armeewuerfel
    return Armeewuerfel(feste_paare=pruefarmeen("training"), fest_anteil=fest_anteil, mischen=mischen, **(armeen or {}))


def auswahlpaare(n: int = 24, keim: int = 777) -> list[dict]:
    """L-120: eine feste Menge gewürfelter Armeen, auf der `bestes.zip` gewählt wird -- weder Trainingspaare noch
    Rückhalt (der bleibt die Abnahme, nie Wegweiser). Gleicher Keim, gleiche Paare."""
    from kampfenv.armeen import Armeewuerfel
    w, rng = Armeewuerfel(), np.random.default_rng(keim)
    return [w(rng) for _ in range(n)]


# ---------------------------------------------------------------- 1. Lehrerdaten sammeln
def _sammle(auftrag: tuple) -> dict:
    """Ein Prozess, eine Umgebung: spielt den Lehrer mit ε-Beimischung und merkt sich Lage, Maske, Lehrernummer, Ertrag."""
    rang, proben, epsilon, seed, armeen = auftrag
    from kampfenv import KampfEnv
    env = KampfEnv(paare=wuerfel_bauen(armeen=armeen), lernseite="wechselnd", gegner="wert", lehrer="wert")
    rng = np.random.default_rng(seed)
    b_alle = np.zeros((proben, env.laenge), np.float16)
    m_alle = np.zeros((proben, env.aktionen), bool)
    l_alle = np.zeros(proben, np.int16)
    g_alle = np.zeros(proben, np.float32)
    n = kaempfe = siege = 0
    while n < proben:
        b, info = env.reset(seed=int(rng.integers(2**31 - 1)))
        anfang, belohnungen, fertig = n, [], False
        while not fertig:
            lehrer = int(info["lehrer"])
            if n < proben and lehrer >= 0:
                b_alle[n], m_alle[n], l_alle[n] = b, env.action_masks(), lehrer
                n += 1
                gemerkt = True
            else:
                gemerkt = False
            if lehrer < 0 or rng.random() < epsilon:
                aktion = int(rng.choice(info["erlaubt"]))
            else:
                aktion = lehrer
            b, r, ende, abbruch, info = env.step(aktion)
            if gemerkt:
                belohnungen.append(float(r))
            elif belohnungen:
                belohnungen[-1] += float(r)          # ein nicht gemerkter Zug: sein Ertrag gehört zum vorigen
            fertig = ende or abbruch
        ertrag = 0.0
        for i in range(len(belohnungen) - 1, -1, -1):
            ertrag = belohnungen[i] + GAMMA * ertrag
            g_alle[anfang + i] = ertrag
        kaempfe += 1
        siege += 1 if info.get("gewonnen") else 0
    haenger = int(env.haenger)
    env.close()
    return {"b": b_alle, "m": m_alle, "l": l_alle, "g": g_alle, "kaempfe": kaempfe, "siege": siege, "haenger": haenger}


def sammeln(a: argparse.Namespace, ordner: Path) -> None:
    t0 = time.perf_counter()
    je = a.proben // a.prozesse
    armeen = getattr(a, "armeen", None)              # L-290: Helden und Köder im Würfel (Plan-Feld armeen)
    auftraege = [(i, je, a.epsilon, 1000 + i, armeen) for i in range(a.prozesse)]
    print(f"== Lehrerdaten: {a.prozesse} Prozesse × {je} Züge, Lehrer 'wert', ε = {a.epsilon} ==", flush=True)
    with mp.get_context("spawn").Pool(a.prozesse) as pool:
        teile = pool.map(_sammle, auftraege)
    daten = {k: np.concatenate([t[k] for t in teile]) for k in ["b", "m", "l", "g"]}
    np.savez_compressed(ordner / "lehrerdaten.npz", **daten)
    dauer = time.perf_counter() - t0
    kaempfe, siege = sum(t["kaempfe"] for t in teile), sum(t["siege"] for t in teile)
    print(f"   {len(daten['l'])} Züge aus {kaempfe} Kämpfen in {dauer:.0f} s ({len(daten['l']) / dauer:.0f} Züge/s); "
          f"der Lehrer mit ε-Zügen gewann {100.0 * siege / kaempfe:.1f} %", flush=True)
    bericht = bericht_lesen(ordner)
    bericht["sammeln"] = {"datum": datetime.now().isoformat(timespec="seconds"), "zuege": int(len(daten["l"])),
                          "kaempfe": kaempfe, "lehrer": "wert", "epsilon": a.epsilon, "prozesse": a.prozesse,
                          "siegquote_lehrer_mit_epsilon": round(siege / kaempfe, 4), "dauer_s": round(dauer, 1),
                          "haenger": sum(t["haenger"] for t in teile),
                          "armeen": f"gewürfelt (kampfenv.armeen), dazu {FEST_ANTEIL:.0%} feste Trainingspaare"
                                    + (f", Würfel {json.dumps(armeen, ensure_ascii=False)}" if armeen else "")}
    bericht_schreiben(ordner, bericht)


# ---------------------------------------------------------------- 2. Vortraining am Lehrer
def ppo_klasse(a: argparse.Namespace | None = None):
    """MaskablePPO, mit `--sammeln frei` die Unterklasse, die jede Umgebung frei laufen lässt (L-180). Vorgabe bleibt
    der Gleichschritt, damit alte Pläne und ihre Prüfsummen gleich rechnen."""
    if getattr(a, "sammeln", "gleich") == "frei":
        from kampfenv.vecenv import freies_ppo
        return freies_ppo()
    from sb3_contrib import MaskablePPO
    return MaskablePPO


def modell_bauen(env, a: argparse.Namespace | None = None, ordner: Path | None = None):
    import torch
    MaskablePPO = ppo_klasse(a)
    torch.set_num_threads(int(getattr(a, "faeden", 4)))
    kw = {}
    if a is not None and hasattr(a, "lernrate"):
        lr = float(a.lernrate)
        # L-120: `lernrate_plan` "linear" senkt die Lernrate über den Lauf auf null (SB3: Anteil der verbleibenden Schritte)
        lernrate = (lambda rest, lr=lr: lr * rest) if getattr(a, "lernrate_plan", "konstant") == "linear" else lr
        kw = dict(learning_rate=lernrate, n_steps=a.n_schritte, batch_size=a.stapel, n_epochs=a.epochen_ppo,
                  ent_coef=a.entropie, clip_range=a.clip, target_kl=a.ziel_kl)
    # L-120: `netz` = "mlp" (Perzeptron über 14 feste Plätze, Vorgabe) oder "stapel" (geteilte Gewichte je Stapel,
    # kampfenv/stapelnetz.py)
    if getattr(a, "netz", "mlp") == "stapel":
        from kampfenv.stapelnetz import StapelPolitik
        # L-250: `stapel_netz` (Plan) setzt die Breiten {h, c, kritiker}; ohne das Feld das Netz des Ports (h 64, c 112)
        stapel_kw = {"kritiker_art": getattr(a, "kritiker", "mlp")}
        for k, v in dict(getattr(a, "stapel_netz", None) or {}).items():
            stapel_kw[k] = tuple(v) if isinstance(v, list) else v
        politik, politik_kw = StapelPolitik, {"stapel_kwargs": stapel_kw}
    else:
        politik, politik_kw = "MlpPolicy", dict(net_arch=NETZ)
    return MaskablePPO(politik, env, policy_kwargs=politik_kw, gamma=GAMMA, gae_lambda=0.95,
                       vf_coef=0.5, max_grad_norm=0.5, verbose=0, device=geraet_von(a), seed=1,
                       tensorboard_log=str(ordner / "tb") if ordner is not None else None, **kw)


class Raumhalter:
    """Nur die Räume – damit das Vortraining kein Godot braucht."""

    def __new__(cls, laenge: int, aktionen: int):
        import gymnasium as gym
        from gymnasium import spaces

        class _Raumhalter(gym.Env):
            observation_space = spaces.Box(0.0, 2.0, (laenge,), np.float32)
            action_space = spaces.Discrete(aktionen)

            def reset(self, *, seed=None, options=None):
                return np.zeros(laenge, np.float32), {}

            def step(self, action):
                return np.zeros(laenge, np.float32), 0.0, True, False, {}

            def action_masks(self):
                return np.ones(aktionen, bool)

        return _Raumhalter()


def vortraining(a: argparse.Namespace, ordner: Path) -> None:
    import torch
    t0 = time.perf_counter()
    d = np.load(ordner / "lehrerdaten.npz")
    b, m, l, g = d["b"].astype(np.float32), d["m"], d["l"].astype(np.int64), d["g"]
    n = len(l)
    rng = np.random.default_rng(3)
    reihe = rng.permutation(n)
    pruef, lern = reihe[: n // 20], reihe[n // 20:]
    from kampfenv.stapelnetz import politik_gewichte
    netz = getattr(a, "netz", "mlp")
    geraet = geraet_von(a)
    modell = modell_bauen(Raumhalter(b.shape[1], m.shape[1]),
                          SimpleNamespace(netz=netz, kritiker=getattr(a, "kritiker", "mlp"), geraet=geraet,
                                          stapel_netz=getattr(a, "stapel_netz", None)))
    politik = modell.policy
    gewichte = politik_gewichte(politik)
    print(f"== Vortraining: {n} Züge, Netz {NETZ['pi'] if netz == 'mlp' else netz} mit {gewichte} Gewichten im "
          f"Politikteil ==", flush=True)
    # L-250: `forschung` (Plan) erlaubt ein größeres Netz – es wird gemessen, nie in den Port übernommen (die Abnahme
    # prüft die Grenze als Schranke `gewichte`)
    # Helden-Stufe 3: in Beobachtung Fassung 3 gilt die Grenze von Export und Liga für Fassung 3 (150 000, Stufe 2)
    fassung = int(getattr(politik.mlp_extractor, "fassung", 2)) if netz == "stapel" else 2
    grenze = 150_000 if fassung == 3 else 100_000
    assert gewichte < grenze or getattr(a, "forschung", False), \
        f"L-080: das Politiknetz bleibt unter {grenze} Gewichten (Beobachtung Fassung {fassung})"
    optimierer = torch.optim.Adam(politik.parameters(), lr=a.lernrate_vor)
    plan = torch.optim.lr_scheduler.CosineAnnealingLR(optimierer, T_max=a.epochen, eta_min=a.lernrate_vor / 50)
    tb, tm, tl, tg = (torch.as_tensor(x).to(geraet) for x in (b, m, l, g))
    stapel = 1024

    def pruefen() -> tuple[float, float]:
        politik.set_training_mode(False)
        with torch.no_grad():
            verteilung = politik.get_distribution(tb[pruef], action_masks=tm[pruef])
            treffer = (verteilung.distribution.probs.argmax(dim=1) == tl[pruef]).float().mean().item()
            verlust = -verteilung.log_prob(tl[pruef]).mean().item()
        return treffer, verlust

    verlauf = []
    for epoche in range(a.epochen):
        politik.set_training_mode(True)
        rng.shuffle(lern)
        for i in range(0, len(lern), stapel):
            idx = lern[i:i + stapel]
            werte, logp, _ = politik.evaluate_actions(tb[idx], tl[idx], action_masks=tm[idx])
            verlust = -logp.mean() + 0.5 * torch.nn.functional.mse_loss(werte.flatten(), tg[idx])
            optimierer.zero_grad()
            verlust.backward()
            torch.nn.utils.clip_grad_norm_(politik.parameters(), 1.0)
            optimierer.step()
        plan.step()
        treffer, ce = pruefen()
        verlauf.append({"epoche": epoche + 1, "treffer": round(treffer, 4), "kreuzentropie": round(ce, 4)})
        print(f"   Epoche {epoche + 1:2d}: Übereinstimmung mit dem Lehrer {100 * treffer:5.1f} %, Kreuzentropie {ce:.4f}", flush=True)
    torch.save(politik.state_dict(), ordner / "vortraining.pt")
    modell.save(ordner / "vortraining.zip")
    dauer = time.perf_counter() - t0
    bericht = bericht_lesen(ordner)
    bericht["vortraining"] = {"datum": datetime.now().isoformat(timespec="seconds"), "zuege": int(n),
                              "epochen": a.epochen, "lernrate": a.lernrate_vor, "netz": NETZ["pi"] if netz == "mlp" else netz,
                              "gewichte_politik": int(gewichte), "verlauf": verlauf, "dauer_s": round(dauer, 1),
                              "geraet": geraet, "stapel_netz": getattr(a, "stapel_netz", None)}
    bericht_schreiben(ordner, bericht)


# ---------------------------------------------------------------- 3. PPO
def _fabrik(rang: int, gegner: str, fest_anteil: float = FEST_ANTEIL, mischen: float = 0.0,
            lernseite: int | str = "wechselnd", sieg_gewicht: float = 1.0, armeen: dict | None = None,
            gegner_mix: list | None = None, formung: float = 0.0, formung_gewichte: dict | None = None,
            formung_abklingen: int = 0, angreifer_anteil: float | None = None, pfsp=None,
            vorteil_anteil: float | None = None):
    def bauen():
        from kampfenv import KampfEnv
        env = KampfEnv(paare=wuerfel_bauen(fest_anteil, mischen, armeen), lernseite=lernseite, gegner=gegner,
                       sieg_gewicht=sieg_gewicht)
        # L-300: Gegnermix je Kampf und potenzialbasierte Formung (Vorgabe: aus, alles wie vorher)
        env.gegner_mix = [(str(g), float(w)) for g, w in (gegner_mix or [])]
        env.formung, env.formung_gamma = float(formung), GAMMA
        env.formung_gewichte, env.formung_abklingen = formung_gewichte, int(formung_abklingen)
        env.angreifer_anteil = angreifer_anteil         # L-310: None = Münzwurf wie bisher
        env.pfsp = pfsp                                 # L-320: geteilter Stand, None = feste Mix-Gewichte
        env.vorteil_anteil = vorteil_anteil             # L-320: None = kein Angreifer-Lehrplan
        return env
    return bauen


def vorteil_bei(schritte: int, ziel: int, vorteil: float, ende_anteil: float) -> float:
    """L-320: Angreifer-Vorteil nach `schritte` von `ziel` – linear von `vorteil` auf 0 bei `ende_anteil` der Schritte."""
    ende = ende_anteil * ziel
    return max(0.0, vorteil * (1.0 - schritte / ende)) if ende > 0 else 0.0


def ppo(a: argparse.Namespace, ordner: Path) -> None:
    import torch
    from stable_baselines3.common.callbacks import BaseCallback
    from stable_baselines3.common.vec_env import VecMonitor

    from kampfenv.vecenv import KampfVecEnv

    from kampfenv import KampfEnv, pruefarmeen
    from kampfenv.bewertung import bewerte, politik_modell, zeile

    # L-120: der losgelöste Lauf l120_a endete am 23.09.2026 ohne Zeile im Protokoll. Ein Absturz schreibt jetzt seinen
    # Stapel nach ppo.log (faulthandler), ein geordnetes Ende eine Schlusszeile; fehlt beides, wurde der Prozess von
    # außen beendet.
    import atexit
    import faulthandler
    faulthandler.enable()
    atexit.register(lambda: print(f"== PPO-Prozess endet ({time.strftime('%H:%M:%S')}) ==", flush=True))
    t0 = time.perf_counter()
    # L-150: alle Umgebungen im Hauptprozess, die Godot-Server rechnen gleichzeitig (statt je Umgebung ein Python-Prozess)
    # L-120: Anteil fester Trainingspaare im Würfel und Menge für die Wahl von bestes.zip aus dem Plan (Vorgabe wie lauf1)
    fest_anteil = float(getattr(a, "fest_anteil", FEST_ANTEIL))
    # L-070: `mischen` würfelt die Stapelreihenfolge (Plätze in Beobachtung und Aktionen) eines Anteils der Armeen;
    # Vorgabe 0 wie bisher
    mischen = float(getattr(a, "mischen", 0.0))
    # L-120: ein Netz je Seite lernt nur als Angreifer (0) oder Verteidiger (1); Vorgabe beide Seiten im Wechsel
    lernseite = getattr(a, "lernseite", "wechselnd")
    lernseite = lernseite if lernseite == "wechselnd" else int(lernseite)
    # L-120: Gewicht des Endergebnisses in der Belohnung (Vorgabe 1 wie seit L-040, lernen/kampfserver.gd)
    sieg_gewicht = float(getattr(a, "sieg_gewicht", 1.0))
    armeen = getattr(a, "armeen", None)              # L-290: Helden und Köder im Würfel (Plan-Feld armeen)
    gegner_mix = [(g if not g.startswith("netz:") else "netz:" + str((HIER / g[5:]).resolve()), w)
                  for g, w in (getattr(a, "gegner_mix", None) or [])]
    # L-320: PFSP – ein Stand für alle Umgebungen (alle im Hauptprozess, L-150); Gegner sind die des Gegnermixes
    pfsp = None
    if getattr(a, "pfsp", None) is not None:
        from kampfenv.pfsp import PfspStand
        if not gegner_mix:
            raise SystemExit("--pfsp braucht --gegner-mix (die Gegner des Pools)")
        pfsp = PfspStand.aus_optionen([g for g, _ in gegner_mix], a.pfsp)
    # L-320: Angreifer-Lehrplan, Vorteil fällt über `vorteil_ende` der Schritte linear von angreifer_vorteil auf 0
    vorteil = float(getattr(a, "angreifer_vorteil", 0.0) or 0.0)
    vorteil_anteil = float(getattr(a, "vorteil_anteil", 0.5)) if vorteil > 0 else None

    def vorteil_jetzt(schritte: int) -> float:
        return vorteil_bei(schritte, a.schritte, vorteil, float(getattr(a, "vorteil_ende", 0.6)))

    venv = VecMonitor(KampfVecEnv([_fabrik(i, a.gegner, fest_anteil, mischen, lernseite, sieg_gewicht, armeen,
                                           gegner_mix, float(getattr(a, "formung", 0.0)),
                                           getattr(a, "formung_gewichte", None),
                                           int(float(getattr(a, "formung_abklingen", 0.0)) * a.schritte / max(1, a.envs)),
                                           getattr(a, "angreifer_anteil", None), pfsp, vorteil_anteil)
                                   for i in range(a.envs)]))
    letzter = ordner / "letzter.zip"
    verlauf_datei = ordner / "verlauf.jsonl"
    fortgesetzt = bool(a.fortsetzen) and letzter.is_file()
    pfsp_datei = ordner / "pfsp.json"
    if pfsp is not None and fortgesetzt and pfsp_datei.is_file():   # L-320: Fenster über das Fortsetzen hinweg
        pfsp.laden(json.load(open(pfsp_datei, encoding="utf-8")))
    if fortgesetzt:
        MaskablePPO = ppo_klasse(a)
        torch.set_num_threads(int(getattr(a, "faeden", 4)))
        modell = MaskablePPO.load(letzter, env=venv, device=geraet_von(a), tensorboard_log=str(ordner / "tb"))
        print(f"== PPO fortgesetzt ab {letzter.name} bei {modell.num_timesteps} Schritten ==", flush=True)
    else:
        modell = modell_bauen(venv, a, ordner)
        start = Path(a.von) if a.von else ordner / "vortraining.pt"
        if start.is_file() and not a.ohne_vortraining:
            modell.policy.load_state_dict(torch.load(start, map_location=geraet_von(a)))
            print(f"== PPO ab {start.name} ==", flush=True)
        else:
            print("== PPO ohne Vortraining ==", flush=True)
        if verlauf_datei.is_file():
            verlauf_datei.unlink()                       # ein neuer Lauf beginnt mit leerem Verlauf
    paare = auswahlpaare() if getattr(a, "auswahl", "training") == "gewuerfelt" else pruefarmeen("training")
    pruef_env = KampfEnv(paare=paare, gegner=a.gegner)

    # L-120 Selbstspiel-Liga: {"anteil_regel": p, "alle": n, "max": m, "start": [Netzdateien]}. Je Kampf spielt mit Anteil p
    # die Regel a.gegner, sonst ein eingefrorenes Netz aus dem Pool; alle n Schritte kommt der jetzige Stand dazu (die
    # letzten m bleiben, die Startnetze immer). Die Bewertung misst weiter nur gegen a.gegner – der Maßstab bleibt.
    liga = dict(getattr(a, "liga", None) or {})
    liga_ordner = ordner / "liga"
    start_netze = [str((HIER / p).resolve()) for p in liga.get("start", [])]

    def liga_setzen() -> None:
        eigene = sorted(liga_ordner.glob("netz_*.json"), key=lambda q: int(q.stem.split("_")[1]))[-int(liga.get("max", 8)):]
        pool = start_netze + [str(q.resolve()) for q in eigene]
        venv.set_attr("gegner_pool", pool)
        venv.set_attr("anteil_regel", float(liga.get("anteil_regel", 1.0)))

    def liga_einfrieren(model, schritte: int) -> None:
        from export_kampfnetz import schichten_lesen
        info = venv.get_attr("info_server")[0]
        doc = {"_quelle": f"training/lernen_ppo.py, Liga von {ordner.name} bei {schritte} Schritten (L-120)", "fassung": 1,
               "freigabe": "ungeprueft", "beobachtung_fassung": int(info["beobachtung_fassung"]),
               "aktionen_fassung": int(info["aktionen_fassung"]), "aktivierung": "tanh", "schichten": schichten_lesen(model)}
        doc["eingang"], doc["ausgang"] = doc["schichten"][0]["ein"], doc["schichten"][-1]["aus"]
        liga_ordner.mkdir(exist_ok=True)
        with open(liga_ordner / f"netz_{schritte}.json", "w", encoding="utf-8", newline="\n") as f:
            json.dump(doc, f, separators=(",", ":"))
        liga_setzen()

    if liga:
        liga_setzen()
        print(f"== Liga: Regel '{a.gegner}' mit Anteil {liga.get('anteil_regel')}, Pool {len(venv.get_attr('gegner_pool')[0])} Netze ==",
              flush=True)

    class Bewerter(BaseCallback):
        def __init__(self):
            super().__init__()
            self.naechste = 0
            self.liga_naechste = int(liga.get("alle", 500_000)) if liga else 0
            self.beste = -1.0
            self.haenger_stand = 0
            self.verlauf: list[dict] = []
            if fortgesetzt and verlauf_datei.is_file():
                self.verlauf = [json.loads(z) for z in open(verlauf_datei, encoding="utf-8") if z.strip()]
                self.beste = max([e["siegquote"] for e in self.verlauf], default=-1.0)
            # Hänger aus dem Teil des Laufs vor dem Fortsetzen stehen im Puls – die Umgebungen zählen wieder ab null.
            self.haenger_vorher = 0
            if fortgesetzt and (ordner / "puls.json").is_file():
                self.haenger_vorher = int(json.load(open(ordner / "puls.json", encoding="utf-8")).get("haenger", 0))

        def haenger(self) -> int:
            return self.haenger_vorher + int(sum(venv.get_attr("haenger"))) + int(pruef_env.haenger)

        def _messen(self) -> None:
            e = bewerte(politik_modell(self.model), paare, seeds=a.pruef_seeds, gegner=a.gegner, env=pruef_env)
            eintrag = {"schritte": int(self.num_timesteps), "siegquote": e["siegquote"], "erhalten": e["erhalten"],
                       "angreifer": e["je_seite"]["0"]["siegquote"], "verteidiger": e["je_seite"]["1"]["siegquote"],
                       "kaempfe": e["kaempfe"], "abbrueche": e["abbrueche"], "minuten": round((time.perf_counter() - t0) / 60, 1)}
            self.verlauf.append(eintrag)
            with open(verlauf_datei, "a", encoding="utf-8", newline="\n") as f:
                f.write(json.dumps(eintrag, ensure_ascii=False) + "\n")
            print("   " + zeile(f"{self.num_timesteps:>9} Schritte", e), flush=True)
            if pfsp is not None:                         # L-320: aktuelle Gewichte je Bewertung
                print("   " + pfsp.zeile(), flush=True)
                with open(pfsp_datei, "w", encoding="utf-8", newline="\n") as f:
                    json.dump({"schritte": int(self.num_timesteps), **pfsp.als_dict()}, f, ensure_ascii=False)
            if vorteil_anteil is not None:
                print(f"   Angreifer-Vorteil: {100 * vorteil_jetzt(int(self.num_timesteps)):.1f} % "
                      f"in {100 * vorteil_anteil:.0f} % der Angriffe der Lernseite", flush=True)
            if e["siegquote"] > self.beste:
                self.beste = e["siegquote"]
                self.model.save(ordner / "bestes.zip")
            self.model.save(letzter)
            self.haenger_stand = self.haenger()

        def _puls(self) -> None:
            with open(ordner / "puls.json", "w", encoding="utf-8", newline="\n") as f:
                json.dump({"zeit": time.time(), "schritte": int(self.num_timesteps), "ziel": int(a.schritte),
                           "bewertungen": len(self.verlauf), "beste_siegquote": self.beste,
                           "haenger": self.haenger_stand}, f)

        def _on_training_start(self) -> None:
            if vorteil_anteil is not None:
                venv.set_attr("angreifer_vorteil", vorteil_jetzt(int(self.num_timesteps)))
            if not fortgesetzt:
                self._messen()
            self._puls()
            self.naechste = self.num_timesteps + a.bewerten_alle

        def _on_step(self) -> bool:
            return True

        def _on_rollout_end(self) -> None:
            if vorteil_anteil is not None:               # L-320: wirkt ab dem nächsten Kampf
                venv.set_attr("angreifer_vorteil", vorteil_jetzt(int(self.num_timesteps)))
            if self.num_timesteps >= self.naechste:
                self._messen()
                self.naechste = self.num_timesteps + a.bewerten_alle
            if liga and self.num_timesteps >= self.liga_naechste:
                liga_einfrieren(self.model, int(self.num_timesteps))
                self.liga_naechste = self.num_timesteps + int(liga.get("alle", 500_000))
            self._puls()

    bewerter = Bewerter()
    rest = max(0, a.schritte - int(modell.num_timesteps)) if fortgesetzt else a.schritte
    modell.learn(total_timesteps=rest, callback=bewerter, log_interval=25, tb_log_name="ppo",
                 reset_num_timesteps=not fortgesetzt)
    modell.save(ordner / "modell.zip")
    bewerter._messen()
    bewerter._puls()
    haenger = bewerter.haenger()
    venv.close()
    pruef_env.close()
    dauer = time.perf_counter() - t0
    bericht = bericht_lesen(ordner)
    bericht["ppo"] = {"datum": datetime.now().isoformat(timespec="seconds"), "schritte": int(modell.num_timesteps),
                      "umgebungen": a.envs, "gegner": a.gegner, "dauer_s": round(dauer, 1),
                      "liga": ({**liga, "eingefroren": len(list(liga_ordner.glob("netz_*.json")))} if liga else None),
                      "schritte_je_s": round(rest / dauer, 1), "fortgesetzt": fortgesetzt,
                      "haenger": haenger, "haenger_hinweis": "Fallakten unter laeufe/haenger/ (haenger_suchen.py --fall …)",
                      "einstellungen": {"lernrate": a.lernrate, "n_schritte": a.n_schritte, "stapel": a.stapel,
                                        "epochen": a.epochen_ppo, "entropie": a.entropie, "clip": a.clip,
                                        "ziel_kl": a.ziel_kl, "gamma": GAMMA, "gae_lambda": 0.95, "netz": NETZ,
                                        "stapel_netz": getattr(a, "stapel_netz", None)},
                      "pruef_seeds": a.pruef_seeds, "verlauf": bewerter.verlauf,
                      "beste_siegquote_im_verlauf": bewerter.beste,
                      "hinweis": "Verlauf auf den Trainingspaaren der Prüfarmeen, beide Seiten; die Abnahme misst bewerten.py "
                                 "mit anderen Seeds und auf dem Rückhalt"}
    bericht["hardware"] = hardware(geraet_von(a))
    bericht_schreiben(ordner, bericht)
    print(f"== fertig: {modell.num_timesteps} Schritte in {dauer / 60:.1f} min ==", flush=True)


# ---------------------------------------------------------------- Aufruf
def main() -> int:
    ap = argparse.ArgumentParser(description="Vortraining am Lehrer und MaskablePPO auf KampfEnv (L-040)")
    ap.add_argument("was", choices=["sammeln", "vortraining", "ppo", "alles"])
    ap.add_argument("--name", required=True)
    ap.add_argument("--proben", type=int, default=300_000)
    ap.add_argument("--prozesse", type=int, default=8)
    ap.add_argument("--epsilon", type=float, default=0.1)
    ap.add_argument("--epochen", type=int, default=12)
    ap.add_argument("--lernrate-vor", dest="lernrate_vor", type=float, default=1e-3)
    ap.add_argument("--schritte", type=int, default=3_000_000)
    ap.add_argument("--envs", type=int, default=8)
    ap.add_argument("--gegner", default="wert")
    ap.add_argument("--geraet", default="cpu", help="cpu (Vorgabe) oder cuda – Grafikkarte über ROCm-PyTorch (L-250)")
    ap.add_argument("--stapel-netz", dest="stapel_netz", type=json.loads, default=None,
                    help="Breiten des Stapelnetzes als JSON, z. B. {\"h\": 128, \"c\": 224, \"kritiker\": [256, 256]} (L-250)")
    ap.add_argument("--forschung", action="store_true", help="Netz über 99 999 Gewichten erlauben – nie für den Port (L-250)")
    ap.add_argument("--von", default="", help="Zustand des Politiknetzes (.pt) statt vortraining.pt")
    ap.add_argument("--ohne-vortraining", dest="ohne_vortraining", action="store_true")
    ap.add_argument("--fortsetzen", action="store_true", help="ab letzter.zip weiter bis --schritte")
    ap.add_argument("--lernrate", type=float, default=1e-4)
    ap.add_argument("--lernrate-plan", dest="lernrate_plan", choices=["konstant", "linear"], default="konstant",
                    help="linear: Lernrate über den Lauf auf null senken (L-120)")
    ap.add_argument("--n-schritte", dest="n_schritte", type=int, default=512)
    ap.add_argument("--mischen", type=float, default=0.0,
                    help="Anteil der Armeen mit gewürfelter Stapelreihenfolge (Plätze des Agenten), L-070; Vorgabe 0")
    ap.add_argument("--netz", choices=["mlp", "stapel"], default="mlp",
                    help="Politiknetz: Perzeptron über feste Plätze (Vorgabe) oder Stapelnetz (L-120)")
    ap.add_argument("--sieg-gewicht", dest="sieg_gewicht", type=float, default=1.0,
                    help="Belohnung für Sieg/Niederlage am Ende (Vorgabe ±1, L-120)")
    ap.add_argument("--kritiker", choices=["mlp", "stapel"], default="mlp",
                    help="Kritiker des Stapelnetzes: Perzeptron (Vorgabe) oder mit Stapelkodierern (L-120)")
    ap.add_argument("--fest-anteil", dest="fest_anteil", type=float, default=FEST_ANTEIL,
                    help="Anteil der festen Trainingspaare im Würfel (L-120; im Plan: ppo.fest_anteil)")
    ap.add_argument("--lernseite", choices=["wechselnd", "0", "1"], default="wechselnd",
                    help="0: nur als Angreifer lernen, 1: nur als Verteidiger (ein Netz je Seite, L-120); Vorgabe beide")
    ap.add_argument("--sammeln", choices=["gleich", "frei"], default="gleich",
                    help="frei: jede Umgebung läuft für sich, das Netz entscheidet über die wartenden (L-180)")
    ap.add_argument("--stapel", type=int, default=512)
    ap.add_argument("--epochen-ppo", dest="epochen_ppo", type=int, default=4)
    ap.add_argument("--entropie", type=float, default=0.003)
    ap.add_argument("--clip", type=float, default=0.2)
    ap.add_argument("--ziel-kl", dest="ziel_kl", type=float, default=0.03)
    ap.add_argument("--bewerten-alle", dest="bewerten_alle", type=int, default=250_000)
    ap.add_argument("--pruef-seeds", dest="pruef_seeds", type=int, nargs="+", default=[1, 2, 3, 4])
    ap.add_argument("--gegner-mix", dest="gegner_mix", type=json.loads, default=None,
                    help='L-300: [["wert", 0.4], ["gierig", 0.1], ["netz:../kern/data/kampfnetz.json", 0.2], …] je Kampf gezogen')
    ap.add_argument("--formung", type=float, default=0.0, help="L-300: Faktor der Taktik-Formung (kampfenv.taktik.Formung), 0 = aus")
    ap.add_argument("--formung-gewichte", dest="formung_gewichte", type=json.loads, default=None,
                    help='L-300: {"schuetzen_decken": 0.02, …}; ohne Angabe taktik.GEWICHTE (ki_strategiewissen.json)')
    ap.add_argument("--formung-abklingen", dest="formung_abklingen", type=float, default=0.3,
                    help="L-300: Anteil der Schritte, nach dem die Formung linear auf 0 abgeklungen ist (0 = nie)")
    ap.add_argument("--armeen", type=json.loads, default=None, help="L-300: Armeewürfel wie Plan-Feld armeen (L-290)")
    ap.add_argument("--angreifer-anteil", dest="angreifer_anteil", type=float, default=None,
                    help="L-310: bei --lernseite wechselnd Anteil der Kämpfe als Angreifer (Vorgabe: Münzwurf, 0,5)")
    ap.add_argument("--pfsp", type=json.loads, default=None,
                    help='L-320: Gegner des Gegnermixes nach Niederlagenquote, {} oder {"exponent": 2, "mindest": 0.03, "fenster": 200}')
    ap.add_argument("--angreifer-vorteil", dest="angreifer_vorteil", type=float, default=0.0,
                    help="L-320: Stückzahlen der angreifenden Lernseite mal (1+v), linear auf 0 (Vorgabe 0 = aus)")
    ap.add_argument("--vorteil-anteil", dest="vorteil_anteil", type=float, default=0.5,
                    help="L-320: Anteil der Angriffe der Lernseite mit Vorteil")
    ap.add_argument("--vorteil-ende", dest="vorteil_ende", type=float, default=0.6,
                    help="L-320: Anteil der Schritte, nach dem der Vorteil 0 ist")
    ap.add_argument("--faeden", type=int, default=4, help="Torch-Fäden des Hauptprozesses (L-300: gedrosselt)")
    a = ap.parse_args()
    ordner = LAEUFE / a.name
    ordner.mkdir(parents=True, exist_ok=True)
    if a.was in ("sammeln", "alles"):
        sammeln(a, ordner)
    if a.was in ("vortraining", "alles"):
        vortraining(a, ordner)
    if a.was in ("ppo", "alles"):
        ppo(a, ordner)
    return 0


if __name__ == "__main__":
    sys.exit(main())
