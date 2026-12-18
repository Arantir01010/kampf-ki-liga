## Rules_Economy – income, growth, chests, resource piles, difficulty (HoMM5 TotE 3.1), pure logic.
##
## Sources: mechanik_docs/00_kompendium.md §1.3, §5.2–5.4; 40_wirtschaft_stadt_ki.md §2.1, §2.3, §3.2, §4.1,
## §4.7, §5.1 (chest / piles, seit A-470 nach der Exe: 10_dekompilierung R99), §7.1 (DefaultStats.xdb difficulty table).
class_name Rules_Economy
extends RefCounted

# ---------------------------------------------------------------------------
# Resources
# ---------------------------------------------------------------------------
const RESOURCES: Array[String] = ["gold", "wood", "ore", "mercury", "crystal", "sulfur", "gem"]
const RARE_RESOURCES: Array[String] = ["mercury", "crystal", "sulfur", "gem"]

# ---------------------------------------------------------------------------
# Mines – income per day.  [Fan-Messung: AoH Mines; Daten-Texte] (00_kompendium §1.3, 40_wirtschaft §4.1)
# ---------------------------------------------------------------------------
const MINE_INCOME: Dictionary = {
	"sawmill":        {"wood": 2},
	"ore_pit":        {"ore": 2},
	"alchemist_lab":  {"mercury": 1},
	"crystal_cavern": {"crystal": 1},
	"sulfur_dune":    {"sulfur": 1},
	"gem_pond":       {"gem": 1},
	"gold_mine":      {"gold": 1000},
	# Dwarven Warren: 1 random resource (not wood, not gold), fixed on capture. Abandoned mine: one of the
	# 4 rare (1) or gold (1000) after clearing – both resolved via mine_income(type, resource).
}
const DWARVEN_WARREN_CHOICES: Array[String] = ["ore", "mercury", "crystal", "sulfur", "gem"]
const ABANDONED_MINE_CHOICES: Array[String] = ["mercury", "crystal", "sulfur", "gem", "gold"]

# ---------------------------------------------------------------------------
# Town hall income per day by hall level 0..3 (Village Hall / Town Hall / City Hall / Capitol).
# [Fan-Messung: AoH ToE Haven Buildings; Daten-Text] (00_kompendium §5.2, 40_wirtschaft §2.1)
# ---------------------------------------------------------------------------
const HALL_INCOME: Array[int] = [500, 1000, 2000, 4000]
const HALL_NAMES: Array[String] = ["village_hall", "town_hall", "city_hall", "capitol"]
## Grail building: +5000 gold/day and +50 % base growth.  [Daten: DefaultStats] (40_wirtschaft §2.3)
const GRAIL_GOLD: int = 5000
const GRAIL_GROWTH_BONUS: float = 0.5
## Estates skill: +250 gold/day per hero.  [Fan-Messung: AoH Skills] (00_kompendium §5.4)
## Strongest (unconfirmed) candidate for the abgleich income anomaly — R-070,
## 50_offene_fragen_geklaert.md §15: neither this nor TOWN_BONUS_250_GOLD matches the
## observed +188/+282 exactly; the specific savegame no longer exists to check against.
## R-340: the taxpayers below fit such odd remainders better (one gold per peasant).
const ESTATES_GOLD: int = 250
## Steuerzahler (R-340): „Der Spieler erhält jeden Tag so viele Goldstücke, wie es Kreaturen in seinen Armeen und
## Stadtgarnisonen gibt“ -- je Kreatur mit dieser Fähigkeit (Bauer, Miliz, Vollstrecker) ein Gold am Tag
## [Daten: Text/Game/Creatures/Creature_abilities/Taxpayer/Taxpayer_desc.txt; Fan-Messung: I-400, 21.09.2026 --
## +547 bei 47 Bauern in zwei Heldenarmeen, +546 bei 46, +1012 bei 12 und Stadthalle; der Garnisonsheld zählte mit].
const STEUERZAHLER := "ABILITY_TAXPAYER"
const STEUERZAHLER_GOLD: int = 1
## Town specialisation TOWN_BONUS_250_GOLD / ELVEN_CAPITAL / Academy Treasure Cave.  [Daten] (40_wirtschaft §4.7)
const TOWN_BONUS_250_GOLD: int = 250
const ELVEN_CAPITAL_GOLD: int = 500
const TREASURE_CAVE_GOLD: int = 500
## Resource silo: +1 faction-specific rare resource per day.  [Daten: TownTypesInfo.xdb] (40_wirtschaft §1.1)
const SILO_RESOURCE: Dictionary = {
	"Haven": "crystal", "Sylvan": "gem", "Academy": "gem", "Dungeon": "sulfur",
	"Necropolis": "mercury", "Inferno": "sulfur", "Fortress": "crystal", "Stronghold": "mercury",
}

