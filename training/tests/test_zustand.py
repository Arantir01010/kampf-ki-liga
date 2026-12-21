"""Zustand sichern: ein geladener Kampf ist derselbe wie ein nachgespielter (Kampfserver "sichern"/"laden")."""
from __future__ import annotations

import numpy as np
import pytest

from kampfenv import KampfEnv
from kampfenv.armeen import Armeewuerfel


def _paare(n: int, keim: int) -> list[dict]:
    w = Armeewuerfel(helden=True, helden_anteil=1.0)
    rng = np.random.default_rng(keim)
    return [w(rng) for _ in range(n)]


def _bis_ende(env, info, rng) -> list:
    spur = []
    while True:
        e = info["erlaubt"]
        b, r, e1, e2, info = env.step(int(e[int(rng.integers(len(e)))]))
        spur.append((b.tobytes(), tuple(info["erlaubt"]), round(r, 5), info.get("sieger"), str(info.get("wert"))))
        if e1 or e2:
            return spur


@pytest.mark.parametrize("fassung", [2, 3])
def test_laden_gleich_nachspielen(fassung):
    a = KampfEnv(paare=[], gegner="wert", max_aktionen=300, beobachtung=fassung)
    b = KampfEnv(paare=[], gegner="wert", max_aktionen=300, beobachtung=fassung)
    try:
        for i, paar in enumerate(_paare(2, 40 + fassung)):
            opt = {"paar": paar, "lernseite": i % 2, "kampf_seed": 300 + i}
            bb, ib = b.reset(options=opt)
            zuege = []
            rng = np.random.default_rng(i)
            for _ in range(3):                                  # ein paar Züge in den Kampf hinein
                e = ib["erlaubt"]
                z = int(e[int(rng.integers(len(e)))])
                bb, _, e1, e2, ib = b.step(z)
                if e1 or e2:
                    break
                zuege.append(z)
            else:
                kennung = b.sichern()
                for j in range(2):
                    bl, il = b.laden(kennung)
                    b.wuerfel = 77 + j
                    sp_b = [bl.tobytes()] + _bis_ende(b, il, np.random.default_rng([i, j]))
                    ba, ia = a.reset(options=opt)
                    for z in zuege:
                        ba, *_, ia = a.step(z)
                    a.wuerfel = 77 + j
                    sp_a = [ba.tobytes()] + _bis_ende(a, ia, np.random.default_rng([i, j]))
                    assert sp_a == sp_b
                b.freigeben(kennung)
    finally:
        a.close()
        b.close()


def test_sichern_ausserhalb_und_unbekannte_kennung():
    env = KampfEnv(paare=[], gegner="wert", max_aktionen=300)
    try:
        env.server.senden({"befehl": "sichern"})
        assert env.server.lesen()["art"] == "fehler"
        env.server.senden({"befehl": "laden", "kennung": 999})
        assert env.server.lesen()["art"] == "fehler"
        env.server.senden({"befehl": "freigeben", "kennung": 999})
        assert env.server.lesen()["art"] == "frei"
    finally:
        env.close()
