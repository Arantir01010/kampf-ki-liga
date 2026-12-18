## Ein Spieler: Besitz, Sichtbarkeit und der Weg in die Niederlage.
##
## Bis Runde 17 gab es nur ein Königreich (scripts/kingdom.gd, „Königreich von
## Spieler 1"). Für Hotseat und später für die KI braucht jeder Spieler dasselbe
## noch einmal — Ressourcen, Minen, Städte, Helden, eigenen Nebel. Diese Klasse
## hält das, was rein Zustand und Regel ist, und hängt an keiner Szene: so lässt
## sie sich kopflos testen (tests/run_tests.gd).
##
## Was NICHT hier steht: das Besuchen von Kartenobjekten, Dialoge, Modelle. Das
## bleibt in scripts/kingdom.gd, das je Spieler einmal erzeugt wird und seinen
## Zustand hier führt.
class_name Rules_Spieler
extends RefCounted

## Sichtweiten in Feldern.
##
## BASIS_SICHT und SPAEHEN stehen so in den Spieldaten (RPGStats.json:
## `BaseHeroLookRange = 12`, `Scouting_VisibilityIncrease = 4`,
## `DisguiseAndReckon_VisibilityIncrease = 12` für Lautloser Schleicher) —
## nachgeschlagen, nicht geschätzt.
##
## Für Städte und Minen steht in den Daten nichts. [Annahme]: Eine Stadt sieht
## etwas weiter als ein Held, eine Mine deutlich weniger. Wer bessere Zahlen
## findet, ändert sie hier an einer Stelle.
const BASIS_SICHT := 12          ## [Daten: RPGStats.BaseHeroLookRange]
const SPAEHEN_BONUS := 4         ## [Daten: RPGStats.Scouting_VisibilityIncrease]
const SCHLEICHER_BONUS := 12     ## [Daten: RPGStats.DisguiseAndReckon_VisibilityIncrease]
const STADT_SICHT := 14          ## [Annahme]
const MINE_SICHT := 4            ## [Annahme]

## Nebelzustand je Feld. Bewusst drei Stufen statt zwei: Heroes zeigt erkundetes
## Gelände weiter an, aber ohne die beweglichen Dinge darauf — wer einmal ein
## Tal gesehen hat, weiß wie es aussieht, aber nicht, wer gerade hindurchzieht.
enum { UNBEKANNT = 0, ERKUNDET = 1, SICHTBAR = 2 }

## Farbnamen der acht Plätze in der Reihenfolge der Original-Fahnen (team_red … team_tan) [Daten:
## texts/UI/AdventureScreen/EnemyTurnBox/color_1 … color_8; die Balken Player1 … Player8 derselben Box sind rot, blau,
## grün, gelb, orange, türkis, violett, braun]. Bis U-640 standen 6–8 als Annahme „Violett, Türkis, Beige“.
const FARBNAMEN := ["Rot", "Blau", "Grün", "Gelb", "Orange", "Türkis", "Violett", "Braun"]

var id := "PLAYER_1"                 ## wie in den Kartendaten (objects.json, PlayerID)
var nummer := 1                      ## 1..8
var farbe := Color(0.85, 0.1, 0.1)
var ist_mensch := true               ## false = KI-Spieler
## Spielstärke der KI (Rules_KI_Stufen.STAERKEN), "" = folgt der Schwierigkeit wie im
## Original. Getrennt von der Schwierigkeit, weil "wie gut die KI spielt" und "wie
## schwer das Spiel ist" zwei Dinge sind (07_gameKI/20_fremde_ki_parameter.md §1).
var spielstaerke := ""
var fraktion := "Haven"
## Anzeigename aus der Spieler-Einrichtung (U-010); leer = Farbname des Platzes, wie das Original
## seine Spieler nennt („Rot ist an der Reihe“, docs/ui/abgleich/README.md Nr. 18).
var name := ""
var ausgeschieden := false
## R-595: Team der Karte (map-info `plaetze[].team`), nur wenn die Karte eigene Teams führt (`teams` > 1); −1 = kein
## Team, jeder gegen jeden. Verbündet ist, wer dasselbe Team hat [Exe: FUN_00b46340 vergleicht die Teams zweier Spieler
## (CPlayer +0x1cc), unbestätigt].
var team := -1