# ---------------------------------------------------------------------------
# Weekly growth -- acht additive Posten, keine Prozentrechnung.
# [Exe: NWorld::CAdvMapTown::vslot4_o852 0x00ac8ed0; bestaetigt: Original 07.10.2026, Tooltip 22+22+5+24 = 73, R-280] (Logbuch R15/R18, Aufgabe S-320)
#
# Das Original baut je Kreatur einen Eintrag mit acht int-Posten; der Wachstums-Tooltip
# (FUN_00842f10) benennt sie mit seinen Textmarken. Damit sind drei bisherige [Annahme]n
# widerlegt: es gibt **keine** Prozent-vor-flach-Reihenfolge (ueberhaupt keine Prozentrechnung),
# Zitadelle und Burg sind *additive* Posten aus der Basis (halb bzw. voll, ein einziger
# Gebaeudestufen-Vergleich -- deshalb "Burg ersetzt Zitadelle"), und der Gral wirkt nicht auf die
# Basis, sondern bringt die **halbe Summe der anderen sieben Posten** (Ganzzahl, abgerundet).
#
#   T_GROWTH_WEEKLY          Grundwachstum (SCreature WeeklyGrowth)
#   T_GROWTH_CASTLE          Gebaeudestufe: Zitadelle Basis/2, Burg Basis, sonst 0
#   T_GROWTH_HORDE           Sondergebaeude (Gehoefte u. a.), Stadtspezialisierung
#   T_GROWTH_DWELLING        eroberte Karten-Behausung -- im Port 0, siehe unten
#   T_GROWTH_SPECIALIZATION  Anwerbung: max(0, 4 - Stufe) x f, f = 1 oder 2
#   T_GROWTH_GRAIL           (Summe der anderen sieben) / 2, nur mit Gralsgebaeude
#   T_GROWTH_SACRIFICE       Opfergebaeude (Grube der Rituale)
#   T_GROWTH_MOONWEEK        Wochenereignis als eigener Summand
#
# Die alten Aufrufparameter (citadel/castle/grail/flat/week/ai_coef) gelten weiter -- `flat` wird
# als T_GROWTH_HORDE gelesen. Der KI-Koeffizient bleibt, wo er war; R18 sagt ueber ihn nichts.
# ---------------------------------------------------------------------------
const CITADEL_GROWTH_BONUS: float = 0.5
const CASTLE_GROWTH_BONUS: float = 1.0
## Haven base growth per tier 1..7 (other factions analogous; Dungeon lower).  [Fan-Messung: AoH; Fan-Handbuch S. 165] (00_kompendium §5.3)
const HAVEN_BASE_GROWTH: Array[int] = [22, 12, 10, 5, 3, 2, 1]
## Anwerbung (HERO_SKILL_RECRUITMENT): `max(0, 4 - Kreaturenstufe)`, verdoppelt ueber ein zweites
## Merkmal des Helden (`[Annahme]`: die Spezialisierung). Das ergibt +3/+2/+1 fuer die Stufen 1/2/3
## und 0 ab Stufe 4 -- die dokumentierte Reihe "+3/+2/+1 nach Stufe" meinte also die
## **Kreaturenstufe**, nicht die Meisterschaft; die alte Deutung als Meisterschaftsreihe ist damit
## widerlegt. Der Skill muss beim Stadt- oder Gastheld liegen.
## [Exe: FUN_00ac3760 (aus 0x00ac8ed0); unbestaetigt] (R18)
const RECRUITMENT_TIER_BASE: int = 4
const RECRUITMENT_DOUBLE_FACTOR: int = 2
## Die Befaehigung selbst -- in den Spieldaten ein Perk der Fuehrerschaft-Gruppe
## [Daten: skills.json perks].
const RECRUITMENT_PERK: String = "HERO_SKILL_RECRUITMENT"
## Das zweite Heldenmerkmal, das den Posten verdoppelt, ist **[unbekannt]**: R18 liest im Code nur
## einen Faktor 1 oder 2 und nennt die Spezialisierung als `[Annahme]`. In den Spieldaten gibt es
## keine Spezialisierung „Anwerbung" (die Helden tragen `spec_id` wie `Windrider`; Recruitment
## erscheint in `20_helden_skills.md` nur als *Voraussetzung* anderer Befaehigungen). Deshalb steht
## hier kein erfundener Schluessel: die Verdopplung ist gebaut und bleibt wirkungslos, bis das
## Merkmal belegt ist. Wer sie belegt, setzt hier die Kennung ein -- sonst nichts.
const RECRUITMENT_SPEC: String = ""
## Die widerlegte Deutung, als Zitat erhalten (00_kompendium §5.3).
const RECRUITMENT_FLAT: Array[int] = [3, 2, 1]


## Posten T_GROWTH_SPECIALIZATION: Anwerbung fuer eine Kreaturenstufe.
## `verdoppelt` = das zweite Heldenmerkmal (`[Annahme]`: Spezialisierung).
static func recruitment_growth(tier: int, hat_anwerbung: bool, verdoppelt: bool = false) -> int:
	if not hat_anwerbung:
		return 0
	var g := maxi(0, RECRUITMENT_TIER_BASE - maxi(1, tier))
	return g * (RECRUITMENT_DOUBLE_FACTOR if verdoppelt else 1)
## Week events multiplier on growth.  [Fan-Messung: AoH Moon Weeks] (00_kompendium §1.6)
const WEEK_GROWTH_MULT: Dictionary = {
	"none": 1.0, "life": 2.0, "conjunction": 3.0, "creature": 2.0,
	"fever": 0.5, "disease": 1.0 / 3.0, "plague": 0.0,
}
## Week events multiplier on income (towns / mines).  (00_kompendium §5.4, 40_wirtschaft §4.7)
const WEEK_INCOME_MULT: Dictionary = {
	"festivals": {"towns": 0.5, "mines": 0.5},
	"gold": {"gold_all": 2.0},
	"jewels": {"mines_gem_crystal": 2.0},
	"alchemy": {"mines_mercury_sulfur": 2.0},
	"harvest": {"mines_wood_ore": 2.0},
	"conjunction": {"towns": 3.0, "mines": 3.0},
}

