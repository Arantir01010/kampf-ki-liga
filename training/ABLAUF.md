# ABLAUF – einen Lernlauf fahren, ohne ihn zu entwerfen

> **Hinweis für Mitwirkende:** Dieses Laufbuch stammt aus dem Projekt, in dem die Kampf-KI entstanden ist, und ist
> für KI-Sitzungen geschrieben. Die Abschnitte zu Aufgabengraph (`plan.py`) und Modellwahl gelten hier nicht. Der
> Ablauf der Stufen, die Schranken und die Befehle gelten unverändert. Der kurze Einstieg steht in `docs/MITMACHEN.md`.


Dieses Laufbuch gehört zu `ablauf.py` (L-110). Es ist für die Sitzung geschrieben, die einen Lernlauf des
Kampfagenten **fährt** – nicht für die, die ihn entwirft. Wer sich daran hält, liefert ein Ergebnis, dem man trauen
kann, auch wenn er von Verstärkungslernen wenig versteht: die Güte steckt in den Schranken, nicht im Ermessen.

**Die Regel über allem:** Du entscheidest nichts, was eine Schranke entscheidet. Fällt eine Schranke, ist das ein
**Befund** – du meldest ihn (Abschnitt 5), du räumst ihn nicht aus dem Weg.

## 1. Wer was tun darf

| Tätigkeit | `staerke` | Wer |
|---|---|---|
| Einen Lauf nach Plan fahren, Bericht versionieren (dieses Laufbuch) | mittel | Sonnet |
| Den Stand eines Laufs nachsehen, einen abgebrochenen PPO-Lauf fortsetzen | leicht | Haiku oder Sonnet |
| Plan, Schranken, Seeds, Belohnung, Netz, Beobachtung ändern; Selbstspiel entwerfen | stark | Opus oder Fable |
| Einen Hänger im Regelkern beheben (`rules/kampf.gd`) | stark | Opus oder Fable |

## 2. Bevor du anfängst

1. Aufgabe im Graphen starten (`plan.py starten <ID> --wer "<Modell>"`) – ohne Aufgabe kein Lauf.
2. Im Ordner `training` arbeiten. Jeder Befehl beginnt mit `uv run` (eigene Umgebung, Python 3.14, CPU-Torch).
3. Einen **neuen** Laufnamen wählen (`lauf2`, `lauf3`, …): `ls laeufe/` zeigt die vergebenen. Nie in einen fremden
   Laufordner schreiben, nie einen löschen.
4. Trockenlauf – zeigt in zwei Minuten, dass Werkzeug und Umgebung gesund sind:

```bash
uv run ablauf.py alles --name probe --plan probe
```

Erwartet: sechsmal `STUFE …: BESTANDEN`. Wenn nicht: **nicht weitermachen**, Abschnitt 5, Zeile „Trockenlauf“.

## 3. Der Lauf

Die kurzen Stufen zuerst, im Vordergrund (zusammen etwa zwölf Minuten):

```bash
uv run ablauf.py umgebung    --name lauf2
uv run ablauf.py gegenprobe  --name lauf2
uv run ablauf.py sammeln     --name lauf2
uv run ablauf.py vortraining --name lauf2
```

Dann die lange Stufe **losgelöst** – sie dauert rund zwei Stunden. Ein Vordergrundaufruf überlebt das nicht, und auch
ein Hintergrundprozess des Werkzeugs endet mit der Sitzung (so starb `lauf1` am 21.09.2026 bei 1,9 Mio. Schritten).
Der Befehl kehrt sofort zurück; das Protokoll steht in `laeufe/lauf2/ppo.log`:

```bash
uv run ablauf.py ppo --name lauf2 --losgeloest
```

Du kannst die Sitzung danach beenden und später wiederkommen – das ist der billigste Weg, zwei Stunden zu warten.

Nachsehen – so oft du willst, es liest nur:

```bash
uv run ablauf.py stand --name lauf2
```

- `→ läuft`: warten. **Nie** ein zweites Mal starten (das Werkzeug weigert sich, solange der Puls frisch ist).
- `→ STEHT`: der Prozess ist weg (Rechner neu gestartet, von Hand beendet). Denselben Befehl mit `--losgeloest` noch
  einmal geben – er setzt bei `letzter.zip` fort, es geht höchstens eine Viertelmillion Schritte verloren.
- `→ fertig`: `uv run ablauf.py ppo --name lauf2` **ohne** `--losgeloest` im Vordergrund; er rechnet nicht mehr, er
  urteilt nur und schreibt die Schlusszeile.

