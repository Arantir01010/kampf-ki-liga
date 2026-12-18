## Rules_Banken – die Kreaturenbanken der Abenteuerkarte (Aufgabe A-130).
##
## Eine Bank (Krypta, Drachenutopia, Gewölbe der Magier …) würfelt beim ersten Besuch eine Variante nach ihrem
## Gewicht, je Wächterzeile eine von zwei Kreaturen samt Anzahl, und ihre Belohnung von–bis. Wer die Wächter
## schlägt, bekommt die Belohnung, und die Bank ist leer – je nach Bank für immer oder bis zur Neubefüllung nach
## `DaysForRecharge` Tagen. Wer eine leere Bank besucht, verliert bei manchen Banken Moral oder Glück.
##
## **Zahlen aus den Spieldaten:** `data/banks.json`, geschrieben von `scripts/build_banks_json.py` aus
## `DefaultStats.xdb` -> `Banks`, den Kartengebäuden (`AdvMapBuildingShared`, Feld `Type`) und den Spieltexten –
## `[Daten]`, bis auf die Zuordnung Gebäude -> Bank `[Annahme: Name]`.
## **Annahmen**, weil weder Daten noch Dekompilat sie belegen (`docs/mechanik/40_wirtschaft_stadt_ki.md` § 5.2):
##   * die Wächter wachsen mit der Schwierigkeit wie neutrale Stapel (`CountCoefs` 0,5/1/1,12/1,4)
##   * eine Neubefüllung würfelt Variante, Wächter und Belohnung neu
##   * der Abzug beim leeren Besuch hält bis zum nächsten Kampf, wie die übrigen Kartenboni
##   * Zauber aus der Belohnung lernt der Held nur, wenn er ihren Kreis beherrschen darf
##   * nach einer Niederlage behalten die Wächter ihre Verluste
##
## Der Zustand einer Bank steht am Kartenobjekt (`_bank`), wie die gewürfelte Armee der Neutralen (`_army`): Eine
## Bank ist für alle Spieler dieselbe, und die Kartenansicht rettet `_`-Schlüssel über den Kampf (INV-6).
class_name Rules_Banken
extends RefCounted

const DATEI := "res://data/banks.json"
const Kreaturkennung := preload("res://rules/kreaturkennung.gd")
const Artefakte := preload("res://rules/artifacts.gd")
const Magie := preload("res://rules/magic.gd")
const Wirtschaft := preload("res://rules/economy.gd")

const RESSOURCEN_DE := {"gold": "Gold", "wood": "Holz", "ore": "Erz", "mercury": "Quecksilber", "crystal": "Kristall",
	"sulfur": "Schwefel", "gem": "Edelsteine"}
## Artefaktklasse der Belohnung -> Zufallsobjekt, das `Rules_Artifacts.id_for_shared` kennt.
const ARTEFAKT_KLASSE := {"minor": "Random-Minor", "major": "Random-Major", "relic": "Random-Relic"}
const ARTEFAKT_DE := {"minor": ["kleines Artefakt", "kleine Artefakte"], "major": ["großes Artefakt", "große Artefakte"],
	"relic": ["Relikt", "Relikte"]}

const JsonDatei := preload("res://rules/json_datei.gd")   # T-952: der eine Leser, schreibgeschützt
static var _daten: Dictionary = {}


# ============================================================ Daten
static func daten() -> Dictionary:
	if _daten.is_empty(): _daten = JsonDatei.woerterbuch(DATEI)
	return _daten


## Eintrag eines Kartengebäudes (Dateiname ohne Endung, wie `Kingdom._shared_name`): Bank und Texte.
static func gebaeude(shared_name: String) -> Dictionary:
	var g = daten().get("gebaeude", {})
	return g.get(shared_name, {}) if g is Dictionary else {}


static func ist_bank(shared_name: String) -> bool:
	return not gebaeude(shared_name).is_empty()


static func bank(id: String) -> Dictionary:
	var b = daten().get("banken", {})
	return b.get(id, {}) if b is Dictionary else {}


static func name_de(shared_name: String) -> String:
	var n := str(gebaeude(shared_name).get("name_de", ""))
	return n if n != "" else shared_name.replace("_", " ")


