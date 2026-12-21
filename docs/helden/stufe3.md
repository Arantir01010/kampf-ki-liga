# Helden, Stufe 3: Liga mit Helden und Trainingsplan in Fassung 3

Stand 21.12.2026. Stufe 1 brachte volle Helden in den Kern, Stufe 2 die Beobachtung Fassung 3. In Stufe 3 misst die
Liga auch Kämpfe mit Helden, und es gibt einen Trainingsplan für ein Netz in Fassung 3. Die Liga bleibt reiner Kampf.

## Was neu ist

- **Zweite verdeckte Prüfmenge in `liga/liga.py`.** Zur alten Menge ohne Helden kommt die Heldenmenge.
  - Würfel: `Armeewuerfel(helden=True, helden_anteil=1.0, helden_gleich=0.3)` (`HELDEN_WUERFEL`). Das ist derselbe
    Würfel wie im Training, aber jedes Paar trägt auf beiden Seiten einen Helden. Etwa ein Drittel der Paare ist
    gleich stark (gleiche Stufe, gleiche Gilde, gleiches Artefaktbudget).
  - Warum alle Paare mit Helden: Kämpfe ohne Helden misst schon die alte Menge. Mit dem Trainingsanteil von 80 % wären
    20 % der Heldenmenge nur eine kleinere Kopie der alten Menge, und die Rechenzeit ginge daran verloren.
  - Keim: dasselbe Geheimnis `LIGA_GEHEIM`, aber mit eigenem Zusatz (`<lauf>:helden:armeen`, `<lauf>:helden:seeds`).
    Auch die Namen sind eigen (`haupt held 001`), damit keine Doppelpartie mit einer der alten Menge zusammenfällt.
  - Die alte Menge ist bitgleich wie vorher: gleicher Keim, gleicher Würfel, gleiche Namen.
  - Vorgaben: je 160 Paare pro Menge und Lauf, 48 Paare je Menge für die Gegenprobe. Einstellbar mit
    `--helden-paare` und `--helden-gegenprobe`. `--helden-paare 0` ist nur ein Vortest und verweigert `--schreiben`.
- **Gesamturteil** (docs/REGELN.md):
  - Haupttest und Bestätigung urteilen über beide Mengen zusammen (95-%-Regel wie bisher).
  - Dazu darf keine Menge allein gesichert schlechter sein: die Obergrenze ihres 95-%-Bereichs muss über 0 liegen.
    Beim Bestätigungslauf gilt das über beide Läufe zusammen.
  - Die Gegenprobe gegen `wert` gilt je Menge: höchstens 3 Prozentpunkte schlechter als der Champion.
  - Die Elo der Rangliste ist die Differenz aus dem Haupttest über beide Mengen.
- **Ergebnis und Rangliste:** `ergebnis.json` hat `saison`, `mengen` (je Prüfung beide Mengen einzeln), die
  Gegenprobe je Menge und die Einstellungen der Heldenmenge. Der Markdown-Kommentar zeigt jede Prüfung zusammen und je
  Menge. `RANGLISTE.md` hat die Spalte Saison. Je Autor zählt das beste Netz der jüngsten Saison.

## Saisonwechsel

Die Änderung der Prüfmengen ist der Wechsel zu **Saison 2** (docs/REGELN.md, Abschnitt „Saisons“):

- Beobachtung Fassung 2 und Aktionen bleiben, der Champion spielt unverändert weiter.
- Darum gibt es kein neues Startnetz. Bezug ist der amtierende Champion mit seiner Elo (zurzeit das Startnetz, 1000).
- In Saison 1 war außer dem Startnetz kein Netz gemessen.
- Netze in Fassung 2 und 3 treten gegeneinander an. Jedes liest in seiner eigenen Fassung (Stufe 2).

## Plan `training/plaene/helden_f3.json`

- Grundlage ist `l290_a`: Stapelnetz, Sammeln, Vortraining, PPO mit 8 Mio. Schritten, Expertenschleife mit 4 Runden.
  Latte, Abnahme und Schranken sind dieselben wie im Standard.
