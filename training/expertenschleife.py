"""Expertenschleife (L-230): Suchzüge mit frischen Würfeln als Lehrer für das Stapelnetz.

**Warum:** Das Stapelnetz (L-120, `l120_d`) flacht bei rund 58 % auf der Validierungsmenge ab; keine Stellschraube und
nicht die Breite hebt es. Eine Suche mit dem Netz selbst findet aber bessere Züge: je Entscheidung die k
wahrscheinlichsten Züge, für jeden m Stichproben, jede bis zum Kampfende mit dem Netz gegen `wert` gespielt. Der Kern
ist je Seed und Zugfolge deterministisch, darum wird bis zur Entscheidung **nachgespielt** und dann mit der
Kampfserver-Option `"wuerfel"` **neu gewürfelt** – sonst wählte die Suche den Zug, dessen Würfel sie schon kennt. Die
Suche selbst spielt im Port nie (zu teuer); sie ist der Lehrer, das Netz lernt ihre Züge nach (AlphaZero ohne Baum).

    uv run expertenschleife.py bewerten --modell laeufe/l120_d/bestes.zip --n 24 --prozesse 8
        Suchpolitik gegen das Netz allein auf denselben Kämpfen der Validierungsmenge (gepaart).
    uv run expertenschleife.py sammeln  --modell laeufe/l120_d/bestes.zip --name ex1 --kaempfe 400 --prozesse 8
        Suchzüge auf dem Armeewürfel des Trainings nach laeufe/<name>/suche_<n>.npz (nie Validierung oder Rückhalt).
    uv run expertenschleife.py lernen   --modell laeufe/l120_d/bestes.zip --name ex1
        Das Netz auf die Suchzüge nachlernen, Ergebnis laeufe/<name>/nach.zip – dann `validieren.py` gepaart.

Kampf-Seeds: Sammeln ab 200 000 (fern von PPO-Prüfung 1–4, Abnahme ab 1001, Validierung ab 5001, Planer 61 000 ff.).
Frische Würfel je Stichprobe: ein fester Wert aus Kampf-Seed, Entscheidung und Stichprobe – für alle Kandidaten
derselbe (gemeinsame Zufallszahlen: der Unterschied zweier Züge rauscht weniger), wiederholbar.
"""
from __future__ import annotations

import argparse
import json
import sys
import time
from concurrent.futures import ProcessPoolExecutor
from multiprocessing import get_context
from pathlib import Path

import numpy as np

HIER = Path(__file__).resolve().parent
sys.path.insert(0, str(HIER))

SAMMEL_SEED_AB = 200_000
SAMMEL_KEIM = 230_925


