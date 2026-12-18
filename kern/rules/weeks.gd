## Rules_Weeks – Wochenereignisse („Woche des/der …"), reine Logik.
##
## Runde 18: Namen, Beschreibungen und Effekte stammen jetzt aus den ORIGINALDATEN, nicht mehr aus
## Fan-Dokumentation:
##   data/weeks_original.json   – 125 Wochen mit deutschem Namen und Originalbeschreibung
##                                (texts/Text/WeekTexts/WEEK_OF_*-name|desc.txt) sowie der
##                                Reihenfolge aus der weekIDs-Liste der Karten und dem
##                                Mondkalender (GameMechanics/MoonCalendar/Default.xdb, 5×5×5).
## Die Tabelle unten hält die maschinenlesbaren Effekte; der ANZEIGETEXT kommt aus der JSON, damit
## im Spiel exakt das steht, was auch das Original schreibt.
##
## Seit R-290 steht fest, WIE der Mondkalender liest [Exe: 40_regelfunde R82; bestätigt: Emulation (r82_mondkalender, 6037 Fälle, R-998)]: Die Karte
## führt drei Monde; die Phase jedes Mondes (0…4) wählt Block, Zeile und Kandidaten des 5×5×5-Kalenders
## (`mondphase`, `woche_aus_monden`). Zu jedem Wochenbeginn drehen die Monde weiter (`monde_weiter`);
## die Monde einer Partie führt Rules_Runde. Die 62 Kalenderwochen, die nur als Originaltext vorliegen
## (Biene, Spatz …), bildet `week()` aus weeks_original.json nach – im Port ohne Wirkung. Als Kreaturenwochen führt
## das Original aber nicht nur die zehn mit Wachstumsregel unten, sondern 56 (`KREATURENWOCHEN`, R-998): dazu Priester,
## Engel … und 14 Wochen von Festung und Bastion wie Flamme und Glühwürmchen. Ob die übrigen 46 dort das Wachstum
## verdoppeln (ihre Texte sagen „Doppelte Vermehrung …“), ist nicht verfolgt.
## Die frühere Ziehung nach Kategorie (`roll`, nichts 40 %, sonst je 15 %) bleibt nur als Rückfall
## für ein Königreich ohne Partie [Annahme].
##
## „Gute Fraktionen" sind laut Originaltext Zuflucht, Sylvaner und Akademie; „böse" Nekropolis,
## Inferno und Dungeon. Festung (Zwerge) und Bastion (Orks) kamen erst mit den Erweiterungen dazu
## und stehen in keiner der beiden Listen – sie bleiben von diesen Wochen unberührt.
class_name Rules_Weeks
extends RefCounted

const RES_DE := {"gold": "Gold", "wood": "Holz", "ore": "Erz", "mercury": "Quecksilber", "crystal": "Kristall", "sulfur": "Schwefel", "gem": "Edelsteine"}
const CATEGORY_WEIGHTS := {"nothing": 40, "resources": 15, "adventure": 15, "combat": 15, "growth": 15}

