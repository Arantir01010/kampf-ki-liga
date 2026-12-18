## Lädt das aus dem Originalspiel extrahierte Regelwerk (JSON) – Autoload "GameData".
extends Node

const JsonDatei := preload("res://rules/json_datei.gd")
const Kreaturkennung := preload("res://rules/kreaturkennung.gd")   # CREATURE_* -> Schlüssel (T-240)

var creatures: Dictionary = {}
var towns: Dictionary = {}          # Stadtgebäude je Fraktion (data/towns.json, tools/build_towns_json.py)
## Zauber: Es gibt ZWEI Dateien, und nur eine gilt zur Laufzeit.
##   data/spells.json  (38 KB, 60 Zauber, kuratiert, deutsch)  -> Rules_Magic liest sie. Das ist die Wahrheit.
##   data/Spell.json   (428 KB, 504 Rohdatensaetze aus Spell.xdb, alle Zauber samt Symbolen und
##                      Platzhaltern)                            -> NUR Quelle fuer tools/build_spells_json.py
##                      und fuer R-010 (die restlichen Zauber). Wird NICHT geladen: 12,7 ms Parsen
##                      bei jedem Start fuer ein Feld, das niemand las (T-060).
## Der Spieler, der gerade am Zug ist (Rules_Spieler) -- oder null, wenn keine Partie läuft
## (Direktstart einer Szene, Tests). Gesetzt wird er von scripts/partie.gd bei der Übergabe.
##
## Seit D-010 ist er die **alleinige Quelle** für Held, Armee, Heldenliste und offene
## Stufenaufstiege. Die vier Felder unten sind keine Speicher mehr, sondern Eigenschaften,
## die auf `aktiver_spieler` durchgreifen. Vorher lag derselbe Zustand doppelt -- hier und
## in Rules_Spieler -- und wurde beim Zugwechsel hin- und herkopiert; wer eine Kopie
## vergaß, verlor stumm den Fortschritt eines Spielers.
##
## Die rund 110 Aufrufstellen in scripts/ und ui/ mussten dafür nicht angefasst werden:
## `GameData.hero` liest und schreibt sich weiter wie ein Feld.
var aktiver_spieler = null

## Rückfallspeicher ohne Partie (Direktstart, Tests). Sobald ein Spieler gesetzt ist,
## wird er nicht mehr gelesen.
var _hero_ohne_partie = null
var _armee_ohne_partie: Array = []
var _helden_ohne_partie: Array = []
var _aufstiege_ohne_partie: Array = []
var _taverne_ohne_partie: Array = []

## Armee des Helden: Array von Stapeln {key: "Dwarf/Axe_Fighter", count: int}, höchstens 7 Plätze. Aufbau und typisierter
## Zugriff: Rules_Armeestapel (rules/armeestapel.gd, D-030).
var hero_army: Array:
	get:
		return aktiver_spieler.armee if aktiver_spieler != null else _armee_ohne_partie
	set(wert):
		if aktiver_spieler != null: aktiver_spieler.armee = wert
		else: _armee_ohne_partie = wert
## Der Held: ein Dictionary, dessen Felder, Vorgaben und Sammlungen Rules_Held beschreibt (rules/held.gd, D-030) --
## `Rules_Held.von(GameData.hero)` ist der typisierte Zugriff darauf. null = kein Held (nach Niederlage).
## Eigenschaft, kein Speicher -- siehe `aktiver_spieler` oben (D-010).
var hero:
	get:
		return aktiver_spieler.held if aktiver_spieler != null else _hero_ohne_partie
	set(wert):
		if aktiver_spieler != null: aktiver_spieler.held = wert
		else: _hero_ohne_partie = wert
## Alle eigenen Helden EINES Spielers. Seit Runde 18 stehen sie ALLE gleichzeitig auf der Karte (im
## Original bis zu acht – so viele Plätze hat auch die Helden-/Stadtleiste des Abenteuerbildschirms);
## `hero` ist der gerade gesteuerte. Jeder Held führt seine eigene Armee in `Rules_Held.army`; `hero_army` ist
## immer die Armee des AKTIVEN Helden und wird beim Wechsel umgehängt (aktiven_helden_setzen).
## Seit D-010 wohnt sie in Rules_Spieler.helden; hier steht nur noch der Zugriff darauf.
var heroes: Array:
	get:
		return aktiver_spieler.helden if aktiver_spieler != null else _helden_ohne_partie
	set(wert):
		if aktiver_spieler != null: aktiver_spieler.helden = wert
		else: _helden_ohne_partie = wert
