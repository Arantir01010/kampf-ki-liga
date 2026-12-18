## Rules_Objects – Wirkung besuchbarer Kartengebäude (AdvMapBuilding/AdvMapShrine), reine Logik ohne Nodes.
##
## Quellen: mechanik_docs/40_wirtschaft_stadt_ki.md §5.1 (AoH Map Locations 3.0 + DefaultStats), 00_kompendium §1.4,
## 50_offene §10 (Sichtradius), 40_wirtschaft §3.3 (Bergfestung-Preisstaffel); A-720: Sanktuarium, Schrein aller Götter,
## Diebeshöhle und Gedächtnismentor nach der EXE (40_regelfunde R139).
##
## Zustand am Helden (Dictionary): visited {key: true} (einmal je Held), visited_day {key: Tag} (1×/Tag), visited_week
## {key: Woche} (1×/Woche), temp {luck, morale, attack, defence, initiative, initiative_pct, speed, hp_pct} + temp_sources {key: true}
## (bis zum nächsten Kampf; clear_temp nach jedem Kampf), stables_week (Woche mit +600 BP/Tag).
## Zustand im Königreich: weekly {key: Woche} (erster Besucher der Woche: Wassermühle, Windmühle, Garten).
## Objektfeste Zufallswerte (Baumvariante, Schreinzauber, Hexenhaus-Fertigkeit) werden im Kartenobjekt gespeichert.
##
## visit() liefert {msg, done, choice: [{id, label}] (Dialog nötig), mp: BP-Bonus, mp_lost: Rest-BP verfallen, xp, stat,
## fenster: Hülle, die die Kartenszene öffnet (A-250)}. `xp` gilt auch bei `done: false` (Opferaltar: Frage geht weiter).
## Wird ein Dialog beantwortet, ruft man visit() erneut mit ctx.choice = id.
## Karten-Shared-Namen dieser Karte: Arena, Mercenary_Camp, Marletto_Tower, Star_Axis (Planetarium), Garden_Of_Revelation
## (= Kristall der Offenbarung [Annahme: gleicher Effekt +1 Wissen]), Learning_Stone (= Dolmen des Wissens), Tree_of_Knowledge,
## Fountain_Of_Youth, Rally_Flag, Stables, Magic_Well, Idol_Of_Fortune, Temple, Faerie_Ring, Fountain_Of_Fortune, Windmill,
## Redwood_Observatory, Witch_Hut, Shrine_Of_Magic_1..3, SpellMentor (= Gedächtnismentor [Annahme]), RandomSancutuary
## (= Schrein aller Götter, Fortuitous_Sanctuary -- A-900; das Sanktuarium zum Betreten ist MapObjects/Sanctuary), Den_Of_Thieves, Black_Market, Trading_Post, SpellShop, Eye/Hut_Of_Magi,
## SacrificeAltar (Opferaltar, A-250: böse Helden → Fenster SacrificeAltar der Karte, gute → Artefakte im Auswahldialog),
## Obelisk (A-150: Teile der Puzzlekarte einmal je Spieler, Rules_Puzzle; ctx.gral und ctx.spieler_id vom Königreich),
## Kreaturenbanken (Crypt, Dragon_Utopia, MagiVault …) gehen an Rules_Banken (A-130); Subterranean_Gate_In/Out
## (Teleport, nicht umgesetzt).
class_name Rules_Objects
extends RefCounted

const Banken := preload("res://rules/banken.gd")   # Kreaturenbanken (A-130)
const Spezial := preload("res://rules/spezialgebaeude.gd")   # Opferaltar (A-250)
const Puzzle := preload("res://rules/puzzle.gd")   # Obelisk (A-150)

const STAT_DE := {"attack": "Angriff", "defence": "Verteidigung", "spellpower": "Zauberkraft", "knowledge": "Wissen"}
const FOUNTAIN_OF_YOUTH_MP := 400        # VisitFountainOfYouthMovementBonus [Daten]
const RALLY_FLAG_MP := 400               # VisitRallyFlagMovementBonus [Daten]
const OASIS_MP := 800                    # VisitOasisMovementBonus [Daten]
const STABLES_MP := 600                  # VisitStablesMovementBonus / ForWeekStablesMaxLandMovementBonus [Daten]
const LEARNING_STONE_XP := 1000
const LIBRARY_MIN_LEVEL := 10
const WATER_MILL_GOLD := [500, 1000]     # Woche 1 / danach
const WINDMILL_RANGE := [3, 6]
## A-600: Der Garten würfelt 1–2: 500 Gold oder 5 Edelsteine, keine Wahl; einmal je Woche und Objekt für alle Spieler
## [Exe: NWorld::CAdvMapBuilding::vslot3_o280 0x00d418cc, Fall BUILDING_MYSTICAL_GARDEN 0x00d3db91; bestätigt: A2S2
## 26.09.2026 +500 Gold ohne Rückfrage, 09_spielagent/50_erkenntnisse.md Nr. 82].
const GARDEN_GOLD := 500
const GARDEN_GEMS := 5
## A-600: Fundobjekte, je Objekt einmal (für alle Spieler) [Exe: vslot3_o280, Fälle BUILDING_SKELETON 0x00d3e1c7,
## BUILDING_WAGON 0x00d3de73, BUILDING_TOMB_OF_THE_WARRIOR 0x00d3fb74; unbestätigt]. Würfel je 1–10.
const SKELETT_ARTEFAKT_AB := 9           # 9–10 (20 %): ein kleines oder großes Artefakt, sonst nichts
const KARREN_NICHTS_BIS := 1             # 1 (10 %): nichts
const KARREN_ROHSTOFF_BIS := 5           # 2–5 (40 %): ein Rohstoff außer Gold, 2–5 Stück; 6–10 (50 %): kleines Artefakt
const KARREN_MENGE := [2, 5]
const KARREN_ROHSTOFFE := ["wood", "ore", "mercury", "crystal", "sulfur", "gem"]
const KRIEGERGRAB_MORAL := -3            # bis zum nächsten Kampf, stapelt nicht; dazu ein großes Artefakt
## Texte [Daten-Text: Text/Game/Buildings/<Objekt>/*.txt]
const TEXT_NICHTS := "Nichts Interessantes übrig."                     # Skeleton/FoundNothing.txt
const TEXT_KARREN := "Ein paar Rohstoffe sind übrig."                  # Wagon/FirstVisit.txt
const TEXT_GRAB := "[Text]"
const TEXT_GRAB_UMSONST := "[Text]"
const TEXT_GRAB_LEER := "Das Grab ist leer."
const TEXT_GARTEN := "[Text]"
const TEXT_DIESE_WOCHE := "In dieser Woche bereits besucht"          # BuildingsCommon/AlreadyVisitedThisWeek.txt
const TREE_GOLD := 2000                  # A-710 [Exe: Besuchsfall 59 bei 0x00d3f5bd; R138]
const TREE_GEMS := 10
const SIRENS_KILL := 0.3
const REDWOOD_RADIUS := 30
## Hütte des Magus (A-140): aufgedeckt wird ein Kreis um jedes Auge des Magus, Radius 10, für den Spieler und seine
## Verbündeten [Exe: Besuchsfall 33 bei 0x00d3d5ce -> FUN_00a479e0; Gegenprobe Mammutbaum 30 an derselben Stelle; R138].
## Vorher 5 [Annahme wie H3].
const MAGUS_RADIUS := 10
const HILL_FORT_PCT := [0, 0, 50, 100, 125, 150, 175, 200]   # Index = Stufe (1 gratis … 7 = 200 %)
const SANCTUARY_DAY := ["", "attack3", "morale", "defence3", "luck", "initiative", "attack2defence2", "speed"]

## Namensalias (Karte → Regelname) und deutsche Namen.
const ALIAS := {"Star_Axis": "Planetarium", "Garden_Of_Revelation": "Crystal_Of_Revelation", "Learning_Stone": "Dolmen_Of_Knowledge",
	"SpellMentor": "Memory_Mentor",
	# A-900: RandomSancutuary (Schreibfehler des Originals) ist der Schrein aller Götter [Daten: MapObjects/H5A2/
	# RandomSancutuary.xdb <Type>BUILDING_FORTUITOUS_SANCTUARY, Text/Game/Buildings/RandomSanctuary/Name.txt] -- bis A-900
	# stand hier "Sanctuary", der Held ging hinein wie ins Sanktuarium (A-730) statt den Wochentagsbonus zu bekommen.
	"RandomSancutuary": "Fortuitous_Sanctuary", "Shrine_Of_Magic_1": "Shrine_1", "Shrine_Of_Magic_2": "Shrine_2",
	"Shrine_Of_Magic_3": "Shrine_3", "Shrine_Of_Magic_Incantation": "Shrine_1", "Shrine_Of_Magic_Gesture": "Shrine_2",
	"Shrine_Of_Magic_Thought": "Shrine_3", "Water_Wheel": "Water_Mill", "Mermaids": "Mermaid_Rocks", "Swan_Pond": "Scarlet_Swan_Lake",
	# Namensvarianten der Originalkarten (R-040): Schneefassungen und Schreibweisen ohne Unterstrich
	# haben eigene Shared-Dateien, aber denselben <Type> (BUILDING_WAR_ACADEMY usw.)
	# [Daten: MapObjects/*.(AdvMapBuildingShared).xdb].
	"Windmill_Snow": "Windmill", "Water_Wheel_Snow": "Water_Mill", "WarAcademy": "War_Academy",
	# A-600: der Garten des kleinen Volks heißt auf den Originalkarten Mystical_Garden (42 Objekte, <Type>
	# BUILDING_MYSTICAL_GARDEN, Name „Garten des kleinen Volks“ [Daten: MapObjects/Mystical_Garden*.xdb, Text name.txt])
	"Mystical_Garden": "Garden_Of_Wee_Folk", "Mystical_Garden_Snow": "Garden_Of_Wee_Folk",
	"TombOfTheWarrior_Snow": "TombOfTheWarrior",
	# A-600: ShamanOfNommads (32 Objekte) ist der Schrein der Mutter Erde (<Type> BUILDING_NOMADS_SHAMAN, Name und Text
	# „Schrein der Mutter Erde“, „+10% Lebenspunkte für die Armee“ [Daten: MapObjects/H5A2/ShamanOfNommads.xdb,
	# Text/Game/Buildings/NomadsShaman]). Die Kartenrequisiten Mausoleum, InvisibleBuilding(2), InvisibleGraveYard und
	# PanzerKlein tragen <Type> BUILDING_EYE_OF_MAGI -- sie sind Augen des Magus [Daten].
	"ShamanOfNommads": "Shrine_Of_Mother_Earth", "Mausoleum": "Eye_Of_Magi", "InvisibleBuilding": "Eye_Of_Magi",
	"InvisibleBuilding2": "Eye_Of_Magi", "InvisibleGraveYard": "Eye_Of_Magi", "PanzerKlein": "Eye_Of_Magi",
	"WarAcademy_Snow": "War_Academy", "SchoolofMagic": "Magic_School", "School_of_Magic_Snow": "Magic_School",
	"LibraryOfEnlightenment": "Library_Of_Enlightenment", "LibraryOfEnlightenment_Snow": "Library_Of_Enlightenment",
	"Redwood_Observatory_Snow": "Redwood_Observatory", "Lake_Of_Scarlett_Swan": "Scarlet_Swan_Lake",
	"Lake_Of_Scarlett_Swan_Fixed": "Scarlet_Swan_Lake", "Dragon_Utopia_Snow": "Dragon_Utopia",
	# A-460: zweites Modell der Bergfestung, gleicher <Type>BUILDING_HILL_FORT</Type>
	# [Daten: MapObjects/Hill_Fort_2.(AdvMapHillFortShared).xdb]
	"Hill_Fort_2": "Hill_Fort"}
