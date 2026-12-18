"""L-320: PFSP (Gegner nach Niederlagenquote) und Angreifer-Lehrplan – ohne die Optionen dieselben Würfe wie vorher."""
import numpy as np

from kampfenv import KampfEnv
from kampfenv.pfsp import PfspStand

MIX = [("wert", 0.5), ("gierig", 0.25), ("netz:C:/x/laeufe/l300_e/kampfnetz.json", 0.25)]
PAAR = {"a": [{"key": "Haven/Footman", "count": 10}, {"key": "Haven/Archer", "count": 3}],
        "b": [{"key": "Inferno/Imp", "count": 20}]}


def _env(keim=3, pfsp=None, vorteil_anteil=None, vorteil=0.0, angreifer_anteil=None):
    e = KampfEnv.__new__(KampfEnv)                                   # ohne Kampfserver: nur die Auslosung
    e.paare, e.reihum, e.lernseite, e.angreifer_anteil = [PAAR], False, "wechselnd", angreifer_anteil
    e.gegner, e.gegner_mix, e.gegner_pool, e.anteil_regel = "wert", list(MIX), [], 1.0
    e.sieg_gewicht, e.max_aktionen, e.lehrer, e._optionen = 1.0, 300, "", {}
    e.formung, e._formung, e._zuege, e.info_server, e.laenge = 0.0, None, [], {}, 4
    if pfsp is not None:
        e.pfsp = pfsp
    if vorteil_anteil is not None:
        e.vorteil_anteil, e.angreifer_vorteil = vorteil_anteil, vorteil
    e._np_random = np.random.default_rng(keim)
    e.gesendet = []
    e._abschicken = lambda befehl: e.gesendet.append(befehl)
    return e


def _wuerfe(e, n=400):
    for _ in range(n):
        e._wurf_senden()
    return [(b["gegner"], b["seed"], tuple(b["lernseiten"]), b["armee_a"][0]["count"]) for b in e.gesendet]


def test_pfsp_gewichte_folgen_der_niederlagenquote():
    s = PfspStand(["a", "b", "c"], exponent=2, mindest=0.05, fenster=50)
    assert np.allclose(s.gewichte(), [1 / 3] * 3)                   # ohne Kämpfe alle gleich
    for _ in range(50):
        s.eintragen("a", True)                                       # gegen a immer gewonnen
        s.eintragen("b", False)                                      # gegen b immer verloren
        s.eintragen("c", _ % 2 == 0)
    w = s.gewichte()
    assert abs(sum(w) - 1) < 1e-9 and w[1] > w[2] > w[0] >= 0.05
    assert w[0] < 0.06                                               # fast nur der Mindestanteil
    for _ in range(50):
        s.eintragen("b", True)                                       # Fenster: alte Niederlagen fallen heraus
    assert s.gewichte()[1] < 0.06
    t = PfspStand(["a", "b", "c"], mindest=0.05, fenster=50)
    t.laden(s.als_dict())
    assert t.gewichte() == s.gewichte()
    assert "PFSP:" in s.zeile()


def test_ohne_optionen_dieselben_wuerfe():
    alt = _env()                                                     # Zustand wie vor L-320 (Attribute fehlen)
    neu = _env()
    neu.pfsp, neu.vorteil_anteil, neu.angreifer_vorteil = None, None, 0.0    # Vorgaben aus KampfEnv.__init__
    assert _wuerfe(alt) == _wuerfe(neu)


def test_pfsp_zieht_den_schweren_gegner_und_bleibt_deterministisch():
    def stand():
        s = PfspStand([g for g, _ in MIX], mindest=0.03)
        for _ in range(200):
            s.eintragen("wert", True)
            s.eintragen("gierig", True)
            s.eintragen(MIX[2][0], False)
        return s
    a, b = _env(pfsp=stand()), _env(pfsp=stand())
    wa, wb = _wuerfe(a, 1000), _wuerfe(b, 1000)
    assert wa == wb                                                  # gleiche Saat, gleiche Auslosung
    netz = sum(1 for g, *_ in wa if g.startswith("netz:"))
    assert netz > 850                                                # ohne PFSP etwa 250
    ohne = _wuerfe(_env(), 1000)
    assert [x[1:] for x in wa] == [x[1:] for x in ohne]              # Seeds, Seiten, Armeen unberührt


def test_pfsp_traegt_kampfende_ein():
    s = PfspStand([g for g, _ in MIX])
    e = _env(pfsp=s)
    e._wurf_senden()
    e._laeuft, e._seite, e._zuege = True, 0, [1]
    e._abholen = lambda: {"art": "ende", "abgebrochen": False, "sieger": 1, "aktionen": 5, "ungueltig": 0,
                          "wert": {"0": 0.0, "1": 1.0}, "r": {"0": -1.0}}
    e.step_empfangen()
    gegner = e.gesendet[-1]["gegner"]
    assert list(s.ergebnisse[gegner]) == [0]
    assert sum(len(v) for v in s.ergebnisse.values()) == 1


def test_angreifer_vorteil_nur_fuer_angreifende_lernseite():
    e = _env(vorteil_anteil=1.0, vorteil=0.3)
    for b in [*(e._wurf_senden() or e.gesendet[-1] for _ in range(300))]:
        za = [x["count"] for x in b["armee_a"]]
        if b["lernseiten"] == [0]:
            assert za == [13, 4]                                     # 10 * 1,3 und 3 * 1,3 gerundet
        else:
            assert za == [10, 3]
        assert [x["count"] for x in b["armee_b"]] == [20]
    assert PAAR["a"][0]["count"] == 10                               # das Paar selbst bleibt unverändert
    aus = _env(vorteil_anteil=1.0, vorteil=0.0)                      # Vorteil auf 0 gefallen: keine Änderung
    assert all(b["armee_a"][0]["count"] == 10 for b in (aus._wurf_senden() or aus.gesendet[-1] for _ in range(50)))
    halb = _env(vorteil_anteil=0.5, vorteil=0.3, angreifer_anteil=1.0)
    n = sum(1 for b in (halb._wurf_senden() or halb.gesendet[-1] for _ in range(1000)) if b["armee_a"][0]["count"] == 13)
    assert 420 < n < 580


def test_vorteil_faellt_linear():
    from lernen_ppo import vorteil_bei
    assert np.allclose([vorteil_bei(s, 1000, 0.3, 0.6) for s in (0, 300, 600, 900)], [0.3, 0.15, 0.0, 0.0])
    assert vorteil_bei(0, 1000, 0.3, 0.0) == 0.0
