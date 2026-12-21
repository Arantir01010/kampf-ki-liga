# Helden, Stufe 2: Beobachtung Fassung 3

Stand 21.12.2026. In Stufe 1 kamen volle Helden in die Kämpfe. Das Netz sah sie aber nur mittelbar über die Werte
der Stapel. Fassung 3 der Beobachtung zeigt dem Netz den Helden selbst: Werte, Zauberbuch, Mana, Effekte auf den
Stapeln und Kriegsmaschinen. Es sind nur Zahlen und Kennungen, keine Strategie.

Die Aktionen bleiben bei Fassung 2 (196 Nummern). Fassung 2 der Beobachtung bleibt die Vorgabe des Kerns. Der Champion
und alle Netze der laufenden Saison lesen und spielen unverändert. Geprüft mit `werkzeuge/kampf_fingerabdruck.py`:
768 von 768 Kämpfen sind Zug für Zug gleich wie vor Stufe 1.

## Aufbau (993 Zahlen)

| Teil | Fassung 2 | Fassung 3 |
|---|---|---|
| je Stapelplatz (7 eigen + 7 Feind) | 27 Merkmale | dieselben 27, dazu 26 neue = 53 |
| global | 5 | dieselben 5, dazu je Seite 123 = 251 |
| Länge | 383 | 2·7·53 + 251 = 993 |

Die Namen aller Zahlen nennt der Server in `info` (`merkmale`, `global`). Sie stehen in `kern/rules/ki_beobachtung.gd`
(`MERKMAL_NAMEN_F3`, `global_namen(3)`).

**Neu je Stapel (26):**
- Summen der Effekte nach Wert, zum Beispiel Angriff, Verteidigung, Initiative, Tempo, Schaden und Glück. Sie kommen
  aus `Rules_Effects.mod` und werden je Wert geteilt.
- Ob der Stapel geblendet ist.
- Zahl der guten und der schlechten Effekte.
- Längste Restdauer (unbegrenzt zählt als 1).
- Der Kreaturenbonus des eigenen Helden für genau diese Kreatur (Spezialisierung).

**Neu je Seite (123), erst die eigene, dann die feindliche:**
- Held vorhanden, Stufe/20.
- 44 Zahlen aus dem wirksamen Helden (`hero_effective`): Grundwerte, Glück und Moral, Zauberkraft und Wissen,
  Manafaktor, Schadens-, Heil- und Beschwörungsfaktoren, Maschinenwerte und mehr.
- Meisterschaft je Schule (Zerstörung, Licht, Dunkel, Beschwörung)/3.
- Mana-Anteil, Mana (logarithmisch), Zeit bis zum nächsten Heldenzug, Zahl der Zauber.
- Das Zauberbuch als 60 Felder: ein Feld je Zauber aus `data/spells.json`, sortiert nach Kennung.
- Je Kriegsmaschine (Balliste, Erste-Hilfe-Zelt, Munitionswagen): vorhanden, Trefferpunkte, Zeit bis zum Zug.

Ohne Helden sind alle Heldenfelder 0. Ausnahme ist die Zeit bis zum Zug: sie steht dann auf 1, also „nie“.

## Wer wählt die Fassung

- **Kern:** `{"befehl": "info", "beobachtung": 3}` stellt die Verbindung auf Fassung 3 um. Ein unbekannter Wert ergibt
  einen Fehler, ohne Wert bleibt es bei Fassung 2. `Rules_KI_Netz` liest `beobachtung_fassung` aus dem Netzdokument
  und rechnet jedes Netz in seiner eigenen Fassung. Ein Gegner `netz:<datei>` mit Fassung 3 spielt also auch gegen
  einen Lernenden mit Fassung 2.
- **Python:**
  - `Kampfserver(beobachtung=3)` und `KampfEnv(beobachtung=3)` wählen die Fassung. Ohne Angabe liest `KampfEnv` die
    Umgebungsvariable `KAMPF_BEOBACHTUNG`.
  - `ablauf.py` setzt diese Variable aus dem Plan-Feld `"beobachtung": 3` für alle Umgebungen und Prozesse eines Laufs.
  - `StapelNetz(fassung=3)` baut die Breiten. `StapelPolitik` erkennt die Fassung an der Länge der Beobachtung.
- **Rechnen ohne PyTorch:** `netzrechnung.vorwaerts_stapel` und `zentrale/netz.Netz` lesen die Aufteilung aus den
  Breiten des Dokuments (Eingang des Kodierers, Eingang der Lage minus 4·h). So rechnen sie Fassung 2 und Fassung 3
  ohne Schalter.
- **Export und Liga:**
  - `export_kampfnetz.py` schreibt `beobachtung_fassung` aus dem Netz.
  - `einreichung_pruefen.py` nimmt Fassung 2 und Fassung 3 an. Die Breiten müssen zur Fassung passen, und Fassung 3
    gibt es nur als Stapelnetz.
  - `liga.py`, `zentrale/suche.py` und `bewerten.py` spielen in der Fassung des Netzes.

## Größe

Das Netz des Ports (h 64, c 112) hat in Fassung 3 **122 328 Gewichte**, in Fassung 2 91 448. Damit liegt es unter
der Grenze der Liga von 150 000. Die Grenze im Export liegt für Fassung 3 bei 150 000, für Fassung 2 weiter bei
100 000 (L-080).

## Gleichheit Python und Godot

`training/tests/test_fassung3.py` läuft auch im CI und braucht kein PyTorch:

- `info` in beiden Fassungen. Namen und Längen stimmen, ein falscher Wert ergibt einen Fehler.
- Dieselben Kämpfe auf zwei Servern, einer in Fassung 2 und einer in Fassung 3:
  - Der Fassung-2-Teil jedes Platzes und der globale Teil sind Zahl für Zahl gleich.
  - Mit Helden ist der Heldenteil besetzt, ohne Helden ist er leer.
  - Alle Werte sind endlich und liegen in [−2, 2].
- Rechnungsvergleich in Fassung 2 und Fassung 3:
  - Ein Stapelnetz mit festen Zufallsgewichten wird im Kern als Prüfnetz geladen (`reset` mit
    `"pruef_netz": <datei>`). Der Kern rechnet es bei jedem Zug der Lernseite auf derselben Lage mit.
  - Die Werte gleichen NumPy (`vorwaerts_stapel`) und `zentrale/netz.Netz` auf weniger als 10⁻⁵, und die gewählte
    Nummer ist dieselbe.
  - Das läuft über vier Kämpfe mit gewürfelten Helden.
- Das volle Netz in Fassung 3 liegt unter 150 000 Gewichten und besteht die Einreichungsprüfung. Der Champion in
  Fassung 2 besteht sie weiterhin. Falsche Breiten werden abgelehnt.

## Prüfungen dieser Stufe

- pytest: 89 Tests bestanden. Ohne `tests/test_armeen_held.py`: dessen Import scheitert schon vorher, weil
  `koeder_messen.py` fehlt.
- Godot-Import: ohne Skriptfehler.
- Fingerabdruck: 768 Kämpfe, alle gleich (704 ohne Helden, 64 mit dem alten Heldenschlüssel).

## Was nicht in dieser Stufe ist

- Kein F3-Netz trainiert. Den Plan dafür bringt Stufe 3 (`training/plaene/helden_f3.json`).
- Vortraining und Expertenschleife lesen die Fassung über `KAMPF_BEOBACHTUNG` mit. Ein Lauf mit Fassung 3 muss beim
  Start dieselbe Fassung haben wie das Netz, das er fortsetzt.
