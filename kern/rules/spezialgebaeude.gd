## Rules_Spezialgebaeude – was die Spezialgebäude der Fraktionen tun (Aufgabe S-180).
##
## S-060 hat die **stillen** Wirkungen verdrahtet (Wachstum, Gold): sie greifen von selbst,
## sobald das Gebäude steht. Diese Datei hält die **bedienten**: Gebäude, die im Original einen
## eigenen Bildschirm haben, weil der Spieler dort etwas auswählt – dazu die beiden Heldendialoge
## auf verwandten Hüllen (Nekromantie nach dem Kampf, Zauber „Kreaturentransfer").
##
## | Fraktion | Gebäude / Anlass | Was es tut | Hülle des Originals |
## |---|---|---|---|
## | Zuflucht | Übungsgelände, Militärakademie | Truppen zur nächsten Stufe ausbilden | `HavenTraining` |
## | Inferno | Opfergrube | Kreaturen gegen Erfahrung opfern | `InfernoSacrifice` |
## | Dungeon | Grube der Rituale | Kreaturen opfern, Wachstum der Stufen 2 und 3 steigt | `DungeonSacrifice` |
## | Karte | Opferaltar | böse Helden opfern Kreaturen, gute Artefakte gegen Erfahrung (A-250) | `SacrificeAltar`; Artefakte im Auswahldialog |
## | Nekropolis | Schrein der Unterwelt | lebende Kreaturen in Untote umwandeln | `NecropolisTransformCreature` |
## | Bastion | Sklavenmarkt | Kreaturen verkaufen | `StrongholdSlaveMarket` |
## | Sylvan | Gilde der Rächer | Erzfeinde wählen | `FavoredEnemy` |
## | Akademie | Arkane Schmiede | Mini-Artefakte schmieden, anlegen, auflösen | `AcademyCreatureArtifacts`, `EquipMiniArtifact` |
## | Held | Nekromantie nach dem Kampf | Erweckte in die Armee aufnehmen | `RiseDeadCreature` |
## | Held | Zauber „Kreaturentransfer" | Kreaturen aus der Stadt holen | `SummonCreature` |
##
## Die Zahlen stehen als Konstante mit Quelle hier oder kommen aus `data/rassen.json`
## (`scripts/h5_rassen.py`); die Herleitung steht in `docs/mechanik/40_wirtschaft_stadt_ki.md` §3.
##
## Wie überall im Regelkern (INV-2): keine Knoten, keine Bildschirme. Der Bildschirm
## (`scripts/town_spezial.gd`) fragt hier, was möglich ist, und meldet zurück, was gewählt wurde.
## Jede Handlung gibt es zweimal: `*_pruefen` liefert den Grund, warum sie nicht geht ("" = sie
## geht); die Handlung selbst ändert Armee, Rohstoffe und Stadt nur, wenn die Prüfung leer ist.
## Armeen sind wie überall Arrays aus `{key, count}` (Rules_Town).
class_name Rules_Spezialgebaeude
extends RefCounted

const Kreaturkennung := preload("res://rules/kreaturkennung.gd")

## Die elf Hüllen, die diese Datei bedient (`ui_data/screens_json/`).
const BILDSCHIRME := ["HavenTraining", "InfernoSacrifice", "DungeonSacrifice", "SacrificeAltar",
	"NecropolisTransformCreature", "StrongholdSlaveMarket", "FavoredEnemy",
	"AcademyCreatureArtifacts", "EquipMiniArtifact", "RiseDeadCreature", "SummonCreature"]

## Gebäude-IDs aus `towns.json`, die einen eigenen Bildschirm haben. Die Militärakademie heißt in
## den Spieldaten `Monument_to_Fallen_Heroes` (`TB_SPECIAL_2` der Zuflucht) **[Daten]**.
const AUSBILDUNG := ["Training_Grounds", "Monument_to_Fallen_Heroes"]
const OPFERGRUBE := "Sacrificial_Pit"
const RITUALGRUBE := "RitualPit"
const UMWANDLUNG := "unholytemple"
const SKLAVENMARKT := "SlaveMarket"
const RAECHERGILDE := ["AvengersGuild", "AvengersBrotherhood"]
const ARKANE_SCHMIEDE := "ArcaneForge"

## Gebäude → Hülle des Originals.
const HUELLE := {
	"Training_Grounds": "HavenTraining", "Monument_to_Fallen_Heroes": "HavenTraining",
	"Sacrificial_Pit": "InfernoSacrifice", "RitualPit": "DungeonSacrifice",
	"unholytemple": "NecropolisTransformCreature", "SlaveMarket": "StrongholdSlaveMarket",
	"AvengersGuild": "FavoredEnemy", "AvengersBrotherhood": "FavoredEnemy",
	"ArcaneForge": "AcademyCreatureArtifacts",
}

## Deutscher Name für die Kopfzeile (Gebäudenamen der Spieldaten).
const NAME_DE := {
	"Training_Grounds": "Übungsgelände", "Monument_to_Fallen_Heroes": "Militärakademie",
	"Sacrificial_Pit": "Opfergrube", "RitualPit": "Grube der Rituale",
	"unholytemple": "Schrein der Unterwelt", "SlaveMarket": "Sklavenmarkt",
	"AvengersGuild": "Gilde der Rächer", "AvengersBrotherhood": "Bruderschaft der Rächer",
	"ArcaneForge": "Arkane Schmiede",
}

const ARMEE_PLAETZE := 7

const JsonDatei := preload("res://rules/json_datei.gd")   # T-952: der eine Leser, schreibgeschützt
static var _daten: Dictionary = {}


## Die Zahlen aus `data/rassen.json` (Ausbildung, Umwandlungstabelle).
static func daten() -> Dictionary:
	if _daten.is_empty():
		_daten = JsonDatei.woerterbuch("res://data/rassen.json")
		if _daten.is_empty(): _daten = {"_fehlt": true}
	return _daten


## Hat dieses Gebäude einen eigenen Bildschirm?
static func bedient(gebaeude_id: String) -> bool:
	return HUELLE.has(gebaeude_id)


## Die bedienten Spezialgebäude dieser Stadt, je Hülle einmal (Übungsgelände und Militärakademie
## teilen sich eine): das zuletzt gebaute zählt, weil es die höhere Stufe ist.
static func in_stadt(gebaut: Array) -> Array:
	var je_huelle := {}
	var reihe: Array = []
	for g in gebaut:
		var id := str(g)
		if not HUELLE.has(id): continue
		var h := str(HUELLE[id])
		if not je_huelle.has(h): reihe.append(h)
		je_huelle[h] = id
	var aus: Array = []
	for h in reihe: aus.append(je_huelle[h])
	return aus


static func huelle(gebaeude_id: String) -> String:
	return str(HUELLE.get(gebaeude_id, ""))


static func name_de(gebaeude_id: String) -> String:
	return str(NAME_DE.get(gebaeude_id, gebaeude_id))


## Welche Rassenfertigkeit ein Gebäude verlangt **[Daten-Text: „Nur Ritter können dieses Gebäude
## nutzbar machen", „kann nur von Zauberern genutzt werden", „nur Waldläufer";
## TownScreen/skill-not-present.txt]**. Die übrigen Spezialgebäude nutzt jeder Held (S-150).
const FERTIGKEIT := {
	"Training_Grounds": "HERO_SKILL_TRAINING", "Monument_to_Fallen_Heroes": "HERO_SKILL_TRAINING",
	"AvengersGuild": "HERO_SKILL_AVENGER", "AvengersBrotherhood": "HERO_SKILL_AVENGER",
	"ArcaneForge": "HERO_SKILL_ARTIFICIER",
}


## Die Fertigkeit, die dem Helden für dieses Gebäude fehlt ("" = er darf es nutzen).
static func fertigkeit_fehlt(held, gebaeude_id: String) -> String:
	var f := str(FERTIGKEIT.get(gebaeude_id, ""))
	if f == "": return ""
	if held != null and Rules_Rassen.fertigkeit(held) == f and Rules_Rassen.stufe(held) >= 1: return ""
	return f


## Das bediente Spezialgebäude einer Fraktion (erste Stufe) aus ihrer Gebäudeliste in towns.json;
## "" = keines (Bergfestung). Dasselbe Gebäude nennt die Mitte des Gebäuderads (S-150).
static func der_fraktion(gebaeude: Array) -> String:
	for id in HUELLE:
		for b in gebaeude:
			if b is Dictionary and str(b.get("id", "")) == str(id): return str(id)
	return ""


