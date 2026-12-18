"""pytest für die Lernwerkzeuge aus L-040: Armeewürfel, Lehrernummer, Bewertung, Export des Netzes.
Aufruf im Ordner training:  uv run pytest -q
"""
from __future__ import annotations

import json

import numpy as np
import pytest

from kampfenv import KampfEnv, pruefarmeen
from kampfenv.armeen import FRAKTIONEN, Armeewuerfel
from kampfenv.bewertung import bewerte, politik_lehrer
from kampfenv.server import PROJEKT, godot_finden

try:
    godot_finden()
    GODOT_FEHLT = False
except FileNotFoundError:
    GODOT_FEHLT = True

braucht_godot = pytest.mark.skipif(GODOT_FEHLT, reason="Godot-Konsole nicht gefunden (KAMPFKERN_GODOT oder werkzeuge/godot/)")


# ---------------------------------------------------------------- Armeewürfel (ohne Godot)
def test_armeewuerfel_baut_gueltige_armeen():
    kreaturen = json.load(open(PROJEKT / "data" / "creatures.json", encoding="utf-8"))
    wuerfel = Armeewuerfel(budget=(3000, 30000))
    rng = np.random.default_rng(1)
    spiegel = 0
    for _ in range(300):
        paar = wuerfel(rng)
        for armee in (paar["a"], paar["b"]):
            assert 1 <= len(armee) <= 7
            assert len({e["key"].split("/")[0] for e in armee}) == 1, "eine Armee, eine Fraktion"
            assert armee[0]["key"].split("/")[0] in FRAKTIONEN
            stufen = [int(kreaturen[e["key"]]["CreatureTier"]) for e in armee]
            assert len(set(stufen)) == len(stufen), "je Stufe höchstens ein Stapel"
            assert all(int(e["count"]) >= 1 for e in armee)
            power = sum(int(e["count"]) * int(kreaturen[e["key"]]["Power"]) for e in armee)
            assert 1000 < power < 60000
        spiegel += 1 if paar["a"] == paar["b"] else 0
    assert 20 < spiegel < 110, "etwa ein Fünftel Spiegelkämpfe"


def test_armeewuerfel_ist_wiederholbar_und_mischt_feste_paare():
    fest = pruefarmeen("training")
    a = Armeewuerfel(feste_paare=fest, fest_anteil=0.5)
    erste = [a(np.random.default_rng(7)) for _ in range(3)]
    assert erste[0] == erste[1] == erste[2], "gleicher Zufallsstand, gleiches Paar"
    rng = np.random.default_rng(3)
    feste = sum(1 for _ in range(200) if any(p["a"] == q["a"] and p["b"] == q["b"] for q in fest for p in [a(rng)]))
    assert 60 < feste < 140
    assert Armeewuerfel(max_stapel=2).max_stapel == 2
    rng = np.random.default_rng(4)
    klein = Armeewuerfel(max_stapel=2)
    assert all(len(klein(rng)["a"]) <= 2 for _ in range(50))


# ---------------------------------------------------------------- Export (ohne Godot)
def test_ausgeschriebenes_netz_rechnet_wie_das_modell():
    import torch

    from export_kampfnetz import schichten_lesen, vorwaerts
    from lernen_ppo import Raumhalter, modell_bauen

    modell = modell_bauen(Raumhalter(369, 136))
    schichten = json.loads(json.dumps(schichten_lesen(modell)))          # so, wie GDScript sie läse
    assert [(s["ein"], s["aus"]) for s in schichten] == [(369, 128), (128, 128), (128, 136)]
    assert sum(len(s["w"]) + len(s["b"]) for s in schichten) == 81416 < 100_000
    rng = np.random.default_rng(2)
    for _ in range(20):
        b = (rng.random(369) * (rng.random(369) < 0.4)).astype(np.float32)
        maske = rng.random(136) < 0.3
        maske[0] = True
        y = vorwaerts(schichten, b)
        with torch.no_grad():
            logits = modell.policy.get_distribution(torch.as_tensor(b[None]), action_masks=maske[None]).distribution.logits[0].numpy()
        eigene = np.where(maske, y, -np.inf)
        eigene = eigene - np.log(np.sum(np.exp(eigene[maske] - eigene[maske].max()))) - eigene[maske].max()
        assert np.allclose(eigene[maske], logits[maske], atol=2e-3)
        vom_modell, _ = modell.predict(b, action_masks=maske, deterministic=True)
        assert int(np.argmax(np.where(maske, y, -np.inf))) == int(vom_modell)


