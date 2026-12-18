"""L-270: Helden, die der Kampfserver baut (`held_neu_a`/`held_neu_b`), und die Köder-Aufstellung (`koeder`, K-954)."""
import pytest

from kampfenv.server import Kampfserver

FEE_GEGEN_DRACHEN = {"armee_a": [{"key": "Preserve/3rd/SharpShooter", "count": 25}, {"key": "Preserve/Wood_Elf", "count": 20},
                                 {"key": "Preserve/Sprite", "count": 40}],
                     "armee_b": [{"key": "Preserve/Gold_Dragon", "count": 3}]}


@pytest.fixture(scope="module")
def server():
    with Kampfserver() as s:
        s.senden({"befehl": "info"})
        s.info_l270 = s.lesen()
        yield s


def _erster_zug(server, **zusatz):
    """Reset mit Lernseite 0; liefert den ersten Zug der Seite 0 und spielt den Kampf mit Verteidigen zu Ende."""
    server.senden({"befehl": "reset", "seed": 18, "lernseiten": [0], "gegner": "wert", "max_aktionen": 300,
                   **FEE_GEGEN_DRACHEN, **zusatz})
    erster, ende = None, None
    while ende is None:
        n = server.lesen()
        if n.get("art") == "fehler":
            return n, None
        if n.get("art") == "ende":
            ende = n
            break
        erster = erster or n
        server.senden({"befehl": "step", "aktion": 0})
    return erster, ende


def _eigene_stapel(server, zug) -> int:
    merkmale = server.info_l270["merkmale"]
    i, je = merkmale.index("vorhanden"), len(merkmale)
    return sum(1 for p in range(server.info_l270["plaetze"]) if zug["b"][p * je + i] > 0.5)


def test_koeder_teilt_nur_mit_held(server):
    ohne, _ = _erster_zug(server)
    nur_koeder, _ = _erster_zug(server, koeder=[0])
    mit_held, _ = _erster_zug(server, held_neu_a={"klasse": "Knight", "stufe": 1}, held_neu_b={"klasse": "Knight"})
    beides, _ = _erster_zug(server, held_neu_a={"klasse": "Knight", "stufe": 1}, held_neu_b={"klasse": "Knight"},
                            koeder=[0])
    assert _eigene_stapel(server, ohne) == 3
    assert _eigene_stapel(server, nur_koeder) == 3                  # K-954: ohne Held der Seite kein Köder
    assert _eigene_stapel(server, mit_held) == 3
    assert _eigene_stapel(server, beides) > 3                       # 1er-Splitter auf den freien Plätzen


def test_ohne_neue_schluessel_derselbe_kampf(server):
    a, ea = _erster_zug(server)
    b, eb = _erster_zug(server)
    assert a["b"] == b["b"] and ea["wert"] == eb["wert"] and ea["aktionen"] == eb["aktionen"]


def test_benannter_held_mit_maschinen_und_fehler(server):
    _, ende = _erster_zug(server, held_neu_a={"name": "Ossir", "stufe": 21, "kriegsmaschinen": ["ballista", "FirstAidTent"]})
    assert ende is not None and ende["sieger"] in (0, 1, -1)
    for falsch, grund in [({"name": "Niemand"}, "kein Held"), ({"klasse": "Pirat"}, "unbekannte Klasse"),
                          ({"klasse": "Knight", "kriegsmaschinen": ["katapult"]}, "unbekannte Kriegsmaschine")]:
        n, _ = _erster_zug(server, held_neu_a=falsch)
        assert n["art"] == "fehler" and grund in n["grund"], n
