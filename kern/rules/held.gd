## Rules_Held – der Held als benannte, typisierte Struktur (D-030).
##
## Der Held ist im ganzen Port ein Dictionary (Rules_Hero.new_hero, Rules_Skills.init_hero, Rules_Artifacts, der
## Heldeneintrag aus data/heroes.json, der Spielstand). Diese Klasse ist eine **Sicht** auf dieses Dictionary, keine
## Kopie: Jede Eigenschaft liest und schreibt das Dictionary, das in `Rules_Spieler.helden` steht. So laufen alle
## Aufrufer, die den Helden als Dictionary weiterreichen (scripts/, ui/, Spielstand), unverändert weiter, und
## typisierter Code sieht einen Schreibfehler im Feldnamen beim Übersetzen statt im Spiel:
##
##     var h := Rules_Held.von(GameData.hero)
##     h.level += 1              # ändert GameData.hero["level"]
##     h.levle += 1              # Übersetzungsfehler -- vorher legte hero["levle"] still ein neues Feld an
##
## Schritt 1 von D-030: die Struktur und ihre Benutzung in rules/. Schritt 2 (D-130): scripts/ und ui/ lesen und
## schreiben Held und Stapel nur noch über die Sichten; sie reichen das Dictionary weiter, fassen aber keine Felder mehr
## an (die begründeten Ausnahmen stehen in D-130). Erst wenn auch rules/ das Dictionary nicht mehr direkt anfasst, kann
## die Sicht zur Klasse mit eigenen Feldern werden (Speichern und Laden über `sichern`/`laden` bleiben dabei, wie sie sind).
##
## Vorgaben fehlender Schlüssel: die häufigste Vorgabe der bisherigen Leser (`level` 1, alles Zählbare 0, Texte "").
## `klasse` liefert "" ohne Eintrag -- die Leser teilen sich zwischen "" und "Knight"; wer die Klasse der Regeln braucht,
## fragt Rules_Hero.CLASSES mit Rückfall.
##
## Sammlungen (Fertigkeiten, Talente, Artefakte, Zauber ...): Der Zugriff liefert **das** Array oder Dictionary im
## Helden und legt es leer an, wenn es fehlt -- wie das Muster `if not hero.has("spells"): hero["spells"] = []`, das
## rules/ an etwa zehn Stellen hat. Steht dort etwas anderen Typs, meldet der Zugriff einen Fehler (push_error) und
## liefert eine leere, nicht eingehängte Sammlung -- er überschreibt nichts. Wer wissen muss, ob ein Schlüssel fehlt
## (die Runen: ohne Eintrag gelten die der Rasse, scripts/town.gd), fragt `hat()`. Zuweisen (`h.army = liste`) ersetzt
## die Sammlung im Dictionary, wie `hero["army"] = liste` vorher (D-130).
##
## Wer nur liest, legt nichts an: `meisterschaft()`, `hat_talent()`, `kennt_zauber()` und die Lesezugriffe
## `fertigkeiten_lesen()`, `talente_lesen()`, `zauber_lesen()`, `armee_lesen()`, `artefakte_lesen()`, `rucksack_lesen()`,
## `kriegsmaschinen_lesen()`, `miniartefakte_lesen()`, `erzfeinde_lesen()`, `runen_lesen()`, `aufstellung_lesen()` lassen den Helden unverändert -- ein Leser, der Schlüssel anlegte,
## änderte Spielstände und Vergleiche.
##
## INV-2: RefCounted, keine Engine-Typen.
class_name Rules_Held
extends RefCounted

## Das Dictionary, auf das die Sicht zeigt -- dasselbe Objekt, das der Spieler führt.
var daten: Dictionary

# ------------------------------------------------------------------ Werte
var name: String:
	get: return str(daten.get("name", ""))
	set(wert): daten["name"] = wert

## Heldenklasse (Rules_Hero.CLASSES: "Knight", "Necromancer", ...), "" ohne Eintrag. Im Dictionary `class`.
var klasse: String:
	get: return str(daten.get("class", ""))
	set(wert): daten["class"] = wert

var level: int:
	get: return int(daten.get("level", 1))
	set(wert): daten["level"] = wert

var xp: int:
	get: return int(daten.get("xp", 0))
	set(wert): daten["xp"] = wert

