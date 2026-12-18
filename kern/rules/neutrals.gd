## Rules_Neutrals – Verhalten neutraler Kreaturenstapel (Kampf / Beitritt / Flucht) und ihre Aufteilung im Kampf.
##
## Quelle: mechanik_docs/50_offene_fragen_geklaert.md §6 (Fan-Handbuch 3.0 S. 329–331), 40_wirtschaft §6.2.
##  1. Mut ∈ {ALWAYS_FIGHT, ALWAYS_JOIN, CAN_FLEE_JOIN}, Stimmung ∈ {friendly, aggressive, hostile, wild};
##     Standard (Skript-API CreateMonster): aggressive / CAN_FLEE_JOIN.
##  2. Stärke Neutrale = Σ Power × Anzahl. Spieler je Stack: Power × Anzahl × (1 + C·Moral) × (1 + C·Glück) × (1 + ΔIni/10),
##     C = 0,0173 (positiv) / 0,0833 (negativ) [Daten: DefaultStats.xdb; Exe: R62] – der Konflikt mit der
##     Handbuchzahl 0,0122 ist gegen das Handbuch entschieden (A-260): Daten und Code nennen beide 0,0833,
##     die KI ist also deutlich verlustscheuer als das Handbuch behauptet. Die Handbuchzahl steht als Zitat
##     in BAD_COEF_HANDBUCH. ΔIni = Initiative × Bonus-% (absolut). Der Held selbst geht nicht ein.
##     Beispiel: 100 Bauern (41), +5 Moral, +3 Glück, +10 % Ini → 41·100·1,0865·1,0519·1,08 = 5060.
##  3. Nur CAN_FLEE_JOIN [Exe: FUN_00d01950 0x00d01950; Logbuch R14, berichtigt R138; bestätigt: Emulation (r138_neutrale,
##     9530 Fälle, R-998); Schwelle und D bestätigt: R-280,
##     Original 07.10.2026 -- 100 freundliche Bauern, Schwelle ohne Diplomatie 226-234 eigene Bauern, mit 126-140]:
##     V = Stärke_Held / Stärke_Neutrale; K = 0,5/1,0/1,5/2,0 (freundlich/aggressiv/feindlich/wild; jede andere Stimmung
##     1,5, Default-Zweig) − 0,2·D mit
##     **D = 0 ohne Diplomatie, 1 mit, 2 mit Diplomatie und Krone der Führerschaft** (die Krone allein zählt nicht).
##     Wurf H je Monster fest (im Original H = mix(Startwert), Startwert = adler32(0x12345678, [Weltwert, x, y, Ebene]) + 16
##     aus FUN_00b4e4c0; der Port zieht H einmal je Monster): r = 40 + H mod 61, Obergrenze O = (r/10)·K (4·K … 10·K in
##     Zehnteln), untere Schwelle O − **3/K**. K, O und O − 3/K rechnet das Original in einfacher Genauigkeit, zur Null
##     gerundet; `mood_coef` und `thresholds` ebenso (R-998), sonst fiele V genau auf einer Grenze anders aus.
##     V ≥ O → Flucht oder Gratisbeitritt; O − 3/K ≤ V < O → Kampf oder Beitritt
##     gegen Gold; darunter Kampf. V trägt zusätzlich den Courtier-Faktor `× (1 + Truppenzahl · c)`; c liegt im
##     Courtier-Block der Konstantentabelle (Offset 0x928), sein Wert ist [unbekannt] – parametrisiert, Vorgabe 0.
##  4. Beitrittschance [Exe: FUN_00d0cc10 0x00d0cc10; R138]: Basis 10/5/0/−5 % + 5 gleiche Gesinnung + 5 gleiche Stadt
##     (je nur, wenn alle Neutralenstapel sie teilen und sie zum Helden passt) + ⌊5·n_gleich / n_Stapel⌋ (Stapel, deren Typ
##     in der Armee steht) + ⌊5·n_aufgewertet / n_Stapel⌋ + 10·D + 20 Spezialisierung (alle Stapel eine Grundkreatur).
##     Wurf w = 1 + H mod 100 mit demselben H; Beitritt bei w ≤ Chance.
##     Preis = Kosten aller Stapel × (3 − D) — 3×, 2×, mit Krone 1×; Woche der Diplomatie (Nr. 50): gratis.
##  6. Aufteilung im Kampf [Exe: FUN_00cffc20 0x00cffc20; R138]: nur ein einzelner Stapel wird geteilt. Grundzahl 4 (V < 0,5),
##     3 (V < 1), sonst 2; Wurf 1…100: ≤ 30 −1, ≥ 70 +1 (höchstens 4), sonst gleich; höchstens Anzahl, mindestens 1.
##     Die ersten (Anzahl mod n) Stapel bekommen einen mehr. Ab 3 Stapeln zu 49 % Aufwertung aller mittleren Stapel.
##  8. EP beim Ziehenlassen [Exe: NWorld::CMonsterFleeCmd::vslot7 0x00b2b6b0; R138, wahrscheinlich]: ⌊Σ(Exp·Anzahl)/2⌋ ×
##     Schwierigkeitsfaktor der Neutralen. Die Verfolgung ist ein gewöhnlicher Kampf [Deutung: volle EP].
class_name Rules_Neutrals
extends RefCounted

