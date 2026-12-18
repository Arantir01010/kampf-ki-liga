## Rules_KI_Planer_Sicht (I-948): von der Weltsicht eines KI-Helden zur Planungsaufgabe und zurück zum Ziel für heute.
##
## Port-Zusätze `planer` (Kommandant und Freelancer) und `planer_alle` (jede Rolle) in Rules_KI.ZUSAETZE, Vorgabe aus
## [Annahme: Port-Strategie]. Die Zielwahl (`Rules_KI._karte_planen`)
## lässt Rollen, Kampfannahme, Gefahrenklassen und Suchwellen entscheiden wie immer und ruft danach `waehlen`. Hier wird aus den
## zugelassenen Zielen eine `Planer.Aufgabe` (rules/ki_planer.gd), der Plan über TAGE Tage gerechnet und sein erster Besuch an die
## Spitze der Rangliste gesetzt. Alles Weitere -- losgehen, kämpfen, Leine, Merken -- bleibt, wie es war. Der Planer schweigt, wo
## mehr als die Reihenfolge der Besuche zu entscheiden ist (`schweigt`): Zwang, Gefahrenklasse, Verteidigung, Plan der Strategie.
##
## Stabil bleibt ein Plan auf zwei Wegen, ohne eigenen Speicher (INV-6):
##   * am selben Tag folgt ihm der Held, solange das nächste Ziel tauglich ist und sein Heer der Vorhersage entspricht (`folgen`);
##   * am nächsten Tag zählt das Vortagsziel (`held.altes_ziel`, steht im Spielstand): Ein anderer Anfang gewinnt nur mit TREUE.
## Mehrere Helden: Was ein anderer heute oder morgen erreicht (`reserviert`), lässt der nächste aus -- außer er ist früher dort.
##
## Reine Regeln (INV-2): Die Karte kommt als Felder der Wegsuche (`wege`), gerechnet wird über den Verteiler des Aufrufers. Keine
## Uhr, kein Würfel, feste Ordnung bei Gleichstand: gleiche Sicht, gleicher Plan. Prüfung: tests/regeln/test_ki_planer_sicht.gd.
extends RefCounted

const Planer := preload("res://rules/ki_planer.gd")
const Wege := preload("res://rules/wege.gd")

## Alle Zahlen dieser Gruppe: [Annahme: Port-Strategie]; die ersten zwei gemessen am Modell des Prototyps (I-948).
const TAGE := 7                        ## Horizont
const ZIELE := 40                      ## so viele Ziele nach Wegkosten, Abholziele kommen dazu (höchstens Planer.ZIELE_MAX)
const SCHWUND_EINKOMMEN := 1.0 / 50.0  ## je Tag später: ein Tagesertrag von EINKOMMEN_MULT (50)
const SCHWUND_EINMAL := 0.03           ## je Tag später; ohne ihn schöbe der Plan nahe Ziele auf
const HOLEN_ABZUG := 0.5               ## das Heer in der Garnison gehört dem Spieler schon: beim Abholen zählt es nur zum Teil
const TREUE := 1.1                     ## ein anderer erster Besuch als das Vortagsziel muss den Plan um so viel besser machen
const HEER_TOLERANZ := 0.9             ## am selben Tag: unter diesem Anteil des vorhergesagten Heers wird neu geplant
const RESERVIERT_TAGE := 1             ## Besuche bis zu diesem Plantag (0 = heute) gelten den übrigen Helden als vergeben
const KNAPP := 1.001                   ## „stärker als die Wache“ (E > F) als Mindestheer

## Ziele, die jeden Tag etwas einbringen; alles andere zahlt einmal.
const EINKOMMEN_ARTEN := ["AdvMapMine", "AdvMapAbanMine", "AdvMapDwarvenWarren", "AdvMapDwelling", "AdvMapTown"]
## Ziele, die morgen woanders stehen: Der Plan nimmt sie heute oder gar nicht.
const BEWEGLICH := ["AdvMapHero", "Karawane"]
## Wer plant. Sammler und Versorger nehmen nur im kleinen Umkreis Ziele an (R141), ihnen hilft keine Tagesfolge.
const ROLLEN := ["", "kommandant"]


