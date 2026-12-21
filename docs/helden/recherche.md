# Recherche: Trainings-Plateaus der Kampf-KI – was übernommen ist, was später kommt

Stand 21.12.2026. Die Kampf-KI lernt in `zentrale/` aus Suchzügen: Expertensuche, k Kandidaten mit je m
Ausspielungen. In Lauf 2 (`docs/zentrale/lauf2.md`) stieg die Vorliga gegen den Champion nur auf etwa 51–52 %. In der
Abschlussmessung gegen `wert` lag keine Linie über dem Champion. Die Recherche nennt drei mögliche Ursachen.

1. Das harte Lernziel wirft Wissen weg. Es übernimmt nur den einen besten Kandidaten und das nur über eine Marge.
2. Gesucht und trainiert wird nur gegen eine Regel (`wert`). Das Netz lernt, `wert` auszunutzen, und sonst wenig.
3. Die Einstellungen (Lernrate, KL, k, m) sind einmal von Hand gesetzt. Schwache Linien verbrauchen Rechenzeit bis zum
   Ende.

## Übernommen (Zweig `claude/zentrale-plateau`)

| Punkt | Umsetzung | Schalter (Vorgabe = altes Verhalten) |
|---|---|---|
| Weiches Lernziel | Verteilung über die Kandidaten: q ∝ p_Netz · exp(beta · (Sieg + lam · Rest)), Politikverbesserung wie bei AlphaZero und Gumbel-MuZero | `zentrale/`: je Linie `lernen.ziel` `"hart"` / `"weich"`, `beta`, `lam`. `training/ablauf.py`: `experte.lernen.ziel` |
| Vielfältigere Gegner | PFSP: Gegnermix aus `wert`, `gierig`, Champion und alten Ständen der Linie, gewichtet nach Niederlagenquote. Gemessen wird weiter gegen `wert` (Gegenprobe unverändert) | je Linie `gegner: {"art": "pfsp", …}`, ohne das Feld alle Suchkämpfe gegen `wert` |
| Population Based Training | Sechs Linien als Population. Alle n Runden übernimmt die schwächste Linie das beste bestätigte Netz und variiert Lernrate, KL, k und m um ×0,8 / ×1,2 (Keim, wiederholbar, protokolliert) | Lauf-Feld `pbt`, ohne das Feld kein PBT |
| Fristen | Frist je Aufwandseinheit (Kämpfe · k · m), damit Pakete nach einem PBT-Sprung in k·m nicht verfallen | immer an, ohne Paketdaten wie bisher |

Die Einzelheiten stehen in `zentrale/README.md` im Abschnitt „Gegen Trainings-Plateaus“. Die Vorlage ist
`zentrale/beispiel_lauf.json` mit sechs Linien: A hart, B weich, C stärkere Suche, D Heuristik, E PFSP hart,
F PFSP weich.

## Später

- **Sequential Halving** an der Wurzel (Gumbel-MuZero): Ausspielungen erst auf alle Kandidaten verteilen, dann auf die
  besseren Hälften. Bei gleicher Rechenzeit ist der Wert des gewählten Zugs genauer als mit festem m je Kandidat.
- **Playout-Cap-Randomisierung** (KataGo): Nur ein Teil der Entscheidungen bekommt die volle Suche, der Rest eine
  billige. Gelernt wird nur aus den vollen. So entstehen mehr Kämpfe je Rechenstunde.
- **Hilfsziele**: Das Netz sagt zusätzlich Restwert, Kampflänge oder Verluste voraus. Das gibt dichteres Lernsignal
  als nur der Zug, braucht aber einen Wertkopf im Stapelnetz.
- **Ausnutzer-Netze** (AlphaStar „exploiter“): eigene Linien, die nur gegen den aktuellen Champion lernen. Sie finden
  seine Schwächen und gehen als Gegner in den PFSP-Pool.
- **Netzform**: breiteres oder tieferes Stapelnetz und Aufmerksamkeit zwischen den Stapeln. Das geht erst, wenn das
  Ziel nicht mehr die Grenze ist; vorher bringt mehr Kapazität wenig.

## Zustand sichern / Bitgleichheit über CPUs

Eingebaut, siehe [zustand.md](zustand.md) und [bitgleich.md](bitgleich.md).

- **Zustand sichern:** Der Kampfserver kann einen laufenden Kampf sichern und laden (`sichern`, `laden`,
  `freigeben`). Die Suche nutzt das mit dem Schalter `zustand`; die Vorgabe ist aus, bis alle Arbeiter den neuen Kern
  haben. Das Ergebnis ist bitgleich zum Nachspielen: 0 Abweichungen in 1238 Fortsetzungen im Kern und in 1000
  Ausspielungen über die Umgebung, mit Fassung 2 und Fassung 3, mit Helden. Ein Suchpaket ist damit etwa 1,9-mal
  schneller (Fassung 2: 180 s → 97 s, Fassung 3: 173 s → 91 s).
- **Bitgleichheit über CPUs:** `werkzeuge/bitgleich.py` rechnet in etwa 30 s eine feste Prüfmenge und gibt eine
  Prüfsumme aus. Ein neuer Arbeitsrechner vergleicht sie vor der ersten Teilnahme mit
  `docs/helden/bitgleich_referenz.json`. Der Vergleich mit einem zweiten Rechner steht noch aus.