## Helden des Spielers in der Taverne (geflohen, kapituliert, geschlagen -- A-060), zum
## Wiederanwerben. Eigenschaft auf Rules_Spieler.taverne.
var taverne: Array:
	get:
		return aktiver_spieler.taverne if aktiver_spieler != null else _taverne_ohne_partie
	set(wert):
		if aktiver_spieler != null: aktiver_spieler.taverne = wert
		else: _taverne_ohne_partie = wert
## R-985: Der Heldenpool der Partie (Rules_Heldenpool) -- dasselbe Wörterbuch wie Partie.heldenpool, umgehängt in
## Partie._zustand_laden. Stadt- und Kartentaverne tauschen beim Anwerben den frischen Helden gegen den gespeicherten
## (Stufe, Fertigkeiten, Artefakte), wenn der Name darin liegt. Ohne Partie leer.
var heldenpool: Dictionary = {}
## So viele Helden darf ein Spieler zugleich führen (acht Plätze in der Original-Heldenleiste). Das Original senkt auf 6, wenn der Satz aus Slot +0x14 des Objekts an Spieler+0x228 ein gesetztes Byte 0/1 und einen int > 6 hat [Exe: FUN_00a47290 0x00a47290, bestätigt: Emulation R-993 für die Funktion; Bedeutung des Satzes (große Karten?) unbestätigt] – im Port noch fest 8.
const MAX_HELDEN := 8
## Heldenliste aus data/heroes.json (tools/build_heroes_json.py aus 20_helden §6.2): [{name, class, faction, spec_id, skills, perks, campaign}]
var hero_data: Array = []
## Laufendes Wochenereignis (Rules_Weeks-ID, "" = keines) – von Kingdom gesetzt; wirkt auf Kampf-XP (Torheit/Ehre).
var week_id := ""
var hero_rng := RandomNumberGenerator.new()
## L-220: Saat der nächsten Partie aus der Kartenszene (-1 = gewürfelt, wie bisher). Messläufe setzen sie nach
## `neues_spiel()`; `Partie.starten` liest sie, wenn ihm keine Saat übergeben wird.
var partie_saat := -1
## Noch nicht abgehandelte Stufenaufstiege [{level, stat}] – die Level-Up-Dialoge (scenes/levelup.tscn) arbeiten sie der
## Reihe nach ab; das Angebot wird erst beim Anzeigen gezogen (hängt von der vorigen Wahl ab).
## Eigenschaft auf Rules_Spieler.offene_stufenaufstiege (D-010).
var pending_levelups: Array:
	get:
		return aktiver_spieler.offene_stufenaufstiege if aktiver_spieler != null else _aufstiege_ohne_partie
	set(wert):
		if aktiver_spieler != null: aktiver_spieler.offene_stufenaufstiege = wert
		else: _aufstiege_ohne_partie = wert
## Vom Hauptmenü gewählte Karte (Paketpfad aus maps/manifest.json); "" = Direktstart von map_view
## (dann bleibt deren @export map_dir – Erbschaft – stehen).
var selected_map := ""
## Vom Hauptmenü gewählte Schwierigkeit ("easy"|"normal"|"hard"|"heroic") – Rules_Economy.starting_resources
## und Neutralen-Koeffizienten (Kingdom.setup).
var selected_difficulty := "normal"
## R-991: Art des Stufenaufstiegs der Partie (Rules_Skills.AUFSTIEG_ORIGINAL | AUFSTIEG_RAD) -- vor Spielbeginn in der
## Einrichtung gewählt (scripts/hotseat_setup.gd), für alle Spieler und die KI gleich, im Spielstand (gamedata) und damit
## auch im Anfangsstand des Netzspiels. Vorgabe ist das Original.
var stufenaufstieg := "original"
## K-884: Kreaturenfähigkeiten der Partie (Rules_Faehigkeiten.ART_ORIGINAL | ART_PORT) -- in der Einrichtung gewählt wie der
## Stufenaufstieg (Vorgabe dort Überarbeitet), im Spielstand und Anfangsstand des Netzspiels. Kampagnen, Szenarien ohne
## Einrichtung und alte Stände: Original. Jeder neue Kampf (Szene, Schnellkampf) übernimmt sie über ART_VORGABE.
var faehigkeiten_art := "original":
	set(wert):
		faehigkeiten_art = Rules_Faehigkeiten.art(wert)
		Rules_Faehigkeiten.ART_VORGABE = faehigkeiten_art
