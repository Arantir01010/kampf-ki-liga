"""Helden-Stufe 3: die Liga misst auf zwei verdeckten Mengen (ohne Helden wie in Saison 1, dazu die Heldenmenge).

- Die alte Menge bleibt bitgleich: dieselben Paare und Startwerte wie vor Stufe 3 für ein Test-Geheimnis.
- Die Heldenmenge trägt in jedem Paar beide Helden, ist wiederholbar und hängt am Geheimnis.
- Das Gesamturteil (docs/REGELN.md, „Saisons“): beide Mengen zusammen, keine Menge gesichert schlechter.
- Ein kurzer Liga-Lauf mit beiden Mengen läuft durch (braucht Godot, wie test_kampfenv).

Kein Test hier braucht PyTorch.
"""
from __future__ import annotations

import hashlib
import json
import sys

import numpy as np
import pytest

from kampfenv.armeen import Armeewuerfel
from kampfenv.server import STAMM

sys.path.insert(0, str(STAMM / "liga"))
import liga  # noqa: E402

GEHEIM = "test-geheim"
# Prüfsummen der Menge ohne Helden (12 Paare, 2 Startwerte je Lauf), gerechnet mit liga.py vor Helden-Stufe 3
# (Stand 4467961). Ändern sie sich, misst die Liga auf anderen Armeen als in Saison 1 – das ist ein Saisonwechsel,
# kein Testfehler (auch eine Änderung an kern/data/creatures.json ändert sie).
ALTE_MENGE = {"haupt": "62629a8fac6456df", "bestaetigung": "ce80474588755534", "gegenprobe": "eccaf4b7e1416c35"}


def _summe(paare, seeds) -> str:
    return hashlib.sha256(json.dumps([paare, seeds], sort_keys=True).encode()).hexdigest()[:16]


@pytest.mark.parametrize("lauf", sorted(ALTE_MENGE))
def test_alte_menge_bitgleich(lauf):
    paare, seeds = liga.armeepaare(GEHEIM, lauf, 12), liga.startwerte(GEHEIM, lauf, 2)
    assert _summe(paare, seeds) == ALTE_MENGE[lauf]
    # und unabhängig von der Prüfsumme: genau die Rechnung von Saison 1 (Vorgabewürfel, Keim "<lauf>:armeen")
    w, rng = Armeewuerfel(), np.random.default_rng(liga._keim(GEHEIM, lauf + ":armeen"))
    assert paare == [{"name": f"{lauf} {i + 1:03d}", **w(rng)} for i in range(12)]
    assert seeds == [int(x) for x in np.random.default_rng(liga._keim(GEHEIM, lauf + ":seeds")).integers(1, 2**31 - 1, 2)]
    assert not any(k.startswith("held") for p in paare for k in p)


def test_heldenmenge_traegt_helden_und_ist_wiederholbar():
    h = liga.armeepaare(GEHEIM, "haupt", 40, True)
    assert h == liga.armeepaare(GEHEIM, "haupt", 40, True), "dasselbe Geheimnis, dieselbe Menge"
    assert liga.startwerte(GEHEIM, "haupt", 2, True) == liga.startwerte(GEHEIM, "haupt", 2, True)
    for p in h:
        assert p["name"].startswith("haupt held ")
        for k in ("held_neu_a", "held_neu_b"):
            held = p[k]
            assert held["name"] and 1 <= held["stufe"] <= 20 and held["aufstieg"] is True
            assert not any(s.startswith("_") for s in held), "nur Schlüssel für den Kampfserver"
        assert "koeder" not in p
    # eigene Namen, eigener Keim: keine Doppelpartie fällt mit der alten Menge zusammen
    alt = liga.armeepaare(GEHEIM, "haupt", 40)
    assert not {p["name"] for p in h} & {p["name"] for p in alt}
    assert [p["a"] for p in h] != [p["a"] for p in alt]
    assert liga.startwerte(GEHEIM, "haupt", 2, True) != liga.startwerte(GEHEIM, "haupt", 2)
    # anderes Geheimnis, anderer Lauf: andere Menge
    assert liga.armeepaare("anderes", "haupt", 40, True) != h
    assert liga.armeepaare(GEHEIM, "bestaetigung", 40, True) != h
    # gleich starke Paare (gleiche Stufe auf beiden Seiten) im Anteil des Trainings, nicht alle
    gleich = sum(p["held_neu_a"]["stufe"] == p["held_neu_b"]["stufe"] for p in liga.armeepaare(GEHEIM, "x", 200, True))
    assert 40 <= gleich <= 120


# ---------------------------------------------------------------- Gesamturteil mit erfundenen Kämpfen
def _falsch_spielen(quoten: dict):
    """Ersetzt liga.spielen: Punkte je Doppelpartie nach Menge und Gegner fest vorgegeben (wiederholbar)."""
    def spielen(netz, gegner, paare, seeds, prozesse):
        aus = []
        for paar in paare:
            menge = "mit_helden" if " held " in paar["name"] else "ohne_helden"
            art = "wert" if gegner == "wert" else "champion"
            q = quoten[(art, menge, "kopie" if "champion_vorher" in str(netz) else "neu")]
            rng = np.random.default_rng(int(hashlib.sha256(paar["name"].encode()).hexdigest()[:8], 16))
            for seed in seeds:
                for seite in (0, 1):
                    aus.append({"paar": paar["name"], "seed": int(seed), "seite": seite,
                                "punkte": 1.0 if rng.random() < q else 0.0})
        return aus
    return spielen


