# Kern: die Kampfregeln als kopfloses Godot-Projekt

Der Kern ist der Regelteil eines Godot-4.7-Spiels, ohne Szene, Grafik und Ton. Er rechnet Kämpfe genau so, wie das
Spiel sie rechnet; das Spiel lädt das trainierte Netz `data/kampfnetz.json` und rechnet es mit `rules/ki_netz.gd`.

| Pfad | Inhalt |
|---|---|
| `rules/` | Die Regeln (Kampf, Schaden, Initiative, Fähigkeiten, Zauber, Helden, Kampf-KI `ki_kampf.gd`, Beobachtung `ki_beobachtung.gd`, Aktionen `ki_aktionen.gd`, Netzrechnung `ki_netz.gd`). |
| `lernen/kampfserver.gd` | Der Kampfserver für das Training (Protokoll unten). |
| `scripts/game_data.gd` | Lädt die Wertetabelle (Autoload `GameData`). |
| `data/` | Wertetabelle (`creatures.json`, `skills.json`, `spells.json`, `heroes.json`, `towns.json`, `angriffsmuster.json`), Prüfarmeen und der Champion `kampfnetz.json`. |

Einmal einlesen, dann starten:

```bash
<godot> --headless --path kern --import
<godot> --headless --path kern --script res://lernen/kampfserver.gd -- port=47811
```

Ein Kampf mit 4 gegen 4 Stapeln dauert im Kern rund 40 ms auf einem Kern. Die Wertetabelle enthält nur Zahlen und
Kennungen; Beschreibungen und Anzeigenamen wurden mit `werkzeuge/wertetabelle_entschlacken.py` entfernt, lange
Meldungstexte im Regelcode mit `werkzeuge/texte_kuerzen.py`. Die Kampfergebnisse sind davor und danach Kampf für Kampf
gleich (geprüft mit 704 Kämpfen auf festen Startwerten).

## Die Schnittstelle Kern ↔ Python (L-020)

Der Kern läuft in Godot, die Lernverfahren in Python. Dazwischen der **Kampfserver**
(`lernen/kampfserver.gd`): ein kopfloser Godot-Prozess, der über TCP Kämpfe des Regelkerns spielt.
Er rechnet keine Regel – aufgebaut wird mit `Rules_KI_Schnellkampf.stellen`, gespielt mit `Rules_Kampf.ausspielen`;
neu ist nur der Entscheider: Für die Lernseiten schickt er je Zug die Beobachtung und die erlaubten Nummern an den
Client und wartet blockierend auf die Antwort, die andere Seite spielt eine benannte Regel (`wert`, `gierig`, …).
Helden und Kriegsmaschinen handeln wie im Schnellkampf von selbst.

```bash
<godot> --headless --path . --script res://lernen/kampfserver.gd -- port=47811
cd training && python kampfserver_probe.py --kaempfe 200          # startet den Server selbst, misst und prüft
```

Protokoll: je Nachricht eine JSON-Zeile (UTF-8, `\n`), ein Client je Verbindung, beliebig viele Kämpfe.

```
→ {"befehl": "info"}                                                    (Protokoll 2: auch {"befehl": "info", "format": "f32"})
← {"art": "info", "protokoll": 2, "format": "liste", "beobachtung_fassung": 2, "aktionen_fassung": 2, "laenge": 383, "aktionen": 196, "merkmale": […], "global": […]}
→ {"befehl": "reset", "armee_a": [{"key": "Haven/Archer", "count": 20}, …], "armee_b": […], "seed": 7,
   "lernseiten": [0], "gegner": "wert", "max_aktionen": 600}             (auch held_a, held_b, max_stufe)
   L-270: "held_neu_a"/"held_neu_b": {"name": "Ossir"} oder {"klasse": "Knight"}, "stufe", "kriegsmaschinen" –
   den Helden baut der Server (Rules_Kartenheld); "koeder": [0] – Köder-Aufstellung K-954, nur mit Held der Seite
   Helden-Stufe 1: dazu "aufstieg", "gilde", "bibliothek", "zauber", "artefakte", "fertigkeiten", "talente"
   (docs/helden/stufe1.md); {"befehl": "held", "spec": {…}, "saat": n} baut nur den Helden und zeigt ihn
← {"art": "zug", "seite": 0, "stapel": "A1", "b": [383 Zahlen], "erlaubt": [0, 1, 9, 23, …], "r": 0.0}
→ {"befehl": "step", "aktion": 9}
…
← {"art": "ende", "sieger": 0, "aktionen": 41, "abgebrochen": false, "r": {"0": 1.37}, "summe": {…}, "wert": {…},
   "ungueltig": 0, "entscheidungen": 17}
→ {"befehl": "schluss"}
```