Hat der Plan ein Feld `experte` (Expertenschleife, L-230), kommt nach `ppo` noch diese Stufe. Sie läuft ebenfalls
stundenlang und wird deshalb losgelöst gestartet. Nachsehen und Fortsetzen gehen wie bei `ppo`:

```bash
uv run ablauf.py experte --name lauf2 --losgeloest
```

In allen anderen Plänen entfällt sie (`STUFE experte: ENTFÄLLT`).

Zum Schluss die Abnahme (etwa fünf Minuten):

```bash
uv run ablauf.py abnahme --name lauf2
```

Sie misst `bestes.zip` auf Seeds und Armeen, die das Training nie sah, ordnet nach fester Regel ein, schreibt
`berichte/lauf2.md` und ersetzt `kern/data/kampfnetz.json` **nur**, wenn das neue Netz auf der großen Rückhaltmenge
besser ist als das vorhandene. Beides entscheidet das Werkzeug – du überträgst keine Zahl von Hand.

## 4. Was die Einordnung bedeutet

| `freigabe` | Bedeutung | Was du tust |
|---|---|---|
| `erreicht` | Training **und** große Rückhaltmenge (`rueckhalt_gross`, 1 024 Kämpfe) ≥ 60 % gegen `wert`; der alte Rückhalt (8 Paare) steht nachrichtlich daneben | Bericht und Netz versionieren, Aufgabe abschließen. |
| `besser_als_lehrer` | beide über 50 % plus zwei Standardabweichungen ihrer Kämpfezahl (Training 54,4 %, große Rückhaltmenge 53,1 %), aber unter 60 % | Bericht (und Netz, falls ersetzt) versionieren, Aufgabe abschließen, Folgeaufgabe `stark` nennen. |
| `unter_der_latte` | nicht gesichert besser als der Lehrer | Dasselbe. Ein ehrliches „hat nicht gereicht“ ist ein gültiges Ergebnis – **kein** Grund, am Plan zu drehen. |

Die Latte von 60 % zu erreichen ist ein Forschungsziel; es steht in einer eigenen Aufgabe mit `staerke: stark`. Deine
Aufgabe ist erfüllt, wenn alle Stufen bestanden sind und der Bericht versioniert ist – gleich, wie die Einordnung lautet.

## 5. Wenn eine Schranke fällt

Genau **eine** der folgenden Reaktionen, dann Schluss. Eine zweite Idee hast du nicht – du legst eine Aufgabe an.

| Stufe | Erlaubte Reaktion (einmal) | Bleibt es dabei |
|---|---|---|
| Trockenlauf, `umgebung` | `uv run pruefen.py`; `uv sync`; Godot 4.7 gefunden (KAMPFKERN_GODOT oder werkzeuge/godot/)? Dann noch einmal. | Aufgabe `stark` anlegen: Ausgabe der fehlgeschlagenen Stufe wörtlich hinein. |
| `gegenprobe` | keine. Die Messung stimmt nicht – dann stimmt **keine** spätere Zahl. | Aufgabe `stark`. Sehr wahrscheinlich hat jemand `Rules_KI_Kampf`, `ki_aktionen.gd` oder `ki_beobachtung.gd` geändert: `git log -5` dieser Dateien in die Aufgabe. |
| `sammeln` | `uv run ablauf.py sammeln --name <lauf> --neu` | Aufgabe `stark`. Bei `haenger_je_million`: Abschnitt 7. |
| `vortraining` | keine | Aufgabe `stark` mit den Epochenzeilen. **Nicht** Epochen, Netz oder Lernrate ändern. |
| `ppo` – `schritte_anteil` | denselben `ppo`-Befehl noch einmal (setzt fort) | Aufgabe `stark` mit den letzten 40 Zeilen der Ausgabe. |
| `ppo` – `haenger_je_million` | keine | Abschnitt 7. |
| `ppo` – `abbrueche_anteil` | keine | Aufgabe `stark`: die Politik verschleppt Kämpfe (Belohnung oder Reißleine – Entwurfsfrage). |
| `experte` – `runden_anteil` | denselben `experte`-Befehl noch einmal (setzt bei der ersten fehlenden Runde fort) | Aufgabe `stark` mit den letzten 40 Zeilen von `experte.log`. |
| `experte` – sonst | keine | Aufgabe `stark`: die Suche liefert zu wenige oder nur gleiche Züge (Entwurfsfrage). |
| `abnahme` – `plan_unveraendert` | keine. Jemand hat den Plan zwischen den Stufen geändert. | Neuer Lauf mit neuem Namen von vorn; in die Umsetzung schreiben, was war. |
| `abnahme` – sonst | keine | Aufgabe `stark` mit der Ausgabe. |

