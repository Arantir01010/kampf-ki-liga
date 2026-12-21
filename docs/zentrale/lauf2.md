# Lauf 2: erster Aufschlag verteiltes Training (20./21.12.2026)

Prototyp von `zentrale/` auf einem einzelnen Laptop (i7-1065G7, 4 Kerne / 8 Threads, 16 GB, GTX 1660 Ti Max-Q).
Ziel war zu zeigen, dass die Expertenschleife in kleine Pakete zerlegt und von einfachen Arbeitern gerechnet werden
kann – als Grundlage dafür, dass später auch alte Rechner mitrechnen. **Ergebnis vorweg: Die Technik trägt, ein besseres
Netz als der Champion ist nicht herausgekommen.** Kein Netz dieses Laufs wird eingereicht.

Rohdaten der Vorliga je Runde: [`lauf2_vorliga.csv`](lauf2_vorliga.csv).

## Aufbau

- Auftragsdienst (HTTP + SQLite) mit Paketen `suchen` (5 Kämpfe, bei Linie B 2) und `messen` (Vorliga), Frist und
  Neuvergabe; 7 Arbeiterprozesse ohne PyTorch (Netz in NumPy), Lerner auf der Grafikkarte (CUDA, je Runde 7–20 s).
- Start 20.12. 16:31, Abschluss 21.12. 06:43–06:53; 3535 Pakete, rund 18,4 Mio. Simulationsschritte, kein Absturz.
- Durchsatz: etwa 330 Suchkämpfe je Stunde (k=3, m=4, Suche an der Hälfte der Entscheidungen). Über 95 % der Zeit
  steckt in der Kampfsimulation auf dem Prozessor; die Grafikkarte bringt hier wenig.
- Drei Linien teilen sich die Arbeiter:

| Linie | Suche | Kämpfe je Runde | Lernziel |
|---|---|---|---|
| A Standard | k=3, m=4 | 200 | Marge Siegquote 0,5, Restwert 0,15 |
| B stärkere Suche | k=4, m=8 | 75 | Marge 0,25, Restwert 0,1 |
| C heuristisch geführt | k=3, m=4, plus der Zug von `wert` immer unter den Kandidaten | 200 | wie A |

- Je Runde frisch gewürfelte Armeen (Armeewürfel ohne feste Trainingspaare). Lerner je Runde **vom Champion aus** auf
  allen Suchzügen der Linie (Lernrate 3e-5, 4 Epochen, KL-Gewicht 1,0 zum Champion).
- Vorliga je Runde: 256 zurückgehaltene, gewürfelte Paare × 2 Seeds × beide Seiten = 1024 Kämpfe gegen den Champion
  und 1024 gegen `wert`. Behalten, wenn mehr Punkte gegen den Champion als das bisher beste Netz der Linie und gegen
  `wert` höchstens 3 Punkte schlechter als der Champion. Der Champion schlägt `wert` auf dieser Menge zu 58,5 %.

## Vorliga je Runde (Punkte gegen den Champion, ± Standardfehler der Doppelpartien)

| Runde | A | B | C |
|---|---|---|---|
| 1 | 50,1 ± 0,6 ✓ | 49,2 ± 0,6 | 50,3 ± 0,5 ✓ |
| 2 | 50,6 ± 0,7 ✓ | 49,6 ± 0,6 | 51,0 ± 0,6 ✓ |
| 3 | 51,7 ± 0,7 ✓ | 50,0 ± 0,6 | 50,9 ± 0,7 |
| 4 | 51,8 ± 0,7 ✓ | 50,4 ± 0,7 ✓ | **52,0 ± 0,7** ✓ |
| 5 | 50,9 ± 0,7 | 50,7 ± 0,7 ✓ | 51,3 ± 0,8 |
| 6 | 51,3 ± 0,7 | 50,9 ± 0,8 ✓ | 51,4 ± 0,7 |
| 7 | 50,9 ± 0,7 | 50,7 ± 0,8 | 51,4 ± 0,7 |
| 8 | 50,8 ± 0,7 | 50,8 ± 0,8 | 51,5 ± 0,7 |
| 9 | 51,6 ± 0,7 | 50,4 ± 0,8 | 51,7 ± 0,7 |
| 10 | 50,7 ± 0,7 | **51,0 ± 0,7** ✓ | 51,6 ± 0,8 |
| 11 | **51,9 ± 0,7** ✓ | – | – |

✓ = behalten. Gegen `wert` lagen A und C in der Vorliga meist 0,5 bis 1,3 Punkte (gepaart) über dem Champion, B um 0.

## Abschlussmessung (rueckhalt_gross: 128 Paare × 4 Seeds ab 1001 × beide Seiten = 1024 Kämpfe je Zeile)

