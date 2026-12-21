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
