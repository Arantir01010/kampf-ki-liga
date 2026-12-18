## Rules_ATB – initiative / ATB queue of HoMM5 TotE 3.1 (pure logic, deterministic given an RNG).
##
## Sources: mechanik_docs/00_kompendium.md §2.2 & §2.7, 10_kampf.md §2 (pseudocode) & §4.
## Model: every unit has atb ∈ [0,1]; d(atb)/dt = initiative/10; a unit acts when atb ≥ 1.
class_name Rules_ATB
extends RefCounted

# ---------------------------------------------------------------------------
# Constants
# ---------------------------------------------------------------------------

## Time unit: one "turn" of an initiative-10 unit.  [Fan-Messung: Fan-Handbuch S. 309] (00_kompendium §2.2)
const BASE_INITIATIVE: float = 10.0
## Random start offset per unit: atb := random[0, 0.25]. Exe constant 0x3E800000 = 0.25.  [Fan-Messung: CH "No random ATB patch"] (10_kampf §2)
const START_RANDOM_MAX: float = 0.25
## Swift Mind: hero starts in [0.25, 0.5].  [Fan-Messung: Fan-Handbuch S. 310]
const SWIFT_MIND_START_MIN: float = 0.25
const SWIFT_MIND_START_MAX: float = 0.5
## Wait: atb := 0.5 (half cycle).  [offiziell S. 23; Fan-Handbuch S. 309]
const WAIT_ATB: float = 0.5
## Good morale: atb := 0.5 after the action; bad morale: atb := 0.5 and the action is lost.  [Fan-Messung: Fan-Handbuch S. 313; HC 21702]
const MORALE_ATB: float = 0.5
## Defend: atb := 0, +30 % defence until next action.  [offiziell S. 24]
const DEFEND_ATB: float = 0.0
## Hero: fixed initiative 10; after a spell atb := 0 / 0.1 / 0.2 / 0.3 for none/Basic/Advanced/Expert Sorcery. [Fan-Handbuch S. 309–310]
const HERO_INITIATIVE: float = 10.0
const HERO_SPELL_ATB_BY_SORCERY: Array[float] = [0.0, 0.1, 0.2, 0.3]
## Mass spells of the "Master of …" perks: atb := 0.5 regardless of Sorcery.  [Fan-Handbuch S. 310]
const HERO_MASS_SPELL_ATB: float = 0.5
## Hero attack / ability: atb := 0 (Sorcery does not apply).  [Fan-Handbuch S. 310]
const HERO_ATTACK_ATB: float = 0.0
## Mark of the Wizard/Damned/Necromancer, Retaliation Strike: atb := 0.5.  [Fan-Handbuch S. 310]
const HERO_MARK_ATB: float = 0.5
## Morale chance: 10 % per point, cap 50 %.  [Fan-Messung: Fan-Handbuch S. 313]
## Der Wurf selbst ist im Original ganzzahlig -- `Rand(1,100) < 10*M`, also wirksam
## 9/19/29/39/49 % fuer Moral +-1..5. Die Rechnung steht in `Rules_Damage.morale_roll_hits`,
## damit Kampf und Zeitstrahl denselben Wurf benutzen.
## [Exe: Regeln::MoralWurfGut 0x00b5f360; bestaetigt: Emulation (r1_moral, 3006 Faelle, R-998)] (Logbuch R1, Aufgabe K-310)
const MORALE_CHANCE_PER_POINT: float = 0.10
const MORALE_CHANCE_CAP: float = 0.50
## Simulation guard.
const MAX_TICKS: int = 100000

## R10 (K-320): `SetATB` schreibt `min(Wert, 1,25)` -- der Zeitstrahl ist bei **1,25**
## gedeckelt, nicht bei 1,0. Das ist keine Feinheit: `advance_to_next` nimmt bei mehreren
## Bereiten den **hoechsten** Wert, also handelt ein auf 1,25 gehobener Stapel vor einem,
## der genau bei 1,0 steht. [Exe: Kampf::f_00b5ed60 -> ATB::f_00c46b60; bestaetigt: Emulation (r10_atb, 258 Faelle, R-998)]
const ATB_DECKEL: float = 1.25