# ---------------------------------------------------------------------------
# Kartenschätze (A-460, A-470): Menge und Inhalt wie Konst::f_00d20480 [Exe: R99; bestätigt: Emulation (r99_kartenschaetze, 3393 Fälle, Amount >= 0, R-998)].
# 1. Menge gleichverteilt aus MinResource..MaxResource der Shared-Datei (SCHATZ_SPANNE); trägt das Kartenobjekt
#    IsCustom, gilt sein Amount -- außer beim Lagerfeuer. Gold ×100, Lagerfeuer ÷6 (der Rest wählt den Rohstoff).
# 2. Findigkeit (HERO_SKILL_FORTUNATE_ADVENTURER): Menge + max(1, Menge · Wurf 5–25 / 100) (`findigkeit`).
# 3. Inhalt je Art. Die Truhe rechnet die Erfahrung aus der Menge VOR der Findigkeit, das Gold danach.
# Das Schiffswrack würfelt einmal 0–99, ohne Menge und ohne Findigkeit (WRACK_*).
# Bis A-470 standen hier Haufen 5–10/3–6 und Gold 500–1000 [Annahme nach H3-Muster] und eine Truhe ohne Artefakt.
# Port-Unterschiede außerhalb echter Karten (beobachtet in r99_kartenschaetze): Bei IsCustom mit negativem Amount schreibt das
# Original negative Rohstoffe (Gold −3 → −300, Holz −3 → −3), `schatz_oeffnen` gibt für Haufen und Gold dann nichts (`menge > 0`);
# das Original rechnet mit 32 Bit (Gold, Amount 3·10⁷ → −1 294 967 296), GDScript mit 64. Den Schätzmodus des Originals (Schalter 0:
# Mittelwert, Truhen- und Wrackwurf fest 50) hat der Port nicht.
# ---------------------------------------------------------------------------
## MinResource, MaxResource [Daten: MapObjects/<Name>.(AdvMapTreasureShared).xdb; Wracks: MapObjects/Water/Shipwrecks_2/].
const SCHATZ_SPANNE: Dictionary = {
	"Wood": [4, 7], "Ore": [4, 7], "Mercury": [2, 4], "Crystal": [2, 4], "Sulfur": [2, 4], "Gems": [2, 4],
	"Gold": [5, 10], "Campfire": [24, 36], "Chest": [1, 3], "Sea_Chest": [1, 4], "Floatsam": [1, 4],
	"PeasantWreck": [0, 0], "FootmanWreck": [1, 1],
}
## Rohstoffhaufen: Shared-Name → Rohstoff (TREASURE_WOOD … TREASURE_GOLD).
const HAUFEN_ROHSTOFF: Dictionary = {"Wood": "wood", "Ore": "ore", "Mercury": "mercury", "Crystal": "crystal",
	"Sulfur": "sulfur", "Gems": "gem", "Gold": "gold"}
const GOLDHAUFEN_JE_MENGE: int = 100                 # [Exe: R99, `case 2: menge * 100`]
## Lagerfeuer: Wurf v, Menge v / 6, Rohstoff v % 6 in dieser Reihenfolge, dazu Menge · 100 Gold [Exe: R99].
const LAGERFEUER_ROHSTOFF: Array[String] = ["wood", "ore", "mercury", "crystal", "sulfur", "gem"]
const LAGERFEUER_TEILER: int = 6
const LAGERFEUER_GOLD_JE_MENGE: int = 100
## Truhe: Erfahrung Menge · 500, Gold (Menge + 1) · 500, also 500/1000/1500 oder 1000/1500/2000 [Exe: R99].
const TRUHE_XP_JE_MENGE: int = 500
const TRUHE_GOLD_JE_MENGE: int = 500
## Statt der Wahl ein kleines Artefakt, wenn ein Wurf 0–99 darunter liegt [Daten: DefaultStats
## ChestMinorArtifactChance = 4; Exe: R99, ohne Tabelle 2].
const TRUHE_ARTEFAKT_PROZENT: int = 4
const FINDIGKEIT := "HERO_SKILL_FORTUNATE_ADVENTURER"
const FINDIGKEIT_WURF: Array[int] = [5, 25]         # Prozent, beide eingeschlossen [Exe: CHero::vslot94 0x00c258a0; bestätigt: Emulation (r99_kartenschaetze, 1166 Fälle, R-998)]
## Seekiste: Menge 1 = leer, sonst 1500 Gold [Exe: R99, `case 10: if (menge != 1) gold = 0x5dc`].
const SEA_CHEST_GOLD: int = 1500
## Treibgut nach der Menge; eine Menge ohne Eintrag (1, mit Findigkeit auch 5) gibt nichts [Exe: R99, case 11].
const FLOATSAM_INHALT: Dictionary = {2: {"wood": 5}, 3: {"wood": 5, "gold": 200}, 4: {"wood": 10, "gold": 500}}
## Schiffswrack (TREASURE_SHIPWRECK): Wurf 0–99, je Stufe [bis unter, Gold, Artefaktklasse]. MinResource 1 ist der
## Fußsoldat, sonst der Bauer [Exe: R99; Klassen 0/1/2 = ARTF_CLASS_MINOR/MAJOR/RELIC].
const WRACK_FUSSSOLDAT: Array = [[20, 2000, ""], [50, 0, "minor"], [95, 0, "major"], [100, 0, "relic"]]
const WRACK_BAUER: Array = [[30, 500, ""], [60, 1000, ""], [95, 0, "minor"], [100, 0, "relic"]]
const SCHATZ_LEER := "Ihr habt nichts gefunden."   # [Daten: Text/Game/BuildingsCommon/NothingFound.txt]

