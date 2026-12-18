## Belagerung: Mauern, Tor, Türme, Graben und das Katapult.
##
## Alle Zahlen hier sind an den Originaldateien nachgeprüft, nicht geschätzt:
##   Struktur-TP   data/GameMechanics/RefTables/ArenaBuildingsStats.xdb
##   Grabenschaden data/GameMechanics/RefTables/TownTypesInfo.xdb (MoatMaxDamage)
## Was dort NICHT steht — Turm- und Katapultschaden, Trefferchancen — stammt aus
## docs/mechanik/10_kampf.md §9/§10 und ist unten je Stelle als [Fan-Messung]
## oder [Annahme] gekennzeichnet, wie im ganzen rules/-Ordner üblich.
##
## Hängt an keiner Szene: kopflos prüfbar (tests/run_tests.gd).
class_name Rules_Belagerung
extends RefCounted

## Trefferpunkte je Struktur, Index = Festungsstufe (0 keine, 1 Fort, 2 Zitadelle, 3 Burg).
## Gebildet aus BaseHealth + HealthFortBonuses[Stufe] der Originaltabelle.
const STRUKTUR_TP := {
	"WALL":        [200, 200, 200, 300],
	"GATE":        [200, 200, 300, 400],
	"BIG_TOWER":   [400, 400, 400, 500],
	"LEFT_TOWER":  [400, 400, 400, 400],
	"RIGHT_TOWER": [400, 400, 400, 400],
	"MAGIC_WALL":  [500, 500, 500, 500],   ## Klingenmauer (Zauber), nicht Teil der Stadt
}

## Vier Mauerabschnitte, wie im Original.
const MAUER_SEGMENTE := 4

## Ab welcher Festungsstufe eine Struktur überhaupt existiert.
## Fort baut Mauern und Tor, Zitadelle stellt den Hauptturm dazu, Burg die zwei
## Seitentürme. [Daten: TownBuildingSharedStats / 40_wirtschaft §1]
const AB_STUFE := {"WALL": 1, "GATE": 1, "BIG_TOWER": 2, "LEFT_TOWER": 3, "RIGHT_TOWER": 3}

## MoatMaxDamage je Stadttyp [Daten: TownTypesInfo.xdb].
const GRABEN_MAX := {
	"TOWN_HEAVEN": 204, "TOWN_INFERNO": 204, "TOWN_STRONGHOLD": 204,
	"TOWN_ACADEMY": 340,
	"TOWN_PRESERVE": 170, "TOWN_DUNGEON": 170, "TOWN_NECROMANCY": 170,
	"TOWN_FORTRESS": 170, "TOWN_SPECIAL": 170, "TOWN_NO_TYPE": 170, "TOWN_RANDOM_TYPE": 170,
}

## Gesamtzahl der Gebäudestufen je Fraktion — der Nenner der Graben- und
## Turmformel. [Fan-Handbuch, s. 10_kampf §10.2]
const STUFEN_GESAMT := {
	"TOWN_HEAVEN": 36, "TOWN_ACADEMY": 36, "TOWN_INFERNO": 36, "TOWN_NECROMANCY": 36,
	"TOWN_DUNGEON": 37, "TOWN_PRESERVE": 38, "TOWN_FORTRESS": 39, "TOWN_STRONGHOLD": 34,
}
const STUFEN_GESAMT_STANDARD := 36

## Turmschaden-Grundwerte. Stehen nicht in der XML. [Fan-Messung: 10_kampf §10.2]
const TURM_GROSS := 70
const TURM_SEITE := 50