## Gewählte Startfraktion – einer der acht Schlüssel aus towns.json (Haven, Inferno, Necromancy,
## Dungeon, Academy, Preserve, Dwarves, Stronghold). Wird im Hot-Seat-Bildschirm gesetzt (U-010);
## Zuflucht ist die Vorgabe, nicht mehr die einzige Möglichkeit (R-020).
var selected_faction := "Haven"

## Wie viele Menschen im Hotseat mitspielen (2..8). Wird im Kartenwahl-Bildschirm
## gesetzt; unbesetzte Plätze der Karte bleiben neutral. 1 = wie bisher allein.
var spieler_anzahl := 1
## Spieler-Einrichtung aus dem Hot-Seat-Bildschirm (U-010): je Platz {platz, name, mensch, fraktion,
## geschlossen}. Leer = Einzelspieler bzw. `spieler_anzahl` Menschen auf den ersten Plätzen (bisheriger Weg).
var spieler_setup: Array = []
const Rules_Heldenwahl := preload("res://rules/heldenwahl.gd")   # U-950
var selected_startheld := ""        # U-950: Held von Platz 1 aus der Einrichtung ("" = STARTHELDEN); nur für neues_spiel()
## R-530: Würfel = zufälliger Held der Fraktion (hero_rng). Nur der Kartenstart aus dem Hauptmenü setzt es; Proben und
## Regeltests lassen es aus und behalten die Vorgabe (Klaus).
var startheld_wuerfeln := false
## Gesicherter Stand der laufenden Partie (scripts/partie.gd::sichern).
##
## Kampf- und Stadtbildschirm laden die Kartenszene neu; ohne diesen Umweg wäre
## danach alles weg, was nicht in einem Autoload steht -- Zugreihenfolge, Tag,
## Nebel und sämtliche Mitspieler. Leer heißt: neue Partie.
var partie_zustand: Dictionary = {}
## R-030: das laufende Kartenskript der Partie (scripts/kartenskript.gd) -- hier, weil die Kartenszene bei jedem Kampf
## und Stadtbesuch neu entsteht, die Lua-Threads und Trigger des Skripts aber weiterlaufen müssen. null = keins.
var kartenskript = null
## R-500: Skriptstand aus einem geladenen Spielstand (kartenskript.sichern()); die Kartenszene setzt damit fort und
## leert es. Leer = keiner (neue Partie oder Karte ohne Skript).
var kartenskript_stand: Dictionary = {}
## R-090: die laufende Kampagnenmission {id, nr, bonus, angelegt}; leer = keine Kampagne.
var kampagne: Dictionary = {}
## R-090: wohin das Hauptmenü nach einer Kampagnenmission führt ({kampagne, ergebnis}); das Menü leert es.
var menue_ziel: Dictionary = {}

## Neue Partie: Kampf-/Kartenzustand verwerfen und den Starthelden samt Armee frisch aufsetzen
## (vom Hauptmenü vor dem Kartenstart gerufen, damit eine zweite Partie nicht den alten Stand erbt).
func neues_spiel() -> void:
	combat_setup = null
	combat_result = null
	map_state = null
	# Ohne dieses Leeren würde die neue Karte den Stand der alten Partie laden.
	partie_zustand = {}
	partie_saat = -1                 # L-220: die Saat eines Messlaufs gilt für genau eine Partie
	if kartenskript != null:
		kartenskript.schliessen()
	kartenskript = null
	kartenskript_stand = {}
	kampagne = {}
	pending_levelups = []
	week_id = ""
	hero = new_starthero()
	heroes = [hero]
	hero_army = starting_army()
	taverne = []