## id -> {de: Anzeige „Woche des/der X“, type: NEUTRAL/GOOD/BAD, cat, effekt-Schlüssel…}
##  growth: Wachstums-Schlüssel für Rules_Economy.WEEK_GROWTH_MULT (life/conjunction/fever/disease/plague/creature)
##  creature: Kreaturen-_id der Basiskreatur (Kreaturenwoche)   kill: Anteil sterbender wartender Kreaturen
##  income: {towns, mines, gold_all, mines_res: [Ressourcen]} Multiplikatoren   movement_pct   xp: folly/honor
##  upgrade_mult   join_free
## Kampfwochen (cat "combat", R-110: seit Runde 18 wirklich verrechnet, nicht nur Anzeige) tragen
## kein eigenes Effekt-Feld hier -- kampf_wert(id, schluessel, fraktion, standard) unten schlägt ihre
## Zahlen direkt nach; kampf.gd ruft physischer_schaden_mult/zauberschaden_mult/initiative_mult/
## moral_aus. Der Anzeigetext kommt aus "orig" (weeks_original.json), nicht aus einem "info"-Feld.
const WEEKS := {
	# --- ohne Effekt (Auswahl der Flavor-Wochen, 40_wirtschaft §8.2). rat, bear und salamander führt das Original als
	#     Kreaturenwochen (Schamanin, Bärenreiter, Feuerdrache; `KREATURENWOCHEN`, R-998) -- eine Wachstumsregel
	#     bekommen sie hier nicht, weil ihre Wirkung im Original nicht verfolgt ist. WEEK_OF_RAT heißt im Original
	#     „Woche der Schamanin“ [Daten: weeks_original.json]; der Port nennt sie anders [offen].
	"toad": {"de": "Woche der Kröte", "type": "NEUTRAL", "cat": "nothing"},
	"fox": {"de": "Woche des Fuchses", "type": "NEUTRAL", "cat": "nothing"},
	"rat": {"de": "Woche der Ratte", "type": "NEUTRAL", "cat": "nothing"},
	"rabbit": {"de": "Woche des Hasen", "type": "NEUTRAL", "cat": "nothing"},
	"squirrel": {"de": "Woche des Eichhörnchens", "type": "NEUTRAL", "cat": "nothing"},
	"hamster": {"de": "Woche des Hamsters", "type": "NEUTRAL", "cat": "nothing"},
	"eagle": {"de": "Woche des Adlers", "type": "NEUTRAL", "cat": "nothing"},
	"swan": {"de": "Woche des Schwans", "type": "NEUTRAL", "cat": "nothing"},
	"owl": {"de": "Woche der Eule", "type": "NEUTRAL", "cat": "nothing"},
	"bear": {"de": "Woche des Bären", "type": "NEUTRAL", "cat": "nothing"},
	"salamander": {"de": "Woche des Salamanders", "type": "NEUTRAL", "cat": "nothing"},
	"tiger": {"de": "Woche des Tigers", "type": "NEUTRAL", "cat": "nothing"},
	# --- Ressourcen/Wirtschaft
	# Woche der Feste ×0,5: der Stadt-Getter halbiert nicht, aber sein Aufrufer FUN_00a503f0 halbiert den ganzen
	# Ertragssatz der Stadt per FUN_00a45e90(2) (idiv, zur Null), Merker Statistik+0xa8 [Exe: FUN_00a503f0 0x00a507d4–
	# 0x00a507e8, FUN_00c762a0, FUN_00a45e90(2); bestätigt: Emulation (r130_stadteigenarten, Reparaturrunde R-993) für
	# "towns"]. "mines": die Minen-Getter halbieren nicht (R123), aber derselbe Aufrufer: FUN_00a503f0 läuft über alle
	# Objekte beider Ebenen (CWorld+0x30 = Liste der CAdvMapFloor [Daten: Spielstand], je Ebene Slot 0x28), ruft für
	# jedes Objekt mit Besitzer den Tagesertrag (Slot 6 -- CAdvMapTown, CAdvMapMine 0x00d2aa90, CAdvMapAbanMine,
	# CAdvMapDwarvenWarren …) und halbiert jeden Satz ohne Klassenprüfung, wenn [CWorld+0x58] = 0x3b WEEK_OF_FESTIVALS
	# [Exe: FUN_00a503f0 0x00a507c7–0x00a507e8; A-967; für Minen unbestätigt -- nicht emuliert].
	"festivals": {"de": "Woche der Feste", "type": "BAD", "cat": "resources", "income": {"towns": 0.5, "mines": 0.5}},
	"jewels": {"de": "Woche der Juwelen", "type": "GOOD", "cat": "resources", "income": {"mines": 2.0, "mines_res": ["gem", "crystal"]}},
	"alchemy": {"de": "Woche der Alchemie", "type": "GOOD", "cat": "resources", "income": {"mines": 2.0, "mines_res": ["mercury", "sulfur"]}},
	"gold": {"de": "Woche des Goldes", "type": "GOOD", "cat": "resources", "income": {"gold_all": 2.0}},
	"harvest": {"de": "Woche der Ernte", "type": "GOOD", "cat": "resources", "income": {"mines": 2.0, "mines_res": ["wood", "ore"]}},
	"conjunction": {"de": "Woche der Konjunktion", "type": "GOOD", "cat": "resources", "income": {"towns": 3.0, "mines": 3.0}, "growth": "conjunction"},
	"trade": {"de": "Woche des Handels", "type": "GOOD", "cat": "resources", "info": "[Text]"},
	"forgery": {"de": "Woche der Fälschung", "type": "GOOD", "cat": "resources", "upgrade_mult": 0.5},
	"diplomacy": {"de": "Woche der Diplomatie", "type": "GOOD", "cat": "resources", "join_free": true},
	# --- Abenteuer
	# Achtung: WEEK_OF_FLAME ist im Original eine Kreaturenwoche (Runenpriester, Text „Doppelte Vermehrung für
	# Runenpriester …“) [Exe: FUN_00c76a20; Daten: weeks_original.json]; für +50 % Bewegung gibt es dort keinen Beleg
	# [offen, R-998].
	"flame": {"de": "Woche der Flamme", "type": "GOOD", "cat": "adventure", "movement_pct": 50},
	"winds": {"de": "Woche der Winde", "type": "GOOD", "cat": "adventure", "info": "Seebewegung +50 % (keine Seefahrt umgesetzt)"},
	"folly": {"de": "Woche der Torheit", "type": "BAD", "cat": "adventure", "xp": "folly"},
	"honor": {"de": "Woche der Ehre", "type": "GOOD", "cat": "adventure", "xp": "honor"},
	"meditation": {"de": "Woche der Meditation", "type": "GOOD", "cat": "adventure", "mana_regen_mult": 2.0},
	# --- Kampf: Effekte laut Originalbeschreibung (data/weeks_original.json)
	#   fraktionen: "gut" = Zuflucht/Sylvaner/Akademie, "boese" = Nekropolis/Inferno/Dungeon, "alle"
	#   spell_cost_mult, spell_damage_mult, phys_damage_mult, hp_mult, defence_mult, initiative_mult
	#   moral_delta/glueck_delta, moral_aus, element (nur für diese Schadensart), schule_meisterschaft
	"idleness": {"de": "Woche des Müßiggangs", "type": "BAD", "cat": "combat", "orig": "WEEK_OF_IDLENESS",
		"initiative_mult": 0.8, "fraktionen": "gut"},
	"calm": {"de": "Woche der Gelassenheit", "type": "BAD", "cat": "combat", "orig": "WEEK_OF_CALM",
		"initiative_mult": 0.8, "fraktionen": "boese"},
	"feebleness": {"de": "Woche der Schwachheit", "type": "NEUTRAL", "cat": "combat", "orig": "WEEK_OF_FEEBLENESS",
		"defence_mult": 0.8, "fraktionen": "gut"},
	"infirmity": {"de": "Woche der Gebrechen", "type": "BAD", "cat": "combat", "orig": "WEEK_OF_INFIRMITY",
		"defence_mult": 0.8, "fraktionen": "boese"},
	"sorrow": {"de": "Woche des Kummers", "type": "BAD", "cat": "combat", "orig": "WEEK_OF_SORROW",
		"moral_delta": -2, "glueck_delta": -2, "fraktionen": "gut"},
	"light": {"de": "Woche des Lichts", "type": "BAD", "cat": "combat", "orig": "WEEK_OF_LIGHT",
		"moral_delta": -2, "glueck_delta": -2, "fraktionen": "boese"},
	"hope": {"de": "Woche der Hoffnung", "type": "GOOD", "cat": "combat", "orig": "WEEK_OF_HOPE",
		"moral_delta": 1, "glueck_delta": 1, "fraktionen": "alle"},
	"balance": {"de": "Woche der Waage", "type": "NEUTRAL", "cat": "combat", "orig": "WEEK_OF_BALANCE",
		"moral_aus": true},
	"toughness": {"de": "Woche der Stärke", "type": "GOOD", "cat": "combat", "orig": "WEEK_OF_TOUGHNESS",
		"hp_mult": 1.2, "fraktionen": "alle"},
	"might": {"de": "Woche der Macht", "type": "GOOD", "cat": "combat", "orig": "WEEK_OF_MIGHT",
		"phys_damage_mult": 1.5},
	"magic": {"de": "Woche der Magie", "type": "GOOD", "cat": "combat", "orig": "WEEK_OF_MAGIC",
		"spell_cost_mult": 0.5},
	"mightnmagic": {"de": "Woche von Macht und Magie", "type": "GOOD", "cat": "combat", "orig": "WEEK_OF_MIGHTNMAGIC",
		"phys_damage_mult": 1.5, "spell_cost_mult": 0.5},
	"ether": {"de": "Woche des Äthers", "type": "BAD", "cat": "combat", "orig": "WEEK_OF_ETHER",
		"spell_cost_mult": 2.0},
	"chaos": {"de": "Woche des Chaos", "type": "GOOD", "cat": "combat", "orig": "WEEK_OF_CHAOS",
		"spell_damage_mult": 1.5},
	"water": {"de": "Woche des Wassers", "type": "GOOD", "cat": "combat", "orig": "WEEK_OF_WATER",
		"spell_damage_mult": 1.5, "element": "ice", "summon_mult": 1.5},
	"fire": {"de": "Woche des Feuers", "type": "GOOD", "cat": "combat", "orig": "WEEK_OF_FIRE",
		"spell_damage_mult": 1.5, "element": "fire", "summon_mult": 1.5},
	"earth": {"de": "Woche der Erde", "type": "GOOD", "cat": "combat", "orig": "WEEK_OF_EARTH",
		"spell_damage_mult": 1.5, "element": "earth", "summon_mult": 1.5},
	"air": {"de": "Woche der Luft", "type": "GOOD", "cat": "combat", "orig": "WEEK_OF_AIR",
		"spell_damage_mult": 1.5, "element": "air", "summon_mult": 1.5},
	"firenice": {"de": "Woche des Feuerwerks", "type": "GOOD", "cat": "combat", "orig": "WEEK_OF_FIRENICE",
		"spell_damage_mult": 2.0, "element": "fire+ice"},
	"evocation": {"de": "Woche der Zerstörung", "type": "GOOD", "cat": "combat", "orig": "WEEK_OF_EVOCATION",
		"schule_meisterschaft": "destructive"},
	"abjuration": {"de": "Woche der Entsagung", "type": "GOOD", "cat": "combat", "orig": "WEEK_OF_ABJURATION",
		"schule_meisterschaft": "light"},
	"alteration": {"de": "Woche des Wandels", "type": "GOOD", "cat": "combat", "orig": "WEEK_OF_ALTERATION",
		"schule_meisterschaft": "dark"},
	"conjuration": {"de": "Woche der Beschwörung", "type": "GOOD", "cat": "combat", "orig": "WEEK_OF_CONJURATION",
		"schule_meisterschaft": "summoning"},
	# --- Wachstum
	"plague": {"de": "Woche der Pest", "type": "BAD", "cat": "growth", "growth": "plague", "kill": 1.0},
	"disease": {"de": "Woche der Krankheit", "type": "BAD", "cat": "growth", "growth": "disease", "kill": 2.0 / 3.0},
	"fever": {"de": "Woche des Fiebers", "type": "BAD", "cat": "growth", "growth": "fever", "kill": 0.5},
	"life": {"de": "Woche des Lebens", "type": "GOOD", "cat": "growth", "growth": "life"},
	"peasant": {"de": "Woche des Bauern", "type": "GOOD", "cat": "growth", "growth": "creature", "creature": "Peasant"},
	"archer": {"de": "Woche des Bogenschützen", "type": "GOOD", "cat": "growth", "growth": "creature", "creature": "Archer"},
	"footman": {"de": "Woche des Fußsoldaten", "type": "GOOD", "cat": "growth", "growth": "creature", "creature": "Footman"},
	"griffin": {"de": "Woche des Greifen", "type": "GOOD", "cat": "growth", "growth": "creature", "creature": "Griffin"},
	"gremlin": {"de": "Woche des Gremlins", "type": "GOOD", "cat": "growth", "growth": "creature", "creature": "Gremlin"},
	"pixie": {"de": "Woche der Pixie", "type": "GOOD", "cat": "growth", "growth": "creature", "creature": "Pixie"},
	"imp": {"de": "Woche des Imps", "type": "GOOD", "cat": "growth", "growth": "creature", "creature": "Familiar"},
	"skeleton": {"de": "Woche des Skeletts", "type": "GOOD", "cat": "growth", "growth": "creature", "creature": "Skeleton"},
	"assassin": {"de": "Woche des Assassinen", "type": "GOOD", "cat": "growth", "growth": "creature", "creature": "Scout"},
	"vampire": {"de": "Woche des Vampirs", "type": "NEUTRAL", "cat": "growth", "growth": "creature", "creature": "Vampire"},
}

