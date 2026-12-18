## Rules_Effects – Statuseffekte auf Kampfstapeln (reine Logik, keine Nodes).
##
## Quellen: mechanik_docs/10_kampf.md §2 („Zauberdauern in Ini-10-Einheiten": Restdauer −= dt je Schleifendurchlauf),
## §3.1 (A/V-Summen inkl. Zauber), 30_magie.md §1.6 (Gegenzauber-Paare heben sich auf), 50_offene §8 (Reinigung).
## Ein Effekt ist ein Dictionary:
##   {"id": "Haste", "name": "Eile", "remaining": float (Ini-10-Züge, INF = bis Kampfende), "positive": bool,
##    "level": Zauberkreis, "caster_level": Heldenstufe des Urhebers, "modifiers": {...}}
## Modifikatoren (alle additiv, Summe über alle Effekte):
##   attack, defence            – Punkte auf A/V (Bloodlust +, Weakness −, StoneSkin +, Disrupting_Ray −)
##   initiative_pct             – Prozent auf die Initiative (Haste +10…40, Slow −25…40); ini = base × (1 + Σ/100)
##   speed                      – Felder
##   damage_pct                 – Prozent auf den Kreaturenschaden (Berserk)
##   luck, morale               – Punkte (Sorrow −)
##   min_t, max_t               – Bless: min → min + t·(max−min); Curse: max → min + t·(max−min) (30_magie §3/§4)
##   ranged_taken_pct           – Deflect Arrows: −25…70 % Fernschaden
##   dot                        – Verfall: Schaden je eigener Aktion
##   lifesteal_pct              – Vampirismus
##   regen_pct                  – Regeneration: % Max-TP zu Zugbeginn
##   forget_pct                 – Verwirrung (vergisst Fernangriff & Vergeltung)
##   blind, antimagic_level     – Flags
class_name Rules_Effects
extends RefCounted

## Gegenzauber-Paare (30_magie §1.6 / 50_offene §8): der neue Zauber entfernt den Gegenpart statt sich zu stapeln.
## Zähigkeit/Verwundbarkeit heben sich ausdrücklich NICHT auf.
const OPPOSITES := {"Haste": "Slow", "Slow": "Haste", "Bless": "Curse", "Curse": "Bless", "Bloodlust": "Weakness", "Weakness": "Bloodlust"}
## Stapelbare Effekte (Verwundbarkeit: „stapelbar, nicht < 0", 30_magie §4).
const STACKABLE := ["Disrupting_Ray", "Weakening_Strike"]   # Schwächender Schlag (K-030) kumuliert
const NUMERIC_KEYS := ["attack", "defence", "initiative_pct", "speed", "damage_pct", "luck", "morale", "ranged_taken_pct",
	"dot", "lifesteal_pct", "regen_pct", "forget_pct"]


static func make(id: String, name: String, remaining: float, positive: bool, modifiers: Dictionary,
		level: int = 1, caster_level: int = 1) -> Dictionary:
	return {"id": id, "name": name, "remaining": remaining, "positive": positive, "modifiers": modifiers.duplicate(),
		"level": level, "caster_level": caster_level}


## Effekt hinzufügen. Gleiche ID: erneuern (längere Dauer/neue Werte), außer stapelbar. Gegenpart wird entfernt
## (hebt sich auf; der neue Zauber wird dann NICHT angewendet – Rückgabe "cancelled").
## Rückgabe: "added" | "refreshed" | "cancelled".
static func add(effects: Array, eff: Dictionary) -> String:
	var opp: String = OPPOSITES.get(eff.id, "")
	if opp != "":
		for i in range(effects.size()):
			if effects[i].id == opp:
				effects.remove_at(i)
				return "cancelled"
	if not STACKABLE.has(eff.id):
		for i in range(effects.size()):
			if effects[i].id == eff.id:
				effects[i] = eff
				return "refreshed"
	effects.append(eff)
	return "added"