const F := preload("res://rules/f32.gd")   ## float32 wie das Original, Rundung zur Null (R-998)
const MOODS: Array[String] = ["friendly", "aggressive", "hostile", "wild"]
const MOOD_DE := {"friendly": "freundlich", "aggressive": "aggressiv", "hostile": "feindlich", "wild": "wild"}
const MOOD_K := {"friendly": 0.5, "aggressive": 1.0, "hostile": 1.5, "wild": 2.0}
## Jede andere Stimmung (außerhalb 0…3, auch negativ): Default-Zweig der Sprungtabelle 0xd0220c -> [0xf533e4] = 1,5,
## der Vergleich `ja` ist vorzeichenlos [Exe: FUN_00d01950 0x00d01950; bestätigt: Emulation (r138_neutrale, 336 Fälle,
## R-998)]. Im Port: eine Stimmung, die keiner der vier Namen ist (etwa ein unbekannter MONSTER_MOOD_-Wert im Kartenskript).
const MOOD_K_UNGUELTIG := 1.5
const MOOD_BASE_CHANCE := {"friendly": 10, "aggressive": 5, "hostile": 0, "wild": -5}
## −0,2 **je Diplomatie-Stufe** D (0, 1 mit Diplomatie, 2 mit Krone) [Exe: FUN_00d01950 0x00d01950; bestätigt: R-280 --
## die Schwelle sinkt mit Diplomatie auf 0,54-0,62 (Rechnung 0,3/0,5 = 0,6)] (R14, R138).
const DIPLOMACY_K_PER_LEVEL := -0.2
const GOOD_COEF := 0.0173
## Negative Moral/Glück: 0,0833 [Daten: DefaultStats.xdb CreatureBadMoraleCoef; Exe: R62; unbestätigt].
const BAD_COEF := 0.0833
## Die Handbuchzahl, gegen die entschieden wurde – nur als Zitat [Fan-Handbuch 3.0 S. 329].
const BAD_COEF_HANDBUCH := 0.0122
const DIPLOMACY_PERK := "HERO_SKILL_DIPLOMACY"
const LEADERSHIP_SKILL := "HERO_SKILL_LEADERSHIP"
## Krone der Führerschaft: hebt D von 1 auf 2 -- nur zusammen mit Diplomatie (Held-vslot 0x310) [Exe: R138].
const CROWN_OF_LEADER := "CROWN_OF_LEADER"
const PRICE_MULT := 3                  ## Preisfaktor 3 − D [Exe: FUN_00d01950, R138; bestätigt: Emulation (r138_neutrale, 288 Fälle, R-998)]
const FLEE_XP_MULT := 0.5              ## EP beim Ziehenlassen [Exe: CMonsterFleeCmd::vslot7, R138]
const OUTCOME_DE := {"fight": "Kampf", "join_gold": "Beitritt gegen Gold", "join_free": "Gratisbeitritt", "flee": "Flucht"}

