## Rules_Town – Zustand und Regeln einer eigenen Stadt (HoMM5 ToE 3.1), reine Logik ohne Szenenbezug.
##
## Quellen: mechanik_docs/40_wirtschaft_stadt_ki.md §1 (ein Gebäude/Tag, Stadtstufe = Anzahl Gebäude,
## DevLevelNeeded, dependencies, Aufwertung ersetzt Vorstufe, Gral nur mit Träne von Asha), §2.1 (Hallen-Ertrag),
## §3.2 (Wachstumsformel, Sondergebäude flach), §3.3 (Anwerbepreis = Cost der Kreatur), 00_kompendium §5.3
## (Kreaturen akkumulieren in der Stadt). Gebäudedaten: res://data/towns.json (tools/build_towns_json.py).
class_name Rules_Town
extends RefCounted

## U-961: Wortlaut des Originals beim letzten Stapel eines Helden [Daten: texts/UI/TownScreen/leftlastcreature.txt].
const LETZTE_KREATUR := "Mindestens eine Kreatur muss in der Armee des Helden verbleiben"

const MAX_SLOTS := 7
const RES: Array[String] = ["gold", "wood", "ore", "mercury", "crystal", "sulfur", "gem"]
## TOWN_-ID (objects.json) -> Schlüssel in towns.json
const TOWN_IDS := {"TOWN_HEAVEN": "Haven", "TOWN_INFERNO": "Inferno", "TOWN_NECROMANCY": "Necromancy",
	"TOWN_DUNGEON": "Dungeon", "TOWN_ACADEMY": "Academy", "TOWN_PRESERVE": "Preserve",
	"TOWN_FORTRESS": "Dwarves", "TOWN_STRONGHOLD": "Stronghold"}

## Vorratsspeicher-Ressource je Fraktion (40_wirtschaft §1.1, TownTypesInfo.xdb)
const SILO := {"Haven": "crystal", "Preserve": "gem", "Academy": "gem", "Dungeon": "sulfur",
	"Necromancy": "mercury", "Inferno": "sulfur", "Dwarves": "crystal", "Stronghold": "mercury"}

var faction := "Haven"            # Schlüssel in towns.json
var data: Dictionary = {}          # towns.json[faction]
var creatures: Dictionary = {}     # creatures.json
var built: Array = []              # Gebäude-IDs in Baureihenfolge (Aufwertungen zählen einzeln = Stadtstufe)
var available: Dictionary = {}     # Stufe (int) -> anwerbbare Kreaturen
## Garnison: die Truppen, die in der Stadt bleiben und sie auch ohne Helden verteidigen
## (Handbuch S. 17: "the garrison can defend the town without a hero, too, but this is
## less efficient"). Gleiches Format wie GameData.hero_army: [{"key", "count"}], max.
## MAX_SLOTS Stapel. Ohne Garnison und ohne Helden fällt die Stadt kampflos.
var garnison: Array = []
## Garnisonsheld (K-080): der zweite Heldenplatz der Stadt. Er steht **in** der Stadt,
## nicht auf der Karte, und führt die Garnison in der Verteidigung -- der Besucherheld
## am Tor führt seine eigene Armee. Ein Heldendatensatz wie in GameData.heroes
## (mit `army` = seiner mitgebrachten Armee), oder null.
var garnison_held = null
## Artefaktangebot des Händlers (S-040): Kennungen aus artifacts.json, wöchentlich neu
## gezogen (`refresh_artefakte`) und gesichert -- sonst würfelte jedes Neuladen ein neues
## Angebot (00_stolpersteine §7).
var artefakt_angebot: Array = []
## Spezialisierung der Stadt (S-090): einer der 281 Datensätze aus data/town_specializations.json
## ({id, faction, bonus, name_de, bio_de, random}) -- jede Zufallsstadt bekommt beim Anlegen
## eine ihrer Fraktion (`spezialisierung_ziehen`). Leer = ohne Eigenart.
var spezialisierung: Dictionary = {}
## Fester Name der Karte (`TownName.N.txt` über NameFileRef, D-100); leer = der Name der Vorlage.
var name_karte := ""
var last_build_day := 0            # Tag des letzten Baus (ein Bau pro Tag)
var ausgebildet_woche := 0         # Übungsgelände: diese Woche schon ausgebildete Kreaturen (S-180)
var ritual_tp := 0                 # Grube der Rituale: bisher geopferte Trefferpunkte (S-180)
var ritual_punkte := {}            # Grube der Rituale: Punkte je Stufe {"2": Blutjungfern, "3": Minotauren} (S-440)
## Wachstumsfaktor der KI-Städte (TownCreatureGrowthCoef, Rules_KI_Stufen "wachstum_koef"):
## Anfänger-KI 0,5, sonst 1. Für Menschen immer 1. Setzt Kingdom._setup_town.
var wachstum_koef := 1.0
## Obergrenze je Gebäudetyp aus der Kartendatei (A-220, MaxUpgrade): Typ -> höchste erlaubte Stufe. Nicht genannte
## Typen haben keine Grenze.
var max_stufe: Dictionary = {}
## Stufen der Gebäudeliste einer Stadt in map.xdb (InitialUpgrade/MaxUpgrade) [Daten: A2M12 map.xdb, buildings].
const UPGRADE_STUFE := {"BLD_UPG_NONE": 0, "BLD_UPG_1": 1, "BLD_UPG_2": 2, "BLD_UPG_3": 3, "BLD_UPG_4": 4, "BLD_UPG_5": 5}
## Träne von Asha schon in der Stadt – nur noch für Tests und Skripte (A-150). Im Spiel liegt die Träne im
## Rucksack des Helden, bis sie verbaut ist (traene_da); ein zweiter Ort für sie wäre ein zweiter Speicher (INV-6).
var has_tear_of_asha := false
const TRAENE := "GRAAL"            ## Artefakt „Träne von Asha“ [Daten: artifacts.json]
## Magiergilde: Stufe (int) -> Zauber-IDs (Rules_Magic.guild_draw, 50_offene §3), gezogen beim Bau der Stufe.
var guild_spells: Dictionary = {}
var rng := RandomNumberGenerator.new()   # für die Gildenziehung (seedbar in Tests)
## Runenschrein (Festung, R-470): je Runenkreis (int 1–5) die eine der zwei Runen, die diese Stadt lehrt, gezogen
## beim Start [Fan-Messung: eigene Probe S-440, Stadt Torgerd bot Berserker und Magiekontrolle].
var rune_angebot: Dictionary = {}
## Welche Runenkreise eine Stufe des Runenschreins freigibt [Daten-Text: Runic_Shrine_1..3, 40_wirtschaft §Festung].
const RUNENSCHREIN_KREISE := {"Runic_Shrine_1": [1, 2], "Runic_Shrine_2": [3, 4], "Runic_Shrine_3": [5]}


func _init(faction_key: String, towns_data: Dictionary, creature_data: Dictionary) -> void:
	faction = faction_key
	data = towns_data.get(faction, {})
	creatures = creature_data
	rng.randomize()


static func faction_for_town_id(town_id: String) -> String:
	return TOWN_IDS.get(town_id, "Haven")


## Umkehrung von faction_for_town_id: towns.json-Schlüssel -> TOWN_-ID der Karte.
## Gebraucht wird sie für die Belagerung: Rules_Belagerung schlaegt Grabenschaden
## und Maximalstufe unter der TOWN_-ID nach, der Stadtzustand kennt aber nur den
## towns.json-Schlüssel. TOWN_IDS ist eindeutig in beide Richtungen.
static func town_id_for_faction(faction_key: String) -> String:
	for tid in TOWN_IDS:
		if TOWN_IDS[tid] == faction_key: return tid
	return "TOWN_HEAVEN"


## Startzustand ohne Gebäudeliste der Karte: Dorfplatz + Stufe-1-Behausung, Vorrat = Anfangsbestand der Stufe 1 -- wie
## bei einer gebauten Behausung (S-350). Rückfall für Städte ohne `buildings` (im Bestand nur die Zufallskarten des Ports).
## Der Stadtcode des Originals stellt bei leerer Liste nur den Dorfplatz [Exe: FUN_00ac1eb0 0xac2afc, unbestätigt]; was
## sein Zufallskartengenerator in die Liste schreibt, ist nicht gelesen -- die Behausung bleibt deshalb [Annahme] (A-720).
func start() -> void:
	built.clear(); available.clear(); guild_spells.clear(); garnison.clear(); garnison_held = null; artefakt_angebot.clear(); last_build_day = 0; ausgebildet_woche = 0; ritual_tp = 0; ritual_punkte = {}
	_runen_ziehen()
	for b in data.get("buildings", []):
		if b.kind == "hall" and int(b.upgrade) == 1: built.append(b.id)
	var d1: String = str(data.get("dwellings", {}).get("1", {}).get("base", ""))
	if d1 != "": built.append(d1)
	available[1] = anfangsbestand(1)

## R-975: Startzustand einer Stadt ohne Gebäudeliste der Karte (die Zufallskarten des Ports): wie start(), dazu die
## Taverne. Alle Spielerstädte der Karten mit Liste stehen mit `TB_TAVERN BLD_UPG_1` (Erbschaft_v4, A2S2, A2M8, L4, S1 …
## [Daten: maps/*/objects.json]), und im Original stehen am Tag 1 zwei Helden zur Wahl [Fan-Messung: I-835, Aufnahme
## des Nutzers]; ohne Taverne bliebe das Angebot leer, und ein Heldenverlust am Tag 1 hieße Stillstand bis zur Woche.
## Was der Zufallskartengenerator des Originals schreibt, ist nicht gelesen [Annahme, wie die Behausung in start()].
func start_zufallskarte() -> void:
	start()
	if not building("Tavern").is_empty() and not built.has("Tavern"): built.append("Tavern")

## Startzustand aus der Kartendatei (A-220): je Eintrag der Gebäudeliste einer Stadt in map.xdb (`buildings`: Type,
## InitialUpgrade, MaxUpgrade) die Gebäude dieses Typs bis zur Anfangsstufe, dazu die Obergrenze je Typ. Nicht genannte
## Typen stehen nicht und haben keine Grenze [Fan-Messung: A2M12 nennt für die Spielerstädte nur TB_TOWN_HALL
## BLD_UPG_1, und im Original stand dort nur der Dorfplatz, die Behausung der Stufe 1 war baubar – U-360, 10.09.2026].
## Nebenwirkungen wie beim Bauen: Die Gilde zieht ihre Zauber, jede Behausung bringt ein Wochenwachstum, ein Händler
## füllt sein Regal.
func start_aus_karte(liste: Array) -> void:
	start()
	built.clear(); available.clear(); max_stufe.clear()
	for e in liste:
		if not (e is Dictionary): continue
		var typ := str(e.get("Type", ""))
		var bis := int(UPGRADE_STUFE.get(str(e.get("InitialUpgrade", "BLD_UPG_NONE")), 0))
		if e.has("MaxUpgrade"): max_stufe[typ] = int(UPGRADE_STUFE.get(str(e.MaxUpgrade), 5))
		var passende: Array = buildings().filter(func(b): return str(b.get("type", "")) == typ and not platzhalter(b) and str(b.get("kind", "")) != "grail")
		passende.sort_custom(func(a, b): return int(a.upgrade) < int(b.upgrade))
		for b in passende:
			if int(b.upgrade) <= bis and not built.has(str(b.id)): built.append(str(b.id))
	for id in built:
		var b := building(str(id))
		if str(b.get("kind", "")) == "magic_guild": _draw_guild(int(b.upgrade))
	for tier in range(1, 8):
		if not dwelling(tier).is_empty(): available[tier] = anfangsbestand(tier)   # wie beim Bau [Exe: FUN_00ac1eb0 baut gratis]
	if built.any(func(i): return ARTEFAKT_HAENDLER.has(str(i))): refresh_artefakte()