## Zeit fortschreiben (dt in Ini-10-Zügen); liefert die abgelaufenen Effekte.
static func tick(effects: Array, dt: float) -> Array:
	var expired := []
	var i := 0
	while i < effects.size():
		var e: Dictionary = effects[i]
		if e.remaining != INF:
			e.remaining -= dt
			if e.remaining <= 1e-9:
				expired.append(e)
				effects.remove_at(i)
				continue
		i += 1
	return expired


static func has(effects: Array, id: String) -> bool:
	for e in effects:
		if e.id == id: return true
	return false


static func get_effect(effects: Array, id: String) -> Dictionary:
	for e in effects:
		if e.id == id: return e
	return {}


## Modifikatoren eines Effekts -- leer, wenn der Eintrag keine trägt. R-100: die Runen-Effekte
## (`Rules_Kampf.rune_wirken`, `{"id", "rounds"}`) liegen ohne `modifiers` im selben Array; vorher
## brach `mod()` daran ab, sobald nach einer Rune Moral oder Angriff gerechnet wurde.
static func _mods(e) -> Dictionary:
	if e is Dictionary and e.get("modifiers") is Dictionary: return e.modifiers
	return {}


## Summe eines numerischen Modifikators über alle Effekte.
static func mod(effects: Array, key: String) -> float:
	var s := 0.0
	for e in effects:
		s += float(_mods(e).get(key, 0.0))
	return s


## K-540: Wie `mod`, aber nur die Erhoehungen -- fuer „Gepanzert“, bei dem Senkungen der Verteidigung nicht wirken.
static func mod_ohne_senkung(effects: Array, key: String) -> float:
	var s := 0.0
	for e in effects:
		var v := float(_mods(e).get(key, 0.0))
		if v > 0.0: s += v
	return s


static func flag(effects: Array, key: String) -> bool:
	for e in effects:
		if bool(_mods(e).get(key, false)): return true
	return false


## Effektive Initiative: base × (1 + Σ initiative_pct/100) (10_kampf §2 Annahme, Rules_ATB.effective_initiative).
static func initiative(effects: Array, base: float) -> float:
	# K-540: additive Initiative (`initiative`, Tobsucht +2) vor den Prozenten, wie Rules_ATB.effective_initiative es vorsieht.
	return Rules_ATB.effective_initiative(base, mod(effects, "initiative"), mod(effects, "initiative_pct"))


## Effektive Verteidigung darf durch Verwundbarkeit nicht unter 0 fallen (30_magie §4).
static func defence(effects: Array, base: float) -> float:
	return maxf(0.0, base + mod(effects, "defence"))


static func attack(effects: Array, base: float) -> float:
	return maxf(0.0, base + mod(effects, "attack"))


## Tempo: additiv (`speed`) und prozentual (`speed_pct`, Wunde −50 %, K-030), mindestens 0. Die alte Untergrenze 1 war
## eine eigene Setzung; das Tempo des Originals (Konst::f_00b6cdb0, vslot 0x48) klemmt nur nach unten auf 0
## (`if (v < 0) v = 0`) [Exe: Konst::f_00b6cdb0 0x00b6cdb0; unbestaetigt -- gelesen, nicht emuliert].
## R-998: die Klemmen auf [2, 31] (Grundtempo) und [0, 13] (Ergebnis), die hier seit K-320 standen, sind entfernt
## [Exe: FUN_00d72a20 (aus FUN_00d71ab0); widerlegt: Emulation (r16_geschwindigkeit, 2971 Faelle, R-998) und einziger
## Aufrufer 0x00d71c3a -- FUN_00d72a20 ist der Wirksamkeitsfaktor der Kampf-KI (Lagewert R162), kein Tempo; das Tempo
## ist Konst::f_00b6cdb0 (vslot 0x48), dort nur Untergrenze 0, gelesen, unbestaetigt]. Dort klemmt [2, 30]/10 den
## Eingang vslot 0x1bc und [0, 13] das Gewicht. Aus derselben Funktion stammen die Modifikatorformen des Befunds R16
## (Slow x0,5 bzw. x0,9, Vergessen, Heldenglueck); sie gehoeren ebenfalls nicht zum Tempo.
const TEMPO_MIN := 0

static func speed(effects: Array, base: int) -> int:
	var v := int(round(float(base + int(mod(effects, "speed"))) * (1.0 + mod(effects, "speed_pct") / 100.0)))
	return maxi(v, TEMPO_MIN)