# ---------------------------------------------------------------- Einstieg
## Der Einstieg der Zielwahl. `tauglich`: die zugelassenen Ziele der Sicht; `zu_stark`: was nur am Kampf scheiterte (nach dem
## Abholen vielleicht schlagbar); `bewertet`: ihre Rangliste (`Rules_KI._ziele_ordnen`).
## `wege_holen` (auswahl: Array) -> Dictionary, siehe `aufgabe`; gerufen nur, wenn wirklich gerechnet wird. {} = keine Wege, kein Plan.
## `reserviert`: [[x, y, Plantag], …] der übrigen Helden. `plan`: das Ergebnis des vorigen Aufrufs im selben Heldenzug, sonst {}.
## {bewertet: die Rangliste mit dem Planziel vorn, plan: {} oder {weg: [[x, y], …], tag: [Plantag], heer: [Heer vor dem Besuch],
##  gewinn, treu: hält er das Vortagsziel gegen einen knapp besseren Plan?}}
static func waehlen(sicht: Dictionary, tauglich: Array, zu_stark: Array, bewertet: Array, wege_holen: Callable,
		reserviert: Array = [], plan: Dictionary = {}, verteiler := Callable(), alle := false) -> Dictionary:
	if bewertet.is_empty() or schweigt(bewertet[0]): return {"bewertet": bewertet, "plan": {}}
	var held: Dictionary = sicht.held
	var offen := tauglich
	if not reserviert.is_empty():
		offen = ohne_reservierte(tauglich, reserviert, held)
		bewertet = bewertet.filter(func(b): return offen.has(b.z))
		if bewertet.is_empty():            # in dieser Suchwelle ist alles vergeben: weitersehen, was sonst noch lohnt
			bewertet = Rules_KI._ziele_ordnen(offen, held.get("altes_ziel", null), null, held.get("altes_paar", null))
			if bewertet.is_empty(): return {"bewertet": [], "plan": {}}
	if not alle and not ROLLEN.has(str(held.get("rolle", ""))): return {"bewertet": bewertet, "plan": {}}
	plan = folgen(plan, sicht, offen)
	if plan.is_empty():
		var wahl := auswahl(offen, ohne_reservierte(zu_stark, reserviert, held))
		var wege: Dictionary = wege_holen.call(wahl)
		if wege.is_empty(): return {"bewertet": bewertet, "plan": {}}
		plan = planen(aufgabe(sicht, wahl, wege, verteiler), wahl, held.get("altes_ziel", null), verteiler)
		if plan.is_empty(): return {"bewertet": bewertet, "plan": {}}
	return {"bewertet": vorziehen(bewertet, _ziel_auf(offen, plan.weg[0])), "plan": plan}


## Steht an der Spitze etwas, das mehr ist als eine Frage der Reihenfolge? Dann entscheidet die Zielwahl allein.
static func schweigt(erstes: Dictionary) -> bool:
	return bool(erstes.zwang) or int(erstes.klasse) != 0 or bool(erstes.z.get("verteidigen", false)) or erstes.z.has("plan")


## Der Plan vom vorigen Besuch desselben Tages, um Erledigtes gekürzt; {} wenn neu zu rechnen ist. Erledigt ist, was die Sicht als
## vergeben führt (die Partie trägt jedes Ziel ein, das der Held heute anläuft).
static func folgen(plan: Dictionary, sicht: Dictionary, offen: Array) -> Dictionary:
	if plan.is_empty(): return {}
	var vergeben: Array = Array(sicht.get("vergeben", []))
	var ab := 0
	while ab < plan.weg.size() and vergeben.has(plan.weg[ab]): ab += 1
	if ab >= plan.weg.size() or _ziel_auf(offen, plan.weg[ab]).is_empty(): return {}
	if staerke(sicht) < HEER_TOLERANZ * float(plan.heer[ab]): return {}
	return {"weg": plan.weg.slice(ab), "tag": plan.tag.slice(ab), "heer": plan.heer.slice(ab), "gewinn": plan.gewinn, "treu": plan.treu}


