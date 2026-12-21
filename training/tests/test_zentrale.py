"""zentrale/: NumPy-Rechnung des Netzes wie die Referenz, gepaarte Auswertung, Ziele des Lerners."""
import sys
from pathlib import Path

import numpy as np
import pytest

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


def test_abstand_null_und_positiv():
    import json
    from lerner import abstand
    doc = json.loads((ZENTRALE.parent / "kern" / "data" / "kampfnetz.json").read_text(encoding="utf-8"))
    assert abstand(doc, doc) == 0.0
    name = sorted(doc["module"])[0]
    doc2 = json.loads(json.dumps(doc))
    doc2["module"][name][0]["b"] = [x + 1.0 for x in doc2["module"][name][0]["b"]]
    assert abstand(doc2, doc) > 0.0


def test_frist_aus_gemessenen_dauern(tmp_path):
    from dienst import Lager
    lager = Lager(tmp_path / "z.db")
    assert lager.frist_fuer("suchen", "A", 3600.0) == 3600.0  # zu wenig Messungen
    for i, dauer in enumerate([300, 400, 500, 600, 700]):
        lager.db.execute("INSERT INTO pakete (typ, linie, zustand, vergeben_um, fertig_zeit) VALUES "
                         "('suchen', 'A', 'fertig', ?, ?)", (1000.0 * i, 1000.0 * i + dauer))
    assert lager.frist_fuer("suchen", "A", 3600.0) == 2000.0  # 4 × Median 500
    assert lager.frist_fuer("suchen", "B", 3600.0) == 3600.0  # andere Linie


def test_mengen_frisch_und_wiederholbar(tmp_path):
    from dienst import Lager, Steuerung
    plan = {"name": "t", "stunden": 1, "vorliga": {"paare": 4, "seeds": 2, "paare_je_paket": 2}, "linien": {}}
    st = Steuerung(tmp_path, Lager(tmp_path / "z.db"), plan)
    a1, s1 = st.menge("A", 1, "auswahl")
    a2, s2 = st.menge("A", 1, "auswahl")
    b1, _ = st.menge("A", 1, "bestaetigung")
    c1, _ = st.menge("A", 2, "auswahl")
    assert a1 == a2 and s1 == s2 and len(a1) == 4 and len(s1) == 2
    strip = lambda m: [{k: v for k, v in p.items() if k != "name"} for p in m]
    assert strip(a1) != strip(b1) and strip(a1) != strip(c1)


def test_weiche_ziele():
    from lerner import weiche_ziele
    d = {"netz": np.array([5, 5]),
         "kand": np.array([[5, 7, -1], [5, 7, 9]]),
         "p": np.array([[0.6, 0.4, 0.0], [0.5, 0.3, 0.2]]),
         "sieg": np.array([[0.5, 0.5, np.nan], [0.25, 1.0, 0.25]]),
         "rest": np.array([[0.0, 0.0, np.nan], [0.0, 0.0, 0.0]])}
    q, kand0, anders = weiche_ziele(d, beta=8.0, lam=1.0)
    assert np.allclose(q.sum(1), 1.0) and q[0, 2] == 0.0 and kand0[0, 2] == 0
    assert abs(q[0, 0] - 0.6) < 1e-6          # Gleichstand der Suche: Ziel = Vorwissen des Netzes
    assert q[1].argmax() == 1 and anders == 1  # klar besserer Zug zieht an
    q0, _, _ = weiche_ziele(d, beta=0.0, lam=1.0)
    assert np.allclose(q0[1], [0.5, 0.3, 0.2], atol=1e-6)


