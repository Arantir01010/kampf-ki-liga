"""Helden-Stufe 2: Beobachtung Fassung 3 – Länge und Aufbau, Fassung 2 unverändert, Rechnung Python gegen Godot."""
import base64
import json
import sys

import numpy as np
import pytest

from kampfenv.armeen import Armeewuerfel
from kampfenv.netzrechnung import AKTIONEN, FASSUNGEN, PLAETZE, aufteilung, laenge, vorwaerts_stapel
from kampfenv.server import STAMM, Kampfserver


def _paare(n=4, keim=21):
    w = Armeewuerfel(helden=True, helden_anteil=1.0)
    rng = np.random.default_rng(keim)
    return [w(rng) for _ in range(n)]


def _doc(fassung: int, h: int, c: int, seed: int = 3) -> dict:
    """Ein Stapelnetz mit festen Zufallsgewichten, ohne PyTorch (läuft auch im CI): dieselben Breiten wie
    kampfenv.stapelnetz.StapelNetz(h, c, fassung=…)."""
    m, g = FASSUNGEN[fassung]
    breiten = {"kodierer_eigen": [m, h, h], "kodierer_feind": [m, h, h], "lage": [4 * h + g, c, c],
               "kopf": [c, AKTIONEN - 70], "bewerter_feind": [c + h, h, 6], "bewerter_eigen": [c + h, h, 4]}
    rng = np.random.default_rng(seed)
    module = {}
    for name, b in breiten.items():
        module[name] = [{"ein": e, "aus": a, "w": [round(float(x), 6) for x in rng.normal(0, 1 / np.sqrt(e), e * a)],
                         "b": [round(float(x), 6) for x in rng.normal(0, 0.1, a)]} for e, a in zip(b, b[1:])]
    return {"fassung": 2, "architektur": "stapel", "beobachtung_fassung": fassung, "aktionen_fassung": 2,
            "aktivierung": "tanh", "breite_stapel": h, "breite_lage": c, "module": module,
            "gewichte": sum(len(s["w"]) + len(s["b"]) for v in module.values() for s in v), "eingang": laenge(fassung), "ausgang": 196}


def _b(n: dict) -> np.ndarray:
    return np.frombuffer(base64.b64decode(n["b64"]), np.float32)


def test_info_fassung3_und_vorgabe():
    with Kampfserver(binaer=True) as s2, Kampfserver(binaer=True, beobachtung=3) as s3:
        assert s2.info["beobachtung_fassung"] == 2 and s2.info["laenge"] == 383 == laenge(2)
        i = s3.info
        assert i["beobachtung_fassung"] == 3 and i["laenge"] == laenge(3)
        m, g = FASSUNGEN[3]
        assert len(i["merkmale"]) == m and len(i["global"]) == g
        assert i["merkmale"][:27] == s2.info["merkmale"] and i["global"][:5] == s2.info["global"]
        s3.senden({"befehl": "info", "beobachtung": 9})
        assert s3.lesen()["art"] == "fehler"


def test_fassung2_teil_gleich_und_helden_sichtbar():
    """Dieselben Kämpfe auf zwei Servern (Fassung 2 und 3), dieselben Züge: der Fassung-2-Teil jedes Platzes und die
    fünf globalen Zahlen sind gleich; mit Helden ist der Heldenteil besetzt, ohne Helden leer."""
    m3, g3 = FASSUNGEN[3]
    with Kampfserver(binaer=True) as s2, Kampfserver(binaer=True, beobachtung=3) as s3:
        namen = s3.info["global"]
        for i, p in enumerate(_paare(3) + [{k: v for k, v in _paare(1, 5)[0].items() if not k.startswith("held")}]):
            r = {"befehl": "reset", "armee_a": p["a"], "armee_b": p["b"], "seed": 40 + i, "lernseiten": [0],
                 "gegner": "wert", "max_aktionen": 300}
            for k in ("held_neu_a", "held_neu_b"):
                if k in p:
                    r[k] = p[k]
            s2.senden(r)
            s3.senden(r)
            zuege = 0
            while True:
                n2, n3 = s2.lesen(), s3.lesen()
                assert n2["art"] == n3["art"]
                if n2["art"] == "ende":
                    assert n2["sieger"] == n3["sieger"] and n2["aktionen"] == n3["aktionen"]
                    break
                b2, b3 = _b(n2), _b(n3)
                assert b3.shape == (laenge(3),)
                for k in range(2 * PLAETZE):
                    assert np.array_equal(b2[k * 27:(k + 1) * 27], b3[k * m3:k * m3 + 27])
                assert np.array_equal(b2[2 * PLAETZE * 27:], b3[2 * PLAETZE * m3: 2 * PLAETZE * m3 + 5])
                glob = b3[2 * PLAETZE * m3:]
                held = glob[namen.index("eigen_held")], glob[namen.index("feind_held")]
                assert held == ((1.0, 1.0) if "held_neu_a" in p else (0.0, 0.0))
                if zuege == 0 and "held_neu_a" in p:
                    assert glob[namen.index("eigen_stufe")] > 0
                assert np.all(np.isfinite(b3)) and np.abs(b3).max() <= 2.0
                zuege += 1
                s2.senden({"befehl": "step", "aktion": n2["erlaubt"][0]})
                s3.senden({"befehl": "step", "aktion": n3["erlaubt"][0]})


