## Zugreihenfolge, Kalender und das Ende der Partie.
##
## Vorher lag der Kalender im Königreich von Spieler 1 (scripts/kingdom.gd:
## `day`, `new_day()`). Mit mehreren Spielern geht das nicht mehr: Ein Tag ist
## erst vorbei, wenn ALLE gezogen haben. Diese Klasse hält deshalb den Tag und
## reicht den Zug weiter; die Königreiche wickeln nur noch ihren eigenen
## Tageswechsel ab, wenn sie dazu aufgefordert werden.
##
## Hängt an keiner Szene und ist damit kopflos prüfbar (tests/run_tests.gd).
class_name Rules_Runde
extends RefCounted

## Frist ohne Stadt, bis ein Spieler ausscheidet.
##
## Vom Nutzer so gesetzt: „wer eine Woche keine Stadt mehr hat und es nicht
## schafft, sie zurückzuerobern, verliert". Das ist auch die Regel der Vorlage —
## der Verlust der letzten Stadt ist nicht sofort das Ende, sondern der Beginn
## eines Wettlaufs.
const FRIST_TAGE := 7
const TAGE_JE_WOCHE := 7
const WOCHEN_JE_MONAT := 4
const Puzzle := preload("res://rules/puzzle.gd")

var tag := 1
var spieler: Array = []          ## Rules_Spieler, in Zugreihenfolge
var am_zug := 0                  ## Index in `spieler`
var beendet := false
var sieger_id := ""
## R-595: alle Sieger -- bei Teams das ganze Team (Lua Win/WinTeam geben den Sieg jedem Spieler des Teams,
## [Exe: FUN_00b461c0, unbestätigt]). `sieger_id` bleibt einer davon, der erste Mensch, sonst der erste.
var sieger_ids: Array = []
## Kampagnenkarte mit Kartenskript (R-030): Den Sieg erklärt das Skript (Win), nicht „wer übrig ist“ und nicht die
## Kartenziele -- A2C0M0 räumt die eroberte Stadt des Gegners und schaltet das nächste Ziel frei, statt zu enden. Die
## Niederlage bleibt: Scheidet der letzte menschliche Spieler aus, ist die Partie verloren. Setzt die Partie bei jedem
## Aufbau aus map-info.skript (kein Spielstandfeld).
var nur_skriptsieg := false

## Puzzlekarte und Grabstelle der Träne von Asha (Rules_Puzzle, A-150): ein Zustand je Partie wie der
## Kalender (INV-6). Legt die Partie beim Kartenstart an; null = kein Puzzle (Paket ohne gral_kandidaten).
var gral = null

## Die Mondwoche der Partie (R-290): drei Monde {zustand: [3], drehung: [3]} (Rules_Weeks) und die Woche, die sie
## gerade wählen – eine für alle Spieler, wie im Original. Leer = keine Monde (ältere Proben): dann zieht jedes
## Königreich wie früher für sich. `ohne_monsterwochen`: Kreaturenwochen gesperrt (Karte, Folgeaufgabe).
var monde: Dictionary = {}
var woche_id := ""
var ohne_monsterwochen := false
## Kalender der Karte (A-320): true = `MoonCalendar/NoMonsterWeeks.xdb` statt Default [Daten: map.xdb MoonCalendar].
var ohne_monster_kalender := false
## Beim Astrologen bestellte Wochen dieser Woche: [{spieler, woche}] (CWorld Liste +0x198, R82).
var astrologen_wuensche: Array = []
## Kartenziele (R-120) aus map-info.json: {gemeinsam: [ziel], je_spieler: {PLAYER_n: [ziel]}, regionen: [...]}, je Ziel
## {art, parameter, sofort, frist, text}. Leer = „Alle Feinde besiegen“ wie bisher.
var ziele: Dictionary = {}
## Seit welchem Tag ein Spieler ein Ziel mit `halten` ununterbrochen erfüllt: {spieler_id: {Zielindex: Tag}}.
var ziel_seit: Dictionary = {}
## Sortiment der Händler auf der Karte (A-140): {Objektschlüssel: {angebot, monat}} (rules/kartenhaendler.gd).
var haendler: Dictionary = {}
## Sphinxe der Karte (A-140): {Objektschlüssel: {raetsel, reihenfolge, erledigt}} (rules/sphinx.gd).
var sphinxe: Dictionary = {}
## Kartenregel der Karte (A-930, map-info.regelskript): ihr Zustand, z. B. rules/erbschaft_titanen.gd. Leer = keine.
var kartenregel: Dictionary = {}
## Zielarten, die der Port entscheidet; DEFEAT_ALL entscheidet `ausgang_pruefen` wie bisher.
const ZIELE_BEKANNT := ["DEFEAT_ALL", "BUILD_GRAAL", "CAPTURE_OBJECT", "OBTAIN_ARTIFACT"]

