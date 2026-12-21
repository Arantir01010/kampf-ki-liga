# Helden, Stufe 1: Helden im Kampf vollständig

Stand 21.12.2026. Ziel: Die Kampf-KI soll künftig in Kämpfen lernen und gemessen werden, wie sie auf der Karte
vorkommen – mit benannten Helden samt Spezialisierung, Stufe, Fertigkeiten und Talenten, Zauberbuch, Artefakten
(mit Sätzen) und Kriegsmaschinen. Der Heldenzug selbst bleibt regelgespielt (`Rules_KI_Kampf.held_wahl`); das Netz
spielt weiter nur die Kreaturen.

## Was neu ist

**Kern (`kern/lernen/kampfserver.gd`, `_held_bauen`).** Neue, freiwillige Schlüssel in `held_neu_a`/`held_neu_b`.
Ohne sie baut der Server wie unter L-270.

| Schlüssel | Wirkung |
|---|---|
| `name` | benannter Held aus `data/heroes.json` (Klasse, Spezialisierung, Startfertigkeiten), wie bisher |
| `aufstieg: true` | je gewonnener Stufe ein Angebot wie im Spiel (`Rules_Skills.offer`, neue Fertigkeiten nach `class_probs`), daraus eine Option gleichverteilt; danach Erleuchtung nachziehen |
| `fertigkeiten`, `talente` | ersetzen die Startfertigkeiten |
| `gilde: 0..5`, `bibliothek` | Zauber der Magiergilde der Heldenfraktion bis zu dieser Stufe (`Rules_Magic.guild_draw`), gelernt wird, was der Held beherrschen darf |
| `zauber` | zusätzliche Zauber (Port-Kennungen) |
| `artefakte` | Kennungen aus `data/artifacts.json`, aufgenommen und in einen freien Platz gelegt; Sätze wirken über die angelegten Teile |
| `kriegsmaschinen` | wie bisher |

Mit einem der neuen Schlüssel beginnt der Held mit vollem Mana. Der neue Befehl `{"befehl": "held", "spec": …,
"saat": n}` baut nur den Helden und zeigt ihn (Werte, Fertigkeiten, Zauber, Artefakte, Sätze): für Tests und zum
Prüfen des Würfels.

`data/artifacts.json` (Zahlen und Kennungen, ohne Texte) liest `Rules_Artifacts` selbst; `game_data.gd` braucht dafür
nichts Neues.

**Python (`training/kampfenv/armeen.py`).** `Heldenwuerfel` würfelt realistische Helden:

- benannter Held, zu 80 % aus der Fraktion der eigenen Armee
- Stufe 1–20 gleichverteilt, Aufstieg im Kern
- Gilde bis Stufe `stufe // 4 + {0, 1}` (Bastion keine), Akademie zur Hälfte mit Bibliothek
- Artefakte nach Wert, Relikte erst ab Stufe 10, ab Stufe 8 zu 15 % zuerst 2–4 Teile eines Satzes
- Kriegsmaschinen je Stück mit 0,2 + 0,03 × Stufe

`Armeewuerfel(helden=True)`: 80 % der Kämpfe mit Helden auf beiden Seiten, davon 30 % gleich starke Paare (gleiche
Stufe, Gilde, Artefaktbudget und Maschinen); 20 % ohne Helden. Ohne `helden` würfelt der Armeewürfel wie vorher.

Die Wahrscheinlichkeiten oben sind **Annahmen**: Gold, Stadtausbau und Artefaktfunde auf der Karte sind im
Kampfport nicht abgebildet.

## Prüfungen

- `werkzeuge/kampf_fingerabdruck.py`: 704 Kämpfe ohne Helden und 64 Kämpfe mit Helden nach dem alten Schlüssel,
  Champion gegen `wert`. Verglichen werden Zug für Zug, ein Hash aller Beobachtungen und das Ende: vor und nach der
  Änderung **768 von 768 gleich**.
- `tests/test_kampfserver_held.py` (neu: Aufstieg, Gilde, Artefakte mit Satz, Fehler, Kämpfe mit gewürfelten Helden)
  und `tests/test_heldenwuerfel.py`: grün.
- Alle 117 Helden aus `heroes.json` lassen sich mit Stufe 20, Aufstieg und Gilde 5 bauen. Ein Kampf mit Helden dauert
  im Mittel 0,17 s (Regel gegen Regel).

## Basismessung

`werkzeuge/helden_basismessung.py`: 256 gewürfelte Armeepaare mit Helden (Keim 20261221), je 2 Seeds und beide
Seiten = 1024 Kämpfe. Dieselben 1024 Kämpfe noch einmal ohne Helden. Das Netz ist der heutige Champion
(`kern/data/kampfnetz.json`).

| Gegner | mit Helden | ohne Helden (dieselben Armeen) | mit − ohne, gepaart | gleich starke Paare | ungleiche Paare |
|---|---|---|---|---|---|
| `wert` | 50,4 % (Elo +3 [−10 … +15]) | 58,2 % (Elo +58 [+42 … +73]) | −7,8 ± 1,9 Punkte | 49,3 % (296 Kämpfe) | 50,8 % (728 Kämpfe) |
| `gierig` | 59,3 % (Elo +65 [+52 … +79]) | 68,0 % (Elo +131 [+113 … +149]) | −8,7 ± 1,8 Punkte | 64,2 % (296 Kämpfe) | 57,3 % (728 Kämpfe) |

**Lesart.** Mit Helden ist der Vorsprung des Champions gegen `wert` weg: von +58 auf +3 Elo. Gegen `gierig` halbiert
er sich. Das Netz hat nie mit Helden gelernt und sieht in Fassung 2 weder Zauber noch Artefakte noch Heldenwerte. Die
Regel `wert` dagegen rechnet mit den Heldenwerten. Genau diese Lücke sollen Stufe 2 (Beobachtung Fassung 3) und das
Training mit Helden schließen.