# ---------------------------------------------------------------- Abfragen
func building(id: String) -> Dictionary:
	for b in data.get("buildings", []):
		if b.id == id: return b
	return {}

func buildings() -> Array: return data.get("buildings", [])
func is_built(id: String) -> bool: return built.has(id)
func level() -> int: return built.size()

## Höchste gebaute Aufwertungsstufe eines Typs (0 = nicht gebaut).
func type_level(type: String) -> int:
	var best := 0
	for id in built:
		var b := building(id)
		if b.get("type", "") == type: best = maxi(best, int(b.upgrade))
	return best

func hall_level() -> int: return maxi(type_level("TB_TOWN_HALL"), 1) - 1     # 0 = Dorfplatz … 3 = Kapitol
func has_citadel() -> bool: return type_level("TB_FORT") == 2
func has_castle() -> bool: return type_level("TB_FORT") >= 3
func has_grail() -> bool: return type_level("TB_GRAIL") >= 1
func guild_level() -> int: return type_level("TB_MAGIC_GUILD")
## Bibliothek (Akademie, TB_SPECIAL_1 "Library"): +1 Zauber je Gildenstufe (50_offene §3).
func has_library() -> bool: return faction == "Academy" and is_built("Library")

## Alle Gildenzauber (Stufe 1..guild_level) als flache Liste.
func all_guild_spells() -> Array:
	var out := []
	for lvl in range(1, 6):
		out.append_array(guild_spells.get(lvl, []))
	return out

## Zauber einer Gildenstufe ziehen (je gebundener Schule einer, Stufe 1–3 + Zufall aus den anderen, Bibliothek +1).
func _draw_guild(lvl: int) -> void:
	guild_spells[lvl] = Rules_Magic.guild_draw(faction, lvl, rng, has_library(), all_guild_spells())

## Runenschrein: je Kreis eine der zwei Runen ziehen (nur Städte mit Runenschrein).
func _runen_ziehen() -> void:
	rune_angebot = {}
	if not buildings().any(func(b): return RUNENSCHREIN_KREISE.has(str(b.id))): return
	for kreis in range(1, 6):
		var zwei := Rules_Rassen.runen_des_kreises(kreis)
		if not zwei.is_empty(): rune_angebot[kreis] = zwei[rng.randi_range(0, zwei.size() - 1)]

## Runen, die der gebaute Runenschrein anbietet (Kreis aufsteigend).
func angebotene_runen() -> Array:
	var aus: Array = []
	for id in RUNENSCHREIN_KREISE:
		if not is_built(id): continue
		for kreis in RUNENSCHREIN_KREISE[id]:
			if rune_angebot.has(kreis): aus.append(str(rune_angebot[kreis]))
	return aus

## Held in der Stadt lernt die angebotenen Runen, soweit seine Runenkunde reicht; liefert die neu gelernten.
## S-660: Kriegsrufe der Festung [Exe: FUN_00ac4740, FUN_00ac4960, CHero::vslot60_o28, FUN_00c200f0; unbestätigt]:
## Saal der Prüfungen alle Rufe der Stufe 1, Saal der Courage dazu einen zufälligen der Stufe 2, Saal der Macht einen der
## Stufe 3 (einmal je Stadt gewürfelt, `kriegsrufe_wahl`); beim Besuch lernt sie ein Held mit Blutrage kostenlos.
const KRIEGSRUFE_STUFE := {1: ["SPELL_WARCRY_RALLING_CRY", "SPELL_WARCRY_CALL_OF_BLOOD"],
	2: ["SPELL_WARCRY_FEAR_MY_ROAR", "SPELL_WARCRY_WORD_OF_THE_CHIEF"], 3: ["SPELL_WARCRY_BATTLECRY", "SPELL_WARCRY_SHOUT_OF_MANY"]}
const KRIEGSRUF_SAELE := {1: "HallOfTrial", 2: "HallOfMastership", 3: "HallOfMight"}
var kriegsrufe_wahl := {}

func kriegsrufe_angebot(rng: RandomNumberGenerator = null) -> Array:
	var aus: Array = []
	if is_built(KRIEGSRUF_SAELE[1]): aus.append_array(KRIEGSRUFE_STUFE[1])
	for stufe in [2, 3]:
		if not is_built(KRIEGSRUF_SAELE[stufe]): continue
		if not kriegsrufe_wahl.has(str(stufe)):
			var liste: Array = KRIEGSRUFE_STUFE[stufe]
			kriegsrufe_wahl[str(stufe)] = liste[rng.randi_range(0, liste.size() - 1) if rng != null else 0]
		aus.append(str(kriegsrufe_wahl[str(stufe)]))
	return aus

func rufe_lehren(held, rng: RandomNumberGenerator = null) -> Array:
	var neu: Array = []
	if held == null or Rules_Rassen.fertigkeit(held) != "HERO_SKILL_DEMONIC_RAGE" or Rules_Rassen.stufe(held) <= 0: return neu
	var buch := Rules_Held.von(held).spells              # D-030
	for id in kriegsrufe_angebot(rng):
		if not buch.has(id):
			buch.append(id)
			neu.append(id)
	return neu

## S-660: Mystischer Teich -- ein zufälliger Rohstoff (nie Gold): Holz oder Erz +10, sonst +5 [Exe: CAdvMapTown::vslot33_o248
## 0x00acadd0; Annahme: wöchentlich wie der Gebäudetext -- der Code hängt am Tagesertrag der Stadt, offen].
const TEICH_ROHSTOFFE := ["wood", "ore", "mercury", "crystal", "sulfur", "gem"]
func teich_ertrag(rng: RandomNumberGenerator) -> Dictionary:
	if not is_built("MysticPond") or rng == null: return {}
	var i := rng.randi_range(0, 5)
	return {TEICH_ROHSTOFFE[i]: 10 if i <= 1 else 5}

func runen_lehren(held) -> Array:
	var neu: Array = []
	if held == null: return neu
	for id in angebotene_runen():
		if Rules_Rassen.rune_lernen(held, id): neu.append(id)
	return neu

## Goldertrag pro Tag (40_wirtschaft §2.1/§4.7): Halle + Gral + „Berge aus Gold" (S-090)
## + Sondergebäude mit `effect.gold_flat` (S-060, z. B. Academy Schatzhöhle +500).
func daily_gold() -> int:
	var g := Rules_Economy.town_gold_income({"hall": hall_level(), "grail": has_grail()}) + bonus_gold_tag()
	for id in built:
		g += int(building(id).get("effect", {}).get("gold_flat", 0))
	return g

## Tägliches Einkommen aller Ressourcen (inkl. Vorratsspeicher; Holz-/Erzproduzent legt
## dem Speicher +1 dazu -- ohne Speicher nichts, 50_offene Frage 8 [Fan-Handbuch]).
func daily_income() -> Dictionary:
	var inc := {"gold": daily_gold()}
	if type_level("TB_MARKETPLACE") >= 2:
		var r: String = SILO.get(faction, "crystal")
		inc[r] = inc.get(r, 0) + 1
		var extra := bonus_silo_ressource()
		if extra != "": inc[extra] = inc.get(extra, 0) + 1
	return inc

## Gebaute Behausung einer Stufe (höchste Aufwertung) oder {}.
func dwelling(tier: int) -> Dictionary:
	var best := {}
	for id in built:
		var b := building(id)
		if b.get("kind", "") == "dwelling" and int(b.get("tier", 0)) == tier and int(b.upgrade) >= int(best.get("upgrade", 0)):
			best = b
	return best

## Basiskreatur einer Stufe (aus der Basis-Behausung), "" wenn nicht gebaut.
func base_creature(tier: int) -> String:
	var d: Dictionary = data.get("dwellings", {}).get(str(tier), {})
	var b := building(str(d.get("base", "")))
	var cs: Array = b.get("creatures", [])
	return str(cs[0]) if not cs.is_empty() else ""

## Anwerbbare Kreaturen einer Stufe: Basis (wenn Behausung steht) + beide Aufwertungen (wenn Aufwertung steht).
func recruitable(tier: int) -> Array:
	var out := []
	if dwelling(tier).is_empty(): return out
	var d: Dictionary = data.get("dwellings", {}).get(str(tier), {})
	if d.has("base"): out.append_array(building(str(d.base)).get("creatures", []))
	if d.has("upgraded") and is_built(str(d.upgraded)): out.append_array(building(str(d.upgraded)).get("creatures", []))
	return out

## Wachstum pro Woche einer Stufe (40_wirtschaft §3.2): Basis aus creatures.json (WeeklyGrowth) ×
## (1 + 0,5 Zitadelle | 1,0 Burg + 0,5 Gral) + flache Sondergebäude.
## Wochenwachstum einer Behausung. Die Posten werden **getrennt** uebergeben, wie das Original
## sie fuehrt (R18, S-320): Gebaeude und Stadtspezialisierung als `horde`, die Grube der Rituale
## als `sacrifice`, die Anwerbung des Helden als `specialization`. Der Gral rechnet in
## `Rules_Economy` als halbe Summe der uebrigen -- deshalb darf hier nichts vorsummiert werden.
## `gast_held`: der Held am Tor (die Stadt kennt nur ihren Garnisonsheld); `null` = keiner.
func weekly_growth(tier: int, week_event: String = "none", gast_held = null) -> int:
	return _wachstum(tier, week_event, gast_held)


## Anfangsbestand einer frisch gebauten Behausung, beim Bau wie beim Partiestart: genau der Grundzuwachs `WeeklyGrowth`
## der Grundkreatur, ohne jeden Zuschlag -- keine Zitadelle/Burg, kein Gral, keine Horde, keine Ritualgrube, kein
## Ausbilder der Spezialisierung, kein Held am Tor, kein Wochenereignis [Exe: CAdvMapTown::vslot27_o248 0x00ac7ff0, Stelle
## 0xac8403–0xac844b: FUN_00ac39c0 setzt die Kreaturenliste und gibt nur dann, wenn sie vorher leer war, SCreature+0xa8
## dazu; der Partiestart baut über denselben Weg (FUN_00ac1eb0); unbestätigt] (A-720). Passt zu den Messungen
## [Fan-Messung: Shagarakti (TOWN_BONUS_TIER1_CREATURE), Friedhof nach dem Bau „20 / +22“; Talanar am Tor „10 / +13“;
## 09_spielagent/70_fraktionen.md]. Das Aufwerten einer Behausung lässt den Vorrat stehen (die Liste war nicht leer).
## Vorher (S-350) rechnete der Port Zitadelle, Burg, Gral, Horde und Ritualgrube mit [Annahme].
func anfangsbestand(tier: int) -> int:
	if dwelling(tier).is_empty(): return 0
	return int(creatures.get(base_creature(tier), {}).get("WeeklyGrowth", 0))


## Wochenzuwachs mit allen Posten (der Anfangsbestand nimmt keinen davon, siehe anfangsbestand).
func _wachstum(tier: int, week_event: String, gast_held) -> int:
	if dwelling(tier).is_empty(): return 0
	var key := base_creature(tier)
	var base := int(creatures.get(key, {}).get("WeeklyGrowth", 0))
	var horde := 0
	for id in built:
		var e: Dictionary = building(id).get("effect", {})
		if int(e.get("growth_flat_tier", -1)) == tier: horde += int(e.get("growth_flat", 0))
	horde += bonus_wachstum(tier)         # „Ausbilder" der Stadtspezialisierung (S-090) -- ein
	                                      # Stadtposten, nicht die Anwerbung des Helden (R18)
	# Grube der Rituale (S-180): geopferte Trefferpunkte steigern Stufe 2 und 3 dauerhaft.
	var sacrifice := 0
	if is_built(Rules_Spezialgebaeude.RITUALGRUBE) and Rules_Spezialgebaeude.RITUAL_STUFEN.has(tier):
		sacrifice = Rules_Spezialgebaeude.ritual_bonus_stufe(self, tier)   # getrennte Zähler je Stufe (S-440)
	return Rules_Economy.weekly_growth(base, {"citadel": has_citadel(), "castle": has_castle(),
		"grail": has_grail(), "horde": horde, "sacrifice": sacrifice,
		"specialization": anwerbung_wachstum(tier, gast_held),
		"week": week_event, "ai_coef": wachstum_koef})


