## Rules_Boote – Schiffe auf der Abenteuerkarte (S-030), reine Logik ohne Knoten (INV-2).
##
## Ein Schiff kauft man an einer Werft – dem Stadtgebäude (`Shipyard`, towns.json) oder dem Kartenobjekt
## `AdvMapShipyard` – und es liegt danach auf dem Wasser neben der Werft. Ein Held betritt es und fährt darin;
## an Land geht er, indem er ein Landfeld ansteuert, und das Schiff bleibt auf dem Wasser zurück. Ob ein Held an
## Bord ist, steht in seinem Datensatz (`_boot`), damit es Sichern und Laden übersteht (INV-8).
##
## Zahlen: Schiff 1000 Gold + 10 Holz **[AoH: 40_wirtschaft §4.5, 00_kompendium §1.4]**; zur See 2500 Tages-BP,
## ohne Logistik, Kundschafter, Stiefel und Ställe, Woche der Winde +50 %, Ein- und Ausschiffen beenden den Zug
## **[Fan-Messung: Fan-Handbuch 3.0 S. 300–301, 00_kompendium §1.2]**; ein Wasserfeld kostet 100 orthogonal und
## 141 diagonal ohne Geländefaktor **[Annahme: wie Gras – das Handbuch nennt für See nur die Tages-BP]**.
## Schnappen (Einschiffen ohne Zugende, letzter Schritt frei) steht in hero_controller.gd (R-705/R-735); Schifffahrt,
## Sextant und Leuchtturm rechnet `see_bp` unten (R-705, A-620).
class_name Rules_Boote
extends RefCounted

const PREIS := {"gold": 1000, "wood": 10}
const SEE_BP := 2500
const WINDE_PCT := 50                     ## Woche der Winde: Seebewegung +50 % [Fan-Messung: AoH Moon Weeks]
const WASSER := ["TT_WATER", "TT_SMALL_WATER", "TT_BIG_WATER"]
## Die Wasserfläche liegt so hoch über dem Boden der Wasserkacheln (scripts/wasser.gd, Stolperstein 4.2):
## dort schwimmt das Schiff, und der Held an Bord steht darauf.
const HOEHE_UEBER_GRUND := 0.25

## Texte des Originals [Daten: Text/Game/Buildings/Shipyard/{Name,Description,NoMoney,Blocked,Deserted}.txt,
## Text/Game/Ships/Galeon/Name.txt]; die Galeone ist das Modell, das der Port für jedes Schiff stellt.
const NAME_WERFT := "Schiffswerft"
const NAME_SCHIFF := "Galeone"
const TEXT_BESCHREIBUNG := "Baut Schiffe zur Überquerung der Meere."
const TEXT_KEIN_GELD := "[Text]"
const TEXT_BLOCKIERT := "[Text]"
const TEXT_VERLASSEN := "[Text]"
const TEXT_KEINE_KUESTE := "Von dieser Werft aus führt kein Weg aufs Wasser."   ## [Annahme: eigener Wortlaut]


static func ist_wasser(typ: String) -> bool:
	return WASSER.has(typ)


## S-700: Preis eines Schiffs -- an der Werft einer Stadt mit „Endlose Flotte“ (TOWN_BONUS_SHIPS) die Hälfte, abgerundet
## [Exe: CAdvMapTown::vslot2_o876 0x00ac7870, FUN_00a45d30 ×0,5; R130; bestätigt: Emulation R-993].
static func preis(halb: bool = false) -> Dictionary:
	if not halb: return PREIS.duplicate()
	var p := {}
	for r in PREIS: p[r] = int(PREIS[r]) / 2
	return p


## "" wenn der Spieler ein Schiff bezahlen kann, sonst der Text des Originals.
static func kann_kaufen(resources: Dictionary, halb: bool = false) -> String:
	return "" if Rules_Town.can_afford(preis(halb), resources) else TEXT_KEIN_GELD


static func kaufen(resources: Dictionary, halb: bool = false) -> bool:
	if not Rules_Town.can_afford(preis(halb), resources): return false
	Rules_Town.pay(preis(halb), resources)
	return true


## Tages-Bewegungspunkte zur See: fest, nur die Woche der Winde legt zu.
static func tages_bp(week_id: String = "") -> int:
	return int(floor(SEE_BP * (1.0 + WINDE_PCT / 100.0))) if week_id == "winds" else SEE_BP


## Kosten eines Schritts über Wasser.
static func schritt(diagonal: bool) -> int:
	return Rules_Bewegung.SCHRITT_DIAGONAL if diagonal else Rules_Bewegung.SCHRITT


static func an_bord(held) -> bool:
	return held is Dictionary and Rules_Held.von(held).an_bord


static func einschiffen(held: Dictionary) -> void:
	Rules_Held.von(held).an_bord = true


static func ausschiffen(held: Dictionary) -> void:
	Rules_Held.von(held).ausschiffen()


