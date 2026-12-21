"""pytest für den gestuften Ablauf (L-110): die Schranken urteilen richtig, die Reihenfolge ist erzwungen, der Plan ist
festgeschrieben. Kein Test hier braucht Godot. Aufruf im Ordner training:  uv run pytest -q
"""
from __future__ import annotations

import json

import pytest

import ablauf

# Die Prüfsumme des Standardplans. Wer `plaene/standard.json` ändert, muss sie hier nachziehen – mit Absicht: eine
# verschobene Schranke soll im Diff zweimal auffallen. Das darf nur eine Aufgabe mit `staerke: stark` (ABLAUF.md, 6).
STANDARDPLAN = "cbd010279323"          # L-210: Abnahme auf rueckhalt_gross, Latte 2sigma
# L-120: Entwurfspläne mit eigener Prüfsumme – dieselben Schranken wie der Standardplan, nur andere Einstellungen.
ENTWURFSPLAENE = {"l120_a": "8555e024145d", "l120_b": "beff008ff54d", "l120_c": "155dea70de96",
                  "l120_d": "d09432c7ae12",          # l120_d: Stapelnetz (Plan-Feld netz), 25.09.2026
                  "l120_e": "38b49d7c843f",          # l120_e: l120_d + Expertenschleife (Plan-Feld experte, L-230)
                  "l240_b": "a572f0cecfa8",          # l240_b: l120_e auf der Beobachtung Fassung 2 (Zugleiste, L-240)
                  "l250_a": "ad371973d425",          # l250_a: l240_b ohne Experte, GPU, breiteres Stapelnetz (Forschung, L-250)
                  "l250_b": "d8b6c8bba469",          # l250_b: l250_a mit 16 statt 8 Mio. PPO-Schritten (Forschung, L-250)
                  "l290_a": "d77bac312aa4"}          # l290_a: l240_b mit Helden und Ködern im Armeewürfel (Plan-Feld armeen, L-290)
# Helden-Stufe 3: Pläne in Beobachtung Fassung 3 – wie die Entwurfspläne, nur die Abnahme-Schranke `gewichte` folgt der
# Grenze für Fassung 3 (150 000 statt 100 000, Stufe 2).
F3PLAENE = {"helden_f3": "e64cff44336a"}     # helden_f3: l290_a in Fassung 3 mit Heldenwürfel (Plan-Felder beobachtung, armeen.helden)

ERWARTETE_SCHRANKEN = {
    "gegenprobe": {"lehrer_siegquote", "zufall_siegquote", "ungueltig"},
    "sammeln": {"zuege_anteil", "haenger_je_million"},
    "vortraining": {"uebereinstimmung", "nachahmer_siegquote"},
    "ppo": {"schritte_anteil", "haenger_je_million", "abbrueche_anteil"},
    "abnahme": {"kaempfe_je_menge", "ungueltig", "nachgerechnet_anteil", "gewichte", "plan_unveraendert"},
}
# L-230: nur in Plänen mit dem Feld "experte"
SCHRANKEN_EXPERTE = {"runden_anteil", "suchzuege_je_kampf", "anders_anteil"}


def test_standardplan_ist_festgeschrieben():
    plan, pruefsumme = ablauf.plan_laden("standard")
    assert pruefsumme == STANDARDPLAN, "plaene/standard.json wurde geändert – siehe Kommentar an STANDARDPLAN"
    assert not plan.get("nur_probe"), "der Standardplan ist kein Trockenlauf"
    assert plan["latte"]["siegquote"] == 0.6