## Protokoll der Ereignisse seit dem letzten Abholen: [{art, spieler, text}].
## art: "frist_beginnt" | "frist_endet" | "stadt_zurueck" | "ausgeschieden" | "sieg" | "neuer_tag"
var ereignisse: Array = []


func starten(spieler_liste: Array, start_tag: int = 1) -> void:
	spieler = spieler_liste
	tag = start_tag
	am_zug = 0
	beendet = false
	sieger_id = ""
	sieger_ids = []
	ereignisse.clear()
	for s in spieler:                                   # R-925
		if s.hat_stadt():
			s.hatte_stadt = true
	# Falls Platz 1 gar nicht mitspielt: zum ersten lebenden weiterrücken.
	if not spieler.is_empty() and not _lebt(am_zug):
		am_zug = _naechster_lebenden_index(am_zug)


## Zustand für den Szenenwechsel. Die Spielerliste selbst sichert die Partie,
## hier steht nur, wo im Ablauf sie steht.
func sichern() -> Dictionary:
	return {"tag": tag, "am_zug": am_zug, "beendet": beendet, "sieger_id": sieger_id, "sieger_ids": sieger_ids.duplicate(),
		"gral": gral.sichern() if gral != null else {},
		"monde": monde.duplicate(true), "woche_id": woche_id, "ohne_monsterwochen": ohne_monsterwochen,
		"ohne_monster_kalender": ohne_monster_kalender, "astrologen_wuensche": astrologen_wuensche.duplicate(true),
		"ziele": ziele.duplicate(true), "ziel_seit": ziel_seit.duplicate(true), "haendler": haendler.duplicate(true),
		"sphinxe": sphinxe.duplicate(true), "kartenregel": kartenregel.duplicate(true)}


## Gegenstück zu sichern(); `spieler_liste` ist die bereits geladene Reihenfolge.
func laden(d: Dictionary, spieler_liste: Array) -> void:
	spieler = spieler_liste
	tag = int(d.get("tag", 1))
	am_zug = clampi(int(d.get("am_zug", 0)), 0, maxi(0, spieler.size() - 1))
	beendet = bool(d.get("beendet", false))
	sieger_id = str(d.get("sieger_id", ""))
	sieger_ids = Array(d.get("sieger_ids", [sieger_id] if sieger_id != "" else [])).duplicate()
	var g = d.get("gral", {})
	gral = null
	if g is Dictionary and not g.is_empty():
		gral = Puzzle.new()
		gral.laden(g)
	monde = Dictionary(d.get("monde", {})).duplicate(true)
	woche_id = str(d.get("woche_id", ""))
	ohne_monsterwochen = bool(d.get("ohne_monsterwochen", false))
	ohne_monster_kalender = bool(d.get("ohne_monster_kalender", false))
	astrologen_wuensche = Array(d.get("astrologen_wuensche", [])).duplicate(true)
	ziele = Dictionary(d.get("ziele", {})).duplicate(true)
	ziel_seit = Dictionary(d.get("ziel_seit", {})).duplicate(true)
	haendler = Dictionary(d.get("haendler", {})).duplicate(true)
	sphinxe = Dictionary(d.get("sphinxe", {})).duplicate(true)
	kartenregel = Dictionary(d.get("kartenregel", {})).duplicate(true)
	ereignisse.clear()


