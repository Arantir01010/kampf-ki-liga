"""champ1 (20.12.2026) stürzte in `ablauf.netz_einsetzen` ab, weil `laeufe/export/` in einem frischen Klon fehlte."""
import json

import ablauf


def test_netz_einsetzen_legt_zielordner_an(tmp_path):
    lauf = tmp_path / "lauf"
    lauf.mkdir()
    netz = {"aktionen_fassung": 2, "beobachtung_fassung": 2, "freigabe": "probe", "bericht": {}}
    (lauf / "kampfnetz.json").write_text(json.dumps(netz), encoding="utf-8")
    ziel = tmp_path / "laeufe" / "export" / "kampfnetz.json"
    assert not ziel.parent.exists()
    meldung = ablauf.netz_einsetzen(lauf, ziel)
    assert ziel.is_file()
    assert json.loads(ziel.read_text(encoding="utf-8")) == netz
    assert "ersetzt" in meldung