var attack: int:
	get: return int(daten.get("attack", 0))
	set(wert): daten["attack"] = wert

var defence: int:
	get: return int(daten.get("defence", 0))
	set(wert): daten["defence"] = wert

var spellpower: int:
	get: return int(daten.get("spellpower", 0))
	set(wert): daten["spellpower"] = wert

var knowledge: int:
	get: return int(daten.get("knowledge", 0))
	set(wert): daten["knowledge"] = wert

var mana: int:
	get: return int(daten.get("mana", 0))
	set(wert): daten["mana"] = wert

var luck: int:
	get: return int(daten.get("luck", 0))
	set(wert): daten["luck"] = wert

var morale: int:
	get: return int(daten.get("morale", 0))
	set(wert): daten["morale"] = wert

## Kennung der Spezialisierung (data/heroes.json `spec_id`), "" ohne.
var specialization: String:
	get: return str(daten.get("specialization", ""))
	set(wert): daten["specialization"] = wert

## Deutscher Name der Spezialisierung (data/heroes.json `spec_de`), "" ohne -- Schlüssel für HeldenTexte.
var specialization_de: String:
	get: return str(daten.get("specialization_de", ""))
	set(wert): daten["specialization_de"] = wert

## Dauerhaftes Wissen aus Intrigen des Hexenmeisters (scripts/kingdom.gd, Rules_Modifiers). Im Dictionary `_intrigen`.
var intrigen: int:
	get: return int(daten.get("_intrigen", 0))
	set(wert): daten["_intrigen"] = wert

## Gralsboni des Reichs auf Glück und Angriff, am Tagesbeginn gesetzt (scripts/kingdom.gd, Rules_Modifiers). Im Dictionary
## `_gral_glueck` und `_gral_angriff`.
var gral_glueck: int:
	get: return int(daten.get("_gral_glueck", 0))
	set(wert): daten["_gral_glueck"] = wert

var gral_angriff: int:
	get: return int(daten.get("_gral_angriff", 0))
	set(wert): daten["_gral_angriff"] = wert

## EnableHeroAI(held, nil) des Kartenskripts (R-520): Der Held zieht nicht von selbst (scripts/partie.gd).
var skript_ki_aus: bool:
	get: return bool(daten.get("skript_ki_aus", false))
	set(wert): daten["skript_ki_aus"] = wert

## MakeHeroReturnToTavernAfterDeath und SetHeroRoleMode des Kartenskripts (R-510, scripts/kartenskript_welt.gd): gemerkt,
## im Port noch ohne Wirkung. Rolle: HERO_ROLE_MODE_REGULAR 0, FREEMAN 1, HERMIT 2 [Daten: advmap-startup.lua].
var skript_zurueck_in_taverne: bool:
	get: return bool(daten.get("skript_zurueck_in_taverne", false))
	set(wert): daten["skript_zurueck_in_taverne"] = wert

var skript_rolle: int:
	get: return int(daten.get("skript_rolle", 0))
	set(wert): daten["skript_rolle"] = wert

## I-765: Rolle und Partner der Karten-KI von gestern (R141) -- „kommandant“, „sammler“, „versorger“ oder "" (Freelancer);
## der Partner ist der Name des Kommandanten bzw. seines Helfers. Die Rollenvergabe liest sie als Trägheit.
var ki_rolle: String:
	get: return str(daten.get("_ki_rolle", ""))
	set(wert): daten["_ki_rolle"] = wert

var ki_partner: String:
	get: return str(daten.get("_ki_partner", ""))
	set(wert): daten["_ki_partner"] = wert

## Platz der Kartenfigur aus dem letzten Sichern (A-030, Partie.sichern; im Dictionary `_figur`), {} ohne. Ein Leser:
## Die Kartenszene stellt die Figur nur dorthin, wo ein Eintrag steht -- deshalb legt `figur` nichts an.
## `figur_vergessen()` löscht den Platz (Garnison, Taverne: ein Platz von früher gilt nicht mehr).
var figur: Dictionary:
	get:
		var d = daten.get("_figur")
		return d if d is Dictionary else {}
	set(wert): daten["_figur"] = wert