# ============================================================ Gemeinsam: Armee
## Kreaturen in der ganzen Armee.
static func armee_summe(army: Array) -> int:
	var n := 0
	for s in army: n += Rules_Armeestapel.von(s).count
	return n


## Darf `n` Kreaturen aus Stapel `index` hergeben? Die letzte Kreatur der Armee bleibt – ein Held
## ohne Truppen kann nicht ziehen **[Daten-Text: Sklavenmarkt „Verkauf nicht möglich (letzte Kreatur)"]**.
static func abgabe_pruefen(army: Array, index: int, n: int) -> String:
	if index < 0 or index >= army.size(): return "Kein Stapel gewählt"
	if n <= 0: return "Anzahl muss größer als 0 sein"
	var da := Rules_Armeestapel.von(army[index]).count
	if n > da: return "Im Stapel sind nur %d" % da
	if armee_summe(army) - n < 1: return "Nicht möglich (letzte Kreatur der Armee)"
	return ""


## Wie viele Kreaturen aus Stapel `index` höchstens hergegeben werden können (die letzte bleibt).
static func abgabe_hoechstens(army: Array, index: int) -> int:
	if index < 0 or index >= army.size(): return 0
	return clampi(armee_summe(army) - 1, 0, Rules_Armeestapel.von(army[index]).count)


## Opfergrube, Grube der Rituale: das Original gibt nur **ganze Stapel** her, und der letzte Stapel der
## Armee bleibt — der Knopf unter ihm tut nichts **[Fan-Messung: eigene Probe am Original, S-440, 22.09.2026]**.
## Liefert die Größe des Stapels oder 0.
static func ganzer_stapel(army: Array, index: int) -> int:
	if index < 0 or index >= army.size() or army.size() < 2: return 0
	return Rules_Armeestapel.von(army[index]).count


## `n` Kreaturen aus Stapel `index` nehmen; ein leerer Stapel verschwindet.
static func _abziehen(army: Array, index: int, n: int) -> void:
	var s := Rules_Armeestapel.von(army[index])
	s.count -= n
	if s.count <= 0: army.remove_at(index)


## `n` Kreaturen von Stapel `index` in die Art `ziel` verwandeln (Ausbildung, Umwandlung): ein ganzer
## Stapel wird an Ort und Stelle ersetzt, ein Teil kommt zu einem Stapel derselben Art oder auf einen
## freien Platz. `anzahl_neu` darf von `n` abweichen (Umwandlung nach Trefferpunkten).
static func _umsetzen(army: Array, index: int, n: int, ziel: String, anzahl_neu: int) -> void:
	var ganz := n >= Rules_Armeestapel.von(army[index]).count
	var ort := -1
	for i in army.size():
		if i != index and Rules_Armeestapel.von(army[i]).key == ziel: ort = i
	if ganz:
		# Der Stapel bleibt an seinem Platz, auch wenn es die Art schon gibt: 5 ausgebildete Bauern
		# standen im Original als zweiter Bogenschützen-Stapel neben den vorhandenen
		# **[Fan-Messung: eigene Probe, S-440]**.
		army[index] = Rules_Armeestapel.neu(ziel, anzahl_neu).daten
		return
	_abziehen(army, index, n)
	for s in Rules_Armeestapel.reihe(army):
		if s.key == ziel:
			s.count += anzahl_neu
			return
	army.append(Rules_Armeestapel.neu(ziel, anzahl_neu).daten)


## Passt das Ergebnis in die Armee? Ein ganzer Stapel ersetzt sich selbst, ein Teil braucht einen
## Stapel derselben Art oder einen freien Platz.
static func _platz_fuer(army: Array, index: int, n: int, ziel: String) -> bool:
	if n >= Rules_Armeestapel.von(army[index]).count: return true
	for s in army:
		if Rules_Armeestapel.von(s).key == ziel: return true
	return army.size() < ARMEE_PLAETZE


static func _gold(creatures: Dictionary, key: String) -> int:
	var c: Dictionary = creatures.get(key, {}).get("Cost", {})
	return int(c.get("Gold", c.get("gold", 0)))


static func _tp(creatures: Dictionary, key: String) -> int:
	return int(creatures.get(key, {}).get("Health", 0))


# ============================================================ Zuflucht: Ausbildung
## Ausbildungspfad: Zuflucht-Einheit → **Grundform** der nächsten Ausbildungsstufe: Bauer → Bogenschütze →
## Fußsoldat → Priester → Kavalier; der Greif (Stufe 4) wird übersprungen **[Daten-Text: Übungsgelände;
## Fan-Messung: eigene Probe S-440 — Fußsoldat → Priester, 2 Stück 3600 Gold]**. Aufgewertete Einheiten
## (auch die Alternativen des Addons) bilden sich wie ihre Grundform aus: 5 Milizen kosteten 750 Gold wie
## 5 Bauern und wurden Bogenschützen **[Fan-Messung: eigene Probe S-440]**.
const AUSBILDUNG_PFAD := {
	"Haven/Peasant": "Haven/Archer", "Haven/Militiaman": "Haven/Archer", "Haven/Renegates/Landlord": "Haven/Archer",
	"Haven/Archer": "Haven/Footman", "Haven/Marksman": "Haven/Footman", "Haven/Renegates/Longbowman": "Haven/Footman",
	"Haven/Footman": "Haven/Priest", "Haven/Swordsman": "Haven/Priest", "Haven/Renegates/Vindicator": "Haven/Priest",
	"Haven/Priest": "Haven/Cavalier", "Haven/Cleric": "Haven/Cavalier", "Haven/Renegates/Zealot": "Haven/Cavalier",
}


## Wie viele Kreaturen diese Woche noch ausgebildet werden können: 7 mit dem Übungsgelände,
## 20 mit der Militärakademie **[Daten: TrainingPointsPerWeek(_Upgraded); Exe: Konst::f_00ac5040 0x00ac5040; bestätigt: Emulation
## (r28_ritterblock, 4 Fälle unter der Bedingung FUN_00846bf0(Stadt+0x124)+0xfc == 3, ungedeutet, im Port nicht abgebildet; R-998)]**,
## abzüglich der schon ausgebildeten.
static func ausbildung_grenze(gebaut: Array, diese_woche: int = 0) -> int:
	var t = daten().get("training", {})
	if not (t is Dictionary): return 0
	var grenze := 0
	if gebaut.has("Training_Grounds"): grenze = int((t as Dictionary).get("TrainingPointsPerWeek", 7))
	if gebaut.has("Monument_to_Fallen_Heroes"): grenze = int((t as Dictionary).get("TrainingPointsPerWeek_Upgraded", 20))
	return maxi(0, grenze - maxi(0, diese_woche))


## Ziel der Ausbildung ("" = diese Kreatur bildet sich nicht aus).
static func ausbildung_ziel(key: String) -> String:
	return str(AUSBILDUNG_PFAD.get(key, ""))


## Kosten je Kreatur: `3 × Goldpreis des Ziels` — **nicht** der Differenz: Bauer (15) → Bogenschütze (50)
## kostete 150 statt 105, Miliz (25) ebenfalls 150, Bogenschütze → Fußsoldat (85) 255, Fußsoldat → Priester
## (600) 1800 **[Daten: BaseCostMultiplier 3; Fan-Messung: eigene Probe S-440, Held ohne Rabatt]**. `von_gold`
## bleibt als Parameter, geht aber nicht ein. Rabatte additiv in Prozent, höchstens 90 % **[Annahme]**; ein
## rabattierter Preis wird abgerundet **[Annahme]**.
static func ausbildung_kosten(_von_gold: int, nach_gold: int, rabatt_pct: int = 0) -> int:
	var t = daten().get("training", {})
	var mult := float((t as Dictionary).get("BaseCostMultiplier", 3)) if t is Dictionary else 3.0
	var grund := mult * float(maxi(0, nach_gold))
	var preis := grund * (1.0 - clampf(float(rabatt_pct) / 100.0, 0.0, 0.9))
	return maxi(0, int(floor(preis + 0.0001)))