func aktiver() -> Rules_Spieler:
	if spieler.is_empty() or am_zug < 0 or am_zug >= spieler.size():
		return null
	return spieler[am_zug]


func lebende() -> Array:
	return spieler.filter(func(s): return s.lebt())


# ------------------------------------------------------------------ Kalender
func woche() -> int: return woche_von(tag)
func monat() -> int: return monat_von(tag)
func wochentag() -> int: return wochentag_von(tag)
## S-760: dieselbe Rechnung für Fenster, die nur die Tageszahl kennen (Stadtbildschirm: map_state.kday) -- der Tag selbst
## bleibt in der Runde (INV-6), hier wird nur umgerechnet.
static func woche_von(t: int) -> int: return int((t - 1) / TAGE_JE_WOCHE) % WOCHEN_JE_MONAT + 1
static func monat_von(t: int) -> int: return int((t - 1) / (TAGE_JE_WOCHE * WOCHEN_JE_MONAT)) + 1
static func wochentag_von(t: int) -> int: return (t - 1) % TAGE_JE_WOCHE + 1
func abs_woche() -> int: return int((tag - 1) / TAGE_JE_WOCHE) + 1
func datum_text() -> String: return "Monat %d, Woche %d, Tag %d" % [monat(), woche(), wochentag()]


# ------------------------------------------------------------------ Zugfolge
## Den Zug weiterreichen. Gibt zurück, was dabei passiert ist:
##   {neuer_tag: bool, aktiv: Rules_Spieler, uebergabe: bool, beendet: bool}
## `uebergabe` ist true, wenn ein anderer Mensch drankommt — dann gehört ein
## Übergabebildschirm dazwischen, sonst sieht der Nächste den Zug des Vorigen.
func zug_beenden() -> Dictionary:
	if beendet:
		return {"neuer_tag": false, "aktiv": aktiver(), "uebergabe": false, "beendet": true}
	var vorher: Rules_Spieler = aktiver()
	var naechster := _naechster_lebenden_index(am_zug)
	# Rückt der Index nicht weiter oder springt er zurück an den Anfang, ist die
	# Runde durch: alle Lebenden haben gezogen, der Tag wechselt.
	var neuer_tag := naechster <= am_zug
	am_zug = naechster
	if neuer_tag:
		tageswechsel()
	return {"neuer_tag": neuer_tag, "aktiv": aktiver(), "beendet": beendet,
		"uebergabe": vorher != aktiver() and aktiver() != null and aktiver().ist_mensch}


func _lebt(i: int) -> bool:
	return i >= 0 and i < spieler.size() and spieler[i].lebt()


## Nächster lebender Spieler nach `von`, umlaufend. Gibt `von` zurück, wenn es
## keinen anderen mehr gibt (letzter Überlebender zieht allein weiter).
func _naechster_lebenden_index(von: int) -> int:
	var n := spieler.size()
	if n == 0:
		return 0
	for schritt in range(1, n + 1):
		var i := (von + schritt) % n
		if spieler[i].lebt():
			return i
	return von


