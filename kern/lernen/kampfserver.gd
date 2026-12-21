## Kampfserver (L-020): der Regelkern als Umgebung für Lernverfahren.
##
## Ein kopfloser Godot-Prozess, der über TCP Kämpfe des Regelkerns spielt. Er rechnet **keine Regel** (INV-2,
## KOL-001, KOL-004): aufgebaut wird mit `Rules_KI_Schnellkampf.stellen`, gespielt mit `Rules_Kampf.ausspielen`.
## Neu ist nur der Entscheider: für die Lernseiten schickt er je Zug `Rules_KI_Beobachtung.vektor(lage)` und die
## erlaubten Nummern aus `Rules_KI_Aktionen.maske(lage)` an den Client und wartet blockierend auf die Nummer; die
## andere Seite spielt eine benannte Regel (`Rules_KI_Kampf.wahl_nach_regel`). Helden und Kriegsmaschinen handeln
## wie im Schnellkampf von selbst.
##
## Aufruf (der Regeltestlauf startet ihn nie – INV-10):
##   ../../02_tools/godot_console.exe --headless --path . --script res://lernen/kampfserver.gd -- port=47811 [host=127.0.0.1] [einmal=1]
##
## Protokoll: je Nachricht eine JSON-Zeile, UTF-8, `\n` am Ende. Ein Client je Verbindung, beliebig viele Kämpfe.
##
##   → {"befehl": "info"}                    (mit "format": "f32" kommt die Beobachtung danach als "b64", siehe unten)
##      Helden-Stufe 2: mit "beobachtung": 3 schreibt der Server für diese Verbindung die Fassung 3 (Vorgabe 2)
##   ← {"art": "info", "protokoll": 2, "format": "liste", "beobachtung_fassung": 2, "aktionen_fassung": 2, "laenge": 383, "aktionen": 196,
##      "merkmale": […], "global": […], "plaetze": 7, "spalten": 12, "zeilen": 10, "schuss_ab": 2, "nahkampf_ab": 9, "feld_ab": 16}
##   → {"befehl": "reset", "armee_a": [{"key": "Haven/Archer", "count": 20}, …], "armee_b": […], "seed": 7,
##      "lernseiten": [0], "gegner": "wert", "max_aktionen": 600}          (auch: held_a, held_b, max_stufe, lehrer)
##      L-270: "held_neu_a"/"held_neu_b": {"name": "Ossir"} oder {"klasse": "Knight"}, dazu "stufe": 21,
##      "kriegsmaschinen": ["ballista", …] -- der Server baut den Helden (`_held_bauen`), wenn held_a/held_b fehlt;
##      "koeder": [0] -- Köder-Splitter und Taktik-Aufstellung der Seite (K-954), nur mit Held der Seite wirksam.
##      Ohne diese Schlüssel spielt der Server wie vorher (gleicher Seed, gleiche Züge, gleicher Kampf).
##      "gegner" ist eine Regel von Rules_KI_Kampf – oder "netz:<Datei>" (L-120, Selbstspiel-Liga): dann spielt die andere
##      Seite ein eingefrorenes Netz im Format von data/kampfnetz.json über Rules_KI_Netz, einmal geladen und behalten.
##   ← {"art": "zug", "seite": 0, "stapel": "A1", "b": [369 Zahlen], "erlaubt": [0, 1, 9, 23, …], "r": 0.0}
##      mit "lehrer": "wert" im reset trägt jeder Zug dazu "lehrer": 23 – die Nummer, die diese Regel hier wählte
##      (−1, wenn ihre Wahl keine Nummer hat, etwa eine aktivierte Fähigkeit). Für das Vortraining am Lehrer (L-040).
##      mit "format": "f32" (L-150) statt "b" der Schlüssel "b64": die 369 Zahlen als float32, little-endian, Base64 –
##      ungerundet und ohne Zahlenliste im JSON (Protokoll 2; ohne Angabe bleibt es bei "b", Protokoll 1 lesbar)
##      Helden-Stufe 2: mit "pruef_netz": <Datei> im reset trägt jeder Zug dazu "pruef_werte" (die Aktionswerte dieses
##      Netzes im Kern, Rules_KI_Netz) und "pruef_nummer" -- für den Gleichheitstest Python gegen Godot
##   → {"befehl": "step", "aktion": 9}
##      L-120: mit "wuerfel": <n> setzt der Server den Zufall des Kerns vor diesem Zug neu. Für die Suche: Das
##      Nachspielen bis hierher bleibt gleich, ab hier ist der Ausgang eine frische Stichprobe statt des echten
##      Kampfverlaufs (sonst wählte die Suche den Zug, dessen Würfel sie schon kennt). Ohne das Feld wie bisher.
##   …
##   ← {"art": "ende", "sieger": 0, "aktionen": 41, "abgebrochen": false, "r": {"0": 1.37}, "wert": {"0": …, "1": …},
##      "anfang": {"0": …, "1": …}, "ungueltig": 0, "entscheidungen": 17}
##   → {"befehl": "held", "spec": {…wie held_neu_a…}, "saat": 3}   (Helden-Stufe 1: baut nur den Helden)
##   ← {"art": "held", "name", "klasse", "stufe", "spezialisierung", "fertigkeiten", "talente", "zauber", "artefakte",
##      "rucksack", "maschinen", "mana", "werte": [Angriff, Verteidigung, Zauberkraft, Wissen, Glück, Moral], "saetze"}
##   → {"befehl": "schluss"}                                               (oder die Verbindung schließen)
##
## Zustand sichern (für die Suche: statt den Kampf je Ausspielung von vorn nachzuspielen), alles freiwillig:
##   → {"befehl": "sichern"}       nur, während der Server auf "step" wartet: tiefe Kopie des Kampfs mitten in dieser
##   ← {"art": "gesichert", "kennung": 3, "teile": 290}   Entscheidung (lernen/zustand_kopie.gd); er wartet dann weiter
##   → {"befehl": "laden", "kennung": 3}   jederzeit: ein laufender Kampf wird ohne "ende" verworfen, der gesicherte
##   ← {"art": "zug", …}           geht an derselben Stelle weiter -- dieselbe Zugnachricht wie beim Sichern, danach wie
##                                 gewohnt "step" (auch mit "wuerfel"). Eine Sicherung lässt sich beliebig oft laden.
##   → {"befehl": "freigeben", "kennung": 3}   ← {"art": "frei", "kennung": 3}
##   Je Verbindung höchstens SICHERUNGEN_MAX Sicherungen (die älteste fällt heraus). Ohne diese Befehle wie bisher.
##
## **Belohnung** `r` **[Annahme, für L-040 zu justieren]**: nullsummig in Armeewert, aus Sicht der Seite am Zug –
## (vernichteter Restwert des Gegners − verlorener eigener Restwert) seit der letzten eigenen Entscheidung, geteilt
## durch den halben Anfangswert beider Armeen; am Ende dazu +1 für den Sieg, −1 für die Niederlage, 0 sonst.
## L-120: `"sieg_gewicht"` im reset setzt statt ±1 ein anderes Gewicht des Endergebnisses (Vorgabe 1 – wie seit L-040).
## Restwert ist `Rules_KI_Kampf.stapel_restwert` (Trefferpunkte × Power je Trefferpunkt), Maschinen zählen nicht.
##
## Eine Nummer, die in der Lage nicht gilt, wird zu „verteidigen“ und in `ungueltig` gezählt. Bricht der Client
## mitten im Kampf ab, spielt die Gegnerregel den Kampf zu Ende, und der Server wartet auf die nächste Verbindung.
extends SceneTree