var ressourcen := {"gold": 0, "wood": 0, "ore": 0, "mercury": 0, "crystal": 0, "sulfur": 0, "gem": 0}
var minen: Array = []                ## Kartenobjekte (Dictionaries) der eigenen Minen
var staedte: Array = []              ## Kartenobjekte der eigenen Städte
var helden: Array = []               ## alle Helden des Spielers (Dictionaries)
var held = null                      ## der gerade geführte Held, oder null
var armee: Array = []                ## Armee des geführten Helden
var offene_stufenaufstiege: Array = []   ## noch nicht gewählte Stufenaufstiege
## Helden in der Taverne (A-060): geflohen, kapituliert oder geschlagen -- mit Stufe,
## Fertigkeiten und (nach Kapitulation) ihrer Restarmee in `held["army"]`. Jede
## eigene Taverne bietet sie zum üblichen Preis wieder an (00_kompendium §2.10:
## "Besiegte Helden landen wieder in der Taverne").
var taverne: Array = []
## S-640: Das Wochenangebot der Tavernen gehört dem Spieler, nicht der Stadt -- Kartentaverne und alle seine
## Stadttavernen zeigen dieselben Helden mit derselben Armee [Aufnahme A2S2, 50_erkenntnisse.md Nr. 81]. Namen und
## die mit dem Angebot gewürfelte Startarmee je Name (nach der Fraktion des Helden); die eigenen Städte spiegeln die
## Namen in Rules_Town.tavern (Kingdom.taverne_angleichen).
var taverne_angebot: Array = []
## A-640: gekaufte Karten des Kartographen (Rules_Kartograph.LAND/WASSER/UNTERGRUND), je Art einmal je Spieler [Exe].
var karten_gekauft: Array = []
## A-970: aufgedeckte Zellen der Diebeshöhle ({Block-Kennung: bezahlte Zellen}), je Spieler [Annahme: nicht je Objekt].
var diebe_aufgedeckt: Dictionary = {}
var taverne_armeen: Dictionary = {}

## Warum Held, Armee und Stufenaufstiege hier liegen und nicht nur im GameData:
## Im Hotseat handelt immer nur einer. Das Autoload GameData führt deshalb den
## Zustand des GERADE aktiven Spielers, und scripts/partie.gd legt ihn bei der
## Übergabe hier ab und holt den des Nächsten hervor. So mussten Kampf, Stadt-
## und Heldenbildschirm nicht angefasst werden — sie sehen weiter genau einen
## Helden, nur eben den des Spielers, der am Zug ist.

## Tag, an dem die letzte Stadt verlorenging; -1 solange eine Stadt da ist.
## Daraus errechnet Rules_Runde die Frist bis zur Niederlage.
var ohne_stadt_seit := -1
## R-925: Hatte der Spieler je eine Stadt? Nur dann läuft nach dem Verlust der letzten die Wochenfrist -- ein Spieler,
## der ohne Stadt beginnt, scheidet im Original nicht aus (A2C2M1: Gottai nach 16 Tagen ohne je eine Stadt im Spiel
## [Fan-Messung: R-925, 07.10.2026]). Gesetzt von Rules_Runde (starten, fristen_pruefen).
var hatte_stadt := false
var schluessel: Array = []       # Farben der besuchten Schlüsselmeisterzelte (A-170), 1..8

## Logbuch (U-310): Verlauf der `partie.gd`-Meldungen (Kämpfe, Funde, Wochen), älteste zuerst --
## die Anzeige dreht auf „neueste zuerst". Anders als `Rules_Runde.ereignisse` (pro Zug geleert,
## Grundlage der Kurzmeldungen/„Streifen") bleibt das hier über die ganze Partie erhalten. Jede
## Meldung landet beim gerade aktiven Spieler (INV-7); im Hotseat also keine scharfe Trennung
## nach „wen betrifft es", aber auch kein Leck -- dieselbe Meldung stand schon im Streifen aller.
var logbuch: Array = []          # [{"tag": int, "text": String}]
## Missionsstatistik für die Ergebnistafel am Spielende (U-280, Rules_Statistik); geht mit sichern()/laden().
const Statistik := preload("res://rules/statistik.gd")
var statistik: Dictionary = Statistik.neu()

