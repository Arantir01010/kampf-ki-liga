# Mitmachen

Du brauchst kein Spiel, nur einen PC mit Windows oder Linux, etwa 4 GB freien Speicher und Geduld beim Rechnen.
Eine Grafikkarte ist nicht nötig; das Training läuft auf der CPU.

## 1. Einrichten (einmalig, etwa 15 Minuten)

1. **Repo forken** (Knopf „Fork“ oben rechts auf GitHub) und deinen Fork klonen:
   ```bash
   git clone https://github.com/<dein-name>/kampf-ki-liga.git
   cd kampf-ki-liga
   ```
2. **Godot 4.7.2** (die normale Fassung, nicht .NET) von
   [github.com/godotengine/godot/releases/tag/4.7.2-stable](https://github.com/godotengine/godot/releases/tag/4.7.2-stable)
   laden und entpacken. Unter Windows die Datei `Godot_v4.7.2-stable_win64_console.exe` nehmen.
   Entweder nach `werkzeuge/godot/` legen oder den Pfad in die Umgebungsvariable `KAMPFKERN_GODOT` schreiben.
3. **uv** installieren (verwaltet Python und Pakete): [docs.astral.sh/uv](https://docs.astral.sh/uv/).
4. Den Kern einmal einlesen lassen und die Umgebung anlegen:
   ```bash
   <godot> --headless --path kern --import
   cd training
   uv sync
   uv run pruefen.py
   ```
   `pruefen.py` endet mit `Lernumgebung: 8 Pruefungen, 0 fehlgeschlagen`.
5. Kurzer Probelauf, ob alles zusammenspielt (wenige Minuten):
   ```bash
   uv run ablauf.py alles --name probe --plan probe
   ```

## 2. Trainieren

Der einfachste Weg ist der gestufte Ablauf mit dem Standardplan. Er sammelt Lehrerdaten, trainiert vor, dann mit
PPO, misst am Ende auf Armeen, die das Training nie sah, und schreibt dein Netz nach `training/laeufe/<name>/`:

```bash
uv run ablauf.py alles --name lauf1 --plan standard
uv run ablauf.py stand --name lauf1          # wo steht der Lauf?
```

Die lange PPO-Stufe dauert je nach Rechner ein bis drei Stunden. Mehr Optionen: `uv run lernen_ppo.py --help`,
die Pläne unter `training/plaene/` und das Laufbuch `training/ABLAUF.md`.

Ab hier ist alles erlaubt, was ein besseres Netz bringt: andere Belohnung, Gegnermix aus `wert`, `gierig` und
eingefrorenen Netzen (`--gegnermix`, auch `netz:../kern/data/kampfnetz.json` für den Champion), längere Läufe,
eigene Architektur, andere Lernverfahren. Einzige feste Grenzen sind das Dateiformat (`kampfnetz.json`, Fassung 1
oder 2) und höchstens 150 000 Gewichte. Neue Architekturen brauchen auch eine Rechnung im Kern
(`kern/rules/ki_netz.gd`); das geht als eigener Pull Request.

Ein trainiertes Modell schreibst du so als Netz aus:

```bash
uv run export_kampfnetz.py --name lauf1 --ziel ../einreichungen/<dein-name>/<netzname>/kampfnetz.json
```

## 3. Vortesten

```bash
cd ..
python liga/einreichung_pruefen.py einreichungen/<dein-name>/<netzname>
python liga/liga.py einreichungen/<dein-name>/<netzname>
```

Die lokale Liga nimmt einen öffentlichen Startwert. Das Ergebnis ist nur ein Hinweis; gezählt wird die Messung auf
GitHub mit verdeckten Armeen. Ein Netz, das lokal deutlich verliert, gewinnt dort fast nie.

Seit Saison 2 misst die Liga auf zwei Mengen: ohne Helden und mit Helden auf beiden Seiten (docs/REGELN.md). Ein Netz
muss auf beiden bestehen. Ein Netz in Beobachtung Fassung 3 sieht den Helden selbst (docs/helden/stufe2.md). Für einen
schnellen Vortest ohne Heldenmenge: `--helden-paare 0` (zählt nie).

## 4. Einreichen

1. Ordner `einreichungen/<dein-github-name>/<netzname>/` mit genau diesen Dateien:
   - `kampfnetz.json` – dein Netz
   - `steckbrief.json` – Vorlage in `einreichungen/VORLAGE/`
   - `rezept.md` – wie du trainiert hast (mindestens ein paar Sätze, Vorlage ebenda)
2. Commit, Push auf deinen Fork, Pull Request gegen `main`. Nur dieser eine Ordner darf im Pull Request stehen.
3. Die automatische Prüfung meldet sich nach etwa einer Minute. Danach setzt ein Betreuer das Label `liga-test`,
   und die Liga schreibt ihr Ergebnis als Kommentar.
4. Nach dem Merge wird das Netz eingetragen. Gewinnt es, ist es der neue Champion.

Du kannst beliebig oft einreichen, aber nur einen offenen Pull Request zur selben Zeit haben. Die Rangliste zeigt
dein bestes Netz.