- **Beobachtung** (`rules/ki_beobachtung.gd`, Fassung 2 seit L-240, 383 Zahlen; Fassung 1: 369): 7 Plätze der eigenen Seite, dann 7 der
  Gegenseite – „eigen“ ist die Seite am Zug, die x-Achse ist für die rechte Seite gespiegelt, damit ein Netz beide
  Seiten spielt. Platz k ist der Stapel A<k>/V<k> und bleibt es den ganzen Kampf; Phantome und Gerufene nehmen den
  ersten freien Platz, Kriegsmaschinen stehen nicht im Vektor. Je Platz 27 Merkmale (vorhanden, ist der Handelnde,
  Anzahl/Trefferpunkte/Power logarithmisch, Stufe, Angriff, Verteidigung, Schaden, Tempo, Initiative, Schütze,
  schussbereit, Flieger, groß, Feld, Abstand, Vergeltung offen, verteidigt, gewartet, im Nahkampf erreichbar,
  beschießbar, seit Fassung 2 die Zeit bis zum nächsten Zug auf der Zugleiste in Zügen einer Initiative-10-Kreatur,
  bei 2 gekappt), dazu 5 globale Zahlen. Skalierungen [Annahme]; jede Änderung hebt `FASSUNG`, und jedes gelernte
  Netz einer anderen Fassung lehnt der Port ab (`Rules_KI_Netz`).
- **Aktionen** (`rules/ki_aktionen.gd`, Fassung 2 (I-520), 196 Nummern): 0 verteidigen · 1 warten · 2–8 Schuss auf
  Gegnerplatz 0–6 · 9–15 Nahkampf gegen Gegnerplatz 0–6, vom Angriffsfeld, das der Kern nennt · 16–135 annähern auf
  Feld y · 12 + x (gespiegelt). Die **Maske** kommt aus `lage.schuss`, `lage.ziele`, `lage.felder` – nie aus einer
  Kopie der Regeln; eine ungültige Nummer wird zu „verteidigen“ und gezählt. `wahl_zu_nummer` übersetzt die Wahl der
  geschriebenen KI in eine Nummer – so lässt sie sich als Lehrer aufzeichnen (Verhaltensklonen vor dem Selbstspiel).
- **Belohnung** `r` [Annahme, in L-040 zu justieren]: nullsummig in Armeewert aus Sicht der Seite am Zug –
  (vernichteter Restwert des Gegners − verlorener eigener) seit der letzten eigenen Entscheidung, geteilt durch den
  halben Anfangswert beider Armeen; am Ende +1 für den Sieg, −1 für die Niederlage. Die MMAI-Formel der Recherche
  (`Σ Sᵢ · (5 · Dᵢ − Vᵢ · ΔQᵢ)`) ist dieselbe Idee mit anderem Gewicht.
- **Selbstspiel:** `"lernseiten": [0, 1]` – beide Seiten ziehen über dieselbe Leitung, `seite` sagt, wer dran ist.

**Kreaturzauber (Fassung 2, I-520, 24.09.2026):** Nummern 136–195 – Zauber k (0–3, die Reihenfolge der `KnownSpells`
der Kreatur, `lage.kreaturzauber`) · 15 + Ziel (0 ohne Ziel, 1–7 Gegnerplatz, 8–14 eigener Platz); die gültigen Ziele
nennt der Kern je Zauber in `lage.kreaturzauber[k].ziele` (Seite nach `Rules_Magic.valid_target`, keine Immunen), das
Feld ist das des Ziels. Grund und Messung [Messung 24.09.2026, `bewerten.py --politik lehrer`, Seeds ab 1001, beide
Seiten, Durchgriff = der Server spielt die Wahl der Regel statt der Nummer, `--durchgriff`]:

| Lehrer `wert` über Nummern … | Menge | Kämpfe | Siegquote | Angreifer / Verteidiger | Durchgriffe |
|---|---|---|---|---|---|
| Fassung 1 (Stand L-210) | rueckhalt_gross | 1024 | **43,2 %** | 41,8 / 44,5 % | – |
| Fassung 1, Durchgriff nur `faehigkeit` | rueckhalt_gross | 1024 | 43,1 % | 42,4 / 43,8 % | 3176 |
| Fassung 1, Durchgriff nur `kreaturzauber` | rueckhalt_gross | 1024 | **49,6 %** | 45,9 / 53,3 % | 1260 |
| Fassung 1, Durchgriff nur `gating` | rueckhalt_gross | 1024 | 43,2 % | 41,8 / 44,5 % | 0 |
| Fassung 1, Durchgriff alle vier Arten | rueckhalt_gross | 1024 | 49,3 % | 46,9 / 51,8 % | 4147 |
| Fassung 1, Durchgriff alle vier Arten | training | 528 | 50,0 % | 30,3 / 69,7 % | 577 |
| **Fassung 2** (Kreaturzauber nummeriert) | rueckhalt_gross | 1024 | **48,9 %** | 45,7 / 52,1 % | – |
| **Fassung 2** | training | 528 | **48,1 %** | 28,4 / 67,8 % | – |
| Zufall unter der Maske, Fassung 2 | rueckhalt_gross | 1024 | 7,5 % | 6,2 / 8,8 % | – |