- `"beobachtung": 3`: `ablauf.beobachtung_setzen` setzt `KAMPF_BEOBACHTUNG=3` für alle Stufen und Unterprozesse.
- `"armeen": {"helden": true, "helden_anteil": 0.8, "helden_gleich": 0.3}`: `lernen_ppo.wuerfel_bauen` gibt das Feld
  an `Armeewuerfel` weiter. JSON `true` wird dort zu `Heldenwuerfel()`.
  - Ohne Köder und ohne den Probenausschluss aus L-290: `koeder_messen.py` fehlt im Repo.
- Einzige Abweichung bei den Schranken: `abnahme.gewichte` bis 149 999. Das Netz des Ports hat in Fassung 3
  122 328 Gewichte. Export und Liga erlauben für Fassung 3 bis 150 000.
- Prüfsumme `e64cff44336a`, festgeschrieben in `tests/test_ablauf.py` (`F3PLAENE`).
- **Achtung:** Gegenprobe, Nachahmer, PPO-Verlauf und Abnahme messen auf den festen Prüfarmeen und `rueckhalt_gross`,
  also ohne Helden. Die Stärke mit Helden misst erst die Liga (Heldenmenge).

Start eines echten Laufs (nicht in dieser Stufe):
`uv run ablauf.py alles --name helden_f3_1 --plan helden_f3`

## Messungen und Prüfungen dieser Stufe

- `training/tests/test_liga_helden.py` (10 Tests):
  - Die alte Menge ist bitgleich: Prüfsummen von Paaren und Startwerten für `haupt`, `bestaetigung` und `gegenprobe`,
    gerechnet vor dem Umbau (Stand 4467961), dazu der Nachbau der Rechnung aus Saison 1.
  - Die Heldenmenge trägt in jedem Paar beide Helden, ist wiederholbar und hängt an Geheimnis und Lauf.
  - Das Urteil wird mit erfundenen Kämpfen geprüft: klar besser, gesichert schlechter auf einer Menge, Gegenprobe je
    Menge, ohne Heldenmenge wie in Saison 1. Dazu die Rangliste mit Saisons.
  - Ein echter kurzer Liga-Lauf auf beiden Mengen mit Godot: 2 + 2 Paare, 1 Startwert, rund 9 s.
- `training/tests/test_ablauf.py`: Plan festgeschrieben und wie der Standard. `armeen.helden` ergibt einen
  `Heldenwuerfel` (rund 80 % der Paare mit Helden), `beobachtung_setzen` stellt Fassung 3 ein.
- Trockenlauf von `helden_f3` [Messung 21.12.2026]. Der Plan wurde geladen (Prüfsumme e64cff44336a) und auf
  Probegröße verkleinert: Mengen und Schranken aus `probe.json`, 2000 Züge, 2 Epochen, ohne Experte. Danach liefen
  die ersten Stufen über `ablauf.eine_stufe` mit `KAMPF_BEOBACHTUNG=3`:
  - Gegenprobe bestanden: Lehrer 47,9 % auf 48 Kämpfen, 0 ungültig.
  - Sammeln bestanden: 2000 Züge aus 159 Kämpfen mit dem Heldenwürfel, 0 Hänger. Die Lehrerdaten haben die Breite
    993 (Fassung 3).
  - Vortraining bestanden: StapelNetz in Fassung 3, Beobachtung 993, 122 328 Gewichte im Politikteil. Der Nachahmer
    erreichte 25 % auf 48 Kämpfen; nach 2 Epochen sagt die Zahl nichts aus.
  - Die Stufe umgebung wurde von Hand als bestanden eingetragen. Die Kampfserver-Probe fiel nur am Durchsatz, mit 70
    statt 100 Schritten/s, in Fassung 2 genauso wie in Fassung 3, weil andere Läufe gleichzeitig rechneten.
  - Gefunden und behoben: `lernen_ppo.vortraining` ließ nur 100 000 Gewichte zu, auch in Fassung 3. Jetzt gilt dort
    wie im Export die Grenze 150 000 für Fassung 3.