## Die Ziele ohne die, an denen ein anderer eigener Held nicht später ist. Wer heute schon dort sein kann, nimmt sie dem weg, der
## erst morgen kommt -- sonst bliebe der Haufen neben dem Sammler für den fernen Kommandanten liegen.
static func ohne_reservierte(ziele: Array, reserviert: Array, held: Dictionary) -> Array:
	if reserviert.is_empty(): return ziele
	var mp := int(held.get("mp", 0))
	return ziele.filter(func(z):
		var t := Array(z.get("tile", []))
		var heute := int(z.get("kosten", 0)) <= mp
		for r in reserviert:
			if r[0] == t[0] and r[1] == t[1] and (int(r[2]) <= 0 or not heute): return false
		return true)


## Was die übrigen Helden auslassen sollen: [[x, y, Plantag], …] bis RESERVIERT_TAGE.
static func reservierungen(plan: Dictionary) -> Array:
	var aus: Array = []
	for i in Array(plan.get("weg", [])).size():
		if int(plan.tag[i]) <= RESERVIERT_TAGE: aus.append([plan.weg[i][0], plan.weg[i][1], int(plan.tag[i])])
	return aus


## Das Planziel an die Spitze der Rangliste; die übrigen behalten ihre Ordnung. Lag es jenseits der Suchwelle (R102), bekommt es
## einen Eintrag wie aus `Rules_KI._ziele_ordnen`, ohne Zufall.
static func vorziehen(bewertet: Array, z: Dictionary) -> Array:
	if z.is_empty(): return bewertet
	var vorn: Dictionary = {}
	var rest: Array = []
	for b in bewertet:
		if vorn.is_empty() and Array(b.z.get("tile", [])) == Array(z.get("tile", [])) and b.z.get("art") == z.get("art"): vorn = b
		else: rest.append(b)
	if vorn.is_empty():
		var klasse := Rules_KI.zielklasse(z)
		var paar: Array = [klasse, 0.0]
		var nutzen := Rules_KI._ziel_schaetzen(z, null, null, klasse, paar)
		vorn = {"z": z, "nutzen": nutzen, "klasse": klasse, "zwang": false, "kosten": int(z.get("kosten", 0)), "paar": paar}
	return [vorn] + rest


static func _ziel_auf(ziele: Array, feld: Array) -> Dictionary:
	for z in ziele:
		if Array(z.get("tile", [])) == feld: return z
	return {}


## E der Kampfschätzung (R154), dieselbe Rechnung wie in `Rules_KI._karte_planen`.
static func staerke(sicht: Dictionary) -> float:
	return Rules_KI_Wert.armee_wert(Array(sicht.held.get("armee", [])), Dictionary(sicht.get("kreaturen", {}))) * _stufe(sicht)


static func _stufe(sicht: Dictionary) -> float:
	return Rules_KI_Wert.stufenfaktor(int(sicht.held.get("stufe", 1)))


# ---------------------------------------------------------------- Ziele
## Worüber geplant wird: [{z, erster: darf heute der erste Besuch sein}], nach Wegkosten, dann Feld. Gefährliche Ziele (Klasse < 0)
## fehlen. Ein Neutraler bleibt auch ohne eigenen Wert dabei: Hinter ihm kann etwas liegen. Steht ein Feld doppelt (Held in der
## Stadt), gilt der erste Eintrag der Sicht -- wie beim Vergeben zählt das Feld.
static func auswahl(tauglich: Array, zu_stark: Array) -> Array:
	var alle: Array = []
	var felder := {}
	for liste in [tauglich, zu_stark]:
		for z in liste:
			var feld := str(Array(z.get("tile", [])))
			if felder.has(feld) or Rules_KI.zielklasse(z) < 0: continue
			if wert(z) <= 0.0 and str(z.get("art", "")) != "AdvMapMonster": continue
			felder[feld] = true
			alle.append({"z": z, "erster": is_same(liste, tauglich)})
	alle.sort_custom(func(a, b):
		var ka := int(a.z.get("kosten", 0))
		var kb := int(b.z.get("kosten", 0))
		if ka != kb: return ka < kb
		if a.z.tile[1] != b.z.tile[1]: return a.z.tile[1] < b.z.tile[1]
		return a.z.tile[0] < b.z.tile[0])
	var aus: Array = []
	for i in alle.size():
		if (i < ZIELE or holt(alle[i].z)) and aus.size() < Planer.ZIELE_MAX: aus.append(alle[i])
	return aus


