## Rules_Puzzle – Obelisken, Puzzlekarte und Grabstelle der Träne von Asha (A-150), reine Logik ohne Nodes.
##
## Nachbau von NWorld::CPuzzleMap aus der Spiel-Exe [Exe; Befunde in der Umsetzung von A-150, Register R101;
## Reihenfolge, Teilzahl und Grabkosten bestätigt am Original (A-290, 25.09.2026)]:
##   Spielstart (CWorld::vslot67, 0x00a54170): unter allen Gral-Artefakten der Karte wird eines gewählt
##     (rand % Anzahl), die übrigen verschwinden; Schritte bis zur vollen Karte = min(Obelisken, 36).
##   Obelisk (CPuzzleMap::vslot3, 0x00ca6840): Zähler des Spielers +1, solange er unter der Schrittzahl liegt.
##   Aufgedeckte Teile (vslot0, 0x00ca6760): n = 0, T = Schrittzahl; je Besuch n += (36 − n) / T, dann T −= 1.
##   Fund (vslot4, 0x00ca6880): Träne noch da, gleiche Etage, Tschebyschow-Abstand ≤ Radius.
##   Richtung (vslot5, 0x00ca6960): Träne noch da, gleiche Etage, |dx| < 6 und |dy| < 6.
##   Graben (CWorld::vslot68/69, 0x00a548c0): Loch → „bereits gegraben“, belegtes Feld → „offenes Gelände“,
##     zu wenig Bewegung → „morgen wieder“; sonst Bewegung abziehen, Loch anlegen, Puzzlekarte fragen.
##
## Ein Zustand je Partie (INV-6): Rules_Runde.gral hält dieses Objekt. Wo die Teile liegen und wie sie aussehen,
## weiß die Oberfläche (ui/puzzlekarte.gd, data/puzzlekarte.json) – hier zählt nur, wie viele aufgedeckt sind.
## Reihenfolge: Teil i (0-basiert, Reihenfolge von PuzzleDesc.pieces) ist aufgedeckt, wenn i < aufgedeckt()
## [Exe: FUN_007513a0, Puzzleansicht; unbestätigt]. Das Teil über der Grabstelle ist in allen acht Stilen
## eines der letzten drei [Daten: PuzzleDesc, deckendes Teil bei (512, 384) = Mitte von GraalWindow].
class_name Rules_Puzzle
extends RefCounted

const TEILE := 36                        ## Teile der Puzzlekarte [Daten: PuzzleDesc.pieces, alle acht Stile]
const GUNST := "HERO_SKILL_GRAIL_VISION" ## „Ashas Gunst“, Fertigkeitsnummer 80 [Daten: types.xml, HERO_SKILL-Aufzählung]
const GUNST_RADIUS := 2                  ## Grabradius mit „Ashas Gunst“, sonst 0 [Exe: CWorld::vslot69, Held·0x174(0x50) > 0 → 2]
const HINWEIS_WEITE := 6                 ## Richtungshinweis nur bei |dx| < 6 und |dy| < 6 [Exe: CPuzzleMap::vslot5]
const TRAENE := "GRAAL"                  ## Artefakt „Träne von Asha“ [Daten: artifacts.json]

## Meldungen des Originals [Daten: texts.pak Text/Game/Artifacts/Graal/Comments/, Schlüssel GRAAL_* aus RPGRoot.xdb].
const MELDUNG := {
	"loch": "Hier wurde bereits gegraben.",
	"gelaende": "Versucht es in offenem Gelände.",
	"bewegung": "Versucht es morgen wieder.",
	"nichts": "Hier ist nichts.",
	"fund": "[Text]",
}
## Richtung 1..8 wie CPuzzleMap::vslot5: 1 NW, 2 N, 3 NO, 4 W, 5 O, 6 SW, 7 S, 8 SO
## [Daten: texts.pak …/Comments/Hints/]. „Versuchts“ in West.txt ist der Wortlaut des Originals.
const HINWEIS := ["", "Versucht es weiter nordwestlich.", "Versucht es weiter nördlich.",
	"Versucht es weiter nordöstlich.", "Versuchts es weiter westlich.", "Versucht es weiter östlich.",
	"Versucht es weiter südwestlich.", "Versucht es weiter südlich.", "Versucht es weiter südöstlich."]
## Obelisk [Daten: texts.pak Text/Game/Buildings/Obelisk/Name.txt, desc.txt; BuildingsCommon/AlreadyVisited.txt].
const OBELISK_DE := "Obelisk"
const OBELISK_TEXT := "Enthält einen Teil der Puzzle-Karte."
const SCHON_BESUCHT := "Bereits besucht"