| Netz | gegen `wert` | gepaart zum Champion | gegen `gierig` | gepaart zum Champion |
|---|---|---|---|---|
| Champion | 59,3 % | – | 68,7 % | – |
| A, Runde 11 | 59,0 % | −0,3 ± 0,7 | 70,2 % | **+1,6 ± 0,5** |
| B, Runde 10 | 58,2 % | −1,1 ± 0,8 | 69,4 % | +0,8 ± 0,6 |
| C, Runde 4 | 58,8 % | −0,5 ± 0,6 | 68,9 % | +0,3 ± 0,5 |

## Liga-Vortest (lokal, öffentlicher Startwert, zählt nicht)

`liga/einreichung_pruefen.py` lehnt beide Kandidaten als **Beinahe-Kopie** des Champions ab (Gewichte weniger als 1 %
entfernt). Die Liga-Messung allein (Haupttest: 160 Paare × 2 Seeds × beide Seiten = 640 Kämpfe):

| Netz | Punkte gegen den Champion | Elo (95-%-Bereich) | Entscheidung |
|---|---|---|---|
| A, Runde 11 | 50,2 % | +1 [−10 … +13] | kein Champion |
| C, Runde 4 | 49,2 % | −5 [−18 … +7] | kein Champion |

## Doppelprüfung

Gleiches Paket mit gleichem Netz liefert bitgleiche Suchzüge (alle Zufallszahlen hängen nur am Paket). 43 Pakete wurden
doppelt gerechnet, auf verschiedenen Arbeitern: **43 von 43 bitgleich**. Ergebnisse fremder Rechner lassen sich damit
stichprobenweise nachrechnen, ohne alles doppelt zu rechnen.

## Heuristik (Linie C)

Der Zug von `wert` kam 2990 Mal unter die Kandidaten, ohne unter den drei wahrscheinlichsten Zügen des Netzes zu sein;
1695 Mal gewann er die Suche gegen den Zug des Netzes. Die Regel liefert der Suche also viele bessere Züge. Ein stärkeres
Netz ist daraus in diesem Lauf nicht geworden – vermutlich wegen der engen Bindung an den Champion (siehe Befunde).

## Befunde

1. **Auswahlfehler.** Das beste Netz je Linie wurde nach derselben Vorliga-Menge ausgesucht, Runde für Runde. Der
   Sieger aus 10–11 Versuchen sieht dort zu gut aus: +13 Elo in der Vorliga, +1 bzw. −5 Elo im Liga-Vortest auf frischen
   Armeen. Das Rauschen einer Runde (±0,7 Punkte) ist so groß wie der ganze Fortschritt.
2. **Zu enge Bindung an den Champion.** Jede Runde lernte neu vom Champion aus, mit kleiner Lernrate und KL-Gewicht
   1,0. Die Netze änderten nur 1–2 % ihrer Züge („wie vorher“ 97–98 %) und blieben unter 1 % Gewichtsabstand – die Liga
   wertet das als Beinahe-Kopie.
3. **1,5 Stunden Leerlauf am Ende.** Eine Linie begann keine Runde mehr, die vor dem Abschluss nicht fertig würde
   (Runden dauerten 74–82 min); der Abschluss begann deshalb schon 06:43 statt 07:31.
4. **Fristen.** Ein Suchpaket der Linie B (2 lange Kämpfe mit k=4, m=8) brauchte über eine Stunde und wurde nach der
   festen Frist von 60 min ein zweites Mal vergeben – bis zu eine Stunde Rechenzeit doppelt.
5. **Priorität der Doppelprüfung.** Doppelt zu rechnende Pakete standen anfangs mit niedrigerer Priorität in der
   Schlange und wären vor dem Abschluss nie gerechnet worden; um 00:40 behoben (Dienst neu gestartet, Zustand blieb).
6. **Spalte „Ziele anders“.** Der Bericht las die Kennzahl des Lerners aus der letzten Zeile des gemeinsamen
   Protokolls; lernte dazwischen eine andere Linie, stand dort deren Zahl. Die Spalte in der CSV ist deshalb nicht
   verlässlich (die Netze selbst sind davon nicht betroffen).
7. **Umgebung.** Durchsatz des Kampfservers auf diesem Laptop 95 Schritte/s (Schranke der Probe: 100);
   `training/koeder_messen.py` fehlt im Repo (`tests/test_armeen_held.py` lässt sich nicht laden).

## Was der nächste Lauf ändert

- Fortlaufend vom letzten Stand der Linie lernen, KL-Bindung lockerer und einstellbar, Abstand zum Champion je Runde
  protokolliert.
- Auswahl auf einer frischen Menge je Runde, dann Bestätigung auf einer zweiten Menge; behalten nur, wenn die
  Untergrenze des 95-%-Bereichs gegen das bisher beste Netz über 0 liegt.
- Letzte Runde an die Restzeit anpassen statt Leerlauf; Frist je Paket aus der gemessenen Dauer der Linie.
- Mehr Suchkämpfe je Runde – das ist der Zweck der verteilten Arbeiter auf mehreren Rechnern.