## Der Wert in Punkten, wie ihn die Zielwahl schätzt (R104: samt Bedrohung und Attraktor), ohne ihren Zufall.
static func wert(z: Dictionary) -> float:
	var w := float(z.get("wert", 0.0))
	if z.has("bedrohung"): w = Rules_KI.zielwert_mit_bedrohung(w, float(z.bedrohung))
	return w + Rules_KI.attraktor_wert(int(z.get("attraktor", 0)))


## Bringt der Besuch dem Helden Heer? (Garnison der eigenen Stadt, das Heer eines eigenen Helden; das Treffen des Versorgers nicht.)
static func holt(z: Dictionary) -> bool:
	return bool(z.get("abholen", false)) or str(z.get("art", "")) == "holen"


## Welches Heer der Held haben muss, um den Kampf um `z` anzunehmen -- die Annahmeregeln der Zielwahl nach E aufgelöst:
## s ≥ u heißt E ≥ F / √(1 − u²) (R105, u = 0,75 oder die Schwelle der Makro-Regel); gedämpft (I-815) und gegen Helden (I-725)
## genügt E > F. Lehnte der Zusatz `kampf_rechnen` ab, was die Schätzung annimmt, dann erst oberhalb seines Bandes (I-915).
static func mindestheer(sicht: Dictionary, z: Dictionary, eigene: float, angenommen: bool) -> float:
	var f := float(z.get("gefahr", 0.0))
	if f <= 0.0: return 0.0
	var m := f * KNAPP
	var art := str(z.get("art", ""))
	if art != "AdvMapHero":
		var makro := Array(sicht.get("makro", []))
		var tag := int(sicht.get("tag", 1))
		var stufe := int(sicht.held.get("stufe", 1))
		var u := Rules_KI.makro_ueberleben(makro, tag, art, stufe, eigene, f)
		if not angenommen and Rules_KI.kampf_annehmen_makro(makro, tag, art, stufe, eigene, f, bool(z.get("gedaempft", false))):
			u = Rules_KI.KAMPF_RECHNEN_BIS
		elif bool(z.get("gedaempft", false)) and Rules_KI.makro_regel(makro, tag, art, stufe, eigene, f).is_empty():
			u = 0.0
		m = maxf(m, f * (Rules_KI.VERLUSTFREI_AB if u >= 1.0 else minf(Rules_KI.VERLUSTFREI_AB, 1.0 / sqrt(1.0 - u * u))))
	return minf(m, eigene) if angenommen else m


# ---------------------------------------------------------------- Aufgabe
## Die Planungsaufgabe. `wege`:
##   {"tages_mp": int, "welle": Wege.Welle vom Helden (null: hier gerechnet), "auftrag": Wege.Auftrag (Merkmale und Kosten; Start und Budget setzt die
##    Regel), "felder": [PackedInt32Array] Besuchsfelder je Ziel der Auswahl, "zonen": {Feldindex: [x, y] der Wache},
##    "eingang": [[x, y] der Wache am Eingang oder null] je Ziel (optional)}
## oder fertig gerechnet {"tages_mp", "kosten", "sperre"} in der Form der Aufgabe (`Planer.Aufgabe`).
##
## Die Uhr: Ankunft mit genau 0 Restpunkten zählt im Spiel noch heute, im Kern gehört die volle Tagesbewegung zum nächsten Tag --
## deshalb beginnt der Plan einen halben Punkt früher. Reste am Tagesende verfallen im Plan nicht (Näherung).
static func aufgabe(sicht: Dictionary, wahl: Array, wege: Dictionary, verteiler := Callable()) -> Planer.Aufgabe:
	var a := Planer.Aufgabe.new()
	var eigene := staerke(sicht)
	a.n = wahl.size()
	a.tagesbewegung = float(maxi(1, int(wege.tages_mp)))
	a.start_zeit = a.tagesbewegung - float(int(sicht.held.get("mp", 0))) - 0.5
	a.start_heer = eigene
	a.ende = a.tagesbewegung * float(TAGE)
	a.zahltage = TAGE
	a.verlust = Planer.VERLUST_SCHEIN
	a.heer_gewicht = Rules_KI_Wert.ARMEE_PUNKTE / _stufe(sicht)
	for e in wahl:
		var z: Dictionary = e.z
		var w := wert(z)
		var v := SCHWUND_EINKOMMEN if EINKOMMEN_ARTEN.has(str(z.get("art", ""))) else SCHWUND_EINMAL
		if holt(z):
			a.zuwachs.append(w / a.heer_gewicht)
			a.einmal.append(-HOLEN_ABZUG * w)
			a.je_tag.append(0.0)
		else:                                          # zusammen Wert · (1 − v · Plantag)
			a.zuwachs.append(0.0)
			a.einmal.append(w * (1.0 - v * float(TAGE - 1)))
			a.je_tag.append(w * v)
		a.wache.append(float(z.get("gefahr", 0.0)))
		a.mindest.append(mindestheer(sicht, z, eigene, bool(e.erster)))
		a.frist.append(a.tagesbewegung if BEWEGLICH.has(str(z.get("art", ""))) else INF)
		a.erste.append(1 if bool(e.erster) else 0)
	if wege.has("kosten"):
		a.kosten = wege.kosten
		a.sperre = wege.get("sperre", PackedByteArray())
	else:
		_wege_eintragen(a, wahl, wege, verteiler)
	return a