## Geistesgegenwart (Runenmagier): ATB + 0,25 gegen denselben Deckel.
## `[Daten: HERO_SKILL_QUICKNESS_OF_MIND in data/skills.json]`,
## `[Exe: Konst::f_00dad510, Runemage/QuicknessOfMind_InitiativeBonus 0,25; unbestaetigt]`.
## **Wann** der Aufschlag faellt, steht nicht im Befund -- deshalb nur die Rechnung, kein
## Aufrufer (siehe Aufgabentext K-320).
const QUICKNESS_OF_MIND_ATB: float = 0.25
const QUICKNESS_OF_MIND_PERK := "HERO_SKILL_QUICKNESS_OF_MIND"

## Jaeger-Satz (R10): nach einem **Schuss** bleibt der ATB nicht auf 0, sondern wird auf
## `max(0, 1 - (1 - ATB)*(100 - p)/100)` gehoben. `p` = `shooter_atb_loss_pct` des Satzes
## `archers_dream` bei zwei Teilen, **30** `[Daten: data/artifacts.json]` -- dieselbe Zahl,
## die der Befund als `Hunters_2_ShootersATBLessPercents` liest. Mit ATB 0 startet der
## Schuetze damit bei 0,3. [Exe: Regeln::Angriff_Befehl 0x00bbbe40; unbestaetigt]
static func schuetzen_atb(atb_wert: float, verlust_pct: float) -> float:
	if verlust_pct <= 0.0: return atb_wert
	return maxf(0.0, 1.0 - (1.0 - atb_wert) * (100.0 - verlust_pct) / 100.0)


# ---------------------------------------------------------------------------
# Combatant record
# ---------------------------------------------------------------------------

class Combatant:
	var id: String
	var side: int = 0
	var initiative: float = 10.0   ## current effective initiative (float; decimals preserved)
	var atb: float = 0.0
	var morale: int = 0
	var is_hero: bool = false
	var morale_immune: bool = false  ## heroes, undead, elementals, mechanical, war machines
	## Kriegsmaschine oder Belagerungsturm. Handelt wie eine Einheit, zaehlt aber
	## nicht fuer den Sieg: "Sieg = letzte gegnerische EINHEIT vernichtet
	## (Kriegsmaschinen zaehlen nicht)" -- 10_kampf 11. Ohne diese Unterscheidung
	## waere eine Belagerung nie zu gewinnen, solange noch ein Turm steht.
	var is_maschine: bool = false
	var frozen: bool = false         ## Master of Ice etc.: atb does not advance
	var alive: bool = true
	var defending: bool = false      ## +30 % defence until next action
	var has_acted: bool = false      ## good morale only after the first own action
	var waited_this_cycle: bool = false
	var actions: int = 0

	func speed_factor() -> float:
		return initiative / BASE_INITIATIVE


# ---------------------------------------------------------------------------
# State
# ---------------------------------------------------------------------------

var combatants: Array[Combatant] = []
var time: float = 0.0            ## elapsed time in initiative-10 turns
var rng: RandomNumberGenerator
var log: Array[Dictionary] = []  ## events: {"t", "id", "event"}
var last_skipped: Array[String] = []  ## ids skipped by bad morale in the last next_actor() call


func _init(p_rng: RandomNumberGenerator = null) -> void:
	rng = p_rng if p_rng != null else RandomNumberGenerator.new()


func add_combatant(id: String, initiative: float, side: int = 0, morale: int = 0,
		is_hero: bool = false, morale_immune: bool = false, is_maschine: bool = false) -> Combatant:
	var c := Combatant.new()
	c.id = id
	c.side = side
	c.initiative = HERO_INITIATIVE if is_hero else initiative
	c.morale = morale
	c.is_hero = is_hero
	c.is_maschine = is_maschine
	c.morale_immune = morale_immune or is_hero or is_maschine
	combatants.append(c)
	return c


