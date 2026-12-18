## Rules_Armeestapel – ein Stapel einer Armee außerhalb des Kampfes als benannte, typisierte Struktur (D-030).
##
## Armeen sind im ganzen Port Listen von Dictionaries `{key: "Haven/Footman", count: int}` (Armee des Helden, Garnison,
## Wachen, Kartengarnison `_garnison`, Spielstand). Diese Klasse ist eine **Sicht** auf ein solches Dictionary, keine
## Kopie: `key` und `count` lesen und schreiben das Dictionary, das in der Armee steht. So läuft jeder Aufrufer, der die
## Armee als Dictionary-Liste weiterreicht (scripts/, ui/, Spielstand), unverändert weiter, und typisierter Code sieht
## einen Schreibfehler im Feldnamen beim Übersetzen statt im Spiel:
##
##     var st := Rules_Armeestapel.von(armee[0])
##     st.count -= 1            # ändert armee[0]["count"]
##     st.cuont -= 1            # Übersetzungsfehler, nicht erst ein stummes neues Feld
##
## Nicht zu verwechseln mit `Rules_Kampf.Stapel` (rules/kampf.gd), dem Stapel im Kampf mit Lebenspunkten und Zustand.
##
## Weitere Felder im Dictionary (`daten`) bleiben unberührt und beim Sichern erhalten.
##
## INV-2: RefCounted, keine Engine-Typen.
class_name Rules_Armeestapel
extends RefCounted

## Das Dictionary, auf das die Sicht zeigt -- dasselbe Objekt, das in der Armee steht.
var daten: Dictionary

## Kreaturkennung „Fraktion/Name“ (creatures.json).
var key: String:
	get: return str(daten.get("key", ""))
	set(wert): daten["key"] = wert

## Anzahl der Kreaturen im Stapel.
var count: int:
	get: return int(daten.get("count", 0))
	set(wert): daten["count"] = wert

## Woher der Stapel im Kampf kam ("garnison", "wachposten" ...; Rules_Kampf.szene_ergebnis, K-080), "" ohne.
var herkunft: String:
	get: return str(daten.get("herkunft", ""))
	set(wert): daten["herkunft"] = wert


func _init(d: Dictionary = {}) -> void:
	daten = d


## Sicht auf ein vorhandenes Stapel-Dictionary (keine Kopie).
static func von(d: Dictionary) -> Rules_Armeestapel:
	return Rules_Armeestapel.new(d)


## Ein neuer Stapel {key, count}.
static func neu(kennung: String, anzahl: int) -> Rules_Armeestapel:
	return Rules_Armeestapel.new({"key": kennung, "count": anzahl})


## Sichten auf alle Stapel einer Armee, in ihrer Reihenfolge. Was kein Dictionary ist (Lücken, null), fehlt.
static func reihe(armee: Array) -> Array[Rules_Armeestapel]:
	var aus: Array[Rules_Armeestapel] = []
	for st in armee:
		if st is Dictionary:
			aus.append(Rules_Armeestapel.new(st))
	return aus


## Die Anzahl mit Rückfall, genau wie `stapel.get("count", vorgabe)` (D-130: der aufgelöste Kartenmonsterstapel nimmt 1).
func anzahl_oder(vorgabe: int) -> int:
	return int(daten.get("count", vorgabe))


## Das Mini-Artefakt der Akademie am Stapel (K-998, Rules_Spezialgebaeude), {} ohne. Ein Leser; `miniartefakt_setzen()`
## legt an, `miniartefakt_abnehmen()` nimmt ab.
func miniartefakt() -> Dictionary:
	var d = daten.get("miniartefakt")
	return d if d is Dictionary else {}


func miniartefakt_setzen(artefakt: Dictionary) -> void:
	daten["miniartefakt"] = artefakt


func miniartefakt_abnehmen() -> void:
	daten.erase("miniartefakt")


## Ein leerer Stapel (keine Kreatur oder keine Anzahl) zählt nicht.
func leer() -> bool:
	return key == "" or count <= 0


## Für den Spielstand: eine tiefe Kopie des Dictionaries (T-080).
func sichern() -> Dictionary:
	return daten.duplicate(true)


## Aus dem Spielstand: eine Sicht auf eine tiefe Kopie -- der Spielstand selbst bleibt unberührt.
static func laden(d: Dictionary) -> Rules_Armeestapel:
	return Rules_Armeestapel.new(d.duplicate(true))