## Katapultschaden je Stufe der Kriegsmaschinen-Fertigkeit (0 = ohne).
## [Daten: WarMachines.xdb, s. 10_kampf §9]
## K-938: Wert eines stehenden Turms in der Lagebewertung der Kampf-KI, in Einheiten des Schadensterms (Anzahl · mittlerer
## Schaden) -- Grundwert (Hauptturm 70, Seite 50), mit SPELL_TOWN_TOWERS trunc(·1,25), dann trunc_f32(F·Wert) mit F = P-Slot 0x74, + v/2 bei Kennung 0x49/0x4b; 50 nur, wenn P (CCombat::vslot33(0)->Slot 0x14) leer ist [Exe: 0x00dc8340; Rechenweg bestätigt: Emulation (r164_katapult_ki, 1479 Fälle, R-993); F = Stufenfaktor und Bedeutung von P unbestätigt]. Mit
## Held rechnet das Original einen eigenen Wert (FUN_00c76600, nicht gelesen) [Annahme: auch 50].
const KATAPULT_KI_TURMWERT := 50.0

const KATAPULT_SCHADEN := [[150, 200], [200, 300], [250, 400], [300, 500], [300, 500]]

## K-946: Treffgenauigkeit des Katapults auf das **gezielte** Bauwerk in Prozent -- (Kriegsgerät + 2) · 10, also 20 ohne
## die Fertigkeit und 30/40/50 mit Grund/Fortgeschritten/Experte [Exe: Kampf::f_00bd04d0 0x00bd04d0, R162; bestätigt: Emulation (r162_katapult, 5700 Fälle, R-998);
## Daten: skills.json „30/40/50 %ige Trefferwahrscheinlichkeit“]. Unabhängig von der Fähigkeit *Katapult*, die nur das
## Zielen und den zweiten Schuss gibt (R41/R42). Ein Fehlwurf trifft ein anderes Bauwerk (`Zustand.katapult_ziele`).
const KATAPULT_GENAUIGKEIT_GRUND := 20
const KATAPULT_GENAUIGKEIT_JE_STUFE := 10
## Belagerungsmeister (Spezialisierung 8, HERO_SPEC_WAR_MACHINES): + 2 · ⌊(L + 2) / 3⌋ [Exe: Kampf::f_00bd04d0 0x00bd04d0, R162;
## bestätigt: Emulation (r162_katapult, Form 2·⌊(x+2)/3⌋ für x = 0..40, R-998); Annahme: L = Heldenstufe (Kampfheld Platz 0x23c)].
## Der Spieltext sagt „+2 % pro Heldenstufe“ [Daten].
const KATAPULT_BELAGERUNGSMEISTER_JE_DREI_STUFEN := 2
## Reihenfolge der Katapultziele ohne den Hauptturm, der zuletzt dazukommt (wie in Kampf::f_00bcfd60). Die Reihenfolge des
## Originals (Bauwerksliste des Kampfes) ist nicht gelesen [Annahme]; sie bestimmt nur, welche Zufallszahl welches Ziel trifft.
const KATAPULT_REIHENFOLGE := ["WALL_0", "WALL_1", "WALL_2", "WALL_3", "GATE", "LEFT_TOWER", "RIGHT_TOWER"]

## Schüsse gegen Ziele hinter einer intakten Mauer richten halben Schaden an.
## [Fan-Handbuch, s. 10_kampf §10.3]
const FERNKAMPF_UEBER_MAUER := 0.5

## Fähigkeiten, mit denen eine Kreatur intakte Mauern überwindet.
const UEBERWINDET_MAUER := ["ABILITY_FLYER", "ABILITY_TELEPORTER"]


# ------------------------------------------------------------ Das Kampffeld
## Maße des Belagerungsfelds: 14 × 14 statt der 12 × 10 des freien Feldes.
##
## Die strittige Zahl (Fan-Handbuch 3.0 S. 308: 14 × 14; ältere AoH-Kampfseite: 14 × 16) ist
## seit K-060/K-130 an den **Spieldaten** entschieden: `data/belagerung.json` hält die
## `blockedTiles` der einzigen Original-Belagerung im Bestand (Bastion). Ihre Bauten belegen
## die Reihen **1 bis 14** und die Spalten 8 bis 11 (Türme dahinter bei 12 und 15). Vierzehn
## Reihen tragen die Mauerlinie also genau; die freien Ränder 0 und 15 der Rohdaten sind die
## Randfelder der Arena, nicht begehbare Kampffelder. Damit bleibt es bei **14 × 14**
## **[Daten: ArenaBuilding.xdb der Bastion]**, und die ältere Angabe 14 × 16 zählt die beiden
## Randreihen mit.
const SPALTEN := 14
const REIHEN := 14

