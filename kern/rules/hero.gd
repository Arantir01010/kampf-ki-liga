## Rules_Hero – Heldenklassen, Primärattribute, Level-Up und Armee-Moral (reine Logik, keine Nodes).
##
## Quellen: mechanik_docs/20_helden_skills.md §1.1 [Daten: HeroClass.xdb / AoH], 00_kompendium.md §2.7
## (Moralberechnung pro Stack, Fan-Handbuch S. 313–314), 10_kampf.md §4.
class_name Rules_Hero
extends RefCounted

const STATS: Array[String] = ["attack", "defence", "spellpower", "knowledge"]
const STAT_DE := {"attack": "Angriff", "defence": "Verteidigung", "spellpower": "Zauberkraft", "knowledge": "Wissen"}

## Klasse -> {faction, start: [A, V, Z, W], mana, weights: [A, V, Z, W]} (20_helden_skills §1.1, AttributeProbs Summe 100).
const CLASSES := {
	"Knight":      {"de": "Ritter",       "faction": "Haven",      "start": [1, 2, 1, 1], "mana": 10, "weights": [30, 45, 10, 15]},
	"Ranger":      {"de": "Waldläufer",   "faction": "Preserve",   "start": [0, 2, 1, 2], "mana": 20, "weights": [15, 45, 10, 30]},
	"Wizard":      {"de": "Zauberer",     "faction": "Academy",    "start": [0, 0, 2, 3], "mana": 30, "weights": [10, 15, 30, 45]},
	"Warlock":     {"de": "Hexenmeister", "faction": "Dungeon",    "start": [1, 0, 3, 1], "mana": 10, "weights": [30, 10, 45, 15]},
	"Necromancer": {"de": "Nekromant",    "faction": "Necropolis", "start": [0, 1, 3, 1], "mana": 10, "weights": [10, 30, 45, 15]},
	"DemonLord":   {"de": "Dämonenfürst", "faction": "Inferno",    "start": [2, 0, 1, 2], "mana": 20, "weights": [45, 10, 15, 30]},
	"Runemage":    {"de": "Runenmagier",  "faction": "Dwarf",      "start": [0, 1, 2, 2], "mana": 20, "weights": [20, 30, 30, 20]},
	"Barbarian":   {"de": "Barbar",       "faction": "Orcs",       "start": [3, 0, 0, 1], "mana": 10, "weights": [45, 35, 5, 15]},
}

## Allianzen (00_kompendium §2.7): „Gut“ = Academy, Haven, Sylvan (Preserve), Fortress (Dwarf);
## „Böse“ = Dungeon, Inferno, Necropolis, Stronghold (Orcs); Neutrale sind mit allen verbündet.
const GOOD := ["Academy", "Haven", "Preserve", "Dwarf"]
const EVIL := ["Dungeon", "Inferno", "Necropolis", "Orcs"]

## Moral-Immunität (00_kompendium §2.7): Helden, Untote, Elementare, Mechanische, Kriegsmaschinen.
const MORALE_IMMUNE_ABILITIES := ["ABILITY_UNDEAD", "ABILITY_ELEMENTAL", "ABILITY_MECHANICAL"]


static func new_hero(name: String, cls: String = "Knight") -> Dictionary:
	var c: Dictionary = CLASSES.get(cls, CLASSES["Knight"])
	var s: Array = c.start
	return {"name": name, "class": cls, "level": 1, "xp": 0,
		"attack": int(s[0]), "defence": int(s[1]), "spellpower": int(s[2]), "knowledge": int(s[3]),
		"mana": int(c.mana), "luck": 0, "morale": 0}


static func faction_of(hero: Dictionary) -> String:
	return str(CLASSES.get(Rules_Held.von(hero).klasse_oder("Knight"), CLASSES["Knight"]).faction)


## Gewichteter Zufall über die Klassengewichte; liefert den erhöhten Attributnamen.
static func level_up_stat(hero: Dictionary, rng: RandomNumberGenerator) -> String:
	var h := Rules_Held.von(hero)                        # D-030
	var w: Array = CLASSES.get(h.klasse_oder("Knight"), CLASSES["Knight"]).weights
	var total := 0
	for x in w: total += int(x)
	var roll := rng.randi_range(0, total - 1)
	var acc := 0
	for i in range(STATS.size()):
		acc += int(w[i])
		if roll < acc:
			var st := STATS[i]
			# R-775: Zauberkraft wird zu Wissen, solange Wissen ≤ 2 ist und Zauberkraft + 1 das Vierfache des Wissens
			# überstiege [Exe: 0x00c21bf0 (Stufenaufstieg, Lernen); R126; bestätigt: Emulation R-993]
			if st == "spellpower" and h.knowledge <= 2 and h.spellpower + 1 > 4 * h.knowledge:
				st = "knowledge"
			h.set(st, int(h.get(st)) + 1)                # STATS: lauter Eigenschaften der Sicht (Stolperstein 143.1)
			return st
	h.set(STATS[0], int(h.get(STATS[0])) + 1)
	return STATS[0]


