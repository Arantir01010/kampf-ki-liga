## Rules_KI – der Zug eines Spielers ohne Menschen: Zustand hinein, Handlungsliste heraus.
##
## **Reine Entscheidungsschicht.** Kein Node, keine Szene, kein Zugriff auf die Karte
## (INV-2). Was die KI weiß, bekommt sie als Dictionary übergeben; was sie will, gibt sie
## als Liste zurück. Ausgeführt wird die Liste vom Aufrufer (scripts/partie.gd) — der
## kennt Karte, Königreich und Stadt.
##
## Der Zuschnitt ist kein Selbstzweck. Er erzwingt zweierlei:
##
## 1. **Was die KI weiß, steht an einer Stelle.** Sie sieht nur, was in `sicht` steht, und
##    `sicht` baut der Aufrufer. Seit I-994 ist das die offene Karte wie für die Original-KI
##    (R154, bestätigt R-935: kein Sichtfilter in Kandidatensammlung, Wellen und
##    Bedrohungstafel); der Port-Zusatz `nebel` beschränkt sie auf den Nebel *dieses*
##    Spielers (Rules_Spieler.ist_sichtbar) -- bis I-994 die Vorgabe [Annahme].
## 2. **Sie ist kopflos prüfbar.** `zug_planen` ist eine Funktion ohne Nebenwirkung; ein
##    Test füttert sie mit einer Weltsicht und liest die Zugliste.
##
## Aufwand und Reihenfolge stehen in 06_plan: I-010 ist dieses Gerüst, I-020 die Karte
## (sammeln, erobern, angreifen), I-030 die Stadt im Detail, I-040 der Kampf,
## I-050 die Schwierigkeitsgrade.
##
## Quellen: docs/mechanik/40_wirtschaft_stadt_ki.md §7 (KI-Parameter), Bewertung über
## Rules_KI_Wert (dort steht, woher die Zahlen kommen).
class_name Rules_KI
extends RefCounted

const F := preload("res://rules/f32.gd")   ## float32 wie im Original (Zufallsfaktor der Zielschätzung, R104/R-993)
const PlanerSicht := preload("res://rules/ki_planer_sicht.gd")   ## I-948: der Mehrtagesplan (Port-Zusatz planer)

## Die Handlungen, die eine Zugliste enthalten kann. Der Aufrufer muss jede davon
## ausführen können; kennt er eine nicht, ist das ein Fehler und keine Höflichkeit.
## `sparen` ist keine Handlung, sondern eine Begründung: Die KI hat bewusst nicht
## gebaut. Der Aufrufer tut dabei nichts; die Probe sieht, warum nichts geschah.
## `halten` ebenso (I-655): Der Held steht in der bedrohten eigenen Stadt, die er deckt, und bleibt dort -- kein
## Besuch, der nichts bewirkt, und keine Erkundung.
const HANDLUNGEN := ["held_anwerben", "handeln", "bauen", "aufwerten", "umstellen", "anwerben", "besuchen", "bewegen",
	"angriff", "erkunden", "sparen", "halten", "schicken", "zug_beenden"]

## Rollen der Helden (I-765, R141; bis dahin I-390 nach Annahme): Freelancer (Rolle "", nimmt alles), Commander
## (`kommandant`), Collector (`sammler`), Supplier (`versorger`) [Exe: Namenstabelle 0x00fc72b8, Steckplatz 0x2bc; R102,
## R141; unbestätigt]. Vergeben täglich in `rollen_vergeben`; was eine Rolle annimmt, filtert `_rolle_nimmt`.
const ROLLE_KOMMANDANT := "kommandant"
const ROLLE_SAMMLER := "sammler"
const ROLLE_VERSORGER := "versorger"
## Ab diesem Faktor auf den Heldenwert des Kommandanten wird sein Partner Versorger [Exe: FUN_00d96a60, double 1,1 bei
## 0x00fddb40; R141].
const VERSORGER_FAKTOR := 1.1
## Gewicht der Ebene im Abstand der Partnerwahl (`dx² + dy² + (k · dEbene)²`, Konst::f_00bfa7c0) -- k ist nicht gelesen
## [Annahme: groß, ein Held der anderen Etage ist der fernste].
const PARTNER_EBENE_GEWICHT := 1000

## Das Gebäude, ohne das keine Stadt Helden anbietet (Rules_Town.has_tavern).
const TAVERNE := "Tavern"

## Wie viel Gold die KI zurückhält, statt alles zu verbauen. [Annahme] -- die
## Original-KI führt dafür keinen belegten Wert; ohne Rücklage steht sie nach jedem
## Bau ohne Anwerbegeld da.
const RUECKLAGE_GOLD := 500

## Höchstzahl Handlungen je Zug. Fängt eine Endlosschleife ab, wenn eine Handlung
## ihre Voraussetzung nicht verbraucht -- die KI soll das Spiel nicht anhalten.
const MAX_HANDLUNGEN := 40

## Die Bauperiode (TownBuildPeriodInDays) und alle anderen Zahlen je Spielstärke
## stehen in Rules_KI_Stufen -- an EINER Stelle, damit sie sich vergleichen lassen.

## TownCreaturesReserveCoef: zehn Prozent der bereitstehenden Kreaturen bleiben in
## der Stadt, statt alle dem Helden mitzugeben. [Daten: DefaultStats.xdb/AI]
const KREATUREN_RESERVE := 0.1

## Sparen statt verbauen: Ist ein freigeschaltetes, heute noch unbezahlbares Gebäude
## je Gold mindestens so viel mehr wert als das beste bezahlbare, wartet die KI.
## Ohne diese Regel setzt sie jeden Tag den nächsten billigen Bau und kommt nie
## zur Stadthalle. [Annahme] -- die Daten kennen dafür keinen Wert;
## `WeakMoneyForDeniedBuildings 0,1` klingt verwandt, ist aber nicht gedeutet.
## Ganzzahlig, weil die Bauwahl in ganzen Punkten rechnet (R64, I-240).
const SPAR_FAKTOR := 2

## Kampfannahme wie das Original (R105, I-625): Lanchesters Quadratgesetz -- Überlebensanteil
## s = √(E² − F²) / E der eigenen Stärke E gegen die Gefahr F, s = 1 ab zehnfacher Überlegenheit;
## ein Kampf wird nur angenommen, wenn s ≥ UEBERLEBEN_MIN **[Exe: R105, FUN_00c15b70; bestätigt: 66/67 Bauern gegen 100,
## R-945]**.
## Dasselbe Modell wie `Rules_KI_Schnellkampf.schaetzung` (gegen ausgespielte Kämpfe gemessen,
## 07_gameKI/README.md §9). Bis I-625 galt SICHERHEIT 1,25 [Annahme] -- das Original nimmt später.
const UEBERLEBEN_MIN := 0.75
const VERLUSTFREI_AB := 10.0
## Dieselbe Schwelle als Kräfteverhältnis, hergeleitet: 1 / √(1 − 0,75²) = 1,5119 -- für Leser, Proben
## und Tests (durchspiel.gd, probe_partie.gd nennen sie); entschieden wird über `kampf_annehmen`.
const SICHERHEIT := 1.5119

## Freibetrag der Zielbewertung: Wegkosten bis zum Freibetrag mindern den Wert eines Ziels nicht, darüber sinkt er
## proportional. Im Kostenausgleich der Zielwahl (R103, `ziel_wert`, `altes_ziel_wert`) ist es das Datenfeld
## SearchAverageTerrainCost (+0x210 des KI-Blocks) = Rules_KI_Wert.SUCHE_GELAENDEKOSTEN, das beide Funktionen als
## Vorgabe ihres Parameters `avg` lesen -- die Gegenprobe mit 64 im Feld verschiebt die Schwelle [Exe: FUN_00d90ae0 über
## den Holer 0x00cbb7c0; bestätigt: Emulation (r103_zielwahl_rang, R-993; avg-64-Fälle im Regelkern seit I-959)]. Bis
## I-959 war es die Konstante FREIBETRAG_KOSTEN 100. Schritt 5 des Heldenzyklus nimmt dagegen die Code-Konstante
## 100,0f (0xf49348, `WAHL_FREIBETRAG`) [Exe: NWorld::CPlayerAI::vslot0 0x00c37590, EXECUTE_BEST_CHOICE; bestätigt:
## Emulation (r39_zielbewertung, R-993)].
const WAHL_FREIBETRAG := 100.0
## Schritt 4 des Heldenzyklus (`wahl_eintrag`): eine Differenz des Spielerwerts unter 0,1 ([0xfc61a8]) zählt als 0, ein
## gescheiterter Befehl gibt den Wert −100 ([0xfc7908]) und Kosten 0 [Exe: FUN_00d960c0 0xd96582/0xd965c6; bestätigt:
## Emulation (i959_wahlliste, 590 Fälle, I-959)].
const WAHL_NULLSCHWELLE := 0.1
const WAHL_FEHLSCHLAG := -100.0
## Mindestwert des Kostenausgleichs (R103): ein positives Paar (Klasse über 0, oder Klasse 0 und Wert über 0) sinkt
## durch die Wegkosten nie unter 5 -- auch Klasse über 0 mit Wert ≤ 0 wird jenseits des Freibetrags 5; ein nicht
## positives Paar bleibt roh [Exe: FUN_00d90ae0 0xd90ef3–0xd90f7b; bestätigt: Emulation (r103_zielwahl_rang, R-993)].
const ZIEL_MINDESTWERT := 5
## „Unendlich" viele Tage bis zum Ziel (R106, 0xffffff): ohne Tagesbewegung.
const TAGE_UNENDLICH := 0xffffff

## I-974, Nutzerentscheid 15.10.2026: Die Karten-KI des Ports muss nicht handeln wie die Original-KI -- sie soll klug und
## fordernd spielen. Das Original (R102–R160) bleibt Grundlage und Untergrenze; Port-Strategien kommen als schaltbare
## Zusätze mit `[Annahme: Port-Strategie, …]`, im Durchspieltreiber gemessen, und bekommen die **Vorgabe an**, wenn sie
## keinen Messwert verschlechtern. Die Tabelle ist die EINE Stelle (INV-6): `Partie.ki_vorgabe_anwenden` setzt sie je
## KI-Spieler beim Start und nach dem Laden; I-976 bis I-981 tragen ihre Zusätze hier ein. Aus bleibt, was die Regeln
## für die KI ändert statt ihr Spiel (`nebel`: was sie sieht).
## name -> {"vorgabe": bool, "aufgabe": Aufgabe, "text": Kurzbeschreibung}
const ZUSAETZE := {
	## I-964: `elo` = Beleg der Vorgabe aus der KI-Liga (docs/ki_liga.md 6): Elo gegen `nachbau` mit 95-%-Bereich über Saaten.
	## Regel: an, wo der Bereich über 0 liegt oder 0 einschließt und kein Sollwert (ki_verlauf_original.md 7) schlechter wird.
	"kampf_rechnen": {"vorgabe": true, "aufgabe": "I-915",
		"text": "[Text]",
		"elo": "[Text]"},
	"buendeln": {"vorgabe": true, "aufgabe": "I-935",
		"text": "[Text]",
		"elo": "[Text]"},
	"sammler_sicher": {"vorgabe": true, "aufgabe": "I-995",
		"text": "Sammler und Versorger ohne Ziel enden den Zug in Sicherheit",
		"elo": "[Text]"},
	"nebel": {"vorgabe": false, "aufgabe": "I-994",
		"text": "[Text]"},
	"koeder": {"vorgabe": false, "aufgabe": "K-954",
		"text": "[Text]"},
	"gebaeude": {"vorgabe": false, "aufgabe": "I-980",
		"text": "[Text]"},
	"hauptheld": {"vorgabe": false, "aufgabe": "I-980",
		"text": "[Text]"},
	"eroeffnung": {"vorgabe": false, "aufgabe": "I-981",
		"text": "[Text]"},
	"stadt_halten": {"vorgabe": true, "aufgabe": "I-979",
		"text": "[Text]"},
	"ausbruch": {"vorgabe": true, "aufgabe": "I-994",
		"text": "[Text]"},
	"gold_ausgeben": {"vorgabe": true, "aufgabe": "I-976",
		"text": "[Text]"},
	"planer": {"vorgabe": false, "aufgabe": "I-948",
		"text": "[Text]"},
	"planer_alle": {"vorgabe": false, "aufgabe": "I-948",
		"text": "wie `planer`, auch für Sammler und Versorger"},
	## KI-Wissen (docs/ki_strategiewissen.md): Strategiewissen aus data/ki_strategiewissen.json (rules/ki_wissen.gd).
	"strategiewissen": {"vorgabe": false, "aufgabe": "KI-Wissen",
		"text": "[Text]",
		"elo": "[Annahme: Community-Strategie, nicht gemessen; Liga-Messung offen]"},
	## I-940: Vorgabe aus, bis die Liga sie belegt -- auf ZK_64_7 (Haven gegen Fortress, feste Städte) wirkt der Zusatz gar
	## nicht, Erbschaft_v4 (acht Zufallsstädte, Stronghold in jeder Saat) braucht Stunden.
	"fertigkeiten_luecke": {"vorgabe": false, "aufgabe": "KI-Wissen",
		"text": "[Text]",
		"elo": "[Text]"},
}


## Die Namen aller Port-Zusätze (sortiert).
static func zusaetze_bekannt() -> Array:
	var namen: Array = ZUSAETZE.keys()
	namen.sort()
	return namen


## Die Vorgabe als Schalterliste einer KI, wie `Partie.ki_zusaetze` sie je Spieler trägt: {name: true} für jeden Zusatz
## mit Vorgabe an. Eine Kopie -- der Aufrufer darf sie ändern.
static func zusaetze_vorgabe() -> Dictionary:
	var aus := {}
	for name in ZUSAETZE:
		if bool(Dictionary(ZUSAETZE[name]).get("vorgabe", false)):
			aus[name] = true
	return aus


## `basis` mit den Zusätzen `an` ergänzt und den Zusätzen `aus` entfernt (aus gewinnt). Für die Schalter der
## Messläufe (`zusatz=`, `ohne=`); `basis` bleibt unberührt.
static func zusaetze_schalten(basis: Dictionary, an: Array = [], aus: Array = []) -> Dictionary:
	var neu := basis.duplicate(true)
	for name in an:
		neu[str(name)] = true
	for name in aus:
		neu.erase(str(name))
	return neu


## Eine Komma-Liste der Messläufe („buendeln, kampf_rechnen“) als Namen; leere Einträge entfallen.
static func zusaetze_liste(text: String) -> Array:
	var aus: Array = []
	for teil in text.split(","):
		var t := teil.strip_edges()
		if t != "" and not aus.has(t):
			aus.append(t)
	return aus


## Die Namen aus `namen`, die es in der Tabelle nicht gibt (Tippfehler eines Schalters).
static func zusaetze_unbekannt(namen: Array) -> Array:
	return namen.filter(func(n): return not ZUSAETZE.has(str(n)))


## Die Zusätze je Spieler nach Start oder Laden: wer schon einen Eintrag hat (gesichert oder von einer Probe
## ausdrücklich gesetzt, auch ein leerer), behält ihn; jede KI ohne Eintrag bekommt die Vorgabe. Menschen bekommen
## keinen. `vorhanden` bleibt unberührt, zurück kommt eine Kopie.
static func zusaetze_je_spieler(vorhanden: Dictionary, ki_ids: Array) -> Dictionary:
	var aus := vorhanden.duplicate(true)
	for id in ki_ids:
		if not aus.has(id):
			aus[id] = zusaetze_vorgabe()
	return aus


## Einen ganzen Zug planen.
##
## `sicht` ist die Weltsicht dieses Spielers:
##   {
##     "spieler":   {"id", "fraktion", "schwierigkeit", "spielstaerke"}
##                  -- spielstaerke "" = folgt der Schwierigkeit (Rules_KI_Stufen)
##     "tag":       int                          -- Spieltag (Bauperiode, INV-11)
##     "ressourcen": {"gold": int, ...}          -- Stand zu Zugbeginn
##     "stadt":     stadt_sicht(): {"baubar": [{"id", "kosten", "wert"}],
##                   "gebaeude": [{"id", "typ", "stufe", "level", "vorher", "kosten", "frei", "wert"}] -- alles
##                   noch nicht Gebaute, das es in dieser Stadt gibt (I-645, Bauwunschliste R108); dazu "index"
##                   (id -> Eintrag), "gebaut": [id], "typstufen": {TB_-Typ: gebaute Stufe}, "stadtstufe": int,
##                   "kapitol_erlaubt": bool (Vorgabe true [Annahme: der Port kennt keine Kapitol-Grenze; das Original
##                   sperrt das Kapitol, wenn der Spieler schon eines hat -- R108, S-790]),
##                   "anwerbbar": [{"key", "tier", "max", "kosten_je", "power"}],
##                   "heute_gebaut": bool}       oder null
##     "held":      {"tile": [x, y], "mp": int, "armee": [...],
##                   "altes_ziel": [x, y] (optional, R62), "rolle": "kommandant"/"sammler" (optional, I-390)}   oder null
##     "vergeben":  [[x, y], ...] (optional, I-390) -- Ziele, die heute schon ein anderer eigener Held nimmt
##     "ziele":     [{"art", "tile", "wert", "gefahr", "kosten"}] -- erreichbare Objekte der offenen Karte (I-994,
##                   R154; mit dem Port-Zusatz `nebel` nur sichtbare);
##                   Kosten = Wegkosten in Bewegungspunkten (HeroController.path_cost)
##                   optional je Ziel (I-635): "klasse" (Gefahrenklasse, R106: 2 = eigene Stadt von einem Feindhelden
##                   in unter zwei Tagen bedroht, sonst 0), "bedrohung" (Wert der Bedrohung, R106, kommt auf den
##                   Wert), "attraktor" (Stufe des Kartenskript-Attraktors: 1 +1 Mio., 2 Klasse 3, −1 −1 Mio. -- I-540),
##                   "feldgefahr" (Gefahrenkarte, I-540: ab 1 Klasse −1), "zwang" (strategisches Ziel, R104),
##                   "verteidigen" (I-655: das bedrohte eigene Objekt -- Stadt, seit I-705 auch Mine oder Behausung, "art"
##                   ist dann die des Objekts --, das dieser Held deckt -- `stadtbedrohung`; mit
##                   Kosten 0 steht er schon dort, der Plan sagt dann `halten`)
##     "staedte_bedroht": int (optional, R102) -- eigene Städte über der Bedrohungsschwelle (scripts/partie.gd seit
##                   I-655, je Stadt die Summe der Eintragswerte, I-685); ohne Angabe 0
##     "staedte":  int (optional, I-685) -- Zahl der eigenen Städte (weite Suche, `weit_suchen`); ohne Angabe 1
##     "kreaturen": Dictionary                            -- creatures.json
##     "bedrohung": float (optional) -- Summe der Einträge dieser Stadt auf der Bedrohungstafel (R106, I-685)
##     "bedroht":   bool (optional, I-695) -- die Stadt hat einen Satz auf der Bedrohungstafel; ohne Angabe
##                  `bedrohung` > 0
##     "nebenstadt": bool (optional, I-695) -- nicht die gewählte Stadt: bedroht baut sie nicht (`_bauvorbehalt`, R65)
##     "helden":    [{"armee", "kommandant": bool}] (optional) -- die eigenen Helden; zählt nur noch
##                  für die weite Suche (R102, `weit_suchen`)
##     "ohne_held": bool (optional) -- der Spieler führt keinen Helden mehr (I-300)
##     "taverne":   {"ort", "angebot": [Name], "rueckkehrer": [{"name", "stufe"}], "preis", "helden", "staedte",
##                   "helden_ki" (optional, I-998: Summe der Helden aller KI-Spieler, für HireHeroesGlobalLimit)}
##                  oder null -- die erste eigene Stadt mit Taverne; `helden` = wie viele er führt (I-300);
##                  optional "beste_stufe" = höchste Stufe der geführten Helden (I-925, `rueckkauf_vorrang`)
##     "tageseinkommen": float (optional, I-340) -- Gold je Tag; misst, ob eine Garnison abzuholen lohnt
##     "woche":     String (optional, I-310) -- Kennung der Woche (Woche des Handels halbiert die Marktpreise)
##     Ziele mit "abholen": true (I-340) sind eigene Städte, deren Garnison der Held aufnehmen kann -- mit
##                  "anwerbewert" (Gold) neben "wert" (Armeewert dessen, was er aufnimmt)
##     "anwerbe_ziel": {"armee": [{key, count}], "held": bool, "garnison": [{key, count}]} (optional, I-320) --
##                  wohin die Kreaturen der Stadt gehen: die Armee des Helden am Tor (held) oder die Garnison. Ohne
##                  Angabe plant die KI, als hätte die Armee Platz.
##   }
##
## Zurück kommt eine Liste von {art, ...}, die letzte ist immer `zug_beenden`.
## `rng` würfelt den Zufallsfaktor der Zielwahl (R104, I-635); null = ohne Zufall -- Tests und Proben bleiben
## reproduzierbar, die Partie gibt den Würfel ihres Königreichs mit (scripts/partie.gd).
static func zug_planen(sicht: Dictionary, rng: RandomNumberGenerator = null) -> Array:
	var plan: Array = []
	# Auf einer Arbeitskopie rechnen: Der Aufrufer soll die echten Ressourcen erst
	# beim Ausfuehren anfassen, sonst haette eine verworfene Planung sie schon verbraucht.
	var kasse: Dictionary = Dictionary(sicht.get("ressourcen", {})).duplicate()

	# I-300: Wer keinen Helden mehr hat, wirbt zuerst einen an -- vor Bau und Anwerben. Das Original legt HIRE_HEROES
	# (Schritt 7) hinter MANAGE_TOWNS (6) [Exe: NWorld::CPlayerAI::vslot0 0x00c37590; unbestätigt]; ob die
	# Stadtverwaltung das Geld für den Helden zurückhält, ist nicht gelesen. Ohne Held tut die KI auf der Karte nichts
	# (Durchspielprobe B6) -- deshalb hier der Held zuerst [Annahme], und die Kreaturen des Tages gehen gleich zu ihm.
	var sp: Dictionary = Dictionary(sicht.get("spieler", {}))
	var staerke := Rules_KI_Stufen.staerke_fuer(str(sp.get("spielstaerke", "")), str(sp.get("schwierigkeit", "normal")))
	# I-390: Ohne Held wird zuerst angeworben (I-300); ein weiterer Held folgt wie im Original nach der Stadtverwaltung
	# (HIRE_HEROES nach MANAGE_TOWNS) -- mit dem, was Bau und Anwerben übrig lassen, und ohne dafür zu sparen.
	var ohne := bool(sicht.get("ohne_held", false))
	# I-925: Ein geflohener oder kapitulierter Hauptheld wird vor Bau und Anwerben zurückgekauft (`rueckkauf_vorrang`),
	# ohne dafür zu sparen.
	var vorrang := not ohne and rueckkauf_vorrang(sicht.get("taverne"))
	var held_plan := _held_planen(sicht, kasse, staerke) if ohne else (_held_planen(sicht, kasse, staerke, false) if vorrang else [])
	plan.append_array(held_plan)
	var stadt_sicht_fuer := sicht
	if ohne and not held_plan.is_empty() and str(held_plan[0].get("art", "")) == "held_anwerben" \
			and sicht.get("anwerbe_ziel") is Dictionary:
		# I-320: Der neue Held erscheint an der Stadt -- die Kreaturen des Tages gehen in seine Armee. Ihre Startarmee
		# kennt der Plan nicht; sie belegt höchstens drei Plätze, die übrigen sind frei.
		stadt_sicht_fuer = sicht.duplicate()
		var az: Dictionary = Dictionary(sicht.anwerbe_ziel).duplicate()
		az["armee"] = []
		az["held"] = true
		stadt_sicht_fuer["anwerbe_ziel"] = az
	plan.append_array(_stadt_planen(stadt_sicht_fuer, kasse))
	if not ohne and held_plan.is_empty():
		plan.append_array(_held_planen(sicht, kasse, staerke, false))
	plan.append_array(_karte_planen(sicht, kasse, rng))

	if plan.size() > MAX_HANDLUNGEN:
		plan = plan.slice(0, MAX_HANDLUNGEN)
	plan.append_array(schicken_planen(sicht, kasse))        # I-935: Port-Zusatz `buendeln` (Vorgabe: ZUSAETZE)
	plan.append({"art": "zug_beenden", "grund": "nichts Lohnendes mehr"})
	return plan


# ------------------------------------------------------- Bündeln unter Verbündeten (I-935)
## Port-Zusatz `buendeln` (Vorgabe: `ZUSAETZE`, `sicht.zusaetze`; Grundsatz I-974: Port-Strategie als Zusatz --
## das Verhalten stammt aus den Nutzerpartien I-885/I-895, die Original-KI schickt nach R65/R108 nichts [Annahme]):
## Verbündete KI-Spieler (`sicht.verbuendete`: [{"id", "ressourcen", "wunsch": {Rohstoff: Kosten}}]) bündeln ihre
## Rohstoffe auf die Seite, die heute baut -- Mail eins zu eins (Rules_Markt.schicken, S-620).
##   * Je Verbündetem, dessen Bauwunsch an einem Rohstoff hängt, den dieser Spieler nach eigenem Bau und Anwerben
##     übrig hat: so viel, wie dem Verbündeten fehlt, höchstens der Überschuss. Gold lässt RUECKLAGE_GOLD zurück.
##   * Hat eine eigene Stadt einen Satz auf der Bedrohungstafel (`bedroht`, `bedrohung`, `staedte_bedroht`), wird nichts
##     geschickt -- das Gold bleibt fürs Anwerben in die Garnison (I-985, Rot schickte vor der Belagerung 27 119 Gold).
##   * Ohne Stadt und ohne Held (`staedte` 0, `ohne_held`) geht der ganze Rest an den ersten Verbündeten (I-905).
## Zurück: [{"art": "schicken", "an", "rohstoff", "menge", "grund"}]; `kasse` (Arbeitskopie) wird gemindert.
static func schicken_planen(sicht: Dictionary, kasse: Dictionary) -> Array:
	var aus: Array = []
	if not bool(Dictionary(sicht.get("zusaetze", {})).get("buendeln", false)):
		return aus
	var verbuendete: Array = Array(sicht.get("verbuendete", []))
	if verbuendete.is_empty():
		return aus
	var ohne_alles: bool = bool(sicht.get("ohne_held", false)) and int(sicht.get("staedte", 1)) <= 0
	var bedroht: bool = int(sicht.get("staedte_bedroht", 0)) > 0 or float(sicht.get("bedrohung", 0.0)) > 0.0 			or bool(sicht.get("bedroht", false))
	if bedroht and not ohne_alles:
		return aus
	var stadt = sicht.get("stadt")
	# der eigene Bedarf: was der erste Wunsch der eigenen Stadt noch braucht, bleibt hier
	var eigen: Dictionary = {}
	if stadt is Dictionary and not ohne_alles and not bool(stadt.get("heute_gebaut", false)):
		eigen = Dictionary(bau_wunsch(stadt).get("kosten", {}))
	var alle: Array = [Rules_Markt.GOLD]
	alle.append_array(Rules_Markt.RESSOURCEN)
	if ohne_alles:
		var ziel: Dictionary = Dictionary(verbuendete[0])
		for r in alle:
			var menge := int(floor(float(kasse.get(r, 0))))
			if menge <= 0:
				continue
			aus.append({"art": "schicken", "an": str(ziel.get("id", "")), "rohstoff": r, "menge": menge,
				"grund": "ohne Stadt und Held: alles an den Verbuendeten (I-935, I-905)"})
			kasse[r] = float(kasse.get(r, 0)) - menge
		return aus
	for v in verbuendete:
		var wunsch: Dictionary = Dictionary(Dictionary(v).get("wunsch", {}))
		var hat: Dictionary = Dictionary(Dictionary(v).get("ressourcen", {}))
		for r in alle:
			var fehlt := int(ceil(float(wunsch.get(r, 0)) - float(hat.get(r, 0))))
			if fehlt <= 0:
				continue
			var uebrig := float(kasse.get(r, 0)) - float(eigen.get(r, 0))
			if r == Rules_Markt.GOLD:
				uebrig -= RUECKLAGE_GOLD
			var menge := mini(fehlt, int(floor(uebrig)))
			if menge <= 0:
				continue
			aus.append({"art": "schicken", "an": str(Dictionary(v).get("id", "")), "rohstoff": r, "menge": menge,
				"grund": "Verbuendeter baut und braucht %d %s, hier uebrig (I-935)" % [fehlt, r]})
			kasse[r] = float(kasse.get(r, 0)) - menge
	return aus