## Posten T_GROWTH_SPECIALIZATION: die Anwerbung wirkt, wenn der Garnisonsheld oder der Held am
## Tor sie hat -- `max(0, 4 - Stufe)`, verdoppelt mit dem zweiten Heldenmerkmal (`[Annahme]`:
## Spezialisierung). [Exe: FUN_00ac3760; bestätigt: U-360, eigene Partie 10.09.2026 (einfacher Fall: Talanar am Tor,
## Sylvaner +13/+11/+8/+4 bei Grundwerten 10/9/7/4)] (R18, R-300). Die Verdopplung ist nicht gemessen und bleibt
## unbestätigt.
func anwerbung_wachstum(tier: int, gast_held = null) -> int:
	var best := 0
	for h in [garnison_held, gast_held]:
		if h == null: continue
		if not Rules_Skills.has_perk(h, Rules_Economy.RECRUITMENT_PERK): continue
		# Leerer Schluessel heisst **nie** verdoppeln -- sonst wuerde jeder Held ohne
		# Spezialisierung als Traeger gelten. Das Merkmal ist [unbekannt] (R18).
		var spec := Rules_Held.von(h).specialization
		var doppelt := Rules_Economy.RECRUITMENT_SPEC != "" and spec == Rules_Economy.RECRUITMENT_SPEC
		best = maxi(best, Rules_Economy.recruitment_growth(tier, true, doppelt))
	return best

## Wochenbeginn: Vorrat aller Behausungen wächst (Kreaturen akkumulieren, Kompendium §5.3). week_id = Rules_Weeks-ID
## ("" = keine): erst sterben (Pest/Krankheit/Fieber, Rules_Weeks.survivors), dann das (modifizierte) Wachstum addieren
## [Annahme 40_wirtschaft §8.2]; Kreaturenwochen ×2 nur für die Stufe mit dieser Basiskreatur.
func new_week(week_id: String = "", gesperrt: Array = []) -> void:
	ausgebildet_woche = 0                # Übungsgelände: neue Woche, neue Plätze (S-180)
	for tier in range(1, 8):
		if dwelling(tier).is_empty(): continue
		var cid := str(creatures.get(base_creature(tier), {}).get("_id", ""))
		var ev := Rules_Weeks.growth_key(week_id, cid) if week_id != "" else "none"
		available[tier] = Rules_Weeks.survivors(int(available.get(tier, 0)), week_id) if week_id != "" else int(available.get(tier, 0))
		var g := weekly_growth(tier, ev)
		if g > 0: available[tier] = int(available.get(tier, 0)) + g
	refresh_tavern(gesperrt)
	refresh_artefakte()


# ---------------------------------------------------------------- Bauen
## Ist das Gebäude dem Bau nach freigegeben -- Stadtstufe, Vorgänger, Träne --,
## unabhängig von Geld und Tageslimit?
##
## Die KI braucht diese Sicht getrennt von check_build: Sie muss ein Gebäude
## kennen, das sie sich heute noch nicht leisten kann, um dafür zu sparen. Wer
## ihr nur das Bezahlbare zeigt, bekommt eine KI, die jeden Tag den nächsten
## billigen Bau setzt und nie zur Stadthalle kommt.
## `held`: der Held in der Stadt – nur für das Gralsgebäude (Träne von Asha, A-150); null = keiner.
func freigeschaltet(id: String, held = null) -> bool:
	var b := building(id)
	if b.is_empty() or is_built(id): return false
	if platzhalter(b): return false          # S-220: auch die KI sieht sie nicht
	if ueber_grenze(b): return false         # A-220: über der Obergrenze der Karte
	if kapitol_gesperrt(b): return false     # S-790: ein Kapitol je Königreich
	if b.kind == "grail" and not traene_da(held): return false
	if level() < int(b.level): return false
	for p in b.prereqs:
		if not is_built(str(p)): return false
	return true

## Platzhalter der Spieldaten (S-220): Gebäudedatei ohne Symbol und ohne Platz im Stadtbild – nur die fünf
## Magiergilden des Stronghold (keine Kosten, kein Text; Barbaren haben keine Gilde). towns.json trägt dafür
## "platzhalter": true (tools/build_towns_json.py). Nicht baubar, auch nicht für die KI (freigeschaltet).
static func platzhalter(b: Dictionary) -> bool:
	return bool(b.get("platzhalter", false))

## S-790: Nur ein Kapitol je Königreich **[offiziell]**. Das Königreich (`Kingdom.stadt_zustand`) setzt dieses Flag aus
## den übrigen eigenen Städten, bevor irgendwer baut; es wird nicht gesichert (es folgt aus dem Besitz, nicht aus dem
## Stand dieser Stadt). Original: wahr, sobald eine Stadt des Spielers Halle Stufe 4 hat **[Exe: CPlayer::vslot53_o28
## 0x00c05c60, Index 46 = Kapitol; Emulation R-993, 306 Fälle; Index-Deutung Annahme]** -- verliert er diese Stadt,
## darf eine andere bauen; eine eroberte Stadt behält ihr Kapitol, ein zweites wird nur nicht gebaut **[Annahme]**.
var kapitol_woanders := false
const KAPITOL_GRUND := "Nur ein Kapitol je Königreich"

## Ist das Gebäude das Kapitol (Halle Stufe 4)?
static func ist_kapitol(b: Dictionary) -> bool:
	return str(b.get("type", "")) == "TB_TOWN_HALL" and int(b.get("upgrade", 1)) >= 4

## Darf diese Stadt das Kapitol wegen einer anderen eigenen Stadt nicht bauen?
func kapitol_gesperrt(b: Dictionary) -> bool:
	return kapitol_woanders and ist_kapitol(b) and not is_built(str(b.get("id", "")))

## Liegt das Gebäude über der Obergrenze seines Typs, die die Karte dieser Stadt setzt (A-220, MaxUpgrade)?
func ueber_grenze(b: Dictionary) -> bool:
	var typ := str(b.get("type", ""))
	return max_stufe.has(typ) and int(b.get("upgrade", 1)) > int(max_stufe[typ])

## Grund im Ausbaufenster [Daten: texts/UI/TownScreen/unavailable-in-this-town.txt „Nicht verfügbar“; dass das Original
## ihn für MaxUpgrade zeigt, ist Annahme nach dem Dateinamen].
const NICHT_VERFUEGBAR := "Nicht verfügbar"

## Träne von Asha verfügbar (A-150): im Rucksack des Helden in der Stadt [Daten + offiziell:
## 40_wirtschaft_stadt_ki.md §1, „die Träne im Inventar des Helden in der Stadt“] oder schon in der Stadt.
func traene_da(held = null) -> bool:
	return has_tear_of_asha or (held is Dictionary and Rules_Held.von(held).rucksack_lesen().has(TRAENE))

## Beim Bau geht die Träne im Bauwerk auf [Annahme: wie in Heroes III; das Original zeigt sie danach nicht mehr].
func _traene_verbauen(held) -> void:
	if has_tear_of_asha:
		has_tear_of_asha = false
	elif held is Dictionary:
		Rules_Held.von(held).rucksack_lesen().erase(TRAENE)     # ohne Rucksack ein leerer, nicht eingehängter

## "" wenn baubar, sonst der Grund (deutsch). `held` wie bei freigeschaltet().
func check_build(id: String, resources: Dictionary, day: int, held = null) -> String:
	var b := building(id)
	if b.is_empty(): return "Unbekanntes Gebäude"
	if platzhalter(b): return "Gibt es in dieser Stadt nicht"   # [Annahme: eigener Wortlaut, das Original zeigt sie nie]
	if ueber_grenze(b): return NICHT_VERFUEGBAR
	if is_built(id): return "Bereits gebaut"
	if kapitol_gesperrt(b): return KAPITOL_GRUND
	if b.kind == "grail" and not traene_da(held): return "Benötigt die Träne von Asha"
	if level() < int(b.level): return "Stadtstufe %d nötig (jetzt %d)" % [int(b.level), level()]
	for p in b.prereqs:
		if not is_built(str(p)): return "Benötigt: %s" % building(str(p)).get("name", p)
	if not can_afford(b.cost, resources): return "Nicht genug Rohstoffe"
	if last_build_day == day: return "Heute wurde bereits gebaut"
	return ""

## R-520: UpgradeTownBuilding des Kartenskripts -- die Gebäude dieses Typs bis zur Stufe `ziel` ohne Kosten und
## Bauregeln, in der Reihenfolge ihrer Stufen; eine neue Behausung bekommt ihren Anfangsbestand, eine Gildenstufe
## ihre Zauber wie beim Bauen.
func skript_ausbau(typ: String, ziel: int) -> void:
	var fehlen: Array = buildings().filter(func(b): return str(b.get("type", "")) == typ \
		and int(b.get("upgrade", 0)) <= ziel and not built.has(str(b.id)))
	fehlen.sort_custom(func(x, y): return int(x.get("upgrade", 0)) < int(y.get("upgrade", 0)))
	for b in fehlen:
		built.append(str(b.id))
		if str(b.get("kind", "")) == "magic_guild": _draw_guild(int(b.upgrade))
		if str(b.get("kind", "")) == "dwelling" and int(b.get("upgrade", 0)) == 1:
			available[int(b.tier)] = int(available.get(int(b.tier), 0)) + anfangsbestand(int(b.tier))


func build(id: String, resources: Dictionary, day: int, held = null) -> bool:
	if check_build(id, resources, day, held) != "": return false
	var b := building(id)
	pay(b.cost, resources)
	built.append(id)
	last_build_day = day
	if b.kind == "grail": _traene_verbauen(held)
	if b.kind == "magic_guild":
		_draw_guild(int(b.upgrade))
	elif ARTEFAKT_HAENDLER.has(str(b.id)):
		refresh_artefakte()                  # der neue Händler hat sofort etwas im Regal
	elif b.id == "Library":
		# Bibliothek nachträglich: je bestehender Stufe ein weiterer Zauber aus allen vier Schulen
		for lvl in guild_spells:
			var extra := Rules_Magic.guild_draw(faction, int(lvl), rng, true, all_guild_spells())
			if not extra.is_empty(): guild_spells[lvl].append(extra[-1])
	# Neue Behausung: sofort ihr Anfangsbestand -- der Grundzuwachs ohne den Ausbilder der Spezialisierung (S-350)
	# [Fan-Messung: eigene Partie, 10.09.2026, Shagarakti „20 / +22“].
	if b.kind == "dwelling" and int(b.upgrade) == 1:
		available[int(b.tier)] = int(available.get(int(b.tier), 0)) + anfangsbestand(int(b.tier))
	return true

static func can_afford(cost: Dictionary, resources: Dictionary) -> bool:
	for r in cost:
		if int(resources.get(r, 0)) < int(cost[r]): return false
	return true

static func pay(cost: Dictionary, resources: Dictionary) -> void:
	for r in cost:
		resources[r] = int(resources.get(r, 0)) - int(cost[r])

static func cost_text(cost: Dictionary) -> String:
	const DE := {"gold": "Gold", "wood": "Holz", "ore": "Erz", "mercury": "Quecksilber", "crystal": "Kristall", "sulfur": "Schwefel", "gem": "Edelsteine"}
	var parts := []
	for r in RES:
		if int(cost.get(r, 0)) > 0: parts.append("%d %s" % [int(cost[r]), DE[r]])
	return ", ".join(parts) if not parts.is_empty() else "kostenlos"