## Erfahrung hinzufügen; pro erreichtem Level genau ein Attribut +1 (20_helden_skills §1.1).
## Liefert die Level-Up-Ereignisse [{level, stat}].
static func add_xp(hero: Dictionary, xp: int, rng: RandomNumberGenerator) -> Array:
	var h := Rules_Held.von(hero)                        # D-030
	h.xp += xp
	var events := []
	var target := Rules_Experience.level_for_xp(h.xp)
	while h.level < target:
		h.level += 1
		var ev := {"level": h.level, "stat": level_up_stat(hero, rng)}
		# R-992: Meister der Runen (Inga) -- je neuer Stufe mit 25 % eine spontan gelernte Rune (Rules_Rassen).
		var rune := Rules_Rassen.zusatzrune_bei_aufstieg(hero, rng)
		if rune != "": ev["rune"] = rune
		events.append(ev)
	return events


static func is_good(f: String) -> bool: return GOOD.has(f)
static func is_evil(f: String) -> bool: return EVIL.has(f)
static func is_neutral_faction(f: String) -> bool: return not is_good(f) and not is_evil(f)

## Zwei Fraktionen verbündet? Neutrale mit allen.
static func allied(a: String, b: String) -> bool:
	if a == b or is_neutral_faction(a) or is_neutral_faction(b): return true
	return is_good(a) == is_good(b)


## Moral eines Stacks (00_kompendium §2.7, Fan-Handbuch S. 313–314):
##  1. Heldenmoral (Leadership/Artefakte/Orte) – hero.morale
##  2. Armee-Zusammensetzung (nur bei ≥ 2 Stacks), je Stapel: 1 Fraktion +1; 2 Fraktionen 0; ≥ 3 Fraktionen −1;
##     −1 dazu, wenn die Armee eine dem Stapel verfeindete Fraktion enthält. Neutrale sind eine eigene Fraktion,
##     mit allen verbündet [Fan-Messung: eigene Partie 23.09.2026, K-210; 10_kampf §4].
##  3. Stack ↔ Held: gleiche Fraktion +1; verbündet 0; verfeindet −2.
##  Die „Moral“ im Heldenfenster ist nur Regel 1; den Wert je Stapel zeigt die Kreaturinfo (K-210).
##  Sonderfälle: Bravery min +1; Untote/Elementare/Mechanische immer 0.
## army_factions: Fraktionen aller Stacks im Kampf; stack_faction: Fraktion des Stacks; stack_abilities: Abilities.
static func stack_morale(hero, army_factions: Array, stack_faction: String, stack_abilities: Array = []) -> int:
	for ab in MORALE_IMMUNE_ABILITIES:
		if stack_abilities.has(ab): return 0
	var m := 0
	if hero != null:
		m += Rules_Held.von(hero).morale
	m += composition_morale(army_factions, stack_faction)
	if hero != null:
		var hf := faction_of(hero)
		if stack_faction == hf: m += 1
		elif not allied(stack_faction, hf): m -= 2
	if stack_abilities.has("ABILITY_BRAVERY"): m = maxi(m, 1)
	return m


## Regel 2 (Armee-Zusammensetzung) für einen Stapel der Fraktion stack_faction; 0 bei weniger als 2 Stacks.
## Ohne stack_faction die Sicht der ganzen Armee: −1 dazu, sobald zwei Fraktionen verfeindet sind. Für Stapel mit
## Fraktion sind beide Sichten gleich -- nur ein neutraler Stapel hat nie einen Feind (K-210: Wolf neben Zuflucht und
## Festung 0 statt −1).
static func composition_morale(army_factions: Array, stack_faction: String = "") -> int:
	if army_factions.size() < 2: return 0
	var fs := []
	for f in army_factions:
		if not fs.has(str(f)): fs.append(str(f))
	if fs.size() <= 1: return 1
	var m := 0 if fs.size() == 2 else -1
	var feind := false
	for i in range(fs.size()):
		if stack_faction != "":
			if not allied(stack_faction, fs[i]): feind = true
		else:
			for j in range(i + 1, fs.size()):
				if not allied(fs[i], fs[j]): feind = true
	return m - 1 if feind else m
