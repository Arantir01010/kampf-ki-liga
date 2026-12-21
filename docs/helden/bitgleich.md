# Bitgleichheit über Rechner prüfen

Die Zentrale (`zentrale/`) verteilt Such- und Messpakete auf mehrere Arbeitsrechner und rechnet einen Teil der Pakete
doppelt (`doppel_anteil`). Das ist nur sinnvoll, wenn jeder Rechner dieselben Kämpfe **Bit für Bit** gleich rechnet:
der Regelkern in Godot (float32-Rechnung, Würfel, Wegsuche – auch die kompilierte `h5kern`-Erweiterung, wenn sie da ist)
und die NumPy-Rechnung des Netzes (Argmax, Wahrscheinlichkeiten der Suche). Unterschiede können von der CPU (Befehlssatz,
FMA), vom Betriebssystem, von der Godot-Fassung oder von NumPy/BLAS kommen.

## Werkzeug

`werkzeuge/bitgleich.py` rechnet eine feste kleine Menge (ein Kampfserver zur Zeit, auf dem Hauptrechner rund 30 Sekunden):

| Teil | Inhalt |
|---|---|
| A | 24 Kämpfe ohne Helden (`rueckhalt_gross`), Champion `kern/data/kampfnetz.json` gegen `wert`, Beobachtung float32 (Fassung 2) |
| B | 12 Kämpfe mit Helden (`Armeewuerfel(helden=True)`: Fertigkeiten, Zauber, Artefakte, Maschinen), Fassung 3, Züge des Lehrers `wert` |
| C | ein kleines Suchpaket (`zentrale/suche.py`, k=2, m=2) – frische Würfel, NumPy, Suchzüge |

Festgehalten werden je Kampf ein sha256 aller Beobachtungen, die Züge und das Ende (Sieger, Aktionen, Restwerte als
Hex-Gleitkomma), für C die Hashes der Ergebnis-Arrays. Die **Prüfsumme** ist der sha256 über diese Einzelwerte (ohne
Rechnerangaben und Zeiten). Die Datei enthält dazu CPU, System, Python-, NumPy- und Godot-Fassung und den Git-Stand.

## Probelauf für einen neuen Arbeitsrechner (vor der Teilnahme)

1. Einrichten wie in `zentrale/README.md` („Arbeiter auf einem anderen Rechner einrichten“), **derselbe Git-Stand**
   wie die Zentrale (Kern und Netz gehören zur Prüfsumme) und Godot 4.7.2.
2. Im Repo:

       $env:PYTHONUTF8 = "1"
       $env:KAMPFKERN_GODOT = "C:\…\Godot_v4.7.2-stable_win64_console.exe"
       python werkzeuge\bitgleich.py --aus bitgleich_<rechner>.json --vergleich docs\helden\bitgleich_referenz.json

3. `GLEICH` (Rückgabe 0): der Rechner darf mitrechnen. `UNGLEICH` (Rückgabe 1): nicht teilnehmen lassen; die Ausgabe
   nennt die abweichenden Kämpfe bzw. Arrays – beide Dateien an den Hauptstrang geben (Teil A/B anders: Godot/Kern,
   nur Teil C anders: NumPy/BLAS). Rückgabe 2: die Referenz gehört zu einer anderen Fassung des Prüflaufs.

Die Referenz `docs/helden/bitgleich_referenz.json` stammt vom Hauptrechner (i7-1065G7). Ändert sich der Kern, das Champion-Netz oder die
Beobachtung, ändert sich auch die Prüfsumme: dann auf einem Referenzrechner neu erzeugen und mit dem Stand einchecken.
Zwei Rechner lassen sich auch direkt vergleichen (`--vergleich` mit der Datei des anderen).

## Ergebnis auf dem Hauptrechner

Siehe `docs/helden/zustand.md` (Abschnitt Bitgleichheit) – Prüfsumme, Dauer, CPU.