# ------------------------------------------------------------------ Stadt
## Die Stadt aus Sicht der KI. Reine Regeln: `town` ist ein Rules_Town, `creatures`
## die creatures.json -- kein Königreich, keine Szene. So kann ein kopfloser Test
## die KI dreissig Tage lang bauen lassen (tests/run_tests.gd, test_ki_stadt).
##
## `baubar` enthält alles, was **freigeschaltet** ist (Stadtstufe, Vorgänger) -- auch,
## was heute unbezahlbar ist. Die KI muss das Teure kennen, um dafür zu sparen.
static func stadt_sicht(town, tag: int, creatures: Dictionary, held = null) -> Dictionary:
	var baubar: Array = []
	var gebaeude: Array = []           # I-645: alles Ungebaute dieser Stadt, für die Bauwunschliste (R108)
	var index: Dictionary = {}
	var typstufen: Dictionary = {}
	for b in town.buildings():
		var id := str(b.get("id", ""))
		var typ := str(b.get("type", ""))
		if not typstufen.has(typ): typstufen[typ] = int(town.type_level(typ))
		var frei: bool = town.freigeschaltet(id, held)     # I-260: der Held am Tor bringt die Träne für den Gral
		if not town.is_built(id) and not Rules_Town.platzhalter(b) and not town.ueber_grenze(b) 				and not town.kapitol_gesperrt(b):                    # S-790: das gesperrte Kapitol fehlt der KI ganz (Original: nichts)
			var vorher: Array = []
			for v in Array(b.get("prereqs", [])): vorher.append(str(v))
			var e := {"id": id, "typ": typ, "stufe": int(b.get("upgrade", 1)), "level": int(b.get("level", 0)),
				"vorher": vorher, "kosten": Dictionary(b.get("cost", {})), "frei": frei,
				"wert": Rules_KI_Wert.gebaeude_wert(b, town, creatures)}
			# I-981: was eine neue Grundbehausung sofort zum Anwerben bringt (Rules_Town.build: Anfangsbestand = WeeklyGrowth)
			if str(b.get("kind", "")) == "dwelling" and int(b.get("upgrade", 1)) == 1 and not Array(b.get("creatures", [])).is_empty():
				var nk := str(Array(b.get("creatures", []))[0])
				e["kreatur"] = {"key": nk, "tier": int(b.get("tier", 0)),
					"max": int(creatures.get(nk, {}).get("WeeklyGrowth", 0)), "kosten_je": town.recruit_cost(nk, 1),
					"power": int(creatures.get(nk, {}).get("Power", 0))}
			# I-981: was eine neue aufgewertete Behausung sofort aufwerten lässt (wie `aufwertbar`)
			elif str(b.get("kind", "")) == "dwelling" and int(b.get("upgrade", 1)) >= 2 and str(town.base_creature(int(b.get("tier", 0)))) != "":
				var basis_k := str(town.base_creature(int(b.get("tier", 0))))
				var ziele_k: Array = []
				for nach in Array(b.get("creatures", [])):
					ziele_k.append({"nach": str(nach), "kosten_je": town.upgrade_cost(basis_k, str(nach), 1),
						"power": int(creatures.get(str(nach), {}).get("Power", 0))})
				e["aufwertung"] = {basis_k: ziele_k}
			gebaeude.append(e)
			index[id] = e
		if not frei:
			continue
		baubar.append({"id": id, "kosten": Dictionary(b.get("cost", {})),
			"wert": Rules_KI_Wert.gebaeude_wert(b, town, creatures)})
	var anwerbbar: Array = []
	# recruitable() liefert Kreaturenschluessel als Zeichenketten, keine Dictionaries;
	# wie viele bereitstehen, sagt available[Stufe] -- fuer Basis und Aufwertung gemeinsam.
	for stufe in town.available:
		var vorrat := int(town.available.get(stufe, 0))
		if vorrat <= 0:
			continue
		for key in town.recruitable(int(stufe)):
			var c: Dictionary = creatures.get(str(key), {})
			anwerbbar.append({"key": str(key), "tier": int(stufe), "max": vorrat,
				"kosten_je": town.recruit_cost(str(key), 1),
				"power": int(c.get("Power", 0))})
	# I-320: was sich hier aufwerten lässt -- Grundform -> [{nach, kosten_je, power}], nur mit gebauter aufgewerteter
	# Behausung (Rules_Town.check_upgrade prüft das; die Kasse hier ist so groß, dass nur das Gebäude zählt).
	var aufwertbar: Dictionary = {}
	var genug := {"gold": 1 << 30, "wood": 1 << 30, "ore": 1 << 30, "mercury": 1 << 30, "crystal": 1 << 30,
		"sulfur": 1 << 30, "gem": 1 << 30}
	for tier in range(1, 8):
		var basis := str(town.base_creature(tier))
		if basis == "":
			continue
		for ziel in town.upgrade_targets(basis):
			if town.check_upgrade(basis, str(ziel), 1, genug) != "":
				continue
			if not aufwertbar.has(basis): aufwertbar[basis] = []
			aufwertbar[basis].append({"nach": str(ziel), "kosten_je": town.upgrade_cost(basis, str(ziel), 1),
				"power": int(creatures.get(str(ziel), {}).get("Power", 0))})
	# I-981 (eroeffnung): Gold für eine Woche Zuwachs aller gebauten Behausungen, je Stufe die teuerste anwerbbare Form
	var wochenbedarf := 0.0
	for tier in range(1, 8):
		if town.dwelling(tier).is_empty():
			continue
		var je_gold := 0.0
		for key in town.recruitable(tier):
			je_gold = maxf(je_gold, float(town.recruit_cost(str(key), 1).get("gold", 0)))
		wochenbedarf += je_gold * float(town.weekly_growth(tier))
	return {"baubar": baubar, "anwerbbar": anwerbbar, "aufwertbar": aufwertbar, "wochenbedarf": wochenbedarf,
		"gebaeude": gebaeude, "index": index, "gebaut": Array(town.built).duplicate(), "typstufen": typstufen,
		"stadtstufe": int(town.level()), "kapitol_erlaubt": not bool(town.kapitol_woanders),   # I-645 (R108), S-790
		"fraktion": str(town.faction),                                # I-959: Posten 4 der Bauwunschliste je Stadttyp
		"maerkte": town.marktplaetze() if town.has_market() else 0,   # I-310; S-720: Eigenart allein ist kein Markt
		"maschinen": maschinen_angebot(town, held),
		"artefakte": artefakt_angebot(town, held),                    # I-976 (gold_ausgeben): der Händler der Stadt
		"heute_gebaut": int(town.last_build_day) == tag}


## Bauen und anwerben.
##
## Bauen: höchstens ein Gebäude je Zug (INV-11), und nur an Bautagen (Bauperiode
## der Spielstärke, Rules_KI_Stufen).
## Gewählt wird seit I-645 nach der Bauwunschliste des Originals (`_bau_wunsch`, R108); erst wenn
## sie nichts hergibt, das beste Verhältnis Wert zu Kosten unter dem Bezahlbaren (`_bau_waehlen`,
## mit Sparen ab SPAR_FAKTOR) als Rückfall. Anwerben danach: der stärkste bezahlbare Stapel
## zuerst, zehn Prozent bleiben als Reserve in der Stadt.
static func _stadt_planen(sicht: Dictionary, kasse: Dictionary) -> Array:
	var stadt = sicht.get("stadt")
	if stadt == null:
		return []
	var plan: Array = []
	var tag := int(sicht.get("tag", 1))
	var sp: Dictionary = Dictionary(sicht.get("spieler", {}))
	var staerke := Rules_KI_Stufen.staerke_fuer(str(sp.get("spielstaerke", "")), str(sp.get("schwierigkeit", "normal")))
	var periode := int(Rules_KI_Stufen.wert(staerke, "bauperiode"))
	var bautag: bool = not bool(stadt.get("heute_gebaut", false)) and ((tag - 1) % periode == 0)
	var neu_anwerbbar: Dictionary = {}          # I-981: Bestand der heute gebauten Grundbehausung (Zusatz eroeffnung)
	var neu_aufwertung: Dictionary = {}         # I-981: Aufwertungen der heute gebauten aufgewerteten Behausung

	var vorbehalt := _bauvorbehalt(sicht) if bautag else ""
	if bautag and bool(sicht.get("stadthalter_noetig", false)) and not _taverne_vorziehen(sicht, stadt).is_empty():
		vorbehalt = ""                          # I-979: die Taverne für den Stadthalter geht dem Bauvorbehalt (R65) vor
	if vorbehalt != "":
		# Kein Bau heute -- der Grund gehoert in den Plan wie beim Sparen (R64, R65, I-695).
		plan.append({"art": "sparen", "id": "", "grund": vorbehalt})
	elif bautag and not _taverne_vorziehen(sicht, stadt).is_empty():
		# I-300: ohne Held und ohne Taverne zuerst die Taverne -- sonst bietet keine Stadt einen Helden an.
		var tb: Dictionary = _taverne_vorziehen(sicht, stadt)
		var tk: Dictionary = Dictionary(tb.get("kosten", {}))
		if _bezahlbar(tk, kasse, 0):
			_abbuchen(tk, kasse)
			plan.append({"art": "bauen", "id": TAVERNE, "grund": "bedroht: die Taverne für einen Stadthalter (I-979)"
				if bool(sicht.get("stadthalter_noetig", false)) else "ohne Held: erst die Taverne (I-300)"})
		else:
			plan.append({"art": "sparen", "id": TAVERNE, "grund": "ohne Held: spart für die Taverne (I-300)"})
			kasse["gold"] = 0.0                 # das Gold bleibt für die Taverne
	elif bautag:
		# I-310: Mit Marktplatz zählt ein Gebäude als bezahlbar, dem nur Rohstoffe fehlen, die das Gold kaufen kann.
		var markt := {"n": Rules_Markt.wirksam(int(stadt.get("maerkte", 0))), "woche": str(sicht.get("woche", ""))}
		var wahl := {}
		if eroeffnung_heute(sicht, tag):
			wahl = _eroeffnung_wunsch(stadt, kasse, markt, tag)             # I-981: Port-Zusatz, erst Heer
		if wahl.is_empty():
			wahl = _bau_wunsch(stadt, kasse, markt)                          # I-645: die Liste des Originals (R108)
		if wahl.is_empty():
			wahl = _bau_waehlen(Array(stadt.get("baubar", [])), kasse, markt)   # Rückfall: Wert je Gold
			if wahl.has("bauen"):
				wahl["grund"] = "bestes Verhaeltnis Wert zu Kosten (%.2f)" % float(wahl.get("verhaeltnis", 0.0))
			elif wahl.has("sparen"):
				wahl["grund"] = "spart fuer %s" % str(wahl.sparen.get("id", ""))
		if wahl.has("bauen"):
			var b: Dictionary = wahl.bauen
			for kauf in Array(wahl.get("handel", [])):
				_abbuchen({"gold": float(kauf.gold)}, kasse)
				kasse[str(kauf.nach)] = float(kasse.get(str(kauf.nach), 0)) + int(kauf.male)
				plan.append({"art": "handeln", "von": "gold", "nach": str(kauf.nach), "male": int(kauf.male),
					"grund": "für %s fehlen %d %s -- am Marktplatz gekauft (I-310)" % [str(b.get("id", "")), int(kauf.male), str(kauf.nach)]})
			_abbuchen(Dictionary(b.get("kosten", {})), kasse)
			plan.append({"art": "bauen", "id": str(b.get("id", "")), "grund": str(wahl.get("grund", ""))})
			if bool(Dictionary(sicht.get("zusaetze", {})).get("eroeffnung", false)):
				neu_anwerbbar = neue_kreatur(stadt, str(b.get("id", "")))   # I-981: ihr Bestand im selben Zug
				neu_aufwertung = Dictionary(Dictionary(Dictionary(stadt.get("index", {})).get(str(b.get("id", "")), {})).get("aufwertung", {}))
		elif wahl.has("sparen"):
			# Kein Handlungseintrag -- aber der Grund gehoert in den Plan, sonst sieht
			# man in der Probe nur "die KI hat nichts gebaut" und weiss nicht, warum.
			plan.append({"art": "sparen", "id": str(wahl.sparen.get("id", "")), "grund": str(wahl.get("grund", ""))})

	# Anwerben: der teuerste Stapel zuerst -- eine starke Einheit ist mehr wert als
	# viele schwache mit derselben Goldsumme (Rules_KI_Wert.stapel_wert). Basis und
	# Aufwertung einer Stufe teilen sich den Vorrat; was der eine nimmt, fehlt dem anderen.
	var anwerbbar: Array = Array(stadt.get("anwerbbar", [])).duplicate()
	if not neu_anwerbbar.is_empty():
		anwerbbar.append(neu_anwerbbar)
	anwerbbar.sort_custom(func(a, b): return float(a.get("power", 0)) > float(b.get("power", 0)))
	# I-320: Die Zielarmee hat sieben Plätze. Was nicht hineinpasst, wird nicht eingeplant -- vorher schafft die KI
	# Platz, wo sie kann (_platz_schaffen). Ohne `anwerbe_ziel` (ältere Aufrufer) wie bisher.
	var anw = sicht.get("anwerbe_ziel")
	var ziel_armee: Array = Array(anw.get("armee", [])).duplicate(true) if anw is Dictionary else []
	var garnison: Array = Array(anw.get("garnison", [])).duplicate(true) if anw is Dictionary else []
	var am_tor: bool = anw is Dictionary and bool(anw.get("held", false))
	var aufwertbar: Dictionary = Dictionary(stadt.get("aufwertbar", {}))
	if not neu_aufwertung.is_empty():
		aufwertbar = aufwertbar.duplicate(true)
		aufwertbar.merge(neu_aufwertung, true)     # I-981: die heute gebaute aufgewertete Behausung wertet sofort auf
	var kreaturen: Dictionary = Dictionary(sicht.get("kreaturen", {}))
	var vorrat_je_stufe: Dictionary = {}
	var eroeffnung_woche: bool = bool(Dictionary(sicht.get("zusaetze", {})).get("eroeffnung", false)) and tag <= EROEFFNUNG_TAGE
	for a in anwerbbar:
		var stufe := int(a.get("tier", 0))
		if not vorrat_je_stufe.has(stufe):
			# Aufgerundet: Sonst waere die Reserve bei kleinen Vorraeten null, und am
			# naechsten Tag holte die KI auch den Rest -- eine Reserve, die nur einen
			# Tag haelt, ist keine.
			var ganz := int(a.get("max", 0))
			# I-981 (eroeffnung): in der ersten Woche ohne Reserve -- das Startgold soll zu Heer werden
			var quote := 0.0 if eroeffnung_woche else KREATUREN_RESERVE
			var reserve := int(ceil(float(ganz) * quote))
			vorrat_je_stufe[stufe] = maxi(0, ganz - reserve)
		var moeglich := int(vorrat_je_stufe[stufe])
		if moeglich <= 0:
			continue
		var je: Dictionary = Dictionary(a.get("kosten_je", {}))
		var zahl := _wie_viele(je, kasse, moeglich, RUECKLAGE_GOLD)
		if zahl <= 0:
			continue
		var key := str(a.get("key", ""))
		if anw is Dictionary and not Rules_Town.has_slot(ziel_armee, key):
			var platz := _platz_schaffen(ziel_armee, garnison, am_tor, key,
				Rules_KI_Wert.armee_wert([{"key": key, "count": zahl}], kreaturen), aufwertbar, kasse, kreaturen)
			if platz.is_empty():
				continue                      # passt nicht hinein -- nicht einplanen (Durchspielprobe B8)
			plan.append(platz)
			zahl = _wie_viele(je, kasse, zahl, RUECKLAGE_GOLD)   # das Aufwerten hat gekostet
			if zahl <= 0:
				continue
		if anw is Dictionary:
			Rules_Town.add_to_army(ziel_armee, key, zahl)
		for r in je:
			kasse[r] = float(kasse.get(r, 0)) - float(je[r]) * zahl
		vorrat_je_stufe[stufe] = moeglich - zahl
		plan.append({"art": "anwerben", "key": str(a.get("key", "")), "anzahl": zahl,
			"grund": "staerkster bezahlbarer Stapel"})
	# I-981 (eroeffnung): vorhandene Stapel aufwerten, das meiste Heer je Gold zuerst -- nach Woche 1 nur über den
	# Wochenbedarf hinaus, damit die nächste Woche angeworben werden kann
	if eroeffnung_heute(sicht, tag) and anw is Dictionary:
		var reserve := 0.0 if tag <= EROEFFNUNG_TAGE else float(stadt.get("wochenbedarf", 0))
		plan.append_array(_eroeffnung_aufwerten(ziel_armee, aufwertbar, kasse, kreaturen, reserve))
	# K-380: Kriegsmaschinen erst nach dem Anwerben (maschinen_kaufen)
	plan.append_array(maschinen_kaufen(Array(stadt.get("maschinen", [])), kasse))
	# I-976 (gold_ausgeben): was über dem Wochenbedarf liegt, wertet Grundformen auf -- erst die Zielarmee (am Tor das Heer
	# des Helden, sonst die Garnison), am Tor danach die Garnison, die er beim nächsten Besuch abholt
	if gold_ausgeben_an(sicht) and anw is Dictionary:
		var schwelle := ausgabe_schwelle(sicht)
		plan.append_array(aufwerten_ueber(ziel_armee, aufwertbar, kasse, kreaturen, schwelle, "armee" if am_tor else "garnison"))
		if am_tor:
			plan.append_array(aufwerten_ueber(garnison, aufwertbar, kasse, kreaturen, schwelle, "garnison"))
			# danach Artefakte beim Händler der Stadt für die freien Plätze des Helden (`artefakte_kaufen`)
			plan.append_array(artefakte_kaufen(Array(stadt.get("artefakte", [])), kasse, schwelle))
	return plan


## K-380: Kriegsmaschinen der Schmiede, die der Held am Tor noch nicht führt, als [{id, preis}]. Kaufen geht nur mit Held
## (Rules_Town.check_maschine); ohne Held oder Schmiede bleibt die Liste leer. I-595: auch für den Besuch unterwegs.
static func maschinen_angebot(town, held) -> Array:
	var maschinen: Array = []
	if held != null and town != null and town.has_blacksmith():
		for id in Rules_Town.KRIEGSMASCHINEN:
			if not Rules_Town.hat_maschine(held, str(id)):
				maschinen.append({"id": str(id), "preis": int(town.maschinen_preis(str(id)))})
	return maschinen


## K-380: Welche Kriegsmaschinen die KI kauft -- aus dem Gold über der Rücklage, die billigste zuerst (die
## fraktionstypische kostet ein Drittel). Kreaturen gehen vor: Eine Maschine ist der KI 250 wert (ValueOfWarMachine,
## Rules_KI_Wert.WERT_KRIEGSMASCHINE), für 1500 Gold gibt es meist mehr Armee [Annahme]. `maschinen` wie
## `maschinen_angebot`, `kasse` wird belastet. I-595: dieselbe Regel für den Stadtplan zu Zugbeginn (nach dem Anwerben)
## und für den Besuch der eigenen Stadt unterwegs (partie.gd). Liefert die Pläne {art: maschine_kaufen, id, grund}.
static func maschinen_kaufen(maschinen: Array, kasse: Dictionary) -> Array:
	var plan: Array = []
	var liste := maschinen.duplicate()
	liste.sort_custom(func(a, b): return int(a.get("preis", 0)) < int(b.get("preis", 0)))
	for m in liste:
		var preis := float(m.get("preis", 0))
		if preis <= 0.0 or float(kasse.get("gold", 0)) - preis < RUECKLAGE_GOLD:
			continue
		kasse["gold"] = float(kasse.get("gold", 0)) - preis
		plan.append({"art": "maschine_kaufen", "id": str(m.get("id", "")),
			"grund": "Gold über der Rücklage: %s für %d" % [str(m.get("id", "")), int(preis)]})
	return plan


# ------------------------------------------------------------------ Armeeplätze (I-320)
## Kein Platz für `key` in der Zielarmee (sieben Stapel, keiner davon `key`): Platz schaffen, wenn es geht.
##   1. Ist `key` die Aufwertung eines Stapels der Armee, wird der aufgewertet -- die Neuen kommen dazu.
##   2. Steht in der Armee eine Grundform neben ihrer Aufwertung, wird sie aufgewertet und legt sich dazu: ein Platz
##      frei (Grund- und aufgewertete Form nicht doppelt führen [Annahme zur Reihenfolge]).
##   3. Steht der Held am Tor, geht sein schwächster Stapel in die Garnison -- wenn der neue Stapel mehr wert ist und
##      die Garnison ihn aufnehmen kann.
## Aufgewertet wird nur, was die Kasse samt Rücklage trägt. Die Handlung ist auf `armee`, `garnison` und `kasse`
## schon angewandt; {} = kein Platz.
static func _platz_schaffen(armee: Array, garnison: Array, am_tor: bool, key: String, neu_wert: float,
		aufwertbar: Dictionary, kasse: Dictionary, kreaturen: Dictionary) -> Dictionary:
	# 1. die eigene Grundform zu `key` aufwerten
	for i in range(armee.size()):
		var von := Rules_Armeestapel.von(armee[i]).key
		for u in Array(aufwertbar.get(von, [])):
			if str(u.nach) != key:
				continue
			var kosten := _mal(Dictionary(u.kosten_je), Rules_Armeestapel.von(armee[i]).count)
			if not _bezahlbar(kosten, kasse, RUECKLAGE_GOLD):
				continue
			_abbuchen(kosten, kasse)
			var n := Rules_Armeestapel.von(armee[i]).count
			armee[i] = Rules_Armeestapel.neu(key, n).daten
			return {"art": "aufwerten", "key": von, "nach": key, "anzahl": n,
				"grund": "Platz für %s: die Grundform aufwerten (I-320)" % key}
	# 2. eine Grundform in ihre schon vorhandene Aufwertung legen
	for i in range(armee.size()):
		var von := Rules_Armeestapel.von(armee[i]).key
		for u in Array(aufwertbar.get(von, [])):
			var nach := str(u.nach)
			var j := _stapel_index(armee, nach)
			if j < 0:
				continue
			var kosten := _mal(Dictionary(u.kosten_je), Rules_Armeestapel.von(armee[i]).count)
			if not _bezahlbar(kosten, kasse, RUECKLAGE_GOLD):
				continue
			_abbuchen(kosten, kasse)
			var n := Rules_Armeestapel.von(armee[i]).count
			armee[j] = Rules_Armeestapel.neu(nach, Rules_Armeestapel.von(armee[j]).count + n).daten
			armee.remove_at(i)
			return {"art": "aufwerten", "key": von, "nach": nach, "anzahl": n,
				"grund": "Platz für %s: %s zu %s legen (I-320)" % [key, von, nach]}
	# 3. am Tor den schwächsten Stapel in die Garnison
	if am_tor:
		var schwach := -1
		var w_min := INF
		for i in range(armee.size()):
			var w := Rules_KI_Wert.armee_wert([armee[i]], kreaturen)
			if w < w_min and Rules_Town.has_slot(garnison, Rules_Armeestapel.von(armee[i]).key):
				w_min = w
				schwach = i
		if schwach >= 0 and w_min < neu_wert:
			var st: Dictionary = armee[schwach]
			Rules_Town.add_to_army(garnison, Rules_Armeestapel.von(st).key, Rules_Armeestapel.von(st).count)
			armee.remove_at(schwach)
			return {"art": "umstellen", "key": Rules_Armeestapel.von(st).key, "anzahl": Rules_Armeestapel.von(st).count,
				"grund": "Platz für %s: der schwächste Stapel bleibt in der Stadt (I-320)" % key}
	return {}


static func _stapel_index(armee: Array, key: String) -> int:
	for i in range(armee.size()):
		if Rules_Armeestapel.von(armee[i]).key == key:
			return i
	return -1


static func _mal(je: Dictionary, n: int) -> Dictionary:
	var out := {}
	for r in je:
		out[r] = float(je[r]) * n
	return out


# ------------------------------------------------------------------ Träne von Asha (I-260)
## Graben erst, wenn die Puzzlekarte genug hergibt: GrailSearchOpenPartsMinimum aufgedeckte Teile und
## GrailSearchPercentMatchNeed Prozent Sicherheit über die Grabstelle [Daten: DefaultStats.xdb/AI; Exe: FUN_00d1f2c0
## 0x00d1f2c0 -- schätzt erst ab KI+0x48 Teilen (OpenPartsMinimum) und vergleicht die beste Stelle mit KI+0x4c
## (PercentMatchNeed), protokolliert als „AI Grail guess: (x, y, z) with probability of …“; unbestätigt].
## Das Ziel `Graben` trägt `teile` und `treffer` (Prozent) aus der Weltsicht.
static func gral_graben_lohnt(z: Dictionary, staerke: String) -> bool:
	return int(z.get("teile", 0)) >= int(Rules_KI_Stufen.wert(staerke, "gral_teile_min")) \
		and int(z.get("treffer", 0)) >= int(Rules_KI_Stufen.wert(staerke, "gral_prozent"))


