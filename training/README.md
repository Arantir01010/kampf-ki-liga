# Training

Verstärkungslernen über dem Kampfkern (`../kern`). Der Kern läuft als kopfloser Godot-Prozess, Python spielt über TCP
mit (Protokoll in `../kern/README.md`). Einrichtung und Einstieg: `../docs/MITMACHEN.md`.

| Datei | Inhalt |
|---|---|
| `kampfenv/` | Gymnasium-Umgebung `KampfEnv` mit Aktionsmaske, `KampfVecEnv` (viele Umgebungen in einem Prozess), Armeewürfel, Stapelnetz (`stapelnetz.py`), Rechnung ohne PyTorch (`netzrechnung.py`), Gegnermix (`pfsp.py`), Taktik-Szenarien. |
| `ablauf.py`, `ABLAUF.md` | Der gestufte Lernlauf mit Schranken: umgebung, gegenprobe, sammeln, vortraining, ppo, experte, abnahme. |
| `plaene/` | Pläne für `ablauf.py` (`probe` für den Trockenlauf, `standard`, und die Pläne früherer Läufe als Vorlage). |
| `lernen_ppo.py` | MaskablePPO mit Vortraining am Lehrer, Gegnermix, Selbstspiel gegen eingefrorene Netze. |
| `expertenschleife.py` | Suchzüge mit frischen Würfeln, Nachlernen nach Siegquote. |
| `bewerten.py`, `validieren.py`, `messen.py` | Siegquoten auf den Prüfarmeen, Validierungsmenge, Durchsatz. |
| `export_kampfnetz.py` | Schreibt ein Modell als `kampfnetz.json` aus (das Format, das Spiel und Liga lesen). |
| `szenarien/` | Taktik-Szenarien für Training und eigene Tests. |
| `tests/` | pytest (`uv run pytest -q`). Tests mit Godot werden übersprungen, wenn Godot nicht gefunden wird. |

Bisherige Bestwerte des Startnetzes (`l240_b`, Stapelnetz mit 91 448 Gewichten, PPO plus Expertenschleife): rund
62 % Siege gegen die geschriebene KI `wert` auf 1 024 Kämpfen mit Armeen, die das Training nie sah.

Godot wird so gesucht: `--godot`, Umgebungsvariable `KAMPFKERN_GODOT`, `werkzeuge/godot/` im Repo, `godot` im PATH.