var gral := Vector3i(-1, -1, -1)         ## Grabstelle (x, y, Etage); x < 0 = keine Träne auf der Karte
var gefunden := false                    ## ausgegraben – CPuzzleMap::vslot2 löscht danach das Gral-Objekt
var schritte := 0                        ## Besuche bis zur vollen Karte = min(Obelisken, 36)
var besucht: Dictionary = {}             ## Spieler-ID -> [Obelisk-Schlüssel]; je Spieler einmal je Obelisk
var loecher: Array = []                  ## gegrabene Stellen [[x, y, Etage], …] (GRAAL_HAS_HOLE)


## Kartenstart (Aufruf aus der Partie): Grabstelle unter den Kandidaten wählen, Schrittzahl festlegen.
## `kandidaten`: [[x, y, Etage], …] aus map-info.json „gral_kandidaten“; `obelisken`: map-info.json „obelisken“.
## A-580 (paket_version 6): [x, y, Etage, Radius, Felder] -- das Spiel verschiebt die Träne beim Start zufällig im
## Umkreis RandomShiftRadius des Kandidaten [Daten: map.xdb; Messung am Original, A-550: Kleeblatt (53, 46) und (48, 43)
## statt (49, 45)]. Die zulässigen Felder rechnet scripts/gral_felder.py beim Import vor (Quadrat, ausgrabbar:
## [Fan-Messung: 15 Starts am Original, A-650]); ältere Pakete behalten das Feld des Kandidaten.
func anlegen(kandidaten: Array, obelisken: int, rng: RandomNumberGenerator) -> void:
	schritte = clampi(obelisken, 0, TEILE)
	gral = Vector3i(-1, -1, -1)
	gefunden = false
	besucht.clear()
	loecher.clear()
	if kandidaten.is_empty(): return
	var k: Array = kandidaten[rng.randi() % kandidaten.size()]
	gral = Vector3i(int(k[0]), int(k[1]), int(k[2]) if k.size() > 2 else 0)
	if k.size() > 4 and k[4] is Array and not (k[4] as Array).is_empty():
		var f: Array = k[4][rng.randi() % (k[4] as Array).size()]
		gral = Vector3i(int(f[0]), int(f[1]), gral.z)

func hat_traene() -> bool: return gral.x >= 0 and not gefunden


# ---------------------------------------------------------------- Obelisken und Teile
## Aufgedeckte Teile nach `besuche` Obelisken bei `schritte_` Schritten [Exe: CPuzzleMap::vslot0 0x00ca6760].
## Ganzzahlig: 6 Obelisken → je 6 Teile; 7 Obelisken → 5, 5, 5, 5, 5, 5, der letzte deckt den Rest (6) auf.
static func teile_nach(besuche_: int, schritte_: int) -> int:
	var t := clampi(schritte_, 0, TEILE)
	var n := 0
	for i in range(clampi(besuche_, 0, t)):
		n += (TEILE - n) / (t - i)
	return n

func besuche(spieler_id: String) -> int: return Array(besucht.get(spieler_id, [])).size()
func aufgedeckt(spieler_id: String) -> int: return teile_nach(besuche(spieler_id), schritte)
func hat_besucht(spieler_id: String, obelisk: String) -> bool: return Array(besucht.get(spieler_id, [])).has(obelisk)

## Obelisk besuchen; liefert die neu aufgedeckten Teile (0: schon besucht oder Karte schon voll).
## Einmal je Spieler [Daten + offiziell: 40_wirtschaft_stadt_ki.md, Obelisk].
func obelisk_besuchen(spieler_id: String, obelisk: String) -> int:
	if spieler_id == "" or hat_besucht(spieler_id, obelisk): return 0
	var vorher := aufgedeckt(spieler_id)
	var liste: Array = besucht.get(spieler_id, [])
	liste.append(obelisk)
	besucht[spieler_id] = liste
	return aufgedeckt(spieler_id) - vorher

## Besuch aus Rules_Objects.visit (Kartengebäude „Obelisk“), Ergebnis in dessen Format. `fenster` öffnet die
## Puzzlekarte wie COpenPuzzleMapCmd [Exe: 0x00b31a90 – zählt den Besuch und öffnet die Karte]; `teile_neu`
## sagt der Karte, welche Teile sie ausblenden soll. `p` = Rules_Runde.gral, null bei einem Paket ohne Puzzle.
static func besuch(p, spieler_id: String, obelisk: String) -> Dictionary:
	if p == null: return {"msg": "%s: %s" % [OBELISK_DE, OBELISK_TEXT], "done": true}
	if p.hat_besucht(spieler_id, obelisk): return {"msg": "%s: %s" % [OBELISK_DE, SCHON_BESUCHT], "done": true}
	var neu: int = p.obelisk_besuchen(spieler_id, obelisk)
	return {"msg": "%s: %s" % [OBELISK_DE, OBELISK_TEXT], "done": true, "fenster": "PuzzleMap", "teile_neu": neu}