## Über `preload` statt über die Klassennamen (Stolperstein 6.4): der Server startet auch in einem Arbeitsbaum, dessen
## Klassencache `Rules_KI_Beobachtung` und `Rules_KI_Aktionen` noch nicht kennt.
const Beob := preload("res://rules/ki_beobachtung.gd")
const Akt := preload("res://rules/ki_aktionen.gd")
const Kartenheld := preload("res://rules/kartenheld.gd")     # L-270: Helden im reset
const Kopie := preload("res://lernen/zustand_kopie.gd")       # Zustand sichern
const PORT_VORGABE := 47811
const SICHERUNGEN_MAX := 256

var _kreaturen: Dictionary = {}
var _heldendaten: Array = []      # L-270: data/heroes.json (GameData.hero_data)
var _peer: StreamPeerTCP = null
var _puffer := PackedByteArray()
var _getrennt := false
var _f32 := false                  # L-150: Beobachtung als Base64-float32 statt als Zahlenliste (je Verbindung)
var _fassung: int = Beob.FASSUNG   # Helden-Stufe 2: Fassung der Beobachtung (je Verbindung, "beobachtung" in info)
var _netze: Dictionary = {}        # L-120: Gegnernetze der Liga, Pfad -> Rules_KI_Netz
var _sicherungen: Dictionary = {}  # Zustand sichern: Kennung -> gesicherter Kampf (je Verbindung)
var _naechste_kennung := 1
var _wartend: Dictionary = {}      # ein "laden", das mitten in einem Kampf kam: nach dessen Verwerfen ausführen


func _init() -> void:
	call_deferred("_run")


func _arg(name: String, vorgabe: String) -> String:
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with(name + "="): return str(a).substr(name.length() + 1)
	return vorgabe