func _ready() -> void:
	creatures = _load_json("res://data/creatures.json")
	towns = _load_json("res://data/towns.json")
	hero_data = _load_json("res://data/heroes.json").get("heroes", [])
	hero_rng.randomize()
	if hero == null: hero = new_starthero()
	if heroes.is_empty(): heroes = [hero]
	if hero_army.is_empty(): hero_army = starting_army()
	# Diese Zeile stand bis T-040 hinter dem `return` von creature_faction() und lief
	# nie -- der Fund, mit dem 06_plan/werkzeug/toter_code.py seine Berechtigung bewies.
	print("GameData: %d Kreaturen, %d Helden, %d Stadtfraktionen geladen" % [creatures.size(), hero_data.size(), towns.size()])

## Startheld je Fraktion. **Das Original hat dafür keine Regel** – dort setzt jede Karte ihren
## Starthelden, und die Taverne zieht zufällig. Für den fraktionsfreien Start des Ports muss also
## einer gewählt werden; das ist eine Setzung, keine Herleitung `[Annahme: je Fraktion der erste
## Held ohne Kampagnenbindung aus heroes.json; Zuflucht behält Klaus, weil der UI-Abgleich
## (docs/ui/abgleich Nr. 915) und mehrere Regeltests ihn beim Namen nennen]`.
const STARTHELDEN := {
	"Haven": "Klaus", "Inferno": "Alastor", "Necromancy": "Deirdre", "Dungeon": "Eruina",
	"Academy": "Faiz", "Preserve": "Anwen", "Dwarves": "Brand", "Stronghold": "Garuna",
}

## Datensatz eines Helden aus heroes.json ({} wenn unbekannt).
func hero_entry(name: String) -> Dictionary:
	for d in hero_data:
		if str(d.get("name", "")) == name:
			return d
	return {}

## Startheld der Fraktion, aufgebaut AUS DEN DATEN (Klasse, Startfertigkeiten, Fähigkeiten,
## Spezialisierung) – derselbe Weg wie `Rules_Town.hire`, damit es nur eine Stelle gibt, an der
## ein Held aus heroes.json entsteht.
##
## Vorher stand Klaus hier fest im Code, und zwar falsch: `init_hero` bekam nur
## `HERO_SKILL_OFFENCE`, obwohl die eigene Kopfzeile und heroes.json auch
## `HERO_SKILL_TRAINING` (Einfacher Gegenschlag) nennen. Der Fehler fiel nie auf, weil die
## Regeltests ihren eigenen Klaus bauen (`regel_test.gd::_klaus`) statt diesen hier.
##
## U-950: `held` ist der in der Einrichtung gewählte Name; ohne Fraktion (Platz 1, neues_spiel) gilt
## `selected_startheld`. Unbekannt, Kampagnenheld oder aus fremder Fraktion → Vorgabe der Fraktion.
## R-530: `gesperrt` = in der Partie vergebene Namen (Partie.vergebene_helden), `rng` = Würfel der Partie je Platz;
## ohne `rng` würfelt hero_rng, wenn startheld_wuerfeln steht, sonst gilt die Vorgabe.
func new_starthero(faction := "", held := "", gesperrt: Array = [], rng: RandomNumberGenerator = null) -> Dictionary:
	var f := faction if faction != "" else selected_faction
	var wahl := held if held != "" else (selected_startheld if faction == "" else "")
	var r := rng if rng != null else (hero_rng if startheld_wuerfeln else null)
	var name := Rules_Heldenwahl.startheld(hero_data, f, wahl, STARTHELDEN, gesperrt, r)
	var d := hero_entry(name)
	# `d` ist der Eintrag aus heroes.json (Datensatz, kein Held): class, skills, perks, spec_id, spec_de
	var hs := Rules_Held.neu(name, str(d.get("class", "Knight")))
	var h := hs.daten
	Rules_Skills.init_hero(h, d.get("skills", {}), d.get("perks", []))
	Rules_Artifacts.ensure(h)
	hs.specialization = str(d.get("spec_id", ""))
	hs.specialization_de = str(d.get("spec_de", ""))
	hs.runen = []            # Runen lernt er im Runenschrein, nicht aus der Heldendatei (R-470)
	return h

