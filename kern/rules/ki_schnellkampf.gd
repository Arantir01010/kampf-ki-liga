## Rules_KI_Schnellkampf – einen Kampf ausrechnen, ohne ihn zu zeigen.
##
## Das ist die **Bewertungsfunktion der Karten-KI**. Ohne sie muss eine KI raten,
## was ein Kampf kostet; mit ihr kann sie es ausrechnen. Genau das ist der Vorteil,
## den wir gegenüber einer KI haben, die von außen gegen eine geschlossene EXE
## arbeitet (siehe `07_gameKI/README.md` §6).
##
## Zwei Stufen, weil die Karten-KI beides braucht:
##
## 1. **`schaetzung()`** – sofort, aus zwei Armeewerten. Für die vielen Fälle, in
##    denen nur „lohnt sich das überhaupt?" zu beantworten ist. So entscheidet auch
##    das Original Kämpfe zwischen zwei Computerspielern
##    (`40_wirtschaft_stadt_ki.md` §7.3 **[Fan-Messung]**).
## 2. **`kampf()`** – die volle Simulation: ATB-Reihenfolge, Bewegung, Schuss,
##    Nahkampf mit Vergeltung, Held, Glück und Moral. Beide Seiten spielen mit
##    `Rules_KI_Kampf`. Für die wenigen Entscheidungen, an denen wirklich etwas hängt.
##
## **Seit K-010 rechnet das der Regelkern.** Diese Datei stellt nur noch auf und
## reicht die Entscheidungsregel hinein; Raster, Erreichbarkeit, Vergeltung und
## Schadenskette kommen aus `Rules_Kampf` — dieselben, mit denen auch der
## sichtbare Kampf läuft. Vorher stand das hier ein zweites Mal und konnte vom
## Kampfbildschirm abweichen (KOL-001).
##
## **Was weiterhin vereinfacht ist** (jeweils **[Annahme]**): keine Taktikphase. Seit K-830 würfelt `opts.arena` die
## Hindernisse der Arena wie die Szene; ohne Arena (Tests, Lernumgebung) bleibt das Feld frei. Seit K-480 rechnet `opts.belagerung` (wie
## Partie.belagerung_fuer) Mauern, Tor, Graben, Türme, Katapult und Wachposten über den Kern. Wie weit das trägt, misst
## `tests/probe_schnellkampf.gd` gegen den ausgespielten Kampf nach. Seit I-060
## handelt ein übergebener Held (`held_a`/`held_b`) selbst: Zauber und Heldenangriff
## über `Rules_KI_Kampf.held_wahl` im Kern (`Rules_Kampf.ausspielen`); `held_handelt:
## false` schaltet das ab, `max_stufe` begrenzt die Zauberstufe (MaxSpellLevelToCast).
class_name Rules_KI_Schnellkampf
extends RefCounted

const MAX_AKTIONEN := 600          ## Reißleine gegen Pattsituationen
const Kampfarenen := preload("res://rules/kampfarenen.gd")   # K-830: Hindernisvorlagen der Arena


# ====================================================== 1. Sofortschätzung
## Ausgang und Verluste aus zwei Armeewerten, ohne einen Zug zu rechnen.
##
## Modell: **Lanchesters Quadratgesetz.** Zwei Armeen, die sich gleichzeitig
## beschießen, hinterlassen dem Sieger die Reststärke R mit R² = A² − B². Daraus
## folgt für das Stärkeverhältnis v = A/B der überlebende Anteil √(1 − 1/v²):
## bei Gleichstand bleibt nichts, bei doppelter Übermacht 87 %, bei dreifacher 94 %.
##
## Das ist **[Annahme]** – Heroes V ist kein Lanchester-Gefecht, es zieht
## abwechselnd. Aber es ist ein benanntes Modell mit dem richtigen Verlauf, und
## `tests/probe_schnellkampf.gd` misst nach, wie weit es von der Simulation abweicht.
static func schaetzung(wert_a: float, wert_b: float) -> Dictionary:
	if wert_a <= 0.0 and wert_b <= 0.0:
		return {"sieger": -1, "rest_anteil": 0.0, "verhaeltnis": 1.0}
	var sieger := 0 if wert_a >= wert_b else 1
	var stark: float = maxf(wert_a, wert_b)
	var schwach: float = minf(wert_a, wert_b)
	var v := Rules_KI_Wert.relative_staerke(stark, schwach)
	var rest := 0.0 if v <= 1.0 else sqrt(1.0 - 1.0 / (v * v))
	return {"sieger": sieger, "rest_anteil": rest, "verhaeltnis": v,
		"rest_wert": stark * rest}