# ------------------------------------------------------------------ Garnison abholen (I-340)
## Was der Held aus einer Garnison aufnehmen kann: ganze Stapel, der stärkste zuerst, solange Rules_Town.has_slot sie
## lässt (gleiche Schlüssel legen sich zusammen, sonst sieben Plätze). Die Eingaben bleiben unverändert.
static func abholbar(held_armee: Array, garnison: Array, kreaturen: Dictionary) -> Array:
	var armee: Array = held_armee.duplicate(true)
	var sortiert: Array = garnison.duplicate(true)
	sortiert.sort_custom(func(a, b): return Rules_KI_Wert.armee_wert([a], kreaturen) > Rules_KI_Wert.armee_wert([b], kreaturen))
	var out: Array = []
	for st in sortiert:
		var key := Rules_Armeestapel.von(st).key
		var n := Rules_Armeestapel.von(st).count
		if n <= 0 or not Rules_Town.has_slot(armee, key):
			continue
		Rules_Town.add_to_army(armee, key, n)
		out.append({"key": key, "count": n})
	return out


## Lohnt der Weg zur eigenen Stadt, um ihre Garnison abzuholen? Ja, sobald es etwas gibt: Im Original nimmt jeder Held
## in der eigenen Stadt Garnisonsstapel, solange sein Wert steigt, ohne Schwelle [Exe: FUN_00d16920, R141]. Bis I-765 lag
## hier `SupplyDayIncomes` × Tageseinkommen als Schwelle -- das Original liest SupplyDayIncomes nur in der
## Rohstoffbewertung (FUN_00d97e40, R141). `_tageseinkommen` bleibt für die Aufrufer stehen.
static func abholen_lohnt(anwerbewert: float, _tageseinkommen: float) -> bool:
	return anwerbewert > 0.0


# ------------------------------------------------------------------ Heldenrollen (I-765, R141)
## Wie viele Kommandanten: `max(1, min(Helden, (Städte + 1) div 3 + 1, Städte))` [Exe: FUN_00c304e0 0xc3059d; R141; bestätigt für Helden ≥ 1: Emulation (r141_heldenrollen, 1464 Fälle, R-993; bei 0 Helden überspringt das Original die Rechnung)].
static func kommandanten_zahl(helden: int, staedte: int) -> int:
	return maxi(1, mini(helden, mini(floori((staedte + 1) / 3.0) + 1, staedte)))


## Gewicht eines Helden in der Rollenvergabe: `(1 + Stufe · ArmyPowerCoefBonusPerHeroLevel) · RolesSpread[heutige
## Rolle]` -- die heutige Rolle wirkt als Trägheit [Exe: FUN_00c3b290, FUN_00cb26e0; Daten: 0,1 und
## RolesSpread*Multiplier; R141; bestätigt: Emulation (r141_heldenrollen, 656 Fälle, R-993; Original rechnet float zur Null)].
static func rollen_gewicht(stufe: int, rolle: String) -> float:
	var spread: float = float(Rules_KI_Wert.ROLLEN_GEWICHT.get(rolle if rolle != "" else "freiberufler", 1.0))
	return (1.0 + float(stufe) * Rules_KI_Wert.ARMEE_STUFEN_BONUS) * spread


## Die Rollen eines KI-Spielers für heute [Exe: FUN_00c304e0, FUN_00c37fa0; R141; Sortierrichtung und Zahl bestätigt: Emulation (r141_heldenrollen, R-993), Partnerwahl unbestätigt]. `helden`:
## [{name, stufe, rolle (die von gestern), partner (der von gestern), feld: [x, y, Etage], frei (false: RoleMode
## FREEMAN/HERMIT des Kartenskripts -- bleibt Freelancer)}]. Die n schwersten werden Kommandant (n: kommandanten_zahl;
## die schwersten: Liste aufsteigend sortiert, Commander vom Ende genommen -- bestätigt: Emulation R-993; unter Gleichen entscheidet im Original eine nicht stabile Mischsortierung); jeder Kommandant behält seinen Partner, wenn der
## Sammler oder Versorger war und frei ist, sonst bekommt er den nächsten freien Helden (Luftlinie). Der Partner ist
## zunächst Sammler -- Versorger wird er über `versorger_oder_sammler`, das der Aufrufer mit der simulierten Übergabe
## fragt. Alle übrigen: Freelancer (""). Liefert {name: {"rolle", "partner"}}.
## I-980, Port-Zusatz `hauptheld` (`hauptheld` true) [Annahme: Port-Strategie]: Wer weder Kommandant noch dessen Partner
## ist, wird nicht Freelancer, sondern Sammler beim nächsten Kommandanten (Luftlinie) -- so kann ihn der Aufrufer am
## nächsten Tag zum Versorger machen (`versorger_oder_sammler`), und das Heer, das er am Schloss abholt, geht an den
## Kommandanten, dem der Zusatz die Truhen vorbehält. Ohne das trug ein Freelancer, der die Garnison abholte, das Heer
## (Erbschaft_v4, Saat 1, PLAYER_4: Tag 35 55 390 bei einem Helden der Stufe 3), und der Kommandant der Stufe 7 stand von
## Tag 7 bis 84 ohne Ziel [Port: Lauf I-980 v3]. Ihn stattdessen zum Kommandanten zu machen (Lauf v4: Rolle nach Stärke)
## ließ die Rolle mit jeder abgeholten Garnison zu einem frischen Helden springen.
static func rollen_vergeben(helden: Array, staedte: int, hauptheld: bool = false) -> Dictionary:
	var aus: Dictionary = {}
	var kandidaten: Array = []
	for h in helden:
		aus[str(h.get("name", ""))] = {"rolle": "", "partner": ""}
		if bool(h.get("frei", true)):
			kandidaten.append(h)
	if kandidaten.is_empty():
		return aus
	kandidaten.sort_custom(_schwerer)
	var n := kommandanten_zahl(kandidaten.size(), staedte)
	var frei: Array = kandidaten.slice(n)
	for c in kandidaten.slice(0, n):
		var cname := str(c.get("name", ""))
		aus[cname].rolle = ROLLE_KOMMANDANT
		var partner = null
		if str(c.get("rolle", "")) == ROLLE_KOMMANDANT:
			for f in frei:
				if str(f.get("name", "")) == str(c.get("partner", "")) and str(f.get("rolle", "")) in [ROLLE_SAMMLER, ROLLE_VERSORGER]:
					partner = f
		if partner == null:
			var best := INF
			for f in frei:
				var d := _abstand2(Array(c.get("feld", [0, 0, 0])), Array(f.get("feld", [0, 0, 0])))
				if d < best:
					best = d
					partner = f
		if partner == null:
			continue
		frei.erase(partner)
		var pname := str(partner.get("name", ""))
		aus[cname].partner = pname
		aus[pname] = {"rolle": ROLLE_SAMMLER, "partner": cname}
	if hauptheld:
		for f in frei:
			var naechster := ""
			var best_d := INF
			for c in kandidaten.slice(0, n):
				var d := _abstand2(Array(c.get("feld", [0, 0, 0])), Array(f.get("feld", [0, 0, 0])))
				if d < best_d:
					best_d = d
					naechster = str(c.get("name", ""))
			aus[str(f.get("name", ""))] = {"rolle": ROLLE_SAMMLER, "partner": naechster}
	return aus


## Sortierung der Rollenvergabe: das größere Gewicht zuerst, bei Gleichstand nach Namen (reproduzierbar).
static func _schwerer(a: Dictionary, b: Dictionary) -> bool:
	var ga := rollen_gewicht(int(a.get("stufe", 1)), str(a.get("rolle", "")))
	var gb := rollen_gewicht(int(b.get("stufe", 1)), str(b.get("rolle", "")))
	if ga != gb:
		return ga > gb
	return str(a.get("name", "")) < str(b.get("name", ""))


static func _abstand2(a: Array, b: Array) -> float:
	var dx := float(a[0]) - float(b[0]) if a.size() > 0 and b.size() > 0 else 0.0
	var dy := float(a[1]) - float(b[1]) if a.size() > 1 and b.size() > 1 else 0.0
	var de := (float(a[2]) - float(b[2])) * PARTNER_EBENE_GEWICHT if a.size() > 2 and b.size() > 2 else 0.0
	return dx * dx + dy * dy + de * de


## Versorger oder Sammler: nur wenn der Kommandant schon gestern Kommandant und der Partner schon Sammler/Versorger war,
## und die simulierte Übergabe hebt den Heldenwert des Kommandanten um mehr als VERSORGER_FAKTOR [Exe: FUN_00d96a60;
## R141]. Bei der Erstvergabe also immer Sammler.
static func versorger_oder_sammler(kommandant_gestern: String, partner_gestern: String, faktor: float) -> String:
	if kommandant_gestern == ROLLE_KOMMANDANT and partner_gestern in [ROLLE_SAMMLER, ROLLE_VERSORGER] \
			and faktor > VERSORGER_FAKTOR:
		return ROLLE_VERSORGER
	return ROLLE_SAMMLER


## Übergabe zwischen eigenen Helden, gierig: je Runde der eine Stapel des Gebers, der den Armeewert des Empfängers am
## meisten hebt (ganz, wenn ein Platz frei ist oder er sich zu einem Stapel legt), bis keiner mehr hilft [Exe:
## FUN_00cb4fd0; R141 -- dort der Heldenwert R107, dessen Armeeteil hier allein zählt]. Der Geber behält einen Stapel
## (Port-Regel „Ein Held braucht mindestens eine Kreatur“; ob das Original einen zurückhält, ist offen, FUN_00cba550).
## Die Eingaben bleiben unverändert; liefert {"empfaenger", "geber", "gegeben"}.
static func uebergabe_gierig(empfaenger: Array, geber: Array, kreaturen: Dictionary, geber_behaelt_einen: bool = true) -> Dictionary:
	var e: Array = empfaenger.duplicate(true)
	var g: Array = Rules_Armeestapel.reihe(geber).map(func(st): return {"key": st.key, "count": st.count})
	var gegeben: Array = []
	while not g.is_empty():
		if geber_behaelt_einen and g.size() <= 1:
			break
		var basis := Rules_KI_Wert.armee_wert(e, kreaturen)
		var best := -1
		var best_gewinn := 0.0
		for i in g.size():
			if not Rules_Town.has_slot(e, str(g[i].key)):
				continue
			var probe: Array = e.duplicate(true)
			Rules_Town.add_to_army(probe, str(g[i].key), int(g[i].count))
			var gewinn := Rules_KI_Wert.armee_wert(probe, kreaturen) - basis
			if gewinn > best_gewinn:
				best_gewinn = gewinn
				best = i
		if best < 0:
			break
		Rules_Town.add_to_army(e, str(g[best].key), int(g[best].count))
		gegeben.append(g[best])
		g.remove_at(best)
	return {"empfaenger": e, "geber": g, "gegeben": gegeben}


# ------------------------------------------------------------------ Beschwörung des Kommandanten (I-795, R142)
## Was der Kommandant mit „Kreaturentransfer“ aus der Garnison der nächsten eigenen Stadt holte: gierig Stapel für Stapel,
## was seinen Armeewert hebt (FUN_00cb6780, Variante ohne Kauf), je Stapel so viele, wie das Mana trägt -- 1 Mana je
## Kreatur mit dem Wochenfaktor (Rules_Magic.transfer_kosten, R-695). Die Garnison darf leer werden. Gezaubert wird bei
## `gewinn` > 0, ohne Schwelle [Exe: FUN_00c33b30; R142]. Die Variante mit KI-Kauf (FUN_00cb5310) baut der Port nicht.
## Liefert {"armee", "quelle", "kosten", "gewinn"}; die Eingaben bleiben unverändert.
static func beschwoerung_planen(armee: Array, quelle: Array, kreaturen: Dictionary, mana: int, week_id: String = "") -> Dictionary:
	var a: Array = armee.duplicate(true)
	var q: Array = Rules_Armeestapel.reihe(quelle).map(func(st): return {"key": st.key, "count": st.count})
	var kosten := 0
	var vorher := Rules_KI_Wert.armee_wert(a, kreaturen)
	while not q.is_empty():
		var basis := Rules_KI_Wert.armee_wert(a, kreaturen)
		var best := -1
		var best_n := 0
		var best_gewinn := 0.0
		for i in q.size():
			if not Rules_Town.has_slot(a, str(q[i].key)):
				continue
			var n := Rules_Magic.transfer_moeglich(int(q[i].count), mana - kosten, week_id)
			if n <= 0:
				continue
			var probe: Array = a.duplicate(true)
			Rules_Town.add_to_army(probe, str(q[i].key), n)
			var gewinn := Rules_KI_Wert.armee_wert(probe, kreaturen) - basis
			if gewinn > best_gewinn:
				best_gewinn = gewinn
				best = i
				best_n = n
		if best < 0:
			break
		Rules_Town.add_to_army(a, str(q[best].key), best_n)
		kosten += Rules_Magic.transfer_kosten(best_n, week_id)
		q[best].count = int(q[best].count) - best_n
		if int(q[best].count) <= 0:
			q.remove_at(best)
	return {"armee": a, "quelle": q, "kosten": kosten, "gewinn": Rules_KI_Wert.armee_wert(a, kreaturen) - vorher}


# ------------------------------------------------------------------ Fertigkeitenwahl (I-795, R142)
## Fraktionsnamen der Spieldaten (Skills.xdb AIRacesValues) zu den Fraktionen der Heldenklassen (Rules_Hero).
const KI_FRAKTION := {"Preserve": "Sylvan", "Dwarf": "Fortress", "Orcs": "Stronghold"}

## Wert einer angebotenen Fertigkeit oder Fähigkeit für die KI: `AIRacesValues[Fraktion des Helden][Rolle]` --
## Kommandant CommanderValue, Sammler und Versorger CollectorSupplierValue, Freelancer FreelancerValue [Daten:
## Skills.xdb, data/skills.json `ki_werte`; Exe: FUN_00d96bb0; R142; bestätigt: Emulation (r142_rohstoffwerte, 7072 Fälle, R-993)]. Ohne Eintrag 0.
static func fertigkeit_wert(id: String, fraktion: String, rolle: String) -> int:
	var je: Dictionary = Dictionary(Dictionary(Rules_Skills.data().get("ki_werte", {})).get(id, {}))
	var t: Array = Array(je.get(str(KI_FRAKTION.get(fraktion, fraktion)), []))
	if t.size() < 3:
		return 0
	if rolle == ROLLE_KOMMANDANT:
		return int(t[0])
	if rolle == ROLLE_SAMMLER or rolle == ROLLE_VERSORGER:
		return int(t[1])
	return int(t[2])


## Welches Angebot die KI nimmt (Index in `werte`, -1 ohne Angebot) [Exe: FUN_00d84730 0xd84cf0–0xd84dd8; R142; bestätigt: Emulation (r142_rohstoffwerte, 1304 Fälle, R-993)]: der
## Reihe nach -- ist die Liste nicht leer und der Wert kleiner als der beste, übersprungen; ist er größer (der beste
## beginnt bei 0), die Liste geleert; dann in die Liste. Gezogen wird gleichverteilt unter der Liste. Ein negatives erstes
## Angebot bleibt so in der Liste, solange kein späteres über 0 liegt -- wie im Original. Ohne Würfel das erste.
static func fertigkeit_waehlen(werte: Array, rng: RandomNumberGenerator = null) -> int:
	var best := 0
	var liste: Array = []
	for i in werte.size():
		var v := int(werte[i])
		if not liste.is_empty() and v < best:
			continue
		if v > best:
			liste.clear()
			best = v
		liste.append(i)
	if liste.is_empty():
		return -1
	return int(liste[rng.randi_range(0, liste.size() - 1)]) if rng != null else int(liste[0])


## I-980, Port-Zusatz `hauptheld` [Annahme: Port-Strategie, Nutzerentscheid 15.10.2026; Grundsatz I-974]: Auf
## Erbschaft_v4 kommt die Erfahrung der KI in den ersten Wochen fast ganz aus Truhen (179 auf der Karte; Tag 7 je KI 3 000
## bis 9 000 Erfahrung aus Truhen gegen 200 bis 1 900 aus Kämpfen [Port: Lauf I-980 vorher, Saat 1 und 4]) -- und die
## öffneten meist die Sammler am Schloss. Die höchste Stufe trug dann ein Held ohne Heer (Stufen 7/3K/1: K der
## Kommandant), der Kommandant kämpfte mit Stufe 2-4 und dem Stufenfaktor 1 (R154). Mit dem Zusatz sind Truhen nur ein
## Ziel des Kommandanten (und des einzigen Helden), und nur er nimmt die Erfahrung; wer sonst eine öffnet (Weg, Skript),
## nimmt das Gold.
## `rolle`: heutige Rolle des Helden (ROLLE_*, "" = Freelancer oder ohne Vergabe), `helden`: Zahl der Helden des Spielers.
## `kommandant_gebunden` (27.10.): Hält der Kommandant heute eine bedrohte Stadt (Leine I-979, Halt R106) -- im Hot-Seat-Lauf
## vom 27.10. (Saat 1, Vorgabe mit `stadt_halten`) Spieler 6 an 18 von 19 Tagen --, ist die Truhe für jeden ein Ziel und
## gibt dem, der sie öffnet, die Erfahrung wie ohne den Zusatz; sonst blieben die Truhen liegen (Spieler 6: Tag 14 keine
## Truhe geöffnet, ohne Zusatz 9 500 Erfahrung aus Truhen [Port: Läufe I-980, 27.10.2026]).
static func truhe_ziel(rolle: String, helden: int, kommandant_gebunden: bool = false) -> bool:
	return rolle == ROLLE_KOMMANDANT or helden <= 1 or kommandant_gebunden


## Erfahrung statt Gold aus der Truhe (I-945 / I-980): ohne Held nie; mit `hauptheld` nur der Kommandant (bzw. der einzige
## Held, oder jeder, solange der Kommandant gebunden ist); und nur, wenn der Plan des Tages das Gold nicht braucht
## (`gold_gebraucht`, I-945).
static func truhe_erfahrung(hat_held: bool, gold_gebraucht: bool, hauptheld: bool = false, rolle: String = "",
		helden: int = 1, kommandant_gebunden: bool = false) -> bool:
	if not hat_held or gold_gebraucht:
		return false
	return not hauptheld or truhe_ziel(rolle, helden, kommandant_gebunden)


## I-980, Port-Zusatz `hauptheld` [Annahme: Port-Strategie, Nutzerentscheid 15.10.2026; Grundsatz I-974]: Im Scheinkampf
## zweier Computerspieler (R155) flieht der Held, der verliert, statt zu fallen. Im Original fällt er: Der Rückzug der
## Kampf-KI (R159, Kampf::f_00bb6db0) entscheidet nur im ausgespielten Kampf, nicht im Scheinkampf. Gefallen ist er für
## seinen Spieler dauerhaft gesperrt (R-985) -- mit dem Kommandanten verlor die Port-KI ihre ganze Erfahrung (Liga
## Saat 97300 mit `hauptheld`: Median der besten Stufe Tag 28 9, Tag 42 7 [Port: Lauf I-980, 22.10.2026]). Geflohen
## wartet er mit Stufe, Fertigkeiten und Artefakten in der eigenen Taverne (R-985), und der Rückkauf (I-925,
## `rueckkauf_vorrang`) holt ihn zurück. Bedingungen wie beim Rückzug der Kampf-KI (R159): Flucht erlaubt (`flucht_grund`
## leer: Taverne, keine Fesseln, R-955), kein wertloser Held (Artefaktwert ≥ RUECKZUG_ARTEFAKT_MIN oder Erfahrung ≥
## RUECKZUG_XP_MIN, Billig-Sperre) und Gold für den Rückkauf: (Helden + 4) · 500 (die Goldreserve des zweiten Zweigs,
## Lösegeld 0) [Exe: Kampf::f_00bb6db0, FUN_00c1c210; bestätigt: Emulation (r159_rueckzug, R-998) -- die Anwendung auf den
## Scheinkampf ist die Annahme].
static func scheinflucht(flucht_grund: String, xp: int, artefaktwert: float, gold: int, helden: int) -> bool:
	if flucht_grund != "":
		return false
	if artefaktwert < Rules_KI_Kampf.RUECKZUG_ARTEFAKT_MIN and xp < Rules_KI_Kampf.RUECKZUG_XP_MIN:
		return false
	return float(gold) >= float(maxi(1, helden) + 4) * float(Rules_KI_Kampf.RUECKZUG_LOESEGELD_JE_HELD)


## I-980, Port-Zusatz `hauptheld` [Annahme: Port-Strategie]: Aus dem Tavernenangebot den Helden mit der höchsten Stufe --
## ein Geschlagener anderer Spieler steht nach R-985 mit Stufe, Fertigkeiten und Artefakten im Angebot. Ohne den Zusatz
## nimmt die KI den ersten (`_held_planen`). `stufen` gehört Index für Index zu `angebot`; leer oder kürzer = Stufe 1.
## Bei Gleichstand der erste. -1 bei leerem Angebot.
## KI-Wissen (Zusatz `strategiewissen`): `werte` = Heldenwert der Spezialisierung je Angebot (Rules_KI_Wissen.heldenwert);
## bei gleicher Stufe gewinnt der höhere Heldenwert. Leer = wie bisher.
static func angebot_wahl(angebot: Array, stufen: Array, werte: Array = []) -> int:
	var beste := -1
	var beste_stufe := 0
	var bester_wert := -1
	for i in range(angebot.size()):
		var st := int(stufen[i]) if i < stufen.size() else 1
		var wt := int(werte[i]) if i < werte.size() else 0
		if beste < 0 or st > beste_stufe or (st == beste_stufe and wt > bester_wert):
			beste = i
			beste_stufe = st
			bester_wert = wt
	return beste


## Was eine Rolle als Ziel annimmt [Exe: FUN_00d950e0; R141]: Freelancer und Kommandant alles (beim Kommandanten engt das
## Original Fernes auf bestimmte Objektarten ein, die nicht aufgelöst sind [Annahme: alles]); der Sammler im
## Tschebyschew-Abstand unter RolesCollectorFreeScanMaxMoves (5) alles, weiter weg nur Eigenes (`eigen`); der Versorger
## unter RolesSupplierFreeScanMaxMoves (10) alles, weiter weg nur das Treffen mit seinem Kommandanten oder einen heute
## erreichbaren Helden. Das Treffen (`art` "treffen") ist nur ein Ziel des Versorgers.
static func _rolle_nimmt(rolle: String, held: Dictionary, z: Dictionary) -> bool:
	var art := str(z.get("art", ""))
	if art == "treffen":
		return rolle == ROLLE_VERSORGER
	if rolle != ROLLE_SAMMLER and rolle != ROLLE_VERSORGER:
		return true
	var a: Array = Array(held.get("tile", [0, 0]))
	var b: Array = Array(z.get("tile", [0, 0]))
	var weit := maxi(absi(int(a[0]) - int(b[0])), absi(int(a[1]) - int(b[1])))
	if weit < int(Rules_KI_Wert.ROLLEN_FREISUCHE.get(rolle, 0)):
		return true
	if rolle == ROLLE_SAMMLER:
		return bool(z.get("eigen", false))
	return art == "AdvMapHero" and int(z.get("kosten", 1 << 30)) <= int(held.get("mp", 0))


# ------------------------------------------------------------------ Helden (I-300)
## Wie viele Helden die KI höchstens selbst führen will: HireHeroesBase + HireHeroesPerTown × Städte
## [Exe: HIRE_HEROES 0x00c31360, 0xc313df–0xc31489; R160, Base und PerTown am Original bestätigt, I-440/I-997].
## Ohne Deckel: HireHeroesGlobalLimit gilt nicht je Spieler, sondern als Summe aller KI-Spieler (`helden_global_voll`).
static func helden_soll(staerke: String, staedte: int) -> int:
	var basis := int(Rules_KI_Stufen.wert(staerke, "helden_basis"))
	var je_stadt := int(Rules_KI_Stufen.wert(staerke, "helden_je_stadt"))
	return basis + je_stadt * maxi(0, staedte)


## HireHeroesGlobalLimit (I-998): Das Original vergleicht die Summe der Helden aller KI-Spieler mit dem Limit und wirbt
## nie an, wenn sie es erreicht -- aber erst, wenn der Spieler selbst schon einen Helden führt (ohne Held wirbt er immer
## an) [Exe: HIRE_HEROES 0x00c31360; R160, bestätigt am Original 11.10.2026, I-440]. `gesamt` = Helden aller KI-Spieler.
static func helden_global_voll(staerke: String, eigene: int, gesamt: int) -> bool:
	return eigene >= 1 and gesamt >= int(Rules_KI_Stufen.wert(staerke, "helden_limit"))


## Einen Helden anwerben, solange die KI weniger führt, als sie will (helden_soll, gedeckelt durch
## KI_GEFUEHRTE_HELDEN). Gewählt wird ein Rückkehrer aus ihrer Taverne -- der mit der höchsten Stufe, er bringt Stufe,
## Fertigkeiten und nach einer Kapitulation seine Restarmee mit (A-060) --, sonst der erste im Wochenangebot der Stadt
## [Annahme: welchen Helden das Original wählt, ist nicht gelesen]. Reicht das Gold nicht, spart sie dafür: Die Kasse
## wird um den Preis gemindert, damit Bau und Anwerben des Tages ihn nicht verbrauchen.
static func _held_planen(sicht: Dictionary, kasse: Dictionary, staerke: String, sparen: bool = true) -> Array:
	var tav = sicht.get("taverne")
	if not (tav is Dictionary):
		return []
	var soll := helden_soll(staerke, int(tav.get("staedte", 1)))
	# I-925: über das Soll hinaus nur der Rückkauf des Hauptmanns (`rueckkauf_vorrang`); GlobalLimit gilt immer
	if int(tav.get("helden", 0)) >= soll and not rueckkauf_vorrang(tav):
		return []
	# I-998: GlobalLimit als Summe aller KI-Spieler (`helden_ki`; ohne Angabe die eigenen Helden)
	if helden_global_voll(staerke, int(tav.get("helden", 0)), int(tav.get("helden_ki", tav.get("helden", 0)))):
		return []
	var wahl := {}
	for r in Array(tav.get("rueckkehrer", [])):
		if wahl.is_empty() or int(r.get("stufe", 1)) > int(wahl.get("stufe", 1)):
			wahl = {"name": str(r.get("name", "")), "stufe": int(r.get("stufe", 1)), "rueck": true}
	# I-980 (hauptheld): `angebot_stufen` liefert partie.gd nur mit dem Zusatz -- dann zählt das Angebot nach der Stufe mit,
	# ein Geschlagener anderer Spieler mit höherer Stufe schlägt auch den eigenen Rückkehrer (`angebot_wahl`)
	var angebot: Array = Array(tav.get("angebot", []))
	var stufen: Array = Array(tav.get("angebot_stufen", []))
	var hwerte: Array = Array(tav.get("angebot_heldenwert", []))      # KI-Wissen (strategiewissen): Heldenwert je Angebot
	if not angebot.is_empty() and (wahl.is_empty() or not stufen.is_empty()):
		var i_w := angebot_wahl(angebot, stufen, hwerte) if not (stufen.is_empty() and hwerte.is_empty()) else 0
		var st_w := int(stufen[i_w]) if i_w < stufen.size() else 1
		if wahl.is_empty() or st_w > int(wahl.get("stufe", 1)):
			wahl = {"name": str(angebot[i_w]), "stufe": st_w, "rueck": false}
	if wahl.is_empty():
		return []
	var preis := int(tav.get("preis", 0))
	if not sparen and float(kasse.get("gold", 0)) - RUECKLAGE_GOLD < preis:
		return []                          # I-390: ein weiterer Held nur vom Übrigen
	kasse["gold"] = float(kasse.get("gold", 0)) - preis
	if float(kasse.get("gold", 0)) < 0.0:
		return [{"art": "sparen", "id": "held", "grund": "spart für einen Helden (%d Gold)" % preis}]
	return [{"art": "held_anwerben", "name": str(wahl.name), "rueck": bool(wahl.rueck), "ort": str(tav.get("ort", "")),
		"preis": preis, "grund": "%s (%s)" % ["ohne Held" if int(tav.get("helden", 0)) == 0 else "zu wenige Helden",
			"Rückkehrer Stufe %d" % int(wahl.stufe) if bool(wahl.rueck) else "Wochenangebot"]}]