## Eintrag einer Woche. Kennungen ohne Tabelleneintrag (die 62 wirkungslosen Tierwochen des Kalenders) kommen
## aus data/weeks_original.json: Name und Typ des Originals, keine Wirkung, `synth: true` (R-290).
static func week(id: String) -> Dictionary:
	if WEEKS.has(id): return WEEKS[id]
	return _nachgebildet(id)
static func name_de(id: String) -> String: return str(week(id).get("de", "")) if id != "" else ""

static var _nachbildungen := {}
static func _nachgebildet(id: String) -> Dictionary:
	if id == "": return {}
	if _nachbildungen.has(id): return _nachbildungen[id]
	var orig := "WEEK_OF_" + id.to_upper()
	var o: Dictionary = _orig_daten().get(orig, {})
	var w := {}
	if str(o.get("name", "")) != "":
		w = {"de": str(o.name), "type": str(o.get("typ", "NEUTRAL")) if str(o.get("typ", "")) != "" else "NEUTRAL",
			"cat": "nothing", "orig": orig, "synth": true}
	_nachbildungen[id] = w
	return w

## Kennung des Ports zu einer WEEK_OF_-Kennung des Originals: der Tabelleneintrag mit diesem `orig`, sonst der
## kleingeschriebene Rest (WEEK_OF_BEE -> "bee", nachgebildet aus dem Originaltext).
static var _ids_je_orig := {}
static func id_von_orig(orig: String) -> String:
	if _ids_je_orig.is_empty():
		for k in WEEKS:
			_ids_je_orig[str(WEEKS[k].get("orig", "WEEK_OF_" + str(k).to_upper()))] = str(k)
	return str(_ids_je_orig.get(orig, orig.trim_prefix("WEEK_OF_").to_lower()))