def _quoten(ohne: float, mit: float, wert_neu=(0.6, 0.6), wert_alt=(0.6, 0.6)) -> dict:
    return {("champion", "ohne_helden", "neu"): ohne, ("champion", "mit_helden", "neu"): mit,
            ("wert", "ohne_helden", "neu"): wert_neu[0], ("wert", "mit_helden", "neu"): wert_neu[1],
            ("wert", "ohne_helden", "kopie"): wert_alt[0], ("wert", "mit_helden", "kopie"): wert_alt[1]}


def _messen(monkeypatch, tmp_path, quoten, helden_n=60):
    monkeypatch.setattr(liga, "spielen", _falsch_spielen(quoten))
    return liga.messen(tmp_path, GEHEIM, 60, 2, 20, 1, helden_n, 20)


def test_urteil_klar_besser_auf_beiden(monkeypatch, tmp_path):
    erg = _messen(monkeypatch, tmp_path, _quoten(0.8, 0.8))
    assert erg["entscheidung"] == "neuer_champion", erg["grund"]
    assert erg["saison"] == liga.SAISON == 2
    assert set(erg["mengen"]["haupttest"]) == {"ohne_helden", "mit_helden"}
    assert erg["haupttest"]["kaempfe"] == 2 * 60 * 2 * 2, "Haupttest = beide Mengen zusammen"
    assert set(erg["gegenprobe"]) == {"ohne_helden", "mit_helden"}
    md = liga.markdown(liga.WURZEL / "einreichungen" / "probe" / "x", erg)
    assert "mit Helden" in md and "ohne Helden" in md and "Saison 2" in md


def test_urteil_gesichert_schlechter_auf_einer_menge(monkeypatch, tmp_path):
    """Zusammen deutlich besser, aber auf der Heldenmenge gesichert schlechter: kein Champion."""
    erg = _messen(monkeypatch, tmp_path, _quoten(0.98, 0.3))
    assert erg["haupttest"]["elo_unten"] > 0
    assert erg["entscheidung"] == "kein_champion" and "mit_helden" in erg["grund"]


def test_urteil_gegenprobe_je_menge(monkeypatch, tmp_path):
    erg = _messen(monkeypatch, tmp_path, _quoten(0.8, 0.8, wert_neu=(0.6, 0.3), wert_alt=(0.6, 0.6)))
    assert erg["entscheidung"] == "kein_champion" and "Gegenprobe" in erg["grund"] and "mit_helden" in erg["grund"]


def test_ohne_heldenmenge_wie_saison1(monkeypatch, tmp_path):
    erg = _messen(monkeypatch, tmp_path, _quoten(0.8, 0.0), helden_n=0)
    assert erg["entscheidung"] == "neuer_champion"
    assert set(erg["mengen"]["haupttest"]) == {"ohne_helden"} and set(erg["gegenprobe"]) == {"ohne_helden"}
    assert erg["haupttest"] == erg["mengen"]["haupttest"]["ohne_helden"]


def test_rangliste_kennt_saisons(monkeypatch, tmp_path):
    (tmp_path / "einreichungen" / "a" / "n1").mkdir(parents=True)
    for name, saison, e in [("n1", None, 1100.0), ("n2", 2, 1020.0)]:
        o = tmp_path / "einreichungen" / "a" / name
        o.mkdir(parents=True, exist_ok=True)
        erg = {"elo_absolut": e, "entscheidung": "kein_champion", "datum": "2026-12-21T00:00:00+00:00"}
        if saison:
            erg["saison"] = saison
        (o / "ergebnis.json").write_text(json.dumps(erg), encoding="utf-8")
        (o / "steckbrief.json").write_text(json.dumps({"name": name, "autor": "a"}), encoding="utf-8")
    monkeypatch.setattr(liga, "WURZEL", tmp_path)
    monkeypatch.setattr(liga, "RANGLISTE", tmp_path / "RANGLISTE.md")
    monkeypatch.setattr(liga, "CHAMPION_INFO", tmp_path / "champion.json")
    liga.rangliste_schreiben()
    t = (tmp_path / "RANGLISTE.md").read_text(encoding="utf-8")
    beste = t.split("## Bestleistung je Mitwirkendem")[1].split("## Alle")[0]
    assert "[n2]" in beste and "[n1]" not in beste, "je Autor zählt die jüngste Saison"
    assert "| 1100 | 1 | [n1]" in t and "| 1020 | 2 | [n2]" in t


# ---------------------------------------------------------------- kurzer echter Lauf (Godot)
def test_liga_probelauf_beide_mengen(tmp_path):
    """Ein verrauschtes Startnetz gegen den Champion: wenige Paare je Menge, beide Mengen gespielt und ausgewertet."""
    d = json.loads(liga.CHAMPION.read_text(encoding="utf-8"))
    rng = np.random.default_rng(1)
    for m in d["module"].values():
        for s in m:
            s["w"] = [round(x + float(rng.normal(0, 0.05)), 5) for x in s["w"]]
    (tmp_path / "kampfnetz.json").write_text(json.dumps(d), encoding="utf-8")
    erg = liga.messen(tmp_path, liga.OEFFENTLICH, 2, 1, 2, 2, 2, 2)
    assert erg["entscheidung"] in ("neuer_champion", "kein_champion")
    assert set(erg["mengen"]["haupttest"]) == {"ohne_helden", "mit_helden"}
    for e in erg["mengen"]["haupttest"].values():
        assert e["kaempfe"] == 2 * 1 * 2 and e["doppelpartien"] == 2
    assert erg["haupttest"]["kaempfe"] == 8
    assert not (liga.WURZEL / "liga" / ".champion_vorher.json").exists()