# ---------------------------------------------------------------- Anwerben
## Preis von n Kreaturen (Cost aus creatures.json, Schlüssel Gold/Wood/… -> gold/wood/…).
func recruit_cost(key: String, n: int) -> Dictionary:
	var c: Dictionary = creatures.get(key, {}).get("Cost", {})
	var out := {}
	for k in c:
		var r := str(k).to_lower()
		if int(c[k]) > 0: out[r] = int(c[k]) * n
	return out

func tier_of(key: String) -> int:
	return int(creatures.get(key, {}).get("CreatureTier", 0))

## Maximal anwerbbare Anzahl (Vorrat und Rohstoffe).
func max_recruit(key: String, resources: Dictionary) -> int:
	var n: int = int(available.get(tier_of(key), 0))
	var unit := recruit_cost(key, 1)
	for r in unit:
		n = mini(n, int(resources.get(r, 0)) / int(unit[r]))
	return maxi(n, 0)

func check_recruit(key: String, n: int, resources: Dictionary, army: Array) -> String:
	if n <= 0: return "Anzahl muss größer als 0 sein"
	if not recruitable(tier_of(key)).has(key): return "Behausung nicht gebaut"
	if int(available.get(tier_of(key), 0)) < n: return "Nur %d verfügbar" % int(available.get(tier_of(key), 0))
	if not can_afford(recruit_cost(key, n), resources): return "Nicht genug Rohstoffe"
	if not has_slot(army, key): return "Armee voll (7 Plätze)"
	return ""

func recruit(key: String, n: int, resources: Dictionary, army: Array) -> bool:
	if check_recruit(key, n, resources, army) != "": return false
	pay(recruit_cost(key, n), resources)
	available[tier_of(key)] = int(available[tier_of(key)]) - n
	add_to_army(army, key, n)
	return true

## Armee: Array von {key, count}; gleiche Schlüssel werden zusammengelegt, höchstens 7 Plätze.
static func has_slot(army: Array, key: String) -> bool:
	for s in army:
		if s.key == key: return true
	return army.size() < MAX_SLOTS

static func add_to_army(army: Array, key: String, n: int) -> bool:
	for s in Rules_Armeestapel.reihe(army):              # D-030
		if s.key == key:
			s.count += n; return true
	if army.size() >= MAX_SLOTS: return false
	army.append(Rules_Armeestapel.neu(key, n).daten)
	return true


# ---------------------------------------------------------------- Garnison
## Stapel zwischen zwei Truppenlisten verschieben (Held <-> Garnison).
##
## `n <= 0` verschiebt den ganzen Stapel. Zurückgegeben wird die Zahl der
## tatsächlich verschobenen Kreaturen -- 0, wenn das Ziel keinen Platz mehr hat.
## Leere Stapel werden entfernt, damit die Belegung der Plätze stimmt; ein
## letzter Stapel darf die Quelle leeren (eine Stadt darf ihre ganze Armee
## einlagern, ein Held darf ohne Truppen dastehen).
static func stapel_verschieben(von: Array, index: int, nach: Array, n: int = 0) -> int:
	if index < 0 or index >= von.size(): return 0
	var s := Rules_Armeestapel.von(von[index])           # D-030
	var menge := s.count if n <= 0 else mini(n, s.count)
	if menge <= 0: return 0
	if not has_slot(nach, s.key): return 0
	add_to_army(nach, s.key, menge)
	s.count -= menge
	if s.count <= 0: von.remove_at(index)
	return menge


## Ziehen in der Armeeleiste (S-080): den Stapel `von[vi]` auf den Platz `nach[ni]` legen. Was daraus wird, sagt
## das Handbuch (30_stadt_held_recherche §7.1) und die Aufnahme (Abgleich 73):
##   - leerer Platz (ni außerhalb der Liste): verschieben; mit Menge `n` < Stapel teilen (neuer Stapel)
##   - gleiche Kreatur: zusammenlegen, ohne Rückfrage (75 + 26 Bauern -> 101); mit Menge teilweise
##   - andere Kreatur: die beiden Stapel tauschen die Plätze (nur ganze Stapel)
##   - sieben Plätze je Reihe; ein Held behält mindestens eine Kreatur (`held_quelle`: die Quelle gehört einem
##     Helden) [Handbuch: "A hero must have an army of at least one creature"]
## Die Reihen sind dichte Listen ohne feste Plätze -- ein ganzer Stapel auf einen leeren Platz derselben Reihe rückt
## ans Ende (im Original bleibt ein Loch; die Plätze der Leiste zeigen die Liste von vorn, KOL-021 / D-030).
## {ok, grund, anzahl, art: verschoben | zusammengelegt | getauscht | geteilt}.
static func stapel_ziehen(von: Array, vi: int, nach: Array, ni: int, n: int, held_quelle: bool) -> Dictionary:
	if vi < 0 or vi >= von.size(): return {"ok": false, "grund": "Kein Stapel", "anzahl": 0}
	var q := Rules_Armeestapel.von(von[vi])              # D-030: Sichten -- getauscht werden die Dictionaries
	var ganz: bool = n <= 0 or n >= q.count
	var menge: int = q.count if ganz else n
	var selbe: bool = von == nach
	if selbe and ni == vi: return {"ok": false, "grund": "", "anzahl": 0}
	var letzte: bool = held_quelle and not selbe and ganz and von.size() == 1
	if ni >= 0 and ni < nach.size():
		var ziel := Rules_Armeestapel.von(nach[ni])
		if ziel.key == q.key:
			if letzte: return {"ok": false, "grund": LETZTE_KREATUR, "anzahl": 0}
			ziel.count += menge
			if ganz: von.remove_at(vi)
			else: q.count -= menge
			return {"ok": true, "grund": "", "anzahl": menge, "art": "zusammengelegt" if ganz else "geteilt"}
		if not ganz: return {"ok": false, "grund": "Zum Teilen einen leeren Platz oder gleiche Kreaturen wählen", "anzahl": 0}
		von[vi] = ziel.daten
		nach[ni] = q.daten
		return {"ok": true, "grund": "", "anzahl": menge, "art": "getauscht"}
	# leerer Platz
	if ganz:
		if letzte: return {"ok": false, "grund": LETZTE_KREATUR, "anzahl": 0}
		if selbe:
			von.remove_at(vi)
			von.append(q.daten)
			return {"ok": true, "grund": "", "anzahl": menge, "art": "verschoben"}
		if nach.size() >= MAX_SLOTS: return {"ok": false, "grund": "Kein freier Platz", "anzahl": 0}
		von.remove_at(vi)
		nach.append(q.daten)
		return {"ok": true, "grund": "", "anzahl": menge, "art": "verschoben"}
	if nach.size() >= MAX_SLOTS: return {"ok": false, "grund": "Kein freier Platz", "anzahl": 0}
	q.count -= menge
	nach.append(Rules_Armeestapel.neu(q.key, menge).daten)
	return {"ok": true, "grund": "", "anzahl": menge, "art": "geteilt"}


## Die obere Reihe der Armeeleiste (S-080): hält ein Held die Garnison, ist seine Armee die Garnison -- so zeigt es das
## Original (Abgleich 72/73: die Reihe trägt Porträt und Stapel der Garnisonsheldin) --, sonst die Garnison der Stadt.
func garnison_reihe() -> Array:
	if garnison_held != null:
		return Rules_Held.von(garnison_held).army        # D-030: legt die Armee an, wenn sie fehlt
	return garnison


## Die Garnisonsreihe neu besetzen (nach einem Kampf, KOL-022/K-960): mit Garnisonsheld seine Armee, sonst die Garnison
## der Stadt -- nie beide, sonst stuenden die Truppen doppelt. An Ort und Stelle, weil Tafeln die Liste selbst halten.
func garnison_reihe_setzen(armee: Array) -> void:
	var reihe := garnison_reihe()
	var neu := armee.duplicate(true)
	reihe.clear()
	reihe.append_array(neu)


## Einen Helden in die Garnison legen (K-080). "" = getan, sonst der Grund.
## Seine Armee bringt er mit (`h["army"]`); die Garnisonsstapel der Stadt werden dabei seine (S-080: im Original ist
## die obere Reihe die Armee des Garnisonshelden) -- passen sie nicht in seine sieben Plätze, bleibt er draußen
## [Annahme]. Beim Herausholen nimmt er alles mit; wer eine Garnison zurücklassen will, zieht sie vorher in die Reihe.
func held_einquartieren(h) -> String:
	if h == null: return "Kein Held"
	if garnison_held != null: return "Die Garnison hat schon einen Helden (%s)" % Rules_Held.von(garnison_held).name_oder("?")
	var armee: Array = Rules_Held.von(h).army             # legt eine leere an, wenn keine da ist
	if not garnison_passt_zu(armee): return "Kein Platz in der Armee des Helden für die Garnison"
	for s in Rules_Armeestapel.reihe(garnison): add_to_army(armee, s.key, s.count)
	garnison.clear()
	garnison_held = h
	return ""


## Den Garnisonshelden herausholen; liefert ihn (oder {}), die Stadt hat dann keinen mehr.
func held_ausquartieren() -> Dictionary:
	if garnison_held == null: return {}
	var h: Dictionary = garnison_held
	garnison_held = null
	return h


static func truppen_summe(army: Array) -> int:
	var summe := 0
	for s in Rules_Armeestapel.reihe(army): summe += s.count      # D-030
	return summe


# ---------------------------------------------------------------- Aufwerten
## Aufwertungsziele eines Armeestapels: die Kreaturen der aufgewerteten Behausung der Stufe, deren Basiskreatur key ist
## (40_wirtschaft §3.3: beide Aufwertungen über dasselbe Gebäude). Leer, wenn key keine Basiskreatur dieser Stadt ist.
func upgrade_targets(key: String) -> Array:
	for tier in range(1, 8):
		if base_creature(tier) != key: continue
		var d: Dictionary = data.get("dwellings", {}).get(str(tier), {})
		if not d.has("upgraded"): return []
		return Array(building(str(d.upgraded)).get("creatures", [])).duplicate()
	return []

## Aufwertungspreis = Preisdifferenz je Einheit × n × mult (Woche der Fälschung 0,5; Bergfestung über Rules_Objects.hill_fort_cost).
func upgrade_cost(from_key: String, to_key: String, n: int, mult: float = 1.0) -> Dictionary:
	var a := recruit_cost(from_key, 1); var b := recruit_cost(to_key, 1)
	var out := {}
	for r in b:
		var d := int(b[r]) - int(a.get(r, 0))
		if d > 0: out[r] = int(floor(d * n * mult))
	return out

## "" wenn aufwertbar, sonst der Grund: aufgewertete Behausung nötig, Rohstoffe.
func check_upgrade(from_key: String, to_key: String, n: int, resources: Dictionary, mult: float = 1.0) -> String:
	if n <= 0: return "Kein Stapel"
	var targets := upgrade_targets(from_key)
	if targets.is_empty(): return "Keine Aufwertung für %s in dieser Stadt" % str(creatures.get(from_key, {}).get("_name", from_key))
	if not targets.has(to_key): return "Ungültiges Aufwertungsziel"
	var tier := tier_of(from_key)
	var d: Dictionary = data.get("dwellings", {}).get(str(tier), {})
	if not is_built(str(d.get("upgraded", ""))): return "Benötigt: %s" % building(str(d.get("upgraded", ""))).get("name", "aufgewertete Behausung")
	if not can_afford(upgrade_cost(from_key, to_key, n, mult), resources): return "Nicht genug Rohstoffe"
	return ""

