## Rules_Artifacts – Artefakte: Daten, Anlegen/Ablegen, Rucksack, Kartenobjekt → Artefakt, Set-Zählung (reine Logik).
##
## Quellen: mechanik_docs/20_helden_skills.md §7 (Slots, Klassen, Sets [Fan-Messung: AoH]); Daten res://data/artifacts.json
## (tools/build_artifacts_json.py aus Artifacts.xdb).  Heldendict: hero.artifacts = {slot: id} (Finger: "finger", "finger2";
## Tasche: "misc"…"misc4" [Annahme: 4 Taschenplätze – Anzahl laut Doc unbekannt]), hero.backpack = [id, …].
class_name Rules_Artifacts
extends RefCounted

const DATA_PATH := "res://data/artifacts.json"
## Ausrüstungsplätze (Doc §7): Waffe, Schild, Kopf, Brust, Hals, 2 Ringe, Füße, Schultern, Tasche.
const SLOTS: Array[String] = ["weapon", "shield", "head", "chest", "neck", "finger", "finger2", "feet", "shoulders",
	"misc", "misc2", "misc3", "misc4"]
const SLOT_DE := {"weapon": "Waffe", "shield": "Schild", "head": "Kopf", "chest": "Brust", "neck": "Hals",
	"finger": "Ring 1", "finger2": "Ring 2", "feet": "Füße", "shoulders": "Schultern",
	"misc": "Tasche 1", "misc2": "Tasche 2", "misc3": "Tasche 3", "misc4": "Tasche 4"}
const CLASS_DE := {"minor": "Kleines Artefakt", "major": "Großes Artefakt", "relic": "Relikt", "grail": "Gral"}
## Kartenobjekte "Random-Minor/Major/Relic" → Artefaktklasse
const RANDOM_SHARED := {"Random-Minor": "minor", "Random-Major": "major", "Random-Relic": "relic", "Random-Any": ""}

const JsonDatei := preload("res://rules/json_datei.gd")   # T-952: der eine Leser, schreibgeschützt
static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty(): _data = JsonDatei.woerterbuch(DATA_PATH)
	return _data

## A-520: Darstellung eines Artefakts auf der Abenteuerkarte -- Kartendatei des Originals, animiertes Modell unter
## models_anim (glb), Leuchteffekt, Klang [Daten: MapObjects/_(AdvMapSharedGroup)/Artifacts/Any.xdb über
## tools/build_artefakt_karte_json.py]. {} für Artefakte ohne Kartendatei (Gral, Freida, Prinzessin).
const KARTE_PATH := "res://data/artefakt_karte.json"
static var _karte: Dictionary = {}

static func karte(id: String) -> Dictionary:
	if _karte.is_empty(): _karte = JsonDatei.woerterbuch(KARTE_PATH)
	return _karte.get(id, {})

static func all() -> Dictionary: return data().get("artifacts", {})
static func sets() -> Dictionary: return data().get("sets", {})
static func get_artifact(id: String) -> Dictionary: return all().get(id, {})
static func exists(id: String) -> bool: return all().has(id)
static func name_de(id: String) -> String: return str(get_artifact(id).get("name_de", id))
static func effects(id: String) -> Dictionary: return get_artifact(id).get("effects", {})

## Plätze, in die ein Artefakt passt (Finger → beide Ringplätze, Tasche → alle Taschenplätze).
static func slots_for(id: String) -> Array:
	var base := str(get_artifact(id).get("slot", ""))
	var out := []
	for s in SLOTS:
		if s == base or (s.begins_with(base) and base != "" and s.trim_prefix(base).is_valid_int()): out.append(s)
	return out