def _suchzuege(pfad, n=40, keim=1):
    """Künstliche Suchzüge in der Form von suche.suchen_paket (Lagen zufällig, Zug des Netzes = Kandidat 0)."""
    rng = np.random.default_rng(keim)
    m = np.zeros((n, 196), bool)
    m[:, :6] = True
    kand = np.tile(np.array([0, 1, 2, -1, -1, -1]), (n, 1))
    sieg = np.where(kand >= 0, rng.random((n, 6)), np.nan).astype(np.float32)
    np.savez(pfad, b=rng.normal(size=(n, 383)).astype(np.float32), m=m, netz=np.zeros(n, np.int64),
             bester=kand[np.arange(n), np.nan_to_num(sieg, nan=-1).argmax(1)], kand=kand, sieg=sieg,
             rest=np.where(kand >= 0, 0.0, np.nan).astype(np.float32),
             p=np.where(kand >= 0, 1 / 3, 0.0).astype(np.float32), vorschlag=-np.ones(n, np.int64), t=np.zeros(n, np.int64))


@pytest.mark.parametrize("ziel", ["hart", "weich"])
def test_lerner_rechnet_beide_ziele(tmp_path, ziel):
    pytest.importorskip("torch")
    import argparse
    from lerner import lernen
    _suchzuege(tmp_path / "a.npz")
    a = argparse.Namespace(start=str(ZENTRALE.parent / "kern" / "data" / "kampfnetz.json"), daten=[str(tmp_path / "a.npz")],
                           ausgabe=str(tmp_path / "neu.json"), name="t", marge=0.25, marge_rest=0.1, ziel=ziel, beta=8.0,
                           lam=1.0, kl=0.1, lernrate=1e-3, epochen=1, stapel=16, keim=3, geraet="cpu", champion="",
                           ergebnis="")
    e = lernen(a)
    assert e["ziel"] == ziel and e["suchzuege"] == 40 and e["abstand_start"] > 0


# ---------------------------------------------------------------- Gegnermix (PFSP) und Population Based Training
def _neu(tmp_path, name):
    (tmp_path / name).mkdir()
    return tmp_path / name


def _steuerung(tmp_path, linien, **plan_extra):
    from dienst import Lager, Steuerung
    plan = {"name": "t", "stunden": 1, "vorliga": {"paare": 4, "seeds": 2, "paare_je_paket": 2}, "linien": linien,
            **plan_extra}
    return Steuerung(tmp_path, Lager(tmp_path / "z.db"), plan)


LINIE = {"k": 3, "m": 4, "anteil": 0.5, "kaempfe_je_runde": 10, "kaempfe_je_paket": 5,
         "lernen": {"lernrate": 1e-4, "kl": 0.15, "ziel": "hart"}}


def test_ohne_gegnermix_pakete_wie_bisher(tmp_path):
    st = _steuerung(tmp_path, {"A": LINIE})
    st.suchen_anlegen("A", LINIE, 0, st.champion, 10)
    pk = st.lager.pakete("A", 0, "suchen")
    assert pk and all("gegner" not in f for p in pk for f in p["daten"]["kaempfe"])


def test_pfsp_gegner_wiederholbar_und_nach_niederlagen(tmp_path):
    linie = dict(LINIE, gegner={"art": "pfsp", "regeln": ["wert", "gierig"], "alte_staende": 2, "mindest": 0.05})
    st = _steuerung(tmp_path, {"E": linie})
    einst = st.einst_wirksam(linie, {})
    z = {"staende": ["a" * 16, "b" * 16, "c" * 16]}
    pool = st.pfsp_pool(einst, z, such_netz="c" * 16)
    assert pool == ["wert", "gierig", "netzhash:" + st.champion, "netzhash:" + "a" * 16, "netzhash:" + "b" * 16]
    w0 = st.pfsp_gewichte(einst, z, pool)
    assert np.allclose(w0, 0.2)                                  # ohne Ergebnisse alle gleich
    st.pfsp_eintragen(einst, z, {"wert": [20, 18.0], "gierig": [20, 2.0]})
    w = st.pfsp_gewichte(einst, z, pool)
    assert w[1] > w[0] and min(w) >= 0.05 - 1e-9 and abs(sum(w) - 1) < 1e-9
    st.suchen_anlegen("E", einst, 0, st.champion, 40, (pool, w))
    g1 = [f["gegner"] for p in st.lager.pakete("E", 0, "suchen") for f in p["daten"]["kaempfe"]]
    assert set(g1) <= set(pool) and len(set(g1)) >= 3
    # dieselben Armeen wie ohne Gegnermix, dieselbe Auslosung bei Wiederholung
    st2 = _steuerung(_neu(tmp_path, "x"), {"E": linie})
    st2.suchen_anlegen("E", einst, 0, st.champion, 40, (pool, w))
    st2.suchen_anlegen("E", einst, 1, st.champion, 40)
    k1 = [f for p in st.lager.pakete("E", 0, "suchen") for f in p["daten"]["kaempfe"]]
    k2 = [f for p in st2.lager.pakete("E", 0, "suchen") for f in p["daten"]["kaempfe"]]
    assert k1 == k2
    st3 = _steuerung(_neu(tmp_path, "y"), {"E": linie})
    st3.suchen_anlegen("E", einst, 0, st.champion, 40)
    k3 = [f for p in st3.lager.pakete("E", 0, "suchen") for f in p["daten"]["kaempfe"]]
    assert [{k: v for k, v in f.items() if k != "gegner"} for f in k1] == k3