## Stärke eines Stapels der Spielerarmee (Punkt 2). initiative_pct: Initiativebonus in Prozent (Artefakte).
static func stack_strength(power: int, count: int, morale: int, luck: int, initiative: float = 0.0, initiative_pct: float = 0.0) -> float:
	var s := float(power) * count
	s *= 1.0 + (GOOD_COEF if morale >= 0 else BAD_COEF) * morale
	s *= 1.0 + (GOOD_COEF if luck >= 0 else BAD_COEF) * luck
	s *= 1.0 + (initiative * initiative_pct / 100.0) / 10.0
	return s

## Stärke der Heldenarmee: army = [{key, count}], creatures = creatures.json; morale/luck/initiative_pct aus hero_effective.
static func army_strength(army: Array, creatures: Dictionary, morale: int = 0, luck: int = 0, initiative_pct: float = 0.0) -> float:
	var total := 0.0
	for s in army:
		var c: Dictionary = creatures.get(Rules_Armeestapel.von(s).key, {})
		total += stack_strength(int(c.get("Power", 0)), Rules_Armeestapel.von(s).count, morale, luck, float(c.get("Initiative", 10)), initiative_pct)
	return total

## Stärke der Neutralen (Σ Power × Anzahl).
static func neutral_strength(stacks: Array, creatures: Dictionary) -> float:
	var total := 0.0
	for s in stacks: total += float(creatures.get(Rules_Armeestapel.von(s).key, {}).get("Power", 0)) * Rules_Armeestapel.von(s).count
	return total

## Stimmungskoeffizient K, um 0,2 je Diplomatie-Stufe gesenkt (R14). Stufe 0 = keine Diplomatie. Wie das Original in
## einfacher Genauigkeit zur Null: K = K0 − f32(D · 0,2f) (cvtdq2ps, mulss [0xf4bb1c], subss; 0xd01b4c-0xd01b5f), bei
## D ≤ 0 bleibt K0 [Exe: FUN_00d01950 0x00d01950; bestätigt: Emulation (r138_neutrale, 2902 + 336 Fälle, R-998)].
static func mood_coef(mood: String, diplomacy_level: int = 0) -> float:
	var k := float(MOOD_K.get(mood, MOOD_K_UNGUELTIG))
	if diplomacy_level > 0:
		k = F.sub(k, F.mul(float(diplomacy_level), F.naechst(-DIPLOMACY_K_PER_LEVEL)))
	return k

## D des Helden [Exe: FUN_00d01950, R138; bestätigt: Emulation (r138_neutrale, R-998)]: 0 ohne Diplomatie, 1 mit, 2 mit Diplomatie und Krone der Führerschaft.
static func diplomacy_level(hero) -> int:
	if hero == null or not Rules_Skills.has_perk(hero, DIPLOMACY_PERK): return 0
	return 2 if Rules_Artifacts.equipped(hero).has(CROWN_OF_LEADER) else 1

## Untere Schwelle und Obergrenze (Punkt 3). `wurf` = H (≥ 0, fest je Monster); ohne ihn zieht `rng` einen.
static func thresholds(mood: String, diplomacy_level: int, rng: RandomNumberGenerator, wurf: int = -1) -> Dictionary:
	var k := mood_coef(mood, diplomacy_level)
	var h := wurf if wurf >= 0 else int(rng.randi())
	# float32 zur Null wie FUN_00d01950: O = f32(f32(r / 10f) · K) (0xd01bbd-0xd01bcc), U = f32(O − f32(3f / K))
	# (0xd01d61-0xd01d6f) [bestätigt: Emulation (r138_neutrale, 2902 Gleichstände, R-998)]. V bleibt double: gegen
	# float32-Grenzen entscheidet `V < Grenze` für V ≥ 0 genauso wie V in float32 zur Null.
	var o := F.mul(F.div(float(40 + h % 61), 10.0), k)
	return {"threshold": F.sub(o, F.div(3.0, k)), "limit": o, "k": k}