## Rabatt in Prozent aus der Rassenfertigkeit des Helden und seinen Fähigkeiten
## **[Daten: SkillTraining_CostDiscountPerLevel 15, ExpertTrainer_CostDiscount 35]**.
static func ausbildung_rabatt(stufe_gegenschlag: int, erfahrener_ausbilder: bool) -> int:
	var t = daten().get("training", {})
	var je := int((t as Dictionary).get("SkillTraining_CostDiscountPerLevel", 15)) if t is Dictionary else 15
	var extra := int((t as Dictionary).get("ExpertTrainer_CostDiscount", 35)) if t is Dictionary else 35
	# Erst ab Geübt: 0/0/15/30/45 % [Daten-Text].
	var r := je * maxi(0, stufe_gegenschlag - 1)
	if erfahrener_ausbilder: r += extra
	return mini(r, 90)


## Rabatt des Helden selbst: Stufe seiner Rassenfertigkeit und die Fähigkeit „Erfahrener Ausbilder".
static func ausbildung_rabatt_held(held) -> int:
	if held == null: return 0
	var stufe := Rules_Held.von(held).meisterschaft("HERO_SKILL_TRAINING")
	return ausbildung_rabatt(stufe, Rules_Skills.has_perk(held, "HERO_SKILL_EXPERT_TRAINER"))


## Goldpreis für `n` Kreaturen dieser Art (0, wenn sie sich nicht ausbildet).
static func ausbildung_preis(creatures: Dictionary, key: String, n: int, held) -> int:
	var ziel := ausbildung_ziel(key)
	if ziel == "": return 0
	var je := ausbildung_kosten(_gold(creatures, key), _gold(creatures, ziel), ausbildung_rabatt_held(held))
	return je * maxi(0, n)


## Wie viele aus Stapel `index` sich jetzt ausbilden ließen: das Original bildet nur **ganze Stapel** aus —
## ein Stapel über dem Wochenrest geht gar nicht („die Anzahl der auszubildenden Kreaturen überschreitet
## die erlaubte Höchstanzahl") **[Fan-Messung: eigene Probe S-440]**. Liefert die Stapelgröße oder 0.
static func ausbildung_hoechstens(town, army: Array, index: int, resources: Dictionary, held,
		creatures: Dictionary) -> int:
	if index < 0 or index >= army.size(): return 0
	var n := Rules_Armeestapel.von(army[index]).count
	if ausbildung_pruefen(town, army, index, n, resources, held, creatures) != "": return 0
	return n


## Steht die Behausung der Zielkreatur? Ohne sie ist die Ausbildung gesperrt („das erforderliche Bauwerk
## wurde nicht errichtet"); mit gebauter Priester-Behausung ging Fußsoldat → Priester **[Fan-Messung:
## eigene Probe S-440]**.
static func _ziel_behausung(town, ziel: String, creatures: Dictionary) -> bool:
	if town == null: return false
	var stufe := int(creatures.get(ziel, {}).get("CreatureTier", 0))
	return stufe > 0 and not town.dwelling(stufe).is_empty()


## Grund, warum `n` Kreaturen aus Stapel `index` nicht ausgebildet werden können ("" = es geht).
## Die Texte folgen den Hinweisen der Hülle **[Daten-Text: UI/HavenTraining/TT*]**.
static func ausbildung_pruefen(town, army: Array, index: int, n: int, resources: Dictionary, held,
		creatures: Dictionary) -> String:
	if held == null: return "Kein Held in der Stadt"
	if Rules_Rassen.fertigkeit(held) != "HERO_SKILL_TRAINING" or Rules_Rassen.stufe(held) < 1:
		return "Nur Ritter mit der Fertigkeit Ausbildung können dieses Gebäude nutzen"
	if index < 0 or index >= army.size(): return "Kein Stapel gewählt"
	var key := Rules_Armeestapel.von(army[index]).key
	if ausbildung_ziel(key) == "":
		return "[Text]"
	if n <= 0: return "Anzahl muss größer als 0 sein"
	if n != Rules_Armeestapel.von(army[index]).count: return "Nur ganze Stapel werden ausgebildet"
	var rest := ausbildung_grenze(town.built, int(town.ausgebildet_woche))
	if rest <= 0: return "Diese Woche kann niemand mehr ausgebildet werden"
	if n > rest: return "[Text]"
	if not _ziel_behausung(town, ausbildung_ziel(key), creatures):
		return "[Text]"
	if int(resources.get("gold", 0)) < ausbildung_preis(creatures, key, n, held):
		return "Nicht genug Gold"
	return ""


## Ausbilden: Gold zahlen, Wochenzähler der Stadt erhöhen, Kreaturen ersetzen.
static func ausbilden(town, army: Array, index: int, n: int, resources: Dictionary, held,
		creatures: Dictionary) -> bool:
	if ausbildung_pruefen(town, army, index, n, resources, held, creatures) != "": return false
	var key := Rules_Armeestapel.von(army[index]).key
	resources["gold"] = int(resources.get("gold", 0)) - ausbildung_preis(creatures, key, n, held)
	town.ausgebildet_woche = int(town.ausgebildet_woche) + n
	_umsetzen(army, index, n, ausbildung_ziel(key), n)
	return true


# ============================================================ Inferno, Karte: Opfern gegen Erfahrung
## Opfergrube und Opferaltar: Erfahrung je Kreatur = 3 × Trefferpunkte, je Artefakt
## = 0,5 × Goldwert **[Daten: SacrificialAltar_CreatureHitsToExpCoef, _ArtifactCostOfGoldToExpCoef]**.
## Die **Opfergrube** der Inferno-Stadt schreibt davon nur ein Drittel gut, also 1 × Trefferpunkte: das
## Fenster versprach für 11 gehörnte Dämonen (13 TP) 429 Erfahrung, der Held hatte danach 143
## **[Fan-Messung: eigene Probe S-440, 22.09.2026; bestätigt die Fan-Recherche 30_stadt_held_recherche §12]**.
## Der Port schreibt gut, was das Original gutschreibt, und zeigt dieselbe Zahl an. Der Opferaltar der
## Karte schreibt wirklich 3 × Trefferpunkte gut: 10 Zombies (17 TP) → 510, ganze Stapel, keine Rückfrage
## **[Fan-Messung: eigene Probe S-450, 25.09.2026, Duell der Titanen]**.
const OPFER_XP_JE_TP := 3.0
const OPFERGRUBE_XP_JE_TP := 1.0
const OPFER_XP_JE_GOLD := 0.5


static func opfer_xp(anzahl: int, tp_je: int) -> int:
	return int(round(OPFER_XP_JE_TP * float(maxi(0, anzahl)) * float(maxi(0, tp_je))))


## Erfahrung, die die Opfergrube tatsächlich gutschreibt (siehe oben).
static func opfergrube_xp(anzahl: int, tp_je: int) -> int:
	return int(round(OPFERGRUBE_XP_JE_TP * float(maxi(0, anzahl)) * float(maxi(0, tp_je))))


static func opfer_xp_artefakt(goldwert: int) -> int:
	return int(round(OPFER_XP_JE_GOLD * float(maxi(0, goldwert))))


## Opfern: nimmt die Kreaturen aus der Armee und liefert die Erfahrung (-1 = nicht möglich). Die
## Erfahrung schreibt der Aufrufer dem Helden gut (GameData.add_hero_xp), weil dort die Stufenaufstiege
## eingereiht werden.
static func opfern(army: Array, index: int, n: int, creatures: Dictionary) -> int:
	if abgabe_pruefen(army, index, n) != "": return -1
	var xp := opfer_xp(n, _tp(creatures, Rules_Armeestapel.von(army[index]).key))
	_abziehen(army, index, n)
	return xp


## Opfergrube der Inferno-Stadt: ganzer Stapel, der letzte bleibt, 1 × Trefferpunkte (-1 = nicht möglich).
static func opfergrube_opfern(army: Array, index: int, creatures: Dictionary) -> int:
	var n := ganzer_stapel(army, index)
	if n <= 0: return -1
	var xp := opfergrube_xp(n, _tp(creatures, Rules_Armeestapel.von(army[index]).key))
	_abziehen(army, index, n)
	return xp