## R-570: Startheld und Startarmee einer neuen Partie an die Fraktion der Startstadt binden -- die Kartenszene ruft das
## vor dem Aufstellen der Figur (feste Stadt der Karte, Rules_Heldenwahl.feste_fraktion). Passt der Held, bleibt alles,
## auch ein gewählter. Sonst entsteht der Held dieser Fraktion samt ihrer Startarmee: ohne Würfel die Vorgabe
## (STARTHELDEN) -- hierher kommen nur Wege an der Einrichtung vorbei (Proben, Direktstart), die die Einrichtung seit
## R-570 schon sperrt. Liefert true, wenn berichtigt wurde.
func startheld_an_fraktion(fk: String) -> bool:
	if fk == "" or not towns.has(fk) or hero == null: return false
	if Rules_Heldenwahl.fraktion_von(hero_data, Rules_Held.von(hero).name) == fk: return false
	var alt := Rules_Held.von(hero).name
	selected_faction = fk
	hero = new_starthero(fk)
	heroes = [hero]
	hero_army = starting_army(fk)
	print("[Text] %s %s %s" % [alt, fk, Rules_Held.von(hero).name])
	return true

## Erfahrung an den Helden (inkl. Erfahrungsboni: Erleuchtung +5/10/15 %, Artefakte/Spezialisierung xp_pct);
## liefert Level-Up-Ereignisse [{level, stat}] (Rules_Hero.add_xp) und reiht sie für die Level-Up-Dialoge ein.
func add_hero_xp(xp: int, with_bonus: bool = false) -> Array:
	if hero == null: return []
	if with_bonus:
		var e := hero_effective()
		xp = Rules_Experience.combat_xp(xp, int(e.enlightenment), float(e.xp_pct), Rules_Weeks.xp_key(week_id))
	if kartenskript != null:                    # R-510: SetHeroesExpCoef des Kartenskripts
		xp = int(round(xp * float(kartenskript.zustand.get("xp_koef", 1.0))))
	var events := Rules_Hero.add_xp(hero, xp, hero_rng)
	for ev in events: pending_levelups.append(ev)
	if not events.is_empty(): Rules_Skills.sync_enlightenment(hero, hero_rng)
	return events

## Effektive Heldenwerte (Rules_Modifiers.hero_effective) – von combat.gd/hero_controller.gd genutzt.
func hero_effective() -> Dictionary:
	return Rules_Modifiers.hero_effective(hero)

## Nächster offener Stufenaufstieg mit frisch gezogenem Angebot (Rules_Skills.offer) oder null. R-991: in der Art der
## Partie (`stufenaufstieg`) -- am Fertigkeitenrad steht alles Erreichbare im Angebot, für Menschen wie für die KI
## (partie._ki_stufenaufstiege wählt dann aus allem nach AIRacesValues).
func next_levelup():
	if hero == null or pending_levelups.is_empty(): return null
	var ev: Dictionary = pending_levelups[0]
	ev["offer"] = Rules_Skills.offer(hero, hero_rng, Rules_Skills.aufstieg_art(stufenaufstieg))
	return ev

## Wahl anwenden (choice aus offer.skills/.perks oder {} = nichts) und den Aufstieg abschließen. Liefert die Meldung.
func apply_levelup_choice(choice: Dictionary, resources = null) -> String:
	if pending_levelups.is_empty(): return ""
	pending_levelups.pop_front()
	if hero == null or choice.is_empty(): return ""
	var msg := Rules_Skills.apply_choice(hero, choice, hero_rng, resources)
	# Studierter (+1000 XP) kann weitere Stufen auslösen
	var target := Rules_Experience.level_for_xp(Rules_Held.von(hero).xp)
	if target > Rules_Held.von(hero).level:
		for ev in Rules_Hero.add_xp(hero, 0, hero_rng): pending_levelups.append(ev)
	return msg

## Namen aller eigenen Helden (für den Tavernenpool).
func hero_names() -> Array:
	var out := []
	for h in heroes:
		if h != null: out.append(Rules_Held.von(h).name)
	return out

## Neuen Helden (Taverne) aufnehmen. Seit Runde 18 steht er sofort mit auf der Karte (bis zu acht
## Helden); der aktive Held bleibt der bisherige, sofern es einen gibt.
## Rückgabe: true, wenn der neue Held gleich der aktive ist (kein Held vorher).
func add_hero(h: Dictionary, army: Array) -> bool:
	if heroes.size() >= MAX_HELDEN: return false
	Rules_Held.von(h).army = army
	heroes.append(h)
	if hero == null:
		hero = h
		hero_army = army.duplicate(true)
		return true
	return false