## Beitrittschance in Prozent (Punkt 4). ctx: {same_alignment, same_faction, same_creature, upgraded_in_army, diplomacy,
## specialization} (bool).
## A-710: anteilige Boni `gleich_bonus`/`aufgewertet_bonus` und `dipl_stufe` (D) aus join_context gehen vor den Schaltern.
static func join_chance(mood: String, ctx: Dictionary) -> int:
	var p := int(MOOD_BASE_CHANCE.get(mood, 5))
	if ctx.get("same_alignment", false): p += 5
	if ctx.get("same_faction", false): p += 5
	if ctx.has("gleich_bonus"): p += int(ctx.gleich_bonus)
	elif ctx.get("same_creature", false): p += 5
	if ctx.has("aufgewertet_bonus"): p += int(ctx.aufgewertet_bonus)
	elif ctx.get("upgraded_in_army", false): p += 5
	if ctx.has("dipl_stufe"): p += 10 * int(ctx.dipl_stufe)
	elif ctx.get("diplomacy", false): p += 20 if ctx.get("crown", false) else 10
	if ctx.get("specialization", false): p += 20
	return p

## Preis eines bezahlten Beitritts: Anwerbepreis × (3 − D); alle Kostenarten der Kreatur [Exe: R138].
static func join_price(stacks: Array, creatures: Dictionary, diplomacy_level: int) -> Dictionary:
	var mult := maxi(0, PRICE_MULT - clampi(diplomacy_level, 0, 2))
	var out := {}
	for s in stacks:
		var cost: Dictionary = creatures.get(Rules_Armeestapel.von(s).key, {}).get("Cost", {})
		for k in cost:
			var v := int(cost[k]) * Rules_Armeestapel.von(s).count * mult
			if v > 0: out[str(k).to_lower()] = int(out.get(str(k).to_lower(), 0)) + v
	return out

## Kontext für join_chance aus Held, Armee und Neutralen ableiten.
static func join_context(hero, army: Array, stacks: Array, creatures: Dictionary, diplomacy: bool) -> Dictionary:
	var ctx := {"diplomacy": diplomacy,
		"crown": hero != null and Rules_Artifacts.equipped(hero).has(CROWN_OF_LEADER)}
	ctx["dipl_stufe"] = diplomacy_level(hero) if hero != null else (1 if diplomacy else 0)
	if stacks.is_empty(): return ctx
	# A-710 [Exe: FUN_00d0cc10, R138]: Gesinnung und Stadt nur, wenn alle Stapel sie teilen; Typ und Aufwertung anteilig
	var hfaction := Rules_Hero.faction_of(hero) if hero != null else ""
	var alle_fraktion := hfaction != ""
	var alle_gesinnung := hfaction != ""
	var gleich := 0; var aufgew := 0
	var basis0 := _base_id(Rules_Armeestapel.von(stacks[0]).key, creatures)
	var eine_basis := true
	for st in stacks:
		var nkey := Rules_Armeestapel.von(st).key
		var nfaction := str(Dictionary(creatures.get(nkey, {})).get("_faction", "Neutrals"))
		if nfaction != hfaction: alle_fraktion = false
		if Rules_Hero.is_neutral_faction(nfaction) or not (nfaction == hfaction or Rules_Hero.allied(nfaction, hfaction)): alle_gesinnung = false
		var base_id := _base_id(nkey, creatures)
		if base_id != basis0: eine_basis = false
		var same := false; var upg := false
		for s in army:
			var k := Rules_Armeestapel.von(s).key
			if k == nkey: same = true
			elif _base_id(k, creatures) == base_id and bool(creatures.get(k, {}).get("Upgrade", false)): upg = true
		if same: gleich += 1
		if upg: aufgew += 1
	ctx["same_faction"] = alle_fraktion
	ctx["same_alignment"] = alle_gesinnung
	ctx["same_creature"] = gleich > 0
	ctx["upgraded_in_army"] = aufgew > 0
	ctx["gleich_bonus"] = int(5 * gleich / stacks.size())
	ctx["aufgewertet_bonus"] = int(5 * aufgew / stacks.size())
	var spec := Rules_Held.von(hero).specialization if hero != null else ""
	var sc: Array = Rules_Modifiers.SPECIALIZATIONS.get(spec, {}).get("creatures", [])
	ctx["specialization"] = eine_basis and sc.has(Rules_Armeestapel.von(stacks[0]).key)
	# R-992: Goldene Stimme (Rolf) und Fuerst des Todes (Markal) -- Stufe und Schalter fuer `decide` und `todesfuerst_kuerzen`.
	if hero != null:
		ctx["stufe"] = maxi(1, Rules_Held.von(hero).level)
		ctx["goldene_stimme"] = spec == "GoldenTongue"
		ctx["todesfuerst"] = spec == "DeathLord" and alle_untot(stacks, creatures)
		if bool(ctx.todesfuerst): ctx["todesfuerst_anteil"] = todesfuerst_anteil(Rules_Held.von(hero).level)
	return ctx