# ---------------------------------------------------------------- Mondkalender (R-290)
## Drei Monde wählen die Woche [Exe: 40_regelfunde R82; bestätigt: Emulation (r82_mondkalender, 5127 Fälle, R-998)]:
## Der Zustand jedes Mondes läuft 0…79 und rückt zu jedem Wochenbeginn um seine Drehung weiter, (Z + R) mod 80, die
## Drehung ungeklammert; dieselbe Funktion schreibt die Phase `min(Zustand div 10, 8 − Zustand div 10)` (0…4) nach
## Mond+8 (FUN_00c8a7e0 0x00c8a7e0). FUN_00c8a130 0x00c8a130 rechnet keine Phase: sie klammert die drei Phasen auf 0…4
## und liest Kalender[Phase 1][Phase 2][Phase 3] (R-998 berichtigt die frühere Zuordnung der Phasenformel zu
## FUN_00c8a130). Beim Anlegen klammert das Original Zustand auf 0…79 und Drehung
## auf 21…119 (FUN_00c8a3c0 0x00c8a3c0). Wie `RandomMoons` die Startwerte würfelt, ist nicht gelesen
## [Annahme: gleichverteilt in diesen Klammern].
const MOND_UMLAUF := 80
const MOND_ZUSTAND_MAX := 79
const MOND_DREHUNG_MIN := 21
const MOND_DREHUNG_MAX := 119
const MONDE := 3
const WOCHE_OHNE := "nothing"          ## WEEK_OF_NOTHING, Nr. 0 in MoonWeeks.xdb [Daten]

static func mondphase(zustand: int) -> int:
	var x := int(zustand / 10)
	return clampi(mini(x, 8 - x), 0, 4)

## Zufällige Startmonde: {zustand: [3], drehung: [3]}.
static func monde_zufaellig(rng: RandomNumberGenerator) -> Dictionary:
	var z: Array = []
	var d: Array = []
	for i in range(MONDE):
		z.append(rng.randi_range(0, MOND_ZUSTAND_MAX))
		d.append(rng.randi_range(MOND_DREHUNG_MIN, MOND_DREHUNG_MAX))
	return {"zustand": z, "drehung": d}

## Die Monde der Karte (map.xdb `<moons>`, A-320): je Mond {State, RotationRate}, geklammert wie das Original
## beim Anlegen – Zustand 0…79, Drehung 21…119 [Exe: FUN_00c8a3c0 0x00c8a3c0; unbestätigt, 40_regelfunde R82].
static func monde_aus_karte(liste: Array) -> Dictionary:
	var z: Array = []
	var d: Array = []
	for i in range(MONDE):
		var m: Dictionary = liste[i] if i < liste.size() and liste[i] is Dictionary else {}
		z.append(clampi(int(m.get("State", 0)), 0, MOND_ZUSTAND_MAX))
		d.append(clampi(int(m.get("RotationRate", 0)), MOND_DREHUNG_MIN, MOND_DREHUNG_MAX))
	return {"zustand": z, "drehung": d}

