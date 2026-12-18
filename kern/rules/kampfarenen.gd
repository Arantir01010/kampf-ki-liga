## Kampfarenen des Originals (K-660, K-770): Arenatabelle, Daten je Arena, Rasterursprung und Wahl je Gelände.
## Reine Daten und Regeln, kopflos prüfbar (tests/regeln/test_kampfarenen.gd); combat.gd reicht weiter.
extends RefCounted

## K-770: Die Arenen des Originals stehen in data/kampfarenen.json (scripts/h5_kampfarenen.py tabelle) [Daten:
## GameMechanics/CombatArenaTypes/CombatArenaTypes.xdb und die Szenen Scenes/CombatArenas/*.xdb, die es nennt]: je Arena
## MountPoint, Hindernisgruppe und Etage (InitialFloor der Arenakarte), je Gelände die Listen. `arena_daten` liest sie;
## ARENAS trägt nur, was die Tabelle nicht weiß: "ursprung" = Rasterursprung von Hand, nur wo die Regel nicht gilt.
## "obstacles" ist der Name der Hindernisgruppe der Daten (ArenaObstaclesGroup-Datei), unter dem
## `scripts/h5_kampfarenen.py hindernisse` sie in obstacles/obstacles.json schreibt.
## Grass_small_01 (40er-Karte, MountPoint 15/15) steht nicht in CombatArenaTypes.xdb -- das Original kämpft auf Gras in
## Grass_Small_03, Grass_Big_01/02 [Daten]. Nur hier ist der MountPoint die Ecke des Rasters: eben (Spanne 0,5), nach
## der Regel läge es am Hang (3,2) [Annahme, K-660].

## Alte Gruppennamen in obstacles/obstacles.json (vor K-770) -- Rückfall, wenn die Datei die Gruppe der Daten nicht führt.
const HINDERNIS_GRUPPE_ALT := {"GrassObstacles": "grass", "DirtObstacles": "dirt", "SubterraObstacles": "subterra"}
## Handeinträge -- was die Tabelle nicht weiß (combat.gd ARENAS zeigt hierher). K-830: im Regelkern, weil auch der
## Schnellkampf die Hindernisgruppe der Grasarena braucht.
const HAND := {"grass_small_01": {"mount": Vector2i(15, 15), "ursprung": Vector2i(15, 15), "obstacles": "grass"}}
const HINDERNISSE := "res://obstacles/obstacles.json"
const JsonDatei := preload("res://rules/json_datei.gd")   # T-952: der eine Leser, schreibgeschützt
static var _hindernisse: Dictionary = {}
const KAMPFARENEN := "res://data/kampfarenen.json"
static var _kampfarenen: Dictionary = {}

## Die Arenatabelle (K-770), einmal geladen; {} ohne Datei.
static func kampfarenen() -> Dictionary:
	if _kampfarenen.is_empty(): _kampfarenen = JsonDatei.woerterbuch(KAMPFARENEN)
	return _kampfarenen

## Daten einer Arena: {mount, etage, obstacles[, ursprung]} aus der Tabelle, Handeinträge (`hand`, combat.gd ARENAS)
## darüber.
static func arena_daten(id: String, hand: Dictionary = {}) -> Dictionary:
	var out := {}
	var t: Dictionary = (kampfarenen().get("arenen", {}) as Dictionary).get(id, {})
	if not t.is_empty():
		var m: Array = t.get("mount", [15, 15])
		var gruppe := str(t.get("gruppe", ""))
		out = {"mount": Vector2i(int(m[0]), int(m[1])), "etage": int(t.get("etage", 0)) if t.get("etage") != null else 0,
			"obstacles": gruppe}
	out.merge(hand.get(id, {}), true)
	return out

## Gibt es für die Arena ein Paket unter arenas/ (Gelände einer Etage)?
static func arena_paket(id: String) -> bool:
	return FileAccess.file_exists("res://arenas/%s/terrain_0.json" % id) or FileAccess.file_exists("res://arenas/%s/terrain_1.json" % id)

## K-660: Das 12×10-Raster beginnt in x beim MountPoint und reicht in y von MountPoint.y − 11 bis MountPoint.y − 2.
## Belegt an den Arenen der Tabelle: Über 61 Arenenkarten (Gras, Erde, Sand, Lava, Schnee, Untergrund, Ork, Strand,
## Fluss; ohne die beiden alten 40er-Grasarenen) übereinandergelegt, ist relativ zum MountPoint genau der Block x −2…12,
## y −11…−2 in mindestens 95 % der Arenen eben (±0,3) und ohne Kartenobjekt; die Reihen y −12 und −1 nur noch in 85–90 %.
## Unter den Versätzen hat (0, −11) die meisten ebenen, freien Raster (46 von 61, (−1, −11) 44, (0, −10) 29)
## [Annahme aus Daten: Auswertung der Höhenfelder und Objekte, K-660 Umsetzung. In der Exe ist nur der Leser gefunden,
## FUN_00a731f0 legt MountPoint bei +0x7c der AdventureFlybyScene ab; die Verwendung ist nicht verfolgt].
const MOUNT_VERSATZ := Vector2i(0, -11)