## Erste Aufwertung einer Basiskreatur ("Haven/Peasant" -> "Haven/Militiaman"), "" wenn keine (BaseCreature-Abgleich ohne
## Unterstriche; Daten-Tippfehler wie CREATURE_BROWLER bleiben unaufgelöst).
func upgrade_of(key: String) -> String:
	var c: Dictionary = creatures.get(key, {})
	if c.is_empty() or bool(c.get("Upgrade", false)): return ""
	var want := str(c.get("_id", "")).replace("_", "").to_lower()
	var folder := key.get_base_dir()
	var best := ""
	for k in creatures:
		var u: Dictionary = creatures[k]
		if not bool(u.get("Upgrade", false)) or str(k).contains("/3rd/"): continue
		if str(u.get("BaseCreature", "")).replace("CREATURE_", "").replace("_", "").to_lower() != want: continue
		if str(k).get_base_dir() == folder: return k
		if best == "": best = k
	return best

## Fraktion einer Kreatur ("Dwarf", "Haven", …).
func creature_faction(key: String) -> String:
	return str(creatures.get(key, {}).get("_faction", "Neutrals"))

## Startarmee der Fraktion nach HeroArmyGeneration `[Daten: HeroArmyGeneration]`: Stufe 1 =
## 100–150 % des Wochenwachstums, Stufe 2 = 60–80 %, Stufe 3 = −60…+40 % (negativ = kein Stapel).
##
## Gerechnet wird das NICHT hier, sondern in `Rules_Town.starting_army` – dort steht die Regel seit
## der Taverne, und zwei Fassungen derselben Regel driften auseinander. Diese Funktion wählt nur die
## Stadt der Fraktion aus und reicht den Würfel durch.
##
## Bis R-020 standen hier feste Zwergenwerte (Defender 22, Axe_Fighter 10, `[Annahme: ohne Zufall]`) –
## und zwar für einen Helden, den heroes.json der **Zuflucht** zuordnet. Fraktion des Helden und
## Fraktion seiner Armee gingen also auseinander.
func starting_army(faction := "") -> Array:
	var f := faction if faction != "" else selected_faction
	if not towns.has(f):
		f = "Haven"
	return Rules_Town.new(f, towns, creatures).starting_army(hero_rng)

## Deutscher Kreaturenname.
func creature_name(key: String) -> String:
	return str(creatures.get(key, {}).get("_name", key))

## T-959: schreibgeschützt und mit jedem anderen Leser geteilt -- wer einen Datensatz ändern will, nimmt duplicate(true).
func _load_json(path: String) -> Dictionary:
	return JsonDatei.woerterbuch(path)

## Kreaturen einer Fraktion, sortiert nach Tier.
func creatures_of(faction: String) -> Array:
	var out := []
	for key in creatures:
		var c = creatures[key]
		if c.get("_faction", "") == faction:
			out.append(c)
	out.sort_custom(func(a, b): return int(a.get("CreatureTier", 0)) < int(b.get("CreatureTier", 0)))
	return out

## Pfad zum exportierten OBJ-Modell einer Kreatur (aus dem _character-href abgeleitet).
func model_path(c: Dictionary) -> String:
	var href: String = c.get("_character", "")
	if href == "":
		return ""
	# "/Characters/Creatures/Dwarves/T2_Dwarf/SpearFighter.(Character).xdb#..." -> models/Characters/Creatures/Dwarves/T2_Dwarf/SpearFighter.obj
	var p := href.split("#")[0].replace(".(Character).xdb", "")
	var glb := "res://models_anim" + p + ".glb"
	if ResourceLoader.exists(glb):
		return glb
	# Datenpfade weichen teils in der Schreibung von den Dateien ab ("Pitfiend" ↔ PitFiend.glb):
	# case-insensitiv im Ordner suchen
	var ci := _find_case_insensitive(glb)
	if ci != "":
		return ci
	return "res://models" + p + ".obj"

## Datei case-insensitiv im selben Ordner finden ("" wenn keine).
static func _find_case_insensitive(path: String) -> String:
	var dir := path.get_base_dir()
	var want := path.get_file().to_lower()
	var da := DirAccess.open(dir)
	if da == null: return ""
	for f in da.get_files():
		if f.to_lower() == want:
			return dir + "/" + f
	return ""

