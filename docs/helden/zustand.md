# Zustand sichern statt nachspielen; Bitgleichheit über Rechner

Stand 21.12.2026, Hauptrechner (Intel Core i7-1065G7, 4 Kerne), Godot 4.7.2.

## 1. Zustand sichern (eingebaut)

**Vorher:** `zentrale/suche.py` spielte für jede der k·m Ausspielungen eines Suchzugs den Kampf von Kampfbeginn mit der
Zugfolge bis zur Entscheidung nach (im Mittel die halbe Kampflänge, k·m-mal je Suchzug).

**Jetzt:** Der Kampfserver kann einen laufenden Kampf mitten in der Entscheidung der Lernseite sichern und an derselben
Stelle fortsetzen (Protokoll im Kopf von `kern/lernen/kampfserver.gd`):

- `{"befehl":"sichern"}` → `{"art":"gesichert","kennung":n}` (nur, während der Server auf `step` wartet)
- `{"befehl":"laden","kennung":n}` → dieselbe `zug`-Nachricht wie beim Sichern, danach wie gewohnt `step` (auch mit
  `wuerfel`); ein laufender Kampf wird ohne `ende` verworfen. Eine Sicherung lässt sich beliebig oft laden.
- `{"befehl":"freigeben","kennung":n}` → `{"art":"frei"}`; je Verbindung höchstens 256 Sicherungen.

Bausteine:

- `kern/lernen/zustand_kopie.gd`: tiefe Kopie des ganzen Objektgraphen ab `Rules_Kampf` – Stapel, Zeitleiste
  (`Rules_ATB` mit Kämpfern und Protokoll), Helden (Mana, Zauber, Artefakte, Merker), Effekte, Feldwirkungen, Blutrage,
  Zähler, Belagerung, Dreier-Armeen, alle Skriptvariablen aller Objekte – und jeder `RandomNumberGenerator` mit Saat und
  Zustand (auch der Fallen-Würfel des Kampfs). Geteilte Teile bleiben geteilt (jedes Objekt, Array, Dictionary genau
  einmal kopiert; der Kampfwürfel in Zeitleiste und Kampf ist danach wieder *ein* Würfel). Nur `creatures.json` wird
  geteilt statt kopiert (nur gelesen). Findet der Kopierer etwas Unbekanntes (Callable, Engine-Objekt), lehnt der
  Server das Sichern ab. Dazu im Server: Restwerte, Summen und Zähler der Belohnung (Stand vor dem Zug).
- `Rules_Kampf.ausspielen` = Kampfbeginn + `ausspielen_ab(…, aktionen, fortsetzen)`; der Rest eines Stapelzugs steht in
  `_stapel_zug_rest`. `ausspielen_ab` mit `fortsetzen` beginnt mit der Wahl dieses Stapels – bis zur Frage an den
  Entscheider würfelt und ändert ein Zug nichts, deshalb ist die Fortsetzung derselbe Kampf. Ohne Fortsetzung
  unverändert (Fingerabdruck unten).
- `KampfEnv.sichern() / laden(kennung) / freigeben(kennung)`.
- `zentrale/suche.py`, Schalter `zustand` (Auftragsschlüssel `"zustand"`, sonst Umgebungsvariable
  `KAMPF_SUCHE_ZUSTAND=1`; **Vorgabe aus**): Die Simulation hält die Hauptlinie als Sicherung; je Suchzug wird sie
  geladen, nur die Züge seit dem letzten Suchzug nachgespielt und neu gesichert; jede Ausspielung lädt diese Sicherung.

Statische Variablen der Regelmodule sind nur Datencaches (Kreaturen, Zauber, Artefakte, Sicht-Cache `Rules_Held.von`)
und gehören nicht zum Kampfzustand; die Entscheider-Closures (`wert`, Heldenzauber, Gegnernetz) haben keinen Zustand.

### Gleichheit (alles bitgleich, 0 Abweichungen)