## I-925: Wartet in der Taverne ein Rückkehrer, der eine höhere Stufe hat als jeder Held, den die KI noch führt
## (`taverne.beste_stufe`) -- ihr geflohener oder kapitulierter Hauptheld --, kauft sie ihn zurück, sobald das Gold
## reicht: vor Bau und Anwerben und auch über das Heldensoll hinaus. [Annahme nach dem Nutzermuster: Flucht, dann Ossir
## für 2500 zurückgekauft, 55_spielweise_nutzer.md b59/60 → b75; welche Helden das Original zurückkauft, ist nicht
## gelesen. Wem der Held nach der Flucht gehört (eigene Taverne oder alle), misst R-985.]
static func rueckkauf_vorrang(tav) -> bool:
	if not (tav is Dictionary) or not (tav as Dictionary).has("beste_stufe"):
		return false
	for r in Array(tav.get("rueckkehrer", [])):
		if int(r.get("stufe", 1)) > int(tav.get("beste_stufe", 0)):
			return true
	# I-980 (hauptheld, `angebot_stufen` nur mit dem Zusatz): ebenso ein angebotener Geschlagener eines anderen Spielers
	# ab ANGEBOT_VORRANG_STUFE, der über dem besten eigenen Helden steht [Annahme: Port-Strategie]
	for st in Array(tav.get("angebot_stufen", [])):
		if int(st) >= ANGEBOT_VORRANG_STUFE and int(st) > int(tav.get("beste_stufe", 0)):
			return true
	return false


## I-980 (hauptheld): Ab dieser Stufe wirbt die KI einen angebotenen fremden Helden vor Bau und Anwerben und über das
## Heldensoll hinaus an, wenn er über ihrem besten steht [Annahme: Port-Strategie -- ein Held der Stufe 5 hat rund 4 600
## Erfahrung, Stufe 2–4 bringen die Truhen der ersten Tage jedem Kommandanten].
const ANGEBOT_VORRANG_STUFE := 5


## Die Taverne dieser Stadt, wenn die KI sie vorziehen muss: kein Held, keine eigene Stadt mit Taverne, und hier ist
## sie freigeschaltet. Sonst {}.
static func _taverne_vorziehen(sicht: Dictionary, stadt: Dictionary) -> Dictionary:
	# I-979 (Port-Zusatz stadt_halten): Die bedrohte Stadt hat keine Taverne -- ohne sie gibt es keinen Stadthalter
	# (`Partie._ki_stadthalter`); Erbschafts-Startstädte stehen mit zwei Gebäuden ohne Taverne da [Port: Lauf I-979].
	var halter := bool(sicht.get("stadthalter_noetig", false))
	if not halter and (not bool(sicht.get("ohne_held", false)) or sicht.get("taverne") is Dictionary):
		return {}
	for b in Array(stadt.get("baubar", [])):
		if str(b.get("id", "")) == TAVERNE:
			return b
	return {}


# ------------------------------------------------------- Bauwunsch (R108, I-645)
## Die Bauwunschliste des Originals **[Exe: FUN_00d190c0 0x00d190c0–0x00d193e9; bestätigt: Emulation
## (r108_bauentscheidung, 5864 Fälle, R-993)]**: je Posten der Gebäudetyp (TB_-Enum) und die Zielstufe; der erste
## Posten, dessen nächste Stufe die Stadt kennt und noch nicht hat, ist der Wunsch, höchste Stufe zuerst. Halle bis
## Kapitol (3, wenn das Kapitol nicht erlaubt ist), die sieben Behausungen Stufe 1, Fort → Zitadelle → Burg, Silo
## (Stufe 2, sonst Marktplatz), die Aufwertungen, die Gilde. Reihenfolge und „höchste Stufe zuerst" stimmen in allen
## vergleichbaren Fällen. Port bewusst anders, beides Port-Strategie (die KI soll immer etwas bauen wollen):
## * Gilde: der Port wünscht die höchste Gildestufe bis 5, die die Stadt kennt [Exe: FUN_00d190c0 0xd1930e; bestätigt:
##   Emulation (r108_bauentscheidung, R-993); Port bewusst anders: Port-Strategie — Original: fragt nur (Gilde, 5) und
##   überlässt die Kette 1…4 dem Ablauf; in einer Stadt ohne Gilde 5 überspringt es die Gilde].
## * Posten 7 (`bau_wuensche`, die zwei Schleifen am Ende): erst jedes freigeschaltete, dann jedes ungebaute Gebäude der
##   Stadt [Exe: FUN_00d190c0 0xd1939c–0xd193cc; bestätigt: Emulation (r108_bauentscheidung, R-993); Port bewusst anders:
##   Port-Strategie — Original: sucht in seiner Gebäudetabelle (Index −1…45, verfügbar und ungebaut) und wünscht sonst
##   nichts (26); die erste Schleife holt auch die Halle 4 zurück, die die Liste bei Kapitolsperre auf 3 kappt].
## I-959, Posten 4 aufgelöst: Die Gebäudetabelle (Stadt-Steckplatz 0x4c = CAdvMapTown::vslot19_o248 0x00ac8ad0) sucht im
## statischen Feld DAT_010909b0 (47 Einträge {Schlüssel, Stadttyp (2 = jede), TB-Typ, Stufe}) den Schlüssel für den Typ
## der Stadt (Steckplatz 0xd4), sonst 26. Schlüssel 29 = (Stadttyp 6 Dungeon, TB_SPECIAL_4, 1) = Handelsgilde, Schlüssel 24
## = (Stadttyp 5 Academy, TB_SPECIAL_4, 1) = Schatzhöhle; Schlüssel 46 = (jede Stadt, TB_TOWN_HALL, 4) = Kapitol [Exe:
## DAT_010909b0, gelesen I-959; Stadttypen 3…10 = Haven, Preserve, Academy, Dungeon, Necromancy, Inferno, Dwarves,
## Stronghold -- dieselbe Reihenfolge wie AIRacesValues (R142) und von den Sondergebäuden der Tabelle gegen
## data/towns.json bestätigt (Dungeon Altar 2 Stufen + TB_SPECIAL_6, Dwarves/Stronghold TB_SPECIAL_1 in 3 Stufen)].
## Posten 4 steht zwischen Markt und den Aufwertungen und gilt auch „dringend“; „verfügbar“ (Steckplatz 0x40) liest der
## Port als: die Stadt kennt das Gebäude [Annahme].
## „dringend“ (I-959 aufgelöst): FUN_00d16f00 geht die nicht bedrohten Städte durch und ruft FUN_00d17df0(Stadt, Merker);
## der Merker ist 0, bis in einer Stadt heute gebaut wurde, danach 1 -- er wird als Stapelargument [esp+0x108] an
## FUN_00d190c0 durchgereicht (0xd17e6a; gelesen, unbestätigt) [Exe: FUN_00d16f00, FUN_00d17df0]. „Dringend“ heißt also
## „Folgestadt“: Behausungen beider Stufen, Fort 3…1 an seinem Platz und die Gilde entfallen, die Burg (Fort 3, nur diese
## Stufe) wird nach der Liste doch gefragt [Exe: FUN_00d190c0 0xd192af → 0xd19352; bestätigt: Emulation
## (r108_bauentscheidung, R-993; Port seit I-959: `stadt.dringend`)]. Der Port setzt `dringend` nicht (scripts/partie.gd
## plant jede Stadt für sich) -- dort fehlt der Merker über die Städte. Die Kapitolsperre des Originals (Halle nur bis 3,
## wenn CPlayer::vslot53_o28 ja sagt -- Schlüssel 46 in einer anderen Stadt, s. o.) steht seit S-790 in der Sicht:
## `stadt_sicht` setzt `kapitol_erlaubt` aus `Rules_Town.kapitol_woanders` (das Königreich setzt es).
## Posten: [Typ, Zielstufe, Zusatz]; Zusatz `dringend_nicht` (entfällt in der Folgestadt), `fraktion` (nur dieser
## Stadttyp), `nur_ziel` (nur genau die Zielstufe).
const BAUWUNSCH: Array = [
	["TB_TOWN_HALL", 4, {}],
	["TB_DWELLING_1", 1, {"dringend_nicht": true}], ["TB_DWELLING_2", 1, {"dringend_nicht": true}],
	["TB_DWELLING_3", 1, {"dringend_nicht": true}], ["TB_DWELLING_4", 1, {"dringend_nicht": true}],
	["TB_DWELLING_5", 1, {"dringend_nicht": true}], ["TB_DWELLING_6", 1, {"dringend_nicht": true}],
	["TB_DWELLING_7", 1, {"dringend_nicht": true}],
	["TB_FORT", 3, {"dringend_nicht": true}],
	["TB_MARKETPLACE", 2, {}],
	["TB_SPECIAL_4", 1, {"fraktion": "Dungeon"}],        # Posten 4, Schlüssel 29: Handelsgilde (I-959)
	["TB_SPECIAL_4", 1, {"fraktion": "Academy"}],        # Posten 4, Schlüssel 24: Schatzhöhle (I-959)
	["TB_DWELLING_1", 2, {"dringend_nicht": true}], ["TB_DWELLING_2", 2, {"dringend_nicht": true}],
	["TB_DWELLING_3", 2, {"dringend_nicht": true}], ["TB_DWELLING_4", 2, {"dringend_nicht": true}],
	["TB_DWELLING_5", 2, {"dringend_nicht": true}], ["TB_DWELLING_6", 2, {"dringend_nicht": true}],
	["TB_DWELLING_7", 2, {"dringend_nicht": true}],
	["TB_MAGIC_GUILD", 5, {"dringend_nicht": true}],
	["TB_FORT", 3, {"nur_ziel": true}],                  # die Burg, auch in der Folgestadt (I-959)
]
const WUNSCH_TIEFE := 12          # längste denkbare Voraussetzungskette; danach ist etwas kaputt


## Die Wünsche in der Reihenfolge der Liste, danach Posten 7. Je Posten die höchste Stufe bis zum Ziel, die
## die Stadt kennt und noch nicht hat (R108 „Marktplatz Stufe 2, dann 1"): das Silo, wenn es eines gibt,
## sonst der Markt -- die Voraussetzungskette (`_wunsch_aufloesen`) führt dann zum Markt vor dem Silo.
static func bau_wuensche(stadt: Dictionary) -> Array:
	var gebaeude: Array = Array(stadt.get("gebaeude", []))
	var typstufen: Dictionary = Dictionary(stadt.get("typstufen", {}))
	var kapitol := bool(stadt.get("kapitol_erlaubt", true))
	var dringend := bool(stadt.get("dringend", false))     # I-959: Folgestadt (Kopfkommentar BAUWUNSCH)
	var fraktion := str(stadt.get("fraktion", ""))
	var aus: Array = []
	for posten in BAUWUNSCH:
		var typ := str(posten[0])
		var ziel := int(posten[1])
		var zusatz: Dictionary = posten[2]
		if dringend and bool(zusatz.get("dringend_nicht", false)):
			continue
		if zusatz.has("fraktion") and str(zusatz.fraktion) != fraktion:
			continue
		if typ == "TB_TOWN_HALL" and not kapitol:
			ziel = mini(ziel, 3)
		var hat := int(typstufen.get(typ, 0))
		if hat >= ziel:
			continue
		# Gilde: jede Stufe bis 5, nicht nur 5 -- Port-Strategie (Kopfkommentar; Original: nur (Gilde, 5), R-993)
		var wunsch: Dictionary = {}
		for g in gebaeude:
			var stufe := int(g.get("stufe", 0))
			if str(g.get("typ", "")) != typ or stufe <= hat or stufe > ziel:
				continue
			if bool(zusatz.get("nur_ziel", false)) and stufe != ziel:
				continue
			if wunsch.is_empty() or stufe > int(wunsch.get("stufe", 0)):
				wunsch = g
		if not wunsch.is_empty() and not aus.has(wunsch):
			aus.append(wunsch)
	# Posten 7: irgendetwas -- erst das Freigeschaltete, dann jedes Ungebaute: Port-Strategie, immer ein Bauwunsch
	# (Kopfkommentar; Original: nur seine Gebäudetabelle, sonst nichts, R-993)
	for g in gebaeude:
		if bool(g.get("frei", false)) and not aus.has(g): aus.append(g)
	for g in gebaeude:
		if not aus.has(g): aus.append(g)
	return aus


## Der erste Wunsch der Liste ({} ohne Gebäudeliste in der Sicht).
static func bau_wunsch(stadt: Dictionary) -> Dictionary:
	var w := bau_wuensche(stadt)
	return Dictionary(w[0]) if not w.is_empty() else {}


## Das günstigste freigeschaltete Gebäude -- „build: gain points" (R108): die Stadtstufe für den Wunsch
## fehlt, die KI holt sie mit dem billigsten Bau **[Annahme zur Deutung von Grund 10, R108]**. „Billig“ ist der Geldwert
## der Kosten über die Rohstoffwerte des Tages (`Rules_KI_Wert.punkte_bundle`, FUN_00d1c110 → FUN_00cb3ca0 [Exe; R142],
## seit I-805; bis dahin Gold nach RES_GOLD). Bezahlbar
## (auch über den Marktplatz, I-310) wird gebaut; sonst gespart, wenn dem Billigsten nur Gold fehlt.
static func _guenstigstes(stadt: Dictionary, kasse: Dictionary, markt: Dictionary, fuer: String) -> Dictionary:
	var beste: Dictionary = {}
	var b_preis := 0
	var b_handel: Array = []
	var ersatz: Dictionary = {}
	var e_preis := 0
	for g in Array(stadt.get("gebaeude", [])):
		if not bool(g.get("frei", false)):
			continue
		var kosten: Dictionary = Dictionary(g.get("kosten", {}))
		var preis := roundi(Rules_KI_Wert.punkte_bundle(kosten))
		if _bezahlbar(kosten, kasse, RUECKLAGE_GOLD):
			if beste.is_empty() or preis < b_preis:
				beste = g
				b_preis = preis
				b_handel = []
			continue
		var handel := _handel_fuer(kosten, kasse, markt)
		if not handel.is_empty():
			var echt := preis
			for kauf in handel:
				echt += roundi(Rules_KI_Wert.punkte("gold", float(kauf.gold)) - Rules_KI_Wert.punkte(str(kauf.nach), float(kauf.male)))
			if beste.is_empty() or echt < b_preis:
				beste = g
				b_preis = echt
				b_handel = handel
		elif _nur_gold_fehlt(kosten, kasse) and (ersatz.is_empty() or preis < e_preis):
			ersatz = g
			e_preis = preis
	var grund := "günstigstes Gebäude für die Stadtstufe von %s (R108 „gain points\")" % fuer
	if not beste.is_empty():
		var w := {"bauen": beste, "grund": grund}
		if not b_handel.is_empty(): w["handel"] = b_handel
		return w
	if not ersatz.is_empty():
		return {"sparen": ersatz, "grund": "spart für das " + grund}
	return {}


## Einen Wunsch auflösen wie der Ablauf des Originals (R108, Steckplatz 0xac): fehlt eine Voraussetzung →
## sie wird der Wunsch (Kette; zuerst geprüft, damit die Halle über Rathaus und Stadthalle wächst statt
## am Kapitol zu hängen **[Annahme zur Reihenfolge der Gründe]**); fehlt die Stadtstufe → das günstigste
## Gebäude; fehlen Rohstoffe →
## Handel am Marktplatz (I-310), sonst Sparen, wenn nur Gold fehlt; fehlt Seltenes ohne Marktplatz →
## {} und der nächste Posten **[Annahme gegen Stillstand, wie bisher]**. Liefert {"bauen", "grund"[, "handel"]},
## {"sparen", "grund"} oder {}.
static func _wunsch_aufloesen(g: Dictionary, stadt: Dictionary, kasse: Dictionary, markt: Dictionary, tiefe: int, kette: String) -> Dictionary:
	if g.is_empty() or tiefe > WUNSCH_TIEFE:
		return {}
	var id := str(g.get("id", ""))
	var weg := id if kette == "" else "%s ← %s" % [kette, id]
	var gebaut: Array = Array(stadt.get("gebaut", []))
	var index: Dictionary = Dictionary(stadt.get("index", {}))
	for v in Array(g.get("vorher", [])):
		if not gebaut.has(str(v)):
			return _wunsch_aufloesen(Dictionary(index.get(str(v), {})), stadt, kasse, markt, tiefe + 1, weg)
	if int(stadt.get("stadtstufe", 0)) < int(g.get("level", 0)):
		return _guenstigstes(stadt, kasse, markt, weg)
	if not bool(g.get("frei", false)):
		return {}                                # etwas anderes sperrt (Träne, Karte): nicht unser Fall
	var kosten: Dictionary = Dictionary(g.get("kosten", {}))
	var grund := "Bauwunsch des Originals (R108): %s" % weg
	if Rules_KI_Wert.gold_wert_bundle(kosten) <= 0.0 or _bezahlbar(kosten, kasse, RUECKLAGE_GOLD):
		return {"bauen": g, "grund": grund}
	var handel := _handel_fuer(kosten, kasse, markt)
	if not handel.is_empty():
		return {"bauen": g, "grund": grund + " -- Rohstoffe am Marktplatz gekauft", "handel": handel}
	if _nur_gold_fehlt(kosten, kasse):
		return {"sparen": g, "grund": "spart für den Bauwunsch %s (R108)" % weg}
	return {}


## I-981, Port-Zusatz `eroeffnung` [Annahme: Port-Strategie, Nutzerentscheid 15.10.2026; Grundsatz I-974]: Am Anfang der
## Partie geht der Bautag an das, was am schnellsten Heer bringt, statt nach R108 an Halle und Füllbauten (I-984
## Abweichung 1: Tag 7 Heer 6 629 gegen 13 906 im Original, Gold unberührt):
##   * Kandidaten sind die Behausungen (Grund und Aufwertung) und die Wachstumsstufen der Festung (Zitadelle, Burg --
##     `gebaeude_wert` rechnet ihr Mehrwachstum über die gebauten Behausungen). Rang = Wert je Gold (`gebaeude_wert` durch
##     den Geldwert der Kosten), Grundbehausungen × EROEFFNUNG_GRUND, halbiert je fehlendem Bauschritt (fehlende
##     Voraussetzungen und Stadtstufen bis dahin, `_eroeffnung_schritte`): was heute geht, vor dem, was erst in drei
##     Tagen geht; die Schmiede für die Kaserne vor dem Füllbau für ein fernes Ziel.
##   * Der beste Kandidat, der sich heute auflösen lässt (`_wunsch_aufloesen`: Voraussetzung, Stadtstufe, Marktplatz),
##     wird gebaut. Gespart wird in der Eröffnung nicht: der nächste Kandidat.
##   * Woche 1 (`EROEFFNUNG_TAGE`) gilt das immer -- das Startgold soll Heer werden. Danach bis `EROEFFNUNG_ENDE` nur, wenn
##     nach dem Bau der Wochenbedarf bleibt (`stadt.wochenbedarf`: eine Woche Zuwachs aller Behausungen samt der neuen
##     anwerben, plus Rücklage) -- sonst gilt wie bisher die Wunschliste R108, die Halle und Einkommen zuerst baut.
##   * Kostenloses (Gral, I-260) geht vor: Gibt es das, entscheidet R108.
## Die Kreaturen einer neuen Behausung wirbt `_stadt_planen` mit dem Zusatz im selben Zug an (`neue_kreatur`).
## {} = nichts lösbar, dann die Wunschliste R108.
const EROEFFNUNG_TAGE := 7           ## Woche 1: immer [Annahme: Port-Strategie]
const EROEFFNUNG_ENDE := 21          ## bis Woche 3, solange das Gold den Wochenbedarf trägt [Annahme: Port-Strategie]
const EROEFFNUNG_GRUND := 4.0        ## Grundbehausung vor Aufwertung: bringt ganze Stapel, nicht nur den Mehrpreis [Annahme: Port-Strategie]
const EROEFFNUNG_SCHRITT := 0.5      ## Abschlag je fehlendem Bauschritt [Annahme: Port-Strategie]

## Ist der Zusatz an, und gilt heute die Eröffnung (bis EROEFFNUNG_ENDE; die Goldbedingung prüft `_eroeffnung_wunsch`)?
static func eroeffnung_heute(sicht: Dictionary, tag: int) -> bool:
	return bool(Dictionary(sicht.get("zusaetze", {})).get("eroeffnung", false)) and tag <= EROEFFNUNG_ENDE


static func _eroeffnung_wunsch(stadt: Dictionary, kasse: Dictionary, markt: Dictionary, tag: int = 1) -> Dictionary:
	for b in Array(stadt.get("baubar", [])):
		if Rules_KI_Wert.gold_wert_bundle(Dictionary(b.get("kosten", {}))) <= 0.0:
			return {}                                # I-260: Kostenloses zuerst -- das entscheidet R108
	var kandidaten: Array = []
	for g in Array(stadt.get("gebaeude", [])):
		var typ := str(g.get("typ", ""))
		var stufe := int(g.get("stufe", 0))
		var grund: bool = typ.begins_with("TB_DWELLING_") and stufe == 1
		if not (typ.begins_with("TB_DWELLING_") and stufe <= 2) and not (typ == "TB_FORT" and stufe >= 2):
			continue
		var wert := float(g.get("wert", 0.0))
		if wert <= 0.0:
			continue
		var preis := maxf(1.0, Rules_KI_Wert.gold_wert_bundle(Dictionary(g.get("kosten", {}))))
		var schritte := _eroeffnung_schritte(g, stadt)
		var rang := wert / preis * (EROEFFNUNG_GRUND if grund else 1.0) * pow(EROEFFNUNG_SCHRITT, schritte)
		kandidaten.append({"g": g, "rang": rang, "grund": grund, "schritte": schritte})
	kandidaten.sort_custom(func(a, b): return float(a.rang) > float(b.rang))
	# Ohne Marktplatz und fehlen einer nahen Grundbehausung Rohstoffe (nicht Gold): der Marktplatz als Kandidat, einen
	# Schritt unter ihr -- danach kauft `_wunsch_aufloesen` das Fehlende mit Gold (I-310). Sylvan verbaute sein Holz bis
	# Tag 4, die Stufe-3-Behausung braucht 12 (Regeltest).
	if int(markt.get("n", 0)) <= 0:
		for k in kandidaten:
			if not bool(k.grund) or int(k.schritte) > 2 or not _fehlt_rohstoff(Dictionary(Dictionary(k.g).get("kosten", {})), kasse):
				continue
			for g in Array(stadt.get("gebaeude", [])):
				if str(g.get("typ", "")) == "TB_MARKETPLACE" and int(g.get("stufe", 0)) == 1 and bool(g.get("frei", false)):
					kandidaten.append({"g": g, "rang": float(k.rang) * EROEFFNUNG_SCHRITT, "grund": false, "schritte": 0})
					kandidaten.sort_custom(func(a, b): return float(a.rang) > float(b.rang))
			break
	# Nach Woche 1: die Kasse um den Wochenbedarf mindern -- was danach nicht mehr bezahlbar ist, wartet auf R108
	var k_eff := kasse
	if tag > EROEFFNUNG_TAGE:
		k_eff = kasse.duplicate()
		k_eff["gold"] = float(kasse.get("gold", 0)) - float(stadt.get("wochenbedarf", 0))
	# Die nächste Grundbehausung, die heute noch nicht geht: Was sonst gebaut wird, darf ihr die Rohstoffe nicht nehmen
	# (Sylvan: die Aufwertungen verbrauchten das Holz der Stufe-3-Behausung, Regeltest).
	# Geschützt ist sie vor allem, was im Rang unter ihr steht; was über ihr steht (eine Behausung, die heute geht), nicht.
	var naechste: Dictionary = {}
	var naechste_i := kandidaten.size()
	for i in kandidaten.size():
		if bool(kandidaten[i].grund) and int(kandidaten[i].schritte) > 0:
			naechste = Dictionary(kandidaten[i].g)
			naechste_i = i
			break
	# Schützen nur, was sie heute bezahlen könnte -- fehlt ihr ohnehin etwas, gäbe der Schutz jedem anderen Bau ein Nein
	var naechste_kosten: Dictionary = Dictionary(naechste.get("kosten", {}))
	var naechste_geht: bool = not naechste.is_empty() and (_bezahlbar(naechste_kosten, k_eff, RUECKLAGE_GOLD)
		or not _handel_fuer(naechste_kosten, k_eff, markt).is_empty())
	# Zwei Durchgänge: erst, was ohne Füllbau geht -- jeder Bau hebt die Stadtstufe um eins, ein nützlicher (Schmiede für
	# die Kaserne, Festung für die Zitadelle, eine Aufwertung) ist dem Füllbau also nie unterlegen --, dann mit Füllbau.
	for mit_fuellbau in [false, true]:
		for i in kandidaten.size():
			var k: Dictionary = kandidaten[i]
			var g: Dictionary = Dictionary(k.g)
			var k_g := k_eff
			if tag > EROEFFNUNG_TAGE and g.has("kreatur"):
				k_g = k_eff.duplicate()                  # die neue Behausung will ihre Woche auch angeworben sehen
				var kr: Dictionary = Dictionary(g.kreatur)
				k_g["gold"] = float(k_g.get("gold", 0)) - float(Dictionary(kr.get("kosten_je", {})).get("gold", 0)) * int(kr.get("max", 0))
			var wahl := _wunsch_aufloesen(g, stadt, k_g, markt, 0, "")
			if wahl.is_empty() or wahl.has("sparen"):
				continue                                 # in der Eröffnung nicht sparen: der nächste Kandidat
			if i > naechste_i and naechste_geht:
				var beide := Dictionary(Dictionary(wahl.bauen).get("kosten", {})).duplicate()
				for r in Dictionary(naechste.get("kosten", {})):
					beide[r] = float(beide.get(r, 0)) + float(Dictionary(naechste.kosten)[r])
				if not _bezahlbar(beide, k_g, RUECKLAGE_GOLD) and _handel_fuer(beide, k_g, markt).is_empty():
					continue                             # nähme der nächsten Grundbehausung die Rohstoffe
			if str(wahl.get("grund", "")).contains("günstigstes"):
				if not mit_fuellbau:
					continue
				# Füllbau für die Stadtstufe: ohne Marktplatz zuerst er (danach kauft die Eröffnung fehlende Rohstoffe mit
				# Gold), sonst die nächste Halle, wenn sie heute geht -- sie ist der erste Wunsch von R108 und bringt
				# Einkommen; sonst das günstigste Gebäude wie bisher
				var halle := _eroeffnung_halle(stadt, k_g, markt)
				if not halle.is_empty():
					wahl = halle
			wahl["grund"] = "Eröffnung: das meiste Heer je Gold zuerst (I-981, Rang %.3f) -- %s" % [float(k.rang), str(wahl.get("grund", ""))]
			return wahl
	return {}