## Spalte der Mauerlinie und des Grabens davor (0 = Angreiferseite).
##
## **[Daten]**: In der Bastion-Arena liegen Mauer und Tor auf den Spalten 9 und 10, der Graben
## unmittelbar davor auf 8 (stellenweise 9). Der Port führt die Mauer einspaltig auf 9 und den
## Graben auf 8 — dieselbe Lage, ohne den Versatz der Originalmauer, der nur das Modell betrifft.
const MAUER_SPALTE := 9
const GRABEN_SPALTE := 8

## Welche Reihen der Mauerspalte zu welchem Abschnitt gehören.
##
## Zusammen decken sie die Spalte **lückenlos** ab, und das ist keine Kosmetik:
## Bliebe auch nur eine Reihe frei, liefe eine Bodeneinheit schlicht daneben
## vorbei, und die ganze Belagerung wäre wirkungslos.
## **[Daten]**: Die Bastion-Arena teilt ihre Mauerlinie in vier Abschnitte zu zwei Reihen und ein
## **vier Reihen breites Tor** in der Mitte (Rohreihen 2–3, 4–5, Tor 6–9, 10–11, 12–13); die
## Randreihen 1 und 14 decken dort die Ecktürme. Der Port hat 14 begehbare Reihen und legt die
## beiden Randreihen auf die äußeren Mauerabschnitte, damit die Spalte lückenlos bleibt.
const ABSCHNITT_REIHEN := {
	"WALL_0": [0, 1, 2],
	"WALL_1": [3, 4],
	"GATE":   [5, 6, 7, 8],
	"WALL_2": [9, 10],
	"WALL_3": [11, 12, 13],
}

## Standplätze der Türme im Stadtinneren. **[Daten]**: In der Bastion-Arena stehen die Ecktürme
## eine Spalte hinter der Mauer an deren Enden (Rohfelder 11–12/1 und 11–12/14), der große Turm
## weiter hinten auf Höhe des Tores (15/7–8). Auf das Raster des Ports umgerechnet:
const TURM_FELD := {
	"LEFT_TOWER":  Vector2i(10, 0),
	"RIGHT_TOWER": Vector2i(10, 13),
	"BIG_TOWER":   Vector2i(12, 6),
}

# ------------------------------------------------------------ Wachposten und Taverne
## Der Wachposten der Stadt (`Fortress_GuardPostStats`, 40_wirtschaft §2.3): Beim Verteidigen
## steht ein zusätzlicher Stapel Verteidiger im Feld, `5 × Stadtstufe × Monatsnummer` Kreaturen
## **[Daten: CreaturesPerTownLevelPerMonth]**, auf (12,8) mit Mauer und (8,6) ohne
## **[Daten: CellToPlaceWithFort/NoFort]**. Die Rohfelder zählen wie die Bauwerke ab Reihe 1;
## der Port zieht deshalb eine Reihe ab.
const WACHPOSTEN_DATEN := "res://data/belagerung.json"

const JsonDatei := preload("res://rules/json_datei.gd")   # T-952: der eine Leser, schreibgeschützt
static var _daten: Dictionary = {}


## Die Belagerungsdaten (`scripts/h5_belagerung.py`). Fehlt die Datei, gelten die Vorgaben unten.
static func daten() -> Dictionary:
	if _daten.is_empty():
		_daten = JsonDatei.woerterbuch(WACHPOSTEN_DATEN)
		if _daten.is_empty(): _daten = {"_fehlt": true}
	return _daten


