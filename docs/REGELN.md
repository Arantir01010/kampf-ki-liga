# Regeln der Liga

## Wann ein Netz Champion wird

Ein Netz wird neuer Champion, wenn es alle drei Prüfungen besteht. Gemessen wird immer mit dem Code aus `main`.

Seit Saison 2 (siehe „Saisons“) misst die Liga auf **zwei verdeckten Mengen**: der Menge **ohne Helden** (160 Paare,
genau wie in Saison 1) und der **Heldenmenge** (160 Paare, jedes mit einem gewürfelten Helden auf beiden Seiten). Je
Paar 2 Startwerte, beide Seiten: 640 Kämpfe je Menge, 1280 je Lauf.

1. **Haupttest.** Herausforderer gegen Champion auf beiden Mengen. Die Einheit der Statistik ist die Doppelpartie
   (dasselbe Paar, derselbe Startwert, beide Seiten), damit der Vorteil einer Seite nicht als Zufall zählt. Sieg 1,
   Unentschieden 0,5, Niederlage 0. Aus der Punktquote wird die Elo-Differenz mit 95-%-Bereich berechnet.
   **Bestanden, wenn die Untergrenze über beide Mengen zusammen über 0 liegt und keine Menge allein gesichert
   schlechter ist** (die Obergrenze ihres eigenen 95-%-Bereichs liegt über 0).
2. **Bestätigungslauf.** Dasselbe mit frischen Armeepaaren und Startwerten beider Mengen. Die Schätzung (beide Mengen)
   muss über 0 liegen, beide Läufe zusammen müssen die 95-%-Regel ebenfalls erfüllen, und über beide Läufe zusammen
   darf keine Menge gesichert schlechter sein. Das fängt Zufallstreffer ab: Bei vielen Einreichungen würde sonst etwa
   jede 40. gleich starke zufällig durchkommen.
3. **Gegenprobe.** Herausforderer und Champion spielen gegen die geschriebene Kampf-KI (`wert`), auf 48 Paaren je
   Menge. Der Herausforderer darf dort **auf jeder Menge** höchstens 3 Prozentpunkte schlechter sein. So gewinnt kein
   Netz, das nur die Schwächen des Champions ausnutzt und sonst schlechter spielt.

Warum so: Beide Mengen zählen gleich viel (gleich viele Paare), ein Netz muss also insgesamt sicher besser sein. Ein
Netz, das mit Helden viel gewinnt und ohne Helden sicher verliert (oder umgekehrt), wird nicht Champion – auch dann
nicht, wenn die Summe reicht.

Netze, die nicht Champion werden, kommen trotzdem in die Sammlung, mit ihrer Elo und ihrem Rezept.

## Elo in der Rangliste

Das Startnetz hat 1000. Ein gemessenes Netz bekommt die Elo des Champions, gegen den es gemessen wurde, plus seine
Differenz aus dem Haupttest (seit Saison 2: über beide Mengen zusammen). Je Mitwirkendem zählt in der Rangliste das
beste Netz der jüngsten Saison, in der er gemessen wurde. Die Rangliste nennt die Saison jedes Ergebnisses.

## Verdeckte Armeen

Die Armeepaare und Startwerte entstehen aus einem Geheimnis (`LIGA_GEHEIM`), das nur als GitHub-Secret existiert.
So kann niemand gezielt auf die Prüfung trainieren. Lokal nimmt `liga.py` einen öffentlichen Startwert; das ist nur
ein Vortest. Die Armeen werden genauso gewürfelt wie im Training (`training/kampfenv/armeen.py`).

Die Heldenmenge nimmt denselben Armeewürfel mit Heldenwürfel (`Armeewuerfel(helden=True, helden_anteil=1.0,
helden_gleich=0.3)`, `HELDEN_WUERFEL` in `liga/liga.py`): benannter Held, Stufe 1 bis 20 mit Aufstieg, Magiergilde,
Artefakte und Kriegsmaschinen, etwa ein Drittel der Paare gleich stark. Ihre Paare und Startwerte kommen aus demselben
Geheimnis, aber mit eigenem Zusatz im Keim (`<lauf>:helden:armeen`, `<lauf>:helden:seeds`). Die Menge ohne Helden
bleibt dadurch Paar für Paar dieselbe wie in Saison 1 (geprüft in `training/tests/test_liga_helden.py`).