# ---------------------------------------------------------------- Kampf-Übergabe (kein weiterer Autoload nötig)
## Vor dem Szenenwechsel gesetzt: {"attacker": [{"key", "count"}], "defender": [...], "monster": obj|null}
var combat_setup = null
## Nach dem Kampf gesetzt: {"victory", "xp", "monster", "survivors": [{key, count}], "kills", "actions",
## "hero_attacks", "morale_events", "luck_events", "survivors_verteidiger", "xp_verteidiger",
## "maschinen": {seite: {kennung: steht noch}} (Kriegsmaschinen, K-040)}
var combat_result = null
## Kartenzustand (Held, Königreich, entfernte Objekte) zum Wiederherstellen nach dem Kampf.
var map_state = null

## Standard-Testarmee des Helden (Zwerge).
func test_army() -> Array:
	return [{"key": "Dwarf/Axe_Fighter", "count": 20}, {"key": "Dwarf/Bear_Raider", "count": 10}, {"key": "Dwarf/Thane", "count": 5}]

## "CREATURE_PIT_FIEND" -> Schlüssel "Inferno/PitFiend". Zuerst die Tabelle aus RefTables
## (`data/creature_ids.json`, T-240) -- sie ist vollständig und namentlich `[Daten]`. Der
## Namensvergleich (ohne Unterstriche, ohne Groß/Klein) bleibt nur für Namen, die keine Kennung
## sind: Shared-Dateinamen wie "Pit_Fiend" aus `monster_army()`.
##
## Bis T-240 war der Vergleich der einzige Weg und verfehlte 19 der 179 Kreaturen still: die ganze
## Bastion (die Daten nummerieren: Orcs/Goblin1, Orcs/Orc2 …), Inferno/Cerberius, Necropolis/Ghosts,
## drei Zwergeneinheiten. Folge unter anderem: Nekromantie auf Wölfe, Greife oder Nachtmahre erweckte
## nichts, weil die Trefferpunkte des Geists als 0 ankamen (00_stolpersteine.md 20.1).
func creature_key_for(creature_id: String) -> String:
	var aus_tabelle := Kreaturkennung.schluessel(creature_id)
	if aus_tabelle != "": return aus_tabelle
	var want := creature_id.replace("CREATURE_", "").replace("_", "").to_lower()
	for key in creatures:
		if str(creatures[key].get("_id", "")).replace("_", "").to_lower() == want:
			return key
	# Eine echte Kennung, die weder die Tabelle noch der Name trifft, ist eine Datenlücke --
	# einmal melden statt still "" zu liefern (das war genau der Fehler, den T-240 behebt).
	var echte_kennung := creature_id.begins_with("CREATURE_") and creature_id != "CREATURE_UNKNOWN"
	if echte_kennung and not _kennung_gemeldet.has(creature_id):
		_kennung_gemeldet[creature_id] = true
		push_warning("[Text] %s" % creature_id)
	return ""

var _kennung_gemeldet: Dictionary = {}

## Zufällige Basiskreatur einer Stufe (für Random-Monster-L1..L7).
func random_creature_of_tier(tier: int, rng: RandomNumberGenerator) -> String:
	var cands := []
	for key in creatures:
		var c = creatures[key]
		if int(c.get("CreatureTier", 0)) == tier and not bool(c.get("Upgrade", false)) and c.get("SubjectOfRandomGeneration", true) and not str(key).contains("/3rd/"):
			cands.append(key)
	if cands.is_empty(): return "Haven/Peasant"
	return cands[rng.randi_range(0, cands.size() - 1)]