## Die Erweckten des letzten Kampfes, die der Held trägt, bis der Spieler sie zieht (U-983, R-725; Datensatz und Feldname
## aus rules/handlungen.gd `ERWECKT_FELD` -- test_held_typ hält beide gleich). {} ohne; ein Leser wie `figur`.
const ERWECKT := "erweckt"
var erweckt: Dictionary:
	get:
		var d = daten.get(ERWECKT)
		return d if d is Dictionary else {}
	set(wert): daten[ERWECKT] = wert

## Rassenfertigkeit auf Perfekt (Rules_Rassen.stufe): über die Absolute Fähigkeit (`ultimate`) oder das Amulett der
## Perfekten Beherrschung (`amulett_beherrschung`); beide fehlen gewöhnlich (false).
var ultimate: bool:
	get: return bool(daten.get("ultimate", false))
	set(wert): daten["ultimate"] = wert

var amulett_beherrschung: bool:
	get: return bool(daten.get("amulett_beherrschung", false))
	set(wert): daten["amulett_beherrschung"] = wert

## Kampfzustand am Helden (Rules_Kampf.HELD_FELDER_KAMPF): Schutzengel schon benutzt (einmal je Kampf), Stehvermögen
## für den nächsten Kampf offen (Rules_Skills.perk_erlernt, +10 % TP).
var schutzengel_benutzt: bool:
	get: return bool(daten.get("schutzengel_benutzt", false))
	set(wert): daten["schutzengel_benutzt"] = wert

var stehvermoegen_offen: bool:
	get: return bool(daten.get("stehvermoegen_offen", false))
	set(wert): daten["stehvermoegen_offen"] = wert

## U-928: Der Held ruht (Taste Z, `sleep_wake_hero` [Daten: input_a2.cfg adventure_screen]; ab Patch 1.6 [Recherche 10 §7.5]):
## „Nächster Held“ überspringt ihn, und die Zugende-Frage der Bewegungserinnerung zählt ihn nicht mehr. Fehlt gewöhnlich;
## `false` entfernt den Schlüssel, damit Spielstände und Vergleiche der Helden ohne Schlaf unverändert bleiben.
var schlaeft: bool:
	get: return bool(daten.get("schlaeft", false))
	set(wert):
		if wert: daten["schlaeft"] = true
		else: daten.erase("schlaeft")

## An Bord eines Schiffs (Rules_Boote; im Dictionary `_boot`). `ausschiffen()` löscht den Vermerk.
var an_bord: bool:
	get: return bool(daten.get("_boot", false))
	set(wert): daten["_boot"] = wert

## Das Sanktuarium, in dem der Held sitzt (Objektschlüssel, A-730; im Dictionary `_sanktuarium`), "" ohne.
var sanktuarium: String:
	get: return str(daten.get("_sanktuarium", ""))
	set(wert): daten["_sanktuarium"] = wert

## Vom Kartenskript gebundene Artefakte (GiveArtefact mit Bindung, R-510; im Dictionary `_gebunden`).
var gebunden: Array:
	get: return _array("_gebunden")
	set(wert): daten["_gebunden"] = wert

## Skriptfähigkeiten des Kartenskripts (U-930; im Dictionary `_skript_faehigkeiten`): "1".."4" -> −1 fehlt, 0 gesperrt,
## 1 frei.
var skript_faehigkeiten: Dictionary:
	get: return _dict("_skript_faehigkeiten")
	set(wert): daten["_skript_faehigkeiten"] = wert

## Duellheld (scripts/duell.gd): Kennung der Vorgabe und Titel, "" außerhalb des Duells.
var duell_vorgabe: String:
	get: return str(daten.get("duell_vorgabe", ""))
	set(wert): daten["duell_vorgabe"] = wert

var duell_titel: String:
	get: return str(daten.get("duell_titel", ""))
	set(wert): daten["duell_titel"] = wert

## Name, unter dem Kartenskripte den Helden rufen (R-030) -- "" ohne; `skriptname_oder_name()` fällt auf den Namen zurück.
var skriptname: String:
	get: return str(daten.get("skriptname", ""))
	set(wert): daten["skriptname"] = wert

## Bereits verteilte Erleuchtungs-Attribute (Rules_Skills.init_hero).
var enlightenment_points: int:
	get: return int(daten.get("enlightenment_points", 0))
	set(wert): daten["enlightenment_points"] = wert