## Kartenobjekt (Shared-Dateiname wie "EndlessSackOfGold" oder "Random-Major") → Artefakt-ID; Zufallsartefakte nach
## Klasse gleichverteilt aus den generierbaren (CanBeGeneratedToSell) [Annahme].
static func id_for_shared(shared: String, rng: RandomNumberGenerator) -> String:
	var key := shared.get_file().split(".")[0]
	if RANDOM_SHARED.has(key):
		var cls: String = RANDOM_SHARED[key]
		var cands := []
		for id in all():
			var a: Dictionary = all()[id]
			if a.get("generated", false) and (cls == "" or str(a.get("class", "")) == cls) and str(a.get("slot", "")) != "inventory":
				cands.append(id)
		cands.sort()
		return str(cands[rng.randi_range(0, cands.size() - 1)]) if not cands.is_empty() else ""
	var want := key.replace("_", "").to_lower()
	for id in all():
		if str(all()[id].get("shared", "")).replace("_", "").to_lower() == want: return id
	# Fallback: ID-Vergleich ohne Unterstriche
	for id in all():
		if str(id).replace("_", "").to_lower() == want: return id
	return ""


# ---------------------------------------------------------------- Held
static func ensure(hero: Dictionary) -> void:
	var h := Rules_Held.von(hero)
	if not h.hat("artifacts"): h.artifacts = {}
	if not h.hat("backpack"): h.backpack = []

static func equipped(hero) -> Array:
	if hero == null: return []
	return Rules_Held.von(hero).artefakte_lesen().values()


## R-815: trägt der Held dieses Artefakt (mindestens einmal)? [Exe: FUN_00b4c270 zählt angelegte Stücke]
static func traegt(hero, id: String) -> bool:
	return hero is Dictionary and equipped(hero).has(id)


## R-815: Elementarverstärker -- Schaden der Heldenzauber dieses Elements ×1,5 (abgeschnitten), mehrere Stücke nicht
## zusammen [Exe: Konst::f_00b85e40; R132; unbestätigt]. Element nach MagicElement des Zaubers [Daten].
const ELEMENT_VERSTAERKER := {"AIR": "TITANS_TRIDENT", "WATER": "EVERCOLD_ICICLE", "FIRE": "PHOENIX_FEATHER_CAPE", "EARTH": "EARTHSLIDERS"}
const VERSTAERKER_MULT := 1.5
## R-815: Elementarschutz -- die Kreaturen des Trägers nehmen ×0,5 von Schadenszaubern dieses Elements, gleich wer wirkt
## [Exe: Konst::f_00b869b0 aus Regeln::WiderstandWurf 0x00b7d870; R132].
const ELEMENT_SCHUTZ := {"AIR": "RING_OF_LIGHTING_PROTECTION", "EARTH": "RIGID_MANTLE"}
const SCHUTZ_ANTEIL := 0.5
## R-815: Folianten -- alle Zauber der Kreise 1..5 ihrer Schule, ohne dass der Held sie kennt; Barbaren bekommen keine
## Artefaktzauber [Exe: FUN_00b4d0b0 Tabelle 0xb4d250, FUN_00c200f0; R132]. Das Beschwörerband gibt Elementare beschwören.
const FOLIANT_SCHULE := {"TOME_OF_DESTRUCTION": "DESTRUCTIVE", "TOME_OF_LIGHT_MAGIC": "LIGHT", "TOME_OF_DARK_MAGIC": "DARK",
	"TOME_OF_SUMMONING_MAGIC": "SUMMONING"}


## R-815: Artefakte ohne Wirkung im Port, mit Grund -- die Dauerprüfung (test_artifacts) verlangt für jedes andere Artefakt
## eine Datenwirkung oder einen Leser. Engelsflügel und Schwebestiefel liest seit A-700 Rules_Modifiers.bewegungsart.
const ARTEFAKT_OFFEN := {
	"WAND_OF_X": "Stab mit einem Kartenzauber -- kommt auf keiner Karte des Ports vor",
	"SCROLL_OF_SPELL_X": "[Text]",
	"PRINCESS": "Kampagnengegenstand ohne Regelwirkung",
	"FREIDA": "Kampagnengegenstand (Freyda) ohne Regelwirkung",
}