const NAME_DE := {"Arena": "Arena", "Mercenary_Camp": "Söldnerlager", "Marletto_Tower": "Marlettoturm", "Planetarium": "Planetarium",
	"Crystal_Of_Revelation": "Garten der Offenbarung", "Magic_School": "Magieschule", "War_Academy": "Kriegsakademie",
	"Library_Of_Enlightenment": "Bibliothek der Erleuchtung", "Dolmen_Of_Knowledge": "Dolmen des Wissens",
	"Tree_of_Knowledge": "Sylannas Älteste", "Witch_Hut": "Hexenhaus", "Memory_Mentor": "Gedächtnismentor", "Shrine_1": "Schrein der magischen Beschwörung",
	"Shrine_2": "Schrein der magischen Geste", "Shrine_3": "Schrein der magischen Gedanken", "Faerie_Ring": "Feenring",
	"Mermaid_Rocks": "Meerjungfrauenfelsen", "Fountain_Of_Fortune": "Quelle des Schicksals", "Scarlet_Swan_Lake": "See des Scharlachroten Schwans",
	"Buoy": "Boje", "Temple": "Tempel", "Idol_Of_Fortune": "Glücksgötze", "Fortuitous_Sanctuary": "Schrein aller Götter",
	"Shrine_Of_Mother_Earth": "Schrein der Mutter Erde", "Fountain_Of_Youth": "Jungbrunnen", "Rally_Flag": "Verblichene Flagge", "Oasis": "Oase",
	"Stables": "Stallungen", "Magic_Well": "Geheimnisvoller Brunnen", "Magic_Spring": "Quelle der geheimnisvollen Erneuerung",
	"Water_Mill": "Wassermühle", "Windmill": "Windmühle", "Garden_Of_Wee_Folk": "Garten des kleinen Volks", "Hill_Fort": "Bergfestung",
	"SacrificeAltar": "Opferaltar", "Sirens": "Sirenen", "Redwood_Observatory": "Aussichtsplattform", "Sanctuary": "Sanktuarium", "Den_Of_Thieves": "Taverne", "Lighthouse": "Leuchtturm", "Whirlpool": "Strudel", "Skeleton": "Skelett", "Wagon": "Karren", "TombOfTheWarrior": "Kriegergrab",
	"Black_Market": "Artefakthändler", "Trading_Post": "Handelsstation", "SpellShop": "Arkane Bibliothek", "Eye_Of_Magi": "Auge des Magus",
	"Hut_Of_Magi": "Hütte des Magus", "Dragon_Utopia": "Drachenutopia", "Subterranean_Gate_In": "Tor zur Unterwelt",
	"Subterranean_Gate_Out": "Tor zur Unterwelt", "MagmaShrine": "Magmaschrein",
	"House_Of_Astrologer": "Astrologenturm"}
## Magmaschrein (R-470): lehrt eine Rune bis Kreis 3 statt eines Zaubers
## [Daten: MapObjects/MagmaShrine.(AdvMapShrineShared).xdb RunicMagic true, MaxRunicMagicLevel 3].
const MAGMASCHREIN_KREIS := 3

static func canonical(shared_name: String) -> String: return str(ALIAS.get(shared_name, shared_name))

## Objektarten, deren Besuch `visit` regelt (Kingdom.visit → _visit_building). Die Bergfestung steht in den
## Kampagnenkarten meist als eigene Art `AdvMapHillFort` (A-460: 18 Objekte in A2C1M1–A2C3M4), sonst als
## `AdvMapBuilding` -- beide Shared-Dateien tragen <Type>BUILDING_HILL_FORT</Type> [Daten: MapObjects/Hill_Fort.
## (AdvMapHillFortShared).xdb, Hill_Fort.(AdvMapBuildingShared).xdb].
const GEBAEUDE_ARTEN := ["AdvMapBuilding", "AdvMapShrine", "AdvMapSphinx", "AdvMapHillFort"]
static func ist_gebaeude(kind: String) -> bool: return GEBAEUDE_ARTEN.has(kind)
static func name_de(shared_name: String) -> String:
	var c := canonical(shared_name)
	return str(NAME_DE.get(c, c.replace("_", " ")))
static func is_known(shared_name: String) -> bool: return NAME_DE.has(canonical(shared_name))

## R-895: Das Feld, das das Original einem Kartenskript für ein Objekt meldet (GetObjectPosition, IsObjectInRegion,
## IsObjectVisible; scripts/kartenskript_welt._position). A-971: Eine Zufallsstadt meldet ihr Kartenfeld plus den Versatz
## ihrer Fraktion (`stadt_versatz`) -- A2M12 9/85 -> 9/86 (0°), 84/10 -> 85/10 (270°), 14/16 -> 13/16 (90°), Unterwelt
## 57/14 -> 58/14, 14/64 -> 14/65 [Aufnahme hand_a760_20261006_095704, Konsole 095758; Spielstand save_4]. Eine feste
## Stadt meldet ihr Kartenfeld [Spielstand save_10 (A2M10) und save_59 (A2M1): Lage = Pos aus map.xdb]; R-895 hatte den
## Versatz (0, 1) aus den Zufallsstädten von A2M12 allen Städten gegeben. Alle anderen Objekte melden ihren Anker, die
## gerundete Position wie HeroController.anker (A-180) [Annahme: nicht gemessen; die Kampagnenskripte fragen Minen und
## Bauwerke nur für Kamera, Effekte und Laufziele ab].
static func skript_feld(o: Dictionary) -> Vector2i:
	var a := Vector2i(roundi(float(o.get("x", 0.0))), roundi(float(o.get("y", 0.0))))
	if str(o.get("kind", "")) != "AdvMapTown": return a
	return a + stadt_versatz(o)


## A-971: Lochfelder, Effekt und Versatz je Stadtfraktion (data/stadt_karte.json aus tools/build_stadt_karte_json.py).
const JsonDatei := preload("res://rules/json_datei.gd")   # T-952: der eine Leser, schreibgeschützt
static var _stadt_karte_daten: Dictionary = {}

static func stadt_karte() -> Dictionary:
	if _stadt_karte_daten.is_empty(): _stadt_karte_daten = JsonDatei.woerterbuch("res://data/stadt_karte.json")
	return _stadt_karte_daten


## A-971: Um wie viele Felder das Modell einer Zufallsstadt gegen ihr Kartenfeld rückt, mit der Stadt gedreht wie
## HeroController.object_tiles (Vierteldrehungen gegen den Uhrzeigersinn). Wird eine Zufallsstadt (RandomTown.xdb) zu einer
## Fraktion, setzt das Original die Stadt der Fraktion auf Pos + <FitRandomTownMaskPositionShift> ihrer AdvMapTownShared
## [Daten: Heaven/Academy/Dungeon/Fortress/Inferno (0, 1), Necromancy/Preserve (0, 0), Orc_Stronghold (1, 0)]; damit decken
## sich Sperr-, Eingangs- und Fahnenfeld der Fraktion mit denen von RandomTown.xdb (Dungeon: ein Sperrfeld weniger).
## Belegt an 21 Städten in Spielständen des Originals (Lage CAdvMapObject 7, alle vier Drehungen, alle Versätze):
## A2M12 9/85 Heaven -> 9/86, 84/10 270° Heaven/Academy/Inferno -> 85/10, 14/16 90° Academy/Fortress/Dungeon -> 13/16
## (save_4, save_91, save_92); Erbschaft 66/9 180° Dungeon -> 66/8, Preserve -> 66/9, 91/64 90° Dungeon -> 90/64,
## Orc_Stronghold -> 91/65 (save_12, save_93). Feste Städte rücken nicht (Versatz 0).
## Sperr- und Eingangsfelder der Zufallsstadt (objects.json, RandomTown.xdb) gelten unverändert; das Kartenfeld x/y bleibt
## der Schlüssel der Stadt (Kingdom.ort_schluessel, Spielstände des Ports). Rücken müssen nur Modell und Lochfelder
## (map_view, A-971) und das Feld für Kartenskripte (`skript_feld`).
static func stadt_versatz(o: Dictionary) -> Vector2i:
	if str(o.get("kind", "")) != "AdvMapTown" or not bool(o.get("random_town", false)): return Vector2i.ZERO
	var roh = Dictionary(stadt_karte().get(str(o.get("faction", "")), {})).get("versatz", [0, 0])
	if not (roh is Array) or (roh as Array).size() < 2: return Vector2i.ZERO
	var v := Vector2i(int(roh[0]), int(roh[1]))
	for i in range(posmod(int(round(float(o.get("rot", 0.0)) / (PI / 2.0))), 4)): v = Vector2i(-v.y, v.x)
	return v

# ---------------------------------------------------------------- Zustand am Helden
static func ensure(hero: Dictionary) -> void:
	var h := Rules_Held.von(hero)
	for k in ["visited", "visited_day", "visited_week", "temp", "temp_sources"]:
		if not h.hat(k): h.set(k, {})                   # lauter Eigenschaften der Sicht (Stolperstein 143.1)
	if not h.hat("stables_week"): h.stables_week = -1

static func has_visited(hero, key: String) -> bool: return hero != null and Rules_Held.von(hero).visited_lesen().has(key)


## A-410: Gilt das Objekt für diesen Helden als besucht -- nach der Regel, mit der es seinen Besuch bucht? Einmal je Held
## (`visited`), bis zum nächsten Kampf (`temp_sources`: Quelle des Schicksals, Feenring, Tempel, Glücksgötze …), heute
## (`visited_day`: Jungbrunnen, Geheimnisvoller Brunnen) oder in dieser Woche (`visited_week`). Nur `visited` zu fragen
## ließ die Quelle des Schicksals auch nach dem Besuch „(Nicht besucht)“ zeigen (Nutzerbefund 24.09.2026).
static func besucht(hero, key: String, day_abs: int = -1, week_abs: int = -1) -> bool:
	if hero == null: return false
	var h := Rules_Held.von(hero)
	if h.visited_lesen().has(key) or h.temp_sources_lesen().has(key): return true
	if day_abs >= 0 and int(h.visited_day_lesen().get(key, -99)) == day_abs: return true
	if week_abs >= 0 and int(h.visited_week_lesen().get(key, -99)) == week_abs: return true
	return false

## Vorübergehende Boni (bis zum nächsten Kampf) – nach jedem Kampf löschen.
static func clear_temp(hero) -> void:
	if hero == null: return
	Rules_Held.von(hero).temp = {}; Rules_Held.von(hero).temp_sources = {}

static func temp(hero, k: String) -> int: return int(Rules_Held.von(hero).temp_lesen().get(k, 0)) if hero != null else 0

static func _add_temp(hero: Dictionary, key: String, bonus: Dictionary) -> String:
	if Rules_Held.von(hero).temp_sources.has(key): return ""
	Rules_Held.von(hero).temp_sources[key] = true
	var parts := []
	const DE := {"luck": "Glück", "morale": "Moral", "attack": "Angriff", "defence": "Verteidigung", "initiative_pct": "Initiative",
		"initiative": "Initiative", "speed": "Geschwindigkeit", "hp_pct": "Trefferpunkte"}
	for k in bonus:
		Rules_Held.von(hero).temp[k] = int(Rules_Held.von(hero).temp.get(k, 0)) + int(bonus[k])
		parts.append("%+d%s %s" % [int(bonus[k]), " %" if k.ends_with("_pct") else "", DE.get(k, k)])
	return ", ".join(parts) + " bis zum nächsten Kampf"