# ------------------------------------------------------- Tag, Frist, Ausgang
## Neuer Tag: hochzählen, dann die Fristen fortschreiben und das Ende prüfen.
## Die Königreiche rechnen ihr Einkommen selbst ab; hier geht es nur um Zeit
## und Ausgang.
func tageswechsel() -> void:
	tag += 1
	# Wochenbeginn: die Monde drehen weiter und wählen die neue Woche (R-290, Rules_Weeks).
	if wochentag() == 1 and not monde.is_empty():
		if astrologen_wuensche.is_empty():
			Rules_Weeks.monde_weiter(monde)
		else:
			# A-320: eine der bestellten Wochen, die Monde springen bis zu ihr (R82). Welcher Wunsch gewinnt, würfelt
			# das Original; hier aus Tag und Mondstand, damit Laden und Nachspielen dasselbe liefern [Annahme].
			var summe := tag
			for z in Array(monde.get("zustand", [])): summe += int(z)
			var w: Dictionary = astrologen_wuensche[summe % astrologen_wuensche.size()]
			Rules_Weeks.monde_zu_woche(monde, str(w.get("woche", "")), ohne_monsterwochen, ohne_monster_kalender)
			astrologen_wuensche.clear()
		woche_id = Rules_Weeks.woche_aus_monden(monde, ohne_monsterwochen, ohne_monster_kalender)
	ereignisse.append({"art": "neuer_tag", "spieler": "", "text": "Tag %d (%s)" % [tag, datum_text()]})
	fristen_pruefen()
	ausgang_pruefen()


## Die Monde der Partie setzen und die erste Woche daraus wählen (R-290).
func monde_setzen(m: Dictionary, ohne_monster: bool = false, monsterloser_kalender: bool = false) -> void:
	monde = m.duplicate(true)
	ohne_monsterwochen = ohne_monster
	ohne_monster_kalender = monsterloser_kalender
	astrologen_wuensche.clear()
	woche_id = Rules_Weeks.woche_aus_monden(monde, ohne_monsterwochen, ohne_monster_kalender)


## Astrologenturm (A-320): eine Woche für den nächsten Wochenbeginn bestellen. Nicht am 7. Tag der Woche und nur
## einmal je Spieler und Woche [Exe: CWorld::vslot48 0x00a55740; unbestätigt; Fan-Handbuch S. 328]. "" = angenommen,
## sonst der Grund.
func woche_bestellen(spieler_id: String, woche: String) -> String:
	if monde.is_empty(): return "Keine Monde in dieser Partie."
	if wochentag() == TAGE_JE_WOCHE: return "Am letzten Tag der Woche nimmt der Astrologe keine Bestellung an."
	for w in astrologen_wuensche:
		if str(w.get("spieler", "")) == spieler_id: return "Ihr habt diese Woche schon eine Woche bestellt."
	astrologen_wuensche.append({"spieler": spieler_id, "woche": woche})
	return ""


## Das Angebot des Astrologen für die laufende Woche (drei Wochen, R82).
func astrologen_angebot(rng: RandomNumberGenerator) -> Array:
	if monde.is_empty(): return []
	return Rules_Weeks.astrologen_angebot(monde, woche_id, rng, ohne_monsterwochen, ohne_monster_kalender)


## Die nächsten `n` Wochen ohne Bestellung (Anzeige des Astrologen: die kommenden zwei).
func kommende_wochen(n: int = 2) -> Array:
	if monde.is_empty(): return []
	return Rules_Weeks.kommende_wochen(monde, n, ohne_monsterwochen, ohne_monster_kalender)