## Woche des letzten Stallbesuchs, −1 = nie (Rules_Objects).
var stables_week: int:
	get: return int(daten.get("stables_week", -1))
	set(wert): daten["stables_week"] = wert

# ------------------------------------------------------------------ Sammlungen (legen sich an, siehe Kopf)
## Fertigkeiten: Kennung -> Meisterschaft 1..4 (Rules_Skills).
var skills: Dictionary:
	get: return _dict("skills")
	set(wert): daten["skills"] = wert

## Talente: Kennungen (Rules_Skills).
var perks: Array:
	get: return _array("perks")
	set(wert): daten["perks"] = wert

## Angelegte Artefakte: Platz -> Kennung (Rules_Artifacts; Finger „finger“ und „finger2“).
var artifacts: Dictionary:
	get: return _dict("artifacts")
	set(wert): daten["artifacts"] = wert

## Rucksack: Artefaktkennungen (Rules_Artifacts).
var backpack: Array:
	get: return _array("backpack")
	set(wert): daten["backpack"] = wert

## Zauberbuch: Zauberkennungen (Rules_Magic).
var spells: Array:
	get: return _array("spells")
	set(wert): daten["spells"] = wert

## Kriegsmaschinen: Kennungen ("ballista", "first_aid_tent", "ammo_cart"; Rules_Kriegsmaschinen, S-020).
var kriegsmaschinen: Array:
	get: return _array("kriegsmaschinen")
	set(wert): daten["kriegsmaschinen"] = wert

## Kleine Artefakte der Akademie (Rules_Spezialgebaeude).
var miniartefakte: Array:
	get: return _array("miniartefakte")
	set(wert): daten["miniartefakte"] = wert

## Armee eines Helden, der gerade nicht geführt wird: Liste von Stapeln {key, count} (Rules_Armeestapel). Die Armee des
## geführten Helden steht in Rules_Spieler.armee, nicht hier (D-010).
var army: Array:
	get: return _array("army")
	set(wert): daten["army"] = wert

## Erzfeinde des Waldläufers (Rules_Rassen).
var erzfeinde: Array:
	get: return _array("erzfeinde")
	set(wert): daten["erzfeinde"] = wert

## Besiegte Kreaturen je Basiskreatur (Rules_Spezialgebaeude.getoetet_zaehlen, Gilde der Rächer): Schlüssel -> Anzahl.
var getoetet: Dictionary:
	get: return _dict("getoetet")
	set(wert): daten["getoetet"] = wert

## Gemerkte Taktikaufstellung (K-050): [[x, y], ...] je Stapel.
var aufstellung: Array:
	get: return _array("aufstellung")
	set(wert): daten["aufstellung"] = wert

## Gelernte Runen (Runenschrein, R-470). Ohne Eintrag gelten die der Rasse (Rules_Rassen.runen) -- wer das
## unterscheiden muss, fragt `hat("runen")` oder `runen_lesen()`, nicht diese Eigenschaft (sie legt an).
var runen: Array:
	get: return _array("runen")
	set(wert): daten["runen"] = wert

## Zauber, die der Bannzerstörer der Gegenseite für diesen Kampf gesperrt hat (R-480, Rules_Kampf); nach dem Kampf fort.
var kampf_gesperrt: Array:
	get: return _array("kampf_gesperrt")
	set(wert): daten["kampf_gesperrt"] = wert

## Befristete Boni aus Besuchsobjekten: Wert -> Betrag, und ihre Quellen (Rules_Objects).
var temp: Dictionary:
	get: return _dict("temp")
	set(wert): daten["temp"] = wert

## Besuchte Objekte (Rules_Objects): einmal je Held (`visited`), heute (`visited_day`, Objekt -> Tag) und diese Woche
## (`visited_week`, Objekt -> Woche).
var visited: Dictionary:
	get: return _dict("visited")
	set(wert): daten["visited"] = wert

var visited_day: Dictionary:
	get: return _dict("visited_day")
	set(wert): daten["visited_day"] = wert

var visited_week: Dictionary:
	get: return _dict("visited_week")
	set(wert): daten["visited_week"] = wert

var temp_sources: Dictionary:
	get: return _dict("temp_sources")
	set(wert): daten["temp_sources"] = wert


func _init(d: Dictionary = {}) -> void:
	daten = d