| Prüfung | Umfang | Ergebnis |
|---|---|---|
| `probe_zustand.gd` (Messskript, nicht im Repo: `C:\kampf-ki-lauf2\zustand`; zum Laufen nach `kern/lernen/` kopieren; im Kern, Regel `wert` beidseitig, Vergleich je Entscheidung: `zustand()`, Würfelzustand, Beobachtung Fassung 3, Ergebnis) | 88 Kämpfe (training + rueckhalt), 1238 Fortsetzungen | 0 abweichend |
| `werkzeuge/zustand_vergleich.py env`, Fassung 3 (Armeewuerfel mit Helden, zufällige Züge, frische Würfel nach dem Laden; Beobachtungs-Bytes, Masken, Belohnung, Ende; dazu die nach dem Laden fortgesetzte Hauptlinie) | 60 Kämpfe (52 mit Held), 534 Ausspielungen | 0 abweichend |
| dasselbe, Fassung 2 | 60 Kämpfe (51 mit Held), 466 Ausspielungen | 0 abweichend |
| `zustand_vergleich.py suche` (Suchpaket mit/ohne `zustand`, alle Arrays und Kennzahlen außer `schritte`/`dauer_s`) | je 8 Kämpfe, k=3, m=4, Anteil 0,5, Fassung 2 (Champion) und 3 (Zufallsnetz) | GLEICH |
| `kampf_fingerabdruck.py --vergleich helden/fp_vorher.json` | 768 Kämpfe | 768/768 gleich |
| `training/tests/test_zustand.py` (+ `test_kampfenv.py`) | Fassung 2 und 3, Helden; Fehlerfälle | 13 bestanden |

### Tempo (gleiches Paket, ein Rechner, unter der Rechensperre)

| Paket | ohne | mit `zustand` | Faktor | Simulationsschritte |
|---|---|---|---|---|
| Fassung 2, 8 Kämpfe, k=3, m=4, Anteil 0,5 (60 Suchzüge) | 179,9 s | 96,9 s | ×1,86 | 16 562 → 8 932 |
| Fassung 3, 8 Kämpfe, k=3, m=4, Anteil 0,5 (51 Suchzüge) | 173,4 s | 90,6 s | ×1,91 | 16 647 → 8 424 |

Eine Kopie kostet rund 2–4 ms (≈ 300 Teile; ein Schritt mit Gegnerzügen kostet ähnlich viel), das Laden einer Ausspielung
spart dafür im Mittel das Nachspielen der halben Kampflänge. Der Gewinn wächst mit k·m und mit der Kampflänge.

Hinweis: `schritte` in den Kennzahlen eines Suchpakets zählt nur noch tatsächlich gespielte Schritte – mit `zustand`
kleiner. Die Doppelprüfung vergleicht Suchzüge, nicht `schritte`; trotzdem sollten beide Rechner eines Doppelpakets
denselben Schalter haben, wenn auch `schritte` verglichen wird. Arbeiter mit älterem Kern kennen `sichern` nicht – den
Schalter erst setzen, wenn alle Arbeiter diesen Stand haben.

## 2. Bitgleichheit über Rechner

`werkzeuge/bitgleich.py` (Anleitung und Probelauf für neue Arbeitsrechner: `docs/helden/bitgleich.md`) rechnet eine
feste kleine Menge – 24 Kämpfe Champion gegen `wert` (float32-Beobachtung), 12 Heldenkämpfe in Fassung 3 mit dem Lehrer
`wert`, ein kleines Suchpaket – und gibt eine Prüfsumme samt Datei aus. Referenz: `docs/helden/bitgleich_referenz.json`.

**Hauptrechner** (Intel Core i7-1065G7, Windows 11, Python 3 / NumPy aus `training/.venv`, Godot 4.7.2), Stand dieses Zweigs:

    Prüfsumme 40a3fc6242962c68cea4bc24b52c84a1e7c452b6075fed991e9565be8edd713d   (29,7 s)

Ein zweiter Lauf (mit `KAMPF_SUCHE_ZUSTAND=1`, also Teil C über Laden statt Nachspielen) ergibt dieselbe Prüfsumme.
Ein Vergleich über verschiedene CPUs steht aus – hier gibt es nur einen Rechner.