func _run() -> void:
	var gd = root.get_node_or_null("GameData")
	if gd == null:
		print("Kampfserver: kein GameData-Autoload"); quit(1); return
	_kreaturen = gd.creatures
	_heldendaten = gd.hero_data
	var port := int(_arg("port", str(PORT_VORGABE)))
	var host := _arg("host", "127.0.0.1")
	var einmal := _arg("einmal", "0") == "1"
	var server := TCPServer.new()
	var fehler := server.listen(port, host)
	if fehler != OK:
		print("Kampfserver: Port %d nicht frei (Fehler %d)" % [port, fehler]); quit(1); return
	print("Kampfserver bereit auf %s:%d (Beobachtung %d Zahlen, %d Aktionen)" % [host, port,
		Beob.LAENGE, Akt.ANZAHL])
	while true:
		if server.is_connection_available():
			_peer = server.take_connection()
			_peer.set_no_delay(true)
			_puffer = PackedByteArray()
			_getrennt = false
			_f32 = false
			_fassung = Beob.FASSUNG
			_sicherungen = {}
			_wartend = {}
			_bedienen()
			_peer = null
			if einmal: break
		else:
			OS.delay_msec(2)
	server.stop()
	quit(0)


# ---------------------------------------------------------------- Leitung
## Eine Zeile lesen (blockierend). "" heißt: die Verbindung ist weg.
##
## Gewartet wird im Betriebssystem, nicht in einer Schleife (L-150): `get_data(1)` blockiert, bis ein Byte da ist
## (Godot wartet dafür mit `poll` auf dem Socket). Bis L-150 wartete der Server aktiv – ein Schlaf kostet auf Windows
## mindestens eine Millisekunde, das hätte 227 statt gut 1000 Schritte/s bedeutet –, und jeder wartende Server hielt
## einen Kern voll beschäftigt; mit mehr Umgebungen als Kernen nahmen sie den rechnenden die Zeit weg.
func _zeile() -> String:
	while true:
		var ende := _puffer.find(10)
		if ende >= 0:
			var text := _puffer.slice(0, ende).get_string_from_utf8()
			_puffer = _puffer.slice(ende + 1)
			return text
		_peer.poll()
		if _peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			_getrennt = true
			return ""
		var n := _peer.get_available_bytes()
		var teil: Array = _peer.get_data(n if n > 0 else 1)      # 1: blockiert bis zum nächsten Byte
		if int(teil[0]) != OK:
			_getrennt = true
			return ""
		_puffer.append_array(teil[1])
	return ""


func _nachricht() -> Dictionary:
	var text := _zeile()
	if text == "": return {}
	var d = JSON.parse_string(text)
	return d if d is Dictionary else {"befehl": "unlesbar"}


func _senden(d: Dictionary) -> void:
	if _peer == null or _getrennt: return
	if _peer.put_data((JSON.stringify(d) + "\n").to_utf8_buffer()) != OK: _getrennt = true


func _bedienen() -> void:
	while not _getrennt:
		var n := _nachricht()
		if n.is_empty(): return
		match str(n.get("befehl", "")):
			"info":
				_f32 = str(n.get("format", "")) == "f32"
				var f := int(n.get("beobachtung", Beob.FASSUNG))
				if not Beob.FASSUNGEN.has(f):
					_senden({"art": "fehler", "grund": "Beobachtung Fassung %d gibt es nicht (%s)" % [f, str(Beob.FASSUNGEN)]})
				else:
					_fassung = f
					_info_senden()
			"reset":
				_kampf(n)
			"laden":
				_laden(n)
			"freigeben":
				_freigeben(n)
			"sichern":
				_senden({"art": "fehler", "grund": "sichern geht nur mitten in einem Kampf, wenn der Server auf step wartet"})
			"held":                           # Helden-Stufe 1: den gebauten Helden zeigen (Tests, Prüfung der Würfel)
				var hb: Dictionary = _held_bauen(n.get("spec", {}), int(n.get("saat", 0)))
				if hb.has("fehler"):
					_senden({"art": "fehler", "grund": hb.fehler})
				else:
					var hs := Rules_Held.von(hb.held)
					var eff: Dictionary = Rules_Modifiers.hero_effective(hb.held)
					_senden({"art": "held", "name": hs.name, "klasse": hs.klasse_oder("Knight"), "stufe": hs.level,
						"spezialisierung": hs.specialization, "fertigkeiten": hs.fertigkeiten_lesen(),
						"talente": hs.talente_lesen(), "zauber": hs.zauber_lesen(), "artefakte": hs.artefakte_lesen(),
						"rucksack": hs.rucksack_lesen(), "maschinen": hs.kriegsmaschinen, "mana": hs.mana,
						"werte": [int(eff.attack), int(eff.defence), int(eff.spellpower), int(eff.knowledge),
							int(eff.luck), int(eff.morale)], "saetze": Rules_Artifacts.set_counts(hb.held)})
			"schluss":
				return
			_:
				_senden({"art": "fehler", "grund": "unbekannter Befehl: %s" % str(n.get("befehl", ""))})