# ---------------------------------------------------------------- Suche in einem Arbeitsprozess
class Sucher:
    """Hält das Netz und zwei Umgebungen: `haupt` spielt den Kampf, `sim` spielt nach und probiert Züge aus."""

    def __init__(self, modell_pfad: str, k: int, m: int, max_aktionen: int = 300):
        import torch
        from sb3_contrib import MaskablePPO

        from kampfenv import KampfEnv
        torch.set_num_threads(1)
        self.torch = torch
        self.modell = MaskablePPO.load(modell_pfad, device="cpu")
        self.k, self.m = int(k), int(m)
        self.haupt = KampfEnv(paare=[], gegner="wert", max_aktionen=max_aktionen)
        self.sim = KampfEnv(paare=[], gegner="wert", max_aktionen=max_aktionen)
        self.schritte_sim = 0

    def schliessen(self) -> None:
        self.haupt.close()
        self.sim.close()

    def verteilung(self, b: np.ndarray, maske: np.ndarray) -> np.ndarray:
        with self.torch.no_grad():
            d = self.modell.policy.get_distribution(self.torch.as_tensor(b[None, :]), action_masks=maske[None, :])
            return d.distribution.probs[0].numpy()

    def gierig(self, b: np.ndarray, maske: np.ndarray) -> int:
        a, _ = self.modell.predict(b, action_masks=maske, deterministic=True)
        return int(a)

    def _zu_ende(self, env, b, info) -> dict:
        fertig = False
        while not fertig:
            b, _, e1, e2, info = env.step(self.gierig(b, env.action_masks()))
            self.schritte_sim += 1
            fertig = e1 or e2
        return info

    @staticmethod
    def ausgang(info: dict, seite: int) -> tuple[float, float]:
        """(Sieg 0/1, eigener minus fremder Restwert-Anteil)."""
        anfang = info.get("anfang", {})
        a0 = float(anfang.get(str(seite), 0.0)) or 1.0
        a1 = float(anfang.get(str(1 - seite), 0.0)) or 1.0
        return (1.0 if int(info["sieger"]) == seite else 0.0,
                float(info["wert"][str(seite)]) / a0 - float(info["wert"][str(1 - seite)]) / a1)

    def suchen(self, opt: dict, praefix: list[int], b: np.ndarray, maske: np.ndarray, keim: int):
        """Kandidaten (die k wahrscheinlichsten erlaubten Züge), je Kandidat mittlere (Sieg, Restwert) über m Stichproben
        mit frischen Würfeln, und die Wahrscheinlichkeiten des Netzes."""
        p = self.verteilung(b, maske)
        kandidaten = [int(i) for i in np.argsort(-p, kind="stable")[: self.k] if maske[i]]
        werte = []
        seite = int(opt["lernseite"])
        for a in kandidaten:
            s_sieg = s_rest = 0.0
            for j in range(self.m):
                bs, info = self.sim.reset(options=opt)
                ende = False
                for z in praefix:
                    bs, _, e1, e2, info = self.sim.step(z)
                    self.schritte_sim += 1
                    ende = e1 or e2
                if ende:
                    raise RuntimeError("Nachspielen endete vor der Entscheidung – Kern nicht deterministisch?")
                # gleiche Würfe für alle Kandidaten (gemeinsame Zufallszahlen): der Vergleich der Züge rauscht weniger
                self.sim.wuerfel = (1_000_003 * (len(praefix) + 1) + 104_729 * j + keim) % (2**31 - 1)
                bs, _, e1, e2, info = self.sim.step(a)
                self.schritte_sim += 1
                if not (e1 or e2):
                    info = self._zu_ende(self.sim, bs, info)
                sieg, rest = self.ausgang(info, seite)
                s_sieg += sieg / self.m
                s_rest += rest / self.m
            werte.append((s_sieg, s_rest))
        return kandidaten, werte, [float(p[a]) for a in kandidaten]

    def kampf(self, paar: dict, seite: int, keim: int, suche_anteil: float, rng: np.random.Generator,
              folge_suche: bool) -> dict:
        """Ein Kampf auf `haupt`. An einem Anteil der Entscheidungen wird gesucht. `folge_suche`: der Kampf geht mit dem
        gesuchten Zug weiter (Suchpolitik), sonst mit dem des Netzes (Sammeln auf den Lagen des Netzes)."""
        from kampfenv.env import KampfOhneZug
        opt = {"paar": paar, "lernseite": int(seite), "kampf_seed": int(keim)}
        proben: list[dict] = []
        try:
            b, info = self.haupt.reset(options=opt)
        except KampfOhneZug:
            return {"ohne_zug": True, "proben": proben}
        praefix: list[int] = []
        fertig = False
        while not fertig:
            maske = self.haupt.action_masks()
            netz = self.gierig(b, maske)
            zug = netz
            if int(maske.sum()) > 1 and rng.random() < suche_anteil:
                kand, werte, p = self.suchen(opt, praefix, b, maske, keim)
                bester = kand[max(range(len(kand)), key=lambda i: werte[i])]
                proben.append({"b": b.astype(np.float32), "m": maske.astype(bool), "netz": netz, "bester": bester,
                               "kand": kand, "sieg": [w[0] for w in werte], "rest": [w[1] for w in werte], "p": p,
                               "t": len(praefix)})
                if folge_suche:
                    zug = bester
            praefix.append(zug)
            b, _, e1, e2, info = self.haupt.step(zug)
            fertig = e1 or e2
        sieg, rest = self.ausgang(info, int(seite))
        return {"ohne_zug": False, "sieg": sieg, "rest": rest, "abgebrochen": bool(info.get("abgebrochen")),
                "zuege": len(praefix), "proben": proben}


