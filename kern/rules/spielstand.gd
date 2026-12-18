## Spielstände (T-080): Format, Namen, Autospeicher und der Feldvergleich – ohne Szene und ohne Verzeichnisarbeit,
## kopflos prüfbar. Die Dateien schreibt, liest und listet `ui/speichern.gd`.
##
## Ein Spielstand ist, was ohnehin den Szenenwechsel überlebt (INV-8, Stolperstein 9.1): `Partie.sichern()` – Tag,
## Zugreihenfolge, die Spieler samt Nebel, Helden, Armeen und Frist ohne Stadt, die Königreiche mit ihren Städten – und
## der Kartenzustand aus `map_view._save_map_state()` – entfernte Objekte, der Zustand der Kartenobjekte (`_`-Schlüssel),
## Minen, das Feld des Helden. Dazu die Wahl aus dem Hauptmenü (Karte, Schwierigkeit, Spielerzahl). Kartenobjekte gehen
## nicht mit: Besitz steht als Ort [x, y, Etage] darin und wird beim Laden an die neu gelesene Karte gebunden.
##
## Format: `var_to_str` statt JSON. JSON machte aus jeder ganzen Zahl eine Kommazahl, aus ganzzahligen Schlüsseln Texte
## und aus Vector2i eine Zeichenkette; `var_to_str` gibt alles unverändert zurück. `version` im Kopf erlaubt späteren
## Aufgaben (S-050: mehrere Städte) ein erweitertes Format, ohne alte Stände zu verlieren.
extends RefCounted

## 2: Kingdom sichert alle Städte je Ort (S-050, `staedte`). Ein Stand der Version 1 lädt weiter und bringt nur die
## gewählte Stadt mit (`town`); die übrigen eigenen Städte beginnen dann neu.
const VERSION := 2
const ENDUNG := ".spielstand"
## Drei rotierende Autospeicher, „Autospeicher 1…3“ [Daten: Abgleich Nr. 23 und 85].
const AUTOSPEICHER := 3
const AUTO_NAME := "Autospeicher %d"


## Das Paket eines Spielstands. `meta` trägt, was die Liste zeigt (Name, Kartenname, Zeit, Tag, Spielart …).
static func paket(meta: Dictionary, gamedata: Dictionary, partie: Dictionary, karte) -> Dictionary:
	return {"version": VERSION, "meta": meta.duplicate(true), "gamedata": gamedata.duplicate(true),
		"partie": partie.duplicate(true), "karte": (karte as Dictionary).duplicate(true) if karte is Dictionary else {}}


static func als_text(p: Dictionary) -> String:
	return var_to_str(p)


## Text zurück zum Paket; {} bei unlesbarem Inhalt oder einer Version, die dieser Stand nicht kennt.
static func aus_text(t: String) -> Dictionary:
	if t.strip_edges() == "": return {}
	var v = str_to_var(t)
	if not (v is Dictionary): return {}
	var ver := int((v as Dictionary).get("version", 0))
	if ver < 1 or ver > VERSION: return {}
	for k in ["meta", "gamedata", "partie", "karte"]:
		if not ((v as Dictionary).get(k) is Dictionary): return {}
	return v


## Dateiname aus dem Anzeigenamen: Buchstaben (auch Umlaute), Ziffern, Leerzeichen, Minus und Unterstrich bleiben, jedes
## andere Zeichen wird „_“; leer: „Spielstand“.
static func dateiname(name: String) -> String:
	var aus := ""
	for ch in name.strip_edges():
		var zeichen := str(ch)
		var buchstabe := zeichen.to_upper() != zeichen.to_lower()
		var ziffer := zeichen >= "0" and zeichen <= "9"
		aus += zeichen if (buchstabe or ziffer or zeichen in [" ", "-", "_"]) else "_"
	return aus if aus != "" else "Spielstand"


static func autospeicher_name(platz: int) -> String:
	return AUTO_NAME % clampi(platz, 1, AUTOSPEICHER)


## Welcher Autospeicher als nächster geschrieben wird: ein fehlender, sonst der älteste – so rotieren die drei.
## `eintraege` wie `ui/speichern.gd` sie listet: [{name, zeit}].
static func autospeicher_platz(eintraege: Array) -> int:
	var aeltester := 1
	var aelteste_zeit := -1
	for platz in range(1, AUTOSPEICHER + 1):
		var name := autospeicher_name(platz)
		var zeit := -1
		for e in eintraege:
			if e is Dictionary and str(e.get("name", "")) == name: zeit = int(e.get("zeit", 0))
		if zeit < 0: return platz
		if aelteste_zeit < 0 or zeit < aelteste_zeit:
			aelteste_zeit = zeit
			aeltester = platz
	return aeltester