## Stapel index der Armee aufwerten (zahlt die Preisdifferenz, legt mit vorhandenem Zielstapel zusammen).
func upgrade(army: Array, index: int, to_key: String, resources: Dictionary, mult: float = 1.0) -> bool:
	if index < 0 or index >= army.size(): return false
	var s := Rules_Armeestapel.von(army[index])
	if check_upgrade(s.key, to_key, s.count, resources, mult) != "": return false
	pay(upgrade_cost(s.key, to_key, s.count, mult), resources)
	var n := s.count
	for other in Rules_Armeestapel.reihe(army):
		if other.key == to_key:                      # Zielstapel vorhanden: zusammenlegen
			other.count += n
			army.remove_at(index)
			return true
	army[index] = Rules_Armeestapel.neu(to_key, n).daten        # sonst an Ort und Stelle ersetzen
	return true


# ---------------------------------------------------------------- Schmiede
## Kriegsmaschinen (40_wirtschaft §4.4, 10_kampf §9). Preise [Daten: WarMachines.xdb];
## fraktionsfremde Maschinen kosten das Dreifache [Daten-Text]. Das Katapult ist nicht
## kaufbar -- jeder Held hat eines, sobald er belagert (Kompendium §2.10).
const KRIEGSMASCHINEN := {"ballista": 1500, "first_aid_tent": 500, "ammo_cart": 750}
const KRIEGSMASCHINE_DE := {"ballista": "Balliste", "first_aid_tent": "Erste-Hilfe-Zelt", "ammo_cart": "Munitionswagen"}
## Fraktionstypische Maschine [Daten: TownTypesInfo.xdb <NativeWarMachine>] -- Schlüssel wie towns.json.
## Fortress steht bei Munitionswagen, nicht bei Balliste; 10_kampf §9 korrigiert dort das Kompendium.
const NATIVE_MASCHINE := {"Haven": "ballista", "Inferno": "ballista", "Stronghold": "ballista",
	"Academy": "ammo_cart", "Dungeon": "ammo_cart", "Dwarves": "ammo_cart",
	"Preserve": "first_aid_tent", "Necromancy": "first_aid_tent"}
const FREMDE_MASCHINE_FAKTOR := 3
## Stadt-Spezialisten (S-200): Die Maschine, deren Spezialist die Stadt ist, kostet den Grundpreis,
## auch wo sie fraktionsfremd ist – **[abgelesen]** für das Zelt in Ur-Mangor (Inferno,
## Zeltspezialist: Balliste 1500, Zelt 500, Wagen 2250; 30_stadt/15_schmiede_kriegsgeraet.jpg).
## Ballisten- und Wagenspezialist **[Annahme: ebenso]**; eine ohnehin native Maschine verbilligt
## der Spezialist nicht zusätzlich **[Annahme]**.
const SPEZIALIST_MASCHINE := {"TOWN_BONUS_BALLISTA": "ballista",
	"TOWN_BONUS_FIRST_AID_TENT": "first_aid_tent", "TOWN_BONUS_AMMO_CART": "ammo_cart"}

## Steht die Schmiede? Über den Typ, nicht die Kennung: in der Bastion heißt sie „BlackSmith“ (Stolperstein 45.1,
## S-360); alle acht Fraktionen haben eine [Daten: towns.json].
func has_blacksmith() -> bool:
	for id in built:
		if str(building(str(id)).get("type", "")) == "TB_BLACKSMITH": return true
	return false

## Die fraktionstypische Maschine dieser Stadt (Schlüssel wie KRIEGSMASCHINEN), "" ohne Eintrag.
func native_maschine() -> String: return str(NATIVE_MASCHINE.get(faction, ""))

## Werte für die <value=…>-Marken der Gebäudetexte in towns.json (S-340). `warmachine`: Das Original setzt in
## der Beschreibung der Schmiede die fraktionstypische Maschine ein – „… versorgt Eure Armeen mit Balliste.“
## **[Fan-Messung: 09_spielagent/70_fraktionen.md – Zuflucht, Inferno, Bastion: Balliste; Nekropolis, Sylvaner:
## Erste-Hilfe-Zelt; Akademie: Munitionswagen]**; Dungeon und Bergfestung haben in der ersten Reihe keine Schmiede,
## dort gilt NATIVE_MASCHINE allein **[Daten: TownTypesInfo.xdb <NativeWarMachine>]**.
func text_werte() -> Dictionary:
	return {"warmachine": str(KRIEGSMASCHINE_DE.get(native_maschine(), ""))}

## Beschreibung eines Gebäudes (`desc` aus towns.json) mit eingesetzten Werten; die übrigen Marken bleiben.
func beschreibung(b: Dictionary) -> String:
	var s := str(b.get("desc", ""))
	var werte := text_werte()
	for k in werte: s = s.replace("<value=%s>" % k, str(werte[k]))
	return s

# ---------------------------------------------------------------- Marktplatz (S-010)
## Marktplatz oder seine Aufwertung, der Vorratsspeicher (40_wirtschaft §4.2: der Speicher
## ist eine Aufwertung des Marktplatzes -- wer ihn hat, hat auch den Markt).
func has_market() -> bool: return is_built("Marketplace") or is_built("Resource_Silo")

## Beitrag dieser Stadt zur Marktzahl des Spielers (Rules_Markt): +1 mit Marktplatz, +1 mit der Eigenart „Markt des
## Händlers" -- auch ohne gebauten Markt [Exe: CPlayer vslot 0xf8 0x00c05930, CAdvMapTown::vslot55_o248; S-720, R137].
## Gehandelt wird trotzdem nur in einer Stadt mit Markt (has_market); der Kurs nimmt die Summe aller Städte.
func marktplaetze() -> int:
	return (1 if has_market() else 0) + (1 if bonus() == "TOWN_BONUS_MARKETPLACE" else 0)


## S-720: Marktzahl über mehrere Städte -- Rules_Town oder ihre to_dict() (gesicherte Städte im Kartenzustand).
static func marktplaetze_summe(staedte: Array) -> int:
	var n := 0
	for t in staedte:
		if t is Rules_Town:
			n += t.marktplaetze()
			continue
		if not (t is Dictionary): continue
		var built: Array = Array(t.get("built", []))
		var sp: Dictionary = Dictionary(t.get("spezialisierung", {}))
		if built.has("Marketplace") or built.has("Resource_Silo"): n += 1
		if str(sp.get("bonus", "")) == "TOWN_BONUS_MARKETPLACE": n += 1
	return n

# ---------------------------------------------------------------- Spezialisierung (S-090)
## Die Boni, die diese Datei anwendet. Zahlen [Fan-Handbuch 3.0 S. 248–265, 50_offene Frage 8];
## die Kennungen [Daten: TownSpecialization.xdb]. Was hier nicht steht, wirkt NICHT
## (Stand "offen" in data/town_specializations.json) -- Diebesgilden-, Werft- und
## Elfenhauptstadt-Boni. Ein halb angeschlossener Bonus wäre schlimmer. Die Maschinen-
## Spezialisten wirken seit S-200 über `maschinen_preis`.
const BONUS_GOLD_TAG := 250
const BONUS_WOCHENRESSOURCE := 2
const BONUS_WACHSTUM := {1: 2, 2: 1, 3: 1, 4: 1}
const BONUS_HELDENPREIS_MULT := 0.9
const BONUS_MAUER_TP := 50
const BONUS_TURM_MULT := 1.25
## Kampfboni je Bonus: Seite ("verteidiger"/"angreifer") und Zuschläge auf Angriff (a),
## Verteidigung (v), Glück (g), Moral (m) -- Verteidiger positiv, Angreifer negativ.
const BONUS_KAMPF := {
	"TOWN_BONUS_PLUS_MORALE": {"seite": "verteidiger", "morale": 1},
	"TOWN_BONUS_PLUS_LUCK": {"seite": "verteidiger", "luck": 1},
	"TOWN_BONUS_PLUS_DEFENCE": {"seite": "verteidiger", "defence": 1},
	"TOWN_BONUS_PLUS_DEFENCE_2": {"seite": "verteidiger", "defence": 2},
	"TOWN_BONUS_PLUS_DEFENCE_OFFENCE": {"seite": "verteidiger", "attack": 1, "defence": 1},
	"TOWN_BONUS_PLUS_DEFENCE_OFFENCE_2": {"seite": "verteidiger", "attack": 2, "defence": 2},
	"TOWN_BONUS_MINUS_MORALE": {"seite": "angreifer", "morale": -1},
	"TOWN_BONUS_MINUS_LUCK": {"seite": "angreifer", "luck": -1},
	"TOWN_BONUS_MINUS_OFFENCE": {"seite": "angreifer", "attack": -1},
	"TOWN_BONUS_MINUS_OFFENCE_2": {"seite": "angreifer", "attack": -2},
	"TOWN_BONUS_MINUS_DEFENCE_OFFENCE": {"seite": "angreifer", "attack": -1, "defence": -1},
	"TOWN_BONUS_MINUS_DEFENCE_OFFENCE_2": {"seite": "angreifer", "attack": -2, "defence": -2},
	# S-690: Elfenhauptstadt -- jeder verteidigende Stapel +2 Moral, +2 Glück (Effekt SPELL_TOWN_ELVEN_CAPITAL 0x92)
	# [Exe: FUN_00d56140, Konst::f_00d53050, Konst::f_00d534a0; R130; Werte bestätigt: Emulation R-993, Zuteilung an Verteidiger (FUN_00d56140) unbestätigt]
	"TOWN_BONUS_ELVEN_CAPITAL": {"seite": "verteidiger", "morale": 2, "luck": 2}}
const SPEZIALISIERUNGEN_DATEI := "res://data/town_specializations.json"
const JsonDatei := preload("res://rules/json_datei.gd")   # T-952: der eine Leser, schreibgeschützt
static var _spez_daten: Dictionary = {}

## Alle Spezialisierungen ({boni, staedte}) aus der Datei, einmal geladen.
static func spezialisierungen() -> Dictionary:
	if _spez_daten.is_empty(): _spez_daten = JsonDatei.woerterbuch(SPEZIALISIERUNGEN_DATEI)
	return _spez_daten

## Die Spezialisierungen, die eine Zufallsstadt dieser Fraktion bekommen kann.
static func spezialisierungen_fuer(fraktion: String) -> Array:
	var out: Array = []
	for st in spezialisierungen().get("staedte", []):
		if str(st.get("faction", "")) == fraktion and bool(st.get("random", false)): out.append(st)
	return out

## Eine Spezialisierung nach Kennung ({} wenn unbekannt).
static func spezialisierung_von(id: String) -> Dictionary:
	for st in spezialisierungen().get("staedte", []):
		if str(st.get("id", "")) == id: return st
	return {}

## Beim Anlegen der Stadt (Kingdom._setup_town): eine Zufalls-Spezialisierung der Fraktion
## ziehen -- mit dem übergebenen Zufallsgenerator des Königreichs, sonst dem der Stadt.
## `start()` zieht absichtlich nicht: Tests und Werkzeuge bauen Städte ohne Eigenart.
## Feste Städte einer Karte bekämen ihre aus den Kartendaten -- Erbschaft hat nur
## Zufallsstädte (`RandomTown.xdb`), deshalb hier immer die Ziehung [Daten: objects.json].
func spezialisierung_ziehen(rng_: RandomNumberGenerator = null) -> void:
	var r := rng_ if rng_ != null else rng
	var wahl := spezialisierungen_fuer(faction)
	spezialisierung = Dictionary(wahl[r.randi_range(0, wahl.size() - 1)]).duplicate() if not wahl.is_empty() else {}

# ---------------------------------------------------------------- Stadtname und Vorlage (D-100)
## Name und Eigenart einer Stadt kommen aus derselben Vorlage (GameMechanics/TownSpecialization/<Fraktion>/
## (Random|Script)/<Name>) und bleiben zusammen [Daten: map.xdb Specialization]. Die Vorlage hängt am
## Kartenobjekt (`_vorlage`, „_“-Schlüssel gehen mit dem Spielstand, map_view.gd), nicht am Stadtzustand: So hat
## auch eine neutrale Stadt ihren Namen, und er übersteht Eroberung und Szenenwechsel.

