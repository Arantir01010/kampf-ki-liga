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

1. **Suchen:** Suchpakete auf frisch gewürfelten Armeen (Keim aus Lauf, Linie, Runde – keine festen Trainingspaare).
   Gesucht wird mit dem letzten Stand der Linie (`suche_mit: "letztes"`, Vorgabe) oder mit ihrem besten Netz.
2. **Lernen:** Lerner-Schritt vom *letzten Stand der Linie* aus (nicht mehr vom Champion) auf den Suchzügen der
   letzten `lernen.daten_runden` Runden (Vorgabe 2). Die KL-Bindung gilt zum Startnetz des Schritts, also bleibt jeder
   Schritt klein, die Linie kann sich aber über viele Runden weit vom Champion entfernen. Der Abstand zum Champion
   (relative Gewichtsdistanz wie bei der Fast-Kopie-Prüfung der Liga) steht im Protokoll und im Bericht.
3. **Auswahl:** auf einer *frischen* Menge zurückgehaltener Armeen (eigener Keim je Linie und Runde) gegen das
   bisher beste Netz der Linie, dazu gepaart gegen `wert` (neu gegen bestes). Weiter, wenn die untere 95-%-Grenze der
   Elo-Differenz über 0 liegt und `wert` höchstens `gegenprobe_toleranz` (Vorgabe 0,03) schlechter ist.
4. **Bestätigung:** eine *zweite* frische Menge gegen das beste Netz. Behalten wird nur, wenn auch hier mehr als die
   Hälfte der Punkte geholt werden und die untere Grenze über beide Mengen zusammen über 0 liegt. So schlägt der
   Auswahlfehler aus Lauf 2 (Vorliga +13 Elo, Liga ±0) nicht mehr durch.

Mit `weiter_von: "letztes"` (Vorgabe) lernt die Linie auch dann vom neuen Stand weiter, wenn er nicht behalten wurde;
`"bestes"` springt zurück auf das beste Netz.

**Zeit nutzen:** Passt eine volle Runde nicht mehr vor den Abschluss, wird die letzte Runde auf die Restzeit gekürzt
(nach der gemessenen Dauer der vorigen Runde), mindestens auf `kleinste_runde` (Vorgabe 0,25) der vollen Größe.

**Fristen:** Die Frist eines Pakets ist das Vierfache des Medians der letzten 30 gemessenen Dauern gleicher Art und
Linie (10 min bis 4 h), umgerechnet auf den Aufwand des Pakets (siehe unten); bis 5 Messungen da sind gilt `frist_s`.
Jede Neuvergabe verlängert die Frist.

Mehrere **Linien** teilen sich die Arbeiter, z. B. A = Standardsuche, B = stärkere Suche (größeres k, m),
C = heuristisch geführt (`"heuristik": "wert"`: der Zug der Regel-KI kommt immer unter die Kandidaten; die Suche
entscheidet weiter nur nach ausgespielten Kämpfen).

Zur festen Endzeit: offene Pakete verwerfen, Champion und bestes Netz jeder Linie auf `rueckhalt_gross` (Seeds ab 1001)
gegen `wert` und `gierig` messen, Bericht, ZIP, Nachlauf (z. B. Energieeinstellungen zurück). Eine Linie beginnt keine
Runde mehr, die vor dem Abschluss nicht fertig würde. Haben zwei Linien nach PBT dasselbe beste Netz, wird es nur
einmal gemessen.

## Gegen Trainings-Plateaus: weiches Ziel, Gegnermix, PBT

Drei Schalter aus der Recherche zu Trainings-Plateaus (`docs/helden/recherche.md`). Alle sind abschaltbar; ohne sie
verhält sich der Dienst wie vorher (gleiche Pakete, gleiche Keime).

**Weiches Lernziel** (je Linie `lernen.ziel`: `"hart"` Vorgabe | `"weich"`, dazu `beta` Vorgabe 8, `lam` Vorgabe 1):
Statt eines einzigen Zielzugs (der gesuchte Zug, wenn er um `marge` vorn liegt) lernt das Netz eine Verteilung über
die Kandidaten der Suche: q ∝ p_Netz · exp(beta · (Siegquote + lam · Restwert)). Gleich gute Kandidaten lassen das Netz
unverändert; ein klar besserer Zug zieht an, ohne dass die Marge eine harte Schwelle setzt. `marge`/`marge_rest` gelten
dann nicht. Dasselbe in `training/ablauf.py` über das Plan-Feld `experte.lernen.ziel` (Vorgabe `"hart"`).

**Gegnermix PFSP** (je Linie `gegner`):

```json
"gegner": {"art": "pfsp", "regeln": ["wert", "gierig"], "alte_staende": 4, "champion": true,
           "exponent": 2.0, "mindest": 0.05, "fenster": 200}
```