## Wo eine Werft ihr Schiff zu Wasser lässt: das erste freie Wasserfeld in der 8er-Nachbarschaft ihrer Felder
## (`felder`: Kartenfelder der Werft, Vector2i), geprüft durch `frei_wasser(Vector2i) -> bool`. Feste Reihenfolge,
## damit Proben wiederholbar sind. null, wenn kein Wasser anliegt [Annahme: das Original nennt in der Shared-Datei
## keinen festen Platz].
static func ablegestelle(felder: Array, frei_wasser: Callable):
	var gesehen := {}
	for f in felder:
		var ff := Vector2i(f)
		for dy in [-1, 0, 1]:
			for dx in [-1, 0, 1]:
				if dx == 0 and dy == 0: continue
				var p := ff + Vector2i(dx, dy)
				if gesehen.has(p): continue
				gesehen[p] = true
				if frei_wasser.call(p): return p
	return null


# ---------------------------------------------------------------- Leuchtturm und Strudel (A-620)
## Jeder Leuchtturm, den ein Spieler hält, hebt die Seebewegung aller seiner Helden um 500 -- ohne Deckel
## [Daten: DefaultStats LighthouseMaxSeaMovementBonus = 500; Exe: Konst::f_00c1c940 0x00c1c940, Summe × Zahl der
## Leuchttürme des Besitzers (CPlayer-Zähler), unbestätigt]. Nur zur See, nicht an Land.
const LEUCHTTURM_BONUS := 500
const TEXT_LEUCHTTURM := "Von nun an segeln alle Eure Schiffe weiter."          # Lighthouse/Capture.txt [Daten-Text]

## Tages-BP zur See [Exe: Konst::f_00c1c940 0x00c1c940, unbestätigt]: Grundwert (mit Woche der Winde +50 %), dann
## ×1,5 mit Schifffahrt, dann ×1,25 mit dem Sextanten der Meereselfen (angelegt, ein Platz), je abgeschnitten, dann
## +500 je Leuchtturm des Spielers. Logistik und Stiefel wirken zur See nicht (R-705).
const SCHIFFFAHRT := "HERO_SKILL_NAVIGATION"
const SEXTANT := "GOLDEN_SEXTANT"
static func see_bp(week_id: String, leuchttuerme: int, held = null) -> int:
	var s := tages_bp(week_id)
	if held != null and Rules_Skills.mastery(held, SCHIFFFAHRT) > 0: s = int(s * 1.5)
	if held != null and _sextant_angelegt(held): s = int(s * 1.25)
	return s + LEUCHTTURM_BONUS * maxi(0, leuchttuerme)

static func _sextant_angelegt(held) -> bool:
	return Rules_Held.von(held).artefakt_kennungen().has(SEXTANT)


## Strudel [Exe: CEnterWhirlpoolCmd::vslot7 0x00b2c930, FUN_00b44560; unbestätigt]: Der Stapel mit der niedrigsten
## Kreaturenstufe (bei Gleichstand der erste) verliert die Hälfte, aufgerundet -- mit Findigkeit ein Viertel
## (floor((n+1)/4)); ein Stapel ohne Kreaturen verschwindet. Unbeschadet reisen die KI und eine Armee aus genau einer
## Kreatur. Ändert `armee` an Ort und Stelle; {sicher, index, key, verlust}.
const TEXT_STRUDEL_FRAGE := "[Text]"
const TEXT_STRUDEL_SICHER := "Strudel unbeschadet überstanden."            # Whirlpool/FLYOFF_SafeTravel.txt
const TEXT_STRUDEL_VERLUST := "Ein Teil Eurer Truppen ist über Bord gefallen."   # Whirlpool/FLYOFF_UnsafeTravel.txt

static func strudel_verlust(armee: Array, kreaturen: Dictionary, findig: bool, ki: bool) -> Dictionary:
	if ki or armee.is_empty(): return {"sicher": true, "index": -1, "key": "", "verlust": 0}
	if armee.size() == 1 and Rules_Armeestapel.von(armee[0]).count == 1: return {"sicher": true, "index": -1, "key": "", "verlust": 0}
	var wahl := 0
	var stufe := 999
	for i in range(armee.size()):
		var t := int(Dictionary(kreaturen.get(Rules_Armeestapel.von(armee[i]).key, {})).get("CreatureTier", 1))
		if t < stufe:
			stufe = t
			wahl = i
	var n := Rules_Armeestapel.von(armee[wahl]).count
	var v := (n + 1) / 4 if findig else (n + 1) / 2
	var key := Rules_Armeestapel.von(armee[wahl]).key
	Rules_Armeestapel.von(armee[wahl]).count = n - v
	if Rules_Armeestapel.von(armee[wahl]).count <= 0: armee.remove_at(wahl)
	return {"sicher": false, "index": wahl, "key": key, "verlust": v}