# ============================================================ Dungeon: Grube der Rituale
## Gesteigert wird das Wachstum der Blutjungfern (Stufe 2) und Minotauren (Stufe 3)
## **[Daten-Text: Grube der Rituale]**.
const RITUAL_STUFEN := [2, 3]
## Das Original führt **zwei getrennte Zähler** („Blutjungfer Vermehrung +x", „Minotaurus Vermehrung +y") und
## nennt die Steigerung „scheinbar willkürlich" **[Daten-Text: Grube der Rituale]**. Gemessen (geopferte TP
## gesamt → Blutjungfer/Minotaurus): 78 → 0/0, 165 → 0/0, 465 → 1/0, 765 → 2/0, 1069 → 2/0, 1370 → 3/1,
## 1451 → 3/1 **[Fan-Messung: eigene Probe S-440, 22.09.2026]**. Der Port vergibt je volle 300 TP einen Punkt
## und lost ihn einer der beiden Kreaturen zu **[Annahme: trifft 6 der 7 Messpunkte; die genaue Zufallsregel
## steht nicht in den Daten]**. Die Wirkung ist dauerhaft und häuft sich an.
const RITUAL_TP_JE_STUFE := 300


## Punkte insgesamt aus den bisher geopferten Trefferpunkten.
static func ritual_bonus(tp: int) -> int:
	return maxi(0, tp) / RITUAL_TP_JE_STUFE


## Trefferpunkte bis zum nächsten Punkt.
static func ritual_bis_naechste(tp: int) -> int:
	return RITUAL_TP_JE_STUFE - maxi(0, tp) % RITUAL_TP_JE_STUFE


## Zusätzliches Wochenwachstum einer der beiden Stufen (2 = Blutjungfern, 3 = Minotauren).
static func ritual_bonus_stufe(town, stufe: int) -> int:
	if town == null: return 0
	return int(Dictionary(town.ritual_punkte).get(str(stufe), 0))


## Opfern in der Grube: ganzer Stapel, der letzte bleibt; Trefferpunkte der Stadt gutschreiben und jeden neuen
## Punkt zufällig einer Stufe zuteilen. Liefert die Zahl der neuen Punkte (-1 = nicht möglich).
static func ritual_opfern(town, army: Array, index: int, creatures: Dictionary, rng: RandomNumberGenerator) -> int:
	var n := ganzer_stapel(army, index)
	if n <= 0: return -1
	var vorher := ritual_bonus(int(town.ritual_tp))
	town.ritual_tp = int(town.ritual_tp) + n * _tp(creatures, Rules_Armeestapel.von(army[index]).key)
	_abziehen(army, index, n)
	var neu := ritual_bonus(int(town.ritual_tp)) - vorher
	for k in neu:
		var stufe: int = RITUAL_STUFEN[rng.randi_range(0, RITUAL_STUFEN.size() - 1)]
		town.ritual_punkte[str(stufe)] = int(Dictionary(town.ritual_punkte).get(str(stufe), 0)) + 1
	return neu


# ============================================================ Nekropolis: Umwandlung
## In welchen Untoten sich eine Kreatur verwandelt – dieselbe `TransformTable` wie die Nekromantie
## **[Daten]**, als Kennung (`CREATURE_SKELETON`).
static func umwandlung_ziel(creature_id: String, key: String = "") -> String:
	return Rules_Rassen.untotentyp(creature_id, key)


## Dasselbe als Kreaturenschlüssel des Ports ("Necropolis/Skeleton"), "" wenn es keinen gibt.
## Untote wandeln sich nicht.
static func umwandlung_schluessel(key: String, creatures: Dictionary) -> String:
	if Array(creatures.get(key, {}).get("Abilities", [])).has("ABILITY_UNDEAD"): return ""
	var id := umwandlung_ziel(Kreaturkennung.kennung(key), key)
	return Kreaturkennung.schluessel(id) if id != "" else ""


## Wie viele Untote aus `anzahl` Kreaturen werden: **gleich viele** — 30 Bauern (3 TP) wurden 30 Skelette
## (4 TP), das Gold blieb unverändert, die Umwandlung ist kostenlos **[Fan-Messung: eigene Probe S-440,
## 22.09.2026]**. Die Trefferpunkte bleiben als Parameter, gehen aber nicht ein.
static func umwandlung_anzahl(anzahl: int, _tp_je: int = 0, _tp_untot: int = 0) -> int:
	return maxi(0, anzahl)


## Grund, warum nicht umgewandelt werden kann **[Daten-Text: DenyReasonImpossible, DenyReasonNoDwelling]**.
static func umwandlung_pruefen(town, army: Array, index: int, n: int, creatures: Dictionary) -> String:
	if index < 0 or index >= army.size(): return "Kein Stapel gewählt"
	var key := Rules_Armeestapel.von(army[index]).key
	var ziel := umwandlung_schluessel(key, creatures)
	if ziel == "": return "Diese Kreatur kann nicht in eine untote umgewandelt werden"
	if n <= 0: return "Anzahl muss größer als 0 sein"
	if n > Rules_Armeestapel.von(army[index]).count: return "Im Stapel sind nur %d" % Rules_Armeestapel.von(army[index]).count
	var stufe := int(creatures.get(ziel, {}).get("CreatureTier", 0))
	if town == null or town.dwelling(stufe).is_empty():
		return "In der Stadt gibt es das entsprechende Gebäude nicht"
	if umwandlung_anzahl(n, _tp(creatures, key), _tp(creatures, ziel)) <= 0:
		return "Zu wenige Kreaturen für einen einzigen Untoten"
	if not _platz_fuer(army, index, n, ziel): return "Armee voll (7 Plätze)"
	return ""


## Umwandeln. Liefert die Zahl der entstandenen Untoten (0 = nicht möglich).
static func umwandeln(town, army: Array, index: int, n: int, creatures: Dictionary) -> int:
	if umwandlung_pruefen(town, army, index, n, creatures) != "": return 0
	var key := Rules_Armeestapel.von(army[index]).key
	var ziel := umwandlung_schluessel(key, creatures)
	var neu := umwandlung_anzahl(n, _tp(creatures, key), _tp(creatures, ziel))
	_umsetzen(army, index, n, ziel, neu)
	return neu


# ============================================================ Bastion: Sklavenmarkt
## Verkaufspreis = Goldpreis × (95 % + 5 % je eigenem Marktplatz); die Rohstoffe des Kaufpreises
## gibt es nicht zurück **[Daten: SlaveMarketConsts BasePercents 95, BonusPercentsPerMarketplace 5,
## AffectResources false]**. Gemessen: 5 Orks (80 Gold) ohne Markt +380, 6 mit einem Markt +480, mit zwei Märkten
## 3 Goblins +31 (31,5), 1 Goblin +10 (10,5), 1 Zentaur +52 (52,5) -- je Verkauf abgerundet; ganze Stapel, der letzte
## gesperrt, kein Preis vorab **[Fan-Messung: eigene Probe S-450, 25.09.2026]**.
const SKLAVEN_GRUNDPROZENT := 95
const SKLAVEN_JE_MARKTPLATZ := 5


static func sklaven_preis(gold_preis: int, anzahl: int, marktplaetze: int = 0) -> int:
	var pct := SKLAVEN_GRUNDPROZENT + SKLAVEN_JE_MARKTPLATZ * maxi(0, marktplaetze)
	return int(floor(float(maxi(0, gold_preis)) * float(maxi(0, anzahl)) * float(pct) / 100.0))


## Lohnt sich der Verkauf? Erst ab zwei Marktplätzen bringt er mehr als der Kaufpreis
## **[Daten-Text: „Ihr könnt Gewinn machen, wenn Ihr mehr als einen Marktplatz besitzt"]**.
static func sklaven_gewinn(marktplaetze: int) -> bool:
	return SKLAVEN_GRUNDPROZENT + SKLAVEN_JE_MARKTPLATZ * marktplaetze > 100


## Verkaufen: Kreaturen weg, Gold dazu. Liefert den Erlös (-1 = nicht möglich).
static func verkaufen(army: Array, index: int, n: int, resources: Dictionary, creatures: Dictionary,
		marktplaetze: int) -> int:
	if abgabe_pruefen(army, index, n) != "": return -1
	var erloes := sklaven_preis(_gold(creatures, Rules_Armeestapel.von(army[index]).key), n, marktplaetze)
	_abziehen(army, index, n)
	resources["gold"] = int(resources.get("gold", 0)) + erloes
	return erloes


# ============================================================ Sylvan: Gilde der Rächer
## Wie viele Erzfeinde der Held führen darf (Rassenfertigkeit Rächer, K-060).
static func erzfeind_plaetze(held) -> int:
	return Rules_Rassen.RAECHER_ERZFEINDE[clampi(Rules_Rassen.stufe(held), 0, 4)]


