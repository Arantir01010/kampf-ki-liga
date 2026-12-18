## Rules_Bewegung – Schrittkosten der Heldenbewegung auf der Abenteuerkarte (reine Logik, A-010).
##
## Ein Schritt kostet orthogonal 100, diagonal 141 Bewegungspunkte mal Geländefaktor des Zielfelds, abgeschnitten
## statt gerundet (00_kompendium §1.2: Straße diagonal 105, Sand 211, Erde 176). Der Bodentyp eines Feldes ist der
## `<Type>` seiner AdvMapTile-Schicht [Daten] – Straßen sind im Original gewöhnliche Bodenschichten (StoneRoad,
## DirtRoad, SandRoad …), kein eigenes Raster; build_map.py schreibt je Feld die oberste deckende Schicht nach
## `tile_types` (Kopf dort). HeroController.step_cost ruft nur noch `schritt()`.
class_name Rules_Bewegung
extends RefCounted

const SCHRITT := 100
const SCHRITT_DIAGONAL := 141

## Geländefaktor je Bodentyp [Fan-Messung: Fan-Handbuch 3.0 S. 299–300; bestätigt Mod: MMH5.5 – MoveCostRoad 75,
## MoveCostStandard 100, Malus Erde/Lava/Taiga/Untergrund +25, Sand/Schnee +50] (00_kompendium §1.2).
## Die Schlüssel sind alle Bodentypen, die eine AdvMapTile-Datei des Originals nennt [Daten: data/ und a2p1-data/
## MapObjects/_(AdvMapTile)]. Straßen sind TT_COBBLESTONE_ROAD, TT_DIRT_ROAD und TT_GRAVEL_ROAD (SandRoad); dass
## die Sandstraße wie die beiden anderen 0,75 kostet, ist [Annahme] – das Kompendium kennt nur „Straße“.
## TT_DWARVENMINES = „Zwergen-Untergrund 100“ (Kompendium). Wasser sperrt ohnehin (HeroController._is_water), sein
## Faktor 1,0 gilt nur an Furten. TT_ROAD nennt keine Datei des Originals; es bleibt als Rückfall stehen.
const GELAENDE_FAKTOR := {
	"TT_GRASS": 1.0, "TT_DWARVENMINES": 1.0, "TT_SMALL_WATER": 1.0, "TT_BIG_WATER": 1.0,
	"TT_DIRT": 1.25, "TT_LAVA": 1.25, "TT_TAIGA": 1.25, "TT_SUBTERRANEAN": 1.25,
	"TT_SAND": 1.5, "TT_SNOW": 1.5,
	"TT_COBBLESTONE_ROAD": 0.75, "TT_DIRT_ROAD": 0.75, "TT_GRAVEL_ROAD": 0.75, "TT_ROAD": 0.75}
const STRASSEN := ["TT_COBBLESTONE_ROAD", "TT_DIRT_ROAD", "TT_GRAVEL_ROAD", "TT_ROAD"]


## Geländefaktor eines Bodentyps; ein unbekannter zählt wie Gras [Annahme].
static func faktor(typ: String) -> float:
	return float(GELAENDE_FAKTOR.get(typ, 1.0))


static func ist_strasse(typ: String) -> bool:
	return STRASSEN.has(typ)


## Kosten eines Schritts auf ein Feld dieses Typs. `eff` ist GameData.hero_effective() des Helden (pathfinding,
## terrain_no_penalty, terrain_penalty_pct – Rules_Modifiers.terrain_factor). Abgeschnitten, nicht gerundet.
static func schritt(typ: String, diagonal: bool, eff: Dictionary = {}) -> int:
	var f := Rules_Modifiers.terrain_factor(faktor(typ), bool(eff.get("pathfinding", false)),
		bool(eff.get("terrain_no_penalty", false)), int(eff.get("terrain_penalty_pct", 0)))
	return int((SCHRITT_DIAGONAL if diagonal else SCHRITT) * f)


## U-320: An welchem Tag erreicht der Held ein Ziel, das `kosten` Bewegungspunkte entfernt ist? 1 = heute (die
## verbleibenden `mp` reichen), danach je `tages_mp` ein Tag mehr – die Ziffer im Kartenzeiger des Originals
## (`MoveN2` … `MoveN6` = „5+“ [Daten: hwcursors/]). Übrige Punkte verfallen am Tagesende [Annahme: wie beim Laufen].
## −1 ohne Weg.
static func tage_bis(kosten: int, mp: int, tages_mp: int) -> int:
	if kosten < 0: return -1
	if kosten <= mp: return 1
	if tages_mp <= 0: return -1
	return 1 + int(ceil(float(kosten - mp) / float(tages_mp)))