def _arbeit(auftrag: dict) -> dict:
    """Ein Arbeitsprozess: eigene Kampfserver, eigene Kopie des Netzes, eine Liste von Kämpfen."""
    t0 = time.perf_counter()
    s = Sucher(auftrag["modell"], auftrag["k"], auftrag["m"])
    rng = np.random.default_rng(auftrag["keim"])
    ergebnisse = []
    try:
        for f in auftrag["kaempfe"]:
            e = {"schluessel": f["schluessel"]}
            if auftrag["art"] == "bewerten":
                netz = s.kampf(f["paar"], f["seite"], f["seed"], 0.0, rng, False)
                suche = s.kampf(f["paar"], f["seite"], f["seed"], auftrag["anteil"], rng, True)
                e.update({"ohne_zug": netz["ohne_zug"], "netz": netz.get("sieg"), "suche": suche.get("sieg"),
                          "netz_rest": netz.get("rest"), "suche_rest": suche.get("rest"),
                          "gesucht": len(suche["proben"]), "anders": sum(int(p["bester"] != p["netz"]) for p in suche["proben"])})
            else:
                r = s.kampf(f["paar"], f["seite"], f["seed"], auftrag["anteil"], rng, False)
                e.update({"ohne_zug": r["ohne_zug"], "sieg": r.get("sieg"), "proben": r["proben"]})
            ergebnisse.append(e)
    finally:
        s.schliessen()
    return {"ergebnisse": ergebnisse, "schritte_sim": s.schritte_sim, "dauer_s": time.perf_counter() - t0}


def _verteilen(kaempfe: list[dict], prozesse: int, basis: dict) -> list[dict]:
    teile = [kaempfe[i::prozesse] for i in range(prozesse)]
    return [dict(basis, kaempfe=t, keim=int(basis["keim"]) + i) for i, t in enumerate(teile) if t]


def _parallel(auftraege: list[dict]) -> list[dict]:
    with ProcessPoolExecutor(max_workers=len(auftraege), mp_context=get_context("spawn")) as ex:
        return list(ex.map(_arbeit, auftraege))


# ---------------------------------------------------------------- bewerten: Suchpolitik gegen Netz (Validierungsmenge)
def bewerten(a: argparse.Namespace) -> int:
    from validieren import SEED_AB, paare_bauen, vergleich
    paare = paare_bauen(a.n, a.keim_validierung)
    kaempfe = [{"schluessel": f"{p['name']}|{seed}|{seite}", "paar": p, "seite": seite, "seed": seed}
               for p in paare for seed in range(SEED_AB, SEED_AB + a.seeds) for seite in (0, 1)]
    t0 = time.perf_counter()
    teile = _parallel(_verteilen(kaempfe, a.prozesse, {"art": "bewerten", "modell": a.modell, "k": a.k, "m": a.m,
                                                       "anteil": a.anteil, "keim": 1}))
    erg = [e for t in teile for e in t["ergebnisse"] if not e["ohne_zug"]]
    netz = {e["schluessel"]: (int(e["netz"]), 0.0, 0) for e in erg}
    suche = {e["schluessel"]: (int(e["suche"]), 0.0, 0) for e in erg}
    v = vergleich(netz, suche)
    n = len(erg)
    sn, ss = sum(x[0] for x in netz.values()), sum(x[0] for x in suche.values())
    schritte = sum(t["schritte_sim"] for t in teile)
    gesucht = sum(e["gesucht"] for e in erg)
    print(f"Validierung {a.n} Paare × {a.seeds} Seeds × 2 Seiten = {n} Kämpfe, k={a.k}, m={a.m}, Anteil {a.anteil}:")
    print(f"   Netz allein {sn}/{n} = {100 * sn / max(1, n):.1f} %   Suchpolitik {ss}/{n} = {100 * ss / max(1, n):.1f} %")
    print(f"   gepaart: {v}")
    print(f"   {gesucht} gesuchte Entscheidungen ({sum(e['anders'] for e in erg)} anders als das Netz), {schritte} "
          f"Simulationsschritte, {time.perf_counter() - t0:.0f} s mit {a.prozesse} Prozessen")
    if a.json:
        json.dump({"k": a.k, "m": a.m, "anteil": a.anteil, "kaempfe": n, "netz": sn, "suche": ss, "vergleich": v,
                   "je_kampf": erg}, open(a.json, "w", encoding="utf-8"), ensure_ascii=False, indent=0)
    return 0