# ====================================================== 1b. Scheinkampf des Originals
## I-845: Kämpfe ohne Menschen spielt das Original nicht aus – es rechnet einen Scheinkampf („AI Army with … receives
## fake combat auto damage“) [Exe: FUN_00d1d2b0 → FUN_00d1d2d0, Formel FUN_00c15a80; bestätigt: R-945, Bauern auf die
## Kreatur genau]:
## - Stärke je Seite nach R154 (`Rules_KI_Wert.staerke`, mit dem Stufenfaktor des Helden; Neutrale ohne Helden: 1).
## - |A − B| ≤ 1: Unentschieden, beide Armeen fallen [Exe: 0xd1d3b8; Deutung: vslot 0x124 auf beiden].
## - Sonst verliert der Schwächere alles; der Sieger behält s = √(W² − L²) / W (1 ab zehnfacher Überlegenheit), gedämpft
##   s′ = 1 − 0,25 · (1 − s), wenn der Angreifer siegt und kein Mensch das Feld des Verteidigers aufgedeckt hat
##   (`gedaempft`, FUN_00a47800).
## - Je Stapel des Siegers Schaden ⌊Lebenspunkte · (1 − s)⌋, neue Zahl ⌈Rest / LP je Kreatur⌉ – bei voller Gesundheit
##   n − ⌊n · (1 − s)⌋, nie unter 1 (für s > 0). Kriegsmaschinen des Siegers überstehen ihn [Exe: 0xd1d81b–0xd1d8e4;
##   Maschinen Deutung].
## Liefert dieselben Schlüssel wie `kampf()` (sieger, ueberlebende, verluste, maschinen, runden), dazu `anteil` (s)
## und `unentschieden`. Seite 0 ist der Angreifer.
static func scheinkampf(armee_a: Array, armee_b: Array, kreaturen: Dictionary, stufe_a: int = 1, stufe_b: int = 0,
		gedaempft: bool = false) -> Dictionary:
	var a := Rules_KI_Wert.staerke(armee_a, kreaturen, stufe_a)
	var b := Rules_KI_Wert.staerke(armee_b, kreaturen, stufe_b)
	var alle_a := _volle_stapel(armee_a)
	var alle_b := _volle_stapel(armee_b)
	if absf(a - b) <= 1.0:
		return {"sieger": -1, "unentschieden": true, "anteil": 0.0, "ueberlebende": {0: [], 1: []},
			"verluste": {0: alle_a, 1: alle_b}, "maschinen": {}, "runden": 0}
	var sieger := 0 if a > b else 1
	var s := Rules_KI.ueberlebensanteil(maxf(a, b), minf(a, b))
	if gedaempft and sieger == 0:
		s = 1.0 - 0.25 * (1.0 - s)
	var rest: Array = []
	var weg: Array = []
	for st in (alle_a if sieger == 0 else alle_b):
		var hp := maxi(1, int(kreaturen.get(st.key, {}).get("Health", 1)))
		var lp: int = int(st.count) * hp
		# Bei s = 0,8 genau (60 gegen 100, 120 gegen 100 bei Stufe 13) nahm das Original 20 Bauern, nicht 19 -- in Gleitkomma
		# ist 1 − 0,8 knapp unter 0,2; der Zuschlag 1e-9 trifft die Messung [Annahme zur Rundung; Fan-Messung R-945].
		var schaden := int(float(lp) * (1.0 - s) + 1e-9)
		var n := int(ceil(float(lp - schaden) / float(hp)))
		rest.append({"key": st.key, "count": n})
		if n < int(st.count):
			weg.append({"key": st.key, "count": int(st.count) - n})
	var ueberlebende := {0: rest, 1: []} if sieger == 0 else {0: [], 1: rest}
	var verluste := {0: weg, 1: alle_b} if sieger == 0 else {0: alle_a, 1: weg}
	return {"sieger": sieger, "unentschieden": false, "anteil": s, "ueberlebende": ueberlebende,
		"verluste": verluste, "maschinen": {}, "runden": 0}


static func _volle_stapel(armee: Array) -> Array:
	var aus: Array = []
	for x in armee:
		var st := Rules_Armeestapel.von(x)
		if st.count > 0:
			aus.append({"key": st.key, "count": st.count})
	return aus