## Tagesbewegungsbonus der Stallungen (+600 bis Wochenende) für die laufende Woche.
static func stables_bonus(hero, week_abs: int) -> int:
	return STABLES_MP if hero != null and Rules_Held.von(hero).stables_week == week_abs else 0

# ---------------------------------------------------------------- Preise/Formeln
## Gedächtnismentor: 500 · max(1, ⌈√Stufe⌉) Gold je Verlernschritt -- erst die Wurzel aufrunden, dann mal 500: Stufe 1 500,
## 2–4 1000, 5–9 1500, 10–16 2000 [Exe: CHero::vslot207 0x00c29020 (sqrtsd, Aufrunden, imul 0x1f4); unbestätigt] (A-720).
## Vorher ceil(500·√Stufe) [Fan-Quelle, 50_offene §4.3]: Stufe 10 gab 1582 statt 2000.
const MENTOR_GOLD := 500
static func mentor_cost(level: int) -> int: return MENTOR_GOLD * maxi(1, int(ceil(sqrt(float(maxi(level, 1))))))

## Bergfestung: Aufwertungspreis je Kreaturenstufe (Stufe 1 gratis, 2 = 50 %, 3 = 100 %, … 7 = 200 %) auf die Preisdifferenz.
static func hill_fort_cost(tier: int, base_cost: Dictionary) -> Dictionary:
	var pct: int = HILL_FORT_PCT[clampi(tier, 1, 7)]
	var out := {}
	for r in base_cost:
		var v := int(floor(int(base_cost[r]) * pct / 100.0))
		if v > 0: out[r] = v
	return out

## Bergfestung (A-140): mögliche Aufwertungen einer Kreatur -- alle aufgewerteten Kreaturen mit dieser BaseCreature,
## auch die zweite Aufwertung aus Tribes of the East [Daten: creatures.json Upgrade, BaseCreature]. Sortiert.
static func bergfestung_ziele(key: String, creatures: Dictionary) -> Array:
	var c: Dictionary = creatures.get(key, {})
	if c.is_empty() or bool(c.get("Upgrade", false)): return []
	var want := str(c.get("_id", "")).replace("_", "").to_lower()
	var aus: Array = []
	for k in creatures:
		var u: Dictionary = creatures[k]
		if not bool(u.get("Upgrade", false)): continue
		if str(u.get("BaseCreature", "")).replace("CREATURE_", "").replace("_", "").to_lower() == want: aus.append(str(k))
	aus.sort()
	return aus

## Preis einer Aufwertung in der Bergfestung: Preisdifferenz je Einheit × Anzahl, davon der Anteil der Staffel nach der
## Stufe (`hill_fort_cost`, 40_wirtschaft §3.3) [Daten: Kosten aus creatures.json; Staffel Fan-Handbuch].
static func bergfestung_preis(von: String, nach: String, n: int, creatures: Dictionary) -> Dictionary:
	var a: Dictionary = creatures.get(von, {}).get("Cost", {})
	var b: Dictionary = creatures.get(nach, {}).get("Cost", {})
	var diff := {}
	for k in b:
		var d := (int(b[k]) - int(a.get(k, 0))) * n
		if d > 0: diff[str(k).to_lower()] = d
	return hill_fort_cost(int(creatures.get(von, {}).get("CreatureTier", 1)), diff)

## Aufwerten: "" bei Erfolg, sonst der Grund. Legt mit einem vorhandenen Stapel der Zielkreatur zusammen.
static func bergfestung_aufwerten(army: Array, index: int, nach: String, resources: Dictionary, creatures: Dictionary) -> String:
	if index < 0 or index >= army.size(): return "Kein Stapel"
	var s := Rules_Armeestapel.von(army[index])
	if not bergfestung_ziele(s.key, creatures).has(nach): return "Diese Kreatur lässt sich so nicht aufwerten"
	var p := bergfestung_preis(s.key, nach, s.count, creatures)
	for r in p:
		if int(resources.get(r, 0)) < int(p[r]): return "Nicht genug %s (%d nötig)" % [str(Rules_Markt.NAME_DE.get(r, r)), int(p[r])]
	for r in p: resources[r] = int(resources.get(r, 0)) - int(p[r])
	for other in Rules_Armeestapel.reihe(army):
		if other.daten != s.daten and other.key == nach:      # `!=` am Dictionary wie vorher (Inhalt, nicht Identität)
			other.count += s.count
			army.remove_at(index)
			return ""
	s.key = nach
	return ""

## Sirenen: 30 % je Stack sterben (abgerundet), XP = TP der Verlorenen. Verändert army; liefert {lost: [{key, n}], xp}.
static func sirens(army: Array, creatures: Dictionary) -> Dictionary:
	var lost := []; var xp := 0
	for s in Rules_Armeestapel.reihe(army):
		var n := int(floor(s.count * SIRENS_KILL))
		if n <= 0: continue
		s.count -= n
		xp += n * int(creatures.get(s.key, {}).get("Health", 0))
		lost.append({"key": s.key, "n": n})
	for i in range(army.size() - 1, -1, -1):
		if Rules_Armeestapel.von(army[i]).count <= 0: army.remove_at(i)
	return {"lost": lost, "xp": xp}

## Bonus des Schreins aller Götter am Wochentag 1–7 [Exe: Besuchsfall 0x77 bei 0x00d401cc, Wochentagstabelle 0x00d4061c,
## Werte als Push-Konstanten 0x00d40227–0x00d4029d; unbestätigt] (A-720). Tag 5 ist +1 Initiative als ganzer Punkt: Die
## Kreatur rechnet max(1, Grundinitiative + Bonus) × (100 + Artefakt-%)/100 (Konst::f_00ab9f10, 0x00aba03e) -- vorher
## +10 % [Annahme], was nur bei Initiative 10 dasselbe ist. Einmal je Held bis zum nächsten Kampf (CHero::vslot127/128).
static func sanctuary_bonus(day_of_week: int) -> Dictionary:
	match clampi(day_of_week, 1, 7):
		1: return {"attack": 3}
		2: return {"morale": 1}
		3: return {"defence": 3}
		4: return {"luck": 1}
		5: return {"initiative": 1}        # +1 Initiative, ein Punkt, kein Prozentwert (A-720, siehe unten)
		6: return {"attack": 2, "defence": 2}
		_: return {"speed": 1}

## Glücksgötze: Glück an Tag 1/3/5, Moral an 2/4/6, beides an 7.
static func idol_bonus(day_of_week: int) -> Dictionary:
	if day_of_week == 7: return {"luck": 1, "morale": 1}
	return {"luck": 1} if day_of_week % 2 == 1 else {"morale": 1}

static func temple_bonus(day_of_week: int) -> Dictionary: return {"morale": 2 if day_of_week == 7 else 1}

# ---------------------------------------------------------------- Astrologenturm (A-320)
## Zeigt die zwei kommenden Wochen und bietet drei andere zur Bestellung an (Rules_Runde.astrologen_angebot);
## die bestellte kommt zum nächsten Wochenbeginn (Rules_Runde.tageswechsel, 40_regelfunde R82). ctx.runde ist
## die Partie, ctx.spieler_id der Besteller. Das Angebot hält das Kartenobjekt je Woche fest, damit die Antwort
## auf den Dialog dasselbe Angebot trifft.
static func _astrologe(hero, ctx: Dictionary, de: String, rng: RandomNumberGenerator, choice: String, resources: Dictionary) -> Dictionary:
	var runde = ctx.get("runde")
	if runde == null or runde.monde.is_empty():
		return {"msg": "%s: Die Sterne schweigen." % de, "done": true}
	var kommend: Array = runde.kommende_wochen(2).map(func(w): return Rules_Weeks.name_de(w) if w != "" else "eine gewöhnliche Woche")
	var vorschau := "%s: Die Sterne zeigen %s, danach %s." % [de, kommend[0], kommend[1]]
	var sid := str(ctx.get("spieler_id", ""))
	if runde.wochentag() == Rules_Runde.TAGE_JE_WOCHE:
		return {"msg": vorschau + " Heute nimmt der Astrologe keine Bestellung an.", "done": true}
	for w in runde.astrologen_wuensche:
		if str(w.get("spieler", "")) == sid:
			return {"msg": vorschau + " Bestellt ist %s." % Rules_Weeks.name_de(str(w.get("woche", ""))), "done": true}
	var obj: Dictionary = ctx.get("obj", {})
	if int(obj.get("_angebot_woche", -1)) != runde.abs_woche():
		obj["_angebot"] = runde.astrologen_angebot(rng)
		obj["_angebot_woche"] = runde.abs_woche()
	var angebot: Array = obj.get("_angebot", [])
	var preis := int(Rules_Weeks.ASTROLOGE_PREIS.gold)
	if choice == "":
		var wahl: Array = []
		for w in angebot: wahl.append({"id": str(w), "label": "%s (%d Gold)" % [Rules_Weeks.name_de(str(w)), preis]})
		wahl.append({"id": "nein", "label": "Nichts bestellen"})
		return {"msg": vorschau + " Welche Woche soll kommen?", "done": false, "choice": wahl}
	if choice == "nein" or not angebot.has(choice): return {"msg": "%s: Nichts bestellt." % de, "done": true}
	if int(resources.get("gold", 0)) < preis:
		return {"msg": "%s: Eine Woche kostet %d Gold." % [de, preis], "done": true}
	var grund: String = runde.woche_bestellen(sid, choice)
	if grund != "": return {"msg": "%s: %s" % [de, grund], "done": true}
	resources["gold"] = int(resources.get("gold", 0)) - preis
	return {"msg": "%s: %s kommt zum nächsten Wochenbeginn (-%d Gold)." % [de, Rules_Weeks.name_de(choice), preis], "done": true}


# ---------------------------------------------------------------- Besuch
## ctx: {key, obj, day_abs, day_of_week, week_abs, resources, army, weekly, creatures, choice, rng}
## R-735: Glück aus dem Glücksbrunnen -- Objektwert 0..3 -> −1, 1, 2, 3; der Glücksritter (HERO_SKILL_FORTUNATE_ADVENTURER)
## macht aus −1 ein +1 [Exe: 0xd3d384; bestätigt: Emulation R-993, r116_befaehigungen_rest].
static func brunnen_glueck(wert: int, hero) -> int:
	var v := wert & 3
	if v == 0: return 1 if Rules_Skills.wirkt(hero, "HERO_SKILL_FORTUNATE_ADVENTURER") else -1
	return v