func _info_senden() -> void:
	_senden({"art": "info", "protokoll": 2, "format": "f32" if _f32 else "liste",
		"beobachtung_fassung": _fassung, "beobachtung_fassungen": Beob.FASSUNGEN,
		"aktionen_fassung": Akt.FASSUNG, "laenge": Beob.laenge(_fassung),
		"aktionen": Akt.ANZAHL, "merkmale": Beob.merkmal_namen(_fassung),
		"zauber_ab": Akt.ZAUBER_AB, "zauber_slots": Akt.ZAUBER_SLOTS, "zauber_ziele": Akt.ZAUBER_ZIELE,   # I-520
		"global": Beob.global_namen(_fassung),
		# L-030: die Aufteilung der Nummern und des Vektors -- Python legt nichts davon selbst fest
		"plaetze": Beob.PLAETZE, "spalten": Beob.SPALTEN, "zeilen": Beob.ZEILEN,
		"verteidigen": Akt.VERTEIDIGEN, "warten": Akt.WARTEN, "schuss_ab": Akt.SCHUSS_AB,
		"nahkampf_ab": Akt.NAHKAMPF_AB, "feld_ab": Akt.FELD_AB})


# ---------------------------------------------------------------- ein Kampf
## L-270: ein Held aus {name | klasse, stufe, kriegsmaschinen} über denselben Weg wie die Kartenhelden
## (`Rules_Kartenheld.bauen`): `name` nimmt Klasse, Fertigkeiten, Talente und Spezialisierung aus data/heroes.json,
## `klasse` (Knight, Ranger, … wie Rules_Hero.CLASSES) einen Helden ohne Eintrag; die Stufe über die Erfahrung
## (`Rules_Experience.xp_for_level`, die Werte je Stufe würfelt `Rules_Hero.add_xp` mit `saat`). Kriegsmaschinen als
## Port-Kennung (ballista, first_aid_tent, ammo_cart) oder Paketname.
## Helden-Stufe 1 (Konzept Heldenstrategien), alle Schlüssel freiwillig – ohne sie baut der Server wie unter L-270:
##   "fertigkeiten": {HERO_SKILL_…: 1..3}, "talente": [HERO_SKILL_…]  ersetzen die Startfertigkeiten aus heroes.json
##   "aufstieg": true   je gewonnener Stufe ein Angebot wie im Spiel (`Rules_Skills.offer`, neue Fertigkeiten nach
##                      class_probs) und eine gleichverteilt gewählte Option daraus [Annahme: die Wahl der Karten-KI
##                      ist nicht portiert]; danach Erleuchtung nachziehen (`sync_enlightenment`)
##   "gilde": 0..5, "bibliothek": bool   Zauber der Magiergilde der Heldenfraktion bis zu dieser Stufe
##                      (`Rules_Magic.guild_draw`), gelernt wird, was der Held beherrschen darf (`learn_from_guild`)
##   "zauber": [Port-Kennung]   dazu gelernte Zauber (ebenfalls nur, was er beherrschen darf)
##   "artefakte": [Kennung aus data/artifacts.json]   aufgenommen und angelegt (`Rules_Artifacts.aufnehmen`: freier
##                      passender Platz, sonst Rucksack); Sätze wirken über die angelegten Teile
## Mit einem dieser Schlüssel beginnt der Held mit vollem Mana (`Rules_Magic.max_mana`, nach Artefakten).
## Liefert {held} oder {fehler}.
func _held_bauen(spec, saat: int) -> Dictionary:
	if not (spec is Dictionary): return {"fehler": "erwartet ein Objekt {name|klasse, stufe, kriegsmaschinen}"}
	var name := str(spec.get("name", ""))
	var daten: Dictionary = {}
	if name != "":
		daten = Kartenheld.daten_suchen({"skriptname": name}, _heldendaten)
		if daten.is_empty(): return {"fehler": "kein Held %s in data/heroes.json" % name}
	else:
		var klasse := str(spec.get("klasse", "Knight"))
		if not Rules_Hero.CLASSES.has(klasse): return {"fehler": "unbekannte Klasse %s" % klasse}
		daten = {"name": "Lernheld", "class": klasse}
	var e := {"skriptname": name, "erfahrung": Rules_Experience.xp_for_level(int(spec.get("stufe", 1)))}
	if spec.has("kriegsmaschinen"):
		var ms: Array = []
		for m in spec.get("kriegsmaschinen", []):
			var id := str(Kartenheld.MASCHINE.get(str(m), m))
			if not Rules_Kriegsmaschinen.WERTE.has(id): return {"fehler": "unbekannte Kriegsmaschine %s" % str(m)}
			ms.append(id)
		e["maske"] = 16
		e["maschinen"] = ms
	if spec.has("fertigkeiten") or spec.has("talente"):
		var fert: Dictionary = {}
		var fs = spec.get("fertigkeiten", {})
		if not (fs is Dictionary): return {"fehler": "fertigkeiten: erwartet {HERO_SKILL_…: Meisterschaft}"}
		for id in fs:
			if not Rules_Skills.is_skill(str(id)): return {"fehler": "unbekannte Fertigkeit %s" % str(id)}
			fert[str(id)] = clampi(int(fs[id]), 1, Rules_Skills.MAX_MASTERY)
		var tal: Array = []
		for id in spec.get("talente", []):
			if not Rules_Skills.is_perk(str(id)): return {"fehler": "unbekanntes Talent %s" % str(id)}
			tal.append(str(id))
		daten = daten.duplicate()
		daten["skills"] = fert
		daten["perks"] = tal
	var rng := RandomNumberGenerator.new()
	rng.seed = saat
	var h: Dictionary = Kartenheld.bauen(e, daten, {}, rng).held
	var stufe1 := false
	if bool(spec.get("aufstieg", false)):
		stufe1 = true
		for i in range(Rules_Held.von(h).level - 1):
			var ang: Dictionary = Rules_Skills.offer(h, rng)
			var wahl: Array = Array(ang.get("skills", [])) + Array(ang.get("perks", []))
			if wahl.is_empty(): continue
			Rules_Skills.apply_choice(h, wahl[rng.randi_range(0, wahl.size() - 1)], rng)
		Rules_Skills.sync_enlightenment(h, rng)
	if spec.has("gilde"):
		stufe1 = true
		var gilde: Dictionary = {}
		var fraktion := Rules_Hero.faction_of(h)
		var genommen: Array = []
		for lv in range(1, clampi(int(spec.get("gilde", 0)), 0, 5) + 1):
			gilde[lv] = Rules_Magic.guild_draw(fraktion, lv, rng, bool(spec.get("bibliothek", false)), genommen)
			genommen.append_array(gilde[lv])
		Rules_Magic.learn_from_guild(h, gilde, false)
	if spec.has("zauber"):
		stufe1 = true
		for id in spec.get("zauber", []):
			if Rules_Magic.spell(str(id)).is_empty(): return {"fehler": "unbekannter Zauber %s" % str(id)}
			if Rules_Magic.can_learn(h, str(id)): Rules_Magic.learn(h, str(id))
	if spec.has("artefakte"):
		stufe1 = true
		for id in spec.get("artefakte", []):
			if not Rules_Artifacts.exists(str(id)): return {"fehler": "unbekanntes Artefakt %s" % str(id)}
			Rules_Artifacts.aufnehmen(h, str(id))
	if stufe1 or spec.has("fertigkeiten") or spec.has("talente"):
		Rules_Held.von(h).mana = Rules_Magic.max_mana(h)
	return {"held": h}