## Der Füllbau der Eröffnung (I-981): ohne Marktplatz der Marktplatz, sonst die nächste Hallenstufe -- wenn heute
## freigeschaltet und bezahlbar, sonst {}.
static func _eroeffnung_halle(stadt: Dictionary, kasse: Dictionary, markt: Dictionary) -> Dictionary:
	var reihe: Array = []
	for g in Array(stadt.get("gebaeude", [])):
		if str(g.get("typ", "")) == "TB_MARKETPLACE" and int(g.get("stufe", 0)) == 1 and int(markt.get("n", 0)) <= 0:
			reihe.push_front(g)
		elif str(g.get("typ", "")) == "TB_TOWN_HALL":
			reihe.append(g)
	for g in reihe:
		if not bool(g.get("frei", false)):
			continue
		var kosten: Dictionary = Dictionary(g.get("kosten", {}))
		if _bezahlbar(kosten, kasse, RUECKLAGE_GOLD):
			return {"bauen": g, "grund": "Füllbau für die Stadtstufe: %s" % str(g.get("id", ""))}
		var handel := _handel_fuer(kosten, kasse, markt)
		if not handel.is_empty():
			return {"bauen": g, "grund": "Füllbau für die Stadtstufe: %s -- Rohstoffe am Marktplatz gekauft" % str(g.get("id", "")), "handel": handel}
	return {}


## Fehlt für `kosten` ein Rohstoff außer Gold (I-981: dann hilft nur der Marktplatz)?
static func _fehlt_rohstoff(kosten: Dictionary, kasse: Dictionary) -> bool:
	for r in kosten:
		if str(r) != "gold" and float(kosten[r]) > float(kasse.get(r, 0)):
			return true
	return false


## Bauschritte bis `g` gebaut werden kann: fehlende Voraussetzungen (rekursiv, jede einmal) und die Stadtstufen, die
## danach noch fehlen (ein Bau = eine Stufe, Rules_Town.level). Grobe Schätzung für die Eröffnung (I-981): Stufen der
## Voraussetzungen selbst zählen nicht.
static func _eroeffnung_schritte(g: Dictionary, stadt: Dictionary) -> int:
	var fehlend := {}
	_fehlende_vorher(g, stadt, fehlend, 0)
	var stufe_dann := int(stadt.get("stadtstufe", 0)) + fehlend.size()
	return fehlend.size() + maxi(0, int(g.get("level", 0)) - stufe_dann)


static func _fehlende_vorher(g: Dictionary, stadt: Dictionary, fehlend: Dictionary, tiefe: int) -> void:
	if tiefe > WUNSCH_TIEFE:
		return
	var gebaut: Array = Array(stadt.get("gebaut", []))
	var index: Dictionary = Dictionary(stadt.get("index", {}))
	for v in Array(g.get("vorher", [])):
		var id := str(v)
		if gebaut.has(id) or fehlend.has(id):
			continue
		fehlend[id] = true
		_fehlende_vorher(Dictionary(index.get(id, {})), stadt, fehlend, tiefe + 1)


## I-981 (`eroeffnung`): Stapel der Zielarmee aufwerten, deren aufgewertete Behausung steht (`stadt.aufwertbar`), der
## größte Machtgewinn je Gold zuerst (Power der besten Aufwertung minus Power der Grundform, durch den Geldwert des
## Aufpreises); nur, was die Kasse samt Rücklage und `reserve` trägt. Das Original wertet seine Stufe-1-Stapel in der
## ersten Woche auf: Am Tag 8 führt Kilghan 78 Goblin-Schänder, die Behausung der Stufe 1 steht aufgewertet
## `[Daten: Spielstand Erbschaft - 12, Tag 8]`. `armee` und `kasse` werden angepasst; zurück die Pläne
## {art: aufwerten, key, nach, anzahl, grund} -- ausgeführt wie die Aufwertung für Platz (I-320, `Partie._ki_aufwerten`).
static func _eroeffnung_aufwerten(armee: Array, aufwertbar: Dictionary, kasse: Dictionary, kreaturen: Dictionary, reserve: float) -> Array:
	return _aufwerten_nach_rang(armee, aufwertbar, kasse, kreaturen, reserve, "",
		"Eröffnung: %d %s zu %s aufwerten, das meiste Heer je Gold (I-981)")


## Das Aufwerten nach Rang für `_eroeffnung_aufwerten` (I-981) und `aufwerten_ueber` (I-976): `grund_fmt` nimmt Anzahl,
## Grundform und Ziel; `reihe` ("armee"/"garnison", leer = wie bisher: der Aufrufer entscheidet nach dem Helden am Tor)
## steht im Plan, damit die Partie die richtige Reihe aufwertet.
static func _aufwerten_nach_rang(armee: Array, aufwertbar: Dictionary, kasse: Dictionary, kreaturen: Dictionary,
		reserve: float, reihe: String, grund_fmt: String) -> Array:
	var moeglich: Array = []
	for st in Rules_Armeestapel.reihe(armee):
		if st.count <= 0 or not aufwertbar.has(st.key):
			continue
		var bestes: Dictionary = {}
		for z in Array(aufwertbar[st.key]):
			if bestes.is_empty() or int(z.get("power", 0)) > int(bestes.get("power", 0)):
				bestes = z
		var gewinn := float(bestes.get("power", 0)) - float(Dictionary(kreaturen.get(st.key, {})).get("Power", 0))
		if gewinn <= 0.0:
			continue
		var je := maxf(1.0, Rules_KI_Wert.gold_wert_bundle(Dictionary(bestes.get("kosten_je", {}))))
		moeglich.append({"von": st.key, "nach": str(bestes.get("nach", "")), "je": Dictionary(bestes.get("kosten_je", {})),
			"rang": gewinn / je})
	moeglich.sort_custom(func(a, b): return float(a.rang) > float(b.rang))
	var plan: Array = []
	for m in moeglich:
		var i := -1
		for j in range(armee.size()):
			if Rules_Armeestapel.von(armee[j]).key == str(m.von):
				i = j
				break
		if i < 0:
			continue
		var n := Rules_Armeestapel.von(armee[i]).count
		var kosten := {}
		for r in Dictionary(m.je):
			kosten[r] = float(Dictionary(m.je)[r]) * n
		var k_eff := kasse.duplicate()
		k_eff["gold"] = float(kasse.get("gold", 0)) - reserve
		if not _bezahlbar(kosten, k_eff, RUECKLAGE_GOLD):
			continue
		_abbuchen(kosten, kasse)
		var ziel := -1
		for j in range(armee.size()):
			if Rules_Armeestapel.von(armee[j]).key == str(m.nach):
				ziel = j
		if ziel >= 0:
			armee[ziel] = Rules_Armeestapel.neu(str(m.nach), Rules_Armeestapel.von(armee[ziel]).count + n).daten
			armee.remove_at(i)
		else:
			armee[i] = Rules_Armeestapel.neu(str(m.nach), n).daten
		var eintrag := {"art": "aufwerten", "key": str(m.von), "nach": str(m.nach), "anzahl": n,
			"grund": grund_fmt % [n, str(m.von), str(m.nach)]}
		if reihe != "":
			eintrag["reihe"] = reihe
		plan.append(eintrag)
	return plan


# ------------------------------------------------------------------ Gold ausgeben (I-976)
## Port-Zusatz `gold_ausgeben` (I-976; Vorgabe: `ZUSAETZE`; Grundsatz I-974) `[Annahme: Port-Strategie, Nutzerentscheid
## 15.10.2026]`: Ab Woche 13 häufte die Port-KI Gold an (Erbschaft_v4 Lauf 4, Tag 112: 113 376 und 116 777 bei drei
## Städten, 35 von 39 Stufen -- I-984 Abweichung 6; ZK-Karten 35 000–220 000, I-994). Anwerben hängt am Wochenwachstum,
## der Ausbau ist fast fertig, das Heldensoll voll -- und Grundformen in Armee und Garnison wertete sie nur auf, um Platz
## zu schaffen (`_platz_schaffen`, I-320). Mit dem Zusatz geht Gold über dem Wochenbedarf in die Aufwertung, das meiste
## Heer je Gold zuerst (`_aufwerten_nach_rang`, Rang wie die Eröffnung I-981).
##
## Wochenbedarf (`wochenbedarf`, wie die Messkopie aus I-994): je Stadt eine Woche Zuwachs aller gebauten Behausungen zum
## Preis der teuersten anwerbbaren Form (`stadt.wochenbedarf`, I-981) und das Gold der ersten AUSGABE_BAUWUENSCHE
## Einträge der Bauwunschliste R108 -- so bleibt das Gold für den Ausbau und die nächste Woche Anwerben stehen (Nicht
## brechen: INV-11, R108, sparen, RUECKLAGE_GOLD). Über alle eigenen Städte rechnet die Partie (`wochenbedarf_gesamt` in
## der Sicht); ohne die Angabe gilt der der Stadt in der Sicht.
const AUSGABE_BAUWUENSCHE := 4       ## [Annahme: Port-Strategie] -- wie die Messkopie aus I-994


## Ist der Zusatz `gold_ausgeben` in dieser Sicht an?
static func gold_ausgeben_an(sicht: Dictionary) -> bool:
	return bool(Dictionary(sicht.get("zusaetze", {})).get("gold_ausgeben", false))


## Der Wochenbedarf einer Stadt (Sicht aus `stadt_sicht`): Anwerben einer Woche Zuwachs plus das Gold der ersten
## AUSGABE_BAUWUENSCHE Bauwünsche (R108). 0 ohne Stadt.
static func wochenbedarf(stadt) -> float:
	if not stadt is Dictionary:
		return 0.0
	var bedarf := float(stadt.get("wochenbedarf", 0.0))
	var w: Array = bau_wuensche(stadt)
	for i in range(mini(AUSGABE_BAUWUENSCHE, w.size())):
		bedarf += float(Dictionary(Dictionary(w[i]).get("kosten", {})).get("gold", 0))
	return bedarf


## Was an Gold stehen bleibt, bevor `gold_ausgeben` aufwertet: der Wochenbedarf aller eigenen Städte
## (`sicht.wochenbedarf_gesamt`, sonst der der Stadt in der Sicht). Die Rücklage rechnet `_bezahlbar` dazu.
static func ausgabe_schwelle(sicht: Dictionary) -> float:
	if sicht.has("wochenbedarf_gesamt"):
		return float(sicht.get("wochenbedarf_gesamt", 0.0))
	return wochenbedarf(sicht.get("stadt"))


## I-960: Was die KI beim Besuch einer Außenbehausung anwirbt -- nur Gold über der Schwelle (`ausgabe_schwelle`, dazu die
## Rücklage), die stärkste Kreatur zuerst, so viele wie Vorrat, Rohstoffe und Armeeplatz erlauben [Annahme: Port-Strategie,
## I-976: eine Schwelle für alles Gold]. [Schlüssel, Anzahl] oder [] -- der Rest des Vorrats bleibt der Karawane.
static func behausung_wahl(keys: Array, vorrat: Dictionary, ressourcen: Dictionary, armee: Array, schwelle: float,
		kreaturen: Dictionary) -> Array:
	var kasse: Dictionary = ressourcen.duplicate()
	kasse["gold"] = maxi(0, int(float(ressourcen.get("gold", 0)) - schwelle) - RUECKLAGE_GOLD)
	var reihe := keys.duplicate()
	reihe.sort_custom(func(a, b): return int(kreaturen.get(str(a), {}).get("CreatureTier", 0)) > int(kreaturen.get(str(b), {}).get("CreatureTier", 0)))
	for key in reihe:
		var m := Rules_Behausung.max_anwerbbar(str(key), int(vorrat.get(key, 0)), kasse, armee, kreaturen)
		if m > 0:
			return [str(key), m]
	return []


## I-976: Grundformen in `armee` aufwerten, soweit das Gold über `schwelle` (und der Rücklage) reicht -- der größte
## Machtgewinn je Gold zuerst; `aufwertbar` wie `stadt_sicht` (nur mit gebauter aufgewerteter Behausung). `armee` und
## `kasse` werden angepasst; zurück die Pläne {art: aufwerten, key, nach, anzahl, reihe, grund}. Die Partie führt sie in
## der Stadt aus (`ki_zug_ausfuehren`) und beim Besuch der eigenen Stadt unterwegs (`_ki_gold_ausgeben_besuch`).
static func aufwerten_ueber(armee: Array, aufwertbar: Dictionary, kasse: Dictionary, kreaturen: Dictionary,
		schwelle: float, reihe: String) -> Array:
	if aufwertbar.is_empty() or float(kasse.get("gold", 0)) - schwelle <= RUECKLAGE_GOLD:
		return []
	return _aufwerten_nach_rang(armee, aufwertbar, kasse, kreaturen, schwelle, reihe,
		"Gold über dem Wochenbedarf: %d %s zu %s aufwerten (I-976)")


## I-976 (gold_ausgeben): Was der Artefakthändler der Stadt (`Rules_Town.ARTEFAKT_HAENDLER`: Artefakthändler der Akademie,
## Handelsgilde des Dungeons) dem Helden am Tor anbietet und ihn stärker macht, als [{id, preis, wert, plaetze}] --
## `wert` Rules_KI_Wert.artefakt_wert (Klasse), `plaetze` [{platz, gewinn}] die passenden Plätze mit Gewinn, der größte
## zuerst: ein freier Platz bringt den vollen Wert, ein belegter den Mehrwert gegen das angelegte Stück (das wandert in den
## Rucksack, Rules_Artifacts.equip); gleichwertig oder schwächer kein Eintrag. `preis` ohne Handelswoche (die halbiert ihn;
## geplant wird mit dem vollen, gezahlt der Wochenpreis). Ohne Held oder Händler leer. Gekauft wird nur, was sofort
## angelegt wird: Den Rucksack räumt die KI nie aus. Bis zur Messung vom 26.10. nur freie Plätze -- die Dungeon-KI der
## Liga 97300 hortete mit Händler 88 000 Gold, ihr Held von Stufe 11 hatte keinen freien passenden Platz mehr.
static func artefakt_angebot(town, held) -> Array:
	var aus: Array = []
	if not (held is Dictionary) or town == null or not town.has_method("has_artifact_merchant") \
			or not town.has_artifact_merchant():
		return aus
	var belegt: Dictionary = Rules_Held.von(held).artefakte_lesen()
	for id in town.artefakte_im_regal():
		var wert := Rules_KI_Wert.artefakt_wert(str(id))
		var plaetze: Array = []
		for p in Rules_Artifacts.slots_for(str(id)):
			var alt := str(belegt.get(p, ""))
			var gewinn := wert if alt == "" else wert - Rules_KI_Wert.artefakt_wert(alt)
			if gewinn > 0.0:
				plaetze.append({"platz": str(p), "gewinn": gewinn})
		if plaetze.is_empty():
			continue
		plaetze.sort_custom(func(x, y): return float(x.gewinn) > float(y.gewinn) or (float(x.gewinn) == float(y.gewinn) and str(x.platz) < str(y.platz)))
		aus.append({"id": str(id), "preis": Rules_Town.artefakt_preis(str(id), Rules_Artifacts.all()), "wert": wert,
			"plaetze": plaetze})
	return aus


## I-976 (gold_ausgeben): Artefakte für den Helden am Tor aus dem Gold über `schwelle` und der Rücklage -- der größte
## Gewinn je Gold zuerst (Gewinn des besten Platzes aus `artefakt_angebot` durch den Preis, bei Gleichstand die Kennung),
## je Platz und Zug eines `[Annahme: Port-Strategie, Nutzerentscheid 15.10.2026]`. Nach dem Aufwerten: Truppen gehen vor,
## ein Artefakt macht den Helden stärker, wenn das Wachstum gekauft und der Ausbau fertig ist (I-976, Horterinnen).
## `angebot` wie `artefakt_angebot`; `kasse` wird belastet. Pläne {art: artefakt_kaufen, id, platz, reihe, grund}.
static func artefakte_kaufen(angebot: Array, kasse: Dictionary, schwelle: float) -> Array:
	var plan: Array = []
	var liste := angebot.duplicate()
	liste.sort_custom(func(a, b):
		var l := _artefakt_gewinn(a) * maxf(1.0, float(b.get("preis", 0)))
		var r := _artefakt_gewinn(b) * maxf(1.0, float(a.get("preis", 0)))
		return l > r or (l == r and str(a.get("id", "")) < str(b.get("id", ""))))
	var belegt: Dictionary = {}
	for a in liste:
		var preis := float(a.get("preis", 0))
		if preis <= 0.0 or float(kasse.get("gold", 0)) - preis - schwelle < RUECKLAGE_GOLD:
			continue
		var platz := ""
		for p in Array(a.get("plaetze", [])):
			if not belegt.has(str(Dictionary(p).get("platz", ""))):
				platz = str(Dictionary(p).get("platz", ""))
				break
		if platz == "":
			continue
		belegt[platz] = true
		kasse["gold"] = float(kasse.get("gold", 0)) - preis
		plan.append({"art": "artefakt_kaufen", "id": str(a.get("id", "")), "platz": platz, "reihe": "artefakt",
			"grund": "Gold über dem Wochenbedarf: %s für %d (I-976)" % [str(a.get("id", "")), int(preis)]})
	return plan


## Der Gewinn des besten Platzes eines Eintrags aus `artefakt_angebot` (0 ohne Platz).
static func _artefakt_gewinn(a: Dictionary) -> float:
	var pl: Array = Array(a.get("plaetze", []))
	return float(Dictionary(pl[0]).get("gewinn", 0.0)) if not pl.is_empty() else 0.0


## I-981 (`eroeffnung`): die Kreaturen, die der Bau `id` heute zum Anwerben bringt -- eine neue Grundbehausung ihren
## Anfangsbestand (Rules_Town.build) -- als Eintrag wie `stadt.anwerbbar`, sonst {}. Das Original wirbt am Bautag an:
## Am Tag 2 (ein KI-Zug) führt jede Ork-KI 52-86 Goblins, die Behausung vom Tag 1 ist schon geleert
## `[Daten: Spielstand Erbschaft - 11, Tag 2]`.
static func neue_kreatur(stadt: Dictionary, id: String) -> Dictionary:
	var g: Dictionary = Dictionary(Dictionary(stadt.get("index", {})).get(id, {}))
	return Dictionary(g.get("kreatur", {})).duplicate(true)


## Das Gebäude für heute nach der Wunschliste (R108): Kostenloses zuerst (Dorfplatz, Gral -- I-260 bleibt
## **[Annahme]**), dann der erste Posten, der sich auflösen lässt. {} heißt: die Liste gibt nichts her,
## `_bau_waehlen` entscheidet als Rückfall.
static func _bau_wunsch(stadt: Dictionary, kasse: Dictionary, markt: Dictionary) -> Dictionary:
	var frei_bestes: Dictionary = {}
	for b in Array(stadt.get("baubar", [])):
		if Rules_KI_Wert.gold_wert_bundle(Dictionary(b.get("kosten", {}))) <= 0.0:
			if frei_bestes.is_empty() or float(b.get("wert", 0.0)) > float(frei_bestes.get("wert", 0.0)):
				frei_bestes = b
	if not frei_bestes.is_empty():
		return {"bauen": frei_bestes, "grund": "kostenlos -- vor allem Bezahlten (I-260)"}
	for g in bau_wuensche(stadt):
		var wahl := _wunsch_aufloesen(Dictionary(g), stadt, kasse, markt, 0, "")
		if not wahl.is_empty():
			return wahl
	return {}


## Das Gebäude für heute: {"bauen": eintrag, "verhaeltnis": float} oder
## {"sparen": eintrag}, wenn Warten mehr bringt, oder {} wenn es nichts gibt.
##
## In ganzen Punkten gerechnet: Die Bauentscheidung des Originals (`0x00d17df0`, „build: gain
## points") enthält keine einzige Gleitkommakonstante (R64, I-240). Wert und Preis werden auf
## ganzes Gold gerundet, Verhältnisse über Kreuz verglichen; „verhaeltnis" steht nur noch für
## die Anzeige im Plan.
static func _bau_waehlen(baubar: Array, kasse: Dictionary, markt: Dictionary = {}) -> Dictionary:
	var bestes = null                 # das beste Bezahlbare: Wert b_wert zu Preis b_preis
	var b_wert := 0
	var b_preis := 1
	var b_handel: Array = []          # I-310: was für das beste am Marktplatz zu kaufen ist
	var frei := false                 # das beste kostet nichts
	var teuerstes = null              # das beste Unbezahlbare
	var t_wert := 0
	var t_preis := 1
	for b in baubar:
		var kosten: Dictionary = Dictionary(b.get("kosten", {}))
		var preis := roundi(Rules_KI_Wert.gold_wert_bundle(kosten))
		var wert := roundi(float(b.get("wert", 0.0)))
		if preis <= 0:
			# Kostenlos (Dorfplatz, Gral): nichts zu entscheiden, aber auch nichts zu sparen -- es geht jedem bezahlten
			# vor, unter mehreren das wertvollste. I-260: vorher nur, wenn es vor allem Bezahlbaren in der Liste stand;
			# der Gral steht am Ende, und solange die Kasse für etwas anderes reichte, blieb er ungebaut.
			if not frei or wert > b_wert:
				bestes = b
				b_wert = wert
				b_preis = 1
				b_handel = []
				frei = true
			continue
		if _bezahlbar(kosten, kasse, RUECKLAGE_GOLD):
			if not frei and wert * b_preis > b_wert * preis:
				bestes = b
				b_wert = wert
				b_preis = preis
				b_handel = []
			continue
		var handel := _handel_fuer(kosten, kasse, markt)
		if not handel.is_empty():
			# I-310: bezahlbar über den Marktplatz -- zum echten Preis: die fehlenden Rohstoffe zum Kaufpreis statt zu
			# ihrem Rechenwert, so steht ein Bau mit Zukauf hinter einem gleich guten ohne.
			var echt := preis
			for kauf in handel:
				echt += int(kauf.gold) - roundi(Rules_KI_Wert.gold_wert(str(kauf.nach), float(kauf.male)))
			if not frei and wert * b_preis > b_wert * echt:
				bestes = b
				b_wert = wert
				b_preis = maxi(1, echt)
				b_handel = handel
		elif wert * t_preis > t_wert * preis and _nur_gold_fehlt(kosten, kasse):
			# Sparen lohnt nur, wenn allein das Gold fehlt: Gold kommt jeden Tag,
			# ein fehlender Kristall nicht. Wer fuer den Engelsaltar spart, dem
			# ein Kristall fehlt, spart ewig -- so stand die KI zwanzig Tage still.
			teuerstes = b
			t_wert = wert
			t_preis = preis
	if bestes == null:
		# Nichts bezahlbar. Gibt es etwas Freigeschaltetes, ist das der Grund fuers
		# Warten -- und der steht im Plan, sonst sieht die Probe nur Stillstand.
		return {"sparen": teuerstes} if teuerstes != null else {}
	if frei:
		return {"bauen": bestes, "verhaeltnis": INF}
	if teuerstes != null and t_wert * b_preis >= SPAR_FAKTOR * b_wert * t_preis:
		return {"sparen": teuerstes}
	var wahl := {"bauen": bestes, "verhaeltnis": float(b_wert) / float(b_preis)}
	if not b_handel.is_empty(): wahl["handel"] = b_handel
	return wahl


## I-310: Was am Marktplatz zu kaufen ist, damit `kosten` bezahlbar werden: je fehlendem Rohstoff {nach, male, gold}
## zum Kaufpreis von Rules_Markt (Zahl der Marktplätze, Woche). Leer ohne Marktplatz, wenn nichts fehlt oder wenn das
## Gold samt Rücklage (RUECKLAGE_GOLD) nicht für Zukauf und Bau reicht.
static func _handel_fuer(kosten: Dictionary, kasse: Dictionary, markt: Dictionary) -> Array:
	var n := int(markt.get("n", 0))
	if n <= 0:
		return []
	var woche := str(markt.get("woche", ""))
	var out: Array = []
	var gold := float(kosten.get("gold", 0))
	for r in kosten:
		if r == "gold":
			continue
		var fehlt := int(ceil(float(kosten[r]) - float(kasse.get(r, 0))))
		if fehlt <= 0:
			continue
		var je := Rules_Markt.kaufpreis(str(r), n, woche)
		if je <= 0:
			return []
		out.append({"nach": str(r), "male": fehlt, "gold": je * fehlt})
		gold += je * fehlt
	if out.is_empty() or float(kasse.get("gold", 0)) - RUECKLAGE_GOLD < gold:
		return []
	return out


## Bauvorbehalt vor dem Bau („build: skip due to threat", `FUN_00d16f00`, R65, Nachtrag R-645): Eine Nebenstadt
## (`nebenstadt`) mit einem Satz auf der Bedrohungstafel (`bedroht`, ohne Angabe `bedrohung` > 0) baut heute nicht --
## das Gold bleibt für Truppen. Die gewählte Stadt baut immer. Keine Schwelle, kein Vergleich mit der Abwehr der
## Helden und keine Frage an CheckTownsInDanger: die Funktion prüft nur den Tafelsatz [Exe: FUN_00d16f00, FUN_00bfee60;
## unbestätigt]. Leer = bauen erlaubt, sonst der Grund.
## Bis I-695 hielt der Port hier die Bedrohung gegen die Abwehr der Helden (Kommandant × 2,7) -- eine Fehldeutung von
## R65: die 2,7 ist der Vorrang der gewählten Stadt in der Bauereihe (`bau_reihe`).
static func _bauvorbehalt(sicht: Dictionary) -> String:
	if not bool(sicht.get("nebenstadt", false)):
		return ""
	if not bool(sicht.get("bedroht", float(sicht.get("bedrohung", 0.0)) > 0.0)):
		return ""
	return "[Text] %d" % int(sicht.get("bedrohung", 0.0))


## Vorrang der gewählten Stadt in der Bauereihe (R65, Nachtrag R-645): ihr Rang zählt × 2,7 -- dieselbe Zahl wie
## RolesSpreadCommanderMultiplier [Daten]; ob der Code den Datenwert lädt oder die Zahl nur gleich groß ist, bleibt
## offen [Exe: FUN_00d16f00; unbestätigt].
const BAU_VORRANG_GEWAEHLT := 2.7