# ---------------------------------------------------------------- Lehrer und Bewertung (mit Godot)
@braucht_godot
def test_lehrernummer_ist_immer_erlaubt():
    env = KampfEnv(paare=Armeewuerfel(), lernseite="wechselnd", lehrer="wert")
    zuege = 0
    for k in range(25):
        b, info = env.reset(seed=500 + k)
        fertig = False
        while not fertig:
            assert info["lehrer"] in info["erlaubt"], "der Lehrer nennt eine Nummer, die hier gilt"
            assert env.lehrer_nummer() == info["lehrer"]
            b, r, ende, abbruch, info = env.step(info["lehrer"])
            zuege += 1
            fertig = ende or abbruch
        assert "anfang" in info and float(info["anfang"]["0"]) > 0 and float(info["anfang"]["1"]) > 0
    env.close()
    assert zuege > 200
    ohne = KampfEnv()
    b, info = ohne.reset(seed=1)
    assert "lehrer" not in info and ohne.lehrer_nummer() == -1
    ohne.close()


@braucht_godot
def test_bewertung_zaehlt_beide_seiten():
    paare = pruefarmeen("training")[:3]
    e = bewerte(politik_lehrer(), paare, seeds=[1001, 1002], lehrer="wert")
    assert e["kaempfe"] == 3 * 2 * 2 and e["ungueltig"] == 0
    assert e["je_seite"]["0"]["kaempfe"] == e["je_seite"]["1"]["kaempfe"] == 6
    assert e["siege"] == e["je_seite"]["0"]["siege"] + e["je_seite"]["1"]["siege"]
    assert sum(v["kaempfe"] for v in e["je_paar"].values()) == e["kaempfe"]
    assert 0.0 <= e["erhalten"] <= 1.0
    # Spiegelpaar, derselbe Seed: der Lehrer spielt auf beiden Seiten gegen dieselbe Regel – genau eine Seite gewinnt.
    wieder = bewerte(politik_lehrer(), paare, seeds=[1001, 1002], lehrer="wert")
    assert wieder["siege"] == e["siege"], "dieselben Kämpfe, dasselbe Ergebnis"


# ---------------------------------------------------------------- Hänger (mit Godot)
@braucht_godot
def test_haenger_wird_fallakte_und_der_lauf_geht_weiter(tmp_path, monkeypatch):
    import kampfenv.env as modul
    monkeypatch.setattr(modul, "FALLABLAGE", tmp_path)
    env = KampfEnv(frist=5.0)
    b, info = env.reset(seed=1)
    erste = info["erlaubt"][0]
    env.server.prozess.kill()                     # der Server stirbt mitten im Kampf
    env.server.prozess.wait()
    b, r, ende, abbruch, info = env.step(erste)
    assert abbruch and not ende and r == 0.0 and info["haenger"] is True and info["gewonnen"] is False
    assert env.haenger == 1 and env.action_masks().sum() == 1
    akten = list(tmp_path.glob("fall_*.json"))
    assert len(akten) == 1
    fall = json.load(open(akten[0], encoding="utf-8"))
    assert fall["befehl"]["befehl"] == "reset" and fall["zuege"] == [erste] and fall["letzte_nachricht"]["befehl"] == "step"
    # … und die Umgebung spielt mit einem neuen Server weiter, als wäre nichts gewesen.
    for k in range(3):
        b, info = env.reset(seed=10 + k)
        fertig = False
        while not fertig:
            b, r, ende, abbruch, info = env.step(info["erlaubt"][0])
            fertig = ende or abbruch
        assert "haenger" not in info
    # Eine Antwort, die nicht rechtzeitig kommt, ist derselbe Fall. (Eine winzige Frist am Socket taugt dafür nicht:
    # Python rundet sie auf eine Millisekunde auf, und der Server antwortet schneller.)
    b, info = env.reset(seed=20)

    def keine_antwort():
        raise TimeoutError("timed out")
    env.server.lesen = keine_antwort
    b, r, ende, abbruch, info = env.step(info["erlaubt"][0])
    assert abbruch and info["haenger"] is True and env.haenger == 2 and len(list(tmp_path.glob("fall_*.json"))) == 2
    b, info = env.reset(seed=21)
    assert b.shape == (383,)
    env.close()