func _restwerte(stapel: Array) -> Dictionary:
	var w := {0: 0.0, 1: 0.0}
	for s in stapel:
		if int(s.get("anzahl", 0)) <= 0 or str(s.get("maschine", "")) != "": continue
		w[int(s.get("seite", 0))] += Rules_KI_Kampf.stapel_restwert(s)
	return w


func _kampf(n: Dictionary) -> void:
	var armee_a: Array = n.get("armee_a", [])
	var armee_b: Array = n.get("armee_b", [])
	if armee_a.is_empty() or armee_b.is_empty():
		_senden({"art": "fehler", "grund": "reset braucht armee_a und armee_b"}); return
	for e in armee_a + armee_b:
		if not _kreaturen.has(str(e.get("key", ""))):
			_senden({"art": "fehler", "grund": "unbekannte Kreatur: %s" % str(e.get("key", ""))}); return
		e["count"] = int(e.get("count", 1))           # JSON liefert Kommazahlen
	var lernseiten: Array = []
	for s in n.get("lernseiten", [0]): lernseiten.append(int(s))
	var gegner := str(n.get("gegner", "wert"))
	var lehrer := str(n.get("lehrer", ""))
	var sieg_gewicht := float(n.get("sieg_gewicht", 1.0))       # L-120, Vorgabe wie seit L-040
	# I-520: Messung der Lücken der Fassung 1. Wählt der Lehrer etwas ohne Nummer (art faehigkeit, kreaturzauber, bauwerk,
	# gating) und steht diese Art in "lehrer_durchgriff", spielt der Kern die Wahl der Regel statt der Nummer des Clients;
	# der Client bekommt seinen Zug und die Nummer der besten nummerierten Aktion trotzdem. Nur mit "lehrer".
	var durchgriff: Array = []
	for d in n.get("lehrer_durchgriff", []): durchgriff.append(str(d))
	# L-120: ein eingefrorenes Netz als Gegner. Der Kern stellt mit "wert" auf (Helden, Maschinen), die Züge der
	# Gegenseite kommen dann aus dem Netz -- Rules_KI_Kampf bleibt unberührt (Maßstab, .claude/rules/lernen.md).
	var gegner_netz = null
	if gegner.begins_with("netz:"):
		var pfad := gegner.substr(5)
		if not _netze.has(pfad): _netze[pfad] = Rules_KI_Netz.laden(pfad)
		gegner_netz = _netze[pfad]
		if str(gegner_netz.fehler) != "":
			_senden({"art": "fehler", "grund": "Gegnernetz %s: %s" % [pfad, gegner_netz.fehler]}); return
		gegner = "wert"
	# Helden-Stufe 2: "pruef_netz": <Datei> -- je Zug der Lernseite rechnet der Kern dieses Netz auf derselben Lage mit
	# (Rules_KI_Netz, in seiner Fassung) und schickt Werte und Nummer mit: der Gleichheitstest Python gegen Godot.
	var pruef_netz = null
	if n.has("pruef_netz"):
		var pp := str(n.pruef_netz)
		if not _netze.has(pp): _netze[pp] = Rules_KI_Netz.laden(pp)
		pruef_netz = _netze[pp]
		if str(pruef_netz.fehler) != "":
			_senden({"art": "fehler", "grund": "Prüfnetz %s: %s" % [pp, pruef_netz.fehler]}); return
	var opts := {"seed": int(n.get("seed", 0)), "ki_a": gegner, "ki_b": gegner}
	for schluessel in ["held_a", "held_b", "max_stufe", "held_handelt", "schwierigkeit"]:
		if n.has(schluessel): opts[schluessel] = n[schluessel]
	# L-270: Helden baut der Server, nicht Python (L-080) -- "held_neu_a"/"held_neu_b" wie ein Kartenheld (Rules_Kartenheld)
	for seite in [0, 1]:
		var sl := "held_neu_a" if seite == 0 else "held_neu_b"
		if not n.has(sl) or opts.has("held_a" if seite == 0 else "held_b"): continue
		var hb: Dictionary = _held_bauen(n[sl], int(n.get("seed", 0)) * 2 + seite)
		if hb.has("fehler"):
			_senden({"art": "fehler", "grund": "%s: %s" % [sl, hb.fehler]}); return
		opts["held_a" if seite == 0 else "held_b"] = hb.held
	# L-270: Köder-Splitter und Taktik-Aufstellung (K-954) -- wirkt nur für eine Seite mit Held (Rules_KI_Schnellkampf.stellen)
	if n.has("koeder"):
		var kd: Array = []
		for s in n.get("koeder", []): kd.append(int(s))
		opts["koeder"] = kd
	var g: Dictionary = Rules_KI_Schnellkampf.stellen(armee_a, armee_b, _kreaturen, opts)
	var k: Rules_Kampf = g.kampf
	var anfang := _restwerte(k.lebende().map(func(o): return k.ki_stapel(o)))
	# Zustand sichern: alles, was ein Kampf über `ausspielen` hinaus braucht, steht in `ctx` -- `_sichern` kopiert die
	# veränderlichen Teile (Kampf, Würfel, Restwerte, Summen, Zähler), der Rest gilt für den ganzen Kampf.
	var ctx := {"k": k, "rng": g.rng, "regel": g.entscheider, "held_entscheider": g.held_entscheider,
		"max_aktionen": int(n.get("max_aktionen", Rules_KI_Schnellkampf.MAX_AKTIONEN)),
		"lernseiten": lernseiten, "lehrer": lehrer, "durchgriff": durchgriff, "sieg_gewicht": sieg_gewicht,
		"gegner_netz": gegner_netz, "pruef_netz": pruef_netz, "anfang": anfang,
		"norm": maxf(1.0, (float(anfang[0]) + float(anfang[1])) / 2.0),
		"letzter": {0: anfang.duplicate(), 1: anfang.duplicate()},     # Restwerte bei der letzten Entscheidung je Seite
		"summe": {0: 0.0, 1: 0.0},
		"zaehler": {"ungueltig": 0, "entscheidungen": 0, "durchgriffe": 0},
		"vor_zug": {}, "verwerfen": false}
	_spielen(ctx, null)
	if not _wartend.is_empty(): _laden(_wartend)