@pytest.mark.parametrize("name", sorted(ENTWURFSPLAENE))
def test_entwurfsplaene_sind_festgeschrieben_und_messen_wie_der_standard(name):
    plan, pruefsumme = ablauf.plan_laden(name)
    standard, _ = ablauf.plan_laden("standard")
    assert pruefsumme == ENTWURFSPLAENE[name], f"plaene/{name}.json wurde geändert"
    for teil in ["latte", "abnahme", "sammeln", "vortraining"]:
        assert plan[teil] == standard[teil], f"{name}: '{teil}' weicht vom Standardplan ab – die Läufe wären nicht vergleichbar"
    # dieselben Schranken je Stufe des Standardplans; dazu nur die der Expertenschleife, wenn der Plan sie hat (L-230)
    assert {k: plan["schranken"][k] for k in standard["schranken"]} == standard["schranken"], f"{name}: Schranken"
    assert set(plan["schranken"]) - set(standard["schranken"]) == ({"experte"} if "experte" in plan else set())
    assert plan["ppo"]["pruef_seeds"] == standard["ppo"]["pruef_seeds"] and plan["ppo"]["gegner"] == standard["ppo"]["gegner"]


@pytest.mark.parametrize("name", sorted(F3PLAENE))
def test_f3plaene_sind_festgeschrieben_und_messen_wie_der_standard(name):
    """Helden-Stufe 3: dieselben Schranken und Messungen wie der Standard, nur `gewichte` bis 149 999 (Fassung 3)."""
    plan, pruefsumme = ablauf.plan_laden(name)
    standard, _ = ablauf.plan_laden("standard")
    assert pruefsumme == F3PLAENE[name], f"plaene/{name}.json wurde geändert"
    assert plan["beobachtung"] == 3 and plan["netz"] == "stapel"
    for teil in ["latte", "abnahme", "sammeln", "vortraining"]:
        assert plan[teil] == standard[teil], f"{name}: '{teil}' weicht vom Standardplan ab"
    for stufe, schranken in standard["schranken"].items():
        for k, s in schranken.items():
            if (stufe, k) == ("abnahme", "gewichte"):
                assert plan["schranken"][stufe][k]["grenze"] == 149999 and plan["schranken"][stufe][k]["art"] == "max"
            else:
                assert plan["schranken"][stufe][k] == s, f"{name}: Schranke {stufe}.{k}"
    assert set(plan["schranken"]) - set(standard["schranken"]) == ({"experte"} if "experte" in plan else set())
    assert plan["ppo"]["pruef_seeds"] == standard["ppo"]["pruef_seeds"] and plan["ppo"]["gegner"] == standard["ppo"]["gegner"]


def test_helden_f3_baut_heldenwuerfel_und_fassung3(monkeypatch):
    """Das Plan-Feld armeen.helden (JSON true) kommt als Heldenwuerfel im Würfel von Sammeln, PPO und Expertenschleife
    an (lernen_ppo.wuerfel_bauen), und beobachtung_setzen stellt alle Umgebungen des Laufs auf Fassung 3."""
    import numpy as np

    import lernen_ppo
    from kampfenv.armeen import Heldenwuerfel
    plan, _ = ablauf.plan_laden("helden_f3")
    assert plan["armeen"]["helden"] is True
    w = lernen_ppo.wuerfel_bauen(armeen=plan["armeen"])
    assert isinstance(w.helden, Heldenwuerfel) and w.helden_anteil == 0.8 and w.helden_gleich == 0.3
    rng = np.random.default_rng(5)
    paare = [w(rng) for _ in range(200)]
    mit = sum("held_neu_a" in p and "held_neu_b" in p for p in paare)
    assert 130 <= mit <= 190, mit
    assert all("name" in p["held_neu_a"] for p in paare if "held_neu_a" in p), "benannte Helden aus dem Heldenwürfel"
    monkeypatch.delenv("KAMPF_BEOBACHTUNG", raising=False)
    ablauf.beobachtung_setzen(plan)
    import os
    assert os.environ["KAMPF_BEOBACHTUNG"] == "3"
    ablauf.beobachtung_setzen(ablauf.plan_laden("l290_a")[0])
    assert "KAMPF_BEOBACHTUNG" not in os.environ