## Allen Städten der Karte, die noch keine haben, eine Vorlage geben: zuerst die feste der Karte
## (`spezialisierung` in objects.json), dann eine zufällige der Fraktion ohne Doppelung auf der Karte
## [Annahme: das Original vermeidet doppelte Namen; die Aufnahmen zeigen keine Doppelung].
static func vorlagen_verteilen(staedte: Array, rng_: RandomNumberGenerator) -> void:
	for o in staedte:
		if o.has("_vorlage"): continue
		var fest := str(o.get("spezialisierung", ""))
		if fest != "" and not spezialisierung_von(fest).is_empty(): o["_vorlage"] = fest
	for o in staedte:
		if not o.has("_vorlage"): vorlage_anpassen(o, faction_for_town_id(str(o.get("faction", "TOWN_HEAVEN"))), staedte, rng_)

## Passt die Vorlage nicht zur Fraktion (Zufallsstadt, die beim Start die Fraktion ihres Besitzers annimmt, A-220),
## eine neue ziehen -- ohne einen Namen, den eine andere Stadt der Karte schon trägt. Der feste Name der Karte gilt
## dann nicht mehr [Annahme].
static func vorlage_anpassen(o: Dictionary, fraktion: String, staedte: Array, rng_: RandomNumberGenerator) -> void:
	if str(spezialisierung_von(str(o.get("_vorlage", ""))).get("faction", "")) == fraktion: return
	var belegt := {}
	for x in staedte:
		if x != o: belegt[stadtname_von(x)] = true
	var wahl := spezialisierungen_fuer(fraktion)
	var frei := wahl.filter(func(st): return not belegt.has(str(st.get("name_de", ""))))
	if frei.is_empty(): frei = wahl
	if frei.is_empty(): o.erase("_vorlage"); return
	o["_vorlage"] = str(frei[rng_.randi_range(0, frei.size() - 1)].id)
	o.erase("stadtname")

## Name einer Stadt allein aus dem Kartenobjekt ("" ohne Vorlage).
static func stadtname_von(o: Dictionary) -> String:
	if str(o.get("stadtname", "")) != "": return str(o.stadtname)
	return str(spezialisierung_von(str(o.get("_vorlage", ""))).get("name_de", ""))

## Vorlage und festen Namen des Kartenobjekts übernehmen (Kingdom._setup_town).
func vorlage_uebernehmen(o: Dictionary) -> void:
	var st := spezialisierung_von(str(o.get("_vorlage", "")))
	if not st.is_empty(): spezialisierung = st.duplicate()
	name_karte = str(o.get("stadtname", ""))

## Der Name der Stadt: fest aus der Karte, sonst der der Vorlage, sonst die Fraktion.
func stadtname() -> String:
	if name_karte != "": return name_karte
	if spez_name() != "": return spez_name()
	return str(data.get("name", faction))

## Biografie der Stadt aus der Vorlage (Stadt-Info, S-170).
func biografie() -> String: return str(spezialisierung.get("bio_de", ""))

func bonus() -> String: return str(spezialisierung.get("bonus", "TOWN_NO_BONUS"))
func spez_name() -> String: return str(spezialisierung.get("name_de", ""))
func spez_beschreibung() -> String:
	var b: Dictionary = spezialisierungen().get("boni", {}).get(bonus(), {})
	return str(b.get("wirkung", ""))
## Wirkt der Bonus dieser Stadt schon, oder ist er als offen markiert?
func bonus_umgesetzt() -> bool:
	var b: Dictionary = spezialisierungen().get("boni", {}).get(bonus(), {})
	return str(b.get("stand", "offen")) == "umgesetzt"

## S-690: Berge aus Gold +250, Elfenhauptstadt +500 am Tag [Exe: CAdvMapTown::vslot6_o200 0x00aca390, Konstanten 0xfa/0x1f4;
## R130; bestätigt: Emulation R-993] -- die Elfenhauptstadt kam bis dahin nicht an (ELVEN_CAPITAL_GOLD stand, aber niemand gab es weiter).
func bonus_gold_tag() -> int:
	match bonus():
		"TOWN_BONUS_250_GOLD": return BONUS_GOLD_TAG
		"TOWN_BONUS_ELVEN_CAPITAL": return Rules_Economy.ELVEN_CAPITAL_GOLD
	return 0

## Ressource, die der Vorratsspeicher zusätzlich liefert ("" ohne Bonus).
func bonus_silo_ressource() -> String:
	match bonus():
		"TOWN_BONUS_EXTRA_WOOD": return "wood"
		"TOWN_BONUS_EXTRA_ORE": return "ore"
	return ""

## Edelressource am ersten Tag jeder Woche: {ressource: menge} oder {}.
func wochenertrag() -> Dictionary:
	match bonus():
		"TOWN_BONUS_GEMS": return {"gem": BONUS_WOCHENRESSOURCE}
		"TOWN_BONUS_CRYSTALS": return {"crystal": BONUS_WOCHENRESSOURCE}
		"TOWN_BONUS_SULFUR": return {"sulfur": BONUS_WOCHENRESSOURCE}
		"TOWN_BONUS_MERCURY": return {"mercury": BONUS_WOCHENRESSOURCE}
	return {}

## Flaches Mehrwachstum einer Stufe durch den „Ausbilder": Stufe 1 +2, 2–4 +1 -- in der Bergfestung auf Stufe 1 und 2 je
## +1 mehr [Exe: FUN_00ac3760, Posten T_GROWTH_SPECIALIZATION zusammen mit der Anwerbung; der Vergleichswert ist der
## Stadttyp (town+0xf8 vslot 0xd4, so auch FUN_00ad0710), 9 = TOWN_FORTRESS nach FUN_00a96240; unbestätigt] (A-720).
const BONUS_WACHSTUM_BERGFESTUNG := 1
func bonus_wachstum(tier: int) -> int:
	var b := bonus()
	if b.begins_with("TOWN_BONUS_TIER") and b.ends_with("_CREATURE"):
		var stufe := int(b.substr(15, 1))
		if stufe == tier:
			var extra := BONUS_WACHSTUM_BERGFESTUNG if faction == "Dwarves" and tier <= 2 else 0
			return int(BONUS_WACHSTUM.get(tier, 0)) + extra
	return 0

## Heldenpreis dieser Taverne: Stätte der Helden −10 %.
func heldenpreis(heroes_owned: int) -> int:
	var p := hero_price(heroes_owned)
	return int(floor(float(p) * BONUS_HELDENPREIS_MULT)) if bonus() == "TOWN_BONUS_HEROES" else p

## Belagerungsboni für Rules_Belagerung.Zustand: {mauer_tp, turm_mult}.
func belagerungs_bonus() -> Dictionary:
	return {"mauer_tp": BONUS_MAUER_TP if bonus() == "TOWN_BONUS_WALLS" else 0,
		"turm_mult": BONUS_TURM_MULT if bonus() == "TOWN_BONUS_TOWERS" else 1.0}

## Kampfzuschlag der Stadt für den Kampf: {seite, attack, defence, luck, morale} oder {}.
func kampf_bonus() -> Dictionary:
	var b := Dictionary(BONUS_KAMPF.get(bonus(), {})).duplicate()
	# Gebäudeboni der Verteidiger. S-670: getrennt gesammelt -- steht die Eigenart auf der Seite der Angreifer
	# (TOWN_BONUS_MINUS_*), kommen sie unter `verteidiger_extra`, sonst landeten sie beim Angreifer (S-660 tat das).
	var v := {}
	# S-660: Sprudelnde Quelle -- die Verteidiger einer belagerten Stadt +2 Glück [Exe: FUN_00d56140, Konst::f_00d534a0;
	# Daten: Sylvian_SparklingFountainDefenderLuckBonus 2; Annahme: belagert = mit Befestigung]
	if is_built("SparklingFountain") and int(type_level("TB_FORT")) >= 1:
		v["luck"] = QUELLE_GLUECK
	# S-670: Gral der Stadt -- Boni der Verteidiger nach dem Typ DIESER Stadt [Exe: FUN_00d54270 -> Konst::f_00d55cc0,
	# FUN_00d56140; CCombatHero::vslot9 0x00dacf70, vslot5_o168 0x00dae370, Konst::f_00d52900, f_00c63b70; R129; unbestätigt]
	var gral: Dictionary = GRAL_VERTEIDIGER.get(faction, {}) if has_grail() else {}
	for k in gral:
		if k == "runen_frei": v[k] = true
		else: v[k] = int(v.get(k, 0)) + int(gral[k])
	if v.is_empty(): return b
	if b.is_empty() or str(b.get("seite", "")) == "verteidiger":
		if b.is_empty(): b = {"seite": "verteidiger"}
		for k in v:
			if k == "runen_frei": b[k] = true
			else: b[k] = int(b.get(k, 0)) + int(v[k])
	else:
		b["verteidiger_extra"] = v
	return b
const QUELLE_GLUECK := 2
## S-670: Verteidigerboni des Grals je Stadtfraktion [Daten: DefaultStats Inferno_GrailDefenderSpellpowerBonus 10,
## Dungeon_GrailDefenderSpellpowerBonus 10, Academy_GrailDefenderKnowledgeBonus 10, Fortress_BlazingAnvil_DefenderDefenceBonus 6,
## _SpellPowerBonus 6]. `defence` gilt jedem verteidigenden Stapel, `held_*` dem verteidigenden Helden.
const GRAL_VERTEIDIGER := {
	"Inferno": {"held_zauberkraft": 10},
	"Dungeon": {"held_zauberkraft": 10},
	"Academy": {"held_wissen": 10},
	"Dwarves": {"defence": 6, "held_verteidigung": 6, "held_zauberkraft": 6, "runen_frei": true},
}
## S-670: Gralsboni für alle Helden des Besitzers, je Fraktion einmal (nicht je Gral) [Daten: Heaven_GrailLuckBoost 2,
## Sylvian_GrailLuckBoost 2, Stronghold_TowerOfHeroes_OffenceBonus 4; Exe: CPlayer::vslot9_o28 0x00c035d0,
## CHero::vslot2_o28 0x00c24ef0 (Glück), vslot4_o28 0x00c27dd0 (Angriff); R129; bestätigt: Emulation (r129_gral_boni, 1492 Fälle, R-993)].
const GRAL_REICH := {"Haven": {"luck": 2}, "Preserve": {"luck": 2}, "Stronghold": {"attack": 4}}

# ---------------------------------------------------------------- Artefakthändler (S-040)
## Wer Artefakte verkauft: der Artefakthändler der Akademie und die Handelsgilde von
## Dungeon (40_wirtschaft §2, Gebäudetexte "Verkauft Artefakte") [Daten: towns.json].
const ARTEFAKT_HAENDLER := ["ArtifactMerchant", "TradeGuild"]
## Sechs Stücke je Woche: drei kleinere, zwei größere, eine Reliquie – in dieser Reihenfolge, so füllen sie
## die 3 × 2 Kacheln von BuyArtefact wie im Original, oben die kleinen, unten die großen und die Reliquie
## **[abgelesen: 18/19_artefakte_kaufen.jpg – zwei kleine (5000), zwei große (9500, 6700), eine Reliquie
## (20000) und ein leeres Feld in der Reihe der kleinen; Annahme: das leere Feld war ein schon gekauftes
## kleines]** (S-260). Wöchentlich statt monatlich wie der Händler auf der Karte (40_wirtschaft §4.2 [AoH])
## -- so verlangt es S-040.
const ARTEFAKT_JE_KLASSE := {"minor": 3, "major": 2, "relic": 1}
const ARTEFAKT_ANGEBOT := 6
const ARTEFAKT_KLASSEN := ["minor", "major", "relic"]
## Preis = Wert des Artefakts (`cost` in artifacts.json) **[Annahme: "hohe Preise" = voller
## Wert]**; Woche des Handels: die Hälfte (40_wirtschaft §4.2 [AoH]).
const ARTEFAKT_HANDELSWOCHE_MULT := 0.5
## Ein gekauftes Stück hinterlässt seine Kachel leer, bis der Wochenbeginn neu füllt; die übrigen rücken nicht
## auf [abgelesen: 18_artefakte_kaufen.jpg – leeres Feld mitten in der Reihe der kleinen] (S-270).
const ARTEFAKT_LUECKE := ""