## Reihenfolge, in der die eigenen Städte bauen (R65, Nachtrag R-645): absteigend nach Rang, die gewählte × 2,7
## (`FUN_00d179c0` ordnet, dann baut `FUN_00d16f00` je Stadt über `FUN_00d17df0`, R108). `staedte`:
## [{"ort", "rang": float, "gewaehlt": bool}]; zurück die Orte in Bauereihe, bei gleichem Rang in der Reihe der Eingabe.
## Der Rang selbst ist im Original Steckplatz 0x78 der Stadt mal 0x14 ihres Unterobjekts -- beide ungedeutet; wer
## keinen liefert, gibt 1 [Annahme], dann baut die gewählte Stadt zuerst, die übrigen in ihrer Reihe.
static func bau_reihe(staedte: Array) -> Array:
	var reihe: Array = []
	for i in staedte.size():
		var st: Dictionary = staedte[i]
		var rang := float(st.get("rang", 1.0))
		if bool(st.get("gewaehlt", false)):
			rang *= BAU_VORRANG_GEWAEHLT
		reihe.append({"ort": st.get("ort"), "rang": rang, "i": i})
	reihe.sort_custom(func(a, b): return a.rang > b.rang or (a.rang == b.rang and a.i < b.i))
	return reihe.map(func(e): return e.ort)


# ------------------------------------------------------------------ Karte
## Kostenausgleich eines Ziels (R103): bis zum Freibetrag `avg` (SearchAverageTerrainCost, Vorgabe
## Rules_KI_Wert.SUCHE_GELAENDEKOSTEN) unverändert; darüber nur für ein positives Paar (`klasse` über 0, oder `klasse` 0
## und Wert über 0) B = Wert · avg / Kosten, ganzzahlig (int64) zur Null, danach mindestens ZIEL_MINDESTWERT; ein nicht
## positives Paar bleibt roh [Exe: FUN_00d90ae0 0xd90ef3–0xd90f7b (__allmul/__alldiv); bestätigt: Emulation
## (r103_zielwahl_rang, R-993)]. `klasse` ist die Gefahrenklasse des Paars (`zielklasse`). Der Wert ist im Original ein
## int64 (R104); einen gebrochenen Port-Wert schneidet die Funktion vorher zur Null ab. Bis R-993 rechnete der Port
## double, glich jedes Paar aus und hob nur Wert über 0 auf 5. Zwei Ziele mit Wert 100 und Kosten 10 und 50 sind gleich
## viel wert (KOL-008); Nähe zählt erst jenseits des Freibetrags.
## Schritt 5 des Heldenzyklus (R39) normiert NICHT ein zweites Mal: seine Wahlliste baut Schritt 4 aus Spielerwert-
## Differenzen (`wahl_eintrag`), nicht aus diesen Werten -- eigene Funktionen `wahl_wert`/`wahl_index` (I-959).
static func ziel_wert(wert: float, kosten: int, klasse: int = 0, avg: int = Rules_KI_Wert.SUCHE_GELAENDEKOSTEN) -> float:
	var b := int(wert)
	if kosten > avg and (klasse > 0 or (klasse == 0 and b > 0)):
		b = maxi((avg * b) / kosten, ZIEL_MINDESTWERT)
	return float(b)


## Das Vortagsziel (R103, Schritt 6): jenseits des Freibetrags `avg` B = 3 · avg · Wert / (2 · Kosten), ganzzahlig
## (int64) zur Null, ohne Positivprüfung und ohne Mindestwert; bis `avg` unverändert, also ohne Trägheit [Exe:
## FUN_00d90ae0 0xd90cc7–0xd90e16, 3/2 einkompiliert; bestätigt: Emulation (r103_zielwahl_rang, 640 Fälle, R-993)].
## SearchOldTargetMultiplier (Rules_KI_Wert.SUCHE_ALTES_ZIEL, gleich groß) liest dieser Zweig nicht. Bis R-993 double.
## `wert` ist die gestrige Schätzung (`vortagsziel`); sein 32-Bit-Teiler 2 · Kosten läuft ab Kosten 2^30 über (im Spiel
## unerreichbar, nicht nachgebaut).
static func altes_ziel_wert(wert: float, kosten: int, avg: int = Rules_KI_Wert.SUCHE_GELAENDEKOSTEN) -> float:
	var b := int(wert)
	if kosten <= avg:
		return float(b)
	return float((3 * avg * b) / (2 * kosten))


## Ist ein Paar (Klasse, Wert) negativ? Klasse unter 0, oder Klasse 0 und Wert (int64) unter 0 [Exe: FUN_00d95650
## (ECX = Paar: +0 int32, +8 int64; Rückgabe AL); bestätigt: Emulation (i959_vortagsziel, I-959)].
static func paar_negativ(klasse: int, wert: int) -> bool:
	return klasse < 0 or (klasse == 0 and wert < 0)


## Das Vortagsziel als Paar (R103, Schritt 6, I-959): die gestrige rohe Schätzung `paar` = [Klasse, Wert] (das Paar, das
## die Zielwahl gestern für ihren Sieger ausgab -- vor dem Kostenausgleich; gewann das Vortagsziel, bleibt das Paar
## unverändert) mit den heutigen Wegkosten ausgeglichen (`altes_ziel_wert`), die Klasse bleibt. Es entfällt (null), wenn
## das Feldpaar der Zielkachel negativ ist (`paar_negativ`; Kachel +0x30/+0x38 = Gefahrenklasse und −Gefahr der
## Gefahrenkarte, FUN_00bfde50) [Exe: FUN_00d90ae0 0xd90cc7–0xd90e16 mit FUN_00d95650; bestätigt: Emulation
## (r103_zielwahl_rang Gruppen alt_*, i959_vortagsziel, I-959)]. Der Port hat nur die Feldklasse (−1 ab Feldgefahr 1,
## sonst 0) und als Feldwert −Gefahr; die Aufhebung der Feldklasse für Jagd und Klasse 3 (FUN_00d931c0) gilt hier nicht,
## das Original prüft die Kachel vor der Schätzung der Kandidaten.
static func vortagsziel(paar: Array, kosten: int, feldgefahr: float, avg: int = Rules_KI_Wert.SUCHE_GELAENDEKOSTEN) -> Variant:
	var feldklasse := -1 if feldgefahr >= 1.0 else 0
	var feldwert := -int(feldgefahr) if feldgefahr >= 1.0 else 0
	if paar_negativ(feldklasse, feldwert):
		return null
	return [int(paar[0]), altes_ziel_wert(float(paar[1]), kosten, avg)]


## Schritt 4 des Heldenzyklus (R39, I-959): ein Eintrag der Wahlliste bekommt als Wert die Differenz des Spielerwerts
## (KI::Spielerwert FUN_00cb3ef0: Vorrat, Einkommen × IncomeMultiplier, Helden, Städte; int64 → double) nach und vor der
## probeweise ausgeführten Befehlsliste, unter WAHL_NULLSCHWELLE 0; als Kosten die verbrauchten Bewegungspunkte des
## Helden (ohne Held 0); scheitert ein Befehl, [WAHL_FEHLSCHLAG, 0]. Danach setzt das Original den Zustand zurück [Exe:
## FUN_00d96610 → FUN_00d960c0 (FUN_00d967b0 → FUN_00bf8bf0); bestätigt: Emulation (i959_wahlliste, 590 Fälle, I-959);
## über 2^53 wandelt das Original int64 zur Null (MXCSR, R169), der Port zur Nächsten -- im Spiel unerreichbar]. Rückgabe
## [Wert, Kosten]. Der Port hat keine Wahlliste des Heldenzyklus (scripts/partie.gd ordnet die Helden nach dem Armeewert);
## die Funktion hält die Regel fest.
static func wahl_eintrag(vorher: int, nachher: int, mp_vorher: int, mp_nachher: int, ausgefuehrt: bool) -> Array:
	if not ausgefuehrt:
		return [WAHL_FEHLSCHLAG, 0]
	var d := float(nachher) - float(vorher)
	if absf(d) < WAHL_NULLSCHWELLE:
		d = 0.0
	return [d, mp_vorher - mp_nachher]


## Schritt 5 des Heldenzyklus (R39, EXECUTE_BEST_CHOICE): Wert eines Eintrags in float32 laut MXCSR (Spielmodus zur
## Null, R169, rules/f32.gd), über WAHL_FREIBETRAG Kosten Wert · (100 / Kosten), der Quotient zuerst, ohne Mindestwert
## [Exe: NWorld::CPlayerAI::vslot0 0x00c379a1; bestätigt: Emulation (r39_zielbewertung, 7650 Fälle, R-993; eigene
## Funktion seit I-959)]. Die Werte sind Spielerwert-Differenzen aus Schritt 4 (`wahl_eintrag`), keine R103-Werte.
static func wahl_wert(wert: float, kosten: int) -> float:
	var vf := F.r(wert)
	var cf := F.r(float(kosten))
	if cf > WAHL_FREIBETRAG:
		vf = F.mul(vf, F.div(WAHL_FREIBETRAG, cf))
	return vf


## Schritt 5: die Wahl aus der Liste [[Wert, Kosten], …] -- der erste Höchstwert nach `wahl_wert` (nur strikt größer
## verdrängt, `cmova`), verworfen (−1), wenn sein Rohwert nicht über 0 liegt (`comisd` gegen 0,0); leere Liste −1 [Exe:
## NWorld::CPlayerAI::vslot0 0x00c379a1; bestätigt: Emulation (r39_zielbewertung, 7650 Fälle, R-993)].
static func wahl_index(liste: Array) -> int:
	if liste.is_empty():
		return -1
	var best := 0
	var nb := wahl_wert(float(liste[0][0]), int(liste[0][1]))
	for j in range(1, liste.size()):
		var nj := wahl_wert(float(liste[j][0]), int(liste[j][1]))
		if nj > nb:
			best = j
			nb = nj
	return best if float(liste[best][0]) > 0.0 else -1


## Zufallsfaktor der Zielschätzung (R104): z' = 100 − SUCHE_ZUFALL + Zufall 1…SUCHE_ZUFALL, ganzzahlig 76 bis 100 (die
## Prozent für `mit_zufall`) [Exe: FUN_00d931c0, Zufallsgeber Steckplatz +0xc mit (1, F); bestätigt: Emulation
## (r104_zielschaetzung, R-993); Daten: SearchBestPositionRandomFactor 25 -- dass Feld +0x208 so heißt, ist nicht
## emuliert]. Zwei gleich gute Ziele wechseln sich damit ab, ein um weniger als 24 % besseres gewinnt nicht sicher.
static func zufallsfaktor(rng: RandomNumberGenerator) -> int:
	return 100 - Rules_KI_Wert.SUCHE_ZUFALL + rng.randi_range(1, Rules_KI_Wert.SUCHE_ZUFALL)


## Den Faktor z' anwenden (R104), in float32 zur Null und auf int64 abgeschnitten: Positives B · (z' / 100), mindestens 1;
## Negatives (100 / z') · B (wird größer); 0 bleibt 0 [Exe: FUN_00d931c0 (cvtdq2ps, divss, mulss, Wandler 0x0094a040);
## bestätigt: Emulation (r104_zielschaetzung, R-993)]. B ist im Original ein int64; ein gebrochener Port-Wert wird vorher
## zur Null abgeschnitten. Bis R-993 rechnete der Port double ohne Abschneiden (529 Fälle um 1 daneben).
static func mit_zufall(wert: float, z: int) -> float:
	var b := int(wert)
	if b > 0:
		return float(maxi(1, F.trunc_i(F.mul(F.r(float(b)), F.div(float(z), 100.0)))))
	if b < 0:
		return float(F.trunc_i(F.mul(F.div(100.0, float(z)), F.r(float(b)))))
	return 0.0


## Tage, bis ein Held ein Ziel erreicht (R106, FUN_00adae60): (Entfernung − gelaufen) / Tagesbewegung + 1,
## ganzzahlig: q = idiv(Entfernung − gelaufen, Tagesbewegung) in 32 Bit, negatives q auf 0 geklemmt (cmovs), Rückgabe
## q + 1 (inc, 32 Bit); 0, wenn erreicht; TAGE_UNENDLICH ohne Tagesbewegung [Exe: R106, FUN_00adae60; bestätigt:
## Emulation (r106_bedrohung, 5810 Fälle im int32-Bereich, R-998)]. Läuft Entfernung − gelaufen über int32 hinaus,
## weicht der Port ab (0x7fffffff/0/1 → Original −2^31) – im Spiel unerreichbar. Entfernung und Bewegung in Wegkosten
## (Bewegungspunkten).
static func bedrohungstage(entfernung: int, gelaufen: int, tagesbewegung: int) -> int:
	if entfernung <= gelaufen:
		return 0
	if tagesbewegung <= 0:
		return TAGE_UNENDLICH
	return int(floor(float(entfernung - gelaufen) / float(tagesbewegung))) + 1


## Bedrohung eines Ziels durch einen Feindhelden, der den Kampf gewänne (R106): ThreatsTownProtectDistanceInDays
## × Wert / (Tage² + 1) [Exe: R106, FUN_00d94250 0x00d945ad–0x00d94644; Daten: 1; Formel bestätigt: Emulation
## (r106_bedrohung, 2700 Fälle, R-998); welche Tage und welcher Wert hineingehen, unbestätigt]. Das Original addiert den
## Wert zum Zielwert und speichert die Summe als int64, zur Null abgeschnitten (`zielwert_mit_bedrohung`). `wert` ist der
## Eintragswert der Bedrohungstafel (`eintragswert`, R106-Nachtrag R-635) -- bis I-685 stand hier der Wert der Stadt
## [Annahme]. `faktor` ist ThreatsTownProtectDistanceInDays (int32 an Block+0x74, < 0: der Datenwert
## Rules_KI_Wert.BEDROHUNG_SCHUTZ_TAGE). Tage² rechnet das Original in 32 Bit (imul) und läuft ab 46 341 Tagen über --
## praktisch nur bei TAGE_UNENDLICH, höchstens 1 Punkt; der Port rechnet hier ohne Überlauf.
static func bedrohung_wert(wert: float, tage: int, faktor: int = -1) -> float:
	var c := Rules_KI_Wert.BEDROHUNG_SCHUTZ_TAGE if faktor < 0 else faktor
	return float(c) * wert / float(tage * tage + 1)


## Zielwert nach der Bedrohung (R106): trunc(Zielwert + Bedrohung), zur Null abgeschnitten wie Zielsatz+0x10 [Exe:
## FUN_00d94250 0x00d945ad–0x00d94644, Wandler 0x0094a1e0/0x0094a130; bestätigt: Emulation (r106_bedrohung, 2700 Fälle,
## R-998)]. Bis R-998 addierte der Port als float (weniger als 1 Punkt daneben, nur bei Gleichständen wirksam).
static func zielwert_mit_bedrohung(wert: float, bedrohung: float) -> float:
	return float(int(wert + bedrohung))


## Gefahrenklasse eines bedrohten Ziels (R106): 2 bei höchstens einem Tag (cmp edi,1 / cmovle), sonst 0 [Exe: FUN_00d94250
## 0x00d945ad–0x00d94644; bestätigt: Emulation (r106_bedrohung, 2700 Fälle, R-998)]. Das Original schreibt sie nur für ein
## eigenes Objekt (Besitzer = Spieler des Helden); der Port fragt sie nur für eigene Städte (`stadtbedrohung`).
static func gefahrenklasse(tage: int) -> int:
	return 2 if tage < 2 else 0


## Mindestbewegung der Bedrohungswelle: Budget und Tage rechnen mit max(100, Tagesbewegung) [Exe: FUN_00c35780; R106-
## Nachtrag R-635; unbestätigt].
const TAFEL_MP_MIN := 100
## Untergrenze der wirksamen Tage im Eintragswert -- nur gegen die Teilung durch 0 [Exe: double bei 0x00fb5e40; R-635].
const EINTRAG_TAGE_MIN := 0.0001


## Schlüge dieser Feind die Verteidiger (R106)? Das Original schätzt den Kampf hier erzwungen (erster Schalter 1): Es
## zählt ein Überlebensanteil über 0 (R105: kein Kampf, wenn E ≤ F), die Schwelle UEBERLEBEN_MIN gilt nicht [Deutung
## der beiden Seiten: Annahme]. Ohne Verteidiger nimmt jeder Feind die Stadt.
static func feind_gewaenne(staerke: float, verteidiger: float) -> bool:
	return ueberlebensanteil(staerke, verteidiger) > 0.0


## Eintragswert der Bedrohungstafel (R106-Nachtrag R-635) [Exe: FUN_00c35780, Befehle 0x00c35c89–0x00c35dd1;
## unbestätigt]: `objektwert · gewicht / max(EINTRAG_TAGE_MIN, wirksame Wegkosten / max(TAFEL_MP_MIN, tagesbewegung))`.
## Die wirksamen Wegkosten sind die Wegkosten des Feindes weniger `zaehler · koef` (ThreatsAccComingCoef), nicht unter 0
## -- ein Feind, der näher kommt, zählt wie ein näherer. `gewicht` folgt dem Besitzer des bedrohten Objekts
## (ThreatsMultiplierOurs/Allys/Neutral/Enemys), nicht dem des Feindes.
static func eintragswert(objektwert: float, gewicht: float, wegkosten: int, zaehler: int, tagesbewegung: int,
		koef: float) -> float:
	var wirksam := maxi(0, int(float(wegkosten) - float(zaehler) * koef))
	var tage := maxf(EINTRAG_TAGE_MIN, float(wirksam) / float(maxi(TAFEL_MP_MIN, tagesbewegung)))
	return objektwert * gewicht / tage


## Annäherungszähler eines Tafeleintrags (R-635) [Exe: FUN_00c35780, Befehle 0x00c35c89–0x00c35d0e; unbestätigt]:
## `alt` ist der Eintrag von gestern ({zaehler, weg}) oder leer. Kam der Feind näher (Weg heute kürzer als gestern),
## steigt der Zähler um die Differenz; sonst wird er durch `teiler` (ThreatsAccComingCalmingDivisor) geteilt. Grenzen
## 0 und `limit` (ThreatsAccComingLimit). Ohne Eintrag von gestern 0.
static func annaeherung(alt: Dictionary, weg: int, limit: int, teiler: float) -> int:
	if alt.is_empty():
		return 0
	var z := int(alt.get("zaehler", 0))
	var weg_alt := int(alt.get("weg", -1))
	if weg_alt >= 0 and weg_alt - weg > 0:
		z += weg_alt - weg
	else:
		z = int(float(z) / teiler)
	return maxi(0, mini(z, limit))


## Bedrohung einer eigenen Stadt für die Zielwahl eines Helden (R106, I-655, I-685) aus den Einträgen der
## Bedrohungstafel [Exe: FUN_00d94250 0x00d94250; unbestätigt]:
## - `eintraege`: je Feindheld, der die Verteidiger schlüge (`feind_gewaenne`), {"tage": `bedrohungstage` bis zur
##   Stadt, "wert": `eintragswert`}; leer = die Stadt ist sicher.
## - Wer vor dem eigenen Helden da ist (`tage` < `unsere_tage`), fällt für ihn weg. Im Original außer am Ende der
##   Woche und für einen zugeteilten Commander (`FUN_00d95550`); dessen Zähler ist ungedeutet, im Port nicht gebaut.
## - Unter den übrigen zählt der mit dem höchsten Wert [Annahme: das Original nimmt den Feind mit der höchsten Summe
##   über alle Objekte]: Klasse `gefahrenklasse(tage)`, Bedrohung `bedrohung_wert(wert, tage)`.
## {} = sicher. Sonst {"tage", "klasse", "bedrohung"} -- `tage` −1, wenn jeder Feind vor dem eigenen Helden da wäre:
## bedroht, aber nicht für ihn.
static func stadtbedrohung(eintraege: Array, unsere_tage: int = 0) -> Dictionary:
	if eintraege.is_empty():
		return {}
	var bester = null
	for e in eintraege:
		if int(e.get("tage", TAGE_UNENDLICH)) < unsere_tage:
			continue                      # vor dem eigenen Helden da
		if bester == null or float(e.get("wert", 0.0)) > float(bester.get("wert", 0.0)):
			bester = e
	if bester == null:
		return {"tage": -1, "klasse": 0, "bedrohung": 0.0}
	var tage := int(bester.get("tage", TAGE_UNENDLICH))
	return {"tage": tage, "klasse": gefahrenklasse(tage), "bedrohung": bedrohung_wert(float(bester.get("wert", 0.0)), tage)}


## Kostengrenzen der Suche in Wellen (R102), in der Reihenfolge der Durchläufe. Ohne Rolle (der Freelancer des
## Originals) SUCHE_GRENZE 1500, verdoppelt bis SUCHE_DURCHLAEUFE-mal; Kommandant und Sammler (Commander, Collector
## [Annahme zur Zuordnung der Portrollen]) ROLLEN_SUCHE_NAH 700, dann ROLLEN_SUCHE_FERN 32 000. Steht das
## Vortagsziel noch (`altes_kosten` >= 0), reicht jede Grenze mindestens bis Zielkosten + 200 + Bewegungspunkte
## nur im ersten Durchlauf; Freelancer verdoppeln von dort, die Rollen springen danach auf 32 000, die weite Suche setzt 32 000 ohne Minimum [Exe: R102; bestätigt: Emulation (r102_zielwahl_wellen, R-993)]. Sagt `weit_suchen` ja, gilt 32 000 in einem
## Durchlauf [Exe: R102, FUN_00c32400, FUN_00c35ef0; R-635; Wellenfolge bestätigt: Emulation (r102_zielwahl_wellen, R-993), FUN_00c35ef0 selbst unbestätigt] -- bis I-685 erst bei mehr bedrohten Städten
## als Helden [Annahme].
static func suchgrenzen(rolle: String, altes_kosten: int = -1, mp: int = 0, staedte_bedroht: int = 0, helden: int = 1,
		staedte: int = 1) -> Array:
	var aus: Array = []
	if weit_suchen(staedte, staedte_bedroht, helden):
		aus = [Rules_KI_Wert.ROLLEN_SUCHE_FERN]
	elif rolle == ROLLE_KOMMANDANT or rolle == ROLLE_SAMMLER or rolle == ROLLE_VERSORGER:
		aus = [Rules_KI_Wert.ROLLEN_SUCHE_NAH, Rules_KI_Wert.ROLLEN_SUCHE_FERN]
	else:
		var g: int = Rules_KI_Wert.SUCHE_GRENZE
		for _i in range(Rules_KI_Wert.SUCHE_DURCHLAEUFE):
			aus.append(g)
			g *= 2
	if altes_kosten >= 0:
		var mindestens := altes_kosten + Rules_KI_Wert.SUCHE_ALTES_ZIEL_ZUSCHLAG + mp
		for i in range(aus.size()):
			aus[i] = maxi(int(aus[i]), mindestens)
	return aus


## Sucht die Karten-KI in einem Durchlauf weit (RolesSearchFarMaxCost)? `FUN_00c35ef0` sagt ja ohne eigene Stadt, wenn
## alle eigenen Städte in Gefahr sind, oder wenn es nicht mehr Helden als gefährdete Städte plus eins gibt -- ein Spieler
## mit einem Helden sucht also immer weit [Exe: FUN_00c35ef0 0x00c35ef0; R-635; unbestätigt]. In Gefahr ist eine
## Stadt, deren Bedrohung (Summe der Eintragswerte) ThreatsTownInDangerThreshold übersteigt.
static func weit_suchen(staedte: int, gefaehrdet: int, helden: int) -> bool:
	return staedte <= 0 or gefaehrdet >= staedte or helden <= gefaehrdet + 1


## Minenkarussell (I-380) **[Annahme]**: Wer ein Objekt (Mine, Behausung, Stadt) binnen `RUECKEROBERN_TAGE` Tagen schon
## `RUECKEROBERN_GRENZE`-mal genommen hat, jagt ihm nicht mehr nach. Es wechselt dann nur den Besitzer hin und her:
## Drei KI-Spieler nahmen einander im 60-Tage-Lauf Tag für Tag dieselben Minen ab, ein Held pendelte 52 Tage und
## erkundete nicht mehr. Ein Ziel ist einmal zurückzuerobern, nicht jeden Tag. Die Zahl steht am Ziel (`eroberungen`,
## gezählt in `scripts/partie.gd`); gemessen mit `tests/probe_ki_karussell.gd`, begründet in 07_gameKI/README.md §13.
const RUECKEROBERN_GRENZE := 2
const RUECKEROBERN_TAGE := 7


## Überlebensanteil der eigenen Armee (Stärke `eigene`) gegen die Gefahr `gefahr` (R105): 0 ohne
## Übermacht (E < 1 oder E ≤ F: kein Kampf), 1 ab VERLUSTFREI_AB-facher Überlegenheit, sonst das
## Quadratgesetz aus `Rules_KI_Schnellkampf.schaetzung` **[Exe: R105, FUN_00c15b70; bestätigt: Emulation (r105_lanchester, R-998)]**.
static func ueberlebensanteil(eigene: float, gefahr: float) -> float:
	if eigene < 1.0 or eigene <= gefahr: return 0.0
	if eigene >= VERLUSTFREI_AB * gefahr: return 1.0
	return float(Rules_KI_Schnellkampf.schaetzung(eigene, gefahr).rest_anteil)


## Nimmt die Karten-KI den Kampf an? R105: s ≥ UEBERLEBEN_MIN, also ab dem 1,51-Fachen der Gefahr. Der
## Vorbehalt des Originals gegen den stärksten Rivalen ändert nicht diese Annahme, sondern den Ertrag des Kampfes --
## `kampf_ertrag`, I-999 (bis dahin offen, I-625).
## L-220: `schwelle` ersetzt UEBERLEBEN_MIN, wenn eine Makro-Regel des Planers gilt (`makro_ueberleben`).
## I-815: `gedaempft` -- hat kein Mensch das Feld des Stapels aufgedeckt, zählt nur ein Viertel der Verluste:
## s' = 1 − 0,25 · (1 − s) [Exe: FUN_00c15b70 dritter Schalter, FUN_00a47800 (Deutung: CPlayer slot 0x190 = Mensch, R155);
## R105, I-815; bestätigt: unsichtbar 99 gegen 100 angenommen, 100 abgelehnt, R-945]. Damit nimmt die KI jeden Kampf an,
## in dem sie stärker ist (E > F bleibt Bedingung).
## R-998: Ohne eigene Stärke (E < 1) lehnt das Original immer ab, auch gegen F ≤ 0 und gedämpft [Exe: FUN_00c15b70
## 0xc15cee, Klasse −1; bestätigt: Emulation (r105_lanchester, 3 Fälle E < 1, F ≤ 0, R-998)] -- bis dahin nahm der Port
## dort an, weil die Dämpfung s = 0 zu 0,75 machte.
static func kampf_annehmen(eigene: float, gefahr: float, schwelle: float = UEBERLEBEN_MIN, gedaempft: bool = false) -> bool:
	if eigene < 1.0:
		return false
	var s := ueberlebensanteil(eigene, gefahr)
	if s <= 0.0 and gefahr > 0.0:
		return false
	if gedaempft:
		s = 1.0 - 0.25 * (1.0 - s)
	return s >= schwelle