# ====================================================== 2. Volle Simulation
## Entscheidungsregel je Seite. Damit ist der Simulator zugleich Prüfstand:
##   "wert"          – `Rules_KI_Kampf.wahl` (das Spielverhalten)
##   "gierig"        – die alte Regel vor Runde 19 (`wahl_gierig`)
##   "gesucht"       – wie "wert", mit den Stellschrauben aus `data/ki_gesucht.json` (L-090)
##   "ohne_schuetzenhalt" – wie "wert", aber ohne K-969 (Nahkämpfer rücken neben schießenden Schützen heran)
##   "ohne_schonung" – wie "wert", aber der Modus ist auf `normal` festgenagelt,
##                     das Truppenschonen also abgeschaltet. So hat MMH5.5 es
##                     gehalten (siehe `07_gameKI/20_fremde_ki_parameter.md`).


## Einen Kampf ausrechnen.
##
## `armee_a`/`armee_b`: [{key, count}] wie überall im Port (Angreifer, Verteidiger).
## `opts`: {seed: int, ki_a, ki_b: Regelname, schwierigkeit: String,
##          held_a, held_b: Heldendatensatz (GameData.hero) – Angriff, Verteidigung und
##          Fertigkeiten wirken dann über den Kern wie im sichtbaren Kampf (U-240),
##          arena: Kennung wie setup.arena, hindernis_saat: int (K-830; ohne die Saat des Kampfs)}
static func kampf(armee_a: Array, armee_b: Array, kreaturen: Dictionary,
		opts: Dictionary = {}) -> Dictionary:
	var g := stellen(armee_a, armee_b, kreaturen, opts)
	# R-490: Kampfskript einer Kampagnenkarte -- `skript_fabrik(kampf)` hängt den Beobachter an den Kern (der Kern kennt
	# die Lua-Maschine nicht, INV-2); nach dem Kampf wird er abgebaut.
	var fabrik = opts.get("skript_fabrik", Callable())
	if fabrik is Callable and fabrik.is_valid(): fabrik.call(g.kampf)
	var erg: Dictionary = g.kampf.ausspielen(g.entscheider, g.rng, MAX_AKTIONEN, g.held_entscheider)
	# K-940: auf Wunsch das Ergebnis wie die Szene (`Rules_Kampf.szene_ergebnis`: Erfahrung aus dem Verlustbuch,
	# Nekromantie mit den Stapeln des Kerns) -- `opts.szene_ergebnis = {xp_mult, umfeld}`; reine Daten in `erg.szene`.
	var se = opts.get("szene_ergebnis")
	if se is Dictionary:
		var aus: Dictionary = g.kampf.szene_ausgang(erg)
		var umfeld = (se as Dictionary).get("umfeld", {})
		erg["szene"] = g.kampf.szene_ergebnis(str(aus.get("ausgang", Rules_Flucht.NIEDERLAGE)), float(se.get("xp_mult", 1.0)),
			umfeld if umfeld is Dictionary else {})
	if g.kampf.skript != null:
		erg["kampfskript"] = g.kampf.skript.bericht()
		g.kampf.skript.schliessen()
	return erg