## Ein Wochenbeginn: jeder Mond rückt um seine Drehung weiter (Zustand mod 80).
static func monde_weiter(monde: Dictionary) -> void:
	if not (monde.get("zustand") is Array) or not (monde.get("drehung") is Array): return
	for i in range(mini(MONDE, Array(monde.zustand).size())):
		monde.zustand[i] = (int(monde.zustand[i]) + int(monde.drehung[i] if i < Array(monde.drehung).size() else 0)) % MOND_UMLAUF

static func mondphasen(monde: Dictionary) -> Array:
	var out: Array = []
	var z: Array = monde.get("zustand", [])
	for i in range(MONDE):
		out.append(mondphase(int(z[i]) if i < z.size() else 0))
	return out

## Der Kalender: 5 Blöcke × 5 Zeilen × 5 Kandidaten (WEEK_OF_-Kennungen) aus data/weeks_original.json
## [Daten: MoonCalendar/Default.xdb bzw. NoMonsterWeeks.xdb]; leer, wenn die Datei ihn nicht trägt.
static func kalender(ohne_monster_kalender: bool = false) -> Array:
	_orig_daten()
	var k: Dictionary = _orig_alles.get("kalender", {}) if _orig_alles is Dictionary else {}
	return Array(k.get("NoMonsterWeeks" if ohne_monster_kalender else "Default", []))

## Die Woche zu diesen Monden, als Kennung des Ports ("" ohne Kalender). `ohne_monsterwochen`: die Karte
## sperrt Kreaturenwochen (MoonCalendarModifications/BlockMonstersWeeks) – dann WEEK_OF_NOTHING
## [Exe: FUN_00c8a130 mit FUN_00c76a20; bestätigt: Emulation (r82_mondkalender, 125 + 150 + 160 Fälle, R-998)] --
## welche Wochen als Kreaturenwochen gelten, steht in `KREATURENWOCHEN` (56, wie FUN_00c76a20).
static func woche_aus_monden(monde: Dictionary, ohne_monsterwochen: bool = false, ohne_monster_kalender: bool = false) -> String:
	var kal := kalender(ohne_monster_kalender)
	if kal.size() != 5 or monde.is_empty(): return ""
	var p := mondphasen(monde)
	var zeile: Array = Array(kal[p[0]])
	if zeile.size() != 5: return ""
	var kand: Array = Array(zeile[p[1]])
	if kand.size() != 5: return ""
	var id := id_von_orig(str(kand[p[2]]))
	if ohne_monsterwochen and ist_kreaturenwoche(id): id = WOCHE_OHNE
	return id

# ------------------------------------------------------------ Astrologenturm (A-320)
## Wie viele Wochen das Original für das Angebot vorausrechnet und wie oft es die Monde höchstens dreht, um eine
## bestellte Woche zu treffen [Exe: FUN_00c8a1d0/FUN_00c8aa80 (777; unbestätigt), FUN_00c8a7e0 (125; bestätigt: Emulation (r82_mondkalender, 750 Fälle, R-998)), R82].
const ASTROLOGE_VORSCHAU := 777
const ASTROLOGE_ANGEBOT := 3
const ASTROLOGE_DREHUNGEN := 125
## Preis einer bestellten Woche [Daten: DefaultStats.xdb AstrologerCallWeekCost, nur Gold 6000].
const ASTROLOGE_PREIS := {"gold": 6000}

## Die Wochen, die die Monde von heute an der Reihe nach wählen (ohne die laufende), `anzahl` Stück.
static func kommende_wochen(monde: Dictionary, anzahl: int, ohne_monsterwochen: bool = false, ohne_monster_kalender: bool = false) -> Array:
	var m := monde.duplicate(true)
	var out: Array = []
	for i in range(anzahl):
		monde_weiter(m)
		out.append(woche_aus_monden(m, ohne_monsterwochen, ohne_monster_kalender))
	return out

## Das Angebot des Astrologen: drei verschiedene Wochen aus den nächsten 777, ohne die laufende
## [Exe: FUN_00c8a1d0/FUN_00c8aa80; unbestätigt]. Welche drei der Kandidaten, liest R82 nicht –
## hier zufällig gleichverteilt [Annahme].
static func astrologen_angebot(monde: Dictionary, laufend: String, rng: RandomNumberGenerator,
		ohne_monsterwochen: bool = false, ohne_monster_kalender: bool = false) -> Array:
	var kand: Array = []
	for id in kommende_wochen(monde, ASTROLOGE_VORSCHAU, ohne_monsterwochen, ohne_monster_kalender):
		if id != "" and id != laufend and not kand.has(id): kand.append(id)
	var out: Array = []
	while out.size() < ASTROLOGE_ANGEBOT and not kand.is_empty():
		var i := rng.randi_range(0, kand.size() - 1) if rng != null else 0
		out.append(kand[i]); kand.remove_at(i)
	return out