## Fristen fortschreiben. Wird beim Tageswechsel aufgerufen, kann aber auch
## direkt geprüft werden, wenn mitten im Zug eine Stadt den Besitzer wechselt.
func fristen_pruefen() -> void:
	for s in spieler:
		if not s.lebt():
			continue
		if s.hat_stadt():
			s.hatte_stadt = true                            # R-925
			if s.ohne_stadt_seit >= 0:
				s.ohne_stadt_seit = -1
				ereignisse.append({"art": "stadt_zurueck", "spieler": s.id,
					"text": "%s hat wieder eine Stadt — die Frist ist abgewendet." % _name(s)})
			continue
		# Keine Stadt. Ohne Helden gibt es auch niemanden, der eine zurückholen
		# könnte — dann ist das Warten auf das Fristende nur eine Formalie.
		# R-999: Auf einer Kampagnenkarte mit Kartenskript bleibt ein Spieler, der nie eine Stadt hatte, auch ohne
		# Helden im Spiel -- das Skript setzt sie ihm später ein (A1C1M1: PLAYER_3 bekommt Gillion und Itil erst, wenn
		# alle Bauernhöfe gefallen sind [Daten: A1C1M1/MapScript.lua secondary1, DeployReserveHero]; der Sieg kommt dort
		# ohnehin nur per Win()). [Annahme: das Original scheidet einen solchen Platz nicht aus -- die Mission
		# verlangt ihn bis zum Ende.]
		if not s.hat_helden():
			if nur_skriptsieg and not s.hatte_stadt:
				continue
			_ausscheiden(s, "%s hat weder Stadt noch Helden." % _name(s))
			continue
		# R-925: Wer nie eine Stadt hatte, hat keine Frist -- im Original scheidet ein Spieler, der ohne Stadt beginnt,
		# nicht aus (A2C2M1: Gottai 16 Tage ohne Stadt, weiter im Spiel) [Fan-Messung: R-925, 07.10.2026].
		if not s.hatte_stadt:
			continue
		if s.ohne_stadt_seit < 0:
			s.ohne_stadt_seit = tag
			ereignisse.append({"art": "frist_beginnt", "spieler": s.id,
				"text": "[Text] %s %d"
					% [_name(s), FRIST_TAGE]})
		elif tag - s.ohne_stadt_seit >= FRIST_TAGE:
			_ausscheiden(s, "%s war eine Woche ohne Stadt." % _name(s))


## Verbleibende Tage der Frist, oder -1 wenn keine läuft. Fürs HUD.
func frist_rest(s: Rules_Spieler) -> int:
	if s.ohne_stadt_seit < 0:
		return -1
	return maxi(0, FRIST_TAGE - (tag - s.ohne_stadt_seit))


func _ausscheiden(s: Rules_Spieler, grund: String) -> void:
	s.ausgeschieden = true
	ereignisse.append({"art": "ausgeschieden", "spieler": s.id, "text": grund + " Ausgeschieden."})


## U-978: Ein Mensch streckt im Hot-Seat die Waffen (Esc-Menü „Kapitulieren“) und scheidet sofort aus, auch mit Stadt
## und Helden [offiziell: TotE-Handbuch S. 29 „Any human player can stop playing at any time and surrender“]. Wortlaut
## [Daten: texts/UI/Common/MPPLayerSurrenderedMessage.txt]. Danach entscheidet `ausgang_pruefen`, ob einer übrig ist.
const KAPITULATION_TEXT := "Spieler %s hat die Waffen gestreckt und das Spiel verloren."

func kapitulieren(s: Rules_Spieler) -> void:
	if s == null or not s.lebt() or beendet:
		return
	s.ausgeschieden = true
	ereignisse.append({"art": "ausgeschieden", "spieler": s.id, "text": KAPITULATION_TEXT % _name(s)})
	ausgang_pruefen()