## Weekly map sources (first visitor of the week).  [Fan-Messung: AoH Map Locations] (00_kompendium §1.3)
const WATER_WHEEL_GOLD_WEEK1: int = 500
const WATER_WHEEL_GOLD_LATER: int = 1000
const WINDMILL_RANGE: Array[int] = [3, 6]

# ---------------------------------------------------------------------------
# Difficulty: starting resources and neutral factors.  [Daten: DefaultStats.xdb/adventure] (40_wirtschaft §7.1)
# Human: gold / wood & ore / each rare.  AI likewise.
# ---------------------------------------------------------------------------
const DIFFICULTIES: Array[String] = ["easy", "normal", "hard", "heroic"]
const START_RESOURCES: Dictionary = {
	"easy":   {"human": {"gold": 50000, "common": 50, "rare": 25}, "ai": {"gold": 5000,  "common": 10, "rare": 3}},
	"normal": {"human": {"gold": 30000, "common": 30, "rare": 15}, "ai": {"gold": 10000, "common": 10, "rare": 5}},
	"hard":   {"human": {"gold": 20000, "common": 20, "rare": 10}, "ai": {"gold": 20000, "common": 20, "rare": 10}},
	"heroic": {"human": {"gold": 10000, "common": 10, "rare": 5},  "ai": {"gold": 30000, "common": 30, "rare": 15}},
}
## Neutral stack size factor (outside campaign), weekly growth of neutrals, XP factor.  [Daten: NeutralsNotInCampaign]
const NEUTRAL_COUNT_COEF: Dictionary = {"easy": 0.5, "normal": 1.0, "hard": 1.12, "heroic": 1.4}
const NEUTRAL_WEEKLY_GROW_COEF: Dictionary = {"easy": 1.05, "normal": 1.09, "hard": 1.10, "heroic": 1.11}
const NEUTRAL_EXP_COEF: Dictionary = {"easy": 2.0, "normal": 1.0, "hard": 1.0, "heroic": 1.0}
## The AI town growth coefficient (TownCreatureGrowthCoef) lives in Rules_KI_Stufen
## ("wachstum_koef") with the other per-strength AI parameters; pass it as `ai_coef`
## to weekly_growth().


# ---------------------------------------------------------------------------
# Functions
# ---------------------------------------------------------------------------

## Daily income of one mine as {resource: amount}. For dwarven_warren / abandoned_mine pass the resolved resource.
static func mine_income(mine_type: String, resolved_resource: String = "") -> Dictionary:
	if MINE_INCOME.has(mine_type):
		return MINE_INCOME[mine_type].duplicate()
	match mine_type:
		"dwarven_warren":
			assert(resolved_resource in DWARVEN_WARREN_CHOICES, "dwarven warren needs a resolved resource")
			return {resolved_resource: 1}
		"abandoned_mine":
			assert(resolved_resource in ABANDONED_MINE_CHOICES, "abandoned mine needs a resolved resource")
			return {resolved_resource: (1000 if resolved_resource == "gold" else 1)}
	push_error("unknown mine type: " + mine_type)
	return {}


## Picks the resource of a Dwarven Warren on capture (deterministic via rng).
static func roll_dwarven_warren(rng: RandomNumberGenerator) -> String:
	return DWARVEN_WARREN_CHOICES[rng.randi_range(0, DWARVEN_WARREN_CHOICES.size() - 1)]


## Gold per day of a town hall level (0 = Village Hall … 3 = Capitol) or by name.
static func hall_income(level) -> int:
	var idx: int
	if level is String:
		idx = HALL_NAMES.find(level)
		assert(idx >= 0, "unknown hall: " + str(level))
	else:
		idx = clampi(int(level), 0, HALL_INCOME.size() - 1)
	return HALL_INCOME[idx]


## Daily gold of a town: {hall: int|String, grail: bool, bonus_250: bool, elven_capital: bool, treasure_cave: bool}
static func town_gold_income(town: Dictionary) -> int:
	var g := hall_income(town.get("hall", 0))
	if town.get("grail", false):
		g += GRAIL_GOLD
	if town.get("bonus_250", false):
		g += TOWN_BONUS_250_GOLD
	if town.get("elven_capital", false):
		g += ELVEN_CAPITAL_GOLD
	if town.get("treasure_cave", false):
		g += TREASURE_CAVE_GOLD
	return g