# ============================================================ Würfeln
static func _zufall(rng, von: int, bis: int) -> int:
	if bis <= von: return von
	return rng.randi_range(von, bis) if rng != null else von


## Variante nach `ChanceOfVariant`; ohne Zufallsquelle die erste.
static func variante_waehlen(id: String, rng) -> int:
	var vs: Array = bank(id).get("varianten", [])
	if vs.is_empty(): return -1
	var summe := 0
	for v in vs: summe += maxi(0, int(v.gewicht))
	if summe <= 0 or rng == null: return 0
	var w: int = rng.randi_range(1, summe)
	for i in range(vs.size()):
		w -= maxi(0, int(vs[i].gewicht))
		if w <= 0: return i
	return vs.size() - 1


## Wächter einer Variante: je Zeile Kreatur 1 oder 2 im Verhältnis `ChanceOfCreature1 : ChanceOfCreature2` – meist
## Prozent, bei den Wracks 1 : 1, es sind also Gewichte –, die Anzahl zwischen Min und Max der gewählten Kreatur,
## mal dem Mengenfaktor der Schwierigkeit `[Annahme]`. Stapel als {key, count, kennung}.
static func waechter_wuerfeln(id: String, variante: int, rng, koef: float = 1.0) -> Array:
	var out: Array = []
	var vs: Array = bank(id).get("varianten", [])
	if variante < 0 or variante >= vs.size(): return out
	for z in vs[variante].get("waechter", []):
		var a1 := maxi(0, int(z.anteil1))
		var summe := a1 + maxi(0, int(z.anteil2))
		var erste: bool = rng == null or summe <= 0 or rng.randi_range(1, summe) <= a1
		var kennung := str(z.kreatur1 if erste else z.kreatur2)
		if kennung == "":
			kennung = str(z.kreatur1)
			erste = true
		var n := _zufall(rng, int(z.min1 if erste else z.min2), int(z.max1 if erste else z.max2))
		n = maxi(1, int(round(float(n) * koef)))
		var key := Kreaturkennung.schluessel(kennung)
		if key != "": out.append({"key": key, "count": n, "kennung": kennung})
	return out


## Belohnung einer Variante: jeder Posten zwischen `RewardMin` und `RewardMax`.
static func belohnung_wuerfeln(id: String, variante: int, rng) -> Dictionary:
	var vs: Array = bank(id).get("varianten", [])
	if variante < 0 or variante >= vs.size(): return {}
	var lo: Dictionary = vs[variante].get("min", {})
	var hi: Dictionary = vs[variante].get("max", {})
	var rlo: Dictionary = lo.get("ressourcen", {})
	var rhi: Dictionary = hi.get("ressourcen", {})
	var res := {}
	for k in RESSOURCEN_DE:
		var n := _zufall(rng, int(rlo.get(k, 0)), int(rhi.get(k, rlo.get(k, 0))))
		if n > 0: res[k] = n
	var out := {"ressourcen": res}
	for k in ["minor", "major", "relic", "zauber"]:
		out[k] = _zufall(rng, int(lo.get(k, 0)), int(hi.get(k, lo.get(k, 0))))
	out["zauber_stufe"] = _zufall(rng, int(lo.get("zauber_stufe", 1)), int(hi.get("zauber_stufe", lo.get("zauber_stufe", 1))))
	return out


# ============================================================ Zustand
## Neuer Zustand einer Bank: Variante, Wächter, Belohnung; noch nicht geleert.
static func erzeugen(id: String, rng, schwierigkeit: String = "normal") -> Dictionary:
	var v := variante_waehlen(id, rng)
	var koef := float(Wirtschaft.NEUTRAL_COUNT_COEF.get(schwierigkeit, 1.0))
	return {"bank": id, "variante": v, "waechter": waechter_wuerfeln(id, v, rng, koef),
		"belohnung": belohnung_wuerfeln(id, v, rng), "geleert_tag": -1, "fuellungen": 0}


static func ist_leer(st: Dictionary) -> bool:
	return int(st.get("geleert_tag", -1)) >= 0


