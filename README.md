# Kampf-KI-Liga

Gemeinsam eine Kampf-KI für ein rundenbasiertes Fantasy-Strategiespiel trainieren. Jeder trainiert auf seinem eigenen
Rechner, wie er will, und reicht sein bestes Netz ein. Eine automatische Liga misst es gegen den aktuellen Champion.
Wer ihn statistisch sicher schlägt, wird neuer Champion, und alle gemessenen Netze landen mit ihrem Rezept in der
Sammlung.

Du brauchst dafür **kein Spiel**: Der Kampfkern, die Wertetabelle und das Training liegen vollständig in diesem Repo.

- Aktueller Stand: [RANGLISTE.md](RANGLISTE.md)
- Einstieg in 15 Minuten: [docs/MITMACHEN.md](docs/MITMACHEN.md)
- Aufnahmeregel und Schutz gegen Tricks: [docs/REGELN.md](docs/REGELN.md)

## Worum es geht

Gekämpft wird auf einem Feld aus 12 × 10 Feldern mit bis zu sieben Stapeln je Seite, wie in den klassischen
Fantasy-Rundenstrategiespielen: Initiative-Leiste, Schützen, Flieger, Vergeltung, Moral, Glück, Fähigkeiten und
Kreaturzauber. Die KI sieht je Zug 383 Zahlen (Werte und Lage jedes Stapels) und wählt eine von 196 Aktionen
(verteidigen, warten, schießen, angreifen, ziehen, zaubern). Das Netz ist klein (unter 150 000 Gewichte), damit es im
Spiel in wenigen Millisekunden rechnet.

| Ordner | Inhalt |
|---|---|
| `kern/` | Der Regelkern als kopfloses Godot-4.7-Projekt mit dem Kampfserver (TCP, JSON-Zeilen) und der Wertetabelle `kern/data/`. Der aktuelle Champion ist `kern/data/kampfnetz.json`. |
| `training/` | Python: Gymnasium-Umgebung, MaskablePPO mit Stapelnetz, Expertenschleife, gestufter Ablauf mit Schranken, Messung. |
| `liga/` | Prüfung von Einreichungen und die Liga (Elo mit 95-%-Bereich). |
| `einreichungen/` | Die Sammlung: je Netz ein Ordner mit `kampfnetz.json`, `steckbrief.json`, `rezept.md` und nach der Messung `ergebnis.json`. |
| `netze/` | Steckbrief des Champions und das Startnetz. |
| `werkzeuge/` | Die Skripte, mit denen Wertetabelle und Kern aus dem Spielprojekt erzeugt wurden (zur Nachvollziehbarkeit). |

## So läuft es ab

1. Repo forken, Godot 4.7 und `uv` installieren, `uv sync` im Ordner `training/`.
2. Trainieren, wie du willst: eigene Belohnung, eigene Gegner, eigene Architektur, eigene Laufzeit.
3. Mit `python liga/liga.py <dein Ordner>` lokal gegen den Champion vortesten.
4. Pull Request mit deinem Ordner unter `einreichungen/<dein-github-name>/<netzname>/`.
5. Die Prüfung läuft automatisch. Ein Betreuer setzt das Label `liga-test`, dann misst die Liga auf verdeckten
   Armeepaaren und schreibt das Ergebnis in den Pull Request.
6. Nach dem Merge wird gemessen und eingetragen. Gewinnt dein Netz, wird es Champion und das Spiel nutzt es.

Du kannst beliebig oft neu einreichen. In der Rangliste zählt dein bestes Ergebnis.

## Lizenz

- Code (Kern, Training, Liga, Werkzeuge): [GNU GPL v3](LICENSE). Wer eine veränderte Fassung veröffentlicht, muss
  sie ebenfalls unter der GPL offenlegen.
- Netze und Rezepte unter `einreichungen/`, `netze/` und `kern/data/kampfnetz.json`:
  [CC BY-SA 4.0](LICENSE-NETZE). Namensnennung der Autoren, Weiterentwicklungen unter derselben Lizenz.
- Mit einer Einreichung bestätigst du, dass du das Netz selbst trainiert hast oder seinen Ausgangspunkt nennst und
  dass es unter CC BY-SA 4.0 steht (Feld `lizenz_zugestimmt` im Steckbrief).

## Rechtlicher Hinweis

Dies ist ein Fanprojekt ohne Verbindung zu Ubisoft oder anderen Rechteinhabern. Die Kampfregeln sind nachgebaut nach
*Heroes of Might and Magic V* (eine Marke von Ubisoft Entertainment). Das Repo enthält keine Spieldateien, keine
Grafik, keinen Ton und keine Texte aus dem Spiel. Die Wertetabelle enthält nur Zahlen und interne Kennungen
(Angriff, Verteidigung, Schaden, Leben, Tempo, Initiative, Fähigkeiten als Kennzeichen), wie sie auch in Fan-Wikis
stehen. Rechteinhaber, die etwas entfernt haben möchten, melden sich bitte über ein Issue.