## Kingdom income per day (00_kompendium §5.4 / 40_wirtschaft §4.7).
## towns: Array of town dicts (see town_gold_income, plus "silo": bool and "faction": String)
## mines: Array of {type: String, resource: String (optional)}
## heroes_with_estates: int; week: "none"|"festivals"|"gold"|"jewels"|"alchemy"|"harvest"|"conjunction"
static func daily_income(towns: Array, mines: Array, heroes_with_estates: int = 0, week: String = "none") -> Dictionary:
	var town_part := {"gold": 0}
	var mine_part := {}
	for r in RESOURCES:
		mine_part[r] = 0
	for t in towns:
		town_part["gold"] += town_gold_income(t)
		if t.get("silo", false):
			var res: String = SILO_RESOURCE.get(t.get("faction", "Haven"), "crystal")
			town_part[res] = int(town_part.get(res, 0)) + 1
	for m in mines:
		var inc := mine_income(m.get("type", ""), m.get("resource", ""))
		for r in inc:
			mine_part[r] += inc[r]
	var estates := heroes_with_estates * ESTATES_GOLD
	# Week modifiers
	var out := {}
	for r in RESOURCES:
		out[r] = 0
	var town_mult := 1.0
	var mine_mult := {}
	for r in RESOURCES:
		mine_mult[r] = 1.0
	var gold_all := 1.0
	match week:
		"festivals":
			town_mult = 0.5
			for r in RESOURCES:
				mine_mult[r] = 0.5
		"gold":
			gold_all = 2.0  # "alle Quellen" – also estates/grail [Annahme]
		"jewels":
			mine_mult["gem"] = 2.0
			mine_mult["crystal"] = 2.0
		"alchemy":
			mine_mult["mercury"] = 2.0
			mine_mult["sulfur"] = 2.0
		"harvest":
			mine_mult["wood"] = 2.0
			mine_mult["ore"] = 2.0
		"conjunction":
			town_mult = 3.0
			for r in RESOURCES:
				mine_mult[r] = 3.0
	for r in town_part:
		out[r] += int(floor(town_part[r] * town_mult))
	for r in mine_part:
		out[r] += int(floor(mine_part[r] * mine_mult[r]))
	out["gold"] += estates
	out["gold"] = int(floor(out["gold"] * gold_all))
	return out


## Gold der Steuerzahler (R-340): ein Gold je Kreatur mit ABILITY_TAXPAYER in allen übergebenen Armeen -- die des
## Spielers, das sind die Armeen seiner Helden (auch der Garnisonshelden) und die Garnisonen seiner Städte.
## `armeen`: Array von Truppenlisten [{key, count}]; `creatures`: die Kreaturendaten (GameData.creatures).
static func steuerzahler_gold(armeen: Array, creatures: Dictionary) -> int:
	var n := 0
	for armee in armeen:
		if not (armee is Array):
			continue
		for st in armee:
			if not (st is Dictionary):
				continue
			var c = creatures.get(Rules_Armeestapel.von(st).key, {})
			if c is Dictionary and c.get("Abilities") is Array and Array(c.Abilities).has(STEUERZAHLER):
				n += maxi(0, Rules_Armeestapel.von(st).count)
	return n * STEUERZAHLER_GOLD


## Die acht Posten einer Behausung, einzeln -- so wie das Original sie fuehrt (R18).
## opts: {citadel, castle, grail: bool; flat: int (= T_GROWTH_HORDE, alter Name);
##        horde, dwelling, specialization, sacrifice: int; week: String; ai_coef: float}
## Der Gral steht bewusst **nach** den anderen: er ist ihre halbe Summe.
static func growth_posts(base_growth: int, opts: Dictionary = {}) -> Dictionary:
	var p := {
		"weekly": maxi(0, base_growth),
		"castle": 0,
		"horde": int(opts.get("horde", opts.get("flat", 0))),
		"dwelling": int(opts.get("dwelling", 0)),
		"specialization": int(opts.get("specialization", 0)),
		"sacrifice": int(opts.get("sacrifice", 0)),
		"grail": 0,
		"moonweek": 0,
	}
	# Ein einziger Gebaeudestufen-Vergleich: Burg (volle Basis) schlaegt Zitadelle (halbe).
	if opts.get("castle", false):
		p["castle"] = p["weekly"]
	elif opts.get("citadel", false):
		p["castle"] = p["weekly"] / 2          # Ganzzahl, rundet ab
	# Wochenereignis als eigener Summand. Die **Struktur** ist aus dem Code belegt (der Rechner
	# nullt den Posten, der Tooltip fuehrt ihn); den **Betrag** nennt das Dekompilat nicht, also
	# wird er aus dem vorhandenen Faktor abgeleitet und bleibt [Fan-Messung: AoH Moon Weeks].
	var wk: String = str(opts.get("week", "none"))
	var mult: float = float(WEEK_GROWTH_MULT.get(wk, 1.0))
	var ohne_woche: int = p.weekly + p.castle + p.horde + p.dwelling + p.specialization + p.sacrifice
	if not is_equal_approx(mult, 1.0):
		p["moonweek"] = int(floor(float(ohne_woche) * mult)) - ohne_woche
	# Gral: halbe Summe der anderen sieben, Ganzzahl.
	if opts.get("grail", false):
		p["grail"] = (ohne_woche + int(p.moonweek)) / 2
	return p


## Wochenwachstum einer Behausung: Summe der acht Posten (R18), danach der KI-Koeffizient.
static func weekly_growth(base_growth: int, opts: Dictionary = {}) -> int:
	var p := growth_posts(base_growth, opts)
	var g := 0
	for k in p:
		g += int(p[k])
	g = int(floor(float(g) * float(opts.get("ai_coef", 1.0))))
	return maxi(g, 0)