## Bless/Curse (30_magie §3.1/§4.1): min' = min + t_min·(max−min), max' = min + t_max·(max−min); ohne Effekt unverändert.
static func damage_range(effects: Array, dmin: float, dmax: float) -> Array:
	var lo := dmin; var hi := dmax
	var b := get_effect(effects, "Bless")
	if not b.is_empty(): lo = dmin + float(b.modifiers.get("min_t", 0.0)) * (dmax - dmin)
	var c := get_effect(effects, "Curse")
	if not c.is_empty(): hi = dmin + float(c.modifiers.get("max_t", 1.0)) * (dmax - dmin)
	return [lo, maxf(lo, hi)]


## Reinigung: entfernt Effekte. mode "negative" (Flüche vom eigenen Stack), "positive" (Segen vom Feind), "all".
## Raserei ist nicht dispellbar (30_magie §4). Liefert die entfernten Effekte.
static func dispel(effects: Array, mode: String = "all", max_level: int = 5) -> Array:
	var removed := []
	var i := 0
	while i < effects.size():
		var e: Dictionary = effects[i]
		var hit: bool = (mode == "all" or (mode == "negative" and not e.positive) or (mode == "positive" and e.positive))
		if hit and e.id != "Berserk" and int(e.get("level", 1)) <= max_level:
			removed.append(e); effects.remove_at(i); continue
		i += 1
	return removed


## Einen bestimmten Effekt entfernen (Blindheit endet beim Treffer, K-030). Liefert true, wenn er da war.
static func dispel_id(effects: Array, id: String) -> bool:
	for i in range(effects.size()):
		if effects[i].id == id:
			effects.remove_at(i)
			return true
	return false


## Reinigungschance (30_magie §3, AoH): Basis 40/60/80/100 % + (L_Dispeller − L_Urheber)·3 %.
static func dispel_chance(mastery: int, dispeller_level: int, author_level: int) -> float:
	var base: float = [0.4, 0.6, 0.8, 1.0][clampi(mastery, 0, 3)]
	return clampf(base + float(dispeller_level - author_level) * 0.03, 0.0, 1.0)


## Kurztext für Log/UI: "Eile (+20 % Ini, 3 Züge)".
static func describe(e: Dictionary) -> String:
	var parts := []
	var m: Dictionary = _mods(e)
	if m.has("attack"): parts.append("Angriff %+d" % int(m.attack))
	if m.has("defence"): parts.append("Verteidigung %+d" % int(m.defence))
	if m.has("initiative_pct"): parts.append("Initiative %+d %%" % int(m.initiative_pct))
	if m.has("speed"): parts.append("Speed %+d" % int(m.speed))
	if m.has("damage_pct"): parts.append("Schaden %+d %%" % int(m.damage_pct))
	if m.has("luck"): parts.append("Glück %+d" % int(m.luck))
	if m.has("morale"): parts.append("Moral %+d" % int(m.morale))
	if m.has("min_t"): parts.append("Min-Schaden ↑ %d %%" % int(m.min_t * 100))
	if m.has("max_t"): parts.append("Max-Schaden ↓ auf %d %%" % int(m.max_t * 100))
	if m.has("ranged_taken_pct"): parts.append("Fernschaden %d %%" % int(m.ranged_taken_pct))
	if m.has("dot"): parts.append("%d Schaden je Aktion" % int(m.dot))
	if m.has("lifesteal_pct"): parts.append("Lebensraub %d %%" % int(m.lifesteal_pct))
	if m.has("regen_pct"): parts.append("Regeneration %d %%" % int(m.regen_pct))
	if m.has("forget_pct"): parts.append("Verwirrung %d %%" % int(m.forget_pct * 100))
	if m.get("blind", false): parts.append("blind")
	if m.has("antimagic_level"): parts.append("immun bis Kreis %d" % int(m.antimagic_level))
	var dur := "bis Kampfende" if e.remaining == INF else "%.1f Züge" % e.remaining
	return "%s (%s, %s)" % [e.name, ", ".join(parts), dur]