## Sicht auf ein vorhandenes Helden-Dictionary (keine Kopie).
## D-140: Eine Sicht anzulegen kostet rund 8 µs -- jede der Eigenschaften oben hat in GDScript einen eigenen
## Speicherplatz, getypte Sammlungen legen dabei je ein leeres Array oder Dictionary an [Messung 02.10.2026: 200 000 ×
## von() 1 676 ms, eine leere Klasse 168 ms]. Der Kampfkern fragt dieselben zwei Helden hunderttausendfach
## (Rules_Skills.mastery im Schnellkampf rund 900 000-mal). `von()` gibt deshalb für **dasselbe** Dictionary (is_same,
## nicht Inhalt) die zuletzt angelegte Sicht zurück: Sie hat keinen Zustand außer `daten`, Teilen ist gleichwertig. Zwei
## Plätze, weil im Kampf zwei Helden abwechseln. `daten` einer Sicht wird nie umgehängt (sonst zeigte die geteilte Sicht auf
## etwas anderes). Die zwei Plätze gehören dem Hauptfaden; zwischen `faeden_an` und `faeden_aus` (rules/faeden.gd) bekommt jeder
## Faden eigene (T-952, Stolperstein 295).
static var _zuletzt: Array = [null, null]          # [Dictionary, Rules_Held] -- der zuletzt benutzte Platz
static var _davor: Array = [null, null]

static func von(d: Dictionary) -> Rules_Held:
	if _in_faeden: return _von_im_faden(d)
	if is_same(_zuletzt[0], d): return _zuletzt[1]
	if is_same(_davor[0], d):
		var t := _zuletzt
		_zuletzt = _davor
		_davor = t
		return _zuletzt[1]
	_davor = _zuletzt
	_zuletzt = [d, Rules_Held.new(d)]
	return _zuletzt[1]


# ------------------------------------------------------------------ In Arbeitsfäden (nur über rules/faeden.gd)
## Je Faden ein Platz: `_faden_ids` sagt, wem er gehört (0 = frei), `_faden_plaetze` hält [Dictionary, Sicht, Dictionary, Sicht].
## Beide Listen stehen vor dem Start der Fäden in voller Länge. Ein Faden liest fremde Kennungen nur, um sie zu übergehen, und
## fasst allein seinen Platz an; nur das Belegen geht durch die Sperre.
const FADEN_PLAETZE := 256
static var _in_faeden := false
static var _faden_ids: Array = []
static var _faden_plaetze: Array = []
static var _faden_sperre := Mutex.new()

static func faeden_an() -> void:
	_faden_ids.resize(FADEN_PLAETZE)
	_faden_plaetze.resize(FADEN_PLAETZE)
	for i in FADEN_PLAETZE:
		_faden_ids[i] = 0
		_faden_plaetze[i] = [null, null, null, null]
	_in_faeden = true


static func faeden_aus() -> void:
	_in_faeden = false
	_faden_plaetze.clear()                           # sonst hielten die Plätze Heldenkopien fest
	_faden_ids.clear()


static func _von_im_faden(d: Dictionary) -> Rules_Held:
	var id := OS.get_thread_caller_id()
	var i := id % FADEN_PLAETZE
	var schritte := 0
	while _faden_ids[i] != id:
		if _faden_ids[i] == 0:
			_faden_sperre.lock()
			if _faden_ids[i] == 0: _faden_ids[i] = id
			_faden_sperre.unlock()
			continue                                     # noch einmal nachsehen: gehört er jetzt uns?
		i = (i + 1) % FADEN_PLAETZE
		schritte += 1
		if schritte > FADEN_PLAETZE: return Rules_Held.new(d)      # alle belegt: ohne Platz, nur langsamer
	var p: Array = _faden_plaetze[i]
	if is_same(p[0], d): return p[1]
	if is_same(p[2], d): return p[3]
	p[2] = p[0]
	p[3] = p[1]
	p[0] = d
	p[1] = Rules_Held.new(d)
	return p[1]


## Ein neuer Held der Klasse, Stufe 1 (Rules_Hero.new_hero).
static func neu(heldname: String, cls: String = "Knight") -> Rules_Held:
	return Rules_Held.new(Rules_Hero.new_hero(heldname, cls))


## Steht der Schlüssel im Helden? Für Felder, bei denen „fehlt“ etwas anderes heißt als „leer“ (die Runen).
func hat(schluessel: String) -> bool:
	return daten.has(schluessel)