# ---------------------------------------------------------------- Graben
## Findet ein Held an `pos` mit `radius` die Träne? [Exe: CPuzzleMap::vslot4 0x00ca6880]
func fund(pos: Vector3i, radius: int) -> bool:
	if not hat_traene() or pos.z != gral.z: return false
	return maxi(absi(pos.x - gral.x), absi(pos.y - gral.y)) <= radius

## Richtungshinweis 1..8, 0 = keiner [Exe: CPuzzleMap::vslot5 0x00ca6960]. +x ist Osten, +y Norden
## (Nival-Koordinaten). Die Grenzen 10/26 (≈ 21°) trennen die Haupt- von den Nebenrichtungen.
func richtung(pos: Vector3i) -> int:
	if not hat_traene() or pos.z != gral.z: return 0
	var dx := gral.x - pos.x
	var dy := gral.y - pos.y
	var ax := absi(dx)
	var ay := absi(dy)
	if ax >= HINWEIS_WEITE or ay >= HINWEIS_WEITE: return 0
	if ax * 26 <= ay * 10: return 2 if dy > 0 else 7
	if dx > 0: return 5 if ay * 26 <= ax * 10 else (3 if dy > 0 else 8)
	return 4 if ay * 26 <= ax * 10 else (1 if dy > 0 else 6)

func hat_loch(pos: Vector3i) -> bool: return loecher.has([pos.x, pos.y, pos.z])

## Mit `hero` an `pos` graben (Heldenhandlung). `frei`: offenes Gelände – kein Objekt auf dem Feld, kein
## Wasser; das weiß nur die Karte. `mp`: Bewegungspunkte jetzt, `mp_tag`: volle Tagesbewegung des Helden.
## Kosten = die volle Tagesbewegung; graben geht nur mit voller Tagesbewegung [Messung am Original, A-290: Kleeblatt,
## Sylvaner-Held mit 2500 Punkten gräbt, danach 0; nach einem Schritt (2400) ist die Graben-Taste des Rads grau und G tut
## nichts, die Punkte bleiben. Exe: Kosten = Held·0xf8(Held·0x104())]. Die Absagen kosten nichts. Die Meldung „Versucht
## es morgen wieder“ zeigte das Original dabei nicht (Oberfläche: Folgeaufgabe); der Kern liefert sie weiter als Grund.
## Ergebnis: {ok: es wurde gegraben, msg, mp: Bewegungspunkte danach, gefunden}.
func graben(hero: Dictionary, pos: Vector3i, frei: bool, mp: int, mp_tag: int) -> Dictionary:
	if hat_loch(pos): return {"ok": false, "msg": MELDUNG.loch, "mp": mp, "gefunden": false}
	if not frei: return {"ok": false, "msg": MELDUNG.gelaende, "mp": mp, "gefunden": false}
	if mp < mp_tag: return {"ok": false, "msg": MELDUNG.bewegung, "mp": mp, "gefunden": false}
	loecher.append([pos.x, pos.y, pos.z])
	var rest := mp - mp_tag
	var radius := GUNST_RADIUS if Rules_Skills.has_perk(hero, GUNST) else 0
	if fund(pos, radius):
		gefunden = true
		Rules_Artifacts.pick_up(hero, TRAENE)
		return {"ok": true, "msg": MELDUNG.fund, "mp": rest, "gefunden": true}
	var r := richtung(pos)
	return {"ok": true, "msg": HINWEIS[r] if r > 0 else MELDUNG.nichts, "mp": rest, "gefunden": false}


# ---------------------------------------------------------------- Sichern
func sichern() -> Dictionary:
	return {"gral": [gral.x, gral.y, gral.z], "gefunden": gefunden, "schritte": schritte,
		"besucht": besucht.duplicate(true), "loecher": loecher.duplicate(true)}

## Gegenstück zu sichern(); verträgt die Gleitkommazahlen einer JSON-Runde.
func laden(d: Dictionary) -> void:
	var g: Array = d.get("gral", [])
	gral = Vector3i(int(g[0]), int(g[1]), int(g[2])) if g.size() >= 3 else Vector3i(-1, -1, -1)
	gefunden = bool(d.get("gefunden", false))
	schritte = clampi(int(d.get("schritte", 0)), 0, TEILE)
	besucht.clear()
	var b: Dictionary = d.get("besucht", {})
	for sid in b:
		var liste: Array = []
		for o in b[sid]: liste.append(str(o))
		besucht[str(sid)] = liste
	loecher.clear()
	for l in d.get("loecher", []):
		loecher.append([int(l[0]), int(l[1]), int(l[2])])