## Ist die Partie entschieden? Wer als Einziger übrig ist, gewinnt -- bei Teams das Team, dessen Spieler als Einzige
## übrig sind: „Alle Feinde besiegen“ überspringt Verbündete [Exe: CDefeatAllObjectiveCondition::vslot4 0x00db7040,
## unbestätigt] (R-595).
func ausgang_pruefen() -> void:
	if beendet:
		return
	var uebrig := lebende()
	if nur_skriptsieg:
		if not uebrig.any(func(s): return s.ist_mensch):
			beendet = true
			sieger_id = ""
			ereignisse.append({"art": "sieg", "spieler": "", "text": "Mission gescheitert."})
		return
	if not uebrig.is_empty() and uebrig.all(func(s): return s.verbuendet_mit(uebrig[0])):
		_sieg_des_teams(uebrig)
		ereignisse.append({"art": "sieg", "spieler": sieger_id,
			"text": "%s %s gewonnen." % [" und ".join(uebrig.map(func(s): return _name(s))), "hat" if uebrig.size() == 1 else "haben"]})
	elif uebrig.is_empty():
		# Kann eintreten, wenn der letzte Spieler am selben Tag ausscheidet.
		beendet = true
		sieger_id = ""
		ereignisse.append({"art": "sieg", "spieler": "", "text": "Niemand ist übrig — unentschieden."})
	elif spieler.any(func(s): return s.ist_mensch) and not uebrig.any(func(s): return s.ist_mensch):
		# A-977: Spielten Menschen mit und lebt keiner mehr, ist die Partie verloren -- auch wenn noch mehrere KI leben.
		# Bis A-977 lief sie dann weiter: Die Tafel bot „Weiter“, und es kam nie wieder ein Mensch an die Reihe (I-984,
		# Lauf 1 Tag 31, Lauf 3 Tag 46). Im Original endet die Einzelpartie mit dem Ausscheiden des Spielers [Annahme:
		# mit zwei übrigen KI nicht gemessen; gegen eine KI greift oben der Sieg des Teams]. Partien ohne Menschen
		# (Lernläufe, Liga) und Hot-Seat mit einem lebenden Menschen laufen weiter.
		beendet = true
		sieger_id = ""
		ereignisse.append({"art": "sieg", "spieler": "", "text": "Ihr habt die Partie verloren."})


# ------------------------------------------------------------------ Kartenziele (R-120)
## Die Ziele eines Spielers: die gemeinsamen und seine eigenen (PlayerSpecific) [Daten: map.xdb Objectives/Primary].
func ziele_von(spieler_id: String) -> Array:
	var aus: Array = Array(ziele.get("gemeinsam", [])).duplicate()
	aus.append_array(Array(Dictionary(ziele.get("je_spieler", {})).get(spieler_id, [])))
	return aus


## Ist ein Ziel erfüllt? `stand` ist der Zustand des Spielers, den die Partie aus Königreich und Karte zusammenträgt:
## {gral: bool (eine eigene Stadt hat den Gral gebaut), objekte: [Kartennamen, die ihm gehören],
##  artefakte_in_region: {Region: [Artefakte, die seine Helden dort tragen]}}. So bleibt der Zielzustand, wo er
## ohnehin steht (INV-6); die Runde entscheidet nur.
static func ziel_erfuellt(ziel: Dictionary, stand: Dictionary) -> bool:
	var par: Array = ziel.get("parameter", [])
	match str(ziel.get("art", "")):
		"BUILD_GRAAL":
			return bool(stand.get("gral", false))
		"CAPTURE_OBJECT":
			return not par.is_empty() and Array(stand.get("objekte", [])).has(str(par[0]))
		"OBTAIN_ARTIFACT":
			# [Artefakt, Region]: das Artefakt in die Region bringen (A2M4 „… und bringt sie in Eure Heimatstadt“,
			# Region vor der Stadt); ohne Region genügt der Besitz [Annahme].
			if par.is_empty(): return false
			var art := str(par[0])
			if par.size() < 2 or str(par[1]) == "":
				return Array(stand.get("artefakte", [])).has(art)
			return Array(Dictionary(stand.get("artefakte_in_region", {})).get(str(par[1]), [])).has(art)
	return false


