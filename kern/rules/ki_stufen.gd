## Rules_KI_Stufen – zwei Regler statt einem: Spielstärke der KI und Schwierigkeit des Spiels.
##
## Das Original vermengt beides in einem Schwierigkeitsgrad: „Schwer" heißt zugleich
## weniger Startgold für den Menschen UND eine KI, die täglich baut, Stufe-5-Zauber wirft
## und Bedrohungen vier Tage weit sieht. Zwei unabhängige Quellen trennen das:
## MMH5.5 setzt fast jeden KI-Parameter auf allen vier Graden auf den heroischen Wert und
## verlegt die Schwierigkeit auf Startressourcen und Neutralenstärke; Quantomas führt
## im Handbuch zwei Regler, *Difficulty* und *AI Strength*. Auswertung mit Tabellen:
## `07_gameKI/20_fremde_ki_parameter.md` §1.
##
## Hier steht deshalb:
##   - **Spielstärke** (`spielstaerke`): wie gut die KI spielt. Vier Stufen, deren Zahlen
##     die vier Zeilen der Original-Tabelle sind — leicht → anfaenger … heroisch → meister.
##     Alle Werte **[Daten: DefaultStats.xdb/AI]**, siehe 40_wirtschaft_stadt_ki.md §7.2.
##   - **Schwierigkeit** (`schwierigkeit`): was Mensch und KI an Startvorteilen bekommen
##     und wie stark die Neutralen sind. Die Zahlen liegen weiter in Rules_Economy
##     **[Daten: DefaultStats.xdb/adventure]**; hier werden sie nur zusammengeführt.
##   - **Die Kopplung des Originals** (`standard_staerke`): Wer nur eine Schwierigkeit
##     wählt, bekommt die KI-Stärke, die das Original dazu vorsah. So spielt sich der Port
##     ohne zweiten Regler genau wie das Original — der zweite Regler ist ein Angebot.
##
## Keine KI-Konstante je Stufe darf woanders liegen (INV-3 und die Absicht von I-050:
## „an einer Stelle bündeln, damit sie sich vergleichen lassen"). Wer eine neue braucht,
## trägt sie hier in PARAMETER ein — mit Quelle.
class_name Rules_KI_Stufen
extends RefCounted

## Die vier Spielstärken, schwach nach stark.
const STAERKEN: Array[String] = ["anfaenger", "normal", "stark", "meister"]

## Welche Zeile der Original-Tabelle jede Stärke übernimmt.
const VORLAGE := {"anfaenger": "easy", "normal": "normal", "stark": "hard", "meister": "heroic"}

## Die Kopplung des Originals: Schwierigkeit → KI-Stärke.
const STANDARD_STAERKE := {"easy": "anfaenger", "normal": "normal", "hard": "stark", "heroic": "meister"}