@pytest.mark.parametrize("name", ["standard", "probe", *sorted(ENTWURFSPLAENE), *sorted(F3PLAENE)])
def test_plaene_sind_vollstaendig(name):
    plan, _ = ablauf.plan_laden(name)
    for stufe, erwartet in ERWARTETE_SCHRANKEN.items():
        assert set(plan["schranken"][stufe]) == erwartet, f"{name}: Schranken der Stufe {stufe}"
        for schranke in plan["schranken"][stufe].values():
            assert schranke["art"] in ("min", "max", "bereich")
            assert str(schranke["quelle"]).strip() and str(schranke["bedeutung"]).strip(), "jede Schranke nennt Quelle und Bedeutung (INV-3)"
    for teil in ["sammeln", "vortraining", "ppo", "abnahme", "latte"]:
        assert teil in plan
    if "experte" in plan:
        assert set(plan["schranken"]["experte"]) == SCHRANKEN_EXPERTE, f"{name}: Schranken der Stufe experte"
        for teil in ["runden", "kaempfe", "anteil", "k", "m", "prozesse", "lernen"]:
            assert teil in plan["experte"], f"{name}: experte.{teil}"
    if name == "standard":
        assert plan["schranken"]["abnahme"]["kaempfe_je_menge"]["grenze"] >= 500, "Abnahme von L-040: 500 Kämpfe"
    assert "rueckhalt_gross" in plan["abnahme"]["mengen"], f"{name}: die Abnahme misst die große Rückhaltmenge (L-210)"
    assert plan["abnahme"]["freigabe_mengen"] == ["training", "rueckhalt_gross"], f"{name}: Freigabe auf training und rueckhalt_gross"
    assert plan["latte"]["besser_als_lehrer"] == "2sigma"


def test_urteil():
    assert ablauf.urteil({"art": "min", "grenze": 0.7}, 0.77)[0]
    assert not ablauf.urteil({"art": "min", "grenze": 0.7}, 0.69)[0]
    assert ablauf.urteil({"art": "max", "grenze": 0}, 0)[0]
    assert not ablauf.urteil({"art": "max", "grenze": 0}, 1)[0]
    assert ablauf.urteil({"art": "bereich", "grenze": [0.42, 0.58]}, 0.483)[0]
    assert not ablauf.urteil({"art": "bereich", "grenze": [0.42, 0.58]}, 0.61)[0]
    with pytest.raises(ValueError):
        ablauf.urteil({"art": "ungefaehr", "grenze": 1}, 1)


def test_stufe_abschliessen_schreibt_das_urteil(tmp_path, capsys):
    plan = {"schranken": {"vortraining": {"uebereinstimmung": {"art": "min", "grenze": 0.7},
                                          "nachahmer_siegquote": {"art": "min", "grenze": 0.38}}}}
    ok = ablauf.stufe_abschliessen(tmp_path, "vortraining", {"uebereinstimmung": 0.77, "nachahmer_siegquote": 0.46}, plan, "t", "abc", 1.0)
    assert ok and "STUFE vortraining: BESTANDEN" in capsys.readouterr().out
    assert ablauf.schon_bestanden(tmp_path, "vortraining", "abc")
    assert not ablauf.schon_bestanden(tmp_path, "vortraining", "anderer-plan"), "bestanden gilt nur für denselben Plan"
    ok = ablauf.stufe_abschliessen(tmp_path, "vortraining", {"uebereinstimmung": 0.61, "nachahmer_siegquote": 0.46}, plan, "t", "abc", 1.0)
    aus = capsys.readouterr().out
    assert not ok and "STUFE vortraining: NICHT BESTANDEN – uebereinstimmung: 0.61 < 0.7" in aus and "ABLAUF.md" in aus
    assert not ablauf.schon_bestanden(tmp_path, "vortraining", "abc")
    # Eine Schranke des Plans ohne gemessenen Wert fällt – ein Tippfehler im Plan schaltet nichts still ab.
    ok = ablauf.stufe_abschliessen(tmp_path, "vortraining", {"uebereinstimmung": 0.9}, plan, "t", "abc", 1.0)
    assert not ok and "kein Wert gemessen" in capsys.readouterr().out