@pytest.mark.parametrize("fassung", [2, 3])
def test_rechnung_python_gleich_godot(tmp_path, fassung):
    """Ein Stapelnetz der Fassung mit festen Zufallsgewichten: Godot (Rules_KI_Netz) rechnet je Zug der Lernseite auf
    derselben Lage mit; die Werte gleichen der NumPy-Rechnung, die gewählte Nummer ist dieselbe."""
    doc = _doc(fassung, h=16, c=16)
    pfad = tmp_path / "pruefnetz.json"
    pfad.write_text(json.dumps(doc), encoding="utf-8")
    sys.path.insert(0, str(STAMM / "zentrale"))
    from netz import Netz
    nz = Netz(doc)
    groesste, lagen = 0.0, 0
    with Kampfserver(binaer=True, beobachtung=fassung) as s:
        for i, p in enumerate(_paare(4, keim=30 + fassung)):
            s.senden({"befehl": "reset", "armee_a": p["a"], "armee_b": p["b"], "seed": 60 + i, "lernseiten": [0],
                      "gegner": "wert", "max_aktionen": 300, "held_neu_a": p["held_neu_a"], "held_neu_b": p["held_neu_b"],
                      "pruef_netz": str(pfad)})
            while True:
                n = s.lesen()
                assert n["art"] != "fehler", n
                if n["art"] == "ende":
                    break
                b = _b(n).astype(np.float64)
                y = vorwaerts_stapel(doc["module"], b)
                g = np.asarray(n["pruef_werte"], np.float64)
                groesste = max(groesste, float(np.abs(y - g).max()), float(np.abs(nz.logits(b) - y).max()))
                maske = np.zeros(196, bool)
                maske[n["erlaubt"]] = True
                wahl = int(np.argmax(np.where(maske, y, -np.inf)))
                assert wahl == int(n["pruef_nummer"])
                lagen += 1
                s.senden({"befehl": "step", "aktion": wahl})
    assert lagen > 20 and groesste < 1e-5


def test_volles_netz_fassung3_unter_der_grenze(monkeypatch):
    """Das Netz des Ports (h 64, c 112) in Fassung 3 bleibt unter der Grenze der Liga, und die Einreichungsprüfung nimmt
    es an (Fassung 2 bleibt lesbar: der Champion selbst)."""
    doc = _doc(3, h=64, c=112)
    assert aufteilung(doc["module"]) == FASSUNGEN[3]
    assert doc["gewichte"] < 150_000
    sys.path.insert(0, str(STAMM / "liga"))
    import einreichung_pruefen as ep
    import tempfile, pathlib
    with tempfile.TemporaryDirectory() as t:
        for d in (doc, json.loads(ep.CHAMPION.read_text(encoding="utf-8"))):
            pfad = pathlib.Path(t) / "kampfnetz.json"
            pfad.write_text(json.dumps(d), encoding="utf-8")
            fehler, _ = ep.netz_pruefen(pfad)
            assert fehler == [], fehler
        falsch = dict(doc, beobachtung_fassung=2)
        pfad.write_text(json.dumps(falsch), encoding="utf-8")
        assert any("passen nicht" in f for f in ep.netz_pruefen(pfad)[0])