## Darf diese Kreatur zum Erzfeind gewählt werden? Voraussetzung im Original: zwei volle
## Wochenpopulationen davon besiegt **[Daten-Text: FavoredEnemy/Desc; Fan-Messung: eigene Probe S-450, 25.09.2026 --
## 21 Bauern (Wachstum 22) nein, 44 ja, 20 Bogenschützen (Wachstum 12) nein]**.
static func erzfeind_waehlbar(held, key: String, getoetet: int, wochenwachstum: int) -> bool:
	if Rules_Rassen.fertigkeit(held) != "HERO_SKILL_AVENGER": return false
	if Rules_Rassen.erzfeinde(held).has(key): return false
	if Rules_Rassen.erzfeinde(held).size() >= erzfeind_plaetze(held): return false
	if wochenwachstum <= 0: return true          # ohne Zahl keine Sperre [Annahme]
	return getoetet >= 2 * wochenwachstum


## Erzfeind eintragen. Liefert die neue Liste.
static func erzfeind_setzen(held, key: String) -> Array:
	var liste: Array = Rules_Held.von(held).erzfeinde        # legt die Liste an
	if not liste.has(key): liste.append(key)
	return liste


## Erzfeind wieder streichen (die Pfeile der Hülle wechseln die Wahl). Liefert die neue Liste.
static func erzfeind_entfernen(held, key: String) -> Array:
	var liste: Array = Rules_Held.von(held).erzfeinde
	liste.erase(key)
	return liste


## Basiskreatur einer Art: Aufwertungen zählen für ihre Basis (der Erzfeind gilt für beide
## Aufwertungen, Rules_Rassen.ist_erzfeind).
static func basis_schluessel(key: String, creatures: Dictionary) -> String:
	var c: Dictionary = creatures.get(key, {})
	if not bool(c.get("Upgrade", false)): return key
	var b := Kreaturkennung.schluessel(str(c.get("BaseCreature", "")))
	return b if b != "" else key


## Besiegte Kreaturen des Helden mitzählen (`verluste` = Array aus {key, count} der Gegenseite).
static func getoetet_zaehlen(held, verluste: Array, creatures: Dictionary) -> void:
	if held == null: return
	var t: Dictionary = Rules_Held.von(held).getoetet       # legt das Buch an
	for v in verluste:
		if not (v is Dictionary): continue
		# Verluste kommen als {key, count} oder aus dem Kampfkern als {key, anzahl} -- `anzahl` ist kein Stapelfeld
		var n := Rules_Armeestapel.von(v).anzahl_oder(int(v.get("anzahl", 0)))
		if n <= 0: continue
		var b := basis_schluessel(Rules_Armeestapel.von(v).key, creatures)
		t[b] = int(t.get(b, 0)) + n


## Wählbare Erzfeinde: Basiskreaturen, von denen der Held zwei Wochenpopulationen besiegt hat.
static func erzfeind_kandidaten(held, creatures: Dictionary) -> Array:
	var aus: Array = []
	var t: Dictionary = Rules_Held.von(held).getoetet_lesen() if held != null else {}
	for key in t:
		var k := str(key)
		if erzfeind_waehlbar(held, k, int(t[key]), int(creatures.get(k, {}).get("WeeklyGrowth", 0))):
			aus.append(k)
	aus.sort()
	return aus


# ============================================================ Akademie: Arkane Schmiede
## Die zehn Wirkungen eines Mini-Artefakts mit ihrem Preis je Stück **[Daten: MicroArtifactEffects.xdb;
## Namen Text/Game/MicroArtifacts]**. Wie stark eine Wirkung im Kampf ist, hängt am Wissen des
## Helden und steht nicht in den Spieldaten – das ist eine eigene Aufgabe.
const MINI_WIRKUNGEN := {
	"MAE_WOUNDING": {"name": "Schaden", "vor": "Schadens-", "bild": "Wounding", "kosten": {"ore": 5, "mercury": 5}},
	"MAE_PIERCING": {"name": "Kraft", "vor": "Kraft-", "bild": "Piercing", "kosten": {"ore": 5, "crystal": 5}},
	"MAE_ARMOR_CRUSHING": {"name": "Zersetzung", "vor": "Zersetzungs-", "bild": "ArmorCrushing", "kosten": {"ore": 5, "sulfur": 5}},
	"MAE_HEALTH": {"name": "Leben", "vor": "Lebens-", "bild": "Health", "kosten": {"wood": 5, "gem": 5}},
	"MAE_DEFENCE": {"name": "Abwehr", "vor": "Abwehr-", "bild": "Defence", "kosten": {"wood": 5, "crystal": 5}},
	"MAE_MAGIC_PROTECTION": {"name": "Magieschutz", "vor": "Magieschutz-", "bild": "MagicProtection", "kosten": {"wood": 5, "gem": 5}},
	"MAE_LUCK": {"name": "Glück", "vor": "Glücks-", "bild": "Luck", "kosten": {"wood": 5, "crystal": 5}},
	"MAE_MORALE": {"name": "Tapferkeit", "vor": "Tapferkeits-", "bild": "Morale", "kosten": {"ore": 5, "sulfur": 5}},
	"MAE_SPEED": {"name": "Wind", "vor": "Wind-", "bild": "Speed", "kosten": {"ore": 5, "mercury": 5}},
	"MAE_HASTE": {"name": "Blitz", "vor": "Blitz-", "bild": "Haste", "kosten": {"mercury": 5, "sulfur": 5}},
}
# ---------------------------------------------- Staerke der Wirkungen im Kampf (K-240)
## Die Staerke steht **nicht** in den Spieldaten: `MicroArtifactEffects.xdb` fuehrt je
## Wirkung nur Name, Von-Name, Beschreibung, Symbol und Kosten, und der Textzweig
## `Text/Game/MicroArtifacts/` (90 Dateien im Archiv) nennt ebenfalls keine Groesse --
## das ist der Negativbefund R73/R74. Die Formeln kommen deshalb aus der Fan-Tabelle
## **[Fan-Messung: AoH Artificer (v2.1), docs/mechanik/20_helden_skills.md § 8]** und
## rechnen mit dem **Wissen** des Helden, gedeckelt bei 60
## **[Fan-Recherche: docs/ui/recherche/30_stadt_held_recherche.md § 12]**.
##
## Welcher Schluessel welche Wirkung hat, ist **nicht** aus den deutschen Namen geraten,
## sondern aus den Beschreibungen des Textarchivs gelesen (`01_extracted/_archives/
## texts.zip`, ohne Auspacken -- Stolperstein § 6.21) **[Daten-Text]**:
##   Schaden "Steigert Schaden der Kreatur" · Kraft "Steigert den Angriff" ·
##   Zersetzung "Senkt die Verteidigung **des Feindes**" · Leben "Steigert die
##   Lebenspunkte" · Abwehr "Steigert die Verteidigung" · Magieschutz "Senkt den
##   erlittenen **Zauber**schaden" · Glueck "Steigert das Glueck" · Tapferkeit "Steigert
##   Moral" · Wind "Groessere Schnelligkeit" · Blitz "Steigert die Initiative".
## Die Zersetzung ist damit **kein** Eigenbonus -- sie senkt den Wert des Ziels.
const MINI_WISSEN_MAX := 60
## Teiler der ganzzahligen Staerken: Wert = `1 + floor(K / Teiler)`.
const MINI_TEILER := {
	"MAE_PIERCING": 4, "MAE_DEFENCE": 4, "MAE_HEALTH": 5,
	"MAE_LUCK": 10, "MAE_MORALE": 10, "MAE_SPEED": 15, "MAE_ARMOR_CRUSHING": 15,
}
## Blitz: Initiative + `min(K, 50)` Prozent.
const MINI_HASTE_MAX := 50
## Magieschutz: sieben Stuetzpunkte, kein Formelausdruck. Gelesen wird der
## **naechstniedrigere** Punkt -- zwischen den Punkten zu interpolieren waere erfunden.
## Deckel 85 %; die Kombination mit natuerlichem Schutz N macht
## `Rules_Magic.combine_protection` (`N + (1 - N) * P`).
const MINI_MAGIESCHUTZ := [[1, 6], [5, 29], [10, 47], [20, 66], [30, 76], [40, 81], [60, 85]]
## Schaden (`MAE_WOUNDING`): **keine Zahl**, endgueltig. Vier Datenorte und der Textzweig
## sind geprueft (R73), das Archiv nachgelesen (R74), und die Fan-Tabelle laesst die Zeile
## leer. Die Wirkung ist deshalb **0** und als Luecke benannt, statt eine Zahl zu erfinden.
## `[unbekannt: MAE_WOUNDING-Groesse; Negativbefund R73/R74]`
const MINI_SCHADEN_UNBEKANNT := 0