def test_fremder_plan_wird_verweigert_trockenlauf_geleert(tmp_path, capsys):
    """I-530: Stufen aus einem anderen Plan im Laufordner -- echter Lauf: NICHT BEGONNEN; Trockenlauf: Ordner geleert."""
    plan, pruefsumme = ablauf.plan_laden("standard")
    echt = tmp_path / "echt"
    echt.mkdir()
    ablauf.stufe_abschliessen(echt, "umgebung", {}, {"schranken": {}}, "standard", "alterplan", 1.0)
    assert ablauf.eine_stufe("gegenprobe", echt, plan, "standard", pruefsumme, False) == 2
    aus = capsys.readouterr().out
    assert "NICHT BEGONNEN" in aus and "anderen Plan" in aus and (echt / "bericht.json").is_file(), "der echte Lauf bleibt unangetastet"
    probe, ps = ablauf.plan_laden("probe")
    trocken = tmp_path / "trocken"
    trocken.mkdir()
    ablauf.stufe_abschliessen(trocken, "umgebung", {}, {"schranken": {}}, "probe", "alterplan", 1.0)
    (trocken / "bestes.zip").write_bytes(b"alt")
    assert ablauf.eine_stufe("gegenprobe", trocken, probe, "probe", ps, False) == 2, "danach fehlt die Stufe davor: NICHT BEGONNEN"
    assert "geleert" in capsys.readouterr().out and not (trocken / "bestes.zip").exists() and not (trocken / "bericht.json").exists()


def test_reihenfolge_ist_erzwungen(tmp_path, capsys):
    plan, pruefsumme = ablauf.plan_laden("probe")
    assert ablauf.eine_stufe("sammeln", tmp_path, plan, "probe", pruefsumme, False) == 2
    assert "NICHT BEGONNEN" in capsys.readouterr().out
    # Bestanden mit einem anderen Plan zählt nicht als Vorbedingung.
    ablauf.stufe_abschliessen(tmp_path, "gegenprobe", {"lehrer_siegquote": 0.5, "zufall_siegquote": 0.05, "ungueltig": 0}, plan, "probe", "alt", 1.0)
    assert ablauf.eine_stufe("sammeln", tmp_path, plan, "probe", pruefsumme, False) == 2


def test_einordnen_nimmt_die_schwaechere_menge():
    latte = {"siegquote": 0.6, "besser_als_lehrer": 0.545}

    def m(training, rueckhalt, gierig=0.9):
        return [{"gegner": "wert", "menge": "training", "siegquote": training}, {"gegner": "wert", "menge": "rueckhalt", "siegquote": rueckhalt},
                {"gegner": "gierig", "menge": "training", "siegquote": gierig}]
    assert ablauf.einordnen(m(0.66, 0.61), latte)[0] == "erreicht"
    assert ablauf.einordnen(m(0.70, 0.58), latte)[0] == "besser_als_lehrer", "der Rückhalt zählt, nicht nur das Training"
    assert ablauf.einordnen(m(0.70, 0.52), latte)[0] == "unter_der_latte"
    assert ablauf.einordnen(m(0.50, 0.50, gierig=0.99), latte)[0] == "unter_der_latte", "ein leichter Gegner hebt die Einordnung nicht"