static func visit(shared_name: String, hero, ctx: Dictionary) -> Dictionary:
	var name := canonical(shared_name)
	var key := str(ctx.get("key", name))
	var de := name_de(name)
	var res := {"msg": "", "done": true}
	if hero == null: res.msg = "%s: kein Held." % de; return res
	ensure(hero)
	var rng: RandomNumberGenerator = ctx.get("rng")
	var choice := str(ctx.get("choice", ""))
	var resources: Dictionary = ctx.get("resources", {})
	# Kreaturenbanken (A-130): eigene Regeln in Rules_Banken; der Abzug beim leeren Besuch wirkt wie ein Kartenbonus.
	if Banken.ist_bank(shared_name):
		var rb := Banken.besuch(shared_name, hero, ctx)
		if rb.has("temp"):
			var t := _add_temp(hero, key, rb.temp)
			if t != "": rb.msg = "%s (%s)" % [str(rb.msg), t]
		return rb
	match name:
		# ---- einmal je Held: Attribute
		"Mercenary_Camp": return _once_stat(hero, key, de, {"attack": 1})
		"Marletto_Tower": return _once_stat(hero, key, de, {"defence": 1})
		"Planetarium": return _once_stat(hero, key, de, {"spellpower": 1})
		"Crystal_Of_Revelation": return _once_stat(hero, key, de, {"knowledge": 1})
		"Library_Of_Enlightenment":
			if int(Rules_Held.von(hero).level) < LIBRARY_MIN_LEVEL:
				return {"msg": "%s: Die Gelehrten weisen Euch ab – erst ab Stufe %d." % [de, LIBRARY_MIN_LEVEL], "done": true}
			return _once_stat(hero, key, de, {"knowledge": 2, "spellpower": 2})
		"Arena": return _choice_stat(hero, key, de, choice, 2, ["attack", "defence"])
		"War_Academy": return _choice_stat(hero, key, de, choice, 1, ["attack", "defence"])
		"Magic_School": return _choice_stat(hero, key, de, choice, 1, ["spellpower", "knowledge"])
		# ---- einmal je Held: Erfahrung
		"Dolmen_Of_Knowledge":
			if has_visited(hero, key): return _already(de)
			Rules_Held.von(hero).visited[key] = true
			return {"msg": "%s: +%d Erfahrung." % [de, LEARNING_STONE_XP], "done": true, "xp": LEARNING_STONE_XP}
		"Tree_of_Knowledge":
			if has_visited(hero, key): return _already(de)
			var obj: Dictionary = ctx.get("obj", {})
			# 0 gratis, 1 Gold, 2 Edelsteine: Wurf 1…100 ≤ 34 / ≤ 67 / sonst, fest je Baum [Exe: 0x00d3f5bd, R138]
			if not obj.has("_variant"):
				var w := rng.randi_range(1, 100) if rng else 1
				obj["_variant"] = 0 if w <= 34 else (1 if w <= 67 else 2)
			var need := int(Rules_Experience.xp_to_next_level(int(Rules_Held.von(hero).xp)))
			var cost := {}
			match int(obj._variant):
				1: cost = {"gold": TREE_GOLD}
				2: cost = {"gem": TREE_GEMS}
			if cost.is_empty():
				Rules_Held.von(hero).visited[key] = true
				return {"msg": "[Text] %s %d" % [de, need], "done": true, "xp": need}
			if not Rules_Town.can_afford(cost, resources):
				return {"msg": "%s: Die Lehre kostet %s – das könnt Ihr nicht bezahlen." % [de, Rules_Town.cost_text(cost)], "done": true}
			if choice == "":
				return {"msg": "%s: Die Ältesten bieten Euch die nächste Stufe für %s." % [de, Rules_Town.cost_text(cost)], "done": false,
					"choice": [{"id": "pay", "label": "Lernen (%s)" % Rules_Town.cost_text(cost)}, {"id": "no", "label": "Ablehnen"}]}
			if choice != "pay": return {"msg": "%s: Ihr lehnt ab." % de, "done": true}
			Rules_Town.pay(cost, resources)
			Rules_Held.von(hero).visited[key] = true
			return {"msg": "%s: %s bezahlt – +%d Erfahrung (nächste Stufe)." % [de, Rules_Town.cost_text(cost), need], "done": true, "xp": need}
		# ---- Obelisk (A-150): einmal je Spieler Teile der Puzzlekarte, dann öffnet die Karte sie (Rules_Puzzle)
		"Obelisk":
			return Puzzle.besuch(ctx.get("gral"), str(ctx.get("spieler_id", "")), key)
		# ---- Opferaltar (A-250): böse Helden opfern Kreaturen im Fenster der Karte, gute Artefakte im Auswahldialog
		"SacrificeAltar":
			if Spezial.altar_opfert_kreaturen(hero):
				return {"msg": "%s: Opfert Kreaturen aus Eurer Armee gegen Erfahrung." % de, "done": true, "fenster": "SacrificeAltar"}
			return _altar_artefakte(hero, key, de, ctx, choice)
		"Sirens":
			if has_visited(hero, key): return _already(de)
			Rules_Held.von(hero).visited[key] = true
			var r := sirens(ctx.get("army", []), ctx.get("creatures", {}))
			if r.lost.is_empty(): return {"msg": "%s: Der Gesang verhallt – niemand ertrinkt." % de, "done": true}
			return {"msg": "[Text] %s %d" % [de, int(r.xp)], "done": true, "xp": int(r.xp)}
		# ---- bis zum nächsten Kampf
		"Faerie_Ring", "Mermaid_Rocks": return _temp(hero, key, de, {"luck": 1})
		"Buoy": return _temp(hero, key, de, {"morale": 1})
		"Fountain_Of_Fortune":
			if Rules_Held.von(hero).temp_sources.has(key): return _already(de)
			# R-735: der Wert gehört dem Brunnen (Objektwert & 3: 0 -> −1, sonst 1/2/3), mit Glücksritter wird −1 zu +1
			# [Exe: CAdvMapBuilding::vslot3_o280 Fall 0x13, 0xd3d360–0xd3d397; bestätigt: Emulation R-993, r116_befaehigungen_rest; Annahme: der Objektwert ist einmal gewürfelt].
			var obj_b: Dictionary = ctx.get("obj", {})
			if not obj_b.has("_glueck_wert"): obj_b["_glueck_wert"] = rng.randi_range(0, 3) if rng else 0
			var v: int = brunnen_glueck(int(obj_b._glueck_wert), hero)
			return _temp(hero, key, de, {"luck": v})
		"Scarlet_Swan_Lake":
			var r := _temp(hero, key, de, {"luck": 2}); r["mp_lost"] = true; return r
		"Temple": return _temp(hero, key, de, temple_bonus(int(ctx.get("day_of_week", 1))))
		"Idol_Of_Fortune": return _temp(hero, key, de, idol_bonus(int(ctx.get("day_of_week", 1))))
		"Fortuitous_Sanctuary": return _temp(hero, key, de, sanctuary_bonus(int(ctx.get("day_of_week", 1))))
		"Shrine_Of_Mother_Earth": return _temp(hero, key, de, {"hp_pct": 10})
		# ---- Bewegung (1×/Tag je Held)
		"Fountain_Of_Youth": return _daily_move(hero, key, de, ctx, FOUNTAIN_OF_YOUTH_MP, {"morale": 1})
		"Rally_Flag": return _daily_move(hero, key, de, ctx, RALLY_FLAG_MP, {"morale": 1, "luck": 1})
		"Oasis": return _daily_move(hero, key, de, ctx, OASIS_MP, {"morale": 1})
		"Stables":
			var wk := int(ctx.get("week_abs", 1))
			if int(Rules_Held.von(hero).stables_week) == wk: return {"msg": "%s: Eure Pferde sind diese Woche schon ausgeruht." % de, "done": true}
			Rules_Held.von(hero).stables_week = wk
			return {"msg": "%s: +%d Bewegungspunkte pro Tag bis zum Wochenende." % [de, STABLES_MP], "done": true, "mp": STABLES_MP}
		# ---- Mana
		"Magic_Well":
			var d := int(ctx.get("day_abs", 1))
			if int(Rules_Held.von(hero).visited_day.get(key, -1)) == d: return {"msg": "%s: Heute schon geschöpft." % de, "done": true}
			Rules_Held.von(hero).visited_day[key] = d
			Rules_Held.von(hero).mana = maxi(Rules_Held.von(hero).mana, Rules_Magic.max_mana(hero))   # auffüllen, nie senken (Quelle ×2)
			return {"msg": "%s: Mana aufgefüllt (%d)." % [de, int(Rules_Held.von(hero).mana)], "done": true}
		"Magic_Spring":
			var wk := int(ctx.get("week_abs", 1))
			if int(Rules_Held.von(hero).visited_week.get(key, -1)) == wk: return {"msg": "%s: Diese Woche schon genutzt." % de, "done": true}
			Rules_Held.von(hero).visited_week[key] = wk
			Rules_Held.von(hero).mana = 2 * Rules_Magic.max_mana(hero)
			return {"msg": "%s: Mana auf das Doppelte (%d)." % [de, int(Rules_Held.von(hero).mana)], "done": true}
		# ---- wöchentlich, erster Besucher
		"Water_Mill":
			var wk := int(ctx.get("week_abs", 1))
			if _weekly_taken(ctx, key): return {"msg": "%s: Diese Woche wurde das Gold schon abgeholt." % de, "done": true}
			var g: int = WATER_MILL_GOLD[0] if wk <= 1 else WATER_MILL_GOLD[1]
			resources["gold"] = int(resources.get("gold", 0)) + g
			return {"msg": "%s: +%d Gold." % [de, g], "done": true}
		"Windmill":
			if _weekly_taken(ctx, key): return {"msg": "%s: Diese Woche schon geleert." % de, "done": true}
			var pool := ["ore", "mercury", "crystal", "sulfur", "gem"]
			var r: String = pool[rng.randi_range(0, pool.size() - 1) if rng else 0]
			var n: int = rng.randi_range(WINDMILL_RANGE[0], WINDMILL_RANGE[1]) if rng else WINDMILL_RANGE[0]
			resources[r] = int(resources.get(r, 0)) + n
			return {"msg": "%s: +%d %s." % [de, n, Rules_Weeks.RES_DE[r]], "done": true}
		"Garden_Of_Wee_Folk":
			return _garten(hero, ctx, de, rng, resources)
		"Skeleton", "Wagon", "TombOfTheWarrior":
			return _fundobjekt(name, hero, key, ctx, de, rng, resources)
		# ---- Zauber/Fertigkeiten
		"Shrine_1", "Shrine_2", "Shrine_3":
			if has_visited(hero, key): return _already(de)
			var lvl := int(name.substr(7))
			var obj: Dictionary = ctx.get("obj", {})
			if not obj.has("_spell"):
				var cands := []
				for s in Rules_Magic.SCHOOLS: cands.append_array(Rules_Magic.spells_of(s, lvl))
				obj["_spell"] = cands[rng.randi_range(0, cands.size() - 1)] if rng and not cands.is_empty() else (cands[0] if not cands.is_empty() else "")
			var id := str(obj._spell)
			if id == "": return {"msg": "%s: kein Zauber der Stufe %d in den Daten." % [de, lvl], "done": true}
			if Rules_Magic.knows(hero, id): Rules_Held.von(hero).visited[key] = true; return {"msg": "%s: %s kennt Ihr bereits." % [de, Rules_Magic.name_de(id)], "done": true}
			if not Rules_Magic.can_learn(hero, id):
				return {"msg": "%s: %s (Kreis %d) übersteigt Euer Wissen der Schule %s." % [de, Rules_Magic.name_de(id), lvl, Rules_Magic.SCHOOL_DE[Rules_Magic.spell(id).school]], "done": true}
			Rules_Magic.learn(hero, id); Rules_Held.von(hero).visited[key] = true
			# U-840: das Original zeigt über dem Helden „Zauber gelernt“ (grün, ohne Zahl) und oben die Meldung mit dem Zauber
			# [Messung am Original: A2C3M4, Schrein der magischen Geste, 13.10.2026]
			return {"msg": "%s: Zauber gelernt – %s (Kreis %d)." % [de, Rules_Magic.name_de(id), lvl], "done": true,
				"schwebetext": "Zauber gelernt"}
		"MagmaShrine":
			# Zufällige Rune der Kreise 1–3, am Objekt gespeichert wie der Schreinzauber; einmal je Held.
			# Lernen nur mit Runenkunde bis zum Kreis der Rune [Annahme: wie im Runenschrein der Stadt, dort gemessen S-450].
			if has_visited(hero, key): return _already(de)
			var obj: Dictionary = ctx.get("obj", {})
			if not obj.has("_rune"):
				var cands := []
				for k in range(1, MAGMASCHREIN_KREIS + 1): cands.append_array(Rules_Rassen.runen_des_kreises(k))
				obj["_rune"] = cands[rng.randi_range(0, cands.size() - 1)] if rng and not cands.is_empty() else (cands[0] if not cands.is_empty() else "")
			var rid := str(obj._rune)
			var r: Dictionary = Rules_Rassen.RUNEN.get(rid, {})
			if r.is_empty(): return {"msg": "%s: keine Rune in den Daten." % de, "done": true}
			if Rules_Held.von(hero).runen_lesen().has(rid): Rules_Held.von(hero).visited[key] = true; return {"msg": "%s: %s kennt Ihr bereits." % [de, r.de], "done": true}
			if not Rules_Rassen.rune_lernbar(hero, rid):
				return {"msg": "%s: %s (Kreis %d) übersteigt Eure Runenkunde." % [de, r.de, int(r.stufe)], "done": true}
			Rules_Rassen.rune_lernen(hero, rid); Rules_Held.von(hero).visited[key] = true
			return {"msg": "%s: Rune gelernt – %s (Kreis %d)." % [de, r.de, int(r.stufe)], "done": true}
		"House_Of_Astrologer":
			return _astrologe(hero, ctx, de, rng, choice, resources)
		"Witch_Hut":
			return _hexenhaus(hero, key, de, ctx.get("obj", {}), rng)
		"Memory_Mentor":
			return _mentor(hero, de, choice, resources)
		"Hill_Fort":
			# A-140: das Fenster FortHill über der Karte; Preis nach der Staffel (bergfestung_preis)
			return {"msg": "%s: Hier könnt Ihr die Kreaturen Eurer Armee aufwerten." % de, "done": true, "fenster": "Bergfestung"}
		"Redwood_Observatory":
			if has_visited(hero, key): return _already(de)
			Rules_Held.von(hero).visited[key] = true
			# A-140: der Nebel je Spieler (Rules_Spieler.aufdecken) -- die Karte gibt das Feld des Helden mit
			var hf: Array = ctx.get("held_feld", [])
			var auf: Array = [[int(hf[2]), int(hf[0]), int(hf[1]), REDWOOD_RADIUS]] if hf.size() >= 3 else []
			# U-961: Schwebetext des Originals [Fan-Messung: I-400 h_1010, 08.10.2026; nicht in texts.pak gefunden]
			return {"msg": "Ein Teil der Karte wird enthüllt.", "done": true,
				"reveal": REDWOOD_RADIUS, "aufdecken": auf}
		"Sanctuary":
			return _sanktuarium(hero, key, de, ctx, choice)
		"Den_Of_Thieves":
			return _diebeshoehle_besuch(hero, de, ctx, choice, resources)
		# A-140: beide öffnen ihr Fenster auf der Originalhülle (Karte: BuyArtefact bzw. MarketplaceAndMail).
		"Black_Market": return {"msg": "%s: Die Schmuggler zeigen Euch ihre Ware." % de, "done": true, "fenster": "Artefakthaendler"}
		"Trading_Post": return {"msg": "%s: Hier könnt Ihr Rohstoffe kaufen und verkaufen." % de, "done": true, "fenster": "Handelsstation"}
		"SpellShop": return {"msg": "%s: Zauber der vierten und fünften Stufe gegen Rohstoffe." % de, "done": true, "fenster": "Zauberladen"}   # A-140
		# A-140: Das Auge selbst tut nichts [Daten-Text: EyeOfMagi/Visit.txt „Besucht die Hütte des Magus, um Euch alle
		# Gebiete rings um die Augen des Magus zeigen zu lassen“]; die Hütte deckt um jedes Auge der Karte auf, bei jedem
		# Besuch [Annahme: beliebig oft, Tabelle 40_wirtschaft sagt „einmal“ – aufgedeckt bleibt aufgedeckt].
		"Eye_Of_Magi": return {"msg": "[Text] %s" % de, "done": true}
		"Hut_Of_Magi":
			var augen: Array = ctx.get("augen", [])
			if augen.is_empty(): return {"msg": "%s: Der Magus weiß von keinem Auge zu berichten." % de, "done": true}
			var auf2: Array = []
			for a in augen: auf2.append([int(a[2]), int(a[0]), int(a[1]), MAGUS_RADIUS])
			return {"msg": "%s: Der Magus zeigt Euch die Umgebung von %d Augen." % [de, augen.size()], "done": true, "aufdecken": auf2}
		# A-140: Die Sphinx fragt einmal (Stand in Rules_Runde.sphinxe, rules/sphinx.gd); das Fenster Sphinx der Karte.
		"Sphinx":
			if bool(ctx.get("sphinx_erledigt", false)): return {"msg": "[Text] %s" % de, "done": true}
			return {"msg": "%s: Die Sphinx bietet Euch einen Versuch an, ein Rätsel zu lösen." % de, "done": true, "fenster": "Sphinx"}
		# Tore (A-020) wechselt Kingdom.visit selbst die Ebene; hierher kommt nur ein Aufruf ohne Karte (Regeltest).
		"Subterranean_Gate_In", "Subterranean_Gate_Out": return {"msg": "%s: Der Weg führt auf die andere Ebene." % de, "done": true}
		# A-590: Taverne der Abenteuerkarte -- die Kartenszene öffnet die Tafel „Taverne“ mit dem Angebot des Spielers
		# [Aufnahme A2S2, 09_spielagent/50_erkenntnisse.md Nr. 81].
		"Tavern": return {"msg": "", "done": true, "fenster": "Kartentaverne"}
		# A-610: Manufaktur für Kriegsgerät -- Fenster BuyWarMachine mit Grundpreisen (rules/kriegsfabrik.gd) [Aufnahme A2S2, Nr. 82]
		"War_Machine_Factory": return {"msg": "", "done": true, "fenster": "Kriegsgeraet"}
		# A-620: Leuchtturm -- wer ihn besucht, hält ihn (Fahne); seine Schiffe segeln weiter (Rules_Boote.see_bp)
		# [Exe: CAdvMapBuildingFlagged::vslot3_o304 -> FUN_00d311e0; Aufnahme A2S2 26.09.2026: „Besitzer: Arantir“, Nr. 82]
		"Lighthouse":
			var obj_l: Dictionary = ctx.get("obj", {})
			if str(obj_l.get("PlayerID", "")) == str(ctx.get("spieler_id", "~")): return {"msg": "", "done": true}
			return {"msg": "%s: %s" % [de, Rules_Boote.TEXT_LEUCHTTURM], "done": true, "erobern": true}
		_:
			# A-140: laut bleiben -- Name und Zähler in der Konsole, damit A-110/R-040 Unbekanntes sieht.
			return {"msg": "[Text] %s %d" % [de, ohne_wirkung_zaehlen(name)], "done": true, "unbekannt": true}