## R-992: Fuerst des Todes (Markal): „Alle neutralen, untoten Kreaturen schliessen sich dem Helden an. Die Anzahl der sich
## anschliessenden Einheiten betraegt 50 % der urspruenglichen Menge + 2 % pro Heldenstufe“ [Daten-Text: h5-texts
## Text/Game/Heroes/Specializations/Necropolis/Heir_of_Undeath/Description.txt; Zahlen SPEZ_FAN.DeathLord]. Hoechstens 1.
static func todesfuerst_anteil(level: int) -> float:
	var d = Rules_Modifiers.SPEZ_FAN.DeathLord
	return minf(1.0, float(d.beitritt_basis) + float(d.beitritt_je_stufe) * float(maxi(1, level)))

## Sind alle Stapel untot (ABILITY_UNDEAD der Kreatur [Daten: creatures.json])?
static func alle_untot(stacks: Array, creatures: Dictionary) -> bool:
	if stacks.is_empty(): return false
	for st in stacks:
		var ab = Dictionary(creatures.get(Rules_Armeestapel.von(st).key, {})).get("Abilities", [])
		if not (ab is Array and (ab as Array).has("ABILITY_UNDEAD")): return false
	return true

## _id der Basiskreatur (Upgrades → BaseCreature ohne CREATURE_-Präfix, ohne Unterstriche, klein).
static func _base_id(key: String, creatures: Dictionary) -> String:
	var c: Dictionary = creatures.get(key, {})
	var base := str(c.get("BaseCreature", "CREATURE_UNKNOWN"))
	if base != "CREATURE_UNKNOWN" and bool(c.get("Upgrade", false)):
		return base.replace("CREATURE_", "").replace("_", "").to_lower()
	return str(c.get("_id", key)).replace("_", "").to_lower()

