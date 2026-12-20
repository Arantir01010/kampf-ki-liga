# zentrale/ – verteiltes Training (Prototyp)

Erster Aufschlag dafür, dass auch alte Rechner zum Training beitragen können. Ein **Auftragsdienst** zerlegt die
Expertenschleife in kleine Pakete, **Arbeiter** rechnen sie und melden das Ergebnis zurück, ein **Lerner** lernt nach
jeder Runde nach und gibt das neue Netz frei. Der Prototyp läuft auf einem Rechner (Dienst auf `127.0.0.1`); das
Protokoll ist so gebaut, dass später Arbeiter im Netz dazukommen.

| Datei | Inhalt |
|---|---|
| `dienst.py` | Auftragsdienst (HTTP, nur Standardbibliothek) und Steuerung der Runden; Zustand in SQLite, fortsetzbar |
| `arbeiter.py` | Arbeiter: holt Pakete, rechnet, meldet zurück. **Braucht kein PyTorch und keine Grafikkarte** |
| `suche.py` | Die Arbeit eines Pakets: `suchen` (Suchzüge wie `training/expertenschleife.py`) und `messen` (Vorliga) |
| `netz.py` | Rechnung des Kampfnetzes aus `kampfnetz.json` mit NumPy (gleich der Referenz bis 1e-13, 0,15 ms je Lage) |
| `lerner.py` | Nachlernen auf den Suchzügen direkt auf dem Stapelnetz des Dokuments; nimmt die NVIDIA-Karte, wenn da |
| `start.ps1` | Startet Dienst und Arbeiter, ergänzt Fehlendes; eine Windows-Aufgabe ruft es alle 5 min (Wächter) |

## Pakete

- **suchen**: 2–5 Kämpfe auf frisch gewürfelten Armeen. An der Hälfte der Entscheidungen werden die k
  wahrscheinlichsten Züge des Netzes je m-mal mit frischen Würfeln bis zum Kampfende ausgespielt. Ergebnis: Lage,
  Maske, Zug des Netzes, Kandidaten, Siegquote und Restwert je Kandidat (npz, wenige 100 KB).
- **messen**: das Netz spielt feste Paare mit festen Seeds auf beiden Seiten gegen einen Gegner (`wert`, `gierig` oder
  ein anderes Netz, das der Arbeiter über `/netz/<hash>` holt).

Jedes Paket hat eine Frist; ein ausgefallener Arbeiter kostet nur sein Paket, das neu vergeben wird.

**Doppelprüfung:** Alle Zufallszahlen eines Pakets hängen nur am Paket (Kampf-Seeds, Würfel-Keim). Dasselbe Paket mit
demselben Netz liefert auf jedem Rechner bitgleiche Suchzüge (geprüft: 2 Läufe nacheinander, 6 Prozesse parallel, 4
Arbeiter über Kreuz). Ein kleiner Anteil der Pakete (`doppel_anteil`) wird doppelt vergeben und verglichen – so lässt
sich später fremden Rechnern trauen, ohne alles doppelt zu rechnen.

## Runden je Linie

1. Suchpakete auf frisch gewürfelten Armeen (Keim aus Lauf, Linie, Runde – keine festen Trainingspaare).
2. Lerner-Schritt vom Champion aus auf allen Suchzügen der Linie (hartes Ziel mit Marge, KL zum Champion).
3. Vorliga: das neue Netz gegen den Champion und gegen `wert` auf zurückgehaltenen, gewürfelten Armeen. Es wird das
   beste der Linie, wenn es gegen den Champion mehr Punkte holt als das bisherige beste und gegen `wert` höchstens 3
   Punkte schlechter ist als der Champion. Die nächste Runde sucht mit dem besten Netz der Linie.

Mehrere **Linien** teilen sich die Arbeiter, z. B. A = Standardsuche, B = stärkere Suche (größeres k, m),
C = heuristisch geführt (`"heuristik": "wert"`: der Zug der Regel-KI kommt immer unter die Kandidaten; die Suche
entscheidet weiter nur nach ausgespielten Kämpfen).

Zur festen Endzeit: offene Pakete verwerfen, Champion und bestes Netz jeder Linie auf `rueckhalt_gross` (Seeds ab 1001)
gegen `wert` und `gierig` messen, Bericht, ZIP, Nachlauf (z. B. Energieeinstellungen zurück). Eine Linie beginnt keine
Runde mehr, die vor dem Abschluss nicht fertig würde.

## Benutzen

```powershell
# Lauf anlegen: Ordner mit lauf.json (Vorlage: siehe unten), dann
powershell -ExecutionPolicy Bypass -File zentrale\start.ps1 -Lauf C:\kampf-ki-lauf2\lauf2 -Arbeiter 7
# Stand ansehen
Invoke-RestMethod http://127.0.0.1:8765/stand | ConvertTo-Json -Depth 6
```

Ein weiterer Rechner im Netz (später): Dienst mit `--adresse 0.0.0.0 --geheim <wort>` starten, auf dem alten Rechner
nur Repo, Python mit `numpy gymnasium` und Godot 4.7.2, dann
`python zentrale/arbeiter.py --dienst http://<zentrale>:8765 --geheim <wort>`.

Wichtige Felder von `lauf.json`: `stunden`, `abschluss_min`, `linien` (je Linie `k`, `m`, `anteil`, `heuristik`,
`kaempfe_je_runde`, `kaempfe_je_paket`, `lernen`), `vorliga` (`paare`, `seeds`), `lerner_python` (z. B. eine eigene
Umgebung mit PyTorch für CUDA), `doppel_anteil`, `frist_s`, `nachlauf`.

## Grenzen des Prototyps

- Kein Schutz gegen böswillige Arbeiter außer Doppelprüfung und Geheimwort; der Dienst gehört nicht ins offene Internet.
- Die Suche spielt jede Stichprobe vom Kampfbeginn an nach (der Kern hat keine Spielstände); das kostet etwa die Hälfte
  der Simulationsschritte. Ein Spielstand im Kampfserver wäre die größte Beschleunigung.
- Ein Arbeiter belegt einen Kern; auf einem 4-Kern-Laptop mit 8 Threads liefen 7 Arbeiter.
