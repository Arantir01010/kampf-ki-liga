## Heldenwahl in der Spieler-Einrichtung (U-950): welche Helden eine Fraktion zur Wahl stellt und welcher
## Held aus einer Wahl wird. Reine Regeln über heroes.json, ohne Autoload -- damit der Regeltest sie kopflos hält.
##
## Das Original zeigt im Einrichtungsbildschirm (UI/MPWait/PlayersList/Item, Pfeile HeroChangeLeft/Right) neben dem
## Würfel die Helden der gewählten Fraktion; bei willkürlicher Fraktion ist auch der Held willkürlich und die Pfeile
## sind gesperrt [Daten: Hülle; Aufnahme 16_hotseat_held_gewaehlt.jpg]. Kampagnenhelden stehen nicht zur Wahl
## [Annahme: wie die Taverne, Rules_Town.tavern_candidates]. „Willkürlich“ setzt der Port auf den Starthelden der
## Fraktion (GameData.STARTHELDEN) statt zu würfeln [Annahme: Proben und Regeltests nennen Klaus beim Namen].
## Ohne class_name: neue Klassen bindet der Port per preload ein, weil der kopflose Läufer den Klassencache nicht
## auffrischt (Werkzeug-Eigenheit); Aufrufer: `const Rules_Heldenwahl := preload("res://rules/heldenwahl.gd")`.
extends RefCounted


## Helden, die für eine Fraktion zur Wahl stehen: ohne Kampagnenhelden, jeder Name einmal, Reihenfolge der Datei.
## Leer für "" (willkürliche Fraktion).
static func helden(hero_data: Array, fk: String) -> Array:
	var out: Array = []
	var gesehen := {}
	if fk == "": return out
	for h in hero_data:
		if not (h is Dictionary): continue
		if str(h.get("faction", "")) != fk or bool(h.get("campaign", false)): continue
		var n := str(h.get("name", ""))
		if n == "" or gesehen.has(n): continue
		gesehen[n] = true
		out.append(h)
	return out


## U-994: Alle wählbaren Helden aller Fraktionen (ohne Kampagnenhelden, jeder Name einmal), nach Fraktion in der
## Reihenfolge der Einrichtung (Zuflucht, Inferno, Nekropolis, Dungeon, Akademie, Sylvan, Bergfestung, Bastion) --
## damit die Heldenpfeile auch bei „willkürlicher“ Fraktion etwas zu schalten haben; die Wahl eines Helden legt dann
## seine Fraktion fest [Nutzerwunsch 24.09.2026; das Original sperrt die Pfeile bei Willkürlich].
const FRAKTIONEN_FOLGE := ["Haven", "Inferno", "Necromancy", "Dungeon", "Academy", "Preserve", "Dwarves", "Stronghold"]

static func alle(hero_data: Array) -> Array:
	var out: Array = []
	var gesehen := {}
	for fk in FRAKTIONEN_FOLGE:
		for h in helden(hero_data, fk):
			var n := str(h.get("name", ""))
			if gesehen.has(n): continue
			gesehen[n] = true
			out.append(h)
	return out


## Fraktion eines Helden ("" wenn unbekannt).
static func fraktion_von(hero_data: Array, name: String) -> String:
	for h in hero_data:
		if h is Dictionary and str(h.get("name", "")) == name: return str(h.get("faction", ""))
	return ""


## Name zum Index der Wahl: 0 = Würfel (""), 1..n = Held der Liste; außerhalb → "".
static func name_fuer(hero_data: Array, fk: String, index: int) -> String:
	var liste := helden(hero_data, fk)
	if index <= 0 or index > liste.size(): return ""
	return str(liste[index - 1].get("name", ""))


## Nächster Index beim Schalten mit den Pfeilen (Würfel und n Helden im Kreis); ohne Helden bleibt es beim Würfel.
static func schalten(hero_data: Array, fk: String, index: int, d: int) -> int:
	var n := helden(hero_data, fk).size() + 1
	if n <= 1: return 0
	return (index + d + n) % n


## Helden der Fraktion, die noch niemand hat (R-530): `gesperrt` sind die in der Partie vergebenen Namen
## (Starthelden und Helden aller Spieler, Angebote aller Tavernen).
static func frei(hero_data: Array, fk: String, gesperrt: Array) -> Array:
	var out: Array = []
	for h in helden(hero_data, fk):
		if not gesperrt.has(str(h.get("name", ""))): out.append(h)
	return out


## Der Startheld eines Spielers (R-530): der gewählte Name, wenn es ihn gibt, er zur Fraktion gehört, kein
## Kampagnenheld und nicht vergeben ist. Sonst der Würfel: mit `rng` ein zufälliger freier Held der Fraktion
## (das Original zieht willkürlich [Annahme: Spielerfahrung des Nutzers, 24.09.2026 -- immer derselbe Held ist
## falsch]); ohne `rng` die Vorgabe aus `vorgaben` (GameData.STARTHELDEN; Proben und Regeltests behalten Klaus),
## und ist die Vorgabe vergeben, der erste freie Held der Liste. Ein Held steht in einer Partie nur einmal.
static func startheld(hero_data: Array, faction: String, held: String, vorgaben: Dictionary,
		gesperrt: Array = [], rng: RandomNumberGenerator = null) -> String:
	if held != "" and not gesperrt.has(held):
		for h in hero_data:
			if h is Dictionary and str(h.get("name", "")) == held:
				if str(h.get("faction", "")) == faction and not bool(h.get("campaign", false)): return held
				break
	var kandidaten := frei(hero_data, faction, gesperrt)
	if rng != null and not kandidaten.is_empty():
		return str(kandidaten[rng.randi_range(0, kandidaten.size() - 1)].get("name", ""))
	var vorgabe := str(vorgaben.get(faction, vorgaben.get("Haven", "")))
	if gesperrt.has(vorgabe) and not kandidaten.is_empty():
		return str(kandidaten[0].get("name", ""))
	return vorgabe


## R-570: Die Fraktion, die die Karte einem Platz vorgibt: die seiner Startstadt, wenn das eine feste Stadt ist.
## Startstadt ist die erste Stadt des Spielers in der Reihenfolge der Kartendatei -- dieselbe, die Kingdom.setup wählt.
## Eine Zufallsstadt (`random_town`) folgt der Wahl, ohne eigene Stadt ist die Wahl frei: dann "". Eine unbekannte
## Stadtkennung gibt ebenfalls "" statt still Zuflucht (Rules_Town.faction_for_town_id fiele dorthin zurück).
## `objekte`: die Kartenobjekte (objects.json), Städte mit `kind` AdvMapTown.
static func feste_fraktion(objekte: Array, platz: int) -> String:
	var pid := "PLAYER_%d" % platz
	for o in objekte:
		if not (o is Dictionary) or str(o.get("kind", "")) != "AdvMapTown": continue
		if str(o.get("PlayerID", "")) != pid: continue
		if bool(o.get("random_town", false)): return ""
		var tid := str(o.get("faction", ""))
		return Rules_Town.faction_for_town_id(tid) if Rules_Town.TOWN_IDS.has(tid) else ""
	return ""


## R-570: Mit welcher Fraktion ein Platz startet -- mit der festen seiner Startstadt, sonst mit der gewählten. Startheld
## und Startarmee gehören immer zu ihr [Nutzervorgabe 25.09.2026: „Wenn ich mit einer Fraktion ein Spiel starte, darf
## ich nur einen Helden dieser Fraktion als Starthelden haben. Das ist zwingendes Gesetz.“].
static func startfraktion(gewaehlt: String, fest: String) -> String:
	return fest if fest != "" else gewaehlt