func get_combatant(id: String) -> Combatant:
	for c in combatants:
		if c.id == id:
			return c
	return null


## Combat start (after tactics phase): atb := random[0, 0.25] per unit, or 0 when randomize == false.
## swift_mind_ids: heroes with Swift Mind start in [0.25, 0.5].
func start(randomize: bool = true, swift_mind_ids: Array = []) -> void:
	time = 0.0
	for c in combatants:
		if not randomize:
			c.atb = 0.0
		elif c.is_hero and swift_mind_ids.has(c.id):
			c.atb = rng.randf_range(SWIFT_MIND_START_MIN, SWIFT_MIND_START_MAX)
		else:
			c.atb = rng.randf_range(0.0, START_RANDOM_MAX)


func _active() -> Array[Combatant]:
	var out: Array[Combatant] = []
	for c in combatants:
		if c.alive and not c.frozen:
			out.append(c)
	return out


## Welche Seiten noch eine kampffaehige EINHEIT haben. Helden und
## Kriegsmaschinen (Katapult, Belagerungstuerme) zaehlen nicht mit -- 10_kampf 11.
func sides_alive() -> Dictionary:
	var s := {}
	for c in combatants:
		if c.alive and not c.is_hero and not c.is_maschine:
			s[c.side] = true
	return s


## Advances time until at least one unit has atb ≥ 1 and returns it (10_kampf §2 steps 1–2).
## Highest atb first. Gleichstand (exakt gleicher ATB) innerhalb einer Seite: der Held vor den Einheiten, sonst der
## zuerst gelistete (Reihenfolge von `combatants`) [Exe: NWorld::CCombatArmy::vslot42_o32 0x00c51f90; bestaetigt:
## Emulation (r10_atb, 482 Faelle, 78 Gleichstaende, R-998): das Sonderobjekt aus Armee-Slot 3 wird vor der Liste
## gewertet und gewinnt]. Gleichstand zwischen den Seiten: Zufall unter den Siegern je Seite [Annahme, 00_kompendium §6
## Q1] -- vslot42 waehlt je Armee; wie das Original zwischen den Armeen entscheidet, ist nicht emuliert.
## Does NOT apply morale; see next_actor().
func advance_to_next() -> Combatant:
	var active := _active()
	if active.is_empty():
		return null
	var ready: Array[Combatant] = []
	for c in active:
		if c.atb >= 1.0:
			ready.append(c)
	if ready.is_empty():
		var dt := INF
		for c in active:
			if c.initiative > 0.0:
				dt = minf(dt, (1.0 - c.atb) / c.speed_factor())
		if dt == INF:
			return null
		time += dt
		for c in active:
			c.atb += dt * c.speed_factor()
		for c in active:
			# Zwei verschiedene Genauigkeiten, und das mit Absicht: Hier geht es
			# darum, ob jemand bereit ist. Die ATB-Summe entsteht aus vielen
			# dt-Schritten, deren Rundungsfehler sich aufaddieren -- 1e-9 fängt
			# das ab. Weiter unten wird auf Gleichstand geprüft; dort muss die
			# Schwelle enger sein (1e-12), sonst gälten knapp verschiedene Werte
			# als gleich und die Reihenfolge würde ausgewürfelt statt entschieden.
			if c.atb >= 1.0 - 1e-9:
				c.atb = maxf(c.atb, 1.0)
				ready.append(c)
	var best: Array[Combatant] = []
	var best_atb := -1.0
	for c in ready:
		if c.atb > best_atb + 1e-12:
			best_atb = c.atb
			best = [c]
		elif absf(c.atb - best_atb) <= 1e-12:
			best.append(c)
	if best.size() == 1:
		return best[0]
	# R10 (R-998): je Seite gewinnt der Held, sonst der zuerst gelistete; nur zwischen den Seiten entscheidet der Zufall.
	var sieger := {}
	var seiten: Array = []
	for c in best:
		if not sieger.has(c.side):
			sieger[c.side] = c
			seiten.append(c.side)
		elif c.is_hero and not (sieger[c.side] as Combatant).is_hero:
			sieger[c.side] = c
	if seiten.size() == 1:
		return sieger[seiten[0]]
	return sieger[seiten[rng.randi_range(0, seiten.size() - 1)]]