## Das gedeckelte Wissen des Helden.
static func mini_wissen(held) -> int:
	if held == null: return 0
	return clampi(int(Rules_Modifiers.hero_effective(held).knowledge), 0, MINI_WISSEN_MAX)


## Ganzzahlige Staerke einer Wirkung (Angriff, Verteidigung, TP, Glueck, Moral, Tempo,
## Zersetzung). 0, wenn die Wirkung keine ganzzahlige Staerke hat.
static func mini_staerke(wirkung: String, held) -> int:
	if not MINI_TEILER.has(wirkung): return 0
	return 1 + int(floor(float(mini_wissen(held)) / float(MINI_TEILER[wirkung])))


## Magieschutz als Anteil (0 bis 0,85), naechstniedrigerer Stuetzpunkt.
static func mini_magieschutz(held) -> float:
	var k := mini_wissen(held)
	var pct := 0
	for paar in MINI_MAGIESCHUTZ:
		if k >= int(paar[0]): pct = int(paar[1])
	return float(pct) / 100.0


## Der aufgeloeste Bonus eines angelegten Mini-Artefakts, wie der Kampfkern ihn braucht.
## `artefakt` ist der Eintrag am Armee-Stapel (`{gestalt, wirkungen, name}`) oder null.
## Aufgeloest wird beim Aufstellen, weil das Wissen des Helden dann feststeht -- dasselbe
## Vorgehen wie bei den Rage-Boni (K-060).
static func mini_bonus(artefakt, held) -> Dictionary:
	var aus := {}
	if artefakt == null or not (artefakt is Dictionary): return aus
	for w in Array((artefakt as Dictionary).get("wirkungen", [])):
		var id := str(w)
		match id:
			"MAE_PIERCING": aus["angriff"] = int(aus.get("angriff", 0)) + mini_staerke(id, held)
			"MAE_DEFENCE": aus["verteidigung"] = int(aus.get("verteidigung", 0)) + mini_staerke(id, held)
			"MAE_HEALTH": aus["tp"] = int(aus.get("tp", 0)) + mini_staerke(id, held)
			"MAE_LUCK": aus["glueck"] = int(aus.get("glueck", 0)) + mini_staerke(id, held)
			"MAE_MORALE": aus["moral"] = int(aus.get("moral", 0)) + mini_staerke(id, held)
			"MAE_SPEED": aus["tempo"] = int(aus.get("tempo", 0)) + mini_staerke(id, held)
			"MAE_ARMOR_CRUSHING": aus["zersetzung"] = int(aus.get("zersetzung", 0)) + mini_staerke(id, held)
			"MAE_HASTE": aus["initiative_pct"] = int(aus.get("initiative_pct", 0)) + mini(mini_wissen(held), MINI_HASTE_MAX)
			"MAE_MAGIC_PROTECTION": aus["magieschutz"] = maxf(float(aus.get("magieschutz", 0.0)), mini_magieschutz(held))
			"MAE_WOUNDING": aus["schaden"] = int(aus.get("schaden", 0)) + MINI_SCHADEN_UNBEKANNT
	return aus

## Reihenfolge der Wirkungen, wie die Pfeile der Hülle sie durchblättern (Tabelle der Spieldaten).
## Die neun Wirkungen zur Wahl; „Schaden" (MAE_WOUNDING) bietet das Original nicht an **[Fan-Messung: eigene Probe S-450,
## 25.09.2026: Kreislauf Leben, Zersetzung, Kraft, Blitz, Wind, Tapferkeit, Glück, Magieschutz, Abwehr]**; der Eintrag in
## MINI_WIRKUNGEN bleibt, damit alte Stände und Proben ihn lesen können.
const MINI_REIHE := ["MAE_PIERCING", "MAE_ARMOR_CRUSHING", "MAE_HEALTH", "MAE_DEFENCE",
	"MAE_MAGIC_PROTECTION", "MAE_LUCK", "MAE_MORALE", "MAE_SPEED", "MAE_HASTE"]
## Die vier Gestalten; das Bild wechselt mit der Zahl der Wirkungen (1–3) **[Daten: MicroArtifactShells.xdb]**.
const MINI_GESTALTEN := {
	"MA_SHELL_AMULET": {"name": "Amulett", "bild": "Amulet"},
	"MA_SHELL_TRIPLET": {"name": "Sphäre", "bild": "Orb"},
	"MA_SHELL_BADGE": {"name": "Schmuck", "bild": "MechOrb"},
	"MA_SHELL_RING": {"name": "Medaille", "bild": "Medal"},
}
const MINI_GESTALT_REIHE := ["MA_SHELL_AMULET", "MA_SHELL_TRIPLET", "MA_SHELL_BADGE", "MA_SHELL_RING"]


## Wie viele Wirkungen ein Mini-Artefakt tragen darf (Rassenfertigkeit Artefaktschmied, K-060).
static func miniartefakt_effekte(held) -> int:
	return Rules_Rassen.mini_artefakt_effekte(held)


## Preis eines Mini-Artefakts: die n-te Wirkung kostet ihren Preis n-fach – 5, 10, 15 je Rohstoff
## **[Fan-Recherche: 30_stadt_held_recherche §12; Einzelpreise Daten; Fan-Messung S-450, 25.09.2026: Leben + Blitz
## 5 Holz, 5 Edelstein, 10 Quecksilber, 10 Schwefel, dazu Wind 15 Erz und 25 Quecksilber]**. Die Absolute Fähigkeit
## halbiert **[Daten: Rules_Rassen.mini_artefakt_kosten_faktor]**, abgerundet **[Annahme]**.
static func miniartefakt_kosten(held, wirkungen: Array) -> Dictionary:
	var aus := {}
	for i in wirkungen.size():
		var k: Dictionary = MINI_WIRKUNGEN.get(str(wirkungen[i]), {}).get("kosten", {})
		for r in k: aus[r] = int(aus.get(r, 0)) + int(k[r]) * (i + 1)
	var f := Rules_Rassen.mini_artefakt_kosten_faktor(held)
	if f < 1.0:
		for r in aus: aus[r] = int(floor(float(aus[r]) * f))
	return aus


## Namen wie im Original **[Daten-Text: prediction_formats/MicroArtifactName1..3]**: eine Wirkung „<Vorsilbe><Gestalt>"
## („Lebens-Amulett"), zwei „<Gestalt> <Präfix>" („Amulett des Gesunden Pferdes"), drei „<Vorsilbe der dritten><Gestalt>
## <Präfix der ersten beiden>" („Wind-Amulett des Gesunden Pferdes") **[Fan-Messung: eigene Probe S-450, 25.09.2026]**.
## Das Präfix eines Paares kommt aus den 45 Texten `prefixes/Prefix_1..45` (`RefTables/MicroArtifactPrefixes.xdb` führt sie
## in dieser Reihenfolge, ohne Schlüssel): Paar (i, j) mit i < j in der Reihenfolge der Wirkungen aus
## `RefTables/MicroArtifactEffects.xdb` (MINI_PRAEFIX_REIHE) ist Nummer Σ_{k<i}(9 − k) + (j − i) -- die Paare in der
## Reihenfolge (0,1) … (0,9), (1,2) … (8,9) **[Annahme: aus den Adjektiven und Tieren der Texte geschlossen; am Original
## nur Leben + Blitz = Nummer 30 „des Gesunden Pferdes" geprüft, S-570]**. Die Reihenfolge der gewählten Wirkungen zählt
## für die dritte (Vorsilbe), das Paar der ersten beiden ist ungeordnet **[Annahme]**.
const MINI_PRAEFIX_REIHE := ["MAE_WOUNDING", "MAE_PIERCING", "MAE_ARMOR_CRUSHING", "MAE_HEALTH", "MAE_DEFENCE",
	"MAE_MAGIC_PROTECTION", "MAE_LUCK", "MAE_MORALE", "MAE_SPEED", "MAE_HASTE"]