## Der Wachposten einer verteidigenden Stadt: {kreatur, anzahl, feld} oder {} .
## `stadtstufe` ist die Stufe des Stadthauses (1 = Dorfplatz … 4 = Kapitol), `monat` die laufende
## Monatsnummer des Spiels. Ohne Stadthaus oder im ersten Monat einer Stufe-0-Stadt: nichts.
##
## Die Stapelgröße wächst mit dem Monat **[Daten: 5 je Stadtstufe und Monat]**; ob das Original
## den Stapel je Monat neu setzt oder aufaddiert, ist nicht belegt — der Port rechnet ihn aus
## Stufe und Monatsnummer **[Annahme: akkumulierend]**.
static func wachposten(stadtstufe: int, monat: int, mit_mauer: bool) -> Dictionary:
	var w = daten().get("wachposten", {})
	if not (w is Dictionary) or (w as Dictionary).is_empty(): return {}
	if stadtstufe <= 0 or monat <= 0: return {}
	var je := int((w as Dictionary).get("je_stadtstufe_und_monat", 5))
	var anzahl := je * stadtstufe * monat
	if anzahl <= 0: return {}
	var roh: Array = (w as Dictionary).get("feld_mit_mauer" if mit_mauer else "feld_ohne_mauer", [12, 8])
	var feld := Vector2i(int(roh[0]), maxi(0, int(roh[1]) - 1))
	return {"kreatur": str((w as Dictionary).get("kreatur", "CREATURE_DEFENDER")),
		"anzahl": anzahl, "feld": feld}


## Die Taverne der verteidigenden Stadt gibt ihren Truppen +1 Moral (40_wirtschaft §2.3,
## `rules/ki_wert.gd` führt sie mit demselben Vermerk) **[Fan-Handbuch 3.0 S. 248]**.
const TAVERNE_MORAL := 1


static func taverne_moral(hat_taverne: bool) -> int:
	return TAVERNE_MORAL if hat_taverne else 0


## Die Felder, die eine Struktur belegt.
static func felder(name: String) -> Array:
	if TURM_FELD.has(name):
		return [TURM_FELD[name]]
	if not ABSCHNITT_REIHEN.has(name):
		return []
	var aus: Array = []
	for r in ABSCHNITT_REIHEN[name]:
		aus.append(Vector2i(MAUER_SPALTE, int(r)))
	return aus


## Welcher Mauerabschnitt liegt in dieser Reihe? "" wenn keiner (dann stimmt
## etwas mit ABSCHNITT_REIHEN nicht — die Spalte muss lückenlos sein).
static func abschnitt_in_reihe(reihe: int) -> String:
	for name in ABSCHNITT_REIHEN:
		if ABSCHNITT_REIHEN[name].has(reihe):
			return name
	return ""


## Der Graben: die Spalte vor der Mauer, ohne die Reihen vor dem Tor — dort
## führt die Zugbrücke hinüber. **[Annahme]**
static func graben_felder() -> Array:
	var aus: Array = []
	for r in range(REIHEN):
		if ABSCHNITT_REIHEN["GATE"].has(r):
			continue
		aus.append(Vector2i(GRABEN_SPALTE, r))
	return aus


## Liegen die beiden Felder auf verschiedenen Seiten der Mauerlinie?
static func mauerlinie_dazwischen(von: Vector2i, nach: Vector2i) -> bool:
	return (von.x < MAUER_SPALTE) != (nach.x < MAUER_SPALTE)


# ------------------------------------------------------------ Aufbau
## Welche Strukturen eine Stadt dieser Festungsstufe hat, mit ihren vollen TP.
## Rückgabe: {"WALL_0".."WALL_3", "GATE", "BIG_TOWER", ...} -> TP.
## Bei Stufe 0 (kein Fort) ist die Rückgabe leer — dann gibt es keine Belagerung,
## sondern einen gewöhnlichen Kampf auf freiem Feld.
static func strukturen(festungsstufe: int) -> Dictionary:
	var st := clampi(festungsstufe, 0, 3)
	var aus := {}
	if st <= 0:
		return aus
	for i in MAUER_SEGMENTE:
		aus["WALL_%d" % i] = int(STRUKTUR_TP["WALL"][st])
	for name in ["GATE", "BIG_TOWER", "LEFT_TOWER", "RIGHT_TOWER"]:
		if st >= int(AB_STUFE[name]):
			aus[name] = int(STRUKTUR_TP[name][st])
	return aus