## Besuche von Objekten ohne Regel (A-140): {Name: Anzahl}, je Lauf.
static var ohne_wirkung: Dictionary = {}

static func ohne_wirkung_zaehlen(name: String) -> int:
	ohne_wirkung[name] = int(ohne_wirkung.get(name, 0)) + 1
	var n := 0
	for k in ohne_wirkung: n += int(ohne_wirkung[k])
	print("[Text] %s %d %d" % [name, int(ohne_wirkung[name]), n])
	return n

static func _already(de: String) -> Dictionary: return {"msg": "%s: Ihr habt hier schon alles erhalten." % de, "done": true}

## A-973: Hexenhaus [Exe: NWorld::CAdvMapBuilding::vslot3_o280 0x00d418cc, Fall BUILDING_WITCH_HUT (0x37); bestätigt: Emulation (r167_hexenhaus, 7629 Fälle, R-993)].
## Die Fertigkeit des Hauses zieht FUN_00d3bdc0 gleichverteilt aus der Tabelle DAT_01091fc8 (Würfel 0..11, je Objekt
## fest) -- die zwölf Grundfertigkeiten unten [Exe: .data 0x01091fc8]. Ein Held der Klasse 8 (HERO_CLASS_BARBARIAN,
## vslot150 = +0x88; R-993 Reparaturrunde, vorher als „Rasse 8“ gelesen) bekommt statt dessen die Barbarenform
## (FUN_00b42570: Lernen -> Barbarisches Lernen, Zauberei -> Schrei, die vier Schulen -> Zerschmettern) [Exe]. Die Prüfung ist CHero::vslot115_o28 0x00c268d0:
## Fertigkeit neu und kein freier Platz -> NoLinesForSkill; sonst eine Stufe mehr, und erst dann gilt das Haus für diesen
## Helden als besucht (vslot 0x1f8). Schon Experte (Stufe > 2): das Original würfelt eine Fähigkeit dieser Fertigkeit,
## die mit Stufe 0 in der Heldenliste (+0x90) steht, und lehrt sie (Meldung NEW_ABILITY); erst ohne Kandidaten kommt
## der Visited-Text [Exe: 0xc26937–0xc269ce; bestätigt: Emulation (r167_hexenhaus, R-993)]. Stufe-0-Einträge gibt es im
## Spiel reichlich: 168 Spielstände des Profils, 10 545 Helden, 18 325 von 58 423 Listeneinträgen mit Stufe 0; davon
## gehören 18 307 zu einer gelernten Grundfertigkeit und 18 309 haben ihre Voraussetzungen erfüllt -- Stufe 0 heißt
## „freigeschaltet, nicht gelernt“ [Daten: Spielstände, spielstand.py, A-967]. Der Experte-Zweig greift also. Der Port
## hat keine solche Liste und nimmt die Fähigkeiten der Fertigkeit, die der Held noch nicht hat und jetzt lernen darf
## (Rules_Skills.perk_available) [Annahme: Obermenge -- von den freien Standardfähigkeiten unter dem Deckel standen in
## den Spielständen nur 11 682 von 20 691 mit Stufe 0 in der Liste; wer die Einträge anlegt (CHero::vslot114_o28 setzt
## 0 -> 1), ist nicht verfolgt]. Die Barbarenform hängt an der Klasse, nicht an der Rasse. Jeder Ausgang zeigt ein Meldungsfenster
## (0x8c-Aufruf, Textnummer 0/2/3) -- welche Nummer auf welche Datei der Liste zeigt, ist aus dem Text erschlossen
## [Annahme].
const HEXENHAUS_FERTIGKEITEN := ["HERO_SKILL_LOGISTICS", "HERO_SKILL_WAR_MACHINES", "HERO_SKILL_LEARNING",
	"HERO_SKILL_LEADERSHIP", "HERO_SKILL_LUCK", "HERO_SKILL_OFFENCE", "HERO_SKILL_DEFENCE", "HERO_SKILL_SORCERY",
	"HERO_SKILL_DESTRUCTIVE_MAGIC", "HERO_SKILL_DARK_MAGIC", "HERO_SKILL_LIGHT_MAGIC", "HERO_SKILL_SUMMONING_MAGIC"]
const HEXENHAUS_BARBAREN := {"HERO_SKILL_LEARNING": "HERO_SKILL_BARBARIAN_LEARNING", "HERO_SKILL_SORCERY": "HERO_SKILL_VOICE",
	"HERO_SKILL_DESTRUCTIVE_MAGIC": "HERO_SKILL_SHATTER_DESTRUCTIVE_MAGIC", "HERO_SKILL_DARK_MAGIC": "HERO_SKILL_SHATTER_DARK_MAGIC",
	"HERO_SKILL_LIGHT_MAGIC": "HERO_SKILL_SHATTER_LIGHT_MAGIC", "HERO_SKILL_SUMMONING_MAGIC": "HERO_SKILL_SHATTER_SUMMONING_MAGIC"}