## R-815: Füllhorn -- Tagesrohstoff nach (Tag−1) mod 7: Holz, Erz, Schwefel, Edelsteine, Quecksilber, Kristall, Gold;
## Menge n = ⌊(x + 382) / 1000⌋ mit x in [min·1000, max·1000]: Holz/Erz 2–4, Seltenes 1–2, Gold 500–750, Gold danach
## n − n mod 25 -- auch Gold geht über x (Gewichte 500: 24618, 525..725: je 25000, 750: 383 von 250001), nicht über elf
## gleich wahrscheinliche Stufen [Exe: CHero::vslot83_o28 0x00c25010, Tabelle 0xc2530c; R132; Wochentag, Wurfgrenzen
## und Abbildung x -> Menge bestätigt: Emulation (r132_artefakte_ohne_daten, R-993)]. Im Original ist x kein Tageswurf:
## der Startwert ist adler32(<Weltwert, Held+0x14, arg3, Wochentag>) + 16 (R138), je Held und Wochentag jede Woche
## gleich. Der Weltwert ist CWorld+0x50 (Welt-Slot 0x124 = CWorld::vslot73 0x00a61b40 liefert [ecx+0x50]) und wird
## mitgespeichert (CWorld-Feld 9): in 163 Spielständen des Profils 28 Werte, gleich über alle Stände einer Partie
## [Daten: Spielstände, A-967] -- ein Zufallswert je Partie. Der Port hat keinen solchen Partiewert (auch keine
## Heldennummer für Held+0x14, arg3 unbekannt), darum würfelt er x je Tag aus seinem Generator [Annahme: Tagesbezug;
## Angleichung braucht einen gespeicherten Partiewert in GameData/Kingdom und den Aufruf in kingdom.gd new_day].
const FUELLHORN_REIHE := ["wood", "ore", "sulfur", "gem", "mercury", "crystal", "gold"]
static func fuellhorn(tag: int, rng: RandomNumberGenerator) -> Dictionary:
	var r: String = FUELLHORN_REIHE[posmod(tag - 1, 7)]
	var w := rng if rng != null else RandomNumberGenerator.new()
	var lo := 2 if r in ["wood", "ore"] else 1
	var hi := 4 if r in ["wood", "ore"] else 2
	if r == "gold":
		lo = 500
		hi = 750
	var x := w.randi_range(lo * 1000, hi * 1000)
	var n := (x + 382) / 1000
	if r == "gold": n -= n % 25          # R-993: Gold wie die übrigen Rohstoffe über x, dann auf 25er Stufen
	return {r: n}


static func artefakt_zauber(hero) -> Array:
	var aus: Array = []
	if not (hero is Dictionary) or Rules_Held.von(hero).klasse == "Barbarian": return aus
	var an: Array = equipped(hero)
	if an.has("BAND_OF_CONJURER"): aus.append("Summon_Elementals")
	for tome in FOLIANT_SCHULE:
		if not an.has(tome): continue
		for id in Rules_Magic.spells():
			var sp: Dictionary = Rules_Magic.spell(id)
			if str(sp.get("school", "")) == FOLIANT_SCHULE[tome] and int(sp.get("level", 9)) >= 1 and int(sp.get("level", 9)) <= 5 \
					and not aus.has(id):
				aus.append(id)
	return aus

## Alles, was ein geschlagener Held bei sich trug: Angelegtes zuerst, dann der
## Rucksack. Nach 10_kampf §11 geht das an den Sieger -- nicht bei Flucht oder
## Kapitulation; das entscheidet Rules_Flucht.beute nach dem Ausgang (A-060).
static func beute(hero) -> Array:
	if hero == null: return []
	var out: Array = []
	for id in equipped(hero): out.append(str(id))
	for id in Rules_Held.von(hero).rucksack_lesen(): out.append(str(id))
	return out


static func pick_up(hero: Dictionary, id: String) -> void:
	ensure(hero)
	Rules_Held.von(hero).backpack.append(id)