Die Aufgabe legst du so an (`--bereich ki`, Kennung vergibt das Werkzeug):

```bash
python 06_plan/werkzeug/plan.py neu --bereich ki --staerke stark --titel "Lernlauf <lauf>: Schranke <name> gefallen (<wert> statt <grenze>)" --pruefung "Ursache benannt und belegt; der Lauf besteht die Stufe mit unverändertem Plan oder der Plan ist mit Begründung und neuer Prüfsumme geändert." --warum "<die Schlusszeile der Stufe, wörtlich>"
```

## 6. Was du nie änderst

- `plaene/*.json` – Einstellungen, Schranken, Latte. (Die Prüfsumme steht in `tests/test_ablauf.py`; pytest schlägt an.)
- `bewerten.py` und `kampfenv/bewertung.py` – Seeds ab 1001, beide Seiten, die Mengen `training`, `rueckhalt` und
  `rueckhalt_gross` (`data/pruefarmeen.json`, `data/pruefarmeen_gross.json` aus `rueckhalt_bauen.py`, L-210).
- `kern/data/pruefarmeen.json` und alles unter `kern/rules/` – der Gegner ist der Maßstab.
- `berichte/*.md` und `data/kampfnetz.json` von Hand. Sie entstehen nur durch `ablauf.py abnahme`.
- Den Rückhalt als Wegweiser: kein Lauf wird wiederholt, „weil der Rückhalt schlecht war“. Wer so lange würfelt, bis
  der Rückhalt stimmt, hat ihn zur Trainingsmenge gemacht.

Das alles darf eine Aufgabe mit `staerke: stark` – mit Begründung in ihrer Umsetzung.

## 7. Hänger

Antwortet ein Kampfserver 30 s lang nicht, schreibt die Umgebung eine **Fallakte** nach `laeufe/haenger/`, startet einen
neuen Server und der Lauf rechnet weiter. Einzelne Hänger sind deshalb kein Grund zum Abbruch – aber jeder ist ein
Fehler im Regelkern, der auch das Spiel einfrieren würde. Nach dem Lauf, für jede neue Akte:

```bash
uv run haenger_suchen.py --fall laeufe/haenger/<akte>.json
```

- `Hänger bestätigt`: Aufgabe anlegen (`--bereich kampf --staerke stark`), Titel „Regelkern hängt: <Armee A> gegen
  <Armee B>, Seed <seed>“, in `--warum` den Inhalt der Akte (Armeen, Seed, Lernseite, Zugfolge). Die Akte nach
  `training/berichte/haenger/` kopieren und mit versionieren – sie ist die Wiederholung des Fehlers. **Nicht** selbst in
  `rules/kampf.gd` reparieren.
- `Der Fall lief durch`: der Rechner war überlastet. In der Umsetzung vermerken, Akte löschen.

## 8. Abschließen

1. Regeltestlauf (CLAUDE.md, „Die Abnahme“) – die Ergebniszeile wörtlich berichten.
2. In `## Umsetzung` der Aufgabe: Laufname, die sechs Schlusszeilen, die Einordnung, Zahl der Hänger, was auffiel.
   Zahlen **aus `berichte/<lauf>.md` kopieren**, nicht aus dem Gedächtnis (INV-3).
3. `plan.py erledigt`, dann gezielt committen – nur diese Pfade, nie `git add -A`:
   `training/berichte/<lauf>.md`, `kern/data/kampfnetz.json` (nur wenn die Abnahme „ersetzt“ meldete), die
   Aufgabendatei, gegebenenfalls `training/berichte/haenger/*.json`. `laeufe/` bleibt unversioniert (INV-9).

## 9. Welches Modell wofür [Annahme, Stand 21.09.2026]

Ein Lernlauf besteht zu neun Zehnteln aus Warten. Teuer wird er nur, wenn ein starkes Modell wartet oder ein schwaches
rät. Deshalb: **Sonnet auf mittlerer Denkstufe** fährt den Lauf nach diesem Buch; lange Stufen laufen im Hintergrund, die
Sitzung endet und kommt wieder, statt zu pollen. **Haiku** genügt für `stand` und das Fortsetzen. **Opus oder Fable auf
hoher Stufe** nur für das, was Abschnitt 1 `stark` nennt – kurz, gezielt, mit der fertigen Fallakte oder Schlusszeile in
der Hand. Niedrige Denkstufe lohnt nicht: sie spart wenig und überspringt genau die Prüfschritte, von denen dieses
Buch lebt.