## Entscheidung (Punkte 1–4). Liefert {outcome: fight|join_gold|join_free|flee, ratio, threshold, limit, chance, roll, price}.
## courage: "ALWAYS_FIGHT" | "ALWAYS_JOIN" | "CAN_FLEE_JOIN"; week_join_free: Woche der Diplomatie.
## `diplomacy_lvl`: Stufe nach R14 (0 = keine). `courtier_per_creature` × `hero_troop_count` ist der
## Courtier-Faktor auf V (R14); der Wert der Konstante 0x928 ist [unbekannt], Vorgabe 0 = ohne Wirkung.
static func decide(hero_strength: float, neutral_str: float, mood: String, courage: String, chance: int,
		rng: RandomNumberGenerator, diplomacy_lvl: int = 0, week_join_free: bool = false,
		courtier_per_creature: float = 0.0, hero_troop_count: int = 0, wurf: int = -1, ctx: Dictionary = {}) -> Dictionary:
	var out := {"outcome": "fight", "ratio": 0.0, "threshold": 0.0, "limit": 0.0, "chance": chance, "roll": -1}
	if courage == "ALWAYS_FIGHT": return out
	if courage == "ALWAYS_JOIN": out.outcome = "join_free"; return out
	# R-992: Fuerst des Todes -- untote Neutrale treten sicher und kostenlos bei [Daten-Text]; die Menge kuerzt
	# `todesfuerst_kuerzen` beim Beitritt. `ctx` ist der Beitrittskontext aus `join_context` (leer: wie bisher).
	if bool(ctx.get("todesfuerst", false)):
		out.outcome = "join_free"
		out["anteil"] = float(ctx.get("todesfuerst_anteil", 1.0))
		return out
	var ratio := hero_strength / neutral_str if neutral_str > 0.0 else INF
	if courtier_per_creature > 0.0 and hero_troop_count > 0 and ratio < INF:
		ratio *= 1.0 + float(hero_troop_count) * courtier_per_creature
	# R-992: Goldene Stimme (Rolf, HERO_SPEC_COURTIER 59): V × (1 + 0,1·L) [Exe: FUN_00d01950 rechnet bei Spezialisierung 59
	# V·(Held-Slot 0x20 · [Konstanten+0x928] + 1), R138/R14; Deutung: Slot 0x20 = Heldenstufe, +0x928 =
	# Courtier_DiplomacyBonusPerLevel 0,1 -- Annahme am Datennamen, unbestaetigt]. Spieltext: „Die Wahrscheinlichkeit, dass
	# sich diesem Helden neutrale Kreaturen anschliessen, ist groesser“ [Daten-Text: a1-texts Fortress/Courtier]; der zweite
	# Satz (Gold und Rohstoffe bei Siegen) ist Kriegsbeute (Rules_Flucht.beute, 0x3b dort). Die aeltere Lesart „Truppenzahl · c“
	# bleibt als Parameter courtier_per_creature, Vorgabe 0.
	if bool(ctx.get("goldene_stimme", false)) and ratio < INF:
		ratio *= 1.0 + float(Rules_Modifiers.SPEZ_DATEN.GoldenTongue.diplomatie_je_stufe) * float(int(ctx.get("stufe", 1)))
	# A-710: ein Wurf H für Schwelle und Beitritt [Exe: FUN_00b4e610, R138; bestätigt: Emulation (r138_neutrale, 2842 Würfe,
	# 9530 Fälle, R-998)] -- `wurf` fest je Monster, sonst frisch
	var h := wurf if wurf >= 0 else int(rng.randi())
	var th := thresholds(mood, diplomacy_lvl, rng, h)
	out.ratio = ratio; out.threshold = th.threshold; out.limit = th.limit
	if ratio < th.threshold: return out
	var roll := 1 + h % 100
	out.roll = roll
	var joins := roll <= chance
	if ratio < th.limit:
		out.outcome = ("join_free" if week_join_free else "join_gold") if joins else "fight"
	else:
		out.outcome = "join_free" if joins else "flee"
	return out

## Aufteilung eines Neutralenstapels im Kampf (Punkt 6). upgrade_key = aufgewertete Variante ("" = keine).
## Liefert [{key, count}]; die Summe der Anzahlen bleibt erhalten.
## A-710 [Exe: FUN_00cffc20, R138]: Würfe 1…100; −1 bei ≤ 30, +1 (bis 4) bei ≥ 70; die ersten (Anzahl mod n) Stapel
## einen mehr; ab 3 Stapeln bei Wurf < 50 alle mittleren Stapel aufgewertet.
static func split_stacks(key: String, count: int, ratio: float, rng: RandomNumberGenerator, upgrade_key: String = "") -> Array:
	var n := 4 if ratio < 0.5 else (3 if ratio < 1.0 else 2)
	var w := rng.randi_range(1, 100)
	if w <= 30: n -= 1
	elif w >= 70: n = mini(n + 1, 4)
	n = maxi(1, mini(n, count))
	var mitte := n >= 3 and upgrade_key != "" and rng.randi_range(1, 100) < 50
	var out := []
	for i in range(n):
		var c := int(count / n) + (1 if i < count % n else 0)
		out.append({"key": upgrade_key if mitte and i > 0 and i < n - 1 else key, "count": c})
	return out

## Beschreibung der Aufteilung für Logs/Tests.
static func outcome_de(outcome: String) -> String: return str(OUTCOME_DE.get(outcome, outcome))