## Einen Kampf aus `ctx` spielen (aus `_kampf` oder `_laden`). `fortsetzen`: der Stapel, in dessen Entscheidung gesichert
## wurde -- dann geht der Kampf dort weiter (`Rules_Kampf.ausspielen_ab`). Ein verworfener Kampf (ein "laden" kam,
## während er lief) schickt kein "ende".
func _spielen(ctx: Dictionary, fortsetzen) -> void:
	var k: Rules_Kampf = ctx.k
	var regel: Callable = ctx.regel
	var lernseiten: Array = ctx.lernseiten
	var gegner_netz = ctx.gegner_netz
	var pruef_netz = ctx.pruef_netz
	var lehrer: String = ctx.lehrer
	var durchgriff: Array = ctx.durchgriff
	var letzter: Dictionary = ctx.letzter
	var summe: Dictionary = ctx.summe
	var zaehler: Dictionary = ctx.zaehler
	var norm: float = ctx.norm

	var entscheider := func(lage: Dictionary) -> Dictionary:
		if bool(ctx.verwerfen): return {"art": "verteidigen"}     # verworfen: nur noch bis zur nächsten Schleifenrunde
		var seite := int(Dictionary(lage.get("handelnder", {})).get("seite", 0))
		if not lernseiten.has(seite) and gegner_netz != null: return gegner_netz.wahl(lage)
		if _getrennt or not lernseiten.has(seite): return regel.call(lage)
		var jetzt := _restwerte(lage.get("stapel", []))
		var vor: Dictionary = letzter[seite]
		var r := ((float(vor[1 - seite]) - float(jetzt[1 - seite])) - (float(vor[seite]) - float(jetzt[seite]))) / norm
		ctx.vor_zug = {"seite": seite, "letzter": vor, "summe": summe[seite]}     # für `_sichern`: der Stand vor diesem Zug
		letzter[seite] = jetzt
		summe[seite] = float(summe[seite]) + r
		var m: PackedByteArray = Akt.maske(lage)
		var zug := {"art": "zug", "seite": seite, "stapel": str(lage.handelnder.get("id", "")),
			"erlaubt": Akt.erlaubte(m), "r": snappedf(r, 0.00001)}
		if _f32:
			zug["b64"] = Marshalls.raw_to_base64(Beob.vektor(lage, _fassung).to_byte_array())
		else:
			var b: Array = []
			for x in Beob.vektor(lage, _fassung): b.append(snappedf(x, 0.0001))
			zug["b"] = b
		# L-040: die Wahl einer benannten Regel als Nummer -- `wahl_nach_regel` liest nur die Lage, würfelt nicht.
		# Wählt sie etwas, wofür es keine Nummer gibt, wird ohne diese Möglichkeiten noch einmal gefragt: der Lehrer
		# nennt dann seine beste *nummerierte* Aktion. Seit L-040 kamen neben den Fähigkeiten (`handlungen`) die
		# Kreaturzauber (K-640), das Aufbrechen von Bauwerken (K-600) und das Gating dazu; L-150 fragt deshalb nach der
		# Nummer, nicht mehr nach der Art (vorher nannte der Lehrer bei einem Kreaturzauber -1).
		var wl_voll := {}                          # I-520: die Wahl der Regel, wenn es für sie keine Nummer gibt
		if lehrer != "":
			var wl: Dictionary = Rules_KI_Kampf.wahl_nach_regel(lehrer, lage)
			if Akt.wahl_zu_nummer(lage, wl) < 0:
				wl_voll = wl
				var ohne: Dictionary = lage.duplicate()
				for schluessel in ["handlungen", "kreaturzauber", "bauwerke"]: ohne[schluessel] = []
				ohne.erase("gating")
				wl = Rules_KI_Kampf.wahl_nach_regel(lehrer, ohne)
			zug["lehrer"] = Akt.wahl_zu_nummer(lage, wl)
		if pruef_netz != null:
			var pw: Array = []
			for x in pruef_netz.werte(Beob.vektor(lage, pruef_netz.beob_fassung)): pw.append(x)
			zug["pruef_werte"] = pw
			zug["pruef_nummer"] = pruef_netz.nummer(lage)
		_senden(zug)
		var antwort := _nachricht()
		# Zustand sichern: "sichern" und "freigeben" beantwortet der Server hier und wartet weiter auf den Zug; "laden"
		# verwirft diesen Kampf (er läuft mit „verteidigen“ bis zur nächsten Schleifenrunde, dann bricht er ab).
		while true:
			var befehl := str(antwort.get("befehl", ""))
			if befehl == "sichern":
				_senden(_sichern(ctx, str(lage.handelnder.get("id", ""))))
			elif befehl == "freigeben":
				_freigeben(antwort)
			elif befehl == "laden":
				_wartend = antwort
				ctx.verwerfen = true
				k.skript_sieger = 0              # bricht die Schleife von `ausspielen_ab` in der nächsten Runde ab
				return {"art": "verteidigen"}
			else:
				break
			antwort = _nachricht()
		if antwort.is_empty() or str(antwort.get("befehl", "")) != "step":
			_getrennt = _getrennt or antwort.is_empty()
			return regel.call(lage)                   # Client weg oder aus dem Takt: die Regel spielt weiter
		zaehler["entscheidungen"] = int(zaehler["entscheidungen"]) + 1
		if antwort.has("wuerfel"): ctx.rng.seed = int(antwort.wuerfel)     # L-120: frische Stichprobe ab diesem Zug
		var w: Dictionary = Akt.nummer_zu_wahl(lage, int(antwort.get("aktion", -1)), m)
		if bool(w.get("ungueltig", false)): zaehler["ungueltig"] = int(zaehler["ungueltig"]) + 1
		if not wl_voll.is_empty() and durchgriff.has(str(wl_voll.get("art", ""))):
			zaehler["durchgriffe"] = int(zaehler["durchgriffe"]) + 1
			return wl_voll
		return w

	var erg: Dictionary
	if fortsetzen == null:
		erg = k.ausspielen(entscheider, ctx.rng, int(ctx.max_aktionen), ctx.held_entscheider)
	else:
		erg = k.ausspielen_ab(entscheider, ctx.rng, int(ctx.max_aktionen), ctx.held_entscheider, k.aktionen_bisher, fortsetzen)
	if bool(ctx.verwerfen): return
	var anfang: Dictionary = ctx.anfang
	var schluss := _restwerte(k.lebende().map(func(o): return k.ki_stapel(o)))
	var r_ende := {}
	for seite in lernseiten:
		var vor: Dictionary = letzter[seite]
		var r := ((float(vor[1 - seite]) - float(schluss[1 - seite])) - (float(vor[seite]) - float(schluss[seite]))) / norm
		var sieger := int(erg.sieger)
		if sieger == seite: r += float(ctx.sieg_gewicht)
		elif sieger == 1 - seite: r -= float(ctx.sieg_gewicht)
		summe[seite] = float(summe[seite]) + r
		r_ende[str(seite)] = snappedf(r, 0.00001)
	_senden({"art": "ende", "sieger": int(erg.sieger), "aktionen": int(erg.aktionen), "abgebrochen": bool(erg.abgebrochen),
		"r": r_ende, "summe": {"0": snappedf(summe[0], 0.00001), "1": snappedf(summe[1], 0.00001)},
		"wert": {"0": float(erg.wert[0]), "1": float(erg.wert[1])},
		"anfang": {"0": float(anfang[0]), "1": float(anfang[1])},      # L-040: Restwert zu Beginn, für den erhaltenen Anteil
		"ungueltig": int(zaehler.ungueltig), "entscheidungen": int(zaehler.entscheidungen),
		"durchgriffe": int(zaehler.durchgriffe)})


