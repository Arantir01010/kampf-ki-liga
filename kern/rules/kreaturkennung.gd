## Rules_Kreaturkennung – CREATURE_*-Kennung ↔ Kreaturenschlüssel, kopflos (T-240).
##
## Die Spieldaten nennen Kreaturen auf zwei Arten: als Kennung (`CREATURE_ORC_SLAYER`, in
## Kartenobjekten, Behausungen, der TransformTable der Nekromantie, den Duellvorgaben) und als
## Datei (`GameMechanics/Creature/Creatures/Orcs/Orc2.xdb`), deren Pfad der Port als Schlüssel
## benutzt (`"Orcs/Orc2"` in `creatures.json`). Die Brücke ist `RefTables.xdb → Creatures.xdb`
## **[Daten]**; `scripts/build_creature_ids.py` schreibt sie nach `data/creature_ids.json`.
##
## Warum nicht einfach über den Namen: bis T-240 tat der Port genau das (Präfix weg, Unterstriche
## weg, klein, Vergleich mit `_id`) — an vier Stellen, und alle vier verfehlten dieselben 19 der 179
## Kreaturen still. Die Bastion nummeriert ihre Dateien (`CREATURE_GOBLIN` ist `Orcs/Goblin1`), dazu
## `Inferno/Cerberius`, `Necropolis/Ghosts`, drei Zwergeneinheiten (00_stolpersteine.md 20.1).
##
## Eingebunden wird die Datei per `preload`, nicht über den Klassennamen: der ist in einem frischen
## Klon ohne Editor-Scan nicht sicher aufgelöst (tests/regel_test.gd, Kopf).
class_name Rules_Kreaturkennung
extends RefCounted

const DATEI := "res://data/creature_ids.json"

const JsonDatei := preload("res://rules/json_datei.gd")   # T-952: der eine Leser, schreibgeschützt
static var _ids: Dictionary = {}          # Kennung -> Schlüssel
static var _rueck: Dictionary = {}        # Schlüssel -> Kennung
static var _geladen := false


static func _laden() -> void:
	if _geladen: return
	_geladen = true
	_ids = Dictionary(JsonDatei.woerterbuch(DATEI, "scripts/build_creature_ids.py").get("ids", {}))
	for k in _ids: _rueck[str(_ids[k])] = str(k)


## Die ganze Tabelle (Kennung -> Schlüssel).
static func tabelle() -> Dictionary:
	_laden()
	return _ids


## "CREATURE_ORC_SLAYER" -> "Orcs/Orc2"; "" wenn die Kennung nicht in der Tabelle steht.
## `CREATURE_UNKNOWN` steht bewusst nicht darin (Platzhalter, keine Kreatur).
static func schluessel(kennung: String) -> String:
	_laden()
	return str(_ids.get(kennung, ""))


## "Orcs/Orc2" -> "CREATURE_ORC_SLAYER"; "" wenn der Schlüssel keine Kennung hat.
static func kennung(schluessel: String) -> String:
	_laden()
	return str(_rueck.get(schluessel, ""))