## Kreatur und Anzahl eines Kartenmonsters. Amount "0" = zufällig: Richtwert nach Stufe [Annahme, Kompendium §2].
func monster_army(obj: Dictionary, rng: RandomNumberGenerator) -> Array:
	# Hat der Kartenaufbau das Zufallsmonster schon aufgeloest (A-070), gilt SEINE Wahl. Sonst
	# stuende auf der Karte ein anderes Modell als im Kampf — und beim Laden noch ein drittes.
	if obj.has("aufgeloest"):
		return [{"key": str(obj["aufgeloest"]), "count": maxi(1, int(obj.get("aufgeloest_anzahl", 1)))}]
	var key := ""
	if obj.has("creature"): key = creature_key_for(str(obj.creature))
	var shared := str(obj.get("shared", ""))
	# Feste Monster ohne creature-Eintrag (z. B. Pit_Fiend, ArchDevil – build_map kennt nur _id ohne Unterstriche):
	# Kreatur aus dem Shared-Dateinamen ableiten
	if key == "":
		key = creature_key_for(shared.get_file().split(".")[0])
	if key == "":
		# Die Stufe steht seit D-020 fertig im Kartenpaket: build_map.py löst
		# "Random-Monster-L3" einmalig auf. Der RegEx-Weg bleibt als Rückfall für
		# ältere Pakete, die das Feld noch nicht führen.
		var tier := int(obj.get("random_tier", 0))
		if tier <= 0:
			var m := RegEx.new(); m.compile("Random-Monster-L(\\d)")
			var r := m.search(shared)
			tier = int(r.get_string(1)) if r else 1
		key = random_creature_of_tier(tier, rng)
	if key == "": key = "Haven/Peasant"
	var amount := int(str(obj.get("Amount", "0")))
	if amount <= 0:
		var tier := int(creatures.get(key, {}).get("CreatureTier", 1))
		# [Annahme] Richtwerte für Zufallsmonster ohne feste Anzahl, aus dem Gefühl
		# fürs Original geschätzt und nicht aus den Spieldaten belegt -- anders als
		# die Formeln in rules/, die alle eine Quelle tragen. Index = Kreaturenstufe,
		# Index 0 bleibt frei. Stufe 8 (Aufwertungen aus Tribes of the East) fällt
		# durch das clampi auf den Stufe-7-Wert zurück; das ist bewusst so, solange
		# keine belegten Zahlen dafür vorliegen.
		var base: Array = [0, 30, 20, 15, 10, 6, 4, 2]
		amount = int(base[clampi(tier, 1, 7)] * rng.randf_range(0.75, 1.25))
		amount = maxi(1, amount)
	return [{"key": key, "count": amount}]


# ---------------------------------------------------------------- Mehrere Helden (Runde 18)
## Missionsstatistik des Spielers am Zug (U-280, Rules_Statistik) – ohne Partie ein Wegwerf-Wörterbuch, damit die
## Zählstellen in Stadt und Karte nicht nach der Partie fragen müssen.
func statistik() -> Dictionary:
	return aktiver_spieler.statistik if aktiver_spieler != null else {}

## Aktiven Helden wechseln: die Armee des bisherigen Helden wird in seinen Datensatz zurück-
## geschrieben, die des neuen geladen. Gibt true zurück, wenn sich etwas geändert hat.
func aktiven_helden_setzen(h) -> bool:
	if h == null or h == hero: return false
	if hero != null: Rules_Held.von(hero).army = hero_army.duplicate(true)
	hero = h
	hero_army = Rules_Held.von(h).armee_lesen().duplicate(true)
	# R-705: Erfahrung, die er als nicht geführter Held bekam (Mentor beim Treffen), hebt jetzt seine Stufe
	if Rules_Experience.level_for_xp(Rules_Held.von(hero).xp) > Rules_Held.von(hero).level:
		for ev in Rules_Hero.add_xp(hero, 0, hero_rng): pending_levelups.append(ev)
	return true

## Armee des aktiven Helden in seinen Datensatz sichern (vor Szenenwechsel/Speichern).
func armee_sichern() -> void:
	if hero != null: Rules_Held.von(hero).army = hero_army.duplicate(true)

## Index des aktiven Helden in `heroes` (−1, wenn er nicht in der Liste steht).
func held_index() -> int:
	return heroes.find(hero)

## Nächsten Helden der Liste aktivieren (für den „Held"-Knopf des Steuerrads und die Tab-Taste).
func naechster_held() -> bool:
	if heroes.size() < 2: return false
	var i := held_index()
	return aktiven_helden_setzen(heroes[(i + 1) % heroes.size()])

## Held zur Liste hinzufügen (Taverne). Liefert false, wenn das Limit erreicht ist.
func held_aufnehmen(h) -> bool:
	if h == null or heroes.size() >= MAX_HELDEN: return false
	# Wird der GERADE aktive Held nachgetragen, gehört ihm die laufende Armee – sonst würde ein
	# späterer Heldenwechsel sie durch eine leere Liste ersetzen.
	if not (Rules_Held.von(h).hat("army")): Rules_Held.von(h).army = hero_army.duplicate(true) if h == hero else []
	heroes.append(h)
	return true