## Wochenbeginn mit bestellter Woche: die Monde drehen bis zu 125-mal weiter, bis der Kalender `ziel` liefert
## [Exe: FUN_00c8a7e0; bestätigt: Emulation (r82_mondkalender, 750 Fälle mit und ohne Sperre, R-998)]. true, wenn getroffen; sonst stehen die Monde nach der letzten Drehung.
static func monde_zu_woche(monde: Dictionary, ziel: String, ohne_monsterwochen: bool = false, ohne_monster_kalender: bool = false) -> bool:
	for i in range(ASTROLOGE_DREHUNGEN):
		monde_weiter(monde)
		if woche_aus_monden(monde, ohne_monsterwochen, ohne_monster_kalender) == ziel: return true
	return false

## Die Kreaturenwochen des Originals: FUN_00c76a20 liefert für 56 Wochennummern (Position in RefTables/MoonWeeks.xdb,
## 2…125) eine Kreatur, für alle anderen 0 [Exe: FUN_00c76a20 0x00c76a20; bestätigt: Emulation (r82_mondkalender, 160
## Fälle, R-998)]. Kennung des Ports -> Kreatur des Originals (Enum aus 10_dekompilierung/ausgabe/spiel/enums/creature.txt).
## Nur die Kennzeichnung: sie entscheidet die Sperre BlockMonstersWeeks (`woche_aus_monden`). Eine Wachstumsregel tragen
## nur die zehn WEEKS-Einträge mit `creature`; ob die übrigen 46 im Original das Wachstum verdoppeln, ist nicht verfolgt
## (FUN_00c76a20 liefert die Kreatur, wer sie außerhalb der Sperre nutzt, ist offen) -- hier bleiben sie ohne Wirkung.
const KREATURENWOCHEN := {
	# die 42 Wochen aus 40_wirtschaft §8 (Zuflucht, Akademie, Sylvaner, Inferno, Dungeon, Nekropolis)
	"peasant": "CREATURE_PEASANT", "archer": "CREATURE_ARCHER", "footman": "CREATURE_FOOTMAN",
	"griffin": "CREATURE_GRIFFIN", "priest": "CREATURE_PRIEST", "cavalier": "CREATURE_CAVALIER", "angel": "CREATURE_ANGEL",
	"gremlin": "CREATURE_GREMLIN", "gargoyle": "CREATURE_STONE_GARGOYLE", "golem": "CREATURE_IRON_GOLEM",
	"magi": "CREATURE_MAGI", "genie": "CREATURE_GENIE", "rakshasa": "CREATURE_RAKSHASA", "giant": "CREATURE_GIANT",
	"pixie": "CREATURE_PIXIE", "wardancer": "CREATURE_WAR_DANCER", "woodelf": "CREATURE_WOOD_ELF",
	"druid": "CREATURE_DRUID", "unicorn": "CREATURE_UNICORN", "treant": "CREATURE_TREANT",
	"greendragon": "CREATURE_GREEN_DRAGON", "imp": "CREATURE_IMP", "demon": "CREATURE_DEMON",
	"hellhound": "CREATURE_HELL_HOUND", "succubus": "CREATURE_SUCCUBUS", "nightmare": "CREATURE_NIGHTMARE",
	"balor": "CREATURE_PIT_FIEND", "devil": "CREATURE_DEVIL", "assassin": "CREATURE_ASSASSIN", "witch": "CREATURE_WITCH",
	"minotaur": "CREATURE_MINOTAUR", "rider": "CREATURE_RIDER", "hydra": "CREATURE_HYDRA", "matron": "CREATURE_MATRON",
	"dragon": "CREATURE_DEEP_DRAGON", "skeleton": "CREATURE_SKELETON", "walkingdead": "CREATURE_WALKING_DEAD",
	"ghost": "CREATURE_MANES", "vampire": "CREATURE_VAMPIRE", "lich": "CREATURE_LICH", "wight": "CREATURE_WIGHT",
	"bonedragon": "CREATURE_BONE_DRAGON",
	# die 14 Wochen von Festung und Bastion (Erweiterungen); ihre Texte nennen genau diese Kreatur
	"salamander": "CREATURE_FIRE_DRAGON", "firefly": "CREATURE_WYVERN", "rat": "CREATURE_SHAMAN",
	"cuckoo": "CREATURE_BROWLER", "whale": "CREATURE_THANE", "hyena": "CREATURE_ORC_WARRIOR",
	"swallow": "CREATURE_CYCLOP", "stork": "CREATURE_AXE_FIGHTER", "bear": "CREATURE_BEAR_RIDER",
	"rooster": "CREATURE_ORCCHIEF_BUTCHER", "viper": "CREATURE_CENTAUR", "sheep": "CREATURE_GOBLIN",
	"goat": "CREATURE_DEFENDER", "flame": "CREATURE_RUNE_MAGE",
}

static func ist_kreaturenwoche(id: String) -> bool:
	return KREATURENWOCHEN.has(id)

## Alle Wochen einer Kategorie (sortiert, damit die Ziehung deterministisch ist).
static func of_category(cat: String) -> Array:
	var out := []
	for id in WEEKS:
		if WEEKS[id].cat == cat: out.append(id)
	out.sort()
	return out

## Kategorie gewichtet ziehen, danach gleichverteilt innerhalb der Kategorie. [Annahme, siehe Kopf]
static func roll(rng: RandomNumberGenerator) -> String:
	var total := 0
	for c in CATEGORY_WEIGHTS: total += int(CATEGORY_WEIGHTS[c])
	var r := rng.randi_range(0, total - 1)
	var acc := 0
	var cat := "nothing"
	for c in CATEGORY_WEIGHTS:
		acc += int(CATEGORY_WEIGHTS[c])
		if r < acc: cat = c; break
	var ids := of_category(cat)
	return ids[rng.randi_range(0, ids.size() - 1)]