## Zieltraegheit der KI (I-250, R62): je Held (Name) das Kartenziel [x, y], das er zuletzt verfolgt
## hat -- Rules_KI zählt es anderthalbfach (SearchOldTargetMultiplier). Hier und nicht in der
## Partie, damit Szenenwechsel und Speichern es tragen.
var ki_ziele: Dictionary = {}
## I-685: Annäherungszähler der Bedrohungstafel (R106-Nachtrag R-635) -- {tag, vorher: {Schlüssel: {zaehler, weg}},
## heute: {…}}; der Stand von gestern trägt den Zähler über den Tag (scripts/partie.gd `_ki_annaeherung_heute`).
var ki_annaeherung: Dictionary = {}
## Minenkarussell (I-380): je Ort („x,y,Etage“) die Tage, an denen die KI dieses Spielers das Objekt dort genommen hat --
## Rules_KI jagt einem Ziel nicht nach, das sie binnen einer Woche schon zweimal genommen hat. Hier, damit es Szenenwechsel
## und Speichern trägt.
var ki_eroberungen: Dictionary = {}
## I-994: Welche Helden (Namen) die KI an diesem Tag schon gezogen hat -- {tag, helden: [Name]}. Greift einer einen
## Menschen an, der selbst verteidigt, wechselt die Szene; danach ziehen die übrigen weiter (Partie.zuege_fortsetzen).
## Hier, damit der Szenenwechsel es trägt.
var ki_gezogen: Dictionary = {}
## Dunkle Energie (R-310): was die Nekromanten dieses Spielers in dieser Woche schon für Erweckungen verbraucht haben.
## Der Vorrat gehört dem Spieler, allen Helden gemeinsam, und wird zu Wochenbeginn zurückgesetzt (20_helden_skills §4.5,
## 30_magie §9). Geführt wird der Verbrauch, nicht der Rest: Verfügbar ist der Wochenwert (Rules_Rassen.dunkle_energie_woche,
## gerechnet vom Königreich, das Helden und Städte kennt) weniger diesem Betrag. Geht mit sichern()/laden().
var energie_verbraucht := 0.0

## Nebel: Etage -> PackedByteArray der Größe breite*hoehe, Werte nach dem enum oben.
var nebel: Dictionary = {}
var breite := 0
var hoehe := 0


func _init(spieler_id: String = "PLAYER_1", spieler_nummer: int = 1) -> void:
	id = spieler_id
	nummer = spieler_nummer


# ------------------------------------------------------------------ Besitz
func hat_stadt() -> bool:
	return not staedte.is_empty()


func hat_helden() -> bool:
	return not helden.is_empty()


## Anzeigename in Protokoll und Meldungen. Eigene Namen sind noch nicht wählbar,
## deshalb der Platz. Eine Stelle für alle -- Runde und Partie schreiben sonst
## denselben Text zweimal und driften auseinander, sobald es Namen gibt.
func anzeige_name() -> String:
	return name if name != "" else farbname()

## Farbname des Platzes (1 = Rot …).
func farbname() -> String:
	return FARBNAMEN[(nummer - 1) % FARBNAMEN.size()]


## Lebt der Spieler noch mit? Ausgeschiedene werden bei der Zugreihenfolge
## übersprungen, zählen aber weiter in der Liste (für Farben, Protokoll, Statistik).
func lebt() -> bool:
	return not ausgeschieden


## A-920: das Team eines Platzes aus den Kartendaten (map-info). Haben die acht Plätze verschiedene Teamwerte
## (`teams_woertlich`), gilt der Wert des Platzes wörtlich, auch 0; −1 heißt kein Team. Gleiche Werte für alle heißen
## „keine Teams“: −1, jeder gegen jeden [Fan-Messung: A-920, 07.10.2026 -- A2C2M1 (0/0/0 aktiv, 1/−1 inaktiv):
## GetPlayerTeam 0/0/0, Treffen-Bildschirm zwischen Gottai und Hero1; A2C3M1 (alle 0): GetPlayerTeam 0/1/2]. Ältere
## Pakete ohne das Feld: nur bei `teams` > 1 (mehr als ein Team unter den aktiven Plätzen, R-595).
static func kartenteam(info: Dictionary, platz_team: int) -> int:
	if info.has("teams_woertlich"):
		return platz_team if bool(info.get("teams_woertlich", false)) else -1
	return platz_team if int(info.get("teams", 0)) > 1 else -1


## R-595: Verbündet heißt dasselbe Team; jeder ist sich selbst verbündet, wie im Original [Exe: FUN_00b46340, unbestätigt].
## Ohne Team (−1) nur mit sich selbst.
func verbuendet_mit(b: Rules_Spieler) -> bool:
	return b != null and (b == self or (team >= 0 and team == b.team))