func has_artifact_merchant() -> bool:
	for id in ARTEFAKT_HAENDLER:
		if is_built(id): return true
	return false


## Alle Artefakte, die der Händler führen darf, sortiert nach Kennung: Klasse klein, groß oder Reliquie und
## in den Daten zum Verkauf freigegeben (`generated` = CanBeGeneratedToSell in Artifacts.xdb) [Daten] –
## kein Gral und keine der Sonderstücke ohne Freigabe (S-260).
static func artefakte_zur_wahl(artifacts: Dictionary) -> Array:
	var out: Array = []
	for id in artifacts:
		var a: Dictionary = artifacts[id]
		if ARTEFAKT_KLASSEN.has(str(a.get("class", ""))) and bool(a.get("generated", false)): out.append(str(id))
	out.sort()
	return out

## Die Wahl einer Klasse (minor, major, relic).
static func artefakte_der_klasse(artifacts: Dictionary, klasse: String) -> Array:
	return artefakte_zur_wahl(artifacts).filter(func(id): return str(artifacts[id].get("class", "")) == klasse)


## Angebot neu ziehen (Wochenbeginn): je Klasse ARTEFAKT_JE_KLASSE verschiedene Stücke, kleine zuerst, mit dem
## Zufallsgenerator der Stadt (seedbar wie die Gildenziehung). Ohne Händler leer.
func refresh_artefakte(artifacts: Dictionary = Rules_Artifacts.all()) -> void:
	artefakt_angebot.clear()
	if not has_artifact_merchant(): return
	for klasse in ARTEFAKT_KLASSEN:
		var wahl := artefakte_der_klasse(artifacts, str(klasse))
		var n := 0
		while n < int(ARTEFAKT_JE_KLASSE.get(klasse, 0)) and not wahl.is_empty():
			var id: String = wahl[rng.randi_range(0, wahl.size() - 1)]
			wahl.erase(id)
			artefakt_angebot.append(id)
			n += 1


## Die Stücke, die noch im Regal liegen (ohne die Lücken gekaufter).
func artefakte_im_regal() -> Array:
	return artefakt_angebot.filter(func(id): return str(id) != ARTEFAKT_LUECKE)

## Preis eines Artefakts beim Händler.
static func artefakt_preis(id: String, artifacts: Dictionary, woche: String = "") -> int:
	var p := int(artifacts.get(id, {}).get("cost", 0))
	if woche == Rules_Markt.WOCHE_DES_HANDELS: p = int(floor(float(p) * ARTEFAKT_HANDELSWOCHE_MULT))
	return p


## "" = kaufbar, sonst der Grund als Text (wie check_build).
func check_artefakt(id: String, resources: Dictionary, artifacts: Dictionary, hero, woche: String = "") -> String:
	if not has_artifact_merchant(): return "Kein Artefakthändler in der Stadt"
	if hero == null: return "Kein Held in der Stadt"
	if id == ARTEFAKT_LUECKE or not artefakt_angebot.has(id): return "Nicht im Angebot"
	if not artifacts.has(id): return "Unbekanntes Artefakt"
	var p := artefakt_preis(id, artifacts, woche)
	if int(resources.get("gold", 0)) < p: return "Nicht genug Gold (%d nötig)" % p
	return ""


## Kaufen: zahlt, lässt die Kachel des Stücks leer (ARTEFAKT_LUECKE, S-270), legt es in den Rucksack des Helden.
func kaufe_artefakt(id: String, resources: Dictionary, artifacts: Dictionary, hero, woche: String = "") -> bool:
	if check_artefakt(id, resources, artifacts, hero, woche) != "": return false
	resources["gold"] = int(resources.get("gold", 0)) - artefakt_preis(id, artifacts, woche)
	artefakt_angebot[artefakt_angebot.find(id)] = ARTEFAKT_LUECKE
	Rules_Artifacts.pick_up(hero, id)
	return true

## Preis einer Maschine in dieser Stadt: Normalpreis für die fraktionstypische, sonst das Dreifache.
func maschinen_preis(id: String) -> int:
	var basis := int(KRIEGSMASCHINEN.get(id, 0))
	if basis <= 0: return 0
	if str(NATIVE_MASCHINE.get(faction, "")) == id: return basis
	if str(SPEZIALIST_MASCHINE.get(bonus(), "")) == id: return basis      # S-200
	return basis * FREMDE_MASCHINE_FAKTOR

## Besitz eines Helden: hero["kriegsmaschinen"] = ["ballista", ...]. Liegt im Heldendatensatz,
## weil der durch Rules_Spieler.sichern geht (INV-8) -- die Maschine gehört dem Helden, nicht der Stadt.
## Nur lesen: Vorher legte der Aufruf das Feld an, und das Heldenfenster änderte beim Zeichnen den Stand (T-930,
## Stolperstein 104) -- das Anlegen tut jetzt kaufe_maschine.
static func maschinen_von(hero) -> Array:
	if hero == null: return []
	return Rules_Held.von(hero).kriegsmaschinen_lesen()

static func hat_maschine(hero, id: String) -> bool:
	return hero != null and Rules_Held.von(hero).kriegsmaschinen_lesen().has(id)

## "" wenn kaufbar, sonst der Grund (deutsch).
func check_maschine(id: String, resources: Dictionary, hero) -> String:
	if not KRIEGSMASCHINEN.has(id): return "Unbekannte Kriegsmaschine"
	if not has_blacksmith(): return "Benötigt die Schmiede"
	if hero == null: return "Kein Held in der Stadt"
	if hat_maschine(hero, id): return "%s bereits vorhanden" % str(KRIEGSMASCHINE_DE[id])
	if int(resources.get("gold", 0)) < maschinen_preis(id): return "Nicht genug Gold"
	return ""

## Kaufen: Gold abbuchen, Maschine an den Helden. Liefert false mit unverändertem Zustand,
## wenn check_maschine einen Grund nennt.
func kaufe_maschine(id: String, resources: Dictionary, hero) -> bool:
	if check_maschine(id, resources, hero) != "": return false
	pay({"gold": maschinen_preis(id)}, resources)
	Rules_Held.von(hero).kriegsmaschinen.append(id)      # D-030: legt die Liste an, wenn sie fehlt
	return true


# ---------------------------------------------------------------- Taverne
## Taverne (40_wirtschaft §4.3, 50_offene §2): 2 Helden zur Auswahl, wöchentlich neu. Preis **2000 Gold + 500 je eigenem
## Helden**: 2500 bei einem und 3000 bei zwei Helden, in einer Stadt mit Stätte der Helden 1800 bei keinem und 2250 bei
## einem [Fan-Messung: Hotseat Erbschaft 21.09.2026, I-430, 09_spielagent/80_hotseat_erbschaft.md]. Die beiden früheren
## Messungen (2500, docs/ui/abgleich/README.md Nr. 16 und 30_stadt/17_taverne_held_anwerben.jpg) galten einem vorhandenen
## Helden und passen dazu; die Annahme „konstant 2500“ ist damit widerlegt (S-400). In den Spieldaten steht keine
## Tavernen-Konstante [Exe: Negativbefund, Logbuch R30].
## Der Pool sind die Nicht-Kampagnenhelden **aller** Fraktionen (data/heroes.json aus 20_helden §6.2): im Original ein
## Nekromant in einer Zuflucht-Stadt und ein Zauberer in einer Inferno-Stadt [Fan-Messung: I-430]. Ob die Stadtfraktion
## bevorzugt wird, ist nicht gezählt – gleichverteilt [Annahme]. Bereits angeworbene sind ausgeschlossen.
const TAVERN_BASE_PRICE := 2000   # [Fan-Messung: I-430] siehe oben
const TAVERN_STEP := 500          # [Fan-Messung: I-430] je eigenem Helden
const TAVERN_SLOTS := 2
var tavern: Array = []            # Heldennamen im Angebot
var hero_pool: Array = []         # [{name, class, faction, ...}] – GameData.hero_data (Setzen über set_hero_pool)
var hired_names: Array = []       # bereits angeworbene/aktive Helden (aus dem Pool ausgeschlossen)

## `gesperrt` (R-530): in der Partie vergebene Namen -- Helden aller Spieler und Angebote der anderen Tavernen;
## die Partie berechnet sie aus dem Zustand (Partie.vergebene_helden), die Regeln führen keine eigene Liste.
func set_hero_pool(pool: Array, hired: Array = [], gesperrt: Array = []) -> void:
	hero_pool = pool; hired_names = hired
	if tavern.is_empty(): refresh_tavern(gesperrt)

## Diebesgilde in der Taverne: die Auskunft über die anderen Spieler (Helden, Städte, bester Held)
## kostet 250 Gold [Fan-Messung: docs/ui/abgleich/README.md Nr. 14, „Preis: 250“]. Einmal je
## Stadtbesuch (der Stadtbildschirm merkt es sich, S-140).
const DIEBESGILDE_PREIS := 250

## S-710: Stufe der Diebesgilde -- je eigene Stadt mit Taverne +1, mit der Eigenart „Informationszentrum“ +1 mehr
## [Exe: CPlayer::vslot51_o28 0x00c059d0, Zähler Spieler+0x218; R130/R131; Zähler bestätigt: Emulation R-993]. `staedte`: Rules_Town oder ihre to_dict().
static func diebesgilde_stufe(staedte: Array) -> int:
	var n := 0
	for t in staedte:
		var built: Array = t.built if t is Rules_Town else Array(Dictionary(t).get("built", []))
		var sp: Dictionary = t.spezialisierung if t is Rules_Town else Dictionary(Dictionary(t).get("spezialisierung", {}))
		if built.has("Tavern"): n += 1
		if str(sp.get("bonus", "")) == "TOWN_BONUS_THIEVES_GUILD": n += 1
	return n


## S-710: Was die Diebesgilde je Stufe zeigt [Exe: FUN_00c7cfb0, UI FUN_00832af0; R131]: Stufe 1 Helden, Städte, bester Held
## (Bildschirm des Originals, README Nr. 14); 2 Gold, Holz+Erz; 3 seltene Rohstoffe, Obelisken, beste Kreatur; 4 Artefakte,
## Armee. Stufe 5 (Goldeinkommen) fehlt: der gesicherte Zustand der Mitspieler trägt es nicht.
const DIEBESGILDE_BLOECKE := [
	[["Anzahl der Helden", "helden"], ["Anzahl der Städte", "staedte"], ["Beste Helden", "bester"]],
	[["Gold", "gold"], ["Holz und Erz", "holz_erz"]],
	[["Seltene Rohstoffe", "selten"], ["Obelisken", "obelisken"], ["Beste Kreatur", "kreatur"]],
	[["Artefakte", "artefakte"], ["Armee", "armee"]],
]
static func diebesgilde_bloecke(stufe: int) -> Array:
	var aus: Array = []
	for i in mini(maxi(stufe, 1), DIEBESGILDE_BLOECKE.size()): aus.append_array(DIEBESGILDE_BLOECKE[i])
	return aus


static func diebesgilde_kaufen(resources: Dictionary) -> bool:
	if int(resources.get("gold", 0)) < DIEBESGILDE_PREIS: return false
	resources["gold"] = int(resources.get("gold", 0)) - DIEBESGILDE_PREIS
	return true

static func hero_price(heroes_owned: int) -> int: return TAVERN_BASE_PRICE + TAVERN_STEP * maxi(heroes_owned, 0)

