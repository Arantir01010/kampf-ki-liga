## Der eine Leser für JSON-Dateien (T-952): je Sitzung einmal von der Platte, eine Fassung für alle, schreibgeschützt.
##
## Bis T-952 las jedes Skript selbst (124 Stellen im Spielcode), mit drei verschiedenen Antworten auf eine fehlende Datei:
## leer und still, leer mit Warnung, `null`. Hier gibt es eine: leeres Wörterbuch und **eine** Warnung je Datei.
##
##   const JsonDatei := preload("res://rules/json_datei.gd")
##   static func daten() -> Dictionary:
##       if _daten.is_empty(): _daten = JsonDatei.woerterbuch(PFAD)
##       return _daten
##
## **Schreibschutz.** Der Inhalt ist bis in die Tiefe schreibgeschützt. Wer ihn ändern will, nimmt `duplicate(true)`; ein
## Schreiben auf die geteilte Fassung meldet Godot als Fehler, statt still alle anderen Leser zu treffen (Stolperstein 65:
## Fähigkeitslisten der Kreaturen waren so für die ganze Sitzung verändert).
##
## **Nicht für** Spielstände, Profile und alles, was sich während der Sitzung ändert (der Speicher liest nicht neu), und
## nicht für Kartenobjekte (`objects.json` der Karte): Die Kartenszene schreibt in ihre Einträge.
##
## Darf aus Arbeitsfäden gerufen werden. Ohne class_name (Stolperstein 6.4), ohne Engine-Typen der Szene (INV-2).
extends RefCounted

static var _speicher := {}                  # Pfad -> Inhalt
static var _gemeldet := {}                  # Pfad -> true: schon gewarnt
static var _sperre := Mutex.new()


## Inhalt der Datei, `null`, wenn sie fehlt oder kein JSON ist. Fehlschläge merkt sich der Speicher nicht: Eine Datei, die
## erst später entsteht (Zufallskarte), wird beim nächsten Ruf gefunden.
static func lesen(pfad: String) -> Variant:
	_sperre.lock()
	var da := _speicher.has(pfad)
	var doc: Variant = _speicher.get(pfad)
	_sperre.unlock()
	if da: return doc
	if not FileAccess.file_exists(pfad): return null
	doc = JSON.parse_string(FileAccess.get_file_as_string(pfad))
	if doc == null: return null
	schreibschutz(doc)
	_sperre.lock()
	if _speicher.has(pfad): doc = _speicher[pfad]   # ein anderer Faden war schneller: alle bekommen dieselbe Fassung
	else: _speicher[pfad] = doc
	_sperre.unlock()
	return doc


## Wie `lesen`, aber immer ein Wörterbuch: leer, wenn die Datei fehlt oder etwas anderes enthält -- dann mit einer Warnung
## je Datei und Sitzung. `hinweis` sagt, woher die Datei kommt (etwa „scripts/build_creature_ids.py“).
static func woerterbuch(pfad: String, hinweis: String = "") -> Dictionary:
	var doc: Variant = lesen(pfad)
	if doc is Dictionary: return doc
	_sperre.lock()
	var neu := not _gemeldet.has(pfad)
	_gemeldet[pfad] = true
	_sperre.unlock()
	if neu: push_warning("Fehlt oder ist kein JSON-Wörterbuch: %s%s" % [pfad, " (%s)" % hinweis if hinweis != "" else ""])
	return {}


static func schreibschutz(x: Variant) -> void:
	if x is Dictionary:
		for v: Variant in (x as Dictionary).values(): schreibschutz(v)
		(x as Dictionary).make_read_only()
	elif x is Array:
		for v: Variant in (x as Array): schreibschutz(v)
		(x as Array).make_read_only()


## Vergisst eine Datei (oder alles), damit der nächste Ruf neu liest -- für Werkzeuge und Tests.
static func vergessen(pfad: String = "") -> void:
	_sperre.lock()
	if pfad == "":
		_speicher.clear()
		_gemeldet.clear()
	else:
		_speicher.erase(pfad)
		_gemeldet.erase(pfad)
	_sperre.unlock()