# --------------------------------------------------------- Sichern und Laden
## Zustand für den Szenenwechsel.
##
## Kampf und Stadtbildschirm laden die Kartenszene neu; alles, was nur im
## Arbeitsspeicher der Szene stand, wäre danach weg. Hier steht deshalb alles,
## was ein Spieler ist -- ohne Kartenobjekte: Minen und Städte werden als Ort
## abgelegt (x, y, Etage) und von scripts/partie.gd wieder an die Objekte der
## neu aufgebauten Karte gebunden. Sonst hinge der Spieler an Dictionaries, die
## es nach dem Szenenwechsel nicht mehr gibt.
##
## Der Nebel geht als Base64 mit: Ein Dictionary muss durch GameData wandern,
## und eine PackedByteArray überlebt das nicht in jedem Fall unverändert.
##
## Heißt `sichern` und nicht `zustand`, weil `zustand(etage, x, y)` weiter unten
## schon den Nebelwert eines Feldes liefert.
func sichern() -> Dictionary:
	var n := {}
	for etage in nebel:
		n[str(etage)] = Marshalls.raw_to_base64(nebel[etage])
	return {"id": id, "nummer": nummer, "farbe": farbe, "ist_mensch": ist_mensch, "spielstaerke": spielstaerke,
		"fraktion": fraktion, "name": name, "ausgeschieden": ausgeschieden, "team": team,
		"ressourcen": ressourcen.duplicate(),
		"minen": minen.map(func(o): return ort_von(o)),
		"staedte": staedte.map(func(o): return ort_von(o)),
		"helden": helden.duplicate(true), "held_index": helden.find(held),
		"armee": armee.duplicate(true),
		"offene_stufenaufstiege": offene_stufenaufstiege.duplicate(true),
		"taverne": taverne.duplicate(true),
		"diebe_aufgedeckt": diebe_aufgedeckt.duplicate(true),
		"karten_gekauft": karten_gekauft.duplicate(), "taverne_angebot": taverne_angebot.duplicate(), "taverne_armeen": taverne_armeen.duplicate(true),
		"ohne_stadt_seit": ohne_stadt_seit,
		"hatte_stadt": hatte_stadt,
		"schluessel": schluessel.duplicate(),
		"logbuch": logbuch.duplicate(true),
		"statistik": statistik.duplicate(true),
		"ki_ziele": ki_ziele.duplicate(true),
		"ki_annaeherung": ki_annaeherung.duplicate(true),
		"ki_eroberungen": ki_eroberungen.duplicate(true),
		"ki_gezogen": ki_gezogen.duplicate(true),
		"energie_verbraucht": energie_verbraucht,
		"breite": breite, "hoehe": hoehe, "nebel": n}


## Gegenstück zu sichern(). Minen und Städte bleiben leer -- die bindet der
## Aufrufer an die Kartenobjekte (scripts/partie.gd).
func laden(d: Dictionary) -> void:
	nummer = int(d.get("nummer", nummer))
	farbe = d.get("farbe", farbe)
	ist_mensch = bool(d.get("ist_mensch", true))
	spielstaerke = str(d.get("spielstaerke", ""))
	fraktion = str(d.get("fraktion", fraktion))
	name = str(d.get("name", name))
	ausgeschieden = bool(d.get("ausgeschieden", false))
	team = int(d.get("team", -1))                 # R-595: Stände ohne Teamfeld -- jeder gegen jeden
	ressourcen = Dictionary(d.get("ressourcen", {})).duplicate()
	helden = Array(d.get("helden", [])).duplicate(true)
	var hi := int(d.get("held_index", -1))
	held = helden[hi] if hi >= 0 and hi < helden.size() else null
	armee = Array(d.get("armee", [])).duplicate(true)
	offene_stufenaufstiege = Array(d.get("offene_stufenaufstiege", [])).duplicate(true)
	taverne = Array(d.get("taverne", [])).duplicate(true)
	taverne_angebot = Array(d.get("taverne_angebot", [])).duplicate()
	karten_gekauft = Array(d.get("karten_gekauft", [])).duplicate()
	diebe_aufgedeckt = Dictionary(d.get("diebe_aufgedeckt", {})).duplicate(true)
	taverne_armeen = Dictionary(d.get("taverne_armeen", {})).duplicate(true)
	ohne_stadt_seit = int(d.get("ohne_stadt_seit", -1))
	# R-925: alte Stände ohne das Feld -- eine laufende Frist heißt, er hatte eine Stadt
	hatte_stadt = bool(d.get("hatte_stadt", ohne_stadt_seit >= 0 or not Array(d.get("staedte", [])).is_empty()))
	schluessel = Array(d.get("schluessel", [])).duplicate()
	logbuch = Array(d.get("logbuch", [])).duplicate(true)
	statistik = Statistik.ergaenzt(d.get("statistik", {}))
	ki_ziele = Dictionary(d.get("ki_ziele", {})).duplicate(true)
	ki_annaeherung = Dictionary(d.get("ki_annaeherung", {})).duplicate(true)
	ki_eroberungen = Dictionary(d.get("ki_eroberungen", {})).duplicate(true)
	ki_gezogen = Dictionary(d.get("ki_gezogen", {})).duplicate(true)
	energie_verbraucht = float(d.get("energie_verbraucht", 0.0))
	breite = int(d.get("breite", 0))
	hoehe = int(d.get("hoehe", 0))
	nebel = {}
	for k in d.get("nebel", {}):
		nebel[int(k)] = Marshalls.base64_to_raw(str(d.nebel[k]))
	minen = []
	staedte = []


