## Rules_KampfProtokoll – das Kampfprotokoll (K-150): jede Entscheidung eines Kampfes als reine Daten, so dass
## derselbe Kampf ohne Eingabe noch einmal abläuft. Das Original hat dafür die Fenster `CombatReplay`
## (Abspielleiste mit Pause, Vor und Zurück) und `LoadCombatReplay` (Liste gesicherter Kämpfe)
## [Daten: docs/ui/screens_json/CombatReplay.json, LoadCombatReplay.json].
##
## **Was drinsteht.** Die Zufallssaat, der Aufbau (Armeen, Helden, Woche, Feld – alles, woraus sich der Kampf
## neu stellen lässt) und je Entscheidung ein Eintrag `{nr, akteur, wahl, rng}`: wer dran war, was gewählt
## wurde (dieselbe Form, die `Rules_KI_Kampf.wahl` und `held_wahl` liefern: art, ziel, feld, zauber, ruf …) und
## der Zustand des Zufallsgenerators **vor** der Entscheidung. Die einzelnen Würfe stehen nicht einzeln darin:
## Saat und Entscheidungen legen sie fest, und der Generatorzustand je Eintrag zeigt bei der Wiedergabe den
## ersten Eintrag, an dem ein Lauf vom Protokoll abweicht (`abweichungen`). Eine eigene Generatorklasse, die
## jeden Wurf mitschreibt, scheidet aus: `RandomNumberGenerator` ist eine Engine-Klasse, ihre Methoden lassen
## sich in GDScript nicht überschreiben.
##
## **Was nicht drinsteht** (KOL-001, INV-10): nichts aus der Szene – keine Knoten, keine Callables, keine
## Stapelobjekte. `_rein` wirft alles weg, was kein Wert ist; ein Ziel steht als Kennung, ein Feld als Vector2i.
##
## **Format:** `var_to_str` wie die Spielstände (`rules/spielstand.gd`): JSON machte aus der 64-Bit-Saat und dem
## Generatorzustand Kommazahlen und verlöre Stellen, aus Vector2i Text und aus den Seiten 0/1 Textschlüssel.
## Die Dateiarbeit (Ordner, Liste, Löschen) liegt wie dort in der Oberfläche (`ui/kampf_wiederholung.gd`).
class_name Rules_KampfProtokoll
extends RefCounted

const Spielstand := preload("res://rules/spielstand.gd")   # Feldvergleich -- nicht ein zweites Mal schreiben

const VERSION := 1
const ENDUNG := ".kampf"
## Felder einer Wahl, die zur **Bewertung** des Entscheiders gehören, nicht zur Entscheidung: `Rules_KI_Kampf` legt
## seinen Punktwert dazu (auch −INF). Eine Wiedergabe braucht ihn nicht, und eine Kommazahl übersteht den Textweg
## nicht auf das letzte Bit -- das Protokoll soll aber Feld für Feld gleich zurückkommen.
## I-949: `suche` nennt Mittel und Zahl der Rechnungen der Vorausrechnung.
const NUR_BEWERTUNG := ["wert", "suche"]

var saat: int = 0
var aufbau: Dictionary = {}          ## reine Daten, aus denen sich der Kampf neu stellen lässt
var eintraege: Array = []            ## [{nr, akteur, wahl, rng}]
var ergebnis: Dictionary = {}        ## Rules_Kampf.ergebnis() des aufgezeichneten Laufs
var meta: Dictionary = {}            ## was die Liste zeigt: Name, Zeit, Gegner …
var abweichungen: Array = []         ## Wiedergabe: [{nr, grund}] – leer heißt treu
var _zeiger := 0


# ============================================================ Aufzeichnen
## Ein neues Protokoll beginnen. `p_aufbau` wird tief kopiert und bereinigt – der Kampf verändert die
## Heldendaten (Mana), das Protokoll muss den Stand **vor** dem Kampf halten.
func beginnen(p_saat: int, p_aufbau: Dictionary) -> void:
	saat = p_saat
	aufbau = _rein(p_aufbau)
	eintraege.clear()
	ergebnis = {}
	abweichungen.clear()
	_zeiger = 0


## Eine Entscheidung festhalten. `akteur` ist die Stapelkennung oder `held:<seite>`, im Darsteller auch
## `taktik:<seite>`; `rng_zustand` der Zustand des Kampfgenerators vor der Entscheidung.
func aufzeichnen(akteur: String, wahl: Dictionary, rng_zustand: int) -> void:
	var w: Dictionary = _rein(wahl)
	for k in NUR_BEWERTUNG: w.erase(k)
	eintraege.append({"nr": eintraege.size(), "akteur": akteur, "wahl": w, "rng": rng_zustand})


func abschliessen(p_ergebnis: Dictionary) -> void:
	ergebnis = _rein(p_ergebnis)


# ============================================================ Wiedergeben
func zurueckspulen() -> void:
	_zeiger = 0
	abweichungen.clear()


func am_ende() -> bool:
	return _zeiger >= eintraege.size()


func stelle() -> int:
	return _zeiger


## Der nächste Akteur, ohne den Zeiger zu bewegen ("" am Ende) – der Darsteller fragt damit, ob als Nächstes
## eine Taktik-Aufstellung kommt.
func naechster_akteur() -> String:
	return "" if am_ende() else str(eintraege[_zeiger].akteur)


