"""L-310: Angriffsanteil der Lernseite und vielfältigere Trainingsarmeen (Strategie-Szenarien, K-893-Würfe gleicher
Stärke) – ohne die neuen Schlüssel derselbe Würfel und dieselbe Seitenwahl wie vorher."""
import numpy as np

from kampfenv import KampfEnv, pruefarmeen
from kampfenv.armeen import FRAKTIONEN, Armeewuerfel, strategie_paare


def _paare(w, n=300, keim=5):
    rng = np.random.default_rng(keim)
    return [w(rng) for _ in range(n)]


def test_ohne_neue_schluessel_derselbe_wuerfel():
    fest = pruefarmeen("training")
    alt = _paare(Armeewuerfel(feste_paare=fest, fest_anteil=0.25, held_anteil=0.5, koeder=True))
    neu = _paare(Armeewuerfel(feste_paare=fest, fest_anteil=0.25, held_anteil=0.5, koeder=True,
                              strategie_anteil=0.0, gleich_anteil=0.0))
    assert alt == neu


def test_strategie_szenarien_im_wuerfel():
    st = strategie_paare()
    assert len(st) == 12
    schluessel = {(tuple(e["key"] for e in p["a"]), tuple(e["key"] for e in p["b"])) for p in st}
    paare = _paare(Armeewuerfel(strategie_anteil=0.2), n=500)
    treffer = [p for p in paare if (tuple(e["key"] for e in p["a"]), tuple(e["key"] for e in p["b"])) in schluessel]
    assert 60 < len(treffer) < 140                                   # Anteil 0,2 von 500


def test_gleiche_staerke_wie_k893():
    w = Armeewuerfel(gleich_anteil=1.0)
    power = {key: p for v in w.tabelle.values() for key, p in v}
    fraktionen, abw = set(), []
    for p in _paare(w, n=200):
        sa = sum(e["count"] * power[e["key"]] for e in p["a"])
        sb = sum(e["count"] * power[e["key"]] for e in p["b"])
        abw.append(abs(sa - sb) / max(sa, sb))                       # gleiches Budget, nur Rundung der Stückzahl
        for k in ("a", "b"):
            assert 1 <= len(p[k]) <= 4
            fraktionen.add(p[k][0]["key"].split("/")[0])
    assert fraktionen == set(FRAKTIONEN)
    assert max(abw) < 0.35 and sum(abw) / len(abw) < 0.08


def _seiten(anteil, n=2000):
    e = KampfEnv.__new__(KampfEnv)                                   # ohne Kampfserver: nur die Seitenwahl
    e.paare, e.reihum, e.lernseite, e.angreifer_anteil = [{"a": [], "b": []}], False, "wechselnd", anteil
    e.gegner, e.gegner_mix, e.gegner_pool, e.anteil_regel = "wert", [], [], 1.0
    e.sieg_gewicht, e.max_aktionen, e.lehrer, e._optionen = 1.0, 300, "", {}
    e._np_random = np.random.default_rng(3)
    e._abschicken = lambda befehl: None
    seiten = []
    for _ in range(n):
        e._wurf_senden()
        seiten.append(e._seite)
    return seiten


def test_angreifer_anteil():
    assert _seiten(None) == _seiten(None)
    s = _seiten(0.7)
    assert 0.66 < s.count(0) / len(s) < 0.74
    assert s == _seiten(0.7)                                         # deterministisch je Saat
    m = _seiten(None)
    assert 0.46 < m.count(0) / len(m) < 0.54                        # Vorgabe bleibt der Münzwurf


def test_server_nimmt_die_neuen_armeen():
    w = Armeewuerfel(gleich_anteil=1.0)
    paare = strategie_paare() + _paare(w, n=16, keim=9)
    env = KampfEnv(paare=paare)
    try:
        for i, p in enumerate(paare):
            b, _ = env.reset(seed=1, options={"paar": {"a": p["a"], "b": p["b"]}, "kampf_seed": 7, "lernseite": i % 2})
            assert b.shape == (env.laenge,)
            assert len(env._erlaubt) > 0
    finally:
        env.close()