# ------------------------------------------------------------------ Lesen, ohne anzulegen
## Meisterschaft einer Fertigkeit, 0 ohne (Rules_Skills.mastery).
func meisterschaft(id: String) -> int:
	return int(fertigkeiten_lesen().get(id, 0))


func hat_talent(id: String) -> bool:
	return talente_lesen().has(id)


func kennt_zauber(id: String) -> bool:
	return zauber_lesen().has(id)


func fertigkeiten_lesen() -> Dictionary:
	var d = daten.get("skills")
	return d if d is Dictionary else {}


func talente_lesen() -> Array:
	var a = daten.get("perks")
	return a if a is Array else []


func zauber_lesen() -> Array:
	var a = daten.get("spells")
	return a if a is Array else []


## D-130: die Leser der Oberfläche (Armeeanzeige, Artefaktfenster, Statistik), die bisher `Array(h.get("army", []))`
## schrieben -- sie dürfen den Helden nicht verändern, ein angelegter Schlüssel änderte Spielstand und Vergleiche.
func armee_lesen() -> Array:
	var a = daten.get("army")
	return a if a is Array else []


func artefakte_lesen() -> Dictionary:
	var d = daten.get("artifacts")
	return d if d is Dictionary else {}


func rucksack_lesen() -> Array:
	var a = daten.get("backpack")
	return a if a is Array else []


func miniartefakte_lesen() -> Array:
	var a = daten.get("miniartefakte")
	return a if a is Array else []


func kriegsmaschinen_lesen() -> Array:
	var a = daten.get("kriegsmaschinen")
	return a if a is Array else []


## Die Spezialisierung mit dem Rückfall älterer Helden, genau wie `get("specialization", get(alt, ""))`: Rules_Magic und
## Rules_Kampfschreie fallen auf `spec` zurück (Testhelden, test_magic), Rules_Rassen beim Portalhüter auf `spec_id` (D-140).
func spezialisierung_mit_rueckfall(alt: String = "spec") -> String:
	return str(daten.get("specialization", daten.get(alt, "")))


func erzfeinde_lesen() -> Array:
	var a = daten.get("erzfeinde")
	return a if a is Array else []


## Führt der Held eine Liste gelernter Runen? Ohne gilt die alte Regel der Rasse (Rules_Rassen.runen, R-470).
func runen_gefuehrt() -> bool:
	return daten.get("runen") is Array


func kampf_gesperrt_lesen() -> Array:
	var a = daten.get("kampf_gesperrt")
	return a if a is Array else []


func kampf_gesperrt_vergessen() -> void:
	daten.erase("kampf_gesperrt")


## Die Kennungen der angelegten Artefakte. Ältere Testdaten führen `artifacts` als Liste statt als {Platz: Kennung}
## (Rules_Magic.mana_cost_for); beide Formen werden gelesen, nichts wird angelegt.
func artefakt_kennungen() -> Array:
	var a = daten.get("artifacts")
	if a is Dictionary: return (a as Dictionary).values()
	return a if a is Array else []


## Die Besuchs- und Bonusbücher, gelesen ohne Anlegen (Rules_Objects.besucht, temp, Schnellinfo der Karte).
func visited_lesen() -> Dictionary: return _dict_lesen("visited")
func visited_day_lesen() -> Dictionary: return _dict_lesen("visited_day")
func visited_week_lesen() -> Dictionary: return _dict_lesen("visited_week")
func temp_lesen() -> Dictionary: return _dict_lesen("temp")
func getoetet_lesen() -> Dictionary: return _dict_lesen("getoetet")
func temp_sources_lesen() -> Dictionary: return _dict_lesen("temp_sources")


func _dict_lesen(schluessel: String) -> Dictionary:
	var d = daten.get(schluessel)
	return d if d is Dictionary else {}


func runen_lesen() -> Array:
	var a = daten.get("runen")
	return a if a is Array else []


func aufstellung_lesen() -> Array:
	var a = daten.get("aufstellung")
	return a if a is Array else []


## Der Name mit Rückfall, genau wie `hero.get("name", vorgabe)` (D-130: Anzeigen mit „Held“ oder „?“ ohne Eintrag).
func name_oder(vorgabe: String) -> String:
	return str(daten.get("name", vorgabe))