## Hat die Stadt bei dieser Festungsstufe überhaupt Mauern?
static func ist_belagerung(festungsstufe: int) -> bool:
	return festungsstufe >= 1


# ------------------------------------------------------------ Graben und Türme
## Grabenschaden: trunc(MoatMaxDamage · gebaute Stufen / Stufen der Fraktion).
## Ignoriert Verteidigung, Fertigkeiten und Glück und trifft am Ende des Zuges
## eine Einheit, die im Graben stehen geblieben ist. [Fan-Messung: fightlogic]
static func graben_schaden(stadttyp: String, gebaute_stufen: int) -> int:
	var max_dmg := int(GRABEN_MAX.get(stadttyp, 170))
	var nenner := int(STUFEN_GESAMT.get(stadttyp, STUFEN_GESAMT_STANDARD))
	if nenner <= 0:
		return 0
	return int(float(max_dmg) * float(maxi(0, gebaute_stufen)) / float(nenner))


## Turmschaden nach derselben Bauart wie der Graben, nur mit anderem Grundwert. Der Kampf nimmt `Zustand.turm_schaden_von`,
## das seit R-993 erst Grundwert · turm_mult abschneidet und den Stufenfaktor als float32 multipliziert (0x00dc8340);
## ohne turm_mult liefern beide dasselbe (bei den Nennern 34–39 ist Grundwert · Stufe / Nenner nur bei exakt
## darstellbaren Brüchen ganzzahlig, sonst mindestens 1/39 von der nächsten Ganzzahl entfernt).
static func turm_schaden(gross: bool, stadttyp: String, gebaute_stufen: int) -> int:
	var basis := TURM_GROSS if gross else TURM_SEITE
	var nenner := int(STUFEN_GESAMT.get(stadttyp, STUFEN_GESAMT_STANDARD))
	if nenner <= 0:
		return 0
	return int(float(basis) * float(maxi(0, gebaute_stufen)) / float(nenner))


# ------------------------------------------------------------ Katapult
## Schaden eines Katapultschusses. `stufe` ist die Kriegsmaschinen-Fertigkeit
## (0 = keine, 1..3 = Basic/Advanced/Expert). Die Werte je Meisterschaft (KATAPULT_SCHADEN) sind durch die Emulation
## (r162_katapult) nicht bestätigt: Die Probe setzt sie selbst ein. Das Original würfelt zwischen den abgeschnittenen
## Gleitkommagrenzen des Katapults (Platz 0x1ec/0x1f0) und multipliziert den Wurf mit einem Schadensfaktor (Platz 0x1d0,
## danach abgeschnitten) [Exe: Kampf::f_00bd04d0 0x00bd04d0, beobachtet in r162_katapult]. Sein Wert im Spiel ist
## unbekannt; der Port rechnet ohne Faktor, also mit 1.
static func katapult_schaden(stufe: int, rng: RandomNumberGenerator) -> int:
	var i := clampi(stufe, 0, KATAPULT_SCHADEN.size() - 1)
	var s: Array = KATAPULT_SCHADEN[i]
	return rng.randi_range(int(s[0]), int(s[1]))


## K-946: Genauigkeit in Prozent für Kriegsgerät-Stufe `stufe` (0 = keine) und die Stufe eines Belagerungsmeisters
## (0 = keiner), siehe KATAPULT_GENAUIGKEIT_*. Das Original klemmt die Stufe nicht (A = (Stufe + 2) · 10 auch über 4 hinaus,
## beobachtet in r162_katapult); der Port klemmt auf 0..4 -- ohne Belang im Spiel.
static func katapult_genauigkeit(stufe: int, belagerungsmeister_stufe: int = 0) -> int:
	var a := KATAPULT_GENAUIGKEIT_GRUND + KATAPULT_GENAUIGKEIT_JE_STUFE * clampi(stufe, 0, 4)
	if belagerungsmeister_stufe > 0:
		a += KATAPULT_BELAGERUNGSMEISTER_JE_DREI_STUFEN * ((belagerungsmeister_stufe + 2) / 3)
	return a