## Dunkle Energie (R-310): was von `woche` (dem Wochenvorrat) noch bleibt.
func dunkle_energie_rest(woche: float) -> float:
	return maxf(0.0, woche - energie_verbraucht)


## Eine Erweckung zieht ab, was sie gekostet hat (`energie_verbraucht` aus Rules_Rassen.erweckung).
func dunkle_energie_verbrauchen(betrag: float) -> void:
	energie_verbraucht += maxf(0.0, betrag)


## Wochenbeginn: Der Verbrauch der alten Woche verfällt, der Vorrat ist wieder voll.
func dunkle_energie_neue_woche() -> void:
	energie_verbraucht = 0.0


## Einen Helden in die Taverne stellen: aus der Heldenliste heraus, Armee wie
## übergeben (leer nach Flucht und Niederlage). Der geführte Held wird
## abgemeldet; wer danach die Figur räumt, ist Sache der Partie.
func in_taverne(h, armee_danach: Array = []) -> void:
	if h == null: return
	Rules_Held.von(h).army = armee_danach.duplicate(true)
	# I-300: Sein Platz auf der Karte (`_figur`, A-030) gilt nicht mehr -- angeworben erscheint er an der Stadt, nicht
	# dort, wo er fiel oder floh (map_view._held_anlegen liest `_figur` sonst zurück).
	Rules_Held.von(h).figur_vergessen()
	helden.erase(h)
	if held == h:
		held = null
		armee = []
	if not taverne.has(h): taverne.append(h)


## Den Helden dieses Namens aus der Taverne holen (oder {}).
func aus_taverne(name: String) -> Dictionary:
	for h in taverne:
		if Rules_Held.von(h).name == name:
			taverne.erase(h)
			return h
	return {}


## Ort eines Kartenobjekts: [x, y, Etage]. Damit findet die Partie es wieder.
static func ort_von(o: Dictionary) -> Array:
	return [int(o.get("x", 0)), int(o.get("y", 0)), int(o.get("floor", 0))]


# ------------------------------------------------------------------ Nebel
## Nebelfelder anlegen. Ohne Aufruf bleibt der Nebel leer und alles gilt als
## unbekannt — ein Spieler ohne Karte sieht nichts, das ist die sichere Seite.
func nebel_anlegen(karten_breite: int, karten_hoehe: int, etagen: Array = [0]) -> void:
	breite = karten_breite
	hoehe = karten_hoehe
	nebel.clear()
	for e in etagen:
		var feld := PackedByteArray()
		feld.resize(breite * hoehe)
		feld.fill(UNBEKANNT)
		nebel[int(e)] = feld


## Vor dem Neuaufbau der Sicht: alles Sichtbare auf „erkundet" zurückstufen.
## Erkundetes bleibt erkundet — Gelände vergisst man nicht wieder.
func sicht_zuruecksetzen() -> void:
	for e in nebel:
		var feld: PackedByteArray = nebel[e]
		for i in feld.size():
			if feld[i] == SICHTBAR:
				feld[i] = ERKUNDET
		nebel[e] = feld