def test_einordnen_zwei_sigma_je_menge_und_zaehlende_mengen():
    """L-210: die Schwelle „besser als der Lehrer" folgt der Kämpfezahl der Menge; der alte Rückhalt steht nachrichtlich."""
    latte = {"siegquote": 0.6, "besser_als_lehrer": "2sigma"}
    assert abs(ablauf.lehrerschwelle(latte, 528) - 0.5435) < 0.001 and abs(ablauf.lehrerschwelle(latte, 1024) - 0.5313) < 0.001
    assert ablauf.lehrerschwelle({"siegquote": 0.6, "besser_als_lehrer": 0.545}, 1024) == 0.545, "eine Zahl im Plan gilt fest"

    def m(training, gross, alt=0.30):
        return [{"gegner": "wert", "menge": "training", "siegquote": training, "kaempfe": 528},
                {"gegner": "wert", "menge": "rueckhalt", "siegquote": alt, "kaempfe": 512},
                {"gegner": "wert", "menge": "rueckhalt_gross", "siegquote": gross, "kaempfe": 1024}]
    zaehlt = ["training", "rueckhalt_gross"]
    assert ablauf.einordnen(m(0.66, 0.61), latte, zaehlt)[0] == "erreicht", "der alte Rückhalt (30 %) zählt nicht mehr"
    assert "rueckhalt 30.0 % (nachrichtlich)" in ablauf.einordnen(m(0.66, 0.61), latte, zaehlt)[1]
    assert ablauf.einordnen(m(0.55, 0.535), latte, zaehlt)[0] == "besser_als_lehrer", "54,4 % bzw. 53,1 % sind die Schwellen"
    assert ablauf.einordnen(m(0.55, 0.525), latte, zaehlt)[0] == "unter_der_latte"
    assert ablauf.einordnen(m(0.54, 0.60), latte, zaehlt)[0] == "unter_der_latte", "auch das Training muss die Schwelle nehmen"
    assert ablauf.einordnen(m(0.66, 0.61), latte)[0] == "unter_der_latte", "ohne zählende Mengen zählt jede gemessene"


def test_grosse_rueckhaltmenge_ist_fest_und_disjunkt():
    """L-210: pruefarmeen_gross.json hat mindestens 48 Paare aus festem Keim, wörtlich disjunkt zu Training, altem Rückhalt
    und den Auswahlpaaren – und rueckhalt_bauen.bauen erzeugt genau diese Datei wieder."""
    import rueckhalt_bauen
    from kampfenv import pruefarmeen
    paare = pruefarmeen("rueckhalt_gross")
    assert len(paare) >= 48
    doc = json.load(open(rueckhalt_bauen.ZIEL, encoding="utf-8"))
    tabu, _ = rueckhalt_bauen.verbotene()
    schluessel = [rueckhalt_bauen.schluessel(p) for p in paare]
    assert len(set(schluessel)) == len(paare) and not (set(schluessel) & tabu)
    neu, _ = rueckhalt_bauen.bauen(len(paare), int(doc["_keim"]))
    assert [rueckhalt_bauen.schluessel(p) for p in neu] == schluessel, "gleicher Keim, gleiche Paare"


