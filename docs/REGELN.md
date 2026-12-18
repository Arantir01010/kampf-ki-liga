# Regeln der Liga

## Wann ein Netz Champion wird

Ein Netz wird neuer Champion, wenn es alle drei Prüfungen besteht. Gemessen wird immer mit dem Code aus `main`.

1. **Haupttest.** Herausforderer gegen Champion auf 160 verdeckten Armeepaaren, jedes Paar mit 2 Startwerten und auf
   beiden Seiten (640 Kämpfe). Die Einheit der Statistik ist die Doppelpartie (dasselbe Paar, derselbe Startwert,
   beide Seiten), damit der Vorteil einer Seite nicht als Zufall zählt. Sieg 1, Unentschieden 0,5, Niederlage 0.
   Aus der Punktquote wird die Elo-Differenz mit 95-%-Bereich berechnet. **Bestanden, wenn die Untergrenze über 0
   liegt.**
2. **Bestätigungslauf.** Dasselbe mit frischen Armeepaaren und Startwerten. Die Schätzung muss über 0 liegen und beide
   Läufe zusammen müssen die 95-%-Regel ebenfalls erfüllen. Das fängt Zufallstreffer ab: Bei vielen Einreichungen
   würde sonst etwa jede 40. gleich starke zufällig durchkommen.
3. **Gegenprobe.** Herausforderer und Champion spielen gegen die geschriebene Kampf-KI (`wert`). Der Herausforderer
   darf dort höchstens 3 Prozentpunkte schlechter sein. So gewinnt kein Netz, das nur die Schwächen des Champions
   ausnutzt und sonst schlechter spielt.

Netze, die nicht Champion werden, kommen trotzdem in die Sammlung, mit ihrer Elo und ihrem Rezept.

## Elo in der Rangliste

Das Startnetz hat 1000. Ein gemessenes Netz bekommt die Elo des Champions, gegen den es gemessen wurde, plus seine
Differenz aus dem Haupttest. Je Mitwirkendem zählt in der Rangliste das beste Netz.

## Verdeckte Armeen

Die Armeepaare und Startwerte entstehen aus einem Geheimnis (`LIGA_GEHEIM`), das nur als GitHub-Secret existiert.
So kann niemand gezielt auf die Prüfung trainieren. Lokal nimmt `liga.py` einen öffentlichen Startwert; das ist nur
ein Vortest. Die Armeen werden genauso gewürfelt wie im Training (`training/kampfenv/armeen.py`).

## Was eine Einreichung erfüllen muss

Geprüft von `liga/einreichung_pruefen.py`:

- Ordner `einreichungen/<github-name>/<netzname>/`, Autor im Steckbrief gleich dem Ordner und dem Absender.
- Nur `kampfnetz.json`, `steckbrief.json`, `rezept.md` (und später `ergebnis.json` von der Liga).
- `kampfnetz.json`: gültiges JSON, höchstens 5 MB, Fassung 1 oder 2, Beobachtung und Aktionen in der Fassung des
  Kerns, höchstens 150 000 Gewichte, keine NaN, Rechnung liefert 196 endliche Werte.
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