## Trifft der Schuss das gezielte Bauwerk? Ein Wurf 1..100 gegen die Genauigkeit, bei jedem Schuss -- auch ohne die
## Fähigkeit *Katapult*, dann zielt die Kampf-KI
## [Exe: Kampf::f_00bd04d0 0x00bd04d0: Zufall(1, 100) <= A, R162; bestätigt: Emulation (r162_katapult, 5700 Fälle, R-998)].
static func katapult_trifft(genauigkeit: int, rng: RandomNumberGenerator) -> bool:
	return rng.randi_range(1, 100) <= genauigkeit


# ------------------------------------------------------------ Bewegung, Schuss
## Kommt diese Kreatur über eine intakte Mauer?
static func ueberwindet_mauer(kreatur: Dictionary) -> bool:
	for a in UEBERWINDET_MAUER:
		if bool(kreatur.get(a, false)):
			return true
	# Manche Datensätze führen die Flugfähigkeit als eigenes Feld statt als Marke.
	return bool(kreatur.get("Flying", false))


## Faktor auf den Fernkampfschaden, wenn zwischen Schütze und Ziel eine intakte
## Mauer steht.
static func fernkampf_faktor(ueber_intakte_mauer: bool) -> float:
	return FERNKAMPF_UEBER_MAUER if ueber_intakte_mauer else 1.0