## Ist die Neubefüllung fällig? `RechargesCount` −1 = beliebig oft, 0 = nie, n = höchstens n-mal;
## fällig `DaysForRecharge` Tage nach dem Plündern [Daten].
static func nachfuellen_faellig(st: Dictionary, tag: int) -> bool:
	if not ist_leer(st): return false
	var b := bank(str(st.get("bank", "")))
	var hoechstens := int(b.get("fuellungen", 0))
	var tage := int(b.get("tage", 0))
	if hoechstens == 0 or tage <= 0: return false
	if hoechstens > 0 and int(st.get("fuellungen", 0)) >= hoechstens: return false
	return tag >= int(st.geleert_tag) + tage


static func nachfuellen(st: Dictionary, rng, schwierigkeit: String = "normal") -> void:
	var f := int(st.get("fuellungen", 0)) + 1
	var neu := erzeugen(str(st.get("bank", "")), rng, schwierigkeit)
	for k in neu: st[k] = neu[k]
	st["fuellungen"] = f


## Die Wächter als Kampfstapel {key, count}.
static func waechter(st: Dictionary) -> Array:
	var out: Array = []
	for w in st.get("waechter", []):
		if Rules_Armeestapel.von(w).count > 0: out.append(Rules_Armeestapel.neu(Rules_Armeestapel.von(w).key, Rules_Armeestapel.von(w).count).daten)
	return out


## Nach einer Niederlage: nur, wer überlebt hat, bewacht die Bank weiter `[Annahme]`.
static func reste_behalten(st: Dictionary, ueberlebende: Array) -> void:
	var je := {}
	for s in ueberlebende:
		if Rules_Armeestapel.von(s).count > 0: je[Rules_Armeestapel.von(s).key] = int(je.get(Rules_Armeestapel.von(s).key, 0)) + Rules_Armeestapel.von(s).count
	var neu: Array = []
	for w in st.get("waechter", []):
		var k := Rules_Armeestapel.von(w).key
		if int(je.get(k, 0)) > 0:
			var n := mini(Rules_Armeestapel.von(w).count, int(je[k]))
			neu.append({"key": k, "count": n, "kennung": str(w.get("kennung", ""))})
			je[k] = int(je[k]) - n
	if not neu.is_empty(): st["waechter"] = neu


# ============================================================ Texte
static func wachen_text(st: Dictionary, creatures: Dictionary = {}) -> String:
	var teile: Array = []
	for w in waechter(st):
		var n := str(creatures.get(Rules_Armeestapel.von(w).key, {}).get("_name", Rules_Armeestapel.von(w).key.get_file()))
		teile.append("%d × %s" % [Rules_Armeestapel.von(w).count, n])
	return ", ".join(teile) if not teile.is_empty() else "keine"


static func beute_text(bel: Dictionary) -> String:
	var teile: Array = []
	var r: Dictionary = bel.get("ressourcen", {})
	for k in RESSOURCEN_DE:
		if int(r.get(k, 0)) > 0: teile.append("%d %s" % [int(r[k]), RESSOURCEN_DE[k]])
	for k in ARTEFAKT_DE:
		var n := int(bel.get(k, 0))
		if n > 0: teile.append("%d %s" % [n, ARTEFAKT_DE[k][0] if n == 1 else ARTEFAKT_DE[k][1]])
	var z := int(bel.get("zauber", 0))
	if z > 0: teile.append("%d Zauber des %d. Kreises" % [z, int(bel.get("zauber_stufe", 1))])
	return ", ".join(teile) if not teile.is_empty() else "nichts"