## R-580: Ein gefundenes Artefakt aufheben und gleich anlegen, wenn ein passender Platz frei ist (Ring: auch der zweite
## Finger, Tasche: jeder freie Taschenplatz); sonst -- Platz belegt oder nicht anlegbar wie der Gral -- bleibt es im
## Rucksack. Liefert den Platz oder "" für den Rucksack. Ein Platz mit leerem Eintrag ("") gilt als frei.
## [Nutzervorgabe 25.09.2026: eingesammelte Artefakte automatisch ausrüsten; Annahme: das Original legt ebenso in einen
## freien Platz -- belegt ist das nur für den Startbonus, 40_wirtschaft_stadt_ki.md]. `pick_up` bleibt der reine
## Rucksackweg (Käufe, Banken, Sphinx, Beute, Träne von Asha).
static func aufnehmen(hero: Dictionary, id: String) -> String:
	pick_up(hero, id)
	var angelegt := Rules_Held.von(hero).artifacts
	for s in slots_for(id):
		if str(angelegt.get(s, "")) != "": continue
		angelegt.erase(s)
		return s if equip(hero, id, s) == "" else ""
	return ""

## Anlegen aus dem Rucksack in einen Platz (leer: erster passender freier, sonst erster passender; Belegtes wandert in den
## Rucksack). Rückgabe "" = ok, sonst Grund.
static func equip(hero: Dictionary, id: String, slot: String = "") -> String:
	ensure(hero)
	var h := Rules_Held.von(hero)
	if not exists(id): return "unbekanntes Artefakt"
	if not h.backpack.has(id): return "nicht im Rucksack"
	var fits := slots_for(id)
	if fits.is_empty(): return "nicht anlegbar (%s)" % str(get_artifact(id).get("slot", "?"))
	if slot == "":
		for s in fits:
			if not h.artifacts.has(s): slot = s; break
		if slot == "": slot = fits[0]
	elif not fits.has(slot): return "passt nicht in %s" % SLOT_DE.get(slot, slot)
	if h.artifacts.has(slot): h.backpack.append(h.artifacts[slot])
	h.backpack.erase(id)
	h.artifacts[slot] = id
	return ""

static func unequip(hero: Dictionary, slot: String) -> String:
	ensure(hero)
	var h := Rules_Held.von(hero)
	if not h.artifacts.has(slot): return "Platz leer"
	h.backpack.append(h.artifacts[slot])
	h.artifacts.erase(slot)
	return ""

## Angelegte Teile je Set: {set_id: Anzahl} (jedes Artefakt zählt einmal).
static func set_counts(hero) -> Dictionary:
	var out := {}
	var seen := []
	for id in equipped(hero):
		if seen.has(id): continue
		seen.append(id)
		var s = get_artifact(str(id)).get("set")
		if s != null: out[str(s)] = int(out.get(str(s), 0)) + 1
	return out

## ACHTUNG (R-110, 09.09.2026): Diese Funktion sammelt jeden Schlüssel aus `effects`/`bonuses`
## unverändert ein -- das ist vollständig, aber `Rules_Modifiers.hero_effective()` kopiert bisher
## nur eine feste Liste dieser Schlüssel weiter (siehe dort). Gefunden dabei: die drei Sets
## `sar_issus`, `death_embrace`, `archers_dream` tragen Bonusschlüssel, die an KEINER Stelle
## verbraucht werden -- `caster_mana_mult`, `spell_atb_loss_pct`, `enemy_speed`,
## `enemy_morale_fail_ad_pct`, `shooter_atb_loss_pct`. Vier Einzelwirkungen wurden mit R-110
## bereits nachgezogen (`sight`, `shooter_attack`, `enemy_initiative_pct`, `initiative_pct`).
## R-745: alle Satzboni sind jetzt angeschlossen (Regeln nach der EXE, Logbuch R117) -- Drachen und
## Todesumarmung in rules/kampf.gd `zuschlaege_setzen`/`schlechte_moral`, Sar-Issus in `aufnehmen` und
## `held_ausfuehren`, Löwe in `gute_moral`/`held_angriff`, Zwergenkönige in `_satz_kampfbeginn` und
## rules/modifiers.gd, der Drache je Tag in scripts/kingdom.gd; test_artifacts prüft, dass jeder
## Wirkungsschlüssel einen Leser hat.
static func modifiers(hero) -> Dictionary:
	var out := {}
	for id in equipped(hero):
		for k in effects(str(id)):
			out[k] = out.get(k, 0) + effects(str(id))[k]
	var counts := set_counts(hero)
	for sid in counts:
		var bon: Dictionary = sets().get(sid, {}).get("bonuses", {})
		for n in bon:
			if int(counts[sid]) >= int(n):
				for k in bon[n]: out[k] = out.get(k, 0) + bon[n][k]
	return out