Die ganze Lücke der Fassung 1 waren die Kreaturzauber (Kleriker, Erzmagier, Demilich, Grubenteufel, Matriarchin …):
mit ihnen über Nummern liegt der Lehrer wieder bei 50 %. Die aktivierten Handlungen kosten trotz vieler Durchgriffe
nichts Messbares, die Herbeirufung kommt ohne Helden nicht vor.

**Lücken der Fassung 2** (bewusst, gemessen ohne Verlust oder ohne Vorkommen): aktivierte Handlungen der Kreaturen
(`lage.handlungen` – die geschriebene KI nutzt sie, das Netz noch nicht; der Kampfserver fragt die Regel dann ohne sie
noch einmal), das Aufbrechen von Bauwerken und die Herbeirufung, der Zug des Helden (Zauber und Heldenangriff spielt
weiter `Rules_KI_Kampf.held_wahl`), Belagerungen (14 × 14 Felder), die Wahl des Angriffsfelds. **Ein Netz der Fassung 1
(`data/kampfnetz.json` aus `lauf1`) lehnt `rules/ki_netz.gd` seit Fassung 2 ab** – die Regel „gelernt“ spielt wie `wert`,
bis ein Lauf nach ABLAUF.md ein Netz der Fassung 2 liefert (Folgeaufgabe); `bewerten.py` und `ablauf.py abnahme`
weisen alte Netze mit klarer Meldung ab und ersetzen einen Bestand aus einer anderen Fassung ohne Vergleich.

**Gemessen** `[Messung 21.09.2026, kampfserver_probe.py, ein Serverprozess, Python-Client mit Zufallszügen unter
der Maske, 24 Trainingspaare der Prüfarmeen]`:

| Lauf | Schritte/s | Kämpfe/s | Bemerkung |
|---|---|---|---|
| Seite 0 zufällig gegen `wert`, 200 Kämpfe | 355 | 19,1 | 3 714 Schritte; der Zufall gewinnt 1,5 % – die geschriebene KI ist kein Strohmann |
| beide Seiten zufällig, 200 Kämpfe | 942 | 2,0 | 94 974 Schritte; 69 Kämpfe laufen in die Reißleine von 600 Zügen – für L-040 `max_aktionen` senken |
| zum Vergleich: der Kern ohne Leitung (`probe_ki_suche.gd`) | – | rund 32 | ein Kampf rund 31 ms |

Die Leitung kostet also rund eine Millisekunde je Schritt (JSON, TCP, Python). **Protokoll 2 (L-150):** Wer im `info`
`"format": "f32"` verlangt, bekommt die Beobachtung als `"b64"` – 383 float32 (Fassung 2), little-endian, Base64 –, ungerundet wie
im Port und ohne Zahlenliste im JSON; ohne Angabe bleibt es bei `"b"` (so lesen `kampfserver_probe.py`, `demos.py` und
`haenger_suchen.py` weiter). `KampfEnv` verlangt das Format. Der Server wartet seit L-150 **im Betriebssystem** auf die
nächste Nachricht (`StreamPeerTCP.get_data(1)` blockiert mit `poll`): Bis dahin wartete er aktiv, weil ein Schlaf auf
Windows mindestens eine Millisekunde kostet (227 statt gut 1000 Schritte/s) – dafür hielt jeder wartende Server einen
Kern voll beschäftigt, und mehr Umgebungen als Kerne machten den Lauf langsamer. Der Lehrer nennt seit L-150 auch bei
Kreaturzaubern, Bauwerken und Gating eine Nummer (vorher −1: gefragt wurde nur bei `faehigkeit` noch einmal).
Sieben Gegenproben laufen bei jeder Messung mit: kein
Zug-Austausch ohne Lernseite, gleicher Seed und gleiche Züge ergeben denselben Kampf, ungültige Nummern werden
gezählt, keine ungültige Aktion unter der Maske, Vektorlänge wie in der Info, Belohnungen summieren sich beim
Client wie im Server, Durchsatz über 100 Schritte/s.

Nicht verhandelbar: Der Server ruft den Kern, er rechnet keine Regel (INV-2, KOL-001, KOL-004); der Regeltestlauf
bleibt kopflos und ohne Netz (INV-10, `tests/regeln/test_kampfserver.gd` prüft Vektor, Maske und den Einbaupunkt
direkt); `Rules_KI_Schnellkampf.kampf` liefert bei gleichem Seed weiter dasselbe – auch dann, wenn die Züge über
Nummern eingespeist werden. Neue `class_name`-Klassen brauchen einmal `--headless --import` (Stolperstein 6.4).