## Den Kampf nur stellen (K-150): {kampf, rng, saat, entscheider, held_entscheider}. `kampf()` spielt ihn aus,
## `wiedergeben()` lässt ihn nach einem Protokoll laufen -- beide über denselben Aufbau, damit die Wiedergabe
## nicht einen anderen Kampf stellt als die Aufzeichnung. `opts.protokoll` (Rules_KampfProtokoll) zeichnet auf:
## Saat und Aufbau werden **vor** dem Aufstellen festgehalten, weil der Kampf die Heldendaten verändert (Mana).
static func stellen(armee_a: Array, armee_b: Array, kreaturen: Dictionary, opts: Dictionary = {}) -> Dictionary:
	var saat: int = int(opts.get("seed", 0)) if opts.has("seed") else randi()
	var rng := RandomNumberGenerator.new()
	rng.seed = saat
	var k := Rules_Kampf.new()
	# K-884: Kreaturenfähigkeiten der Partie (Original | Überarbeitet); ohne Angabe die Vorgabe (Rules_Faehigkeiten.ART_VORGABE)
	if opts.has("faehigkeiten_art"): k.faehigkeiten_art = Rules_Faehigkeiten.art(opts.faehigkeiten_art)
	var p = opts.get("protokoll", null)
	if p != null:
		var o := {}
		for schluessel in ["ki_a", "ki_b", "schwierigkeit", "held_a", "held_b", "held_handelt", "max_stufe", "max_stufe_je_seite", "gelaende", "webstuehle", "arena", "hindernis_saat", "faehigkeiten_art"]:
			if opts.has(schluessel): o[schluessel] = opts[schluessel]
		if k.port(): o["faehigkeiten_art"] = k.faehigkeiten_art     # K-884: auch aus der Vorgabe der Partie
		p.beginnen(saat, {"art": "schnellkampf", "armee_a": armee_a, "armee_b": armee_b, "opts": o})
		k.protokoll = p
	# K-480: Belagerung -- Mauern, Tor und Graben über denselben Kern wie der sichtbare Kampf (Rules_Belagerung).
	var bel = opts.get("belagerung", {})
	if bel is Dictionary and not (bel as Dictionary).is_empty():
		k.belagerung = Rules_Kampf.belagerung_aus(bel)
	k.feld_setzen(k.belagerung != null)
	k.graben_setzen()
	k.gelaende = str(opts.get("gelaende", ""))       # K-550: Heimatgelände
	k.woche = str(opts.get("woche", ""))             # K-920: Kampfwoche (TP, Verteidigung, Initiative, Moral, Glück)
	if opts.get("webstuehle") is Array: k.webstuehle = (opts.webstuehle as Array).duplicate()   # K-650: Chaosportale je Seite
	k.atb = Rules_ATB.new(rng)
	# K-830: Hindernisse wie die Szene (combat.gd `_place_obstacles`) -- dieselbe Vorlagenliste der Arena, ein eigener
	# Würfel (`hindernis_saat`, sonst die Saat des Kampfs; die Szene nimmt test.seed oder den Ort des Monsters), vor der
	# Aufstellung: Die Zeilen der Seite ohne Helden (K-820) und der Zweig „Schützenvorteil“ (K-840) hängen an ihnen.
	# Ohne `opts.arena` (Tests, Lernumgebung) bleibt das Feld frei [Annahme wie vor K-830].
	var arena := str(opts.get("arena", ""))
	if k.belagerung == null and arena != "":
		var h_rng := RandomNumberGenerator.new()
		h_rng.seed = int(opts.get("hindernis_saat", saat))
		for h in Rules_Kampf.hindernisse_wuerfeln(Kampfarenen.hindernis_vorlagen_der_arena(arena), h_rng, k.spalten, k.zeilen):
			for c in h.felder: k.hindernisse[c] = true
	# Helden (U-240, Schnellkampf des Spielers): der Kern liest sie für die Schadenskette und lässt sie seit I-060 selbst
	# handeln -- Zauber und Heldenangriff wie im Kampfbildschirm. K-830: in der Reihenfolge der Szene -- die Helden vor
	# der Aufstellung (die Merker der Autoaufstellung gelten nur für eine Seite mit Held, K-840), die Kriegsmaschinen
	# vor der Armee (die weicht ihnen aus, K-040; ihre Werte hängen am Helden, K-140: Balliste Schaden x (Angriff +
	# Wissen)), die Helden in der Initiativleiste nach den Stapeln. Ohne `held_a` (Tests, Lernumgebung) steht der
	# Angreifer wie die Szene ohne Helden: ohne Merker. Der Verteidiger ohne `held_b` sind die Neutralen.
	var mit_helden: bool = opts.has("held_a") or opts.has("held_b")
	if mit_helden:
		k.helden = {0: opts.get("held_a", null), 1: opts.get("held_b", null)}
		k.held_eff = {0: Rules_Modifiers.hero_effective(k.helden[0]), 1: Rules_Modifiers.hero_effective(k.helden[1])}
	# K-920: Eigenart der Stadt und Taverne der Belagerung vor den Armeen -- `armee_moral` liest sie (wie die Szene).
	k.stadt_bonus_setzen(Dictionary(opts.get("stadt_bonus", {})))
	if bel is Dictionary: k.taverne_setzen(bel)
	for seite in [0, 1]:
		if k.helden.get(seite) != null:
			k.maschinen_aufstellen(k.helden[seite], seite, k.held_eff.get(seite, {}))
	# I-865: `opts.teilen` = Seiten, deren Armee die KI vor dem Kampf über die freien Plätze teilt (Schützen gegen einen
	# schwachen Feind, Nahkampfsplitter gegen Schützenübermacht) -- die Seiten mit Held eines Nicht-Menschen; ohne die
	# Option bleibt alles wie bisher (Lernumgebung, Proben).
	var teilen: Array = Array(opts.get("teilen", []))
	if teilen.has(0) and k.helden.get(0) != null:
		armee_a = Rules_KI_Kampf.armee_teilen(armee_a, k.held_eff.get(0, {}), armee_b, k.held_eff.get(1, {}), kreaturen)
	if teilen.has(1) and k.helden.get(1) != null:
		armee_b = Rules_KI_Kampf.armee_teilen(armee_b, k.held_eff.get(1, {}), armee_a, k.held_eff.get(0, {}), kreaturen)
	# K-954: Port-Zusatz `koeder` (opts.koeder = [Seiten], Vorgabe leer) -- 1er-Splitter gegen Flieger und große Einzelkreaturen
	var koeder: Array = Array(opts.get("koeder", []))
	var koeder_a := koeder.has(0) and k.helden.get(0) != null
	var koeder_b := koeder.has(1) and k.helden.get(1) != null
	if koeder_a: armee_a = Rules_KI_Kampf.armee_koeder(armee_a, armee_b, kreaturen)
	if koeder_b: armee_b = Rules_KI_Kampf.armee_koeder(armee_b, armee_a, kreaturen)
	k.armeen_vorab = {0: armee_a.slice(0, 7), 1: armee_b.slice(0, 7)}   # K-840: die Merker brauchen den Gegner
	# K-890: mit der Grundmoral der Armee wie in der Szene (bis dahin 0) und der Herkunft wie setup.defender_herkunft
	k.armee_moral(k.aufstellen(armee_a, 0, kreaturen), 0)
	k.armee_moral(k.aufstellen(armee_b, 1, kreaturen, 0, str(opts.get("herkunft_b", ""))), 1)
	# K-920: weitere Armeen des Verteidigers (K-080: die Garnison neben dem Besucherhelden), wie `combat.gd` sie stellt --
	# mit eigener Herkunft und eigenem Anführer, der Held der Seite führt sie selbst, ohne Held führerlos.
	for g in Array(opts.get("zusatz", [])):
		var anf = g.get("held", null)
		var eigen: bool = anf != null and anf != k.helden.get(1)
		k.armee_moral(k.aufstellen(Array(g.get("armee", [])), 1, kreaturen, 0, str(g.get("herkunft", "")),
			anf if eigen else null, Rules_Modifiers.hero_effective(anf) if eigen else {}, anf == null), 1)
	# K-954: die Splitter in die vordere Spalte der Taktikphase, die Schützen bleiben hinten
	if koeder_a: k.ki_koeder_aufstellen(0)
	if koeder_b: k.ki_koeder_aufstellen(1)
	# I-925: `opts.ki_rueckzug` {Seite: {taverne, gold}} -- die Seiten, deren Rückzug die Kampf-KI entscheidet
	# (Rules_Kampf.ki_rueckzug); ohne die Option zieht sich niemand zurück (Tests, Lernumgebung, Proben, Menschen).
	var kr = opts.get("ki_rueckzug", {})
	if kr is Dictionary:
		for seite in [0, 1]:
			var e = kr.get(seite, kr.get(str(seite)))
			if e is Dictionary: k.ki_rueckzug[seite] = (e as Dictionary).duplicate()
	var held_entscheider := Callable()
	if mit_helden and bool(opts.get("held_handelt", true)):
		k.helden_aufstellen()
		# K-920: Duell 3x3 -- die wartenden Helden je Seite, Platz 0 ist der Held des Kampfes (wie `_dreier_einrichten`).
		var dr = opts.get("dreier", {})
		if dr is Dictionary:
			for seite in [0, 1]:
				var plaetze = dr.get(seite, dr.get(str(seite), []))
				if not (plaetze is Array) or plaetze.size() < 2: continue
				var liste: Array = plaetze.duplicate()
				var erster: Dictionary = Dictionary(liste[0]).duplicate()
				erster["held"] = k.helden[seite]
				liste[0] = erster
				k.dreier_setzen(seite, liste)
		var max_stufe := int(opts.get("max_stufe", 5))
		# K-180: `max_stufe_je_seite` {Seite: Stufe} -- „Magie in Schnellem Kampf“ aus: der Held des Menschen zaubert nicht
		var je_seite: Dictionary = opts.get("max_stufe_je_seite", {})
		held_entscheider = func(lage: Dictionary) -> Dictionary:
			lage["max_stufe"] = int(je_seite.get(int(lage.get("seite", -1)), max_stufe))
			return Rules_KI_Kampf.held_wahl(lage)
	# K-480: Wachposten, Taverne, Türme und Katapult -- was die Szene für eine Belagerung stellt.
	if k.belagerung != null:
		k.belagerung_einrichten(bel, opts.get("held_a", null), kreaturen)

	var politik := {0: str(opts.get("ki_a", "wert")), 1: str(opts.get("ki_b", "wert"))}
	# L-090: `param_a`/`param_b` (Stellschrauben von Rules_KI_Kampf) überstimmen die Regel der Seite --
	# so bewertet die Suche einen Kandidaten; die Namen löst `wahl_nach_regel` auf (auch "gesucht").
	var param := {0: opts.get("param_a", {}), 1: opts.get("param_b", {})}
	var entscheider := func(lage: Dictionary) -> Dictionary:
		var seite := int(Dictionary(lage.get("handelnder", {})).get("seite", 0))
		var pp = param[seite]
		if pp is Dictionary and not (pp as Dictionary).is_empty():
			return Rules_KI_Kampf.wahl(lage, pp)
		return Rules_KI_Kampf.wahl_nach_regel(str(politik[seite]), lage)
	return {"kampf": k, "rng": rng, "saat": saat, "entscheider": entscheider, "held_entscheider": held_entscheider}