## Kosten und Sperren aller Paare: eine Welle je Ziel von dem Feld aus, auf dem der Held es besucht. Vom Helden selbst gelten die
## Wegkosten der Sicht. Führt ein Weg durch die Zone einer anderen Wache, muss die vorher fallen (`sperre`); bei mehr als einer,
## oder wenn sie nicht unter den Zielen ist, gibt es den Weg nicht.
static func _wege_eintragen(a: Planer.Aufgabe, wahl: Array, wege: Dictionary, verteiler: Callable) -> void:
	var q := a.n + 1
	var ort_von := {}
	for i in a.n: ort_von[Array(wahl[i].z.tile)] = i + 1
	var zonen: Dictionary = wege.zonen
	var eingang: Array = wege.get("eingang", [])
	var zeilen: Array = []                             # je Auftrag nur sein Platz: [Kosten, Sperren]
	zeilen.resize(q)
	var held_welle: Wege.Welle = wege.welle
	if held_welle == null:                             # die Welle vom Helden, mit den Merkmalen des Auftrags; sie wählt auch die
		var r0 := _auftrag_ab(wege.auftrag, wege.auftrag.start, int(a.ende))    # Besuchsfelder, von denen die übrigen ausgehen
		Wege.rechnen(r0)
		held_welle = r0.welle
	var f := func(von: int) -> void:
		var w: Wege.Welle = held_welle
		if von > 0:
			var start := bestes_feld(held_welle, wege.auftrag.feld, wege.felder[von - 1])
			if start < 0:
				w = null
			else:
				var r := _auftrag_ab(wege.auftrag, start, int(a.ende))
				Wege.rechnen(r)
				w = r.welle
		zeilen[von] = _zeile(w, wahl, wege, ort_von, zonen, eingang, von)
	if verteiler.is_valid() and q > 1:
		verteiler.call(q, f)
	else:
		for von in q: f.call(von)
	for z in zeilen:
		a.kosten.append_array(z[0])
		a.sperre.append_array(z[1])


static func _zeile(w: Wege.Welle, wahl: Array, wege: Dictionary, ort_von: Dictionary, zonen: Dictionary, eingang: Array, von: int) -> Array:
	var kosten := PackedFloat64Array([INF])            # zurück zum Start führt kein Plan
	var sperre := PackedByteArray([0])
	var merkmale: PackedByteArray = wege.auftrag.feld
	for i in wahl.size():
		var k := INF
		var s := 0
		var felder: PackedInt32Array = wege.felder[i]
		if von == 0 and felder.is_empty():                # ohne Besuchsfelder (Graben, Tor der anderen Etage): Kosten der Sicht
			kosten.append(float(int(wahl[i].z.get("kosten", 0))))
			sperre.append(0)
			continue
		var feld := bestes_feld(w, merkmale, felder) if w != null and i + 1 != von else -1
		if feld >= 0:
			s = wache_am_weg(w, merkmale, feld, zonen, ort_von, i + 1, von)
			if i < eingang.size() and eingang[i] != null:
				var e := int(ort_von.get(Array(eingang[i]), -1))
				if e < 0 or (s > 0 and s != e): s = -1
				elif s == 0: s = e
			if s >= 0:
				k = float(int(wahl[i].z.kosten)) if von == 0 else (0.0 if feld == w.start else float(w.wert[feld] & Wege.PUNKTE))
		kosten.append(k)
		sperre.append(maxi(0, s))
	return [kosten, sperre]