def test_netz_wird_nur_ersetzt_wenn_es_besser_ist(tmp_path):
    def doc(lauf, rueckhalt):
        return {"freigabe": "unter_der_latte", "bericht": {"lauf": lauf, "bewertung": {"messungen": [
            {"gegner": "wert", "menge": "training", "siegquote": 0.9}, {"gegner": "wert", "menge": "rueckhalt", "siegquote": rueckhalt}]}}}
    ordner, ziel = tmp_path / "lauf", tmp_path / "data" / "kampfnetz.json"
    ordner.mkdir()
    ziel.parent.mkdir()
    json.dump(doc("neu", 0.55), open(ordner / "kampfnetz.json", "w", encoding="utf-8"))
    assert "ersetzt" in ablauf.netz_einsetzen(ordner, ziel) and json.load(open(ziel, encoding="utf-8"))["bericht"]["lauf"] == "neu"
    json.dump(doc("schlechter", 0.51), open(ordner / "kampfnetz.json", "w", encoding="utf-8"))
    assert "bleibt" in ablauf.netz_einsetzen(ordner, ziel) and json.load(open(ziel, encoding="utf-8"))["bericht"]["lauf"] == "neu"
    json.dump(doc("besser", 0.62), open(ordner / "kampfnetz.json", "w", encoding="utf-8"))
    assert "ersetzt" in ablauf.netz_einsetzen(ordner, ziel) and json.load(open(ziel, encoding="utf-8"))["bericht"]["lauf"] == "besser"
    # L-210: kennen beide die große Menge, entscheidet sie – auch gegen den alten Rückhalt.
    def doc2(lauf, rueckhalt, gross):
        d = doc(lauf, rueckhalt)
        d["bericht"]["bewertung"]["messungen"].append({"gegner": "wert", "menge": "rueckhalt_gross", "siegquote": gross})
        return d
    json.dump(doc2("alt_gross", 0.70, 0.55), open(ziel, "w", encoding="utf-8"))
    json.dump(doc2("neu_gross", 0.80, 0.54), open(ordner / "kampfnetz.json", "w", encoding="utf-8"))
    assert "bleibt" in ablauf.netz_einsetzen(ordner, ziel) and "rueckhalt_gross" in ablauf.netz_einsetzen(ordner, ziel)
    json.dump(doc2("neu_gross2", 0.40, 0.56), open(ordner / "kampfnetz.json", "w", encoding="utf-8"))
    assert "ersetzt" in ablauf.netz_einsetzen(ordner, ziel) and json.load(open(ziel, encoding="utf-8"))["bericht"]["lauf"] == "neu_gross2"
    # I-520: ein Bestand aus einer anderen Nummerierung zählt nicht -- er wird ersetzt, auch wenn seine Zahlen besser waren.
    alt_f1 = doc2("alt_fassung1", 0.99, 0.99)
    alt_f1.update({"aktionen_fassung": 1, "beobachtung_fassung": 1})
    neu_f2 = doc2("neu_fassung2", 0.30, 0.30)
    neu_f2.update({"aktionen_fassung": 2, "beobachtung_fassung": 1})
    json.dump(alt_f1, open(ziel, "w", encoding="utf-8"))
    json.dump(neu_f2, open(ordner / "kampfnetz.json", "w", encoding="utf-8"))
    meldung = ablauf.netz_einsetzen(ordner, ziel)
    assert "ersetzt" in meldung and "Fassung" in meldung and json.load(open(ziel, encoding="utf-8"))["bericht"]["lauf"] == "neu_fassung2"
    assert ablauf.fassung_passt(neu_f2, neu_f2) and not ablauf.fassung_passt(alt_f1, neu_f2)


def test_bericht_als_text_traegt_datum_und_zahlen(tmp_path):
    je_seite = {"0": {"siegquote": 0.4}, "1": {"siegquote": 0.7}}
    bericht = {"hardware": {"cpu": "Test-CPU", "kerne_logisch": 16, "torch": "2.x", "geraet": "cpu"},
               "freigabe": {"stufe": "unter_der_latte", "grund": "Testgrund"},
               "stufen": {"ppo": {"bestanden": True, "dauer_s": 120.0, "schranken": [{"schranke": "schritte_anteil", "text": "1 ≥ 1"}]}},
               "bewertung": [{"modell": "bestes.zip", "seed_ab": 1001, "messungen": [
                   {"gegner": "wert", "menge": "rueckhalt", "kaempfe": 512, "siege": 281, "siegquote": 0.5488, "je_seite": je_seite,
                    "erhalten": 0.25, "abbrueche": 1}]}]}
    ablauf.bericht_schreiben(tmp_path, bericht)
    text = ablauf.bericht_text(tmp_path, "standard", "abc", "data/kampfnetz.json bleibt")
    assert "[Messung " in text and "| wert | rueckhalt | 512 | 281 | **54.9 %**" in text
    assert "Prüfsumme `abc`" in text and "unter_der_latte" in text and "Nicht von Hand ändern" in text