## [Daten-Text: Text/Game/Buildings/WitchHut/FirstVisit.txt, NoLinesForSkill.txt, Visited.txt (h5-p3-texts)]
const HEXENHAUS_TEXT := "[Text] %s"
const HEXENHAUS_ZU_GEBILDET := "[Text]"
const HEXENHAUS_SCHON := "Die Fertigkeit wurde bereits gelernt."

## Die Fertigkeit, die dieses Hexenhaus `hero` lehrt (Barbarenform für Barbaren). Würfelt beim ersten Besuch und legt
## die Grundfertigkeit am Objekt ab (`_skill`); ein älterer Stand mit einer Fertigkeit außerhalb der Tabelle würfelt neu.
static func hexenhaus_fertigkeit(hero, obj: Dictionary, rng: RandomNumberGenerator = null) -> String:
	if not HEXENHAUS_FERTIGKEITEN.has(str(obj.get("_skill", ""))):
		var n := HEXENHAUS_FERTIGKEITEN.size()
		obj["_skill"] = HEXENHAUS_FERTIGKEITEN[rng.randi_range(0, n - 1) if rng else 0]
	var sid := str(obj._skill)
	# R-993: Barbarenform nach der KLASSE -- FUN_00d3bdc0 fragt Slot 0x258 = CHero::vslot150_o28 0x00c28130 =
	# [ecx+0x88] == 8 (HERO_CLASS_BARBARIAN), nicht die Rasse [ecx+0x84] (vslot149); die frühere Lesart „Rasse 8“ und
	# der Plan „Rasse statt Klasse“ sind damit widerlegt [Exe: FUN_00d3bdc0; bestätigt: Emulation (r167_hexenhaus,
	# Teil feld, Reparaturrunde R-993)].
	if hero is Dictionary and Rules_Held.von(hero).klasse_oder("") == "Barbarian":
		sid = str(HEXENHAUS_BARBAREN.get(sid, sid))
	return sid


## R-993: Kandidaten des Experte-Zweigs -- Fähigkeiten der Fertigkeit `sid`, die der Held noch nicht gelernt hat und
## jetzt lernen darf (Rules_Skills.perk_available: Klasse, Voraussetzungen, Zweigdeckel), sortiert [Annahme, s. oben].
static func hexenhaus_faehigkeiten(hero, sid: String) -> Array:
	var aus := []
	for pid in Rules_Skills.perks():
		if str(Rules_Skills.perk(str(pid)).get("skill", "")) == sid and Rules_Skills.perk_available(hero, str(pid)):
			aus.append(str(pid))
	aus.sort()
	return aus