## Das Besuchsfeld, das die Wegsuche wählt (wie HeroController.ziel_index), −1 ohne Weg. Die eigene Zone des Zielfelds zählt nicht.
static func bestes_feld(w: Wege.Welle, merkmale: PackedByteArray, felder: PackedInt32Array) -> int:
	var best := -1
	var best_s := 0
	if w == null or w.wert.is_empty(): return -1
	for i in felder:
		if i == w.start: return i
		var s := w.wert[i]
		if s == Wege.UNERREICHT: continue
		if merkmale[i] & Wege.ZONE: s -= 1 << (Wege.STUFE + 1)
		if best < 0 or s < best_s:
			best = i
			best_s = s
	return best


## Der Ort der einen Wache, deren Zone der Weg nach `feld` berührt (außer der des Ziels und des Orts, von dem er kommt), 0 ohne,
## −1 bei mehreren oder einer, die kein Ziel ist.
static func wache_am_weg(w: Wege.Welle, merkmale: PackedByteArray, feld: int, zonen: Dictionary, ort_von: Dictionary, ziel: int, von: int) -> int:
	if feld == w.start or w.wert[feld] >> (Wege.STUFE + 1) == 0: return 0
	var gefunden := 0
	var i := feld
	while i != w.start and i >= 0:
		if merkmale[i] & Wege.ZONE:
			var o := int(ort_von.get(zonen[i], -1)) if zonen.has(i) else -1
			if o < 0: return -1
			if o != ziel and o != von:
				if gefunden != 0 and gefunden != o: return -1
				gefunden = o
		i = w.von[i]
	return gefunden


static func _auftrag_ab(v: Wege.Auftrag, start: int, budget: int) -> Wege.Auftrag:
	var r := Wege.Auftrag.new()
	r.feld = v.feld
	r.boden = v.boden
	r.gerade = v.gerade
	r.diagonal = v.diagonal
	r.breite = v.breite
	r.hoehe = v.hoehe
	r.quer = v.quer
	r.luft = v.luft
	r.start = start
	r.budget = budget
	return r


# ---------------------------------------------------------------- Plan
## Der Plan als Felder der Karte (Form: `waehlen`), {} wenn kein Besuch den Stand verbessert. `altes` ([x, y] oder null): das
## Vortagsziel. Beginnt der beste Plan anders, rechnet ein zweiter mit ihm als erstem Besuch; er gilt, solange der beste nicht um
## mehr als TREUE gewinnt -- sonst kippte das Ziel mit jeder kleinen Änderung der Lage, und der Held pendelte.
static func planen(a: Planer.Aufgabe, wahl: Array, altes = null, verteiler := Callable()) -> Dictionary:
	var p := Planer.planen(a, {}, verteiler)
	if p.weg.is_empty() or float(p.gewinn) <= 0.0: return {}
	var treu := false
	var o := 0
	if altes != null:
		for i in wahl.size():
			if bool(wahl[i].erster) and Array(wahl[i].z.tile) == Array(altes): o = i + 1
	if o > 0 and p.weg[0] != o:
		var b := a.ab(a.start_ort, a.start_zeit, a.start_heer, a.besucht)
		b.erste.resize(a.n)
		b.erste[o - 1] = 1
		var p2 := Planer.planen(b, {}, verteiler)
		if not p2.weg.is_empty() and float(p2.gewinn) > 0.0 and float(p.gewinn) <= float(p2.gewinn) * TREUE:
			p = p2
			treu = true
	var lage := Planer.nachspielen(a, p.weg)
	var aus := {"weg": [], "tag": [], "heer": [], "gewinn": float(p.gewinn), "treu": treu}
	for i in p.weg.size():
		aus.weg.append(Array(wahl[p.weg[i] - 1].z.tile).duplicate())
		aus.tag.append(a.tag(lage.zeit[i + 1]))
		aus.heer.append(float(lage.heer[i]))
	return aus