# ============================================================== Laufender Zustand
## Die Strukturen einer Belagerung während des Kampfes.
##
## Eigene kleine Klasse statt eines losen Dictionaries, damit die Regeln
## „Hauptturm erst nach beiden Seitentürmen" und „zerstörtes Segment ist
## passierbar" an einer Stelle stehen und nicht über die Kampfszene verstreut.
class Zustand extends RefCounted:
	const F := preload("res://rules/f32.gd")   ## float32 wie im Original (turm_schaden_von, R-993)
	var tp: Dictionary = {}          ## Strukturname -> verbleibende TP
	var voll: Dictionary = {}        ## Strukturname -> TP bei Kampfbeginn
	var stadttyp := "TOWN_HEAVEN"
	var gebaute_stufen := 0
	var festungsstufe := 0
	## Stadtspezialisierung (S-090): „Starke Mauern" +50 TP auf Mauer und Tor, „Schwere
	## Türme" ×1,25 Turmschaden [Fan-Handbuch 3.0 S. 248–265].
	var turm_mult := 1.0

	func _init(fest: int = 0, typ: String = "TOWN_HEAVEN", stufen: int = 0,
			mauer_bonus_tp: int = 0, turm_faktor: float = 1.0) -> void:
		festungsstufe = fest
		stadttyp = typ
		gebaute_stufen = stufen
		turm_mult = turm_faktor
		tp = Rules_Belagerung.strukturen(fest)
		if mauer_bonus_tp > 0:
			for name in tp.keys():
				if str(name).begins_with("WALL_") or name == "GATE":
					tp[name] = int(tp[name]) + mauer_bonus_tp
		voll = tp.duplicate()

	## S-660: Befestigung der Zwerge -- Mauern und Tor ×1,5 (nach dem Zuschlag „Starke Mauern“) [Exe: FUN_00dc6290;
	## Annahme: dieselben Bauwerke wie der Zuschlag].
	func befestigung() -> void:
		for name in tp.keys():
			if str(name).begins_with("WALL_") or name == "GATE":
				tp[name] = int(tp[name]) + int(tp[name]) / 2
		voll = tp.duplicate()

	func existiert(name: String) -> bool:
		return tp.has(name)

	func heil(name: String) -> bool:
		return int(tp.get(name, 0)) > 0

	func zerstoert(name: String) -> bool:
		return tp.has(name) and int(tp[name]) <= 0

	## Schaden anrechnen. Gibt die tatsächlich abgezogenen Punkte zurück.
	func schaden(name: String, punkte: int) -> int:
		if not tp.has(name) or punkte <= 0:
			return 0
		var vorher := int(tp[name])
		tp[name] = maxi(0, vorher - punkte)
		return vorher - int(tp[name])

	## Kann eine Bodeneinheit hier durch? Nur durch zerstörte Mauerabschnitte und
	## durch das zerstörte Tor. Für Verteidiger öffnet sich das Tor
	## [Annahme wie im Vorgänger, s. 10_kampf §10.3].
	func durchlass(name: String, ist_verteidiger: bool = false) -> bool:
		if name == "GATE" and ist_verteidiger:
			return true
		return zerstoert(name)

	## Welche Struktur steht auf diesem Feld? "" wenn keine. Zerstörte zählen
	## weiter mit -- der Trümmerhaufen liegt noch da, ist aber passierbar.
	func struktur_auf(feld: Vector2i) -> String:
		for name in tp:
			if Rules_Belagerung.felder(name).has(feld):
				return name
		return ""

	## Darf eine Bodeneinheit dieses Feld betreten?
	func begehbar(feld: Vector2i, ist_verteidiger: bool = false) -> bool:
		var name := struktur_auf(feld)
		return name == "" or durchlass(name, ist_verteidiger)

	## Halber Fernkampfschaden für diesen Schuss?
	##
	## Nur nach INNEN: „×0,5 gegen Ziele hinter intakten Mauern" (10_kampf §10.3)
	## meint den Verteidiger, der hinter der Mauer steht. Umgekehrt schießt der
	## Verteidiger von der Mauerkrone herab und hat keinen Malus — sonst wäre die
	## eigene Mauer ein Nachteil.
	##
	## Und es zählt der Abschnitt in der Reihe des Ziels: Ein Loch in der Mauer
	## nützt genau dort, wo es ist.
	func schuss_ueber_mauer(von: Vector2i, nach: Vector2i) -> bool:
		if not Rules_Belagerung.mauerlinie_dazwischen(von, nach):
			return false
		if nach.x < Rules_Belagerung.MAUER_SPALTE:
			return false      # das Ziel steht draussen, nicht hinter der Mauer
		var abschnitt := Rules_Belagerung.abschnitt_in_reihe(nach.y)
		return abschnitt != "" and heil(abschnitt)

	## Der Hauptturm ist erst angreifbar, wenn beide Seitentürme gefallen sind.
	## [Fan-Handbuch, s. 10_kampf §10.3; Exe: Kampf::f_00bcf2e0 0x00bcf2e0 und f_00bcfd60, R162; unbestätigt]
	func turm_angreifbar(name: String) -> bool:
		if name != "BIG_TOWER":
			return existiert(name) and heil(name)
		if not existiert("BIG_TOWER") or not heil("BIG_TOWER"):
			return false
		for seite in ["LEFT_TOWER", "RIGHT_TOWER"]:
			if existiert(seite) and heil(seite):
				return false
		return true

	## K-946: Die Bauwerke, die das Katapult treffen kann
	## [Exe: Kampf::f_00bcfd60 0x00bcfd60, R162; bestätigt: Emulation (r162_katapult, 5888 Fälle, R-998)]: jeder
	## heile Mauerabschnitt, das Tor und die beiden Seitentürme -- vom ersten Zug an --, der Hauptturm erst, wenn kein
	## Seitenturm mehr steht (dieselbe Regel wie `turm_angreifbar`). `mit_zerstoerten` nimmt die gefallenen dazu, `ausser`
	## lässt eines aus (das gezielte). Die Ersatzliste eines Fehlwurfs holt das Original mit `mit_zerstoerten` = 1
	## (beobachtet in r162_katapult); `Rules_Kampf.katapult_schuss` holt sie bewusst ohne die gefallenen (Messung K-939).
	## Die Reihenfolge der Liste (KATAPULT_REIHENFOLGE) ist ungeprüft.
	func katapult_ziele(mit_zerstoerten: bool = false, ausser: String = "") -> Array:
		var aus: Array = []
		var seitenturm_steht := false
		for name in Rules_Belagerung.KATAPULT_REIHENFOLGE:
			if not existiert(name) or (not heil(name) and not mit_zerstoerten):
				continue
			if heil(name) and (name == "LEFT_TOWER" or name == "RIGHT_TOWER"):
				seitenturm_steht = true
			if name != ausser:
				aus.append(name)
		var hauptturm: bool = (existiert("BIG_TOWER") and (heil("BIG_TOWER") or mit_zerstoerten)
			and not seitenturm_steht and ausser != "BIG_TOWER")
		if hauptturm:
			aus.append("BIG_TOWER")
		return aus

	## Welche Türme diesen Zug schießen (jeder heile Turm einmal).
	func schiessende_tuerme() -> Array:
		var aus: Array = []
		for name in ["BIG_TOWER", "LEFT_TOWER", "RIGHT_TOWER"]:
			if existiert(name) and heil(name):
				aus.append(name)
		return aus

	## R-993: zuerst den Grundwert (Hauptturm 70, Seite 50) mit turm_mult abschneiden, dann den Stufenfaktor als float32
	## multiplizieren und abschneiden: trunc(f32(f32(gebaute / Stufen der Fraktion) · trunc(Grundwert · turm_mult))) --
	## bis dahin floor(trunc(Grundwert · gebaute / Stufen) · turm_mult), mit „Schwere Türme“ in 193 Probenfällen um 1
	## niedriger [Exe: NWorld::CCombatTownBuilding::vslot3_o160 0x00dc8340 (KI-Bauwerkswert: trunc(Grundwert · 1,25) mit
	## SPELL_TOWN_TOWERS, dann cvttss2si(f32(F · Wert)), F = P-Slot 0x74); Rechenweg bestätigt: Emulation
	## (r164_katapult_ki, 1479 Fälle, R-993); F = Stufenfaktor und Bedeutung von P unbestätigt, F als float32 zur
	## Nächsten wie die Probe ihn einspeist [Annahme]; ob der Turmschuss (kampf.gd) denselben Weg nimmt, ist nicht belegt].
	## Offen: FUN_00c76600 legt bei Kennung 0x49/0x4b die Hälfte drauf (v + v/2), Bedeutung der Kennung unbekannt.
	func turm_schaden_von(name: String) -> int:
		var nenner := int(Rules_Belagerung.STUFEN_GESAMT.get(stadttyp, Rules_Belagerung.STUFEN_GESAMT_STANDARD))
		if nenner <= 0:
			return 0
		var grund := int(float(Rules_Belagerung.TURM_GROSS if name == "BIG_TOWER" else Rules_Belagerung.TURM_SEITE) * turm_mult)
		var stufenfaktor := F.naechst(float(maxi(0, gebaute_stufen)) / float(nenner))
		return F.trunc_i(F.mul(stufenfaktor, F.r(float(grund))))

	func graben_schaden() -> int:
		return Rules_Belagerung.graben_schaden(stadttyp, gebaute_stufen)

	## Steht noch irgendein Mauerabschnitt oder das Tor? Solange ja, gilt für
	## Schüsse von aussen der halbe Schaden.
	func mauer_steht() -> bool:
		for i in Rules_Belagerung.MAUER_SEGMENTE:
			if heil("WALL_%d" % i):
				return true
		return heil("GATE")

	## K-938: Ist die Befestigung noch geschlossen -- jeder Mauerabschnitt und das Tor heil? Dann erreicht kein
	## Bodennahkämpfer des Angreifers den Hof; mit der ersten Bresche ist der Weg offen.
	func mauer_geschlossen() -> bool:
		for i in Rules_Belagerung.MAUER_SEGMENTE:
			if existiert("WALL_%d" % i) and not heil("WALL_%d" % i):
				return false
		return not existiert("GATE") or heil("GATE")

	## Kurzfassung für Protokoll und Tests.
	func uebersicht() -> String:
		var teile: Array = []
		for name in tp.keys():
			teile.append("%s %d/%d" % [name, int(tp[name]), int(voll[name])])
		teile.sort()
		return ", ".join(teile)