# ---------------------------------------------------------------- Zustand sichern
## Die veränderlichen Teile eines Kampfs tief kopieren (lernen/zustand_kopie.gd): Kampf samt Würfel, Restwerte, Summen und
## Zähler -- in *einer* Kopie, damit geteilte Teile geteilt bleiben. Restwert und Summe der Seite am Zug stehen auf dem
## Stand vor diesem Zug: Beim Laden fragt der Kampf denselben Stapel noch einmal und rechnet seine Belohnung neu.
func _kopieren(teile: Array) -> Dictionary:
	var kp := Kopie.new()
	kp.fest = [_kreaturen]
	var kopie: Array = kp.kopie(teile)
	return {"teile": kopie, "fremd": kp.fremd, "anzahl": kp.anzahl}


func _sichern(ctx: Dictionary, stapel_id: String) -> Dictionary:
	var k: Rules_Kampf = ctx.k
	if not k.nach_id.has(stapel_id) or Dictionary(ctx.vor_zug).is_empty():
		return {"art": "fehler", "grund": "sichern: kein Stapel %s am Zug" % stapel_id}
	var letzter: Dictionary = ctx.letzter.duplicate()
	var summe: Dictionary = ctx.summe.duplicate()
	var seite := int(ctx.vor_zug.seite)
	letzter[seite] = ctx.vor_zug.letzter
	summe[seite] = ctx.vor_zug.summe
	var c := _kopieren([k, ctx.rng, letzter, summe, ctx.zaehler])
	if not Array(c.fremd).is_empty():
		return {"art": "fehler", "grund": "sichern: nicht kopierbar: %s" % str(Array(c.fremd).slice(0, 5))}
	var s: Dictionary = ctx.duplicate()          # die festen Teile geteilt, die veränderlichen aus der Kopie
	s.k = c.teile[0]
	s.rng = c.teile[1]
	s.letzter = c.teile[2]
	s.summe = c.teile[3]
	s.zaehler = c.teile[4]
	s.vor_zug = {}
	s.verwerfen = false
	s["stapel"] = stapel_id
	var kennung := _naechste_kennung
	_naechste_kennung += 1
	_sicherungen[kennung] = s
	while _sicherungen.size() > SICHERUNGEN_MAX: _sicherungen.erase(_sicherungen.keys()[0])
	return {"art": "gesichert", "kennung": kennung, "teile": int(c.anzahl)}