## Ein aufgezeichnetes Protokoll kopflos abspielen (K-150): derselbe Aufbau, dieselbe Saat, die Entscheidungen aus
## dem Protokoll -- kein Entscheider wird gefragt. Liefert {ergebnis, zustand, treu, abweichungen}; `treu` heißt:
## jeder Eintrag traf auf den aufgezeichneten Akteur und Generatorzustand, und das Protokoll ist aufgebraucht.
## K-890: auch ein Protokoll der Kampfszene (art „darsteller“) -- siehe `_darsteller_wiedergeben`; `spur` (Array) nimmt die
## Züge des Kerns auf (Rules_Kampf.spur), zum Abgleich mit der Spur der Szene. K-930: `skript_fabrik(karte, datei)` liefert
## die Fabrik eines Kampfskripts (`KampfskriptWelt.fabrik`); der Kern kennt die Lua-Welt nicht (INV-2).
static func wiedergeben(p: Rules_KampfProtokoll, kreaturen: Dictionary, spur = null,
		skript_fabrik := Callable()) -> Dictionary:
	if p != null and str(p.aufbau.get("art", "")) == "darsteller": return _darsteller_wiedergeben(p, kreaturen, spur, skript_fabrik)
	if p == null or str(p.aufbau.get("art", "")) != "schnellkampf":
		return {"ergebnis": {}, "zustand": {}, "treu": false, "abweichungen": [{"nr": -1, "grund": "kein Schnellkampf-Protokoll"}]}
	p.zurueckspulen()
	var o: Dictionary = (p.aufbau.get("opts", {}) as Dictionary).duplicate(true)   # frische Helden je Lauf
	o["seed"] = p.saat
	var g := stellen(Array(p.aufbau.get("armee_a", [])).duplicate(true), Array(p.aufbau.get("armee_b", [])).duplicate(true), kreaturen, o)
	g.kampf.wiedergabe = p
	var erg: Dictionary = g.kampf.ausspielen(Callable(), g.rng, MAX_AKTIONEN, Callable())
	return {"ergebnis": erg, "zustand": g.kampf.zustand(), "treu": p.treu(), "abweichungen": p.abweichungen.duplicate(true),
		"kampf": g.kampf}   # T-960: der Kern nach dem Nachspiel (Helden danach)