## Rückfall ohne Partie (Proben, die ein Königreich allein aufsetzen): Woche 1 ohne Ereignis, danach `roll`
## [Annahme]. Im Spiel führt Rules_Runde die Mondwoche, und Kingdom._new_week übernimmt sie (R-290).
static func roll_for_week(week_number: int, rng: RandomNumberGenerator) -> String:
	return "" if week_number <= 1 else roll(rng)

# ---------------------------------------------------------------- Effekt-Abfragen
## Wachstumsschlüssel für Rules_Economy.weekly_growth (creature_id: _id der Basiskreatur der Behausung).
static func growth_key(id: String, creature_id: String = "") -> String:
	var w := week(id)
	var g := str(w.get("growth", "none"))
	if g == "creature": return "creature" if creature_id != "" and creature_id == str(w.get("creature", "")) else "none"
	return g

## Anteil der wartenden Kreaturen, die zu Wochenbeginn sterben (Pest 1, Krankheit ⅔, Fieber ½; mind. 1 bleibt außer Pest).
static func kill_fraction(id: String) -> float: return float(week(id).get("kill", 0.0))

## Wartender Vorrat nach dem Sterben (50_offene §4: „mind. 1 bleibt“ bei Krankheit/Fieber; Pest leert alles).
static func survivors(available: int, id: String) -> int:
	var k := kill_fraction(id)
	if k <= 0.0: return available
	if k >= 1.0: return 0
	return maxi(1, int(floor(available * (1.0 - k)))) if available > 0 else 0

## Einkommensfaktor für eine Quelle: source = "towns" | "mines", Ressource r.
static func income_mult(id: String, source: String, r: String) -> float:
	var inc: Dictionary = week(id).get("income", {})
	var m := 1.0
	if inc.has(source):
		var only: Array = inc.get("mines_res", [])
		if source != "mines" or only.is_empty() or only.has(r): m *= float(inc[source])
	if r == "gold" and inc.has("gold_all"): m *= float(inc.gold_all)
	return m

static func movement_pct(id: String) -> int: return int(week(id).get("movement_pct", 0))
static func xp_key(id: String) -> String: return str(week(id).get("xp", "none"))
static func upgrade_mult(id: String) -> float: return float(week(id).get("upgrade_mult", 1.0))
static func join_free(id: String) -> bool: return bool(week(id).get("join_free", false))

## Astrologenmeldung zum Wochenbeginn (deutsch).
static func announce(id: String) -> String:
	if id == "": return "Die Astrologen verkünden: eine gewöhnliche Woche."
	var w := week(id)
	var fx := effect_text(id)
	return "Die Astrologen verkünden: %s.%s" % [w.de, (" " + fx) if fx != "" else ""]

static func effect_text(id: String) -> String:
	var w := week(id)
	if w.is_empty(): return ""
	var parts := []
	if w.has("income"):
		var inc: Dictionary = w.income
		if inc.has("gold_all"): parts.append("Gold aus allen Quellen ×%d" % int(inc.gold_all))
		elif inc.has("mines_res"): parts.append("Minen für %s ×%d" % [", ".join(inc.mines_res.map(func(r): return RES_DE[r])), int(inc.mines)])
		elif float(inc.get("towns", 1.0)) < 1.0: parts.append("Einkommen aus Städten und Minen halbiert")
		else: parts.append("Erträge aus Minen und Städten ×%d" % int(inc.towns))
	match str(w.get("growth", "")):
		"plague": parts.append("alle Behausungen leer, kein Wachstum")
		"disease": parts.append("⅔ der wartenden Kreaturen sterben, ⅓ Wachstum")
		"fever": parts.append("½ der wartenden Kreaturen sterben, ½ Wachstum")
		"life": parts.append("Wachstum ×2")
		"conjunction": parts.append("Wachstum ×3")
		"creature": parts.append("Wachstum ×2 für %s (inkl. Aufwertungen)" % str(w.creature))
	if w.has("movement_pct"): parts.append("Bewegung +%d %%" % int(w.movement_pct))
	if w.has("xp"): parts.append("Kampf-Erfahrung " + ("halbiert" if w.xp == "folly" else "×2"))
	if w.has("upgrade_mult"): parts.append("Aufwertung zum halben Preis")
	if w.has("join_free"): parts.append("Neutrale, die gegen Gold beitreten würden, treten gratis bei")
	if w.has("mana_regen_mult"): parts.append("Mana-Regeneration ×2")
	if w.has("info"): parts.append(str(w.info))
	return "" if parts.is_empty() else "Wirkung: " + "; ".join(parts) + "."

# ---------------------------------------------------------------- Originaltexte (Runde 18)
## data/weeks_original.json: 125 Wochen mit dem deutschen Namen und der Beschreibung aus dem Spiel.
## Wird einmal geladen; fehlt die Datei, gelten die Namen aus der Tabelle oben.
static var _orig := {}
static var _orig_alles := {}
static var _orig_geladen := false