const MINI_PRAEFIXE := [
	"des Verborgenen Tigers", "des Starken Tigers", "des Gesunden Tigers", "des Vorsichtigen Tigers", "des Magischen Tigers",
	"des Glücklichen Tigers", "des Tapferen Tigers", "des Schnellen Tigers", "des Schlauen Tigers", "des Verborgenen Bären",
	"der Gesunden Schlange", "der Vorsichtigen Schlange", "der Magischen Schlange", "der Glücklichen Schlange", "der Tapferen Schlange",
	"der Schnellen Schlange", "der Schlauen Schlange", "des Gesunden Bären", "des Vorsichtigen Bären", "des Magischen Bären",
	"des Glücklichen Bären", "des Tapferen Bären", "des Starken Hirschen", "des Tobenden Pferdes", "des Vorsichtigen Stiers",
	"des Magischen Stiers", "des Gesunden Hasen", "des Gesunden Adlers", "des Gesunden Hirschen", "des Gesunden Pferdes",
	"der Magischen Schildkröte", "des Vorsichtigen Hasen", "des Vorsichtigen Adlers", "des Vorsichtigen Hirschen", "des Vorsichtigen Pferdes",
	"des Magischen Hasen", "des Magischen Adlers", "des Magischen Hirschen", "des Magischen Pferdes", "des Glücklichen Adlers",
	"des Schnellen Hasen", "des Schlauen Hasen", "des Schnellen Adlers", "des Schlauen Adlers", "des Schlauen Hirschen",
]


## Präfix zweier Wirkungen ("" ohne Paar oder bei unbekannter Wirkung).
static func miniartefakt_praefix(a: String, b: String) -> String:
	var i := MINI_PRAEFIX_REIHE.find(a)
	var j := MINI_PRAEFIX_REIHE.find(b)
	if i < 0 or j < 0 or i == j: return ""
	if i > j:
		var t := i
		i = j
		j = t
	var n := j - i
	for k in range(i): n += 9 - k
	if n < 1 or n > MINI_PRAEFIXE.size(): return ""
	return str(MINI_PRAEFIXE[n - 1])


static func _mini_vorsilbe(w) -> String:
	return str(MINI_WIRKUNGEN.get(str(w), {}).get("vor", ""))


static func miniartefakt_name(gestalt: String, wirkungen: Array) -> String:
	var g := str(MINI_GESTALTEN.get(gestalt, {}).get("name", "Artefakt"))
	if wirkungen.is_empty(): return g
	if wirkungen.size() == 1: return _mini_vorsilbe(wirkungen[0]) + g
	var praefix := miniartefakt_praefix(str(wirkungen[0]), str(wirkungen[1]))
	var kopf := g if wirkungen.size() == 2 else _mini_vorsilbe(wirkungen[2]) + g
	return kopf if praefix == "" else kopf + " " + praefix


## Grund, warum nicht geschmiedet werden kann **[Daten-Text: „Dieses Bauwerk kann nur von Zauberern
## genutzt werden"]**.
static func schmieden_pruefen(held, gestalt: String, wirkungen: Array, resources: Dictionary) -> String:
	if held == null: return "Kein Held in der Stadt"
	if Rules_Rassen.fertigkeit(held) != "HERO_SKILL_ARTIFICIER" or miniartefakt_effekte(held) <= 0:
		return "Nur Zauberer mit der Fertigkeit Artefaktschmied können hier schmieden"
	if not MINI_GESTALTEN.has(gestalt): return "Keine Gestalt gewählt"
	if wirkungen.is_empty(): return "Mindestens eine Wirkung wählen"
	if wirkungen.size() > miniartefakt_effekte(held):
		return "Der Held kann höchstens %d Wirkungen schmieden" % miniartefakt_effekte(held)
	var gesehen := {}
	for w in wirkungen:
		if not MINI_WIRKUNGEN.has(str(w)): return "Unbekannte Wirkung"
		if gesehen.has(str(w)): return "Jede Wirkung nur einmal"
		gesehen[str(w)] = true
	if not Rules_Town.can_afford(miniartefakt_kosten(held, wirkungen), resources): return "Nicht genug Rohstoffe"
	return ""


## Schmieden: zahlen und das Artefakt in den Beutel des Helden legen. Liefert es ({} = nicht möglich).
static func schmieden(held, gestalt: String, wirkungen: Array, resources: Dictionary) -> Dictionary:
	if schmieden_pruefen(held, gestalt, wirkungen, resources) != "": return {}
	var kosten := miniartefakt_kosten(held, wirkungen)
	Rules_Town.pay(kosten, resources)
	# S-280: der bezahlte Preis bleibt am Artefakt -- das Auflösen erstattet ihn
	var a := {"gestalt": gestalt, "wirkungen": wirkungen.duplicate(), "name": miniartefakt_name(gestalt, wirkungen),
		"kosten": kosten.duplicate()}
	Rules_Held.von(held).miniartefakte.append(a)
	return a


## Nur Kreaturen der Akademie tragen Mini-Artefakte **[Daten-Text: equip_not_academy_text]**.
static func anlegen_pruefen(army: Array, index: int, creatures: Dictionary) -> String:
	if index < 0 or index >= army.size(): return "Kein Stapel gewählt"
	var stadt := str(creatures.get(Rules_Armeestapel.von(army[index]).key, {}).get("CreatureTown", ""))
	if stadt != "TOWN_ACADEMY": return "Nur Kreaturen der Akademie können mit Artefakten bestückt werden"
	return ""


## Artefakt `beutel_index` an Stapel `index` anlegen; ein schon angelegtes geht zurück in den Beutel.
static func anlegen(held, army: Array, index: int, beutel_index: int, creatures: Dictionary) -> bool:
	if held == null or anlegen_pruefen(army, index, creatures) != "": return false
	var hs := Rules_Held.von(held)
	var beutel: Array = hs.miniartefakte_lesen()
	if beutel_index < 0 or beutel_index >= beutel.size(): return false
	var neu: Dictionary = beutel[beutel_index]
	beutel.remove_at(beutel_index)
	var st := Rules_Armeestapel.von(army[index])
	var alt := st.miniartefakt()
	if not alt.is_empty(): beutel.append(alt)
	st.miniartefakt_setzen(neu)
	hs.miniartefakte = beutel
	return true


## Erlös beim Auflösen: der volle Preis, den das Artefakt beim Schmieden gekostet hat **[Messung am Original:
## Lebens-Amulett mit einer Wirkung, geschmiedet für 5 Holz und 5 Edelsteine, aufgelöst: beide Rohstoffe wieder bei 50,
## 25.09.2026, S-280; für zwei und drei Wirkungen und mit der Absoluten Fähigkeit Annahme: ebenfalls der bezahlte Preis]**.
## Artefakte ohne gemerkten Preis (vor S-280 geschmiedet) erstatten den heutigen Preis ihrer Wirkungen.
static func aufloesen_erloes(held, artefakt) -> Dictionary:
	if not (artefakt is Dictionary): return {}
	var k = artefakt.get("kosten", null)
	if k is Dictionary: return (k as Dictionary).duplicate()
	return miniartefakt_kosten(held, Array(artefakt.get("wirkungen", [])))


## Auflösen (Seite „Artefakt-Auflösung“ der Arkanen Schmiede): das gewählte Artefakt aus dem **Beutel** des Helden
## vernichten und seinen Erlös gutschreiben **[Messung am Original, S-280: die Seite zeigt den Beutel, nicht die Stapel;
## Knopf „Artefakt der Kreatur auflösen“]**. Liefert den Erlös ({} = nicht möglich).
static func aufloesen(held, beutel_index: int, resources: Dictionary) -> Dictionary:
	if held == null: return {}
	var beutel: Array = Rules_Held.von(held).miniartefakte_lesen()
	if beutel_index < 0 or beutel_index >= beutel.size(): return {}
	var a = beutel[beutel_index]
	var erloes := aufloesen_erloes(held, a)
	beutel.remove_at(beutel_index)
	for r in erloes: resources[r] = int(resources.get(r, 0)) + int(erloes[r])
	return erloes


## Das Artefakt eines Stapels abnehmen: es geht zurück in den Beutel. Seit S-280 nicht mehr der Knopf der Seite
## „auflösen“ (die löst Beutel-Artefakte auf); wie das Original ein angelegtes Artefakt ohne Ersatz abnimmt, ist offen.
static func abnehmen(held, army: Array, index: int) -> bool:
	if held == null or index < 0 or index >= army.size(): return false
	var st := Rules_Armeestapel.von(army[index])
	var alt := st.miniartefakt()
	if alt.is_empty(): return false
	Rules_Held.von(held).miniartefakte.append(alt)       # legt den Beutel an
	st.miniartefakt_abnehmen()
	return true