static func _hexenhaus(hero, key: String, de: String, obj: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var text := HEXENHAUS_SCHON
	if not has_visited(hero, key):
		var sid := hexenhaus_fertigkeit(hero, obj, rng)
		var m := Rules_Skills.mastery(hero, sid)
		if m == 0 and Rules_Skills.skill_count(hero) >= Rules_Skills.MAX_SKILLS:
			text = HEXENHAUS_ZU_GEBILDET
		elif m < Rules_Skills.MAX_MASTERY:
			# wie ein Stufenaufstieg: eine Stufe mehr, Erleuchtung rückwirkend (Rules_Skills.apply_choice)
			Rules_Skills.apply_choice(hero, {"id": sid}, rng if rng != null else RandomNumberGenerator.new())
			Rules_Held.von(hero).visited[key] = true
			text = HEXENHAUS_TEXT % Rules_Skills.name_de(sid, m + 1)
			return {"msg": "%s: %s" % [de, text], "done": true, "fenster": "Hexenhaus", "fenster_text": text,
				"gelernt": sid, "stufe": m + 1}
		else:
			# R-993: Experte -- eine noch nicht gelernte Fähigkeit dieser Fertigkeit, gewürfelt über die Kandidaten
			# (Generator, n = Kandidatenzahl), gelehrt wie beim Stufenaufstieg; das Haus gilt dann als besucht
			# [Exe: CHero::vslot115_o28 0xc26937–0xc269ce; bestätigt: Emulation (r167_hexenhaus, R-993)]. NEW_ABILITY ist
			# kein eigener Text, sondern das Gegenstück zu NEW_SKILL im selben Meldungsaufruf (FUN_00c16f20 mit dem Namen
			# des Gelernten; Fähigkeit -> NEW_ABILITY, Fertigkeit -> NEW_SKILL) [Exe: CAdvMapBuilding::vslot3_o280; A-967]
			# -- der Port zeigt deshalb denselben Lehrtext wie für eine Fertigkeit, mit dem Namen der Fähigkeit.
			var kand := hexenhaus_faehigkeiten(hero, sid)
			if not kand.is_empty():
				var w := rng if rng != null else RandomNumberGenerator.new()
				var pid: String = kand[w.randi_range(0, kand.size() - 1)]
				Rules_Skills.apply_choice(hero, {"id": pid}, w)
				Rules_Held.von(hero).visited[key] = true
				text = HEXENHAUS_TEXT % Rules_Skills.name_de(pid)
				return {"msg": "%s: %s" % [de, text], "done": true, "fenster": "Hexenhaus", "fenster_text": text,
					"gelernt": pid, "faehigkeit": true}
	return {"msg": "%s: %s" % [de, text], "done": true, "fenster": "Hexenhaus", "fenster_text": text}


# ---------------------------------------------------------------- Diebeshöhle (A-140)
## „Liefert Informationen über lokale Angelegenheiten“ – im Port die Übersicht der Diebesgilde: je Spieler Helden,
## Städte, bester Held [Daten-Text: DenOfThieves/Description.txt; Inhalt wie die Diebesgilde der Stadt, README Nr. 14].
## Wie viel das Original je nach Zahl der Diebesgilden zeigt, ist nicht gemessen [Annahme: die volle Übersicht, kostenlos].
## `spieler`: [{name, helden, staedte, bester}] von der Karte.
# ---------------------------------------------------------------- Sanktuarium (A-720, A-730)
## Das Sanktuarium ist ein **Heldenhalter** wie die Garnison [Exe: CAdvMapSanctuary, IAdvMapHeroHolder; R139]:
## - Leer: Ja/Nein-Frage `T_ENTER_SANCTUARY_CONFIMRATION` [Daten-Text: UI/AdventureScreen-heavy/EnterSanctuary.txt
##   „Sanktuarium betreten?“]; die KI bestätigt ohne Bedingung (`FUN_00d84730` Fall 0xc), hier `ctx.ki`.
## - Eintritt (`CHeroEnterHeroHolderCmd::vslot7` 0x00b2f9d0 → `vslot1_o200` 0x00d3b150): der Held kommt auf das erste aktive
##   Feld des Gebäudes, verborgen, Bewegungspunkte 0 (`CHero::vslot64` 0x00c24a80). Der Datensatz trägt das Sanktuarium in
##   SANKTUARIUM (wie `_boot` das Schiff, Rules_Boote) -- so geht der Aufenthalt durch Sichern und Laden.
## - Besetzt (auch vom eigenen Helden): Meldung occupied.txt, kein Kampf -- die Objektsuche je Feld überspringt einen Helden
##   in einem Halter, der „nicht angreifbar“ meldet (`FUN_00ad9ca0`, Halter-Platz 3 = 0), und findet das Sanktuarium.
## - Austritt nur durch Wegbewegen (`CAdvMapHero::vslot12` 0x00d06510 bei jedem Schritt, sonst Versetzen oder Entfernen);
##   kein Austritt zu Zug- oder Tagesbeginn, kein Aufpreis [Exe; alles unbestätigt] (A-730).
const SANKTUARIUM := "_sanktuarium"
const SANKTUARIUM_BESETZT := "Bereits von einem anderen Helden besetzt!"          ## [Daten-Text: Buildings/Sanctuary/occupied.txt]
const SANKTUARIUM_BESUCH := "[Text]"   ## [Daten-Text: …/visit.txt]

## Sitzt der Held in einem Sanktuarium?
## A-900: nur ein echtes Sanktuarium hält -- ein Spielstand von vor A-900 kann einen Helden „im“ Schrein aller Götter
## (RandomSancutuary@x/y/f) tragen; der gilt als draußen (sichtbar, beweglich) statt zu hängen.
static func im_sanktuarium(held) -> bool:
	if not (held is Dictionary): return false
	var k := Rules_Held.von(held).sanktuarium
	return k != "" and canonical(k.get_slice("@", 0)) != "Fortuitous_Sanctuary"

## Den Halter verlassen (beim ersten Schritt, beim Versetzen); true, wenn der Held darin saß.
static func sanktuarium_verlassen(held) -> bool:
	if not im_sanktuarium(held): return false
	Rules_Held.von(held).sanktuarium_verlassen()
	return true

## Der Insasse eines Sanktuariums unter `helden` (Datensätze aller Spieler), sonst null.
static func sanktuarium_insasse(key: String, helden: Array):
	for h: Variant in helden:
		if h is Dictionary and Rules_Held.von(h).sanktuarium == key: return h
	return null

static func _sanktuarium(hero: Dictionary, key: String, de: String, ctx: Dictionary, choice: String) -> Dictionary:
	if Rules_Held.von(hero).sanktuarium == key: return {"msg": "%s: %s" % [de, SANKTUARIUM_BESUCH], "done": true}
	var insasse = ctx.get("sanktuarium_insasse", null)
	if insasse is Dictionary and not is_same(insasse, hero): return {"msg": "%s: %s" % [de, SANKTUARIUM_BESETZT], "done": true}
	if choice == "nein": return {"msg": "%s: Ihr zieht weiter." % de, "done": true}
	if choice != "ja" and not bool(ctx.get("ki", false)):
		return {"msg": "%s: Sanktuarium betreten?" % de, "done": false,
			"choice": [{"id": "ja", "label": "Betreten"}, {"id": "nein", "label": "Weiterziehen"}]}
	Rules_Held.von(hero).sanktuarium = key
	return {"msg": "%s: %s" % [de, SANKTUARIUM_BESUCH], "done": true, "mp_lost": true, "sanktuarium": key}


## Besuch (A-970): Das Original öffnet sofort die Tafel „Taverne“ (Rangfolge je Block, 250 Gold je aufgedeckter Zelle,
## Rules_Diebesgilde) -- weder Rückfrage noch Einmalpreis [Fan-Messung: A-970, 13.10.2026]. Die KI hat keinen Bildschirm.
static func _diebeshoehle_besuch(hero, de: String, ctx: Dictionary, choice: String, resources: Dictionary) -> Dictionary:
	if bool(ctx.get("ki", false)):
		return {"msg": "%s: Die Diebe wissen nichts zu berichten." % de, "done": true}
	return {"msg": "%s: %s" % [de, DIEBESHOEHLE_TEXT], "done": true, "fenster": "Diebeshoehle"}

const DIEBESHOEHLE_TEXT := "[Text]"   # [Daten-Text: UI/Tavern/ThievesDescription]

## Diebeshöhle (A-720): dasselbe Fenster wie die Diebesgilde der Taverne, aber eine Stufe höher -- Stufe = Tavernen des
## Spielers + 1 [Exe: Besuchsfall 0x26 bei 0x00d3ed1f, INC bei 0x00d3ed4e auf Spieler-vslot 0x138 (+0x218, Tavernenzähler:
## +1 je Taverne und je Stadt mit TOWN_BONUS_THIEVES_GUILD); unbestätigt]. Ohne Kosten und ohne Besuchssperre. Was die Stufe
## zeigt, steht in Rules_Town.DIEBESGILDE_BLOECKE (S-710).
static func diebeshoehle_stufe(staedte: Array) -> int:
	return Rules_Town.diebesgilde_stufe(staedte) + 1

## Text der Diebeshöhle: je Spieler die Blöcke der Stufe (Rules_Town.diebesgilde_bloecke), mit den Werten, die `spieler`
## trägt ({name, helden, staedte, bester: {name, stufe}, gold, holz_erz, selten, obelisken, kreatur, artefakte, armee}).
static func diebeshoehle_text(de: String, spieler: Array, stufe: int = 1) -> String:
	if spieler.is_empty(): return "%s: Die Diebe wissen nichts zu berichten." % de
	var zeilen: Array = []
	for s: Variant in spieler:
		if not (s is Dictionary): continue
		var d: Dictionary = s
		var teile: Array = []
		for blk: Variant in Rules_Town.diebesgilde_bloecke(stufe):
			var feld := str((blk as Array)[1])
			match feld:
				"helden": teile.append("%d Helden" % int(d.get("helden", 0)))
				"staedte": teile.append("%d Städte" % int(d.get("staedte", 0)))
				"bester":
					var b: Variant = d.get("bester")
					if b is Dictionary and str((b as Dictionary).get("name", "")) != "":
						teile.append("bester Held %s (Stufe %d)" % [str((b as Dictionary).name), int((b as Dictionary).get("stufe", 1))])
				"kreatur":
					if str(d.get("kreatur", "")) != "": teile.append("beste Kreatur %s" % str(d.kreatur))
				_:
					if d.has(feld): teile.append("%s %d" % [str((blk as Array)[0]), int(d[feld])])
		zeilen.append("%s: %s" % [str(d.get("name", "?")), ", ".join(teile)])
	return "%s: %s" % [de, "; ".join(zeilen)]


# ---------------------------------------------------------------- Gedächtnismentor (A-140, A-720)
## „Jeder Held kann hier zuvor erworbene Fertigkeiten und Befähigungen vollständig umändern“ [Daten-Text:
## MemoryMentor/Description.txt]. Je Verlernschritt `mentor_cost` Gold. Was er nehmen darf [Exe: CHero::vslot205_o28
## 0x00c28d10, vslot208 0x00c29090; unbestätigt] (A-720):
## - eine Fertigkeit verliert je Schritt EINE Meisterschaftsstufe, bei 0 ist sie fort -- und nur, wenn sie weniger
##   Fähigkeiten trägt als ihre wirksame Meisterschaft: erst die Fähigkeiten, dann die Stufe;
## - die Rassenfertigkeit nie unter die Grundstufe (wirksam > 1, mit dem Amulett der Perfekten Beherrschung > 2);
## - eine Fähigkeit jeder Art (auch die ultimative), solange keine erlernte SPECIAL- oder UNIQUE-Fähigkeit (Port: special,
##   ultimate) sie für die Klasse des Helden voraussetzt;
## - keine Attribute; nicht mit ausstehendem Stufenaufstieg (der Spieler am Zug wählt im Port sofort, die Sperre greift
##   hier nie).
## Vorher (A-140): die ganze Fertigkeit samt Fähigkeiten auf einmal, Voraussetzungen jeder Fähigkeitsart, ultimative nie.
## Dialog: je Wahl ein Schritt, danach dieselbe Frage mit dem Rest.
static func mentor_wahl(hero) -> Array:
	var aus: Array = []
	var hs := Rules_Held.von(hero)
	for sid: Variant in hs.fertigkeiten_lesen().keys():
		if mentor_skill_frei(hero, str(sid)): aus.append(str(sid))
	for pid: Variant in hs.talente_lesen():
		if mentor_perk_frei(hero, str(pid)): aus.append(str(pid))
	return aus

## Darf der Mentor dieser Fertigkeit eine Stufe nehmen?
static func mentor_skill_frei(hero, sid: String) -> bool:
	var hs := Rules_Held.von(hero)
	var m := hs.meisterschaft(sid)
	if m <= 0: return false
	if sid == Rules_Skills.racial_skill(hs.klasse) and m <= 1: return false
	# R-993: wirksame Meisterschaft (Stufe + racial_skill_plus an der Rassenfertigkeit, außerhalb 0..4 -> 0) aus der
	# gemeinsamen Funktion [Exe: 0x00c25830; bestätigt: Emulation (r126_stufenaufstieg, R-993)]
	var wirksam := Rules_Skills.wirksame_meisterschaft(hero, sid)
	return Rules_Skills.perks_in_skill(hero, sid).size() < wirksam

## Setzt eine erlernte SPECIAL- oder UNIQUE-Fähigkeit diese für die Klasse voraus?
static func mentor_perk_frei(hero, pid: String) -> bool:
	if Rules_Skills.perk(pid).is_empty(): return false
	var hs := Rules_Held.von(hero)
	var cls := hs.klasse_oder("Knight")
	for q: Variant in hs.talente_lesen():
		if str(q) == pid: continue
		var qp := Rules_Skills.perk(str(q))
		if not ["special", "ultimate"].has(str(qp.get("type", ""))): continue
		if Array(qp.get("prereqs", {}).get(cls, [])).has(pid): return false
	return true

## Verlernen: "" bei Erfolg, sonst der Grund.
static func mentor_verlernen(hero, id: String, resources: Dictionary) -> String:
	if not mentor_wahl(hero).has(id): return "Das kann der Mentor nicht nehmen."
	var hs := Rules_Held.von(hero)
	var preis := mentor_cost(hs.level)
	if int(resources.get("gold", 0)) < preis: return "Nicht genug Gold (%d nötig)." % preis
	resources["gold"] = int(resources.get("gold", 0)) - preis
	if Rules_Skills.is_skill(id):
		var m := hs.meisterschaft(id) - 1
		if m <= 0: hs.skills.erase(id)
		else: hs.skills[id] = m
	else:
		hs.perks.erase(id)
	return ""

static func _mentor(hero, de: String, choice: String, resources: Dictionary) -> Dictionary:
	var preis := mentor_cost(Rules_Held.von(hero).level)
	var vorher := ""
	if choice != "" and choice != "nein":
		var grund := mentor_verlernen(hero, choice, resources)
		if grund != "": return {"msg": "%s: %s" % [de, grund], "done": true}
		vorher = "%s vergessen (−%d Gold). " % [_mentor_name(hero, choice, true), preis]
	elif choice == "nein":
		return {"msg": "%s: Ihr geht Eures Weges." % de, "done": true}
	var wahl := mentor_wahl(hero)
	if wahl.is_empty(): return {"msg": "%s: %sEs gibt nichts, was Ihr vergessen könntet." % [de, vorher], "done": true}
	var liste: Array = []
	for id: Variant in wahl:
		liste.append({"id": id, "label": "%s vergessen – %d Gold" % [_mentor_name(hero, str(id), false), preis]})
	liste.append({"id": "nein", "label": "Nichts vergessen"})
	return {"msg": "[Text] %s %s %d" % [de, vorher, preis], "done": false, "choice": liste}

## Anzeigename eines Verlernschritts: bei einer Fertigkeit die Stufe, die geht („Fortgeschrittene Logistik (Fertigkeit)“);
## `danach` = nach dem Schritt (die Stufe ist schon gesunken oder fort).
static func _mentor_name(hero, id: String, danach: bool) -> String:
	if not Rules_Skills.is_skill(id): return Rules_Skills.name_de(id)
	var m := Rules_Held.von(hero).meisterschaft(id) + (1 if danach else 0)
	return "%s (Fertigkeit)" % Rules_Skills.name_de(id, maxi(m, 1))

## Opferaltar, guter Held (A-250): je Antwort ein Artefakt aus dem Rucksack opfern, danach dieselbe Frage mit
## den übrigen, bis „Fertig“. Die Erfahrung des Opfers kommt mit der nächsten Frage (`xp` bei `done: false`).
const ALTAR_WAHL := 6        ## so viele Artefakte zeigt der Auswahldialog auf einmal [Annahme: Breite des Dialogs]

static func _altar_artefakte(hero: Dictionary, key: String, de: String, ctx: Dictionary, choice: String) -> Dictionary:
	if choice == "fertig": return {"msg": "%s: Ihr verlasst den Altar." % de, "done": true}
	var res := {"msg": "", "done": true}
	if choice != "":
		var xp := Spezial.artefakt_opfern(hero, choice)
		if xp >= 0:
			res["xp"] = xp
			res.msg = "%s: %s geopfert – +%d Erfahrung." % [de, Rules_Artifacts.name_de(choice), xp]
			var t := opferaltar_geopfert(hero, ctx.get("obj", {}), key, int(ctx.get("week_abs", 0)))
			if t != "": res.msg = "%s %s" % [res.msg, t]
	var ids := Spezial.altar_artefakte(hero)
	if ids.is_empty():
		var leer := "%s: Ihr tragt kein Artefakt im Rucksack, das Ihr opfern könntet." % de
		res.msg = leer if str(res.msg) == "" else "%s %s" % [res.msg, leer]
		return res
	var wahl: Array = []
	for id in ids.slice(0, ALTAR_WAHL):
		wahl.append({"id": id, "label": "%s (+%d)" % [Rules_Artifacts.name_de(id), Spezial.opfer_xp_artefakt(Spezial.artefakt_wert(id))]})
	wahl.append({"id": "fertig", "label": "Fertig"})
	var frage := "%s: Welches Artefakt opfert Ihr?" % de
	res.msg = frage if str(res.msg) == "" else "%s %s" % [res.msg, frage]
	res.done = false
	res["choice"] = wahl
	return res


## Nach einem Opfer am Altar – Kreatur (Fenster der Karte) oder Artefakt: Das erste Opfer der Woche bringt
## Glück bis zum nächsten Kampf (`Rules_Spezialgebaeude.altar_woche`). Liefert den Text dazu oder "".
static func opferaltar_geopfert(hero: Dictionary, obj: Dictionary, key: String, week_abs: int) -> String:
	ensure(hero)
	var bonus := Spezial.altar_woche(obj, week_abs)
	if bonus.is_empty(): return ""
	var t := _add_temp(hero, key, bonus)
	return ("Erstes Opfer der Woche: %s." % t) if t != "" else ""

static func _once_stat(hero: Dictionary, key: String, de: String, stats: Dictionary) -> Dictionary:
	if has_visited(hero, key): return _already(de)
	Rules_Held.von(hero).visited[key] = true
	var parts := []
	for s in stats:
		hero[s] = int(hero.get(s, 0)) + int(stats[s])
		parts.append("%s +%d" % [STAT_DE[s], int(stats[s])])
	return {"msg": "%s: %s." % [de, ", ".join(parts)], "done": true, "stat": stats}

static func _choice_stat(hero: Dictionary, key: String, de: String, choice: String, amount: int, opts: Array) -> Dictionary:
	if has_visited(hero, key): return _already(de)
	if choice == "" or not opts.has(choice):
		var cs := []
		for s in opts: cs.append({"id": s, "label": "+%d %s" % [amount, STAT_DE[s]]})
		return {"msg": "%s: Wählt Eure Ausbildung." % de, "done": false, "choice": cs}
	return _once_stat(hero, key, de, {choice: amount})

static func _temp(hero: Dictionary, key: String, de: String, bonus: Dictionary) -> Dictionary:
	var t := _add_temp(hero, key, bonus)
	if t == "": return {"msg": "%s: Der Segen wirkt bereits." % de, "done": true}
	return {"msg": "%s: %s." % [de, t], "done": true}

static func _daily_move(hero: Dictionary, key: String, de: String, ctx: Dictionary, mp: int, bonus: Dictionary) -> Dictionary:
	var d := int(ctx.get("day_abs", 1))
	if int(Rules_Held.von(hero).visited_day.get(key, -1)) == d: return {"msg": "%s: Heute schon besucht." % de, "done": true}
	Rules_Held.von(hero).visited_day[key] = d
	var t := _add_temp(hero, key, bonus)
	return {"msg": "%s: +%d Bewegungspunkte%s." % [de, mp, (", " + t) if t != "" else ""], "done": true, "mp": mp}

## Erster Besucher der Woche? Merkt sich den Besuch (take = true) im Königreichszustand ctx.weekly.
## A-600: Garten des kleinen Volks -- Würfel 1–2: 500 Gold oder 5 Edelsteine, Findigkeit legt drauf; der Merker hängt am
## Objekt (`_woche`), der erste Held irgendeines Spielers nimmt den Wochenertrag [Exe: vslot3_o280; A2S2 26.09.2026].
static func _garten(hero: Dictionary, ctx: Dictionary, de: String, rng: RandomNumberGenerator, resources: Dictionary) -> Dictionary:
	var obj: Dictionary = ctx.get("obj", {})
	var wk := int(ctx.get("week_abs", 1))
	if int(obj.get("_woche", -1)) == wk: return {"msg": "%s: %s." % [de, TEXT_DIESE_WOCHE], "done": true}
	obj["_woche"] = wk
	var gold: bool = (rng.randi_range(1, 2) if rng else 1) == 1
	var r := "gold" if gold else "gem"
	var n := GARDEN_GOLD if gold else GARDEN_GEMS
	if rng and Rules_Skills.has_perk(hero, Rules_Economy.FINDIGKEIT): n = Rules_Economy.findigkeit(n, rng)
	resources[r] = int(resources.get(r, 0)) + n
	return {"msg": "%s: %s +%d %s." % [de, TEXT_GARTEN, n, "Gold" if gold else "Edelsteine"], "done": true}

## A-600: Skelett, Karren, Kriegergrab -- je Objekt einmal (`_geleert`, für alle Spieler) [Exe: vslot3_o280, unbestätigt].
## Skelett: 20 % ein kleines oder großes Artefakt. Karren: 10 % nichts, 40 % 2–5 eines Rohstoffs außer Gold (Findigkeit
## legt drauf), 50 % ein kleines Artefakt. Kriegergrab: Moral −3 bis zum nächsten Kampf, beim ersten Besuch dazu ein großes
## Artefakt; wer später kommt und die Strafe nicht mehr trägt, schändet es noch einmal umsonst.
static func _fundobjekt(name: String, hero: Dictionary, key: String, ctx: Dictionary, de: String, rng: RandomNumberGenerator,
		resources: Dictionary) -> Dictionary:
	var obj: Dictionary = ctx.get("obj", {})
	if name == "TombOfTheWarrior":
		if bool(obj.get("_geleert", false)):
			if Rules_Held.von(hero).temp_sources.has("TombOfTheWarrior"): return {"msg": "%s: %s" % [de, TEXT_GRAB_LEER], "done": true}
			_add_temp(hero, "TombOfTheWarrior", {"morale": KRIEGERGRAB_MORAL})
			return {"msg": "%s: %s" % [de, TEXT_GRAB_UMSONST], "done": true}
		obj["_geleert"] = true
		_add_temp(hero, "TombOfTheWarrior", {"morale": KRIEGERGRAB_MORAL})
		var id := _zufallsartefakt(["major"], rng)
		if id == "": return {"msg": "%s: %s" % [de, TEXT_GRAB_UMSONST], "done": true}
		Rules_Artifacts.pick_up(hero, id)
		return {"msg": "%s: %s (%s)" % [de, TEXT_GRAB, Rules_Artifacts.name_de(id)], "done": true, "artefakt": id}
	if bool(obj.get("_geleert", false)): return {"msg": "%s: %s" % [de, TEXT_NICHTS], "done": true}
	obj["_geleert"] = true
	var w: int = rng.randi_range(1, 10) if rng else 1
	var klassen: Array = []
	if name == "Skeleton":
		if w >= SKELETT_ARTEFAKT_AB: klassen = ["minor", "major"]
	elif w > KARREN_NICHTS_BIS and w <= KARREN_ROHSTOFF_BIS:
		var r: String = KARREN_ROHSTOFFE[rng.randi_range(0, KARREN_ROHSTOFFE.size() - 1)]
		var n: int = rng.randi_range(KARREN_MENGE[0], KARREN_MENGE[1])
		if Rules_Skills.has_perk(hero, Rules_Economy.FINDIGKEIT): n = Rules_Economy.findigkeit(n, rng)
		resources[r] = int(resources.get(r, 0)) + n
		return {"msg": "%s: %s +%d %s." % [de, TEXT_KARREN, n, Rules_Weeks.RES_DE.get(r, r)], "done": true}
	elif w > KARREN_ROHSTOFF_BIS:
		klassen = ["minor"]
	var id := _zufallsartefakt(klassen, rng) if not klassen.is_empty() else ""
	if id == "": return {"msg": "%s: %s" % [de, TEXT_NICHTS], "done": true}
	Rules_Artifacts.pick_up(hero, id)
	return {"msg": "%s: Gefunden: %s." % [de, Rules_Artifacts.name_de(id)], "done": true, "artefakt": id}

## Ein zufälliges Artefakt aus diesen Klassen, gleich verteilt über alle (die Klasse mit mehr Artefakten kommt öfter)
## [Exe: CArtifactsGenerator::vslot4_o28 0x00ca7730]; Auswahl wie Rules_Artifacts.id_for_shared.
static func _zufallsartefakt(klassen: Array, rng: RandomNumberGenerator) -> String:
	var c: Array = []
	for id in Rules_Artifacts.all():
		var a: Dictionary = Rules_Artifacts.all()[id]
		if a.get("generated", false) and klassen.has(str(a.get("class", ""))) and str(a.get("slot", "")) != "inventory": c.append(id)
	c.sort()
	return str(c[rng.randi_range(0, c.size() - 1)]) if not c.is_empty() and rng != null else ""

static func _weekly_taken(ctx: Dictionary, key: String, take: bool = true) -> bool:
	var weekly: Dictionary = ctx.get("weekly", {})
	var wk := int(ctx.get("week_abs", 1))
	if int(weekly.get(key, -1)) == wk: return true
	if take: weekly[key] = wk
	return false


# ---------------------------------------------------------------- Zwergenstollen (A-230)
## Rohstoff eines Zwergenstollens: einer aus Rules_Economy.DWARVEN_WARREN_CHOICES (kein Holz, kein Gold), festgelegt bei
## der Eroberung [Daten-Texte: 40_wirtschaft §4.1] und am Kartenobjekt gemerkt (`_rohstoff`; „_“-Schlüssel überstehen
## Szenenwechsel und Spielstand, map_view._monster_armies). Eine weitere Eroberung würfelt nicht neu [Annahme: „bei
## Eroberung festgelegt“ – ob das Original bei jeder Eroberung neu zieht, ist nicht geprüft].
static func stollen_rohstoff(o: Dictionary, rng: RandomNumberGenerator) -> String:
	var r := str(o.get("_rohstoff", ""))
	if not Rules_Economy.DWARVEN_WARREN_CHOICES.has(r):
		r = Rules_Economy.roll_dwarven_warren(rng)
		o["_rohstoff"] = r
	return r


## A-680: Verlassenes Bergwerk. Wächter: eine Variante nach Gewicht (ChanceOfVariant), feste Zahlen, einmal gewürfelt
## und nie erneuert [Daten: Abandoned_Mine.(AdvMapAbanMineShared).xdb GuardsVariants; Exe: CAdvMapAbanMine::vslot0_o200
## 0x00d2c390 -> FUN_00d2bf60; Logbuch R123; bestätigt: Emulation (R-993)]. Gewürfelt wird wie im Original beim Kartenstart
## (kingdom.gd, Saat ^ 0xA680); der Besuch würfelt nur, falls noch nicht geschehen.
const VERLASSENE_MINE_WACHEN := [
	{"gewicht": 30, "wachen": [["Necropolis/Skeleton", 40], ["Necropolis/Zombie", 30], ["Necropolis/Manes", 20], ["Necropolis/Wight", 5]]},
	{"gewicht": 25, "wachen": [["Necropolis/Walking_Dead", 34], ["Necropolis/Ghosts", 26], ["Necropolis/Lich", 9]]},
	{"gewicht": 25, "wachen": [["Dungeon/Assassin", 75]]},
	{"gewicht": 10, "wachen": [["Neutrals/Mummy", 14]]},
	{"gewicht": 10, "wachen": [["Neutrals/Earth_Elemental", 26]]},
]
## Reihenfolge von AvailableResources[7] in map.xdb [Daten]; das Paket trägt die erlaubten als Namen (`rohstoffe`).
const MINE_ROHSTOFF_REIHE := ["wood", "ore", "mercury", "crystal", "sulfur", "gem", "gold"]


## A-680: die Wächter des Bergwerks als Garnison `_spuk` (derselbe Weg wie die Gespenster aus Spuk in der Mine, R-715).
## Einmal je Objekt (`_wachen_gewuerfelt`); liefert die Stapel oder [] (schon gewürfelt).
static func verlassene_mine_wachen(o: Dictionary, rng: RandomNumberGenerator) -> Array:
	if bool(o.get("_wachen_gewuerfelt", false)): return []
	o["_wachen_gewuerfelt"] = true
	var summe := 0
	for v in VERLASSENE_MINE_WACHEN: summe += int(v.gewicht)
	var wurf := rng.randi_range(0, summe - 1)
	var wahl: Dictionary = VERLASSENE_MINE_WACHEN[0]
	for v in VERLASSENE_MINE_WACHEN:
		if wurf < int(v.gewicht): wahl = v; break
		wurf -= int(v.gewicht)
	var stapel: Array = []
	for w in wahl.wachen: stapel.append({"key": str(w[0]), "count": int(w[1])})
	o["_spuk"] = stapel
	return stapel


## A-680: der Rohstoff fällt bei der ersten Eroberung gleichverteilt unter den erlaubten (ohne: Gold) und bleibt für
## immer [Exe: FUN_00d2c610 0x00d2c610; Daten: map.xdb AvailableResources].
static func verlassene_mine_rohstoff(o: Dictionary, rng: RandomNumberGenerator) -> String:
	var r := str(o.get("_rohstoff", ""))
	if MINE_ROHSTOFF_REIHE.has(r): return r
	var erlaubt: Array = []
	for x in o.get("rohstoffe", []):
		if MINE_ROHSTOFF_REIHE.has(str(x)): erlaubt.append(str(x))
	if erlaubt.is_empty(): erlaubt = ["gold"]
	r = str(erlaubt[rng.randi_range(0, erlaubt.size() - 1)])
	o["_rohstoff"] = r
	return r


## A-680: Tagesertrag -- 1 Quecksilber/Kristall/Schwefel/Edelstein oder 1000 Gold; Holz und Erz fördern im Original
## **nichts** (kein Fall in CAdvMapAbanMine::vslot6_o200 0x00d2c4b0); vor der Eroberung nichts.
static func verlassene_mine_ertrag(o: Dictionary) -> Dictionary:
	var r := str(o.get("_rohstoff", ""))
	return Rules_Economy.mine_income("abandoned_mine", r) if Rules_Economy.ABANDONED_MINE_CHOICES.has(r) else {}


## Tagesertrag eines Zwergenstollens: 1 des festgelegten Rohstoffs [Daten-Texte: 40_wirtschaft §4.1]; vor der Eroberung
## (noch kein Rohstoff) nichts.
static func stollen_ertrag(o: Dictionary) -> Dictionary:
	var r := str(o.get("_rohstoff", ""))
	return Rules_Economy.mine_income("dwarven_warren", r) if Rules_Economy.DWARVEN_WARREN_CHOICES.has(r) else {}