## KI-Parameter je Spielstärke. Spaltenreihenfolge anfaenger / normal / stark / meister
## = die Original-Spalten leicht / normal / schwer / heroisch. **[Daten: DefaultStats.xdb/AI]**
##
## Originalname in Klammern, damit man die Zahl in der XML wiederfindet.
const PARAMETER := {
	## Stadt
	"bauperiode":             [2, 2, 1, 1],                 ## TownBuildPeriodInDays: baut jeden n-ten Tag
	"wachstum_koef":          [0.5, 1.0, 1.0, 1.0],         ## TownCreatureGrowthCoef: Wochenzuwachs der KI-Städte (R160, Koef 3 am Original bestätigt)
	"wert_stadt":             [32000, 32000, 64000, 128000],## ValueOfTown
	"stadt_gefahr_pruefen":   [false, false, true, true],   ## CheckTownsInDanger -- seit I-695 ohne Leser im Kern; im Original liest es keine Funktion (R160, I-440)
	"garnison_wichtige_stadt":[false, false, true, true],   ## ConsiderGarrisoningHeroToImportantTown -- Original: 0 = Besucher und Garnisonsheld tauschen (R160)
	"stadt_gefahr_schwelle":  [100000, 100000, 250000, 500000], ## ThreatsTownInDangerThreshold
	## Helden
	"helden_basis":           [1, 1, 2, 1],                 ## HireHeroesBase
	"helden_je_stadt":        [1, 1, 1, 2],                 ## HireHeroesPerTown
	"helden_limit":           [8, 8, 14, 17],               ## HireHeroesGlobalLimit -- Original: Summe der Helden aller KI-Spieler (R160, I-998)
	"feigheit_mensch":        [0.1, 0.1, 0.2, 0.3],         ## CowardiceVersusHuman
	## Bedrohung
	"bedrohung_feind":        [0, 0, 1, 1],                 ## ThreatsMultiplierEnemys
	"bedrohung_neutral":      [1, 1, 2, 2],                 ## ThreatsMultiplierNeutral
	"bedrohung_verbuendet":   [2, 2, 3, 3],                 ## ThreatsMultiplierAllys
	"bedrohung_eigen":        [3, 3, 4, 4],                 ## ThreatsMultiplierOurs
	"bedrohung_tage":         [2, 2, 3, 4],                 ## ThreatsDistanceInDays
	"bedrohung_limit":        [5000, 5000, 10000, 15000],   ## ThreatsAccComingLimit
	"bedrohung_koef":         [0.02, 0.2, 0.4, 0.6],        ## ThreatsAccComingCoef
	"bedrohung_teiler":       [2.0, 1.5, 1.25, 1.125],      ## ThreatsAccComingCalmingDivisor
	"eroberungsradius":       [15, 15, 25, 30],             ## StrategicCaptureDistance
	## Gral
	"gral_teile_min":         [15, 15, 5, 3],               ## GrailSearchOpenPartsMinimum
	"gral_prozent":           [80, 80, 70, 60],             ## GrailSearchPercentMatchNeed
	## Kampf
	"max_zauberstufe":        [3, 3, 5, 5],                 ## MaxSpellLevelToCast
	"flaechenzauber_auf_kreatur": [true, true, false, false], ## CenterAreaSpellsOnCreatureOnly
	"nur_kuerzester_weg":     [true, true, false, false],   ## ConsiderOnlyShortestPathToEnemy
}


## Alle Parameter einer Spielstärke als Dictionary {name: wert}. Unbekannte Stufe → normal.
static func spielstaerke(stufe: String) -> Dictionary:
	var i := STAERKEN.find(stufe)
	if i < 0:
		i = STAERKEN.find("normal")
	var aus := {"stufe": STAERKEN[i], "vorlage": VORLAGE[STAERKEN[i]]}
	for name in PARAMETER:
		aus[name] = PARAMETER[name][i]
	return aus


## Ein einzelner Parameter, für Aufrufer, die nur einen brauchen.
static func wert(stufe: String, name: String):
	return spielstaerke(stufe).get(name, null)


## Was die Schwierigkeit ausmacht: Startressourcen und Neutrale.
## Zusammengeführt aus Rules_Economy **[Daten: DefaultStats.xdb/adventure]**.
static func schwierigkeit(grad: String) -> Dictionary:
	var g := grad if Rules_Economy.DIFFICULTIES.has(grad) else "normal"
	return {
		"grad": g,
		"start_mensch": Rules_Economy.starting_resources(g, false),
		"start_ki": Rules_Economy.starting_resources(g, true),
		"neutrale_groesse": float(Rules_Economy.NEUTRAL_COUNT_COEF[g]),
		"neutrale_wachstum": float(Rules_Economy.NEUTRAL_WEEKLY_GROW_COEF[g]),
		"xp_faktor": float(Rules_Economy.NEUTRAL_EXP_COEF[g]),
		"standard_staerke": standard_staerke(g),
	}


## Die KI-Stärke, die das Original zu dieser Schwierigkeit vorsieht.
static func standard_staerke(grad: String) -> String:
	return str(STANDARD_STAERKE.get(grad, "normal"))


## Stärke eines Spielers: seine eigene, wenn gesetzt, sonst die Kopplung des Originals.
## `eigene` ist Rules_Spieler.spielstaerke ("" = folgt der Schwierigkeit).
static func staerke_fuer(eigene: String, grad: String) -> String:
	if STAERKEN.has(eigene):
		return eigene
	return standard_staerke(grad)


## Tabelle zum Nachlesen und für Proben: alle Parameter über alle vier Stärken.
static func vergleich() -> String:
	var zeilen: Array = ["%-28s %10s %10s %10s %10s" % ["Parameter", "anfaenger", "normal", "stark", "meister"]]
	var namen: Array = PARAMETER.keys()
	namen.sort()
	for name in namen:
		var w: Array = PARAMETER[name]
		zeilen.append("%-28s %10s %10s %10s %10s" % [name, str(w[0]), str(w[1]), str(w[2]), str(w[3])])
	return "\n".join(zeilen)