## Sieg über ein Kartenziel: Wer ein Ziel mit `sofort` (InstantVictory) erfüllt, gewinnt; ebenso, wer alle seine Ziele
## außer „Alle besiegen“ erfüllt hat [Annahme: so liest der Port die Hauptziele – im Original enden die Karten mit
## Sofortsieg, R-120 fand keine andere]. `stand_je`: {spieler_id: stand}.
func ziele_pruefen(stand_je: Dictionary) -> void:
	if beendet or ziele.is_empty() or nur_skriptsieg: return
	for s in lebende():
		var zl := ziele_von(s.id)
		var eigene: Array = zl.filter(func(z): return str(z.get("art", "")) != "DEFEAT_ALL" and ZIELE_BEKANNT.has(str(z.get("art", ""))))
		if eigene.is_empty(): continue
		var st: Dictionary = stand_je.get(s.id, {})
		var seit: Dictionary = ziel_seit.get(s.id, {})
		var alle := true
		for i in range(eigene.size()):
			var z: Dictionary = eigene[i]
			# Frist (Timeout): danach zählt das Ziel nicht mehr [Annahme: Tage ab Spielbeginn; A1S1 14].
			if int(z.get("frist", -1)) > 0 and tag > int(z.frist):
				alle = false
				continue
			var ok := ziel_erfuellt(z, st)
			# Halten (Holdout): erst erfüllt, wenn es seit `halten` Tagen ununterbrochen gilt [Daten: map.xdb Holdout;
			# A1S1 „Erobert und haltet die Stadt drei Tage lang“ = Holdout 2, gezählt ab dem Tag der Eroberung].
			if int(z.get("halten", -1)) > 0:
				var k := str(i)
				if not ok: seit.erase(k)
				else:
					if not seit.has(k): seit[k] = tag
					ok = tag - int(seit[k]) >= int(z.halten)
			if ok and bool(z.get("sofort", false)):
				ziel_seit[s.id] = seit
				_ziel_sieg(s, z)
				return
			alle = alle and ok
		ziel_seit[s.id] = seit
		if alle:
			_ziel_sieg(s, eigene[0])
			return


func _ziel_sieg(s: Rules_Spieler, z: Dictionary) -> void:
	_sieg_des_teams(lebende().filter(func(x): return x.verbuendet_mit(s)), s)
	var t := str(z.get("text", ""))
	ereignisse.append({"art": "sieg", "spieler": s.id,
		"text": "%s hat das Kartenziel erreicht%s und gewonnen." % [_name(s), (" („%s“)" % t) if t != "" else ""]})


## Die Regionen der Karte, in denen ein Feld liegt ([x, y], Etage) -- für den Zielstand.
func regionen_bei(feld: Vector2i, etage: int) -> Array:
	var aus: Array = []
	for r in ziele.get("regionen", []):
		if not (r is Dictionary) or int(r.get("etage", 0)) != etage: continue
		var q: Array = r.get("rechteck", [0, 0, -1, -1])
		if feld.x >= mini(int(q[0]), int(q[2])) and feld.x <= maxi(int(q[0]), int(q[2])) \
				and feld.y >= mini(int(q[1]), int(q[3])) and feld.y <= maxi(int(q[1]), int(q[3])):
			aus.append(str(r.get("name", "")))
	return aus


## Ereignisse abholen und die Liste leeren (das HUD holt sie ab und schreibt sie
## ins Protokoll; zweimal melden wäre lästig).
func ereignisse_abholen() -> Array:
	var e := ereignisse.duplicate()
	ereignisse.clear()
	return e


## R-595: Die Partie endet mit diesen Siegern (ein Spieler oder sein Team). `sieger_id` ist `zuerst`, sonst der erste
## Mensch unter ihnen, sonst der erste -- so zeigt die Kartenszene, die nur `sieger_id` vergleicht, einem Menschen im
## siegreichen Team den Sieg.
func _sieg_des_teams(sieger: Array, zuerst: Rules_Spieler = null) -> void:
	beendet = true
	sieger_ids = sieger.map(func(s): return s.id)
	var menschen := sieger.filter(func(s): return s.ist_mensch)
	var vertreter: Rules_Spieler = zuerst if zuerst != null else (menschen[0] if not menschen.is_empty() else sieger[0])
	sieger_id = vertreter.id
	if not sieger_ids.has(sieger_id): sieger_ids.push_front(sieger_id)


## R-595: Hat dieser Spieler gewonnen (allein oder mit seinem Team)?
func hat_gewonnen(spieler_id: String) -> bool:
	return beendet and (sieger_ids.has(spieler_id) or (sieger_id != "" and sieger_id == spieler_id))


func _name(s: Rules_Spieler) -> String:
	return s.anzeige_name()
