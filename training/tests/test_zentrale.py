"""zentrale/: NumPy-Rechnung des Netzes wie die Referenz, gepaarte Auswertung, Ziele des Lerners."""
import sys
from pathlib import Path

import numpy as np

ZENTRALE = Path(__file__).resolve().parents[2] / "zentrale"
sys.path.insert(0, str(ZENTRALE))


def test_netz_rechnet_wie_referenz():
    import netz
    assert netz.pruefen(str(ZENTRALE.parent / "kern" / "data" / "kampfnetz.json"), lagen=50) < 1e-9


def test_auswerten_und_gepaart():
    from dienst import auswerten, gepaart
    a = [{"paar": "p", "seed": s, "seite": t, "punkte": 1.0 if t == 0 else 0.0} for s in range(4) for t in (0, 1)]
    b = [dict(k, punkte=1.0) for k in a]
    e = auswerten(a)
    assert e["punktquote"] == 0.5 and e["doppelpartien"] == 4
    g = gepaart(b, a)
    assert g["n"] == 8 and abs(g["diff"] - 0.5) < 1e-9


def test_ziele_mit_marge():
    from lerner import ziele_bauen
    d = {"netz": np.array([5, 5, 5]), "bester": np.array([7, 7, 5]),
         "kand": np.array([[5, 7, -1], [5, 7, -1], [5, 7, -1]]),
         "sieg": np.array([[0.25, 0.75, np.nan], [0.5, 0.5, np.nan], [0.5, 0.25, np.nan]]),
         "rest": np.array([[0.0, 0.1, np.nan], [0.0, 0.05, np.nan], [0.0, 0.0, np.nan]])}
    ziel, besser = ziele_bauen(d, marge=0.5, marge_rest=0.15)
    assert list(ziel) == [7, 5, 5] and besser == 1