## Aktive Set-Boni (für die Anzeige): [{set, name_de, count, parts, active: [n…]}]
static func active_sets(hero) -> Array:
	var out := []
	var counts := set_counts(hero)
	for sid in counts:
		var s: Dictionary = sets().get(sid, {})
		var act := []
		for n in s.get("bonuses", {}):
			if int(counts[sid]) >= int(n): act.append(int(n))
		out.append({"set": sid, "name_de": str(s.get("name_de", sid)), "count": int(counts[sid]),
			"parts": Array(s.get("parts", [])).size(), "active": act})
	return out


# ---------------------------------------------------------------- R-745: Satzboni nach der EXE
## Satzindizes der EXE: 1 Drachen, 2 Zwergenkönige, 3 Löwe, 4 Sar-Issus (Magis), 5 Todesumarmung (Necromancers),
## 6 Gelehrte, 7 Jäger [Exe: ARTFSET_EFFECT_*, Konst::f_00c20860; Daten: DefaultStats ArtifactsSetsEffectsConsts].
static func satz(hero, sid: String) -> int:
	return int(set_counts(hero).get(sid, 0)) if hero != null else 0


## Drachensatz (8 Teile): je Tag eine Stufe-7-Kreatur der Heldenfraktion -- die zweite Aufwertung, wenn sie schon im Heer
## steht und Platz ist, sonst die erste, sonst die Grundform; ohne Platz keine [Exe: NWorld::CHero::vslot137_o28
## 0x00c27881, FUN_00b446f0; die Zahl ist fest 1, Dragonish_8_Creature_Count wird nicht gelesen]. Liefert den Schlüssel
## oder "".
static func drachensatz_kreatur(hero: Dictionary, armee: Array, creatures: Dictionary) -> String:
	var fraktion := Rules_Hero.faction_of(hero)
	var basis := ""
	for key in creatures:
		var d = creatures[key]
		if not (d is Dictionary) or str(d.get("_faction", "")) != fraktion or int(d.get("CreatureTier", 0)) != 7: continue
		var b := str(d.get("BaseCreature", ""))
		if b == "" or b == "CREATURE_UNKNOWN": basis = str(key); break
	if basis == "": return ""
	var ups: Array = creatures[basis].get("Upgrades", []) if creatures[basis].get("Upgrades") is Array else []
	var u1 := Rules_Kreaturkennung.schluessel(str(ups[0])) if ups.size() > 0 else ""
	var u2 := Rules_Kreaturkennung.schluessel(str(ups[1])) if ups.size() > 1 else ""
	var hat := func(k: String) -> bool: return armee.any(func(e): return Rules_Armeestapel.von(e).key == k and Rules_Armeestapel.von(e).count > 0)
	if u2 != "" and hat.call(u2) and Rules_Town.has_slot(armee, u2): return u2
	if u1 != "" and Rules_Town.has_slot(armee, u1): return u1
	if Rules_Town.has_slot(armee, basis): return basis
	return ""