def test_pfsp_fenster(tmp_path):
    linie = dict(LINIE, gegner={"art": "pfsp", "fenster": 5})
    st = _steuerung(tmp_path, {"E": linie})
    z = {}
    st.pfsp_eintragen(linie, z, {"wert": [4, 4.0]})
    st.pfsp_eintragen(linie, z, {"wert": [3, 0.0]})
    assert z["pfsp"]["wert"] == [1, 1, 0, 0, 0]


def _sechs_linien(tmp_path, **pbt):
    linien = {n: dict(LINIE, k=3 + (n == "C"), m=4 + 4 * (n == "C")) for n in "ABCDEF"}
    st = _steuerung(tmp_path, linien, pbt={"alle_runden": 2, "keim": 7, **pbt})
    staerken = {"A": 0.55, "B": 0.50, "C": 0.62, "D": 0.58, "E": 0.40, "F": 0.52}
    for n, s_ in staerken.items():
        st.lager.schreiben(f"linie:{n}", {"runde": 2, "phase": "suchen", "letztes": n * 16, "bestes": n * 16,
                                          "bestes_runde": 1 if n != "D" else -1, "verlauf": [], "staerke": s_})
    return st


def test_pbt_schwaechste_uebernimmt_bestes_und_variiert(tmp_path):
    st = _sechs_linien(tmp_path)
    z = st.lager.lesen("linie:E")
    e = st.pbt_pruefen("E", z)
    assert e is not None and e["von"] == "C" and z["bestes"] == z["letztes"] == "C" * 16 and z["bestes_von"] == "C"
    assert set(e["faktoren"].values()) <= {0.8, 1.2} and set(e["faktoren"]) == {"lernen.lernrate", "lernen.kl", "k", "m"}
    f = e["faktoren"]
    assert abs(z["pbt_einst"]["lernen"]["lernrate"] - 1e-4 * f["lernen.lernrate"]) < 1e-15
    assert abs(z["pbt_einst"]["lernen"]["kl"] - 0.15 * f["lernen.kl"]) < 1e-12
    assert z["pbt_einst"]["k"] == (5 if f["k"] > 1 else 3) and z["pbt_einst"]["m"] == (10 if f["m"] > 1 else 6)
    wirksam = st.einst_wirksam(st.plan["linien"]["E"], z)
    assert wirksam["k"] == z["pbt_einst"]["k"] and wirksam["lernen"]["ziel"] == "hart"   # Art der Linie bleibt
    assert z["pbt"][-1] is e and "PBT" in (tmp_path / "steuerung.log").read_text(encoding="utf-8")
    # wiederholbar über den Keim
    st2 = _sechs_linien(_neu(tmp_path, "w"))
    z2 = st2.lager.lesen("linie:E")
    assert st2.pbt_pruefen("E", z2)["faktoren"] == f and z2["pbt_einst"] == z["pbt_einst"]