static func _orig_daten() -> Dictionary:
	if _orig_geladen: return _orig
	_orig_geladen = true
	var pfad := "res://data/weeks_original.json"
	if not FileAccess.file_exists(pfad):
		# Frueher fiel das still auf die Tabellennamen zurueck. Weil die fuer viele
		# Wochen zufaellig gleich lauten, blieb ein Test gruen, obwohl die Quelle
		# fehlte -- ein Rueckfall, der luegt, ist schlimmer als keiner.
		push_warning(("Rules_Weeks: %s fehlt. Namen kommen aus der Tabelle, "
			+ "Originalbeschreibungen bleiben leer. Neu erzeugen mit "
			+ "tools/build_weeks_json.py") % pfad)
		return _orig
	var d = JSON.parse_string(FileAccess.get_file_as_string(pfad))
	if d is Dictionary:
		_orig = d.get("wochen", {})
		_orig_alles = d
	else:
		push_warning("Rules_Weeks: %s ist kein gueltiges JSON." % pfad)
	return _orig


## Sind die Originaltexte geladen? Der Test prueft damit die Herkunft, nicht nur den Text --
## sonst besteht er auch dann, wenn der Rueckfall auf die Tabelle zufaellig dasselbe liefert.
static func original_daten_vorhanden() -> bool:
	return not _orig_daten().is_empty()

## Originalname der Woche ("Woche der Schwachheit"), sonst der Tabellenname.
static func original_name(id: String) -> String:
	var w := week(id)
	var o: Dictionary = _orig_daten().get(str(w.get("orig", "")), {})
	return str(o.get("name", "")) if str(o.get("name", "")) != "" else str(w.get("de", ""))

## Originalbeschreibung der Woche, sonst "".
static func original_text(id: String) -> String:
	var w := week(id)
	var o: Dictionary = _orig_daten().get(str(w.get("orig", "")), {})
	return str(o.get("desc", ""))

# ---------------------------------------------------------------- Kampfeffekte (Runde 18)
## Gute/böse Fraktionen laut Originaltext. Festung und Bastion stehen in keiner Liste.
const GUTE_FRAKTIONEN := ["Haven", "Preserve", "Academy"]
const BOESE_FRAKTIONEN := ["Necromancy", "Inferno", "Dungeon"]

## Gilt der Wocheneffekt für diese Fraktion?
static func trifft_fraktion(id: String, fraktion: String) -> bool:
	var wer := str(week(id).get("fraktionen", ""))
	match wer:
		"alle": return true
		"gut": return GUTE_FRAKTIONEN.has(fraktion)
		"boese": return BOESE_FRAKTIONEN.has(fraktion)
		_: return false

## Zahlenwert eines Kampfeffekts für eine Fraktion (schluessel z. B. "defence_mult").
## Wochen mit Fraktionsbindung wirken nur dort; Wochen ohne Bindung (Zauberkosten, Schaden) immer.
static func kampf_wert(id: String, schluessel: String, fraktion: String, standard: float) -> float:
	var w := week(id)
	if not w.has(schluessel): return standard
	if w.has("fraktionen") and not trifft_fraktion(id, fraktion): return standard
	return float(w[schluessel])

## Moral-/Glücksänderung der Woche für eine Fraktion.
static func moral_delta(id: String, fraktion: String) -> int:
	return int(kampf_wert(id, "moral_delta", fraktion, 0.0))

static func glueck_delta(id: String, fraktion: String) -> int:
	return int(kampf_wert(id, "glueck_delta", fraktion, 0.0))

## Woche der Waage: Moral und Glück haben keine Auswirkung.
static func moral_aus(id: String) -> bool:
	return bool(week(id).get("moral_aus", false))

## Faktor auf die Zauberkosten (Woche der Magie ½, Woche des Äthers ×2).
static func zauberkosten_mult(id: String) -> float:
	return float(week(id).get("spell_cost_mult", 1.0))

## Faktor auf Zauberschaden; element = "fire"/"ice"/"earth"/"air"/"" (Element des Zaubers).
static func zauberschaden_mult(id: String, element: String = "") -> float:
	var w := week(id)
	if not w.has("spell_damage_mult"): return 1.0
	var e := str(w.get("element", ""))
	if e == "": return float(w["spell_damage_mult"])                 # Chaos: alle Zauber
	if e == "fire+ice": return float(w["spell_damage_mult"]) if element in ["fire", "ice"] else 1.0
	return float(w["spell_damage_mult"]) if element == e else 1.0

## Faktor auf nicht-magischen Schaden (Woche der Macht, Woche von Macht und Magie).
static func physischer_schaden_mult(id: String) -> float:
	return float(week(id).get("phys_damage_mult", 1.0))

## Faktor auf die Trefferpunkte (Woche der Stärke).
static func hp_mult(id: String, fraktion: String) -> float:
	return kampf_wert(id, "hp_mult", fraktion, 1.0)

## Faktor auf Verteidigung bzw. Initiative (Wochen der Schwachheit/Gebrechen/Gelassenheit/Müßiggang).
static func verteidigung_mult(id: String, fraktion: String) -> float:
	return kampf_wert(id, "defence_mult", fraktion, 1.0)

static func initiative_mult(id: String, fraktion: String) -> float:
	return kampf_wert(id, "initiative_mult", fraktion, 1.0)

## Zauberschule, die in dieser Woche auf Höchststufe gewirkt wird ("" = keine).
static func meisterschule(id: String) -> String:
	return str(week(id).get("schule_meisterschaft", ""))