## A-640: Alle Felder einer Etage aufdecken, für die `bedingung(x, y)` gilt (Karte des Kartographen); Unbekanntes wird
## erkundet, Sichtbares bleibt. Liefert die Zahl der neu erkundeten Felder.
func aufdecken_wo(etage: int, bedingung: Callable) -> int:
	if not nebel.has(etage): return 0
	var feld: PackedByteArray = nebel[etage]
	var neu := 0
	for y in range(hoehe):
		for x in range(breite):
			var i := y * breite + x
			if feld[i] == UNBEKANNT and bedingung.call(x, y):
				feld[i] = ERKUNDET
				neu += 1
	nebel[etage] = feld
	return neu


## Kreisförmig aufdecken. Gibt zurück, wie viele Felder dadurch ZUM ERSTEN MAL
## erkundet wurden — daraus lässt sich melden „Neuland entdeckt" und in Tests
## prüfen, ob sich der Held überhaupt bewegt hat.
func aufdecken(etage: int, mx: int, my: int, radius: int) -> int:
	if not nebel.has(etage) or radius <= 0:
		return 0
	var feld: PackedByteArray = nebel[etage]
	var neu := 0
	var r2 := radius * radius
	var von_y := maxi(0, my - radius)
	var bis_y := mini(hoehe - 1, my + radius)
	var von_x := maxi(0, mx - radius)
	var bis_x := mini(breite - 1, mx + radius)
	for y in range(von_y, bis_y + 1):
		var dy := y - my
		for x in range(von_x, bis_x + 1):
			var dx := x - mx
			# Kreis statt Quadrat: sonst sähe man in die Ecken weiter als geradeaus.
			if dx * dx + dy * dy > r2:
				continue
			var i := y * breite + x
			if feld[i] == UNBEKANNT:
				neu += 1
			feld[i] = SICHTBAR
	nebel[etage] = feld
	return neu


func zustand(etage: int, x: int, y: int) -> int:
	if not nebel.has(etage) or x < 0 or y < 0 or x >= breite or y >= hoehe:
		return UNBEKANNT
	return nebel[etage][y * breite + x]


func ist_erkundet(etage: int, x: int, y: int) -> bool:
	return zustand(etage, x, y) != UNBEKANNT


func ist_sichtbar(etage: int, x: int, y: int) -> bool:
	return zustand(etage, x, y) == SICHTBAR


## Anteil der erkundeten Felder einer Etage, 0.0 bis 1.0. Für die Statistik am
## Partieende und als Prüfgröße in den Tests.
func erkundet_anteil(etage: int = 0) -> float:
	if not nebel.has(etage):
		return 0.0
	var feld: PackedByteArray = nebel[etage]
	if feld.is_empty():
		return 0.0
	var n := 0
	for i in feld.size():
		if feld[i] != UNBEKANNT:
			n += 1
	return float(n) / float(feld.size())


## Sichtweite eines Helden: Grundwert plus Fertigkeiten.
## `eff` ist das Ergebnis von Rules_Modifiers/GameData.hero_effective().
static func sicht_des_helden(eff: Dictionary) -> int:
	var r := BASIS_SICHT
	r += int(eff.get("scouting_sicht", 0))
	r += int(eff.get("schleicher_sicht", 0))
	r += int(eff.get("sight", 0))          # Krone der Vieläugigkeit u. ä. (R-110)
	# R-993: das Original klammert auf max(0, s) (cmovg), nicht auf 1 -- mit den Datenwerten (12 + 4/12/4) folgenlos
	# [Exe: CHero::vslot140 0x00c27cf0; bestätigt: Emulation (r116_befaehigungen_rest, R-993)]
	return maxi(0, r)


## Die ganze Sicht neu aufbauen: erst alles auf „erkundet" zurück, dann jede
## eigene Quelle aufdecken. Quellen sind {etage, x, y, radius}.
## Neuaufbau statt Fortschreiben, weil Besitz wechselt: Eine verlorene Mine muss
## ihren Sichtkegel wieder abgeben, und das ließe sich sonst nur mühsam
## zurückrechnen.
func sicht_neu_aufbauen(quellen: Array) -> int:
	sicht_zuruecksetzen()
	var neu := 0
	for q in quellen:
		neu += aufdecken(int(q.get("etage", 0)), int(q.x), int(q.y), int(q.get("radius", BASIS_SICHT)))
	return neu