Jeder Suchkampf bekommt einen eigenen Gegner. Die Ausspielungen der Suche laufen gegen denselben Gegner. Der Pool:
die Regeln, der Champion und die letzten `alte_staende` Kandidaten der Linie. Das Netz, das gerade sucht, gehört nicht
dazu. Gewichtet wird nach Niederlagenquote wie in `training/kampfenv/pfsp.py`: f(p) = (1 − p)^exponent, je Gegner
mindestens `mindest`. Die Siegquote je Gegner zählt über die letzten `fenster` Suchkämpfe der Linie; `suche.py` meldet
sie als `je_gegner`. Die Auslosung hat einen eigenen Keim. Die Armeen der Runde sind dieselben wie ohne Gegnermix.
Netzgegner gehen als `netzhash:<h>` an den Arbeiter, der sie über `/netz/<h>` holt. **Unverändert:** Auswahl,
Bestätigung und die Gegenprobe gegen `wert` – gemessen wird immer gleich, nur trainiert wird gegen den Mix.

**Population Based Training** (Lauf-Feld `pbt`, fehlt es, gibt es kein PBT):

```json
"pbt": {"alle_runden": 3, "faktoren": [0.8, 1.2], "variieren": ["lernen.lernrate", "lernen.kl", "k", "m"],
        "mindest_abstand": 0.02, "nur_bestaetigt": true, "keim": 1, "k_grenzen": [2, 5], "m_grenzen": [2, 12]}
```

Die Linien sind die Population. PBT läuft asynchron: Jede Linie prüft nach jeder `alle_runden`-ten Runde, ob sie die
schwächste ist. Die **Stärke** einer Linie ist die Punktquote ihres besten Netzes gegen `wert` in der letzten Messung.
Das ist der Kandidat, wenn er behalten wurde, sonst der Bezug `auswahl_wert_bezug`. Ist die Linie die schwächste,
übernimmt sie das beste Netz der stärksten Linie. Mit `nur_bestaetigt` zählen dabei nur Netze, die eine Bestätigung
bestanden haben. Der Abstand muss mindestens `mindest_abstand` Punkte betragen.

Die Linie übernimmt dabei Netz (als bestes und letztes) und die Werte aus `variieren` der Spenderlinie. Jeder Wert
wird mit einem Faktor aus `faktoren` multipliziert; k und m werden gerundet, ändern sich mindestens um 1 und bleiben
in ihren Grenzen. Der Würfel hängt an Lauf, `keim`, Linie und Runde, das Ergebnis ist also wiederholbar. Die Art der
Linie bleibt: Lernziel, Gegnermix und Heuristik wandern nicht mit. Jede Übernahme steht in `steuerung.log`, im Zustand
der Linie (`pbt`: Spender, Netz, Stärken, vorher/nachher, Faktoren; `pbt_einst`: die wirksamen Werte) und im Bericht.

**Fristen mit sechs Linien und PBT:** Die Frist zählt die gemessene Dauer je Aufwandseinheit. Bei Suchpaketen ist das
Kämpfe · k · m, bei Messpaketen Paare · Seeds. Daraus wird die Frist des Pakets hochgerechnet. Ein Beispiel: Linie E
(k=3, m=4) übernimmt das Netz der Linie C, PBT setzt k=5, m=10. Ihre Pakete rechnen dann gut viermal so lange. Mit der
alten Median-Frist wären sie verfallen und doppelt gerechnet worden. Die gemessene Rundendauer, aus der die Kürzung der
letzten Runde folgt, wird in dem Fall mit hochgerechnet. Sie wird nie heruntergerechnet, also eher eine Runde weniger.
Die Zahl der Linien ändert an den Fristen nichts. Sie gelten je Linie und ab Vergabe; die Wartezeit in der Schlange
zählt nicht. Netzgegner (PFSP) machen ein Suchpaket etwas langsamer, das geht in den gemessenen Median ein.
Seed-Bereiche: Linie `X` sucht ab 3 000 000 + (X − 'A') · 1 000 000. Linien heißen deshalb einbuchstabig A, B, C, …

**Vorlage** `beispiel_lauf.json`: sechs Linien, A hart, B weich, C stärkere Suche (k=4, m=8), D Heuristik `wert`,
E PFSP (hart), F PFSP (weich, Lernrate 2e-4); PBT alle 3 Runden. Bei sechs statt drei Linien teilen sich doppelt so
viele Linien die Arbeiter. Damit eine Linie in 16 h genug Runden für PBT schafft, sind es 80 statt 120 Kämpfe je Runde
(C: 32).

## Benutzen

```powershell
# Lauf anlegen: Ordner mit lauf.json (Vorlage: siehe unten), dann
powershell -ExecutionPolicy Bypass -File zentrale\start.ps1 -Lauf C:\kampf-ki-lauf2\lauf2 -Arbeiter 7
# Stand ansehen
Invoke-RestMethod http://127.0.0.1:8765/stand | ConvertTo-Json -Depth 6
```