## Growth for a tier of a Haven-like town using the documented base table.
static func weekly_growth_tier(tier: int, opts: Dictionary = {}) -> int:
	return weekly_growth(HAVEN_BASE_GROWTH[clampi(tier, 1, 7) - 1], opts)


## Hat der Shared-Name eine Schatzregel (SCHATZ_SPANNE)?
static func ist_schatz(shared_name: String) -> bool:
	return SCHATZ_SPANNE.has(shared_name)


## Die Menge vor der Findigkeit: das Amount des Kartenobjekts, wenn es IsCustom trägt (nicht beim Lagerfeuer),
## sonst gleichverteilt über die Spanne der Shared-Datei.
static func schatz_menge(shared_name: String, obj: Dictionary, rng: RandomNumberGenerator) -> int:
	if shared_name != "Campfire" and eigene_menge(obj): return int(str(obj.get("Amount", "0")))
	var r: Array = SCHATZ_SPANNE[shared_name]
	return rng.randi_range(int(r[0]), int(r[1]))


## Trägt das Kartenobjekt eine Menge der Karte (IsCustom)? Das Paket schreibt "true" (build_map.py, A-470).
static func eigene_menge(obj: Dictionary) -> bool:
	var v = obj.get("IsCustom", false)
	if v is bool: return v
	return str(v).to_lower() == "true"


## Findigkeit: Menge + max(1, Menge · Wurf / 100), ganzzahlig [Exe: CHero::vslot94 0x00c258a0; bestätigt: Emulation (r99_kartenschaetze, 1166 Fälle, R-998)].
static func findigkeit(menge: int, rng: RandomNumberGenerator) -> int:
	var w := rng.randi_range(FINDIGKEIT_WURF[0], FINDIGKEIT_WURF[1])
	return menge + maxi(1, (menge * w) / 100)


## Inhalt eines Kartenschatzes: {gewinn: {Rohstoff: Anzahl}, xp, klasse: ""/"minor"/"major"/"relic", wahl}.
## `wahl`: die Truhe fragt Gold (gewinn.gold) oder Erfahrung (xp). Leer ist, was weder Gewinn noch Klasse hat.
## `findig`: der Held hat FINDIGKEIT. Gewürfelt wird in der Reihenfolge des Originals: Menge, bei der Truhe der
## Artefaktwurf, dann die Findigkeit.
static func schatz_oeffnen(shared_name: String, obj: Dictionary, findig: bool, rng: RandomNumberGenerator) -> Dictionary:
	var aus := {"gewinn": {}, "xp": 0, "klasse": "", "wahl": false}
	if shared_name == "PeasantWreck" or shared_name == "FootmanWreck":
		var wurf := rng.randi_range(0, 99)
		var stufen: Array = WRACK_FUSSSOLDAT if int(SCHATZ_SPANNE[shared_name][0]) == 1 else WRACK_BAUER
		for s in stufen:
			if wurf < int(s[0]):
				if int(s[1]) > 0: aus.gewinn = {"gold": int(s[1])}
				aus.klasse = str(s[2])
				break
		return aus
	var menge := schatz_menge(shared_name, obj, rng)
	var artefakt := false
	if shared_name == "Chest":
		artefakt = rng.randi_range(0, 99) < TRUHE_ARTEFAKT_PROZENT
		if not artefakt: aus.xp = menge * TRUHE_XP_JE_MENGE
	var lagerfeuer_rohstoff := ""
	if shared_name == "Gold":
		menge *= GOLDHAUFEN_JE_MENGE
	elif shared_name == "Campfire":
		lagerfeuer_rohstoff = LAGERFEUER_ROHSTOFF[menge % LAGERFEUER_TEILER]
		menge = menge / LAGERFEUER_TEILER
	if findig: menge = findigkeit(menge, rng)
	if shared_name == "Campfire":
		aus.gewinn = {"gold": menge * LAGERFEUER_GOLD_JE_MENGE, lagerfeuer_rohstoff: menge}
	elif shared_name == "Chest":
		if artefakt:
			aus.klasse = "minor"
		else:
			aus.gewinn = {"gold": (menge + 1) * TRUHE_GOLD_JE_MENGE}
			aus.wahl = true
	elif shared_name == "Sea_Chest":
		if menge != 1: aus.gewinn = {"gold": SEA_CHEST_GOLD}
	elif shared_name == "Floatsam":
		aus.gewinn = Dictionary(FLOATSAM_INHALT.get(menge, {})).duplicate()
	elif menge > 0:
		aus.gewinn = {str(HAUFEN_ROHSTOFF[shared_name]): menge}
	return aus


## Nichts gefunden: weder Rohstoffe noch ein Artefakt (Meldung SCHATZ_LEER).
static func schatz_leer(inhalt: Dictionary) -> bool:
	return Dictionary(inhalt.get("gewinn", {})).is_empty() and str(inhalt.get("klasse", "")) == "" and not bool(inhalt.get("wahl", false))


