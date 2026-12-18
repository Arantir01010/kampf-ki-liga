"""L-300: Kennzahlen und Formung aus kampfenv.taktik an gebauten Beobachtungen (ohne Server)."""
import math

import numpy as np

from kampfenv import taktik as T


def _log(v, h=10000.0):
    return math.log(1.0 + v) / math.log(1.0 + h)


def lage(eigene, fremde):
    """eigene/fremde: Listen von (x, y, schuetze, handelnd, anzahl)."""
    b = np.zeros(2 * T.PLAETZE * T.MERKMALE + 5, np.float32)
    for k, (x, y, sch, hand, n) in list(enumerate(eigene)) + [(T.PLAETZE + i, s) for i, s in enumerate(fremde)]:
        m = b[k * T.MERKMALE:(k + 1) * T.MERKMALE]
        m[T.VORHANDEN], m[T.HANDELND], m[T.SCHUETZE] = 1, float(hand), float(sch)
        m[T.ANZAHL], m[T.POWER] = _log(n), _log(100)
        m[T.X], m[T.Y] = x / (T.SPALTEN - 1), y / (T.ZEILEN - 1)
    return b


def test_frei_und_geschirmt():
    b = lage([(0, 4, True, False, 20), (2, 4, False, True, 10)], [(10, 4, False, False, 10)])
    eigene, fremde = T.stapel(b)
    assert T.frei(eigene[0], fremde) and T.geschirmt(eigene[0], eigene, fremde)
    assert T.potential(b) == 1.0
    b2 = lage([(0, 4, True, False, 20)], [(1, 5, False, False, 10)])
    assert T.potential(b2) == 0.0


def test_abwarten_bei_vorteil():
    b = lage([(0, 4, True, False, 20), (2, 4, False, True, 10)], [(10, 4, False, False, 10)])
    maske = np.zeros(196, bool)
    maske[[0, 1, T.FELD_AB + 4 * 12 + 3]] = True
    z = T.Zaehler()
    z.zug(b, maske, T.WARTEN)
    z.zug(b, maske, T.FELD_AB + 4 * 12 + 3)          # ein Feld nach vorn: kein Abwarten
    k = z.kennzahlen()
    assert k["n_vorteil"] == 2 and k["abwarten_bei_vorteil"] == 0.5


def test_formung_klein_und_null_ohne_gewichte():
    b = lage([(0, 4, True, False, 20), (2, 4, False, True, 10)], [(10, 4, False, False, 10)])
    f = T.Formung()
    f.start(b)
    r = f.schritt(b, None, T.WARTEN, b)
    assert 0 < r < 0.05
    f0 = T.Formung({})
    f0.start(b)
    assert f0.schritt(b, None, T.WARTEN, b) == 0.0