## Die Klasse mit Rückfall, genau wie `hero.get("class", vorgabe)`: ein vorhandener leerer Eintrag bleibt leer.
func klasse_oder(vorgabe: String) -> String:
	return str(daten.get("class", vorgabe))


func skriptname_oder_name() -> String:
	var s := skriptname
	return s if s != "" else name


func figur_vergessen() -> void:
	daten.erase("_figur")


func ausschiffen() -> void:
	daten.erase("_boot")


func sanktuarium_verlassen() -> void:
	daten.erase("_sanktuarium")


func skript_faehigkeiten_lesen() -> Dictionary: return _dict_lesen("_skript_faehigkeiten")


func erweckt_vergessen() -> void:
	daten.erase(ERWECKT)


## Netzspiel (T-920): die Felder, die mit dem Kampfergebnis reisen -- alle außer den rechnereigenen mit führendem
## Unterstrich (`_figur`, `_intrigen` ...). Flach wie bisher: Sammlungen sind dieselben Objekte.
func felder_ohne_intern() -> Dictionary:
	var aus := {}
	for k in daten:
		if not str(k).begins_with("_"): aus[k] = daten[k]
	return aus


## T-960: die genannten Felder, soweit vorhanden (flach) -- das Nachspiel vergleicht damit Rules_Kampf.HELD_FELDER_KAMPF.
func felder(namen: Array) -> Dictionary:
	var aus := {}
	for k in namen:
		if daten.has(k): aus[k] = daten[k]
	return aus


## Netzspiel (T-920): den Helden auf den Stand `quelle` bringen -- jedes Feld aus `quelle` (Sammlungen als tiefe Kopie);
## mit `fehlende_entfernen` fallen außerdem die Felder ohne Unterstrich, die `quelle` nicht hat.
func uebernehmen(quelle: Dictionary, fehlende_entfernen: bool) -> void:
	if fehlende_entfernen:
		for k in daten.keys():
			if not str(k).begins_with("_") and not quelle.has(k): daten.erase(k)
	for k in quelle:
		var w = quelle[k]
		daten[k] = w.duplicate(true) if (w is Dictionary or w is Array) else w


## Die Armee (`army`) als Stapelsichten.
func stapel() -> Array[Rules_Armeestapel]:
	return Rules_Armeestapel.reihe(army)


## Für den Spielstand: eine tiefe Kopie des Dictionaries (T-080).
func sichern() -> Dictionary:
	return daten.duplicate(true)


## Aus dem Spielstand: eine Sicht auf eine tiefe Kopie -- der Spielstand selbst bleibt unberührt.
static func laden(d: Dictionary) -> Rules_Held:
	return Rules_Held.new(d.duplicate(true))


func _array(schluessel: String) -> Array:
	var a = daten.get(schluessel)
	if a is Array:
		return a
	if a != null:
		push_error("Rules_Held: %s von %s ist kein Array (%s)" % [schluessel, name, type_string(typeof(a))])
		return []
	var neu_a: Array = []
	daten[schluessel] = neu_a
	return neu_a


func _dict(schluessel: String) -> Dictionary:
	var d = daten.get(schluessel)
	if d is Dictionary:
		return d
	if d != null:
		push_error("Rules_Held: %s von %s ist kein Dictionary (%s)" % [schluessel, name, type_string(typeof(d))])
		return {}
	var neu_d: Dictionary = {}
	daten[schluessel] = neu_d
	return neu_d


## A-940: das gesicherte Feld (`felder[pid]` der Partie: [x, y, Etage, Name]), das für diesen Helden gilt. Der Name als vierter
## Eintrag muss passen -- ein in der Taverne angeworbener Neuer erbte vorher das Feld des Gefallenen (Spielprobe I-835). Stände
## ohne Namen (drei Einträge, ältere Spielstände, Netzpakete) und leerer Name gelten wie bisher für jeden. Leer: kein Feld.
static func gesichertes_feld(felder: Dictionary, pid: String, held) -> Array:
	if not felder.has(pid): return []
	var f: Array = felder[pid]
	if f.size() < 3: return []
	if f.size() >= 4 and str(f[3]) != "" and held is Dictionary and str(f[3]) != Rules_Held.von(held).name: return []
	return f