# ============================================================ Besuch und Plündern
## Besuch des Kartengebäudes, aufgerufen aus `Rules_Objects.visit` mit dessen ctx (obj, choice, rng, day_abs,
## difficulty, creatures). Liefert {msg, done, choice?, kampf?, temp?}: `kampf` = die Kartenansicht startet den
## Kampf gegen `waechter(obj._bank)`; `temp` = Abzug für den Helden bis zum nächsten Kampf.
static func besuch(shared_name: String, hero, ctx: Dictionary) -> Dictionary:
	var g := gebaeude(shared_name)
	var de := name_de(shared_name)
	var obj = ctx.get("obj")
	if not (obj is Dictionary): return {"msg": "%s: kein Kartenobjekt." % de, "done": true}
	var rng = ctx.get("rng")
	var tag := int(ctx.get("day_abs", 0))
	var schwierigkeit := str(ctx.get("difficulty", "normal"))
	if not obj.has("_bank"): obj["_bank"] = erzeugen(str(g.get("bank", "")), rng, schwierigkeit)
	var st: Dictionary = obj["_bank"]
	if nachfuellen_faellig(st, tag): nachfuellen(st, rng, schwierigkeit)
	if ist_leer(st):
		var b := bank(str(st.get("bank", "")))
		var leer := str(g.get("text_leer", ""))
		var res := {"msg": "%s: %s" % [de, leer if leer != "" else "Hier ist nichts mehr zu holen."], "done": true}
		var abzug := {}
		if int(b.get("moral_leer", 0)) > 0: abzug["morale"] = -int(b.moral_leer)
		if int(b.get("glueck_leer", 0)) > 0: abzug["luck"] = -int(b.glueck_leer)
		if not abzug.is_empty(): res["temp"] = abzug
		return res
	match str(ctx.get("choice", "")):
		"kaempfen": return {"msg": "%s: Die Wächter stellen sich zum Kampf." % de, "done": true, "kampf": true}
		"abziehen": return {"msg": "%s: Ihr zieht ab." % de, "done": true}
	var cr = ctx.get("creatures", {})
	if not (cr is Dictionary): cr = {}
	var frage := str(g.get("text_frage", ""))
	var text := "%s\n\n%s\n\nWächter: %s\nBeute: %s" % [de, frage if frage != "" else "Wollt Ihr die Wächter herausfordern?",
		wachen_text(st, cr), beute_text(st.get("belohnung", {}))]
	return {"msg": text, "done": false, "choice": [{"id": "kaempfen", "label": "Kämpfen"}, {"id": "abziehen", "label": "Abziehen"}]}


## Nach dem Sieg: Belohnung auszahlen und die Bank leeren. `ressourcen` ist der Vorrat des Spielers
## (`Kingdom.resources` = Zugriff auf `Rules_Spieler`; hineinschreiben, INV-6). Liefert die Meldung.
static func pluendern(st: Dictionary, hero, ressourcen: Dictionary, rng, tag: int) -> String:
	var bel: Dictionary = st.get("belohnung", {})
	var teile: Array = []
	var r: Dictionary = bel.get("ressourcen", {})
	for k in r:
		ressourcen[k] = int(ressourcen.get(k, 0)) + int(r[k])
	if not r.is_empty(): teile.append(beute_text({"ressourcen": r}))
	var artefakte: Array = []
	if hero != null and rng != null:
		Artefakte.ensure(hero)
		for k in ARTEFAKT_KLASSE:
			for i in range(int(bel.get(k, 0))):
				var id := Artefakte.id_for_shared(str(ARTEFAKT_KLASSE[k]), rng)
				if id != "":
					Artefakte.pick_up(hero, id)
					artefakte.append(Artefakte.name_de(id))
	if not artefakte.is_empty(): teile.append("Artefakte: " + ", ".join(artefakte))
	var gelernt: Array = []
	var zu_hoch := 0
	for i in range(int(bel.get("zauber", 0))):
		var id := _zauber_waehlen(hero, int(bel.get("zauber_stufe", 1)), rng)
		if id == "": continue
		if Magie.can_learn(hero, id) and Magie.learn(hero, id): gelernt.append(Magie.name_de(id))
		else: zu_hoch += 1
	if not gelernt.is_empty(): teile.append("Zauber gelernt: " + ", ".join(gelernt))
	if zu_hoch > 0: teile.append("%d Zauber über Eurem Kreis" % zu_hoch)
	st["geleert_tag"] = tag
	st["waechter"] = []
	return "Beute: " + ("; ".join(teile) if not teile.is_empty() else "nichts") + "."


static func _zauber_waehlen(hero, kreis: int, rng) -> String:
	var kand: Array = []
	for schule in Magie.SCHOOLS:
		for id in Magie.spells_of(schule, kreis):
			var sid := str(id)
			if hero == null or not Magie.knows(hero, sid): kand.append(sid)
	if kand.is_empty(): return ""
	kand.sort()
	return str(kand[rng.randi_range(0, kand.size() - 1)]) if rng != null else str(kand[0])