def test_pbt_nur_schwaechste_nur_alle_n_runden_mit_abstand(tmp_path):
    st = _sechs_linien(tmp_path)
    assert st.pbt_pruefen("B", st.lager.lesen("linie:B")) is None           # nicht die schwächste
    z = st.lager.lesen("linie:E")
    z["runde"] = 3
    assert st.pbt_pruefen("E", z) is None                                    # nicht dran (alle 2 Runden)
    st = _sechs_linien(_neu(tmp_path, "a"), mindest_abstand=0.5)
    z = st.lager.lesen("linie:E")
    assert st.pbt_pruefen("E", z) is None and z["bestes"] == "E" * 16           # zu knapp
    st = _sechs_linien(_neu(tmp_path, "b"))
    for n in "ABCF":
        zz = st.lager.lesen(f"linie:{n}")
        zz["bestes_runde"] = -1
        st.lager.schreiben(f"linie:{n}", zz)
    z = st.lager.lesen("linie:E")
    assert st.pbt_pruefen("E", z) is None                                    # D ist stark, aber nicht bestätigt
    st.plan["pbt"]["nur_bestaetigt"] = False
    assert st.pbt_pruefen("E", z)["von"] == "C"


def test_runde_beenden_setzt_staerke_und_ruft_pbt(tmp_path):
    st = _sechs_linien(tmp_path, alle_runden=3)
    z = st.lager.lesen("linie:E")
    z["offen"] = {"gegen_wert": {"punktquote": 0.7}, "bestes_gegen_wert": {"punktquote": 0.3}}
    st.runde_beenden("E", z, behalten=False)
    assert z["runde"] == 3 and z.get("bestes_von") == "C"                    # 0,3 → schwächste → übernimmt
    z = st.lager.lesen("linie:B")
    z["offen"] = {"gegen_wert": {"punktquote": 0.7}, "bestes_gegen_wert": {"punktquote": 0.3}}
    st.runde_beenden("B", z, behalten=True)
    assert z["staerke"] == 0.7 and "bestes_von" not in z


def test_vorlage_hat_sechs_linien_weich_hart_pfsp_pbt():
    import json
    plan = json.loads((ZENTRALE / "beispiel_lauf.json").read_text(encoding="utf-8"))
    linien = plan["linien"]
    assert len(linien) == 6 and all(len(n) == 1 and "A" <= n <= "Z" for n in linien)
    ziele = {l["lernen"].get("ziel", "hart") for l in linien.values()}
    assert ziele == {"hart", "weich"}
    assert any((l.get("gegner") or {}).get("art") == "pfsp" for l in linien.values())
    assert any(not l.get("gegner") for l in linien.values())
    assert int(plan["pbt"]["alle_runden"]) >= 1 and sorted(plan["pbt"]["faktoren"]) == [0.8, 1.2]
    for l in linien.values():
        assert 1 <= l["k"] <= 5 and l["kaempfe_je_runde"] >= l["kaempfe_je_paket"]


def test_frist_folgt_dem_aufwand_nach_pbt(tmp_path):
    import json
    from dienst import Lager
    lager = Lager(tmp_path / "z.db")
    alt = {"k": 3, "m": 4, "kaempfe": [{}] * 4}
    for i, dauer in enumerate([300, 400, 500, 600, 700]):
        lager.db.execute("INSERT INTO pakete (typ, linie, zustand, vergeben_um, fertig_zeit, daten) VALUES "
                         "('suchen', 'E', 'fertig', ?, ?, ?)", (1000.0 * i, 1000.0 * i + dauer, json.dumps(alt)))
    assert lager.frist_fuer("suchen", "E", 3600.0, json.dumps(alt)) == 2000.0
    neu = {"k": 5, "m": 10, "kaempfe": [{}] * 4}          # nach PBT: Netz und Suche einer stärkeren Linie
    assert abs(lager.frist_fuer("suchen", "E", 3600.0, neu) - 2000.0 * 50 / 12) < 1e-6
    lager.anlegen("suchen", "E", 9, "suchen", "h", neu)
    p = lager.vergeben("w1", {"suchen": 3600})
    frist = lager.db.execute("SELECT frist - vergeben_um FROM pakete WHERE id=?", (p["id"],)).fetchone()[0]
    assert abs(frist - 2000.0 * 50 / 12) < 1.0