# ---------------------------------------------------------------- L-070: gemischte Aufstellung
def test_armeewuerfel_ohne_mischen_wie_vorher_mit_mischen_nur_umgestellt():
    """Ohne `mischen` zieht der Würfel genau wie vor L-070 (Prüfsumme der ersten 300 Würfe mit Keim 11, gemessen gegen
    die alte Fassung) -- Pläne und Läufe bleiben gleich. Mit `mischen` ändert sich nur die Reihenfolge der Stapel: das
    Mischen kommt nach dem Wurf, der erste Wurf desselben Keims hat also dieselben Stapel."""
    import hashlib
    fest = pruefarmeen("training")
    rng = np.random.default_rng(11)
    w = Armeewuerfel(feste_paare=fest, fest_anteil=0.25)
    wuerfe = [w(rng) for _ in range(300)]
    assert hashlib.sha256(json.dumps(wuerfe, sort_keys=True).encode()).hexdigest()[:16] == "d6997271e59fb9e6"
    ohne = Armeewuerfel(feste_paare=fest, fest_anteil=0.25)
    mit = Armeewuerfel(feste_paare=fest, fest_anteil=0.25, mischen=1.0)
    umgestellt = 0
    for keim in range(60):
        p, q = ohne(np.random.default_rng(keim)), mit(np.random.default_rng(keim))
        for k in "ab":
            assert sorted(json.dumps(e, sort_keys=True) for e in p[k]) == sorted(json.dumps(e, sort_keys=True) for e in q[k])
            umgestellt += int(p[k] != q[k])
    assert umgestellt > 30, "mit mischen=1.0 ist die Reihenfolge meist eine andere"
    kr = json.load(open(PROJEKT / "data" / "creatures.json", encoding="utf-8"))
    rng = np.random.default_rng(8)
    gemischt = [mit(rng) for _ in range(200)]
    unsortiert = sum(1 for p in gemischt for k in "ab" if len(p[k]) > 1
                     and [int(kr[e["key"]]["CreatureTier"]) for e in p[k]] != sorted(int(kr[e["key"]]["CreatureTier"]) for e in p[k]))
    assert unsortiert > 100, "die Mehrzahl der Armeen ist nicht mehr nach Stufe sortiert"


# ---------------------------------------------------------------- L-120: Validierungsmenge der Entwurfsarbeit
def test_validierungsmenge_ist_wiederholbar_und_disjunkt():
    """Die Menge, auf der Entwürfe verglichen werden, ist bei gleichem Keim gleich und teilt kein Paar mit Training,
    altem Rückhalt, Auswahl (Keim 777) oder großer Rückhaltmenge – sonst würde der Rückhalt doch zum Wegweiser."""
    import validieren
    from rueckhalt_bauen import schluessel, verbotene
    paare = validieren.paare_bauen(32)
    assert paare == validieren.paare_bauen(32)
    tabu, _ = verbotene()
    gross = json.load(open(PROJEKT / "data" / "pruefarmeen_gross.json", encoding="utf-8"))["rueckhalt_gross"]
    tabu |= {schluessel(p) for p in gross}
    assert not any(schluessel(p) in tabu for p in paare)
    assert len({schluessel(p) for p in paare}) == 32
    assert validieren.SEED_AB > max(1004, 4), "Kampf-Seeds fern der Abnahme (ab 1001) und der PPO-Prüfung (1–4)"


# ---------------------------------------------------------------- L-120: Stapelnetz
def test_stapelnetz_teilt_gewichte_und_rechnet_ausgeschrieben_gleich():
    """Das Stapelnetz liest jeden Stapel mit denselben Gewichten: vertauscht man zwei Gegnerplätze, tauschen Schuss- und
    Nahkampfwerte mit. Ausgeschrieben (gerundet, Format 2) rechnet numpy wie PyTorch, und der Politikteil bleibt unter
    100 000 Gewichten (L-080)."""
    import torch

    from kampfenv.stapelnetz import (AKTIONEN, LAENGE, MERKMALE, PLAETZE, StapelNetz, dokument_gewichte, module_laden,
                                     module_lesen, vorwaerts_stapel)
    torch.manual_seed(5)
    netz = StapelNetz()
    module = module_lesen(netz, 5)
    module_laden(netz, module)
    assert dokument_gewichte(module) == 91448 < 100_000          # Fassung 2: je Kodierer 64 Gewichte mehr (L-240)
    x = torch.rand(8, LAENGE)
    for seite in (0, PLAETZE * MERKMALE):
        x[:, seite: seite + PLAETZE * MERKMALE: MERKMALE] = (torch.rand(8, PLAETZE) > 0.3).float()
    with torch.no_grad():
        y = netz.forward_actor(x)
        f = x[:, PLAETZE * MERKMALE: 2 * PLAETZE * MERKMALE].reshape(8, PLAETZE, MERKMALE).clone()
        f[:, [1, 4]] = f[:, [4, 1]]
        x2 = x.clone()
        x2[:, PLAETZE * MERKMALE: 2 * PLAETZE * MERKMALE] = f.reshape(8, -1)
        y2 = netz.forward_actor(x2)
    assert y.shape == (8, AKTIONEN)
    assert torch.allclose(y[:, 2 + 1], y2[:, 2 + 4], atol=1e-6) and torch.allclose(y[:, 9 + 4], y2[:, 9 + 1], atol=1e-6)
    abw = max(float(np.abs(vorwaerts_stapel(module, x[i].numpy()) - y[i].double().numpy()).max()) for i in range(8))
    assert abw < 1e-5, abw