## Returns the next combatant that actually gets to act. Bad-morale skips are resolved internally
## (atb := 0.5, action lost, logged) – see last_skipped. Returns null when nobody can act.
func next_actor() -> Combatant:
	last_skipped.clear()
	for _i in range(MAX_TICKS):
		var c := advance_to_next()
		if c == null:
			return null
		c.defending = false
		if not c.morale_immune and c.morale < 0 and Rules_Damage.morale_roll_hits(c.morale, rng):
			c.atb = MORALE_ATB
			last_skipped.append(c.id)
			log.append({"t": time, "id": c.id, "event": "bad_morale"})
			continue
		log.append({"t": time, "id": c.id, "event": "turn"})
		return c
	return null


func _morale_chance(morale: int) -> float:
	return minf(MORALE_CHANCE_CAP, MORALE_CHANCE_PER_POINT * absi(morale))


## Sets the ATB after the action (10_kampf §2 step 6).
## kind: "normal" | "wait" | "defend" | "hero_spell" | "hero_mass_spell" | "hero_attack" | "hero_mark" | "none"
## opts: {"sorcery": 0..3, "retaliation_only": bool}
## Returns true if good morale triggered.
func end_action(c: Combatant, kind: String = "normal", opts: Dictionary = {}) -> bool:
	var good_morale := false
	match kind:
		"wait":
			c.atb = WAIT_ATB
			c.waited_this_cycle = true
			log.append({"t": time, "id": c.id, "event": "wait"})
			return false
		"defend":
			c.atb = DEFEND_ATB
			c.defending = true
			c.waited_this_cycle = false
			log.append({"t": time, "id": c.id, "event": "defend"})
			return false  # defending does not count as an action for the morale roll
		"hero_spell":
			var s: int = clampi(int(opts.get("sorcery", 0)), 0, 3)
			c.atb = HERO_SPELL_ATB_BY_SORCERY[s]
			# Erneuerung des Dunkels (R-450, Logbuch R89): eigener Wert statt der Zauberei-Tabelle
			if float(opts.get("payback_atb", -1.0)) >= 0.0: c.atb = float(opts.payback_atb)
		"hero_mass_spell":
			c.atb = HERO_MASS_SPELL_ATB
		"hero_attack":
			c.atb = HERO_ATTACK_ATB
		"hero_mark":
			c.atb = HERO_MARK_ATB
		"none":
			return false  # Imbue Arrow / runes: no ATB cost
		_:
			c.atb = 0.0
			# Good morale: only stacks, only if this was not the first action, never on retaliation.
			if not c.morale_immune and c.morale > 0 and c.has_acted \
					and Rules_Damage.morale_roll_hits(c.morale, rng):
				c.atb = MORALE_ATB
				good_morale = true
				log.append({"t": time, "id": c.id, "event": "good_morale"})
	c.waited_this_cycle = false
	# R10 (K-320): erst der Grundwert oben (samt guter Moral), dann die Satzwirkung des
	# Schuetzen. Der Befund liest nur den Angriffsbefehl, in dem der ATB zuerst auf 0 geht;
	# die Reihenfolge **gegenueber der guten Moral** ist damit `[Annahme]`.
	var verlust := float(opts.get("schuetzen_atb_verlust_pct", 0.0))
	if verlust > 0.0 and bool(opts.get("schuss", false)):
		c.atb = minf(schuetzen_atb(c.atb, verlust), ATB_DECKEL)
	c.has_acted = true
	c.actions += 1
	return good_morale