def test_losgeloester_start_verweigert_den_doppelstart(tmp_path, capsys):
    import time
    json.dump({"zeit": time.time(), "schritte": 1000, "ziel": 3000, "bewertungen": 1, "beste_siegquote": 0.5},
              open(tmp_path / "puls.json", "w", encoding="utf-8"))
    assert ablauf.losgeloest_starten(tmp_path, "ppo", "probe") == 2, "frischer Puls, Ziel nicht erreicht: es läuft schon"
    assert "läuft bereits" in capsys.readouterr().out
    assert not (tmp_path / "ppo.log").exists(), "und es wurde kein Prozess gestartet"


def test_expertenschleife_nur_in_plaenen_mit_dem_feld(tmp_path, capsys):
    """L-230: Die Stufe experte gibt es nur in Plänen mit dem Feld "experte"; alle älteren Pläne laufen wie vorher
    (PPO, dann Abnahme). Mit dem Feld steht sie zwischen PPO und Abnahme und ist Vorbedingung der Abnahme."""
    standard, ps = ablauf.plan_laden("standard")
    assert ablauf.stufen_des_plans(standard) == ["umgebung", "gegenprobe", "sammeln", "vortraining", "ppo", "abnahme"]
    assert ablauf.eine_stufe("experte", tmp_path, standard, "standard", ps, False) == 0
    assert "ENTFÄLLT" in capsys.readouterr().out
    mit = dict(standard, experte={"runden": 1, "kaempfe": 10, "anteil": 0.5, "k": 3, "m": 8, "prozesse": 2})
    assert ablauf.stufen_des_plans(mit)[-3:] == ["ppo", "experte", "abnahme"]
    ablauf.stufe_abschliessen(tmp_path, "ppo", {}, {"schranken": {}}, "mit", "summe", 1.0)
    assert ablauf.eine_stufe("abnahme", tmp_path, mit, "mit", "summe", False) == 2, "ohne bestandene experte keine Abnahme"
    assert "Stufe davor (experte)" in capsys.readouterr().out


def test_forschungsplan_hat_keine_abnahme(tmp_path, capsys):
    """L-250: Ein Plan mit dem Feld "forschung" (Netz über der Grenze aus L-080) kommt nie in den Port – die Abnahme
    beginnt gar nicht erst, auch wenn alle Stufen davor bestanden sind. Ältere Pläne: Vorgabe CPU, Netz des Ports."""
    plan, ps = ablauf.plan_laden("l250_a")
    assert plan["forschung"] is True and plan["geraet"] == "cuda"
    for stufe in ["umgebung", "gegenprobe", "sammeln", "vortraining", "ppo"]:
        ablauf.stufe_abschliessen(tmp_path, stufe, {}, {"schranken": {}}, "l250_a", ps, 1.0)
    assert ablauf.eine_stufe("abnahme", tmp_path, plan, "l250_a", ps, False) == 2
    aus = capsys.readouterr().out
    assert "NICHT BEGONNEN" in aus and "Forschungsplan" in aus
    standard, _ = ablauf.plan_laden("standard")
    assert ablauf.netz_felder(standard) == {"geraet": "cpu", "stapel_netz": None, "forschung": False}


def test_experte_lernparameter_hart_ist_vorgabe_und_weich_schaltbar():
    hart = ablauf.experte_lernparameter({"kl": 0.5})
    assert hart["ziel"] == "hart" and hart["beta"] == 8.0 and hart["lam"] == 1.0 and hart["kl"] == 0.5
    assert hart["marge"] == 0.25 and hart["marge_rest"] == 0.05 and hart["lernrate"] == 3e-5
    weich = ablauf.experte_lernparameter({"ziel": "weich", "beta": 4, "lam": 0.5})
    assert weich["ziel"] == "weich" and weich["beta"] == 4.0 and weich["lam"] == 0.5
    with pytest.raises(ValueError):
        ablauf.experte_lernparameter({"ziel": "mittel"})