# ============================================================ Held: Erweckte aufnehmen
## Nach dem Kampf (Rules_Kampf.nekromantie_beute) wählt der Spieler im Dialog `RiseDeadCreature`,
## ob die Erweckten in die Armee kommen. Passen sie nicht (sieben andere Stapel), bleiben sie zurück.
## Liefert die Zahl der aufgenommenen Kreaturen.
static func erweckte_aufnehmen(army: Array, erweckt: Dictionary) -> int:
	var key := Kreaturkennung.schluessel(str(erweckt.get("kreatur_id", "")))
	var n := int(erweckt.get("anzahl", 0))
	if key == "" or n <= 0: return 0
	return n if Rules_Town.add_to_army(army, key, n) else 0


# ============================================================ Held: Kreaturentransfer
## Der Zauber holt Kreaturen aus der nächsten Stadt in die Armee und verbraucht 75 % der
## anfänglichen Bewegungspunkte des Helden; lernbar ab Heldenstufe 10 **[Daten: Spell
## Summon_Creatures, Long_Description und RequiredHeroLevel]**. Den Zauber selbst führt R-010 ein.
const TRANSFER_BEWEGUNG_ANTEIL := 0.75
const TRANSFER_HELDENSTUFE := 10


static func transfer_bewegung(start_bewegung: int) -> int:
	return int(ceil(TRANSFER_BEWEGUNG_ANTEIL * float(maxi(0, start_bewegung))))


## `n` Kreaturen aus Stapel `index` der Stadt in die Armee (0 = alle). Liefert die bewegte Zahl.
static func transfer(stadt: Array, index: int, n: int, army: Array) -> int:
	return Rules_Town.stapel_verschieben(stadt, index, army, n)


# ============================================================ Kampfausgang (A-250)
## Die besiegten Kreaturen der Gegenseite aus einem Kampfergebnis, als Liste aus {key, count} für
## `getoetet_zaehlen`. Der Kampfbildschirm liefert `kills` als {Seite: {Schlüssel: Anzahl}} – getötet
## VON der Seite (`combat.gd`, `_kills_buchen`) –, der Schnellkampf gleich die Verluste der Gegenseite
## (`Rules_KI_Schnellkampf`: `verluste[1]`). `seite` ist die Seite des Helden; auf der Karte greift er an.
static func verluste_der_gegenseite(res: Dictionary, seite: int = 0) -> Array:
	var aus: Array = []
	var k = res.get("kills", [])
	if k is Dictionary:
		var je = (k as Dictionary).get(seite, (k as Dictionary).get(str(seite), {}))
		if je is Dictionary:
			var schluessel: Array = (je as Dictionary).keys()
			schluessel.sort()
			for key in schluessel:
				if int(je[key]) > 0: aus.append({"key": str(key), "count": int(je[key])})
	elif k is Array:
		for v in k:
			if v is Dictionary and Rules_Armeestapel.von(v).count > 0:
				aus.append(Rules_Armeestapel.neu(Rules_Armeestapel.von(v).key, Rules_Armeestapel.von(v).count).daten)
	return aus


## Nekromantie nach dem Schnellkampf: Er führt keine Stapel des Kampfkerns, die Gefallenen kommen aus
## seiner Verlustliste und den Kreaturdaten – dieselben Felder wie `Rules_Kampf.nekromantie_beute`, dieselbe
## Formel (`Rules_Rassen.erweckung`). Liefert {kreatur_id, anzahl, tp, quote} oder {}.
## R-310: `umfeld` = {verstaerker, gral, energie} vom Königreich (Kingdom.nekromantie_umfeld) schaltet wie in der
## Kampfszene die Dunkle Energie ein; ohne bleibt es beim alten Weg.
static func nekromantie_aus_verlusten(held, verluste: Array, creatures: Dictionary, umfeld: Dictionary = {}) -> Dictionary:
	var gefallene: Array = []
	for v in verluste:
		if not (v is Dictionary): continue
		var key := Rules_Armeestapel.von(v).key
		var n := Rules_Armeestapel.von(v).count
		var c: Dictionary = creatures.get(key, {})
		if n <= 0 or c.is_empty(): continue
		var fa = c.get("Abilities", [])
		if not (fa is Array): fa = []
		gefallene.append({"key": key, "id": str(c.get("_id", key.get_file())), "anzahl": n,
			"tp_je": int(c.get("Health", 0)),
			"untot": fa.has("ABILITY_UNDEAD"), "mechanisch": fa.has("ABILITY_MECHANICAL"),
			"elementar": fa.has("ABILITY_ELEMENTAL"), "goettlich": fa.has("ABILITY_DIVINE")})
	var tp_von := func(cid: String) -> float:
		var ks := Kreaturkennung.schluessel(cid)
		return float(creatures.get(ks, {}).get("Health", 0)) if ks != "" else 0.0
	if umfeld.is_empty():
		return Rules_Rassen.erweckung(held, gefallene, tp_von)
	var power_von := func(cid: String) -> float:
		var ks := Kreaturkennung.schluessel(cid)
		return float(creatures.get(ks, {}).get("Power", 0)) if ks != "" else 0.0
	return Rules_Rassen.erweckung(held, gefallene, tp_von, int(umfeld.get("verstaerker", 0)),
		bool(umfeld.get("gral", false)), power_von, float(umfeld.get("energie", -1.0)))


# ============================================================ Karte: Opferaltar (A-250)
## Was ein Held opfert, hängt an seiner Rasse **[Daten-Text: Buildings/SacrificialAltar/Description „je nach
## Rasse entweder Kreaturen oder Artefakte“]**: böse Helden Kreaturen im Fenster `SacrificeAltar`, gute
## Artefakte **[Fan-Recherche: docs/ui/recherche/30_stadt_held_recherche.md, Sacrificial Altar]**. Gut und
## böse wie bei der Moral (`Rules_Hero.GOOD` / `EVIL`).
const ALTAR_GLUECK := 2      ## erstes Opfer der Woche: Glück bis zum nächsten Kampf [Fan-Recherche, ebd.; nicht in den Spieldaten; Fan-Messung S-450, 25.09.2026: Glück 2 nach dem Opfer, vorher nicht gelesen]


static func altar_opfert_kreaturen(held) -> bool:
	return held is Dictionary and Rules_Hero.is_evil(Rules_Hero.faction_of(held))


## Die Artefakte, die ein guter Held opfern kann: die im Rucksack. Angelegte legt er vorher ab – die Hülle hat
## für Artefakte keine Fläche, der Port fragt im Auswahldialog der Karte **[Annahme]**.
static func altar_artefakte(held) -> Array:
	var aus: Array = []
	if not (held is Dictionary): return aus
	for id in Rules_Held.von(held).rucksack_lesen():
		if not aus.has(str(id)): aus.append(str(id))
	return aus


## Goldwert eines Artefakts (`cost` in `artifacts.json`) **[Daten]**.
static func artefakt_wert(id: String) -> int:
	return int(Rules_Artifacts.get_artifact(id).get("cost", 0))


## Ein Artefakt aus dem Rucksack opfern: nimmt es heraus und liefert die Erfahrung (0,5 × Goldwert), -1 = liegt
## nicht im Rucksack. Gutschreiben tut der Aufrufer (Stufenaufstiege).
static func artefakt_opfern(held, id: String) -> int:
	if not (held is Dictionary): return -1
	var bp := Rules_Held.von(held).rucksack_lesen()
	if not bp.has(id): return -1
	bp.erase(id)
	return opfer_xp_artefakt(artefakt_wert(id))


## Erstes Opfer der Woche an diesem Altar? Die Woche steht am Kartenobjekt (`_opfer_woche`; übersteht den Kampf
## wie jeder `_`-Schlüssel), gezählt je Altar **[Annahme]**. Liefert den Glücksbonus für `Rules_Objects` oder {}.
static func altar_woche(obj: Dictionary, woche: int) -> Dictionary:
	if int(obj.get("_opfer_woche", -1)) == woche: return {}
	obj["_opfer_woche"] = woche
	return {"luck": ALTAR_GLUECK}
