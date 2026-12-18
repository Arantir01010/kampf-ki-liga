## Rules_Kartenheld – ein Held aus einem Eintrag `map-info.helden` (A-400), kopflos.
##
## Die Kampagnenkarten setzen ihre Helden selbst (`scripts/build_map.py`): auf der Karte, in der Stadtgarnison, als
## Reserve eines Spielers, im Gefängnis. Ein Eintrag nennt den Skriptnamen (`InternalName` der AdvMapHeroShared, über
## den die Kartenskripte den Helden rufen, R-030), Klasse, Spezialisierung, Erfahrung, Armee, Artefakte und -- je nach
## `maske` -- die überschriebenen Werte, Fertigkeiten, Talente, Zauber und Kriegsmaschinen.
##
## Grundlage ist der Heldeneintrag aus `data/heroes.json` (gleicher Name, sonst ein Held der Klasse ohne Eintrag). Die
## Erfahrung hebt die Stufe über `Rules_Hero.add_xp` (Werte je Stufe gewürfelt wie im Spiel). Setzt die Karte die Werte
## (`maske` 32), gelten ihre vier Zahlen als Endwerte [Annahme: Editor-Werte absolut, nicht zusätzlich].
extends RefCounted

const KLASSE := {"HERO_CLASS_KNIGHT": "Knight", "HERO_CLASS_NECROMANCER": "Necromancer", "HERO_CLASS_RANGER": "Ranger",
	"HERO_CLASS_RUNEMAGE": "Runemage", "HERO_CLASS_WARLOCK": "Warlock", "HERO_CLASS_WIZARD": "Wizard",
	"HERO_CLASS_DEMON_LORD": "DemonLord", "HERO_CLASS_BARBARIAN": "Barbarian"}
const MEISTERSCHAFT := {"MASTERY_BASIC": 1, "MASTERY_ADVANCED": 2, "MASTERY_EXPERT": 3, "MASTERY_EXTRA_EXPERT": 4}
const MASCHINE := {"Ballista": "ballista", "FirstAidTent": "first_aid_tent", "AmmoCart": "ammo_cart"}


## Held bauen. `daten` = Eintrag aus heroes.json oder {}; `zauber_kennung` = SPELL_* -> Port-Kennung (zauberbuch.json).
## Liefert {"held": Dictionary, "armee": [{key, count}], "unbekannt": [...]} -- unbekannt nennt, was der Port nicht
## abbilden konnte (Kreatur, Zauber oder Artefakt ohne Gegenstück), damit es laut wird statt still zu fehlen.
## R-520: der Eintrag aus heroes.json zu einem Kartenhelden -- nach dem Skriptnamen, sonst (interne Namen wie Hero6)
## über Klasse und Spezialisierung aus dem Paket (`klasse`, `spez_id`, ohne Groß-/Kleinschreibung: das Paket nennt
## „Blooddrinker“, heroes.json „BloodDrinker“) [Daten: AdvMapHeroShared]. Ist die Spezialisierung nicht eindeutig oder
## heißt anders (Hero8: GrimFighter, heroes.json: Telsek mit FistoftheKhan), entscheidet der Porträtname (`bild`,
## z. B. Stronghold_Telsek) unter den Helden der Klasse. Passt keiner eindeutig, bleibt es bei {} -- kein Raten.
static func daten_suchen(e: Dictionary, hero_data: Array) -> Dictionary:
	var name := str(e.get("skriptname", ""))
	for d in hero_data:
		if d is Dictionary and str(d.get("name", "")) == name: return d
	var klasse := str(KLASSE.get(str(e.get("klasse", "")), ""))
	var der_klasse: Array = hero_data.filter(func(d): return d is Dictionary and (klasse == "" or str(d.get("class", "")) == klasse))
	var spez := str(e.get("spez_id", "")).to_lower()
	var passend: Array = der_klasse.filter(func(d): return spez != "" and str(d.get("spec_id", "")).to_lower() == spez)
	if passend.size() == 1: return passend[0]
	var bild := _nur_buchstaben(str(e.get("bild", "")))
	if bild == "": return {}
	var treffer: Array = (passend if passend.size() > 1 else der_klasse).filter(func(d):
		for t in (str(d.get("name", "")) + "/" + str(d.get("name_en", ""))).split("/"):   # D-120: auch der englische Name
			var n := _nur_buchstaben(t.split("(")[0])
			if n.length() >= 4 and bild.contains(n): return true
		return false)
	return treffer[0] if treffer.size() == 1 else {}


static func _nur_buchstaben(s: String) -> String:
	var aus := ""
	for c in s.to_lower():
		if c >= "a" and c <= "z": aus += c
	return aus


static func bauen(e: Dictionary, daten: Dictionary, zauber_kennung: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var unbekannt: Array = []
	var klasse := str(KLASSE.get(str(e.get("klasse", "")), daten.get("class", "Knight")))
	var name := str(daten.get("name", e.get("skriptname", "?")))
	var hs := Rules_Held.neu(name, klasse)
	var h := hs.daten
	var maske := int(e.get("maske", 0))
	var fert: Dictionary = daten.get("skills", {})
	var talente: Array = daten.get("perks", [])
	if maske & 32:
		fert = {}
		for f in e.get("fertigkeiten", []):
			fert[str(f.id)] = int(MEISTERSCHAFT.get(str(f.stufe), 1))
		talente = Array(e.get("talente", []))
	Rules_Skills.init_hero(h, fert, talente)
	Rules_Artifacts.ensure(h)
	hs.specialization = str(daten.get("spec_id", ""))       # `daten`: Eintrag aus heroes.json (Datensatz, kein Held)
	hs.specialization_de = str(daten.get("spec_de", ""))
	hs.runen = []
	hs.skriptname = str(e.get("skriptname", ""))
	Rules_Hero.add_xp(h, int(e.get("erfahrung", 0)), rng)
	if maske & 32 and e.get("werte") is Array and (e.werte as Array).size() == 4:
		hs.attack = int(e.werte[0])
		hs.defence = int(e.werte[1])
		hs.spellpower = int(e.werte[2])
		hs.knowledge = int(e.werte[3])
	if maske & 8:
		var zb: Array = []
		for z in e.get("zauber", []):
			var id := str(zauber_kennung.get(str(z), ""))
			if id == "":
				unbekannt.append(str(z))
			else:
				zb.append(id)
		hs.spells = zb
	if maske & 16:
		hs.kriegsmaschinen = Array(e.get("maschinen", [])).map(func(m): return str(MASCHINE.get(str(m), m)))
	for a in e.get("artefakte", []):
		var id := str(a).trim_prefix("ARTIFACT_")
		if Rules_Artifacts.exists(id):
			hs.backpack.append(id)
		else:
			unbekannt.append(str(a))
	var armee: Array = []
	for s in e.get("armee", []):
		var key := Rules_Kreaturkennung.schluessel(str(s.kreatur))
		if key == "":
			unbekannt.append(str(s.kreatur))
		elif armee.size() < 7:
			armee.append({"key": key, "count": int(s.anzahl)})
	return {"held": h, "armee": armee, "unbekannt": unbekannt}


## SPELL_* -> Port-Kennung aus zauberbuch.json (Feld `kennung`).
static func zauber_tabelle(zauberbuch: Dictionary) -> Dictionary:
	var aus := {}
	for id in zauberbuch:
		var e = zauberbuch[id]
		if e is Dictionary and str(e.get("kennung", "")) != "":
			aus[str(e.kennung)] = str(id)
	return aus