## I-994, Port-Zusatz `ausbruch` (Vorgabe: `ZUSAETZE`; Grundsatz I-974) `[Annahme: Port-Strategie]`: Ein eingeschlossener
## Held (`Partie._ki_ausbruch`: seit KI_EINGESCHLOSSEN_TAGE Tagen keine Handlung auf der Karte) nimmt jede Wache an, die er nach der Schätzung
## schlägt -- E > F wie gegen Helden (I-725, Schalter 1,0,0) statt Überlebensanteil ≥ UEBERLEBEN_MIN (R105). Wie im
## Original bleibt die Zone gesperrt, wenn er nicht stärker ist (R143); dann wartet er, wie der Eingeschlossene am
## Original (I-990).
static func ausbruch_annehmen(eigene: float, gefahr: float) -> bool:
	return eigene >= 1.0 and eigene > gefahr


## I-999: der Anteil, mit dem der Abstand zum stärksten Rivalen in den Ertrag geht [Exe: FUN_00c15b70 `mulsd 0xfc61a8`; bestätigt: Emulation (r105_lanchester, R-998)].
const RIVALE_ANTEIL := 0.1


## I-999: der Rivalen-Vorbehalt der Kampfschätzung [Exe: FUN_00c15b70 0xc15f2a–0xc16032, FUN_00cb2b50, FUN_00b46340; R105,
## R143; bestätigt: Emulation (r105_lanchester, 1 019 Fälle, R-998)]. Nach der Annahme (s ≥ 0,75) rechnet das Original den **Ertrag** eines Kampfes gegen
## Wachen, Garnisonen, Karawanen und Minen -- nicht gegen Helden, dort kehrt es vorher mit dem Heldenwert zurück (R147) --
## gegen den stärksten Rivalen: R = die größte Spielerstärke (Summe der Heldenstärken nach FUN_00cb27e0, ohne die bekämpfte
## Armee) eines aktiven, nicht verbündeten Spielers; S = die eigene Spielerstärke; s der (wo gedämpft: gedämpfte)
## Überlebensanteil; X der Ertrag des Kampfes (der Erfahrungswert FUN_00cb3720):
##   R ≤ 0 → X;   S > R → 0, wenn S · s < R, sonst X;   S ≤ R → X + RIVALE_ANTEIL · (S · s − R).
## Der Vorbehalt ändert nicht die Annahme (Klasse 0 bleibt), sondern den Wert: Ein Stapel ohne eigenen Objektwert wird mit
## Ertrag 0 nicht positiv (R103) und nicht gewählt -- „kein Kampf, der uns unter den stärksten Rivalen drückt“ --, seine
## Zone bleibt frei (R143); ein bewachtes Objekt behält seinen Objektwert und verliert nur den Wachwert.
## Ist die Schätzung erzwungen (`erzwungen`, fünftes Argument p5), entfällt der Vergleich: Ertrag = X [Exe: FUN_00c15b70
## 0xc15ef2; bestätigt: Emulation (r105_lanchester, 451 Fälle, R-998)]. Das Original schneidet den Ertrag zur Null auf
## int64 ab (0x94a130); der Port liefert float, int() davon ist gleich.
static func kampf_ertrag(eigene_gesamt: float, s: float, ertrag: float, rivale: float, erzwungen: bool = false) -> float:
	if erzwungen or rivale <= 0.0:
		return ertrag
	if eigene_gesamt > rivale:
		return 0.0 if eigene_gesamt * s < rivale else ertrag
	return ertrag + RIVALE_ANTEIL * (eigene_gesamt * s - rivale)


## I-999: ein Ziel mit dem Wachwert nach dem Rivalen-Vorbehalt (`kampf_ertrag`). Beim Neutralenstapel und bei der Karawane
## ist der ganze Wert der Ertrag X des Kampfes; bei einem bewachten Objekt (Stadt, Mine mit Garnison) ist der Wert Objektwert
## plus Wachwert, und den Erfahrungswert X des Originals kennt der Port dort nicht [Annahme: X = 0, wie I-725] -- der
## Vorbehalt kann den Wert also nur mindern (S ≤ R). `eigene` ist die Stärke des Helden für s (wie in `kampf_annehmen`),
## `gesamt` die Spielerstärke S, `rivale` R. Unverändert zurück, wenn der Vorbehalt nichts ändert; sonst eine Kopie mit
## neuem `wert` und der Marke `rivale`.
static func mit_rivalenvorbehalt(z: Dictionary, eigene: float, gesamt: float, rivale: float) -> Dictionary:
	var gefahr := float(z.get("gefahr", 0.0))
	var s := ueberlebensanteil(eigene, gefahr)
	if bool(z.get("gedaempft", false)):
		s = 1.0 - 0.25 * (1.0 - s)
	var art := str(z.get("art", ""))
	var x := float(z.get("wert", 0.0)) if art in ["AdvMapMonster", "Karawane"] else 0.0
	var neu := kampf_ertrag(gesamt, s, x, rivale)
	if neu == x:
		return z
	var zz := z.duplicate()
	zz["wert"] = float(z.get("wert", 0.0)) - x + neu
	zz["rivale"] = true
	return zz


## L-220: Makro-Regeln des Planers für die Kampfannahme. Eine Regel ist JSON, ausführbar ohne Code des Modells
## (`11_lernen/planer/kampfwahl.py` prüft dasselbe Format):
##
##     {"name": "frueh_vorsichtig",
##      "bedingung": {"tag_min": 1, "tag_max": 7, "arten": ["AdvMapMonster"], "stufe_min": 1, "stufe_max": 5,
##                    "verhaeltnis_min": 1.0, "verhaeltnis_max": 2.0},        # alles optional
##      "ueberleben_min": 0.9}
##
## `verhaeltnis` ist eigene Armeestärke durch Gefahr des Ziels. Es gilt die erste Regel, deren Bedingung passt; ohne
## Treffer und ohne Regeln bleibt UEBERLEBEN_MIN (R105) -- das Verhalten des Kerns ändert sich nur, wenn die Sicht
## Regeln trägt (`sicht.makro`, scripts/partie.gd `ki_makro`). Der Planer spielt keine Züge: Er verschiebt nur die
## Schwelle, über der die Karten-KI einen bewachten Kampf annimmt [Port-Zusatz für Messungen, kein Originalverhalten].
##
## Gilt eine Regel, zählt ihre Schwelle auf den **ungedämpften** Überlebensanteil (`kampf_annehmen_makro`): Die
## Dämpfung des Originals (I-815: kein Mensch kennt das Feld, dann reicht E > F) würde jede Schwelle unter 0,75 zur
## Attrappe machen -- s' = 1 − 0,25 · (1 − s) liegt immer über 0,75. Ohne Regel bleibt das Original samt Dämpfung.
static func makro_regel(makro: Array, tag: int, art: String, stufe: int, eigene: float, gefahr: float) -> Dictionary:
	if makro.is_empty():
		return {}
	var v := eigene / gefahr if gefahr > 0.0 else INF
	for r in makro:
		if not (r is Dictionary):
			continue
		var b: Dictionary = r.get("bedingung") if r.get("bedingung") is Dictionary else {}
		if tag < int(b.get("tag_min", 1)) or tag > int(b.get("tag_max", 1000000)):
			continue
		var arten = b.get("arten")
		if arten is Array and not (arten as Array).is_empty() and not (arten as Array).has(art):
			continue
		if stufe < int(b.get("stufe_min", 0)) or stufe > int(b.get("stufe_max", 1000000)):
			continue
		if v < float(b.get("verhaeltnis_min", 0.0)) or v > float(b.get("verhaeltnis_max", INF)):
			continue
		return r
	return {}


## Die Schwelle der ersten passenden Makro-Regel, sonst UEBERLEBEN_MIN (R105).
static func makro_ueberleben(makro: Array, tag: int, art: String, stufe: int, eigene: float, gefahr: float) -> float:
	var r := makro_regel(makro, tag, art, stufe, eigene, gefahr)
	if r.is_empty():
		return UEBERLEBEN_MIN
	return clampf(float(r.get("ueberleben_min", UEBERLEBEN_MIN)), 0.0, 1.0)


## Kampfannahme mit den Makro-Regeln des Planers: Passt eine Regel, gilt ihre Schwelle auf den ungedämpften
## Überlebensanteil; sonst das Original -- R105 mit der Dämpfung aus I-815 (`gedaempft`). Zielwahl und Wachzonen
## (scripts/partie.gd `_ki_zonen_setzen`) entscheiden über dieselbe Funktion, damit die KI keinen Stapel meidet,
## durch dessen Zone sie dann doch läuft (I-745: so entstanden 115 erzwungene Kämpfe).
static func kampf_annehmen_makro(makro: Array, tag: int, art: String, stufe: int, eigene: float, gefahr: float,
		gedaempft: bool) -> bool:
	var r := makro_regel(makro, tag, art, stufe, eigene, gefahr)
	if r.is_empty():
		return kampf_annehmen(eigene, gefahr, UEBERLEBEN_MIN, gedaempft)
	return kampf_annehmen(eigene, gefahr, clampf(float(r.get("ueberleben_min", UEBERLEBEN_MIN)), 0.0, 1.0), false)


## I-915, Port-Zusatz `kampf_rechnen` (Vorgabe: `ZUSAETZE`; Grundsatz I-974: Port-Strategie als Zusatz): Im
## Grenzband der Schätzung rechnet die Karten-KI den Kampf wirklich aus (`Rules_KI_Schnellkampf.kampf`: Heiler, Flieger,
## Magieresistenz, Heldenzauber, die die Zwei-Werte-Schätzung nicht sieht -- Nutzermuster I-885/I-905: leichte Kämpfe im
## Schnellkampf, teure genau nachrechnen). Band: Überlebensanteil der Schätzung ab `UEBERLEBEN_MIN` bis unter
## `KAMPF_RECHNEN_BIS` (3,2-fache Überlegenheit); darüber ist die Schätzung sicher, darunter lehnt R105 ohnehin ab.
## [Annahme: die obere Grenze; gewählt, weil dort Lanchester 0,95 verspricht und die Simulation kaum etwas Neues zeigt.]
const KAMPF_RECHNEN_BIS := 0.95
## Verlustschwelle: die Simulation nimmt an, wenn der Sieger höchstens diesen Anteil seines Armeewerts verliert. Das ist
## dieselbe Schwelle wie R105 in Wert gemessen: Überlebensanteil 0,75 der Stärke heißt 1 − 0,75² = 0,4375 des Werts
## verloren [Annahme: Quadratgesetz der Schätzung].
const KAMPF_VERLUST_MAX := 0.4375
const KAMPF_RECHNEN_SAAT := 915
const KAMPF_CACHE_MAX := 512
static var _kampf_cache: Dictionary = {}


static func _wache_schluessel(armee: Array) -> String:
	var teile: Array = []
	for x in armee:
		var st := Rules_Armeestapel.von(x)
		if st.count > 0:
			teile.append("%s:%d" % [st.key, st.count])
	return ",".join(teile)


## Ob das Ziel im Band liegt, in dem gerechnet wird: der Überlebensanteil (ohne Dämpfung) der Schätzung zwischen
## UEBERLEBEN_MIN und KAMPF_RECHNEN_BIS.
static func kampf_rechnen_band(eigene: float, gefahr: float) -> bool:
	if gefahr <= 0.0:
		return false
	var s := ueberlebensanteil(eigene, gefahr)
	return s >= UEBERLEBEN_MIN and s < KAMPF_RECHNEN_BIS


## I-915: Rechnet den Kampf `eigene` gegen `wache` aus und sagt, ob die KI ihn annimmt: sie muss siegen und darf höchstens
## KAMPF_VERLUST_MAX ihres Armeewerts verlieren. `held`: Datensatz des eigenen Helden (wird vervielfältigt, der Kampf
## ändert Mana), `wache_held` dessen Gegenstück; beide dürfen null sein. Feste Saat, Ergebnis je Aufstellung gemerkt -- der
## KI-Zug wird dadurch nicht spürbar langsamer. {angenommen, sieger, verlust, runden}.
## I-915: Die Weltsicht-Entscheidung -- Zusatz an, das Ziel trägt seine Wache und liegt im Band: den Kampf ausrechnen und
## ablehnen, wenn er nicht unter der Verlustschwelle gewonnen wird. Ohne den Zusatz immer false (Original R105).
static func _kampf_rechnen_lehnt_ab(sicht: Dictionary, held: Dictionary, z: Dictionary, eigene: float, gefahr: float) -> bool:
	var zusaetze: Dictionary = sicht.get("zusaetze") if sicht.get("zusaetze") is Dictionary else {}
	if not bool(zusaetze.get("kampf_rechnen", false)):
		return false
	var wache = z.get("wache")
	if not (wache is Array) or (wache as Array).is_empty():
		return false
	if not kampf_rechnen_band(eigene, gefahr):
		return false
	var r := kampf_rechnen(Array(held.get("armee", [])), wache, Dictionary(sicht.get("kreaturen", {})),
		held.get("datensatz"), z.get("wache_held"))
	return not bool(r.angenommen)


static func kampf_rechnen(eigene: Array, wache: Array, kreaturen: Dictionary, held = null, wache_held = null) -> Dictionary:
	var schluessel := kampf_schluessel(eigene, wache, held, wache_held)
	if _kampf_cache.has(schluessel):
		return _kampf_cache[schluessel]
	var aus: Dictionary = {}
	if kampf_vorab.has(schluessel):
		aus = kampf_vorab[schluessel]
	else:
		var a := kampf_auftrag(eigene, wache, held, wache_held)
		kampf_ausrechnen(a, kreaturen)
		aus = a.ergebnis
	if _kampf_cache.size() >= KAMPF_CACHE_MAX:
		_kampf_cache.clear()
	_kampf_cache[schluessel] = aus
	return aus


## I-950: Kämpfe, die der Aufrufer schon nebeneinander in Arbeitsfäden gerechnet hat (Partie._ki_kaempfe_vorrechnen):
## Schlüssel -> Ergebnis. `kampf_rechnen` nimmt sie genau dort, wo es sonst selbst rechnete -- Reihenfolge und Leeren des
## Gedächtnisses bleiben, wie sie waren, und damit jede Entscheidung. Der Aufrufer leert es, sobald er fertig gefragt hat:
## Der Schlüssel kennt vom Helden nur die Stufe.
static var kampf_vorab: Dictionary = {}

static func kampf_schluessel(eigene: Array, wache: Array, held = null, wache_held = null) -> String:
	return "%s|%s|%s|%s" % [_wache_schluessel(eigene), _wache_schluessel(wache),
		str((held as Dictionary).get("level", 0)) if held is Dictionary else "-",
		str((wache_held as Dictionary).get("level", 0)) if wache_held is Dictionary else "-"]


static func kampf_bekannt(schluessel: String) -> bool:
	return _kampf_cache.has(schluessel)


## Ein Kampf als Auftrag mit eigenen Kopien von allem, was der Kampf ändert.
static func kampf_auftrag(eigene: Array, wache: Array, held = null, wache_held = null) -> Dictionary:
	var opts := {"seed": KAMPF_RECHNEN_SAAT}
	if held is Dictionary:
		opts["held_a"] = (held as Dictionary).duplicate(true)
	if wache_held is Dictionary:
		opts["held_b"] = (wache_held as Dictionary).duplicate(true)
	return {"eigene": _kopie(eigene), "wache": _kopie(wache), "opts": opts, "ergebnis": {}}


static func kampf_ausrechnen(a: Dictionary, kreaturen: Dictionary) -> void:
	var vor: float = Rules_KI_Wert.armee_wert(a.eigene, kreaturen)
	var erg: Dictionary = Rules_KI_Schnellkampf.kampf(a.eigene, a.wache, kreaturen, a.opts)
	var sieger := int(erg.get("sieger", -1))
	var verlust := 1.0
	if vor > 0.0:
		var verloren := Rules_KI_Wert.armee_wert(Array(Dictionary(erg.get("verluste", {})).get(0, [])), kreaturen)
		verlust = clampf(verloren / vor, 0.0, 1.0)
	a["ergebnis"] = {"angenommen": sieger == 0 and verlust <= KAMPF_VERLUST_MAX, "sieger": sieger, "verlust": verlust,
		"runden": int(erg.get("runden", 0))}


static func _kopie(armee: Array) -> Array:
	var aus: Array = []
	for x in armee:
		var st := Rules_Armeestapel.von(x)
		if st.count > 0:
			aus.append({"key": st.key, "count": st.count})
	return aus


## Ziele auf der Karte (I-020), bewertet wie in der Zielwahl des Originals (I-240, I-635; R64 und R102 bis
## R104, die Funktionen `0x00c32400` und `0x00d90ae0`, benannt durch ihre Protokolltexte). Der Reihe nach:
##
## 0. Vorauswahl wie bisher: binnen einer Woche schon zweimal genommen (Minenkarussell, I-380), heute schon an
##    einen anderen eigenen Helden vergeben (I-390), der Sammler kämpft nicht (I-390), Garnison abholen nur, wenn
##    es lohnt und die Stadt nicht bedroht ist (I-340), Graben erst mit genug Puzzleteilen (I-260), zu stark
##    bewacht -- Überlebensanteil unter UEBERLEBEN_MIN (R105): nicht anfassen.
## 1. Suche in Wellen (R102, `suchgrenzen`): erst die Ziele bis zur ersten Kostengrenze; findet sich dort nichts,
##    die nächste. Ohne Rolle (der Freelancer des Originals) 1500, verdoppelt bis sechsmal; Kommandant und Sammler
##    (Commander, Collector) 700, dann 32 000. Die Sicht liefert weiter alle erreichbaren Ziele mit Wegkosten; die
##    Grenze wirkt hier auf `kosten` -- der Aufrufer rechnet keine Wellen (INV-2).
## 2. Schätzung je Ziel (R104, `_ziel_schaetzen`): Wert plus Bedrohung (`bedrohung`, R106). Das strategische Ziel
##    des Kartenskripts (`attraktor`, SetAIPlayer-/SetAIHeroAttractor) ±1 000 000 (`attraktor_wert`, I-540), dann
##    × Zufall 76 bis 100 % (`zufallsfaktor`, `mit_zufall`: float32 zur Null, auf int64 abgeschnitten, mindestens 1,
##    Negatives durch den Faktor; R-993). Ohne Würfel (`rng` null) bleibt der Wert -- Proben und Tests sind reproduzierbar.
## 3. Kostenausgleich (R103, `ziel_wert`): jenseits SearchAverageTerrainCost (Parameter avg, Vorgabe SUCHE_GELAENDEKOSTEN; seit I-959) nur für ein positives Paar Wert × 100 / Kosten,
##    ganzzahlig zur Null, mindestens ZIEL_MINDESTWERT 5 (R-993). Das Vortagsziel (`held.altes_ziel`) stattdessen
##    × 3/2, ganzzahlig (`altes_ziel_wert`) -- nur jenseits des Freibetrags, und ohne Zufall: das Original setzt es mit
##    seiner gestrigen Schätzung vor der Schleife; seit I-959 auch der Port, wenn die Sicht sie trägt
##    (`held.altes_paar`, `vortagsziel`: entfällt bei negativem Feldpaar der Zielkachel, FUN_00d95650).
## 4. Positiv heißt (R103, Schritt 7): Klasse über 0, oder Klasse 0 und Wert über 0, oder Zwang. Alles andere
##    fällt weg („discarded not bonus, because not positive").
## 5. Rangfolge (R103, `_rang_vor`): erst die Gefahrenklasse (`zielklasse`, I-540 mit der Gefahrenkarte: −1 im
##    Bereich stärkerer Feindhelden; I-995 mit der Pfadklasse: −1, wenn der Weg die Tagesgrenze auf einem gefährlichen
##    Haltefeld überschreitet; `klasse`: 2 = eigene Stadt von einem Feindhelden in
##    unter zwei Tagen bedroht, R106), dann der Wert, bei Gleichstand das nähere (Port-Strategie, `_rang_vor`; das
##    Original behält das früher Gelistete). Ein Ziel mit Zwang ist sofort das beste („new best", die Schleife endet).
## 6. Neutral nach positivem (R103, Schritt 3; R-615): „neutral" ist im Original nur der wertlose Fernpunkt -- der
##    Bewerter schreibt Klasse und Wert eines gewöhnlichen Objekts in den Zielsatz, und aufgenommen wird nur, was
##    Klasse oder Wert hat, sonst der Fernpunkt (Kosten über 299, Wert 0). Gewöhnliche Ziele mit Wert werden also
##    immer geschätzt und nach der Rangfolge (Punkt 5) gereiht; neben einem Ziel mit Gefahrenklasse fallen sie nicht weg
##    (I-665, bis dahin strich der Port sie). Den Fernpunkt ersetzt im Port die Erkundung (I-290), und Wertloses fällt
##    schon unter Punkt 4 -- ein eigener Filter entfällt. Die Kandidatenliste steht im Original in Wellenordnung
##    (R-615); das zählt nur bei Gleichstand, und dort behält das Original das früher Gelistete, der Port nimmt das
##    nähere (Punkt 5; bis R-993 hieß es hier, beide nähmen das nähere).
## 7. Bleibt nichts, entfällt die Wahl (R39) und der Held erkundet (I-290) -- ein Sammler oder Versorger mit dem
##    Port-Zusatz `sammler_sicher` (I-995, `rueckzug_planen`, Vorgabe: ZUSAETZE) zieht sich stattdessen in Sicherheit zurück.
##
## Eingeplant wird danach in dieser Rangfolge, soweit die Bewegungspunkte heute reichen. Ist die beste Wahl heute
## nicht erreichbar, läuft der Held auf sie zu und tut sonst nichts (R109: „not reach any target this turn" ist
## eine Protokollzeile, kein Abbruch; bis I-635 nahm der Port stattdessen, was erreichbar war, und lief nur ohne
## erreichbares Ziel los -- I-250 [Annahme]). Die Wegkosten kommen aus der Sicht (HeroController.path_cost) -- die
## KI rechnet sie nicht selbst nach. Nach jedem Ziel bleibt die Schätzung grob: Der nächste Weg beginnt beim
## erreichten Ziel, nicht beim Startfeld. Die Sicht wird deshalb nach jeder ausgeführten Handlung neu gebaut
## (scripts/partie.gd); dieser Plan ist die Reihenfolge, nicht der Fahrplan.
## Der Wochentagsvorbehalt fehlt bewusst [Exe: FUN_00c32e40 0x00c32ec2–0x00c32f5c; bestätigt: Emulation
## (r109_nach_zielwahl, 9958 Fälle, R-993); Port bewusst anders: Port-Strategie — Original: ist Tag idiv 7 Rest 6 (Tag
## aus Welt-Steckplatz 0xa8, Zählbasis offen: 7. oder 6. Wochentag), plant der Held nichts und behält das Ziel, wenn es
## Klasse < 0 oder Klasse 0 mit Wert ≤ 75 hat (und Held-Steckplatz 0x1c ≠ 0, Bedeutung offen)] -- der Held des Ports
## wartet nicht. Nicht gebaut (R104): die zwei
## Pfadwerte der Kachel (+0x28/+0x38, Mali nach R143).
static func _karte_planen(sicht: Dictionary, _kasse: Dictionary, rng: RandomNumberGenerator = null) -> Array:
	var held = sicht.get("held")
	if held == null:
		return []
	var ziele: Array = Array(sicht.get("ziele", []))
	if ziele.is_empty():
		var rueckzug0 := rueckzug_planen(sicht, held)   # I-995: Port-Zusatz sammler_sicher (Vorgabe: ZUSAETZE) -- sonst leer
		return rueckzug0 if not rueckzug0.is_empty() else _erkunden(sicht, held)
	# I-845: E der Kampfschätzung (R105) ist die Stärke nach R154 -- der Armeewert mal den Stufenfaktor des Helden
	# [Exe: FUN_00cb27e0; bestätigt R-945]. Bis I-845 ohne Stufenfaktor: ein Held ab Stufe 10 nahm zu wenig an.
	var eigene := Rules_KI_Wert.armee_wert(Array(held.get("armee", [])),
		Dictionary(sicht.get("kreaturen", {}))) * Rules_KI_Wert.stufenfaktor(int(held.get("stufe", 1)))
	var altes = held.get("altes_ziel", null)
	var altes_paar = held.get("altes_paar", null)        # I-959: die gestrige Schätzung [Klasse, Wert] des Vortagsziels
	var sp: Dictionary = Dictionary(sicht.get("spieler", {}))
	var staerke := Rules_KI_Stufen.staerke_fuer(str(sp.get("spielstaerke", "")), str(sp.get("schwierigkeit", "normal")))
	var vergeben: Array = Array(sicht.get("vergeben", []))
	var rolle := str(held.get("rolle", ""))
	var tauglich: Array = []
	var zu_stark: Array = []                  # I-948: nur am Kampf gescheitert -- nach dem Abholen vielleicht schlagbar
	var altes_kosten := -1
	for z in ziele:
		if int(z.get("eroberungen", 0)) >= RUECKEROBERN_GRENZE:
			continue                      # Minenkarussell (I-380): schon zweimal genommen
		if vergeben.has(Array(z.get("tile", []))):
			continue                      # I-390: nimmt heute schon ein anderer eigener Held
		if not _rolle_nimmt(rolle, held, z):
			continue                      # I-765: was die Rolle annimmt (R141, bis dahin I-390: der Sammler kämpft nicht)
		if bool(z.get("abholen", false)) and not abholen_lohnt(float(z.get("anwerbewert", 0.0)),
				float(sicht.get("tageseinkommen", 0.0))):
			continue                      # I-340: zu wenig in der Garnison für den Weg
		if str(z.get("art", "")) == "Graben" and not gral_graben_lohnt(z, staerke):
			continue                      # I-260: die Puzzlekarte gibt noch zu wenig her
		var gefahr := float(z.get("gefahr", 0.0))
		if str(z.get("art", "")) == "AdvMapHero":
			# I-725: Gegen einen Helden rechnet das Original die Schätzung erzwungen (Schalter 1,0,0): angenommen, sobald
			# die eigene Armee stärker ist (E > F'), ohne die 0,75-Schwelle und ohne Dämpfung [Exe: FUN_00d94250 0xd94db3,
			# CAdvMapHero::vslot0_o336 0x00c156f0 → FUN_00c15b70]. F' trägt partie.gd (CowardiceVersusHuman, FUN_00cb27e0).
			if gefahr > 0.0 and not feind_gewaenne(eigene, gefahr):
				zu_stark.append(z)
				continue
		elif gefahr > 0.0 and not kampf_annehmen_makro(Array(sicht.get("makro", [])), int(sicht.get("tag", 1)),
				str(z.get("art", "")), int(held.get("stufe", 1)), eigene, gefahr, bool(z.get("gedaempft", false))):
			zu_stark.append(z)
			continue                      # zu stark bewacht -- nicht anfassen (R105; L-220: Schwelle der Makro-Regel)
		if gefahr > 0.0 and _kampf_rechnen_lehnt_ab(sicht, held, z, eigene, gefahr):
			zu_stark.append(z)
			continue                      # I-915: im Grenzband rechnet der Zusatz kampf_rechnen den Kampf aus und lehnt ab
		if gefahr > 0.0 and str(z.get("art", "")) != "AdvMapHero" and float(sicht.get("rivale", 0.0)) > 0.0:
			# I-999: der Rivalen-Vorbehalt des Originals auf den Wachwert (R105/R143, `kampf_ertrag`) -- die Annahme bleibt,
			# der Wert eines Kampfes, der uns unter den stärksten Rivalen drückte, fällt auf 0 bzw. ins Negative
			z = mit_rivalenvorbehalt(z, eigene, float(sicht.get("staerke_gesamt", eigene)), float(sicht.get("rivale", 0.0)))
		tauglich.append(z)
		if altes != null and Array(z.get("tile", [])) == Array(altes):
			altes_kosten = int(z.get("kosten", 0))
	# R102: die Wellen. Eine bedrohte Stadt liefert partie.gd ohne `abholen` (I-655, `_ki_eigene_stadt_ziel`) -- die
	# Zielwahl selbst prüft seit I-695 keine Stadtgefahr mehr.
	var staedte_bedroht := int(sicht.get("staedte_bedroht", 0))
	var helden_zahl := maxi(1, Array(sicht.get("helden", [])).size())
	var staedte_zahl := int(sicht.get("staedte", 1))             # I-685: ohne Angabe eine Stadt
	var bewertet: Array = []
	for grenze in suchgrenzen(rolle, altes_kosten, int(held.get("mp", 0)), staedte_bedroht, helden_zahl, staedte_zahl):
		var welle: Array = tauglich.filter(func(z): return int(z.get("kosten", 0)) <= int(grenze))
		bewertet = _ziele_ordnen(welle, altes, rng, altes_paar)
		if not bewertet.is_empty():
			break
	bewertet = _planer_ordnen(sicht, tauglich, zu_stark, bewertet)     # I-948: Port-Zusatz planer (Vorgabe aus)
	if bewertet.is_empty():
		var rueckzug := rueckzug_planen(sicht, held)   # I-995: Port-Zusatz sammler_sicher (Vorgabe: ZUSAETZE) -- sonst leer
		if not rueckzug.is_empty():
			return rueckzug
		return _erkunden(sicht, held)     # bester Wert <= 0: keine Wahl (R39) -- dann weitersehen (I-290)

	var uebrig := int(held.get("mp", 0))
	var plan: Array = []
	var erstes: Dictionary = bewertet[0]
	if bool(erstes.z.get("verteidigen", false)) and int(erstes.kosten) == 0 and not bool(erstes.z.get("gral_bau", false)):
		# I-655: Er steht in der bedrohten Stadt, die er deckt, und bleibt (Zuteilung, im Original FUN_00bfed00). Ein
		# Besuch bewirkte nichts, und ohne Kartenhandlung schickte ihn der Aufrufer erkunden: eine Begründung wie `sparen`.
		return [{"art": "halten", "tile": erstes.z.get("tile", [0, 0]), "ziel_art": str(erstes.z.get("art", "")),
			"kosten": 0, "nutzen": erstes.nutzen, "klasse": erstes.klasse, "verteidigen": true,
			"grund": "haelt %s (Gefahrenklasse %d, R106)" % ["die bedrohte Stadt" if str(erstes.z.get("art", "")) == "AdvMapTown"
				else "das bedrohte eigene Objekt (I-705)", int(erstes.klasse)]}]
	var bonus := bonus_am_weg(sicht, tauglich, erstes.z)
	if not bonus.is_empty() and int(bonus.get("kosten", 0)) <= uebrig:
		return [{"art": "besuchen", "tile": bonus.get("tile", [0, 0]), "ziel_art": str(bonus.get("art", "")),
			"kosten": int(bonus.get("kosten", 0)), "nutzen": float(bonus.get("wert", 0.0)), "klasse": 0,
			"grund": "[Text]"}]
	if int(erstes.kosten) > uebrig:
		# Die Wahl ist heute nicht erreichbar: losgehen, und sonst nichts (R109) -- so weit der Weg heute reicht.
		# Ohne diesen Schritt verfolgte kein Held ein Ziel über mehr als einen Tag (I-250), und die Trägheit des
		# Vortagsziels (R103) hätte nichts, woran sie wirkt. Das Original gibt den ganzen Weg als Bewegungsbefehl aus und
		# kürzt erst danach (FUN_00ad9160, in der Emulation ein Stummel) [Exe: FUN_00c32e40 (FUN_00795e00, FUN_00c361b0);
		# bestätigt: Emulation (r109_nach_zielwahl, R-993)] -- bis zum Ende der Bewegungspunkte zu laufen ist damit verträglich.
		if uebrig > 0:
			plan.append(_verteidigen_kennzeichnen({"art": "bewegen", "tile": erstes.z.get("tile", [0, 0]),
				"ziel_art": str(erstes.z.get("art", "")), "kosten": uebrig, "nutzen": erstes.nutzen, "klasse": erstes.klasse,
				"paar": erstes.paar,
				"grund": "Zwangsziel des Kartenskripts, heute nicht erreichbar (R104)" if bool(erstes.zwang)
					else "Weg zur besten Wahl, heute nicht erreichbar (R109)"}, erstes.z))
		return plan
	for b in bewertet:
		var z: Dictionary = b.z
		var kosten := int(z.get("kosten", 0))
		if kosten > uebrig:
			continue
		uebrig -= kosten
		plan.append(_verteidigen_kennzeichnen({"art": "angriff" if float(z.get("gefahr", 0.0)) > 0.0 else "besuchen",
			"tile": z.get("tile", [0, 0]), "ziel_art": str(z.get("art", "")),
			"kosten": kosten, "nutzen": b.nutzen, "klasse": b.klasse, "paar": b.paar,
			"grund": "Zwangsziel des Kartenskripts (R104)" if bool(b.zwang)
				else "Rang nach Gefahrenklasse und Wert je Wegkosten (R103)"}, z))
	return plan