# ---------------------------------------------------------------- L-120: frische Würfel für die Suche
@braucht_godot
def test_wuerfel_wuerfelt_ab_dem_zug_neu_und_laesst_das_nachspielen_gleich():
    """Kampfserver-Option "wuerfel" (L-120): Ohne sie ist derselbe Kampf Zug für Zug gleich – darauf beruht das
    Nachspielen einer Suche. Mit ihr ist der Kampf bis zu diesem Zug derselbe und danach eine neue Stichprobe."""
    import validieren
    paare = validieren.paare_bauen(128)[:4]
    env = KampfEnv(paare=paare, gegner="wert", max_aktionen=300)

    def spiel(paar, wuerfel):
        b, info = env.reset(options={"paar": paar, "lernseite": 0, "kampf_seed": 5001})
        beob, fertig, n = [b.copy()], False, 0
        while not fertig:
            a = int(np.flatnonzero(env.action_masks())[-1])        # fest: die letzte erlaubte Nummer
            if n == 2 and wuerfel is not None:
                env.wuerfel = wuerfel
            b, _, e1, e2, info = env.step(a)
            beob.append(b.copy())
            fertig, n = e1 or e2, n + 1
        return beob, (info["sieger"], info["aktionen"], info["wert"]["0"], info["wert"]["1"])

    try:
        anders = 0
        for paar in paare:
            b1, e1 = spiel(paar, None)
            b2, e2 = spiel(paar, None)
            assert e1 == e2 and len(b1) == len(b2) and all(np.array_equal(x, y) for x, y in zip(b1, b2))
            b3, e3 = spiel(paar, 11)
            assert all(np.array_equal(x, y) for x, y in zip(b1[:3], b3[:3])), "bis zum neu gewürfelten Zug gleich"
            anders += int(e3 != e1)
        assert anders >= 1, "neue Würfel ändern keinen der vier Kämpfe"
    finally:
        env.close()


# ---------------------------------------------------------------- L-230: Expertenschleife
@braucht_godot
def test_expertenschleife_sucht_fair_und_schreibt_suchzuege(tmp_path):
    """Die Suche spielt jeden Kandidaten nach, würfelt ab dort neu und liefert je Kandidat eine Siegquote in [0, 1];
    der beste Zug ist einer der Kandidaten, der Zug des Netzes der wahrscheinlichste. Ein frisches Stapelnetz genügt."""
    from types import SimpleNamespace

    import expertenschleife
    import validieren
    from lernen_ppo import Raumhalter, modell_bauen
    modell = modell_bauen(Raumhalter(383, 196), SimpleNamespace(netz="stapel", kritiker="mlp"))
    modell.save(tmp_path / "netz.zip")
    s = expertenschleife.Sucher(str(tmp_path / "netz.zip"), k=2, m=2)
    try:
        paar = validieren.paare_bauen(128)[1]
        r = s.kampf(paar, 0, 5001, 1.0, np.random.default_rng(1), folge_suche=False)
    finally:
        s.schliessen()
    assert not r["ohne_zug"] and r["proben"]
    for p in r["proben"]:
        assert p["bester"] in p["kand"] and p["kand"][0] == p["netz"]
        assert all(0.0 <= x <= 1.0 for x in p["sieg"]) and len(p["sieg"]) == len(p["kand"]) <= 2
    assert s.schritte_sim > len(r["proben"])
