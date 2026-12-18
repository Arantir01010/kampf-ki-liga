"""L-290: Helden und Köder im Armeewürfel des Trainings – ohne die neuen Schlüssel derselbe Würfel wie vorher, mit ihnen
Helden auf beiden Seiten, `koeder: [Lernseite]` im reset und keine Begegnung von `koeder_messen.py` im Training."""
import numpy as np

from kampfenv import KampfEnv, pruefarmeen
from kampfenv.armeen import KLASSEN, Armeewuerfel, _schluessel, probe_schluessel
from koeder_messen import BEGEGNUNGEN


def _paare(w, n=300, keim=5):
    rng = np.random.default_rng(keim)
    return [w(rng) for _ in range(n)]


def test_ohne_neue_schluessel_derselbe_wuerfel():
    fest = pruefarmeen("training")
    alt = _paare(Armeewuerfel(feste_paare=fest, fest_anteil=0.25))
    neu = _paare(Armeewuerfel(feste_paare=fest, fest_anteil=0.25, held_anteil=0.0, koeder=False, ohne_probe=False))
    assert alt == neu
    assert all(set(p) == {"a", "b"} for p in neu)


def test_helden_und_koeder_im_paar():
    paare = _paare(Armeewuerfel(held_anteil=0.5, held_stufe=(1, 12), koeder=True), n=400)
    mit = [p for p in paare if "held_neu_a" in p]
    assert 120 < len(mit) < 280                                   # Anteil 0,5 von 400
    for p in mit:
        for k in ("held_neu_a", "held_neu_b"):
            assert p[k]["klasse"] in KLASSEN and 1 <= p[k]["stufe"] <= 12
        assert p["koeder"] == "lernseite"
    assert all("koeder" not in p for p in paare if "held_neu_a" not in p)


def test_probe_begegnungen_kommen_nicht_ins_training():
    # die Begegnungen selbst als feste Paare: der Würfel muss jede verwerfen und neu würfeln
    fest = [{"a": [{"key": k, "count": n} for k, n in a], "b": [{"key": k, "count": n} for k, n in b]}
            for _, a, b in BEGEGNUNGEN]
    fest += [{"a": p["b"], "b": p["a"]} for p in fest]
    aus = probe_schluessel()
    assert len(aus) == 2 * len(BEGEGNUNGEN)
    assert sum(_schluessel(p) in aus for p in _paare(Armeewuerfel(feste_paare=fest, fest_anteil=0.5))) > 0
    assert not any(_schluessel(p) in aus for p in _paare(Armeewuerfel(feste_paare=fest, fest_anteil=0.5, ohne_probe=True)))


def _eigene_stapel(env, b) -> int:
    je = len(env.info_server["merkmale"])
    i = env.info_server["merkmale"].index("vorhanden")
    return sum(1 for p in range(env.info_server["plaetze"]) if b[p * je + i] > 0.5)


def test_env_schickt_held_und_koeder_der_lernseite():
    armee = [{"key": "Preserve/3rd/SharpShooter", "count": 25}, {"key": "Preserve/Wood_Elf", "count": 20},
             {"key": "Preserve/Sprite", "count": 40}]
    drachen = [{"key": "Preserve/Gold_Dragon", "count": 3}]
    held = {"klasse": "Knight", "stufe": 1}
    env = KampfEnv(paare=[{"a": armee, "b": drachen}])
    try:
        stapel = {}
        for name, zusatz in [("ohne", {}), ("held", {"held_neu_a": held, "held_neu_b": held}),
                             ("koeder", {"held_neu_a": held, "held_neu_b": held, "koeder": "lernseite"})]:
            b, _ = env.reset(seed=1, options={"paar": {"a": armee, "b": drachen, **zusatz}, "kampf_seed": 18,
                                              "lernseite": 0})
            stapel[name] = _eigene_stapel(env, b)
            assert env._befehl.get("koeder") == ([0] if name == "koeder" else None)
        assert stapel["ohne"] == 3 and stapel["held"] == 3
        assert stapel["koeder"] > 3                                 # K-954: Splitter vor den Schützen
        # Lernseite 1: der Köder gilt der Seite, die lernt
        env.reset(seed=1, options={"paar": {"a": drachen, "b": armee, "held_neu_a": held, "held_neu_b": held,
                                            "koeder": "lernseite"}, "kampf_seed": 18, "lernseite": 1})
        assert env._befehl["koeder"] == [1]
    finally:
        env.close()