## Zeile unter dem Namen in der Liste: „18:31 8/9/2026“ – Stunde:Minute Tag/Monat/Jahr [Daten: Abgleich Nr. 23].
## `abweichung_min` ist die Zeitzone in Minuten (Time.get_time_zone_from_system().bias); die Tests geben 0.
static func zeit_text(unix: int, abweichung_min: int = 0) -> String:
	var d := Time.get_datetime_dict_from_unix_time(unix + abweichung_min * 60)
	return "%02d:%02d %d/%d/%d" % [int(d.hour), int(d.minute), int(d.day), int(d.month), int(d.year)]


## Namensvorschlag im Eingabefeld: „<Karte> - <n>“ mit der ersten freien Nummer ab 0 [Daten: Abgleich Nr. 23,
## „Umkämpfte Insel - 0“].
static func vorschlag(kartenname: String, namen: Array) -> String:
	var n := 0
	while namen.has("%s - %d" % [kartenname, n]): n += 1
	return "%s - %d" % [kartenname, n]


## Feld für Feld: die Pfade, an denen sich zwei Stände unterscheiden (höchstens `hoechstens`). Typen zählen mit – eine
## Kommazahl, wo eine ganze Zahl stand, ist eine Abweichung.
static func vergleichen(a, b, pfad: String = "", aus: Array = [], hoechstens: int = 40) -> Array:
	if aus.size() >= hoechstens: return aus
	if typeof(a) != typeof(b):
		aus.append("%s: Typ %s gegen %s" % [pfad, type_string(typeof(a)), type_string(typeof(b))])
		return aus
	if a is Dictionary:
		var schluessel := {}
		for k in a: schluessel[k] = true
		for k in b: schluessel[k] = true
		for k in schluessel:
			if OHNE_PRUEFSUMME.has(k): continue           # R-655: Anzeige, kein Spielzustand -- wie in pruefsumme
			var p := "%s/%s" % [pfad, str(k)]
			if not (a as Dictionary).has(k): aus.append(p + ": fehlt vorher")
			elif not (b as Dictionary).has(k): aus.append(p + ": fehlt nachher")
			else: vergleichen(a[k], b[k], p, aus, hoechstens)
			if aus.size() >= hoechstens: break
	elif a is Array:
		if (a as Array).size() != (b as Array).size():
			aus.append("%s: %d gegen %d Einträge" % [pfad, (a as Array).size(), (b as Array).size()])
		for i in range(mini((a as Array).size(), (b as Array).size())):
			vergleichen(a[i], b[i], "%s[%d]" % [pfad, i], aus, hoechstens)
			if aus.size() >= hoechstens: break
	elif a is float:
		if absf(float(a) - float(b)) > 0.000001: aus.append("%s: %s gegen %s" % [pfad, str(a), str(b)])
	elif a != b:
		aus.append("%s: %s gegen %s" % [pfad, str(a).left(40), str(b).left(40)])
	return aus


## Prüfsumme des Spielzustands (T-180, Netzwerkspiel): über `gamedata`, `partie` und `karte` -- ohne `meta` (Name,
## Uhrzeit) und ohne die Versionsnummer. Wörterbücher werden vorher nach Schlüsseln geordnet: `var_to_str` hält die
## Reihenfolge des Einfügens fest, und die kann nach Laden und Sichern eine andere sein, ohne dass sich ein Wert
## geändert hat. SHA-256 über den Text; eine Kommazahl, wo eine ganze Zahl stand, ergibt eine andere Summe (wie
## `vergleichen`). Beide Rechner eines Netzspiels rechnen dieselbe Summe über denselben Stand -- sonst bricht die
## Partie ab. Ohne die Schlüssel aus OHNE_PRUEFSUMME: Sie sind Anzeige, kein Spielzustand.
static func pruefsumme(p: Dictionary) -> String:
	var kern := {}
	for k in ["gamedata", "partie", "karte"]:
		kern[k] = _kanonisch(p.get(k, {}))
	return var_to_str(kern).sha256_text()


## R-655: Meldebänder, die ein Mensch noch nicht gesehen hat (Kingdom.ankuendigungen). Der Rechner, auf dem er sitzt,
## zeigt sie nach dem Laden sofort und leert die Liste -- der Stand, den er zurückmeldet, hätte sonst eine andere Summe.
## A-964: `gegnerbericht` (Partie) ebenso -- wer ihn gelesen und weggelegt hat, unterscheidet sich je Rechner.
const OHNE_PRUEFSUMME := ["ankuendigungen", "gegnerbericht"]


static func _kanonisch(v):
	if v is Dictionary:
		var schluessel: Array = (v as Dictionary).keys()
		schluessel.sort_custom(func(x, y): return str(x) < str(y))     # gemischte Schlüssel (int und String) vergleichbar
		var aus := {}
		for k in schluessel:
			if OHNE_PRUEFSUMME.has(k): continue
			aus[k] = _kanonisch(v[k])
		return aus
	if v is Array:
		var liste: Array = []
		for e in v: liste.append(_kanonisch(e))
		return liste
	return v