# ---------------------------------------------------------------- sammeln: Suchzüge auf dem Armeewürfel
def _ordner(a) -> Path:
    """laeufe/<name>, oder `a.ordner`, wenn ablauf.py (Stufe experte) einen Ordner im Lauf vorgibt."""
    return Path(a.ordner).resolve() if getattr(a, "ordner", None) else HIER / "laeufe" / a.name


def sammeln(a: argparse.Namespace) -> dict:
    from lernen_ppo import FEST_ANTEIL, wuerfel_bauen
    ordner = _ordner(a)
    ordner.mkdir(parents=True, exist_ok=True)
    wuerfel = wuerfel_bauen(FEST_ANTEIL, armeen=getattr(a, "armeen", None))     # L-290: Plan-Feld armeen
    rng = np.random.default_rng(SAMMEL_KEIM + a.runde)
    kaempfe = []
    for i in range(a.kaempfe):
        seed = SAMMEL_SEED_AB + a.runde * 100_000 + i
        kaempfe.append({"schluessel": f"sammeln|{seed}", "paar": wuerfel(rng), "seite": int(rng.integers(2)), "seed": seed})
    t0 = time.perf_counter()
    teile = _parallel(_verteilen(kaempfe, a.prozesse, {"art": "sammeln", "modell": a.modell, "k": a.k, "m": a.m,
                                                       "anteil": a.anteil, "keim": SAMMEL_KEIM + 7 * a.runde}))
    proben = [p for t in teile for e in t["ergebnisse"] for p in e["proben"]]
    k = a.k
    def pad(xs, fuell):
        return list(xs) + [fuell] * (k - len(xs))
    np.savez_compressed(
        ordner / f"suche_{a.runde}.npz",
        b=np.stack([p["b"] for p in proben]), m=np.stack([p["m"] for p in proben]),
        netz=np.array([p["netz"] for p in proben], np.int64), bester=np.array([p["bester"] for p in proben], np.int64),
        kand=np.array([pad(p["kand"], -1) for p in proben], np.int64),
        sieg=np.array([pad(p["sieg"], np.nan) for p in proben], np.float32),
        rest=np.array([pad(p["rest"], np.nan) for p in proben], np.float32),
        p=np.array([pad(p["p"], 0.0) for p in proben], np.float32), t=np.array([p["t"] for p in proben], np.int64))
    dauer = time.perf_counter() - t0
    schritte = sum(t["schritte_sim"] for t in teile)
    anders = sum(int(p["bester"] != p["netz"]) for p in proben)
    siege = [e["sieg"] for t in teile for e in t["ergebnisse"] if not e["ohne_zug"]]
    zeile = (f"Runde {a.runde}: {len(siege)} Kämpfe (Netz gewinnt {100 * np.mean(siege):.1f} %), {len(proben)} Suchzüge, "
             f"davon {anders} anders als das Netz; {schritte} Simulationsschritte in {dauer / 60:.1f} min mit {a.prozesse} "
             f"Prozessen = {1000 * dauer / max(1, len(proben)) / 60:.1f} min je 1000 Suchzüge")
    print(zeile)
    with open(ordner / "sammeln.log", "a", encoding="utf-8") as f:
        f.write(json.dumps({"runde": a.runde, "k": a.k, "m": a.m, "anteil": a.anteil, "kaempfe": len(siege),
                            "suchzuege": len(proben), "anders": anders, "schritte": schritte, "dauer_s": round(dauer, 1),
                            "prozesse": a.prozesse, "modell": str(a.modell)}, ensure_ascii=False) + "\n")
    return {"kaempfe": len(siege), "suchzuege": len(proben), "anders": anders, "schritte": schritte,
            "dauer_s": round(dauer, 1), "netz_siegquote": float(np.mean(siege)) if siege else 0.0}