## I-948, Port-Zusätze `planer` und `planer_alle` (Vorgabe aus; Grundsatz I-974) `[Annahme: Port-Strategie]`: Nach der
## Wellenwahl ordnet der Mehrtagesplan (rules/ki_planer_sicht.gd) die zugelassenen Ziele -- sein erster Besuch rückt an Platz 0,
## außer dort steht Zwang, eine Gefahrenklasse, `verteidigen` oder ein Ziel des Strategieplans. Die Partie gibt dafür
## `sicht.planer` = {wege_holen: Callable(auswahl) -> Wege, reserviert: [[x, y, Plantag]], plan: der Plan vom vorigen Besuch
## desselben Tages, verteiler: Callable(n, f)} mit; den neuen Plan findet sie danach in `sicht.planer_ergebnis`. Ohne Zusatz
## oder ohne `sicht.planer` bleibt `bewertet` unverändert.
static func _planer_ordnen(sicht: Dictionary, tauglich: Array, zu_stark: Array, bewertet: Array) -> Array:
	var zusaetze: Dictionary = sicht.get("zusaetze") if sicht.get("zusaetze") is Dictionary else {}
	var alle := bool(zusaetze.get("planer_alle", false))
	var p = sicht.get("planer")
	if bewertet.is_empty() or not (alle or bool(zusaetze.get("planer", false))) or not (p is Dictionary) or Dictionary(p).is_empty():
		return bewertet
	var w := PlanerSicht.waehlen(sicht, tauglich, zu_stark, bewertet, p.wege_holen, Array(p.get("reserviert", [])),
		Dictionary(p.get("plan", {})), p.get("verteiler", Callable()), alle)
	sicht["planer_ergebnis"] = w.plan
	return w.bewertet


## I-980, Port-Zusatz `hauptheld` [Annahme: Port-Strategie]: Boni am Weg mitnehmen. Das Original kennt
## CollectPathBonusesMaxCost 400 und CollectPathBonusesClipValue 100 [Daten: DefaultStats.xdb/AI; die Regel dahinter ist
## nicht gelesen]; der Port nimmt vor der besten Wahl (`erstes`) das nächste unbewachte Ziel der Arten BONUS_ARTEN mit
## positivem Wert, das in BONUS_WEG_MAX_KOSTEN Bewegungspunkten liegt und keine Gefahrenklasse unter 0 trägt (Feindheld,
## Weg) -- Truhen, Haufen, Artefakte und die Gebäude des Zusatzes `gebaeude`. Ohne den Zusatz zog der Kommandant an den
## Truhen vorbei zu Minen und Städten, deren Wert (50 Tageserträge) jede Truhe übersteigt: Tag 7 bis 21 eine Truhe je KI
## [Port: Lauf I-980 vorher und hauptheld v1, Saat 1]. Leer = kein Bonus in Reichweite oder die beste Wahl ist selbst einer.
const BONUS_ARTEN := ["AdvMapTreasure", "AdvMapArtifact", "AdvMapBuilding"]
static func bonus_am_weg(sicht: Dictionary, tauglich: Array, erstes: Dictionary) -> Dictionary:
	var zusaetze: Dictionary = sicht.get("zusaetze") if sicht.get("zusaetze") is Dictionary else {}
	if not bool(zusaetze.get("hauptheld", false)) or bool(erstes.get("verteidigen", false)) or bool(erstes.get("zwang", false)):
		return {}
	if BONUS_ARTEN.has(str(erstes.get("art", ""))) and float(erstes.get("gefahr", 0.0)) <= 0.0 \
			and int(erstes.get("kosten", 0)) <= Rules_KI_Wert.BONUS_WEG_MAX_KOSTEN:
		return {}
	var best: Dictionary = {}
	for z in tauglich:
		if not BONUS_ARTEN.has(str(z.get("art", ""))) or float(z.get("gefahr", 0.0)) > 0.0 or float(z.get("wert", 0.0)) <= 0.0:
			continue
		var k := int(z.get("kosten", 0))
		if k > Rules_KI_Wert.BONUS_WEG_MAX_KOSTEN or zielklasse(z) < 0 or Array(z.get("tile", [])) == Array(erstes.get("tile", [])):
			continue
		if best.is_empty() or k < int(best.get("kosten", 0)):
			best = z
	return best


## I-655: Ein Planeintrag, der die bedrohte eigene Stadt nimmt, sagt es weiter -- der Aufrufer teilt den Helden der
## Stadt zu (im Original FUN_00d90ae0 → FUN_00bfed00, sobald das gewählte Ziel eine Bedrohung trägt).
static func _verteidigen_kennzeichnen(eintrag: Dictionary, z: Dictionary) -> Dictionary:
	if bool(z.get("verteidigen", false)):
		eintrag["verteidigen"] = true
	return eintrag


## Die Kandidaten einer Welle schätzen (R104), ausgleichen (R103) und ordnen; nur die positiven bleiben.
## Jeder Eintrag: {z, nutzen, klasse, zwang, kosten, paar}; `paar` = [Klasse, Wert] ist die rohe Schätzung vor dem
## Kostenausgleich -- das Paar, das die Zielwahl des Originals für ihren Sieger ausgibt (EDX) und morgen als Vortagsziel
## einsetzt. Leer = keine Wahl in dieser Welle (R102 sucht weiter).
## I-959: Mit `altes_paar` (die gestrige Schätzung des Vortagsziels `altes`) steht das Vortagsziel wie im Original neben
## der heutigen Schätzung desselben Ziels: es gilt `vortagsziel` (gestriges Paar, heutige Kosten × 3/2, Schranke über
## das Feldpaar), und die heutige Schätzung verdrängt es nur, wenn sie echt größer ist (Klasse, dann Wert; das Original
## setzt das Vortagspaar vor der Schleife als bisher Bestes) [Exe: FUN_00d90ae0; bestätigt: Emulation
## (r103_zielwahl_rang, R-993)]. Ohne `altes_paar` (erste Planung nach dem Laden, Proben) schätzt der Port das Vortagsziel
## heute neu, ohne Zufall und Attraktor, wie bis I-959.
static func _ziele_ordnen(kandidaten: Array, altes, rng: RandomNumberGenerator, altes_paar = null) -> Array:
	var aus: Array = []
	var mit_paar: bool = altes != null and altes_paar is Array and Array(altes_paar).size() >= 2
	for z in kandidaten:
		var klasse := zielklasse(z)
		var zwang := bool(z.get("zwang", false))   # I-540: nur das strategische Ziel (R104) zwingt, der Attraktor nicht
		var paar: Array = [klasse, 0.0]
		var nutzen := _ziel_schaetzen(z, null if mit_paar else altes, rng, klasse, paar)
		if mit_paar and Array(z.get("tile", [])) == Array(altes):
			var alt = vortagsziel(Array(altes_paar), int(z.get("kosten", 0)), float(z.get("feldgefahr", 0.0)))
			if alt != null and not (klasse > int(alt[0]) or (klasse == int(alt[0]) and nutzen > float(alt[1]))):
				klasse = int(alt[0])
				nutzen = float(alt[1])
				paar = [int(altes_paar[0]), float(altes_paar[1])]
		if not (zwang or klasse > 0 or (klasse >= 0 and nutzen > 0.0)):
			continue                      # nicht positiv (R103, Schritt 7)
		aus.append({"z": z, "nutzen": nutzen, "klasse": klasse, "zwang": zwang, "kosten": int(z.get("kosten", 0)),
			"paar": paar})
	aus.sort_custom(_rang_vor)
	return aus


## Schätzung eines Ziels (R104) mit Kostenausgleich (R103): `_karte_planen`, Punkte 2 und 3. `klasse` ist die
## Gefahrenklasse des Ziels (`zielklasse`) -- der Kostenausgleich prüft das Paar (Klasse, Wert), nicht den Wert allein.
## `paar` (optional, [Klasse, Wert]) bekommt den rohen Wert vor dem Kostenausgleich (I-959).
static func _ziel_schaetzen(z: Dictionary, altes, rng: RandomNumberGenerator, klasse: int = 0, paar: Array = []) -> float:
	var kosten := int(z.get("kosten", 0))
	var roh := float(z.get("wert", 0.0))
	if z.has("bedrohung"):                # R106: Summe ganzzahlig, zur Null abgeschnitten (R-998)
		roh = zielwert_mit_bedrohung(roh, float(z.get("bedrohung", 0.0)))
	if altes != null and Array(z.get("tile", [])) == Array(altes):
		if paar.size() >= 2: paar[1] = roh
		return altes_ziel_wert(roh, kosten)
	roh += attraktor_wert(int(z.get("attraktor", 0)))
	if rng != null:
		roh = mit_zufall(roh, zufallsfaktor(rng))
	if paar.size() >= 2: paar[1] = roh
	return ziel_wert(roh, kosten, klasse)


## I-540: der Attraktor des Kartenskripts (SetAIHeroAttractor / SetAIPlayerAttractor) im Wert des Objekts: Stufe 1
## + SearchPositiveAttractorValue, Stufe −1 − SearchNegativeAttractorValue (je 1 000 000), Stufe 2 macht die Klasse 3
## (`zielklasse`) [Exe: CEventValuePool::vslot0 0x00c17f60 → FUN_00c1c8d0; Daten: DefaultStats.xdb/AI; bestätigt:
## Emulation (r154_gefahrenkarte, 1008 in der vollen Funktion erreichbare Fälle, R-993)]. Er
## läuft danach durch Zufall und Kostenausgleich wie jeder Wert und zwingt nicht -- bis I-540 rechnete der Port ihn als
## das strategische Ziel aus R104 (× 1,5 + 20, Zwang), das aber `CSetHeroAITargetCmd` 0x00b2fb70 setzt [Annahme, widerlegt].
## R-993: nur Stufe −1 stößt ab; Stufen außerhalb −1..2 (−2, 3, …) wirken nicht -- bis dahin zählte der Port jede negative
## Stufe als −1 [Exe: CEventValuePool::vslot0 0x00c17f60 → FUN_00c1c8d0; bestätigt: Emulation (r154_gefahrenkarte, R-993)].
static func attraktor_wert(stufe: int) -> float:
	if stufe == 1: return float(Rules_KI_Wert.SUCHE_ANZIEHUNG)
	if stufe == -1: return -float(Rules_KI_Wert.SUCHE_ANZIEHUNG)
	return 0.0


## I-540: die Gefahr auf dem Feld eines Ziels (Gefahrenkarte, CheckHeroesDanger 1) [Exe: FUN_00c32400 0xc324cf–0xc3253e,
## FUN_00bfa860, FUN_00c161d0, FUN_00c16400; unbestätigt]: jedes Feld beginnt mit −E (die eigene Stärke,
## Rules_KI_Wert.staerke); jeder Held eines aktiven, nicht verbündeten Spielers, dessen Welle das Feld binnen
## Tagesbewegung + 300 erreicht, legt seine Stärke S minus Wegkosten / 32 (`>> 5`) darauf. `feinde` = [{staerke, kosten}].
static func feldgefahr(eigene: float, feinde: Array) -> float:
	var g := -eigene
	for f in feinde:
		g += float(f.get("staerke", 0.0)) - float(int(f.get("kosten", 0)) >> 5)
	return g


## I-540: die Gefahrenklasse A eines Ziels [Exe: FUN_00d931c0 0x00d931c0–0x00d932b6, FUN_00bfde50 0xbfe068–0xbfe0f5;
## Verknüpfung und Aufheben bestätigt: Emulation (r104_zielschaetzung, R-993)]. Verknüpft wird wie in FUN_00d931c0 (ist
## eine Klasse negativ, gilt die kleinste, sonst die größte): erst die Klasse des Ziels mit der **Pfadklasse** (Kachel
## +0x20), dann mit der **Feldklasse** (Kachel +0x30). Die Feldklasse ist −1, wenn die Gefahr des Feldes (`feldgefahr`)
## mindestens 1 ist; sie wird 0, wenn die Klasse NACH der Pfadklasse 3 ist (Attraktor Stufe 2) oder das Ziel einen
## Feindhelden trägt (Jagd, Bedrohung eines eigenen Objekts: Satz +0x40 mit Feld ≥ 0). Die Pfadklasse hebt nichts auf --
## bis R-993 hoben Jagd, Verteidigung und Klasse 3 sie wie die Feldklasse auf [Annahme, widerlegt], und der Port klemmte
## sie auf ≤ 0 (im Original eine volle Klasse). Ein Ziel mit −1 verliert gegen jedes mit 0 und ist allein nie positiv
## (R103). Dass Hero1 auf A2C2M1 Gottai nicht angreift, erklärt sie nicht: die drei Spieler dort sind Verbündete
## (Kartenteams, A-920); Kujins Armee zu leeren änderte nichts (R-935).
## I-995: die Pfadklasse (`pfadklasse`, von der Welle 0 oder −1) ist die Gefahr auf dem Weg: −1, wenn der Weg zum Ziel die
## Tagesgrenze auf einem gefährlichen Haltefeld überschreitet (der Held endete den Tag in Reichweite eines stärkeren
## Feindhelden) [Exe: FUN_00bfde50 0xbfe0d9–0xbfe0f5, FUN_00bfe400 -- Satz +0x30 des Haltefelds in den Klassensatz;
## unbestätigt]. Die Welle liefert sie (HeroController._ausbreiten: ein Umweg mit sicherem Haltefeld gewinnt; gefährliche
## Felder jenseits der Grenze werden von sicheren aus nicht betreten).
## Nicht gebaut: der Pfadwert (die Summe der Feldwerte, Kachel +0x28/+0x38; R104).
static func zielklasse(z: Dictionary) -> int:
	var klasse := int(z.get("klasse", 0))
	if int(z.get("attraktor", 0)) == 2:
		klasse = maxi(klasse, 3)
	klasse = _klasse_verknuepfen(klasse, int(z.get("pfadklasse", 0)))
	var feld := -1 if float(z.get("feldgefahr", 0.0)) >= 1.0 else 0
	if klasse == 3 or bool(z.get("jagd", false)) or bool(z.get("verteidigen", false)) or float(z.get("bedrohung", 0.0)) > 0.0:
		feld = 0
	return _klasse_verknuepfen(klasse, feld)


## Zwei Gefahrenklassen verknüpfen wie FUN_00d931c0: ist eine negativ, gilt die kleinere, sonst die größere [Exe:
## FUN_00d931c0; bestätigt: Emulation (r104_zielschaetzung, R-993)].
static func _klasse_verknuepfen(a: int, b: int) -> int:
	return mini(a, b) if mini(a, b) < 0 else maxi(a, b)


## Rangfolge (R103): Zwang zuerst, dann die höhere Gefahrenklasse, dann der höhere Wert [Exe: FUN_00d90ae0 (Klasse
## signed, dann Wert int64, ersetzt nur echt größer); bestätigt: Emulation (r103_zielwahl_rang, R-993)], dann das nähere
## [Exe: FUN_00d90ae0; bestätigt: Emulation (r103_zielwahl_rang, R-993); Port bewusst anders: Port-Strategie — Original:
## bei Gleichstand in Klasse und Wert bleibt das früher in der Wellenliste Stehende bzw. das Ausgangs- oder Vortagspaar,
## Schritt 5 des Heldenzyklus (R39) behält den ersten Eintrag (cmova)]. Bei vollem Gleichstand (auch gleiche Kosten) ist
## die Reihenfolge offen: sort_custom ist nicht stabil. Mehrere Zwangsziele reiht der Port nach Klasse und Wert, im
## Original siegt das erste und beendet die Schleife -- im Port setzt kein Aufrufer Zwang (das strategische Ziel hat keine
## Quelle, Rules_KI_Wert.ATTRAKTOR_ZUSCHLAG).
static func _rang_vor(a: Dictionary, b: Dictionary) -> bool:
	if bool(a.zwang) != bool(b.zwang):
		return bool(a.zwang)
	if int(a.klasse) != int(b.klasse):
		return int(a.klasse) > int(b.klasse)
	if float(a.nutzen) != float(b.nutzen):
		return float(a.nutzen) > float(b.nutzen)
	return int(a.kosten) < int(b.kosten)


## I-995, Port-Zusatz `sammler_sicher` (Vorgabe: `ZUSAETZE`; Grundsatz I-974: Port-Strategie als Zusatz): Ein Sammler
## oder Versorger ohne positives Ziel endet den Zug in Sicherheit statt zu erkunden -- in der nächsten eigenen Stadt, die er
## heute erreicht, sonst auf dem nächsten Feld außerhalb der Gefahrenkarte. Die Weltsicht liefert das Ziel (`rueckzug`:
## {tile, art, kosten}; scripts/partie.gd `_ki_rueckzug`) nur, wenn der Zusatz an ist und der Held auf einem gefährlichen
## Feld steht; die Rolle prüft der Kern (`held.rolle`). Begründung: c-b330/c-b399 (I-985) -- zwei Nebenhelden mit einer
## Kreatur fielen nacheinander in KI-Zügen; ob das Original Sammler so zieht, ist nicht belegt. Leer, wenn der Zusatz aus
## ist, die Rolle nicht passt, kein Ziel vorliegt oder die Punkte nicht reichen.
static func rueckzug_planen(sicht: Dictionary, held: Dictionary) -> Array:
	var zusaetze: Dictionary = sicht.get("zusaetze") if sicht.get("zusaetze") is Dictionary else {}
	if not bool(zusaetze.get("sammler_sicher", false)):
		return []
	var rolle := str(held.get("rolle", ""))
	if rolle != ROLLE_SAMMLER and rolle != ROLLE_VERSORGER:
		return []
	var rz = sicht.get("rueckzug", null)
	if not (rz is Dictionary):
		return []
	var kosten := int((rz as Dictionary).get("kosten", 0))
	if kosten <= 0 or kosten > int(held.get("mp", 0)):
		return []
	var art := str((rz as Dictionary).get("art", "feld"))
	if art == "AdvMapTown":
		return [{"art": "besuchen", "tile": (rz as Dictionary).get("tile", [0, 0]), "ziel_art": "AdvMapTown",
			"kosten": kosten, "nutzen": 0.0, "klasse": 0,
			"grund": "[Text]"}]
	return [{"art": "bewegen", "tile": (rz as Dictionary).get("tile", [0, 0]), "ziel_art": "rueckzug",
		"kosten": kosten, "nutzen": 0.0, "klasse": 0,
		"grund": "[Text]"}]


## Nichts zu holen, was er sieht: zum nächsten Feld am Rand des Erkundeten (I-290). Das Feld liefert die Weltsicht
## (`erkundung`: {tile, kosten} -- nächstes erreichbares freies Feld mit Unerkundetem im Umkreis); ohne es bleibt der
## Held stehen. [Annahme]: Wie das Original erkundet, sagen die Befunde nicht -- R39 kennt nur die Wahl unter
## bekannten Zielen. Ohne diesen Schritt stand jeder KI-Held still, sobald das Umfeld seiner Stadt abgeräumt war.
static func _erkunden(sicht: Dictionary, held) -> Array:
	var e = sicht.get("erkundung", null)
	if not (e is Dictionary) or held == null or int(held.get("mp", 0)) <= 0:
		return []
	return [{"art": "erkunden", "tile": (e as Dictionary).get("tile", [0, 0]), "ziel_art": "",
		"kosten": mini(int((e as Dictionary).get("kosten", 0)), int(held.get("mp", 0))), "nutzen": 0.0,
		"grund": "kein Ziel in Sicht: zum Rand des Erkundeten"}]


# ------------------------------------------------------------------ Rechnen
## Fehlt an diesen Kosten hoechstens Gold? Dann ist Sparen sinnvoll.
static func _nur_gold_fehlt(kosten: Dictionary, kasse: Dictionary) -> bool:
	for r in kosten:
		if r == "gold":
			continue
		if float(kasse.get(r, 0)) < float(kosten[r]):
			return false
	return true


## Reicht das Geld, ohne die Rücklage anzugreifen?
static func _bezahlbar(kosten: Dictionary, kasse: Dictionary, ruecklage: int) -> bool:
	for r in kosten:
		var haben := float(kasse.get(r, 0))
		if r == "gold":
			haben -= ruecklage
		if haben < float(kosten[r]):
			return false
	return true


## Wie viele Einheiten lassen sich kaufen, ohne die Rücklage anzugreifen?
static func _wie_viele(je: Dictionary, kasse: Dictionary, hoechstens: int, ruecklage: int) -> int:
	var n := hoechstens
	for r in je:
		var preis := float(je[r])
		if preis <= 0.0:
			continue
		var haben := float(kasse.get(r, 0))
		if r == "gold":
			haben -= ruecklage
		n = mini(n, int(floor(haben / preis)))
	return maxi(0, n)


static func _abbuchen(kosten: Dictionary, kasse: Dictionary) -> void:
	for r in kosten:
		kasse[r] = float(kasse.get(r, 0)) - float(kosten[r])