# ------------------------------------------------------------------- Schnellinfo (U-330)
## Mengenwort einer Wache in der Schnellinfo (Rechtsklick): „Viele“ statt der Zahl. Wortlaut [Daten: texts
## Text/Game/HeroStrings/NeutralCounts/*]; Grenzen [Fan-Messung: Fan-Handbuch S. 299 – Few 1–4, Several 5–9, Pack 10–19,
## Lots 20–49, Horde 50–99, Throng 100–249, Swarm 250–499, Zounds 500–999, Legion 1000+]. Probe am Original: 37
## Harpunierer = „Viele“ (I-430, h_0538).
const MENGENWOERTER := [[1000, "Legion"], [500, "Fülle"], [250, "Armee"], [100, "Schar"], [50, "Horde"], [20, "Viele"],
	[10, "Trupp"], [5, "Einige"], [1, "Wenig"]]

static func mengenwort(anzahl: int) -> String:
	for m in MENGENWOERTER:
		if anzahl >= int(m[0]): return str(m[1])
	return ""


## Gefahrenstufe einer Wache gegen die Armee des Betrachters: 0 Niedrig … 4 Tödlich [Daten: texts UI/Tooltips/
## MonsterTooltip/danger_level_0…4; Exe: fünf Stufen ARMY_DANGER_VERY_LOW … _NO_CHANCE, R40]. Die Einstufung selbst ist
## im Dekompilat nicht gefunden (R40). Der Port teilt das Stärkeverhältnis V = eigene Armee / Wache (beide wie bei der
## Beitrittsentscheidung, §2) in Stufen, die sich je Stufe halbieren: V ≥ 3 Niedrig, ≥ 1,5 Mäßig, ≥ 0,75
## Herausfordernd, ≥ 0,375 Hoch, darunter Tödlich [Annahme]. Die Grenzen treffen alle vier Messungen am Original
## (I-430, 81_hotseat_nacht): 26 Skelette, 25 Zombies, 2 Gespenster gegen 37 Harpunierer V 0,92 „Herausfordernd“;
## 8 Späher, 3 Blutjungfern gegen eine Horde Gremlinsaboteure (50–73) „Hoch“; 51 Bauern, 7 Bogenschützen, 1 Soldat
## und zwei Tage später 75 Bauern, 26 Bogenschützen gegen dieselben „Viele“ Elementargargoyles „Herausfordernd“ bzw.
## „Mäßig“ (bei 20–24 Gargoyles). Held, Moral und Glück bleiben hier außen vor [Annahme].
const GEFAHR_DE := ["Niedrig", "Mäßig", "Herausfordernd", "Hoch", "Tödlich"]
const GEFAHR_UNBEKANNT := "Unvorhersehbar"            ## [Daten: MonsterTooltip/unknown.txt] – ohne eigene Armee
const GEFAHR_GRENZEN := [3.0, 1.5, 0.75, 0.375]

static func gefahrenstufe(eigen: float, wache: float) -> int:
	var v := eigen / wache if wache > 0.0 else 1e9
	for i in GEFAHR_GRENZEN.size():
		if v >= float(GEFAHR_GRENZEN[i]): return i
	return GEFAHR_GRENZEN.size()

## Wortlaut der Stufe; ohne eigene Armee „Unvorhersehbar“.
static func gefahr_text(eigen: float, wache: float) -> String:
	if eigen <= 0.0: return GEFAHR_UNBEKANNT
	return str(GEFAHR_DE[gefahrenstufe(eigen, wache)])