## Starting resources for a player as a full resource dict. difficulty: "easy"|"normal"|"hard"|"heroic".
static func starting_resources(difficulty: String, is_ai: bool = false) -> Dictionary:
	assert(START_RESOURCES.has(difficulty), "unknown difficulty: " + difficulty)
	var row: Dictionary = START_RESOURCES[difficulty]["ai" if is_ai else "human"]
	return {
		"gold": row["gold"], "wood": row["common"], "ore": row["common"],
		"mercury": row["rare"], "crystal": row["rare"], "sulfur": row["rare"], "gem": row["rare"],
	}


# ---------------------------------------------------------------------------
# Startbonus je Spielerplatz (R-150), obendrauf auf START_RESOURCES (40_wirtschaft §7.1).
# Kennungen und Reihenfolge 0..3 [Daten: a2p1-data/types.xml, Aufzählung PlayerBonus]; eine
# unbekannte Kennung liest das Original als 0 = RANDOM [Exe: FUN_00b06df0 0x00b06df0; unbestätigt].
# Die Gutschrift (A-720) [Exe: NWorld::CPlayer::vslot7_o28 0x00c03360, beim Weltaufbau je Platz; unbestätigt]:
# - RANDOM (und jeder Wert außerhalb 1..3): Art = lo + R mod (4 − lo), lo = 1 mit Held, 2 ohne -- mit Held je 1/3
#   Artefakt/Gold/Rohstoff, ohne Held je 1/2 Gold/Rohstoff.
# - GOLD: (R mod 6 + 5) · 100, also 500, 600 … 1000 in Hunderterschritten. Die Tooltips sagen „500-1000“
#   [Daten: texts.zip, UI/MPWait/PlayersList/Item/bonus_tooltip_*.txt].
# - RESOURCE: die Sorte ist NICHT willkürlich (wie der Tooltip sagt), sie hängt an der Fraktion des Spielers
#   (Sprungtabelle 0xc035a8 über die Rasse; Nummern nach FUN_00a96240: 3 Heaven … 10 Stronghold), je Rohstoff
#   (R & 3) + 3, also 3..6. Heaven und Necromancy bekommen Holz UND Erz mit je eigenem Wurf (erst Erz).
#   Das erklärt die A2M12-Partie (Zuflucht) mit +6 Holz / +5 Erz (A-200).
# - ARTIFACT: ein kleines generierbares Artefakt (Klasse MINOR, CanBeGeneratedToSell) an einen zufälligen Helden des
#   Spielers; ohne Helden nichts [Exe: CArtifactsGenerator::vslot3_o28 0x00ca76a0, CHero::vslot33_o28 0x00c237e0].
#   Abweichung im Port: Das Original zieht bevorzugt ein in der Partie noch nicht erzeugtes Artefakt, und zwar
#   fest über den Welt-Hash (FUN_00b4e2d0); der Port zieht aus dem Platzwürfel.
# ---------------------------------------------------------------------------
const STARTBONUS_ARTEN: Array[String] = ["PLAYER_BONUS_RANDOM", "PLAYER_BONUS_ARTIFACT",
	"PLAYER_BONUS_GOLD", "PLAYER_BONUS_RESOURCE"]
const STARTBONUS_GOLD_STUFEN := 6          ## R mod 6 …
const STARTBONUS_GOLD_SOCKEL := 5          ## … + 5, mal 100 Gold
const STARTBONUS_ROHSTOFF: Array[int] = [3, 6]
## Rohstoff-Bonus je Fraktion (Port-Schlüssel wie Rules_Town.TOWN_IDS), in der Wurfreihenfolge des Originals.
## Andere Fraktionen (TOWN_SPECIAL, zufällig, ohne Typ) bekommen nichts.
const STARTBONUS_ROHSTOFF_JE_FRAKTION := {
	"Haven": ["ore", "wood"], "Necromancy": ["ore", "wood"], "Preserve": ["crystal"],
	"Academy": ["gem"], "Dwarves": ["gem"], "Dungeon": ["sulfur"],
	"Inferno": ["mercury"], "Stronghold": ["mercury"]}


## Kennung eines Startbonus: eine bekannte bleibt, alles andere wird PLAYER_BONUS_RANDOM -- wie beim
## Leser des Originals (siehe STARTBONUS_ARTEN).
static func startbonus_art(kennung) -> String:
	var k := str(kennung)
	return k if STARTBONUS_ARTEN.has(k) else STARTBONUS_ARTEN[0]


## Den Startbonus eines Platzes würfeln. Rückgabe {art, ressourcen: {Rohstoff: Menge}, artefakt: Id
## oder ""}; bei PLAYER_BONUS_RANDOM ist `art` die gezogene Art. `fraktion` (Port-Schlüssel, etwa "Haven") bestimmt
## die Rohstoffsorte, `hat_held` die Ziehung bei RANDOM und ob ein Artefakt vergeben wird (siehe oben).
static func startbonus(kennung, rng: RandomNumberGenerator, fraktion: String = "", hat_held: bool = true) -> Dictionary:
	var art := startbonus_art(kennung)
	if art == STARTBONUS_ARTEN[0]:
		art = STARTBONUS_ARTEN[rng.randi_range(1 if hat_held else 2, STARTBONUS_ARTEN.size() - 1)]
	var ressourcen := {}
	var artefakt := ""
	match art:
		"PLAYER_BONUS_GOLD":
			ressourcen["gold"] = (rng.randi_range(0, STARTBONUS_GOLD_STUFEN - 1) + STARTBONUS_GOLD_SOCKEL) * 100
		"PLAYER_BONUS_RESOURCE":
			for r: Variant in STARTBONUS_ROHSTOFF_JE_FRAKTION.get(fraktion, []):
				ressourcen[str(r)] = rng.randi_range(STARTBONUS_ROHSTOFF[0], STARTBONUS_ROHSTOFF[1])
		"PLAYER_BONUS_ARTIFACT":
			if hat_held: artefakt = Rules_Artifacts.id_for_shared("Random-Minor", rng)
	return {"art": art, "ressourcen": ressourcen, "artefakt": artefakt}