## Eine Sicherung fortsetzen -- von einer frischen Kopie, die Sicherung bleibt für das nächste Laden. Kommt währenddessen
## wieder ein "laden", wird dieser Kampf verworfen und der nächste geladen.
func _laden(n: Dictionary) -> void:
	var auftrag := n
	while not auftrag.is_empty():
		_wartend = {}
		var kennung := int(auftrag.get("kennung", -1))
		if not _sicherungen.has(kennung):
			_senden({"art": "fehler", "grund": "laden: keine Sicherung %d" % kennung})
			return
		var s: Dictionary = _sicherungen[kennung]
		var c := _kopieren([s.k, s.rng, s.letzter, s.summe, s.zaehler])
		var ctx: Dictionary = s.duplicate()
		ctx.k = c.teile[0]
		ctx.rng = c.teile[1]
		ctx.letzter = c.teile[2]
		ctx.summe = c.teile[3]
		ctx.zaehler = c.teile[4]
		var k: Rules_Kampf = ctx.k
		_spielen(ctx, k.nach_id[str(s.stapel)])
		auftrag = _wartend
	_wartend = {}


func _freigeben(n: Dictionary) -> void:
	var kennung := int(n.get("kennung", -1))
	_sicherungen.erase(kennung)
	_senden({"art": "frei", "kennung": kennung})