## Was eine Einreichung erfüllen muss

Geprüft von `liga/einreichung_pruefen.py`:

- Ordner `einreichungen/<github-name>/<netzname>/`, Autor im Steckbrief gleich dem Ordner und dem Absender.
- Nur `kampfnetz.json`, `steckbrief.json`, `rezept.md` (und später `ergebnis.json` von der Liga).
- `kampfnetz.json`: gültiges JSON, höchstens 5 MB, Fassung 1 oder 2, Aktionen in der Fassung des Kerns, Beobachtung
  Fassung 2 oder 3 (Fassung 3 nur als Stapelnetz), höchstens 150 000 Gewichte, keine NaN, Rechnung liefert 196
  endliche Werte.
- `rezept.md` mit mindestens 200 Zeichen, `lizenz_zugestimmt: true` im Steckbrief.
- Keine Beinahe-Kopie: weniger als 1 % Abstand zu einem bekannten Netz wird abgelehnt.

## Schutz gegen Tricks

| Gefahr | Schutz |
|---|---|
| Netzdatei mit Schadcode | Netze sind reines JSON mit Zahlen, sie werden nie als Code geladen. |
| Geschönte eigene Messung | Es zählt nur die Liga auf GitHub. |
| Training auf die Prüfung | Verdeckte Armeen und Startwerte aus einem Geheimnis. |
| Champion leicht verändert neu einreichen | Muss den Champion sicher schlagen; Beinahe-Kopien werden abgelehnt; der Ausgangspunkt gehört ins Rezept. |
| Fremdes Netz als eigenes | Der Git-Verlauf zeigt, wer zuerst eingereicht hat. Verstöße führen zur Sperre. |
| Die Messung verstopfen | Ein offener Pull Request je Person; die Liga startet erst mit dem Label eines Betreuers. |
| Code in der Prüfkette unterschieben | Die Liga nimmt aus dem Pull Request nur den Einreichungsordner, den Code immer aus `main`. Änderungen am Code sind eigene Pull Requests mit Durchsicht. |

## Wenn sich der Kern ändert

Eine Änderung an Regeln oder Werten in `kern/` ändert die Spielstärke aller Netze. Solche Pull Requests brauchen die
Zustimmung eines Betreuers. Ändert sich die Beobachtung oder die Nummerierung der Aktionen, steigt ihre Fassung, und
alte Netze passen nicht mehr; dann beginnt eine neue Saison mit eigenem Startnetz.

## Saisons

Eine neue Saison beginnt, wenn sich die Messung so ändert, dass Elo-Werte davor und danach nicht mehr dasselbe messen
(neue Fassung der Beobachtung oder Aktionen, andere Prüfmengen). Ergebnisse alter Saisons bleiben in der Rangliste,
mit ihrer Saison.

| Saison | seit | Prüfmengen | Startnetz / Bezug |
|---|---|---|---|
| 1 | 18.12.2026 | 160 Paare ohne Helden | Startnetz (Elo 1000) |
| 2 | Helden-Stufe 3 (Dezember 2026) | 160 Paare ohne Helden (unverändert) + 160 Heldenpaare | amtierender Champion mit seiner Elo |

**Wechsel zu Saison 2.** Grund: Seit Helden-Stufe 1 und 2 kämpfen im Spiel volle Helden mit Zaubern, Artefakten und
Maschinen, und Netze können sie sehen (Beobachtung Fassung 3). Eine Liga nur ohne Helden würde genau das nicht
messen. Die Beobachtung Fassung 2 und die Aktionen bleiben, der Champion spielt unverändert weiter. Darum braucht
Saison 2 kein neues Startnetz: Bezug ist der amtierende Champion mit seiner Elo. Netze in Fassung 2 und Fassung 3
treten gegeneinander an; jedes Netz liest die Beobachtung in seiner eigenen Fassung. Bis zum Wechsel war in Saison 1
kein Netz außer dem Startnetz gemessen. Die Liga schreibt `"saison": 2` in jedes `ergebnis.json`; ein Ergebnis ohne
das Feld gehört zu Saison 1. Gezählt wird nur mit beiden Mengen: `liga.py --helden-paare 0` ist ein Vortest und
verweigert `--schreiben`.