## Die aufgezeichnete Entscheidung für diesen Akteur. Passt der Akteur oder der Generatorzustand nicht, läuft
## der Kampf nicht mehr so wie aufgezeichnet: das steht dann in `abweichungen`, die Entscheidung wird trotzdem
## geliefert (ein falscher Akteur bekommt {} und verteidigt). Am Ende des Protokolls: {}.
func naechste(akteur: String, rng_zustand: int) -> Dictionary:
	if am_ende():
		abweichungen.append({"nr": _zeiger, "grund": "Protokoll zu Ende, %s ist noch am Zug" % akteur})
		return {}
	var e: Dictionary = eintraege[_zeiger]
	_zeiger += 1
	if str(e.akteur) != akteur:
		abweichungen.append({"nr": int(e.nr), "grund": "am Zug ist %s, aufgezeichnet war %s" % [akteur, str(e.akteur)]})
		return {}
	if int(e.rng) != rng_zustand:
		abweichungen.append({"nr": int(e.nr), "grund": "Zufallsgenerator steht anders als bei der Aufzeichnung (%s)" % akteur})
	return (e.wahl as Dictionary).duplicate(true)


## Lief die Wiedergabe genau wie die Aufzeichnung? Erst nach dem Lauf sinnvoll.
func treu() -> bool:
	return abweichungen.is_empty() and am_ende()


# ============================================================ Paket und Text
func paket() -> Dictionary:
	return {"version": VERSION, "saat": saat, "aufbau": aufbau.duplicate(true), "eintraege": eintraege.duplicate(true),
		"ergebnis": ergebnis.duplicate(true), "meta": meta.duplicate(true)}


## Paket zurück zum Protokoll; null bei unlesbarem Inhalt oder einer Version, die dieser Stand nicht kennt.
static func aus_paket(p) -> Rules_KampfProtokoll:
	if not (p is Dictionary): return null
	var d: Dictionary = p
	var ver := int(d.get("version", 0))
	if ver < 1 or ver > VERSION: return null
	if not (d.get("aufbau") is Dictionary) or not (d.get("eintraege") is Array): return null
	for e in d.eintraege:
		if not (e is Dictionary) or not (e.get("wahl") is Dictionary) or not e.has("akteur"): return null
	var aus := Rules_KampfProtokoll.new()
	aus.saat = int(d.get("saat", 0))
	aus.aufbau = _rein(d.aufbau)
	aus.eintraege = _rein(d.eintraege)
	aus.ergebnis = _rein(d.get("ergebnis", {})) if d.get("ergebnis") is Dictionary else {}
	aus.meta = _rein(d.get("meta", {})) if d.get("meta") is Dictionary else {}
	return aus


func als_text() -> String:
	return var_to_str(paket())


## Text zurück zum Protokoll; null bei leerem oder fremdem Inhalt. `_rein` hinter `str_to_var` wirft weg, was
## eine Datei an Objekten einschleusen könnte.
static func aus_text(t: String) -> Rules_KampfProtokoll:
	if t.strip_edges() == "": return null
	return aus_paket(str_to_var(t))


# ============================================================ Zustände vergleichen
## Zwei Schnappschüsse aus `Rules_Kampf.zustand()` Feld für Feld vergleichen -- mit dem Vergleich der Spielstände
## (`Rules_Spielstand.vergleichen`: Typen zählen mit, Kommazahlen auf 10⁻⁶). Liefert die Unterschiede als Texte
## („/stapel/0_1/anzahl: 5 gegen 4“), höchstens 40; leer heißt gleich.
static func vergleich(a, b) -> Array:
	return Spielstand.vergleichen(a, b, "", [], 40)


# ============================================================ Bereinigen
## Tiefe Kopie, in der nur Werte bleiben: Wahrheitswert, Zahl, Text, Vector2i/Vector2, Feld, Wörterbuch.
## Objekte (Stapel, Knoten), Callables und alles Übrige fallen heraus – ein Protokoll trägt keinen Szenenzustand
## (KOL-001) und nichts, was sich nicht sichern ließe.
static func _rein(v):
	match typeof(v):
		TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING, TYPE_VECTOR2I, TYPE_VECTOR2:
			return v
		TYPE_STRING_NAME:
			return str(v)
		TYPE_DICTIONARY:
			var d := {}
			for k in (v as Dictionary).keys():
				var kt := typeof(k)
				if kt != TYPE_STRING and kt != TYPE_INT and kt != TYPE_STRING_NAME and kt != TYPE_VECTOR2I: continue
				var w = (v as Dictionary)[k]
				if _ist_wert(w): d[str(k) if kt == TYPE_STRING_NAME else k] = _rein(w)
			return d
		TYPE_ARRAY, TYPE_PACKED_STRING_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY, TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY:
			var a: Array = []
			for w in v:
				if _ist_wert(w): a.append(_rein(w))
			return a
	return null


static func _ist_wert(v) -> bool:
	return typeof(v) in [TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING, TYPE_STRING_NAME, TYPE_VECTOR2I,
		TYPE_VECTOR2, TYPE_DICTIONARY, TYPE_ARRAY, TYPE_PACKED_STRING_ARRAY, TYPE_PACKED_INT32_ARRAY,
		TYPE_PACKED_INT64_ARRAY, TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY]