## Arbeiter auf einem anderen Rechner einrichten

Ein Arbeiter braucht nur **Python 3.11+ mit NumPy und gymnasium** und **Godot 4.7.2** (Konsolenfassung), kein
PyTorch, keine Grafikkarte, keine Spieldateien. Er hält eine Verbindung zum Dienst und belegt einen Prozessorkern.

Auf der Zentrale den Dienst im Netz erreichbar starten (nur im eigenen Heimnetz, nicht ins offene Internet):

```powershell
python zentrale\dienst.py --lauf C:\kampf-ki-lauf3 --adresse 0.0.0.0 --port 8765 --geheim <wort>
```

**Windows** (PowerShell):

```powershell
git clone https://github.com/Arantir01010/kampf-ki-liga; cd kampf-ki-liga
py -3 -m venv .arbeiter; .arbeiter\Scripts\pip install numpy gymnasium
# Godot 4.7.2 (Windows, 64 bit) von godotengine.org entpacken, dann:
$env:KAMPFKERN_GODOT = "C:\godot\Godot_v4.7.2-stable_win64_console.exe"; $env:PYTHONUTF8 = "1"
.arbeiter\Scripts\python zentrale\arbeiter.py --dienst http://<zentrale>:8765 --geheim <wort> --name buero1
```

**Linux** (bash):

```bash
git clone https://github.com/Arantir01010/kampf-ki-liga && cd kampf-ki-liga
python3 -m venv .arbeiter && .arbeiter/bin/pip install numpy gymnasium
# Godot 4.7.2 (Linux x86_64) entpacken und ausführbar machen, dann:
export KAMPFKERN_GODOT=$HOME/godot/Godot_v4.7.2-stable_linux.x86_64
.arbeiter/bin/python zentrale/arbeiter.py --dienst http://<zentrale>:8765 --geheim <wort> --name keller1
```

**Vor der ersten Teilnahme: Probelauf Bitgleichheit** (rund eine Minute, Anleitung `docs/helden/bitgleich.md`) –
derselbe Git-Stand wie die Zentrale, dann

```powershell
.arbeiter\Scripts\python werkzeuge\bitgleich.py --aus bitgleich_buero1.json --vergleich docs\helden\bitgleich_referenz.json
```

Nur bei `GLEICH` mitrechnen lassen; bei `UNGLEICH` beide Dateien an den Hauptstrang geben.

Suchpakete mit `"zustand": true` (oder `KAMPF_SUCHE_ZUSTAND=1` beim Arbeiter) laden die Hauptlinie im Kampfserver,
statt sie je Ausspielung nachzuspielen – gleiche Suchzüge, rund doppelt so schnell (`docs/helden/zustand.md`). Erst
setzen, wenn alle Arbeiter einen Kern mit `sichern`/`laden` haben.

Mehrere Arbeiter auf einem Rechner: denselben Befehl mehrmals mit verschiedenen `--name` starten, höchstens einen je
Kern. Der Arbeiter holt das jeweils aktuelle Netz selbst über `/netz/<hash>` und endet, wenn der Dienst `ende` meldet.
Ein langsamer Rechner schadet nicht: seine Pakete brauchen länger, die Frist richtet sich nach den gemessenen Dauern,
und ein liegengebliebenes Paket wird neu vergeben. Die Doppelprüfung vergleicht seine Ergebnisse bitgenau mit denen
eines anderen Arbeiters.

Wichtige Felder von `lauf.json`: `stunden`, `abschluss_min`, `linien` (je Linie `k`, `m`, `anteil`, `heuristik`,
`kaempfe_je_runde`, `kaempfe_je_paket`, `gegner` (PFSP), `lernen` mit `ziel`, `beta`, `lam`, `marge`, `marge_rest`,
`kl`, `lernrate`, `epochen`, `daten_runden`), `pbt`, `vorliga` (`paare`, `seeds`, `paare_je_paket`; Größe je Auswahl- und Bestätigungsmenge),
`weiter_von`, `suche_mit`, `kleinste_runde`, `gegenprobe_toleranz`, `lerner_python` (z. B. eine eigene
Umgebung mit PyTorch für CUDA), `doppel_anteil`, `frist_s`, `nachlauf`.

## Grenzen des Prototyps

- Kein Schutz gegen böswillige Arbeiter außer Doppelprüfung und Geheimwort; der Dienst gehört nicht ins offene Internet.
- Die Suche spielt jede Stichprobe vom Kampfbeginn an nach (der Kern hat keine Spielstände); das kostet etwa die Hälfte
  der Simulationsschritte. Ein Spielstand im Kampfserver wäre die größte Beschleunigung.
- Ein Arbeiter belegt einen Kern; auf einem 4-Kern-Laptop mit 8 Threads liefen 7 Arbeiter.