## K-890: Ein Protokoll der Kampfszene (art „darsteller“) kopflos über den Kern abspielen. `stellen` baut den Kampf wie
## `combat.gd._ready`: Armeen, Helden und ihre Kriegsmaschinen, Arena mit der Saat der Hindernisse (K-830), Gelände,
## Chaosportale, Herkunft des Verteidigers. `ausspielen` nimmt die Entscheidungen aus dem Protokoll, auch die, die nur ein
## Mensch trifft (Balliste, Zelt, Rune, „auto“, Rückzug, Taktik). Was die Szene darüber hinaus aufbaut, stellt der Kern
## noch nicht wie sie (`darsteller_offen`, K-850) -- dann ist die Wiedergabe nicht treu, und die Abweichungen sagen, warum.
static func _darsteller_wiedergeben(p: Rules_KampfProtokoll, kreaturen: Dictionary, spur = null,
		skript_fabrik := Callable()) -> Dictionary:
	var setup: Dictionary = (p.aufbau.get("setup", {}) as Dictionary).duplicate(true)   # frische Helden je Lauf
	var o := {"seed": p.saat, "gelaende": str(setup.get("gelaende", "")), "herkunft_b": str(setup.get("defender_herkunft", ""))}
	var arena := str(p.aufbau.get("arena", p.meta.get("arena", setup.get("arena", ""))))
	if arena != "": o["arena"] = arena
	if p.aufbau.has("hindernis_saat"): o["hindernis_saat"] = int(p.aufbau.hindernis_saat)
	if setup.get("webstuehle") is Array: o["webstuehle"] = setup.webstuehle
	if setup.get("hero") is Dictionary: o["held_a"] = setup.hero
	if setup.get("defender_hero") is Dictionary: o["held_b"] = setup.defender_hero
	# K-920: Woche, Garnison, Eigenart der Stadt, Belagerung und Duell 3x3 wie `combat.gd._ready`
	o["woche"] = str(setup.get("week", ""))
	if setup.get("defender_zusatz") is Array: o["zusatz"] = setup.defender_zusatz
	if setup.get("stadt_bonus") is Dictionary: o["stadt_bonus"] = setup.stadt_bonus
	if setup.get("belagerung") is Dictionary and not (setup.belagerung as Dictionary).is_empty(): o["belagerung"] = setup.belagerung
	if setup.get("dreier") is Dictionary: o["dreier"] = setup.dreier
	p.zurueckspulen()
	var g := stellen(Array(setup.get("attacker", [])), Array(setup.get("defender", [])), kreaturen, o)
	# K-930: das Kampfskript der Szene (R-490) an derselben Stelle wie `combat.gd _kampfskript_einrichten` -- nach dem
	# Aufbau, vor dem Kampfbeginn; die Karte steht im Aufbau des Protokolls.
	var mit_skript := false
	var m = setup.get("monster")
	var skript_datei := str(m.get("kampfskript", "")) if m is Dictionary else ""
	if skript_datei != "" and skript_fabrik.is_valid() and str(p.aufbau.get("karte", "")) != "":
		var f = skript_fabrik.call(str(p.aufbau.karte), skript_datei)
		if f is Callable and (f as Callable).is_valid(): mit_skript = f.call(g.kampf) != null
	g.kampf.wiedergabe = p
	g.kampf.spur = spur
	var erg: Dictionary = g.kampf.ausspielen(Callable(), g.rng, MAX_AKTIONEN, Callable())
	if g.kampf.skript != null:
		erg["kampfskript"] = g.kampf.skript.bericht()
		g.kampf.skript.schliessen()
	var abw: Array = p.abweichungen.duplicate(true)
	var offen := darsteller_offen(setup, mit_skript)
	for teil in offen: abw.push_front({"nr": -1, "grund": "Aufbau der Szene noch nicht im Kern: " + teil})
	# T-960: der Kern nach dem Nachspiel -- für das Ergebnis der Szene (`szene_ergebnis`) und die Helden danach
	return {"ergebnis": erg, "zustand": g.kampf.zustand(), "treu": p.treu() and offen.is_empty(), "abweichungen": abw,
		"kampf": g.kampf}


## K-890: Was ein Szenenaufbau enthält, das `stellen` noch nicht wie `combat.gd` stellt (K-850). Seit K-920 stellt der Kern
## Belagerung, Duell 3x3, Garnison, Eigenart der Stadt und Kampfwoche wie die Szene; seit K-930 auch das Kampfskript --
## wenn der Aufrufer die Fabrik mitgibt und das Protokoll die Karte kennt (`mit_skript`).
static func darsteller_offen(setup: Dictionary, mit_skript: bool = false) -> Array:
	var aus: Array = []
	var m = setup.get("monster")
	if m is Dictionary and str(m.get("kampfskript", "")) != "" and not mit_skript: aus.append("kampfskript")
	return aus