## R-715: Herold des Todes -- Neutrale, die sich anschließen, werden Untote derselben Stufe und Ausbaustufe; die Zahl
## bleibt. Untote und Elementare bleiben, ebenso Stufen außerhalb 1..7 [Exe: FUN_00d014e0, FUN_00abb8c0, Tabelle
## 0x0109091c]. Ausbaustufe: 0 für die Grundkreatur, sonst die Stelle in der Upgrades-Liste ihrer Grundkreatur.
const HEROLD_TABELLE := [
	["Necropolis/Skeleton", "Necropolis/Skeleton_Archer", "Necropolis/3rd/SkeletonWarrior"],
	["Necropolis/Walking_Dead", "Necropolis/Zombie", "Necropolis/3rd/DiseaseZombie"],
	["Necropolis/Manes", "Necropolis/Ghosts", "Necropolis/3rd/Poltergeist"],
	["Necropolis/Vampire", "Necropolis/Vampire_Lord", "Necropolis/3rd/Nosferatu"],
	["Necropolis/Lich", "Necropolis/Demilich", "Necropolis/3rd/LichMaster"],
	["Necropolis/Wight", "Necropolis/Wraith", "Necropolis/3rd/Banshee"],
	["Necropolis/Bone_Dragon", "Necropolis/Shadow_Dragon", "Necropolis/3rd/HorrorDragon"]]

static func herold_kreatur(key: String, creatures: Dictionary) -> String:
	var d: Dictionary = creatures.get(key, {})
	if d.is_empty(): return key
	var ab: Array = d.get("Abilities", []) if d.get("Abilities") is Array else []
	if ab.has("ABILITY_UNDEAD") or ab.has("ABILITY_ELEMENTAL"): return key
	var stufe := int(d.get("CreatureTier", 0))
	if stufe < 1 or stufe > 7: return key
	var idx := 0
	var basis := str(d.get("BaseCreature", ""))
	if basis != "" and basis != "CREATURE_UNKNOWN":
		var bd: Dictionary = creatures.get(Rules_Kreaturkennung.schluessel(basis), {})
		var ups: Array = bd.get("Upgrades", []) if bd.get("Upgrades") is Array else []
		# R-993: Spalte = Stelle in der Ausbauliste + 1; fehlt die Kreatur dort (Liste leer oder ohne sie), Spalte 0 =
		# die Grundform [Exe: FUN_00abb8c0; bestätigt: Emulation (r113_befaehigungen_karte, R-993)]. Ab der dritten Stelle
		# liest das Original ungeklemmt in die nächste Stufe (bei Stufe 7: -1); in den Spieldaten nie (höchstens zwei
		# Ausbauten) -- der Port klemmt dort auf Spalte 2 [Annahme: Überlauf bewusst nicht nachgebaut, R-993].
		var pos := ups.find(Rules_Kreaturkennung.kennung(key))
		idx = mini(pos + 1, 2) if pos >= 0 else 0
	return str(HEROLD_TABELLE[stufe - 1][idx])

static func herold_umwandeln(stapel: Array, held, creatures: Dictionary) -> Array:
	if not Rules_Skills.wirkt(held, "HERO_SKILL_HERALD_OF_DEATH"): return todesfuerst_kuerzen(stapel, held, creatures)
	var aus: Array = []
	for s in stapel:
		var e: Dictionary = (s as Dictionary).duplicate()
		Rules_Armeestapel.von(e).key = herold_kreatur(Rules_Armeestapel.von(e).key, creatures)
		aus.append(e)
	return todesfuerst_kuerzen(aus, held, creatures)

## R-992: Fuerst des Todes -- beim Beitritt untoter Neutraler bleibt je Stapel der Anteil 50 % + 2 %·L der urspruenglichen
## Menge, abgerundet, mindestens 1 [Daten-Text, Rundung Annahme]. Der Beitrittsweg der Karte (Kingdom._monster_answer)
## laeuft ueber `herold_umwandeln`, deshalb haengt es dort. Andere Helden oder nicht nur Untote: unveraendert.
static func todesfuerst_kuerzen(stapel: Array, held, creatures: Dictionary) -> Array:
	if held == null or Rules_Held.von(held).specialization != "DeathLord" or not alle_untot(stapel, creatures): return stapel
	var anteil := todesfuerst_anteil(Rules_Held.von(held).level)
	var aus: Array = []
	for s in stapel:
		var e: Dictionary = (s as Dictionary).duplicate()
		var st := Rules_Armeestapel.von(e)
		st.count = maxi(1, int(floor(float(st.count) * anteil)))
		aus.append(e)
	return aus