## Den gewürfelten Bonus gutschreiben: Rohstoffe obendrauf auf `ressourcen`, das Artefakt an den
## Helden -- angelegt, wenn ein passender Platz frei ist, sonst in den Rucksack [Annahme: der
## Originaltext sagt nur „Artefakt“]. Ohne Helden bleibt das Artefakt aus.
static func startbonus_gutschreiben(ressourcen: Dictionary, held, bonus: Dictionary) -> void:
	var dazu: Dictionary = bonus.get("ressourcen", {})
	for r in dazu:
		ressourcen[r] = int(ressourcen.get(r, 0)) + int(dazu[r])
	var id := str(bonus.get("artefakt", ""))
	if id == "" or not (held is Dictionary):
		return
	Rules_Artifacts.aufnehmen(held, id)                # R-580: derselbe Weg wie ein Fund auf der Karte


## Kurzer Text für das Logbuch, etwa "Startbonus: 658 Gold".
static func startbonus_text(bonus: Dictionary) -> String:
	var teile := PackedStringArray()
	var dazu: Dictionary = bonus.get("ressourcen", {})
	for r in dazu:
		teile.append("%d %s" % [int(dazu[r]), str(Rules_Weeks.RES_DE.get(r, r))])
	var id := str(bonus.get("artefakt", ""))
	if id != "":
		teile.append(Rules_Artifacts.name_de(id))
	return "Startbonus: " + (", ".join(teile) if not teile.is_empty() else "keiner")


## Water wheel gold for the first visitor of the week.
static func water_wheel_gold(week_number: int) -> int:
	return WATER_WHEEL_GOLD_WEEK1 if week_number <= 1 else WATER_WHEEL_GOLD_LATER


## R-715: Kriegsbeute -- nach einem Sieg 1–2 % der Anwerbekosten der getöteten Feinde: Summe Gold × Zufall 0,5–1,0 ×
## 0,02, davon ein zufälliger Anteil in einem Rohstoff, den eine der Kreaturen kostet (sonst irgendeinem), Holz/Erz zu
## 125, die übrigen zu 250 Gold je Einheit, der Rest in Gold [Exe: Kampf::f_00badfb0 aus CCombat::vslot55; 0,02 bei
## 0x00f4d45c = 0.02f, Geld in float32 zur Null; bestätigt: Emulation (r113_befaehigungen_karte, R-993); Rundung zur
## Null am laufenden Original unbestätigt (R169, R-997)]. `getoetet` = [{key, count}]. Liefert {rohstoff: menge,
## "gold": g} (leer ohne Beute). Bei Geld 0 würfelt das Original trotzdem beide Ganzzahlwürfe; der Port kehrt früh
## zurück (nur Zufallsverbrauch, kein Spielunterschied).
const BEUTE_ROHSTOFFE := ["wood", "ore", "mercury", "crystal", "sulfur", "gem"]
const BEUTE_DATEN := ["Wood", "Ore", "Mercury", "Crystal", "Sulfur", "Gem"]
const F := preload("res://rules/f32.gd")   ## float32 wie das Original, Rundung zur Null (R-998; Kriegsbeute R-993)
static func kriegsbeute(getoetet: Array, creatures: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var anwerb := 0
	var kandidaten: Array = []
	for e in getoetet:
		var cost = Dictionary(creatures.get(Rules_Armeestapel.von(e).key, {})).get("Cost", {})
		if not (cost is Dictionary): continue
		anwerb += Rules_Armeestapel.von(e).count * int(cost.get("Gold", 0))
		for i in BEUTE_DATEN.size():
			if int(cost.get(BEUTE_DATEN[i], 0)) > 0 and not kandidaten.has(i): kandidaten.append(i)
	if kandidaten.is_empty(): kandidaten = [0, 1, 2, 3, 4, 5]
	# R-993: Summe × (u × 0.02f) in float32 zur Null, abgeschnitten (cvtdq2ps, fmul, mulss, cvttss2si) -- ein
	# ganzzahliges Produkt liegt so um 1 Gold tiefer [Exe: Kampf::f_00badfb0; bestätigt: Emulation
	# (r113_befaehigungen_karte, 1140 Fälle, R-993)]
	var u := F.naechst(rng.randf_range(0.5, 1.0))
	var geld := F.trunc_i(F.mul(F.r(float(anwerb)), F.mul(u, F.naechst(0.02))))
	if geld <= 0: return {}
	var i: int = kandidaten[rng.randi_range(0, kandidaten.size() - 1)]
	var preis := 125 if i <= 1 else 250
	var menge := rng.randi_range(0, geld / preis)
	var aus := {"gold": geld - menge * preis}
	if menge > 0: aus[BEUTE_ROHSTOFFE[i]] = menge
	return aus
