"""Helden-Stufe 1: der Heldenwürfel in kampfenv.armeen – nur Python, ohne Kampfserver."""
import json

import numpy as np

from kampfenv.armeen import Armeewuerfel, Heldenwuerfel
from kampfenv.server import PROJEKT


def test_ohne_helden_derselbe_wuerfel():
    a, b = Armeewuerfel(), Armeewuerfel(helden=None)
    r1, r2 = np.random.default_rng(3), np.random.default_rng(3)
    assert [a(r1) for _ in range(200)] == [b(r2) for _ in range(200)]


def test_anteile_und_gleich_starke_paare():
    w = Armeewuerfel(helden=True, helden_anteil=0.8, helden_gleich=0.3)
    rng = np.random.default_rng(5)
    paare = [w(rng) for _ in range(1000)]
    mit = [p for p in paare if "held_neu_a" in p]
    assert 740 < len(mit) < 860
    gleich = [p for p in mit if p["held_neu_a"]["stufe"] == p["held_neu_b"]["stufe"]
              and p["held_neu_a"]["kriegsmaschinen"] == p["held_neu_b"]["kriegsmaschinen"]]
    assert len(gleich) > 0.25 * len(mit)
    assert all(not any(k.startswith("_") for k in p["held_neu_a"]) for p in mit)


def test_helden_realistisch():
    hw = Heldenwuerfel()
    helden = {h["name"]: h for h in json.load(open(PROJEKT / "data" / "heroes.json", encoding="utf-8"))["heroes"]}
    art = json.load(open(PROJEKT / "data" / "artifacts.json", encoding="utf-8"))["artifacts"]
    rng = np.random.default_rng(9)
    for _ in range(500):
        h = hw.held(rng, [{"key": "Haven/Archer", "count": 10}])
        assert h["name"] in helden and 1 <= h["stufe"] <= 20 and h["aufstieg"] is True
        assert 0 <= h["gilde"] <= 5 and (h["gilde"] == 0 or helden[h["name"]]["faction"] != "Stronghold")
        kosten = sum(art[a]["cost"] for a in h["artefakte"])
        assert kosten <= h["_budget"] * 1.5 + 1
        assert h["stufe"] >= 10 or all(art[a]["class"] != "relic" for a in h["artefakte"])
        assert len(set(h["artefakte"])) == len(h["artefakte"])