## Rasterursprung einer Arena: von Hand ("ursprung") oder MountPoint + MOUNT_VERSATZ (K-660).
static func raster_ursprung(arena: Dictionary) -> Vector2i:
	if arena.has("ursprung"): return arena["ursprung"]
	return arena.get("mount", Vector2i(15, 15)) + MOUNT_VERSATZ

## Arena nach Bodentyp der Kampfposition (TT_* aus hero.terrain_type) und Ebene wählen (K-770): Eintrag des Geländes in
## der Arenatabelle, Liste „average“/„newArenas“ -- der Normalkampf (12×10) ist Größenklasse 4, die FUN_00cff310 auf
## average lenkt; Wasserlage nicht gelesen, also newArenas [Exe: FUN_00cff310, CCombat::vslot17; Annahme Wasser].
## K-810: Die Klasse setzt jeder Kampflader über CCombat::vslot13 aus FUN_00cfec90: 4, wenn die Spielvariable
## combat_force_average_arena gesetzt ist, sonst 2 oder 1 nach den Armeen (FUN_00cfef30) [Exe]; profiles/autoexec_a2.cfg
## des Spiels setzt sie auf 1 [Daten]. Die Klassen 1/2 (small/large, 7×7, 12×14) zeigt Tribes of the East also nie;
## Klasse 3 (14×14) nur der Hinterhaltslader in einem Sonderfall, das Duell fest 4.
## Das Original zieht zufällig aus der Liste; der Port nur unter Arenen mit Paket. Ohne Kandidaten der Rückfall
## von vorher (Untergrund-Ebene → Subterra, Erde → Erde, sonst Gras). `wurf` (0..1) ersetzt den Zufall für Proben.
static func fuer_gelaende(terrain_type: String, floor_id: int = 0, wurf: float = -1.0, rueckfall: String = "grass_small_01") -> String:
	var tt := "TT_SUBTERRANEAN" if floor_id == 1 else terrain_type
	var t := kampfarenen()
	var eintrag := str(int((t.get("eintrag_je_gelaende", {}) as Dictionary).get(tt, 1)))   # JSON-Zahlen sind float: "1.0" != "1"
	var liste: Array = (((t.get("listen", {}) as Dictionary).get(eintrag, {}) as Dictionary).get("average", {}) as Dictionary).get("newArenas", [])
	var mit_paket := liste.filter(func(a): return arena_paket(str(a)))
	if not mit_paket.is_empty():
		var i := int((wurf if wurf >= 0.0 else randf()) * mit_paket.size())
		return str(mit_paket[clampi(i, 0, mit_paket.size() - 1)])
	if tt == "TT_SUBTERRANEAN": return "subterra_small_01"
	if tt == "TT_DIRT": return "dirt_small_01"
	return rueckfall


## Die Vorlagen einer Hindernisgruppe aus obstacles.json: unter dem Datennamen, sonst unter dem alten Namen.
static func hindernis_gruppe(alle: Dictionary, gruppe: String) -> Array:
	if alle.has(gruppe): return alle[gruppe]
	return alle.get(HINDERNIS_GRUPPE_ALT.get(gruppe, ""), [])

## K-830: Die Hindernisvorlagen einer Arena -- ihre Gruppe (`arena_daten` mit HAND) aus obstacles.json, nur Vorlagen
## mit blockierten Feldern. Die Szene (combat.gd `_place_obstacles`) und der Schnellkampf würfeln aus dieser Liste;
## [] ohne Gruppe oder Datei (obstacles/ ist abgeleitet und unversioniert, INV-9).
static func hindernis_vorlagen_der_arena(id: String) -> Array:
	var gruppe := str(arena_daten(id, HAND).get("obstacles", ""))
	if gruppe == "": return []
	if _hindernisse.is_empty(): _hindernisse = JsonDatei.woerterbuch(HINDERNISSE)
	return hindernis_gruppe(_hindernisse, gruppe).filter(func(d): return not (d.get("blocked", []) as Array).is_empty())

## K-830: Saat der Hindernisse eines Kampfs gegen ein Kartenmonster, aus seinem Ort und der Arena -- die Szene und der
## Schnellkampf des Spielers stellen damit dasselbe Feld, auch nach „Wiederholen“ [Annahme: das Original würfelt je
## Kampf neu; die Formel ist die der Szene seit K-120].
static func hindernis_saat(x: int, y: int, arena: String) -> int:
	return x * 947 + y * 31 + arena.hash() % 1000