# ---------------------------------------------------------------- lernen: das Netz auf die Suchzüge nachlernen
def lernen(a: argparse.Namespace) -> dict:
    import torch
    from sb3_contrib import MaskablePPO
    ordner = _ordner(a)
    teile = sorted(ordner.glob("suche_*.npz"))
    if not teile:
        raise SystemExit(f"keine Suchzüge unter {ordner}")
    d = {k: np.concatenate([np.load(t)[k] for t in teile]) for k in ["b", "m", "netz", "bester", "kand", "sieg", "rest", "p"]}
    n = len(d["netz"])
    # Ziel: der gesuchte Zug, wenn er in der Siegquote um die Marge vorn liegt oder bei gleicher Siegquote im Restwert;
    # sonst der Zug des Netzes (hält das Netz dort, wo die Suche nichts Sicheres fand).
    ziel = d["netz"].copy()
    besser = 0
    for i in range(n):
        kand = [int(x) for x in d["kand"][i] if x >= 0]
        j_best, j_netz = kand.index(int(d["bester"][i])), kand.index(int(d["netz"][i])) if int(d["netz"][i]) in kand else 0
        ds = float(d["sieg"][i][j_best] - d["sieg"][i][j_netz])
        dr = float(d["rest"][i][j_best] - d["rest"][i][j_netz])
        if ds >= a.marge or (ds >= 0 and dr >= a.marge_rest and int(d["bester"][i]) != int(d["netz"][i])):
            ziel[i] = d["bester"][i]
            besser += int(ziel[i] != d["netz"][i])
    print(f"{n} Suchzüge aus {len(teile)} Dateien, {besser} Ziele anders als das Netz (Marge Sieg {a.marge}, Rest {a.marge_rest})")
    modell = MaskablePPO.load(a.modell, device="cpu")
    politik = modell.policy
    torch.manual_seed(3)
    rng = np.random.default_rng(3)
    reihe = rng.permutation(n)
    tb, tm, tz = (torch.as_tensor(d["b"]), torch.as_tensor(d["m"]), torch.as_tensor(ziel))
    # weiches Ziel (--ziel weich): Vorwissen des Netzes mal exp(beta * Wert der Suche) über die Kandidaten – wie die
    # Politikverbesserung bei AlphaZero. Gleichstand der Suche lässt das Netz, wie es ist; ein klar besserer Zug zieht an.
    kand_t = torch.as_tensor(np.where(d["kand"] >= 0, d["kand"], 0))
    gueltig = torch.as_tensor(d["kand"] >= 0)
    wert = np.nan_to_num(d["sieg"] + a.lam * d["rest"], nan=-1e9)
    roh = np.log(np.clip(d["p"], 1e-6, 1.0)) + a.beta * wert
    roh = np.where(d["kand"] >= 0, roh, -1e9)
    q = np.exp(roh - roh.max(1, keepdims=True))
    q = torch.as_tensor(q / q.sum(1, keepdims=True), dtype=torch.float32)
    if a.ziel == "weich":
        verschoben = float((q.argmax(1) != 0).float().mean())
        print(f"weiches Ziel: beta {a.beta}, lam {a.lam} – der wahrscheinlichste Zug des Ziels ist in "
              f"{100 * verschoben:.1f} % ein anderer als der des Netzes")
    with torch.no_grad():
        alt = politik.get_distribution(tb, action_masks=tm).distribution.probs.clone()
    opt = torch.optim.Adam(politik.parameters(), lr=a.lernrate)
    for epoche in range(a.epochen):
        politik.set_training_mode(True)
        rng.shuffle(reihe)
        summe = 0.0
        for i in range(0, n, a.stapel):
            idx = torch.as_tensor(reihe[i:i + a.stapel])
            vert = politik.get_distribution(tb[idx], action_masks=tm[idx])
            if a.ziel == "weich":
                lp_alle = torch.log(vert.distribution.probs + 1e-9)
                lp_kand = torch.gather(lp_alle, 1, kand_t[idx]) * gueltig[idx]
                logp = (q[idx] * lp_kand).sum(1)
            else:
                logp = vert.log_prob(tz[idx])
            neu = vert.distribution.probs
            kl = (alt[idx] * (torch.log(alt[idx] + 1e-9) - torch.log(neu + 1e-9))).sum(1)
            verlust = -logp.mean() + a.kl * kl.mean()
            opt.zero_grad()
            verlust.backward()
            torch.nn.utils.clip_grad_norm_(politik.parameters(), 0.5)
            opt.step()
            summe += float(verlust.detach()) * len(idx)
        politik.set_training_mode(False)
        with torch.no_grad():
            wahl = politik.get_distribution(tb, action_masks=tm).distribution.probs.argmax(1)
        print(f"   Epoche {epoche + 1}: Verlust {summe / n:.4f}, Ziel getroffen {100 * float((wahl == tz).float().mean()):.1f} %, "
              f"wie vorher {100 * float((wahl == torch.as_tensor(d['netz'])).float().mean()):.1f} %", flush=True)
    ziel_datei = ordner / (a.ausgabe or "nach.zip")
    modell.save(ziel_datei)
    print(f"gespeichert: {ziel_datei.relative_to(HIER)}")
    return {"suchzuege": int(n), "ziele_anders": int(besser), "ziel_getroffen": round(float((wahl == tz).float().mean()), 4),
            "wie_vorher": round(float((wahl == torch.as_tensor(d["netz"])).float().mean()), 4), "datei": str(ziel_datei)}


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("was", choices=["bewerten", "sammeln", "lernen"])
    ap.add_argument("--modell", default="laeufe/l120_d/bestes.zip")
    ap.add_argument("--name", default="ex1")
    ap.add_argument("--prozesse", type=int, default=8)
    ap.add_argument("--k", type=int, default=3)
    ap.add_argument("--m", type=int, default=4)
    ap.add_argument("--anteil", type=float, default=1.0, help="Anteil der Entscheidungen, an denen gesucht wird")
    ap.add_argument("--n", type=int, default=24, help="bewerten: Paare der Validierungsmenge")
    ap.add_argument("--seeds", type=int, default=1, help="bewerten: Seeds je Paar")
    ap.add_argument("--keim-validierung", dest="keim_validierung", type=int, default=250925)
    ap.add_argument("--json", default="")
    ap.add_argument("--kaempfe", type=int, default=200, help="sammeln: Kämpfe")
    ap.add_argument("--runde", type=int, default=0, help="sammeln: Nummer der Runde (Seeds und Datei)")
    ap.add_argument("--marge", type=float, default=0.25, help="lernen: Vorsprung in der Siegquote")
    ap.add_argument("--marge-rest", dest="marge_rest", type=float, default=0.05, help="lernen: Vorsprung im Restwert")
    ap.add_argument("--kl", type=float, default=1.0, help="lernen: Gewicht der Nähe zum alten Netz")
    ap.add_argument("--ziel", choices=["hart", "weich"], default="hart",
                    help="lernen: hart = bester Zug bei Vorsprung, sonst der des Netzes; weich = Netz × exp(beta·Wert)")
    ap.add_argument("--beta", type=float, default=8.0, help="lernen: Schärfe des weichen Ziels")
    ap.add_argument("--lam", type=float, default=1.0, help="lernen: Gewicht des Restwerts neben der Siegquote")
    ap.add_argument("--lernrate", type=float, default=3e-5)
    ap.add_argument("--epochen", type=int, default=4)
    ap.add_argument("--stapel", type=int, default=256)
    ap.add_argument("--ausgabe", default="")
    a = ap.parse_args()
    {"bewerten": bewerten, "sammeln": sammeln, "lernen": lernen}[a.was](a)
    return 0


if __name__ == "__main__":
    sys.exit(main())