func has_tavern() -> bool: return is_built("Tavern") or building("Tavern").is_empty()

## A-974: Wohin ein in der Stadttaverne angeworbener Held kommt. Steht niemand am Tor, als Besucher ans Tor
## ("besucher"); steht dort einer, in die Garnison ("garnison"), wenn sie keinen Helden hat; sonst "" -- dann ist der
## Kauf gesperrt [Fan-Messung: Nutzerbefund am Original, 15.10.2026, A-974].
static func anwerbe_platz(besucher_da: bool, garnison_held_da: bool) -> String:
	if not besucher_da: return "besucher"
	if not garnison_held_da: return "garnison"
	return ""

## A-974: Warum ein Held aus der Taverne dieser Stadt keinen Platz findet ("" = er findet einen). `armee`: womit er
## antritt -- kommt er in die Garnison, nimmt er deren Stapel in seine Armee (held_einquartieren); passen sie nicht in
## seine sieben Plätze, bleibt der Kauf gesperrt [Annahme: wie beim Einquartieren, am Original nicht gemessen].
func anwerbe_platz_grund(besucher_da: bool, armee: Array = []) -> String:
	var platz := anwerbe_platz(besucher_da, garnison_held != null)
	if platz == "": return "Stadttor und Garnison sind belegt"
	if platz == "garnison" and not garnison_passt_zu(armee):
		return "Kein Platz in der Armee des Helden für die Garnison"
	return ""

## Passen die Garnisonsstapel der Stadt zusätzlich in `armee` (sieben Plätze)? Prüft an einer Kopie.
func garnison_passt_zu(armee: Array) -> bool:
	var probe: Array = armee.duplicate(true)
	for s in Rules_Armeestapel.reihe(garnison):
		if not add_to_army(probe, s.key, s.count): return false
	return true

## Kandidaten: alle Fraktionen (S-400), keine Kampagnenhelden, nicht angeworben [Annahme: Kampagnenhelden nur als Reserve],
## nicht in der Partie vergeben (R-530: ein Held steht nur einmal auf der Karte und in keiner zweiten Taverne).
func tavern_candidates(gesperrt: Array = []) -> Array:
	var out := []
	for h in hero_pool:
		var n := str(h.name)
		if not bool(h.get("campaign", false)) and not hired_names.has(n) and not gesperrt.has(n): out.append(h)
	if out.size() < TAVERN_SLOTS:
		for h in hero_pool:
			var n := str(h.name)
			if bool(h.get("campaign", false)) and not hired_names.has(n) and not gesperrt.has(n): out.append(h)
	return out

## Angebot neu ziehen (Wochenbeginn); `gesperrt` wie tavern_candidates.
func refresh_tavern(gesperrt: Array = []) -> void:
	tavern.clear()
	_tavern_auffuellen(gesperrt)

## T-980: Angebote, die `gesperrt` nennt, durch freie ersetzen -- beim Partiestart, wo Karten- und Garnisonshelden
## (A-400) erst nach dem Ziehen der Angebote ihren Spielern gehören. Würfelt nur, wenn etwas zu ersetzen ist; die
## übrigen Angebote bleiben an ihrem Platz.
func tavern_ersetzen(gesperrt: Array) -> void:
	var bleiben: Array = tavern.filter(func(n): return not gesperrt.has(str(n)))
	if bleiben.size() == tavern.size(): return
	tavern = bleiben
	_tavern_auffuellen(gesperrt)

## S-640: Ein Wochenangebot ohne Stadt ziehen (ein Spieler, der keine Stadt hat, aber eine Kartentaverne besuchen kann) --
## dieselbe Auswahl wie tavern_candidates: erst Helden ausserhalb der Kampagne, dann Kampagnenhelden als Reserve.
## `gesperrt` = in der Partie vergebene Namen (R-530).
static func angebot_ziehen(pool: Array, gesperrt: Array, wuerfel: RandomNumberGenerator, anzahl: int = TAVERN_SLOTS) -> Array:
	var c: Array = pool.filter(func(h): return not bool(h.get("campaign", false)) and not gesperrt.has(str(h.name)))
	if c.size() < anzahl:
		c += pool.filter(func(h): return bool(h.get("campaign", false)) and not gesperrt.has(str(h.name)))
	var aus: Array = []
	while aus.size() < anzahl and not c.is_empty():
		var h = c[wuerfel.randi_range(0, c.size() - 1)]
		c.erase(h); aus.append(str(h.name))
	return aus

func _tavern_auffuellen(gesperrt: Array) -> void:
	var c := tavern_candidates(gesperrt + tavern)
	while tavern.size() < TAVERN_SLOTS and not c.is_empty():
		var h = c[rng.randi_range(0, c.size() - 1)]
		c.erase(h); tavern.append(str(h.name))

func hero_data(name: String) -> Dictionary:
	for h in hero_pool:
		if str(h.name) == name: return h
	return {}

func check_hire(name: String, resources: Dictionary, heroes_owned: int) -> String:
	if not has_tavern(): return "Taverne nicht gebaut"
	if not tavern.has(name): return "Held nicht im Angebot"
	if int(resources.get("gold", 0)) < heldenpreis(heroes_owned): return "Nicht genug Gold (%d nötig)" % heldenpreis(heroes_owned)
	return ""

## Helden anheuern: zahlt, entfernt ihn aus dem Angebot, liefert den neuen Helden (Rules_Hero.new_hero + Startfertigkeiten
## + Spezialisierung) oder {} bei Fehler. Startarmee: starting_army().
func hire(name: String, resources: Dictionary, heroes_owned: int) -> Dictionary:
	if check_hire(name, resources, heroes_owned) != "": return {}
	var d := hero_data(name)
	if d.is_empty(): return {}
	resources["gold"] = int(resources.gold) - heldenpreis(heroes_owned)
	tavern.erase(name); hired_names.append(name)     # R-530: die anderen Tavernen räumt Partie.taverne_bereinigen
	return held_erzeugen(d)

## Einen frischen Helden aus seinem Eintrag in heroes.json bauen (Rules_Hero.new_hero + Startfertigkeiten +
## Spezialisierung) -- für die Stadttaverne (hire) und die Taverne der Karte (A-590, Rules_Handlungen.held_anwerben_karte).
static func held_erzeugen(d: Dictionary) -> Dictionary:
	# `d`: Eintrag aus heroes.json (Datensatz, kein Held)
	var hs := Rules_Held.neu(str(d.get("name", "")), str(d.get("class", "Knight")))
	var h := hs.daten
	Rules_Skills.init_hero(h, d.get("skills", {}), d.get("perks", []))
	Rules_Artifacts.ensure(h)
	hs.specialization = str(d.get("spec_id", ""))
	hs.specialization_de = str(d.get("spec_de", ""))
	hs.runen = []            # Runen lernt er im Runenschrein, nicht aus der Heldendatei (R-470)
	return h

## Startarmee nach HeroArmyGeneration (40_wirtschaft §3.2 / 50_offene §2): Stufe 1 = 1,0–1,5 × Wochenwachstum, Stufe 2 =
## 0,6–0,8 ×, Stufe 3 = −0,6 … 0,4 × (meist keiner) – Basiswachstum der Fraktionskreaturen (WeeklyGrowth).
## S-640: Die Startarmee eines Tavernenhelden folgt SEINER Fraktion, nicht der Stadt: Nathir (Akademie) bringt in der
## Sylvan-Stadt Rael 23 Gremlins und 9 Gargoyles [Aufnahme A2S2, 09_spielagent/50_erkenntnisse.md Nr. 81]. Gewürfelt
## wie starting_army mit den Behausungen dieser Fraktion; unbekannte Fraktion: Zuflucht.
static func startarmee_fraktion(fraktion_key: String, towns_data: Dictionary, creature_data: Dictionary,
		wuerfel: RandomNumberGenerator) -> Array:
	var f := fraktion_key if towns_data.has(fraktion_key) else "Haven"
	return Rules_Town.new(f, towns_data, creature_data).starting_army(wuerfel)

func starting_army(rng_: RandomNumberGenerator = null) -> Array:
	var r := rng_ if rng_ != null else rng
	var out := []
	var ranges := [[1.0, 1.5], [0.6, 0.8], [-0.6, 0.4]]
	for tier in range(1, 4):
		var d: Dictionary = data.get("dwellings", {}).get(str(tier), {})
		var cs: Array = building(str(d.get("base", ""))).get("creatures", [])
		if cs.is_empty(): continue
		var key := str(cs[0])
		var base := int(creatures.get(key, {}).get("WeeklyGrowth", 0))
		var n := int(floor(base * r.randf_range(ranges[tier - 1][0], ranges[tier - 1][1])))
		if n > 0: out.append({"key": key, "count": n})
	return out


# ---------------------------------------------------------------- Sichern/Wiederherstellen
func to_dict() -> Dictionary:
	return {"faction": faction, "built": built.duplicate(), "available": available.duplicate(),
		"last_build_day": last_build_day, "tear": has_tear_of_asha, "guild_spells": guild_spells.duplicate(true),
		"tavern": tavern.duplicate(), "hired": hired_names.duplicate(),
		"garnison": garnison.duplicate(true),
		"garnison_held": garnison_held.duplicate(true) if garnison_held != null else null,
		"artefakt_angebot": artefakt_angebot.duplicate(), "kriegsrufe_wahl": kriegsrufe_wahl.duplicate(),
		"spezialisierung": spezialisierung.duplicate(), "name_karte": name_karte,
		"ausgebildet_woche": ausgebildet_woche, "ritual_tp": ritual_tp, "ritual_punkte": ritual_punkte.duplicate(), "max_stufe": max_stufe.duplicate(),
		"rune_angebot": rune_angebot.duplicate(), "rng": str(rng.state)}   # T-810: der Würfel reist mit (als Text)

func from_dict(d: Dictionary) -> void:
	built = Array(d.get("built", [])).duplicate()
	available = {}
	for k in d.get("available", {}): available[int(k)] = int(d.available[k])
	last_build_day = int(d.get("last_build_day", 0))
	has_tear_of_asha = bool(d.get("tear", false))
	guild_spells = {}
	for k in d.get("guild_spells", {}): guild_spells[int(k)] = Array(d.guild_spells[k]).duplicate()
	tavern = Array(d.get("tavern", [])).duplicate()
	hired_names = Array(d.get("hired", [])).duplicate()
	garnison = Array(d.get("garnison", [])).duplicate(true)
	var gh = d.get("garnison_held", null)
	garnison_held = Dictionary(gh).duplicate(true) if gh is Dictionary else null
	artefakt_angebot = Array(d.get("artefakt_angebot", [])).duplicate()
	kriegsrufe_wahl = Dictionary(d.get("kriegsrufe_wahl", {})).duplicate()
	spezialisierung = Dictionary(d.get("spezialisierung", {})).duplicate()
	name_karte = str(d.get("name_karte", ""))
	ausgebildet_woche = int(d.get("ausgebildet_woche", 0))
	ritual_tp = int(d.get("ritual_tp", 0))
	ritual_punkte = Dictionary(d.get("ritual_punkte", {})).duplicate()
	if not d.has("ritual_punkte") and ritual_tp > 0:   # Spielstand vor S-440: ein gemeinsamer Bonus -> auf beide Stufen verteilen
		var b := Rules_Spezialgebaeude.ritual_bonus(ritual_tp)
		ritual_punkte = {"2": b - b / 2, "3": b / 2}
	max_stufe = Dictionary(d.get("max_stufe", {})).duplicate()
	rune_angebot = {}
	for k in d.get("rune_angebot", {}): rune_angebot[int(k)] = str(d.rune_angebot[k])
	if d.has("rng"): rng.state = str(d.rng).to_int()       # T-810: vor dem Nachziehen, sonst zöge es anders
	if not d.has("rune_angebot"): _runen_ziehen()          # Spielstand vor R-470