## Direct ATB manipulation helpers (10_kampf §2 "Externe ATB-Manipulationen"), geklemmt auf [0, ATB_DECKEL].
## Original ohne Untergrenze, R-998 r10_atb: ATB::f_00c46b60 schreibt min(x; 1,25), ein negativer Wert bliebe stehen
## (66 Faelle). Die Untergrenze 0 bleibt hier bewusst, weil kein Aufrufer mit negativem Wert belegt ist [Annahme].
func shift_atb(c: Combatant, delta: float) -> void:
	c.atb = clampf(c.atb + delta, 0.0, ATB_DECKEL)


func set_atb(c: Combatant, value: float) -> void:
	c.atb = clampf(value, 0.0, ATB_DECKEL)


## Geistesgegenwart aufschlagen (R10). Eigene Funktion, weil der Ausloeser ungelesen ist:
## wer sie ruft, entscheidet die Aufgabe, die den Runenmagier baut.
func geistesgegenwart(c: Combatant) -> void:
	c.atb = minf(c.atb + QUICKNESS_OF_MIND_ATB, ATB_DECKEL)


## Initiative modifiers: ini = (base + Σ additive) × (1 + Σ percent)  [Annahme, 10_kampf §2].
static func effective_initiative(base: float, additive: float = 0.0, percent_sum: float = 0.0) -> float:
	return (base + additive) * (1.0 + percent_sum / 100.0)


# ---------------------------------------------------------------------------
# Simple simulation API
# ---------------------------------------------------------------------------

## K-898: Eine Kopie der Leiste zum Vorausrechnen -- eigene Teilnehmer, eigener Zufall (feste Saat, nie der des Kampfs),
## Moral 0: in der Kopie fällt kein Moralwurf.
func kopie() -> Rules_ATB:
	var r := RandomNumberGenerator.new()
	r.seed = 0
	var l := Rules_ATB.new(r)
	l.time = time
	for c in combatants:
		var n := Combatant.new()
		n.id = c.id; n.side = c.side; n.initiative = c.initiative; n.atb = c.atb
		n.is_hero = c.is_hero; n.morale_immune = c.morale_immune; n.is_maschine = c.is_maschine
		n.frozen = c.frozen; n.alive = c.alive; n.defending = c.defending
		n.has_acted = c.has_acted; n.waited_this_cycle = c.waited_this_cycle; n.actions = c.actions
		l.combatants.append(n)
	return l


## K-898: Die Reihenfolge der nächsten `count` Züge nach einem gedachten Eingriff, ohne Moral; die Leiste selbst bleibt, wie
## sie ist. `eingriff`: {initiative: {Kennung: neuer Wert}, kaempfer: Kennung dessen, der handelt, aktion: Art für
## `end_action` ("" = keine), opts: deren Zusätze, nachher: Callable(Leiste, Combatant) für Verschiebungen danach}.
func vorschau(count: int, eingriff: Dictionary = {}) -> Array[String]:
	var l := kopie()
	var ini: Dictionary = eingriff.get("initiative", {})
	for c in l.combatants:
		if ini.has(c.id): c.initiative = float(ini[c.id])
	var wer := l.get_combatant(str(eingriff.get("kaempfer", "")))
	if wer != null and str(eingriff.get("aktion", "")) != "":
		l.end_action(wer, str(eingriff.aktion), eingriff.get("opts", {}))
		var nachher: Callable = eingriff.get("nachher", Callable())
		if nachher.is_valid(): nachher.call(l, wer)
	return l.simulate(count)


## Runs `count` actions where every actor performs `kind` (default "normal") and returns the order of ids.
## decide: optional Callable(Combatant) -> String returning the action kind for that actor.
func simulate(count: int, decide: Callable = Callable()) -> Array[String]:
	var order: Array[String] = []
	for _i in range(count):
		var c := next_actor()
		if c == null:
			break
		order.append(c.id)
		var kind := "normal"
		if decide.is_valid():
			kind = String(decide.call(c))
		end_action(c, kind)
	return order
