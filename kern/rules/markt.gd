## Rules_Markt – Tauschkurse des Marktplatzes (S-010, S-720).
##
## S-720: Die Kurse sind im Original keine Formel, sondern drei fest einkodierte Tabellen, je Zeile n = 1…9 eigene
## Marktplätze [Exe: Initialisierer 0x004be930/0x004bea10/0x004beb90 -> BSS 0x0120d448/0x0120d648/0x0120d548, Zeile
## min(n, 9) in FUN_00c83420; Logbuch R137; bestätigt: Emulation für A ≥ 0 (r137_marktkurse, 9 680 Fälle mit A ≥ 0 von 11 068, R-998)] --
## wörtlich die Heroes-III-Tabelle. Welche Tabelle gilt, hängt am
## hergegebenen Gut (Holz/Erz, Edelrohstoff, Gold), die Spalte am Ziel. Anwendung [Exe: NWorld::CExchangeResourcesCmd::
## vslot7 0x00c609e0; bestätigt: Emulation für A ≥ 0 (r137_marktkurse, R-998); A < 0 nimmt das Original an, der Port weist ab]:
## Ziel Rohstoff -> ⌊A / r⌋ Einheiten für genau das Vielfache; Ziel Gold -> A · r. Die frühere
## Fan-Formel (5000/10000 ÷ (n+1)) wich bei n = 2, 4, 5, 6, 8, 9 ab.
##
## n [Exe: CPlayer vslot 0xf8 0x00c05930] = über alle Städte des Spielers +1 je Stadt mit Marktplatz, +1 je Stadt mit der
## Eigenart „Markt des Händlers" (auch ohne Markt); das Stadtfenster nimmt mindestens 1. Die Handelsstation rechnet fest
## mit n = 3 [Exe: 0x00768e2b -> FUN_0081f180; dass der Pfad die Handelsstation ist: wahrscheinlich]. Woche des Handels
## [Exe: FUN_00c767d0, Woche 52 = WEEK_OF_TRADE; Halbierung bei Wochenwert 52 bestätigt: Emulation (r137_marktkurse, R-998)]:
## jeder Tabelleneintrag ⌊x/2⌋, mindestens 1 -- auch die Erlöse (vorher
## hier verdoppelt). Artefaktverkauf 50 % des Werts [Daten: Marketplace_ArtifactSellCostOfGoldCoef 0.5], hängt nicht an n
## (FUN_00c83420 hat keinen Artefakt-Aufrufer) -- seit S-630 `artefakt_erloes` / `artefakt_verkaufen`.
class_name Rules_Markt
extends RefCounted

const GOLD := "gold"
const BASIS := ["wood", "ore"]
const EDEL := ["mercury", "crystal", "sulfur", "gem"]
const RESSOURCEN := ["wood", "ore", "mercury", "crystal", "sulfur", "gem"]
const NAME_DE := {"gold": "Gold", "wood": "Holz", "ore": "Erz", "mercury": "Quecksilber",
	"crystal": "Kristalle", "sulfur": "Schwefel", "gem": "Edelsteine"}

const MAX_MARKTPLAETZE := 9
const HANDELSSTATION_N := 3            ## Handelsstation: fest drei [Exe, S-720]
const WOCHE_DES_HANDELS := "trade"     ## Rules_Weeks-Kennung

## Je Zeile n = 1…9: [-> Holz/Erz, -> Edelrohstoff, -> Gold] für das hergegebene Gut (S-720, R137). Für Gold als
## hergegebenes Gut: [Gold je Holz/Erz, Gold je Edelrohstoff]. Ressource -> Ressource = Einheiten für 1.
const TAB_BASIS := [[10, 20, 25], [7, 14, 37], [5, 10, 50], [5, 9, 62], [4, 7, 75], [3, 6, 87], [3, 5, 100], [3, 5, 112], [2, 4, 120]]
const TAB_EDEL := [[5, 10, 50], [4, 7, 75], [3, 5, 100], [2, 4, 125], [2, 4, 150], [2, 3, 175], [2, 3, 200], [2, 3, 225], [1, 2, 250]]
const TAB_GOLD := [[2500, 5000], [1667, 3333], [1250, 2500], [1000, 2000], [834, 1667], [715, 1429], [625, 1250], [556, 1111], [500, 1000]]


## Wirksame Marktplatzzahl: `maerkte` = Summe über alle Städte des Spielers (Rules_Town.marktplaetze_summe, die
## Eigenart ist dort schon je Stadt mitgezählt), höchstens neun; mit der Handelsstation fest drei (S-720). 0 = kein Handel.
static func wirksam(maerkte: int, handelsstation: bool = false) -> int:
	if handelsstation: return HANDELSSTATION_N
	return clampi(maerkte, 0, MAX_MARKTPLAETZE)


static func ist_edel(r: String) -> bool: return EDEL.has(r)


## Tabelleneintrag für n Märkte; die Woche des Handels halbiert (abgerundet, mindestens 1) [Exe: FUN_00c767d0; bestätigt: Emulation (r137_marktkurse, R-998)].
static func _eintrag(tab: Array, n: int, spalte: int, woche: String) -> int:
	var v := int(tab[mini(n, MAX_MARKTPLAETZE) - 1][spalte])
	if woche == WOCHE_DES_HANDELS: v = maxi(1, v / 2)
	return v


## Gold für **eine** Einheit dieser Ressource (Kauf). 0 ohne Marktplatz.
static func kaufpreis(r: String, n: int, woche: String = "") -> int:
	if n <= 0 or not RESSOURCEN.has(r): return 0
	return _eintrag(TAB_GOLD, n, 1 if ist_edel(r) else 0, woche)


## Gold für **eine** verkaufte Einheit. 0 ohne Marktplatz.
static func erloes(r: String, n: int, woche: String = "") -> int:
	if n <= 0 or not RESSOURCEN.has(r): return 0
	return _eintrag(TAB_EDEL if ist_edel(r) else TAB_BASIS, n, 2, woche)


## Einheiten `von` für eine Einheit `nach` (beides Ressourcen). 0 ohne Marktplatz.
static func tauschrate(von: String, nach: String, n: int, woche: String = "") -> int:
	if n <= 0 or not RESSOURCEN.has(von) or not RESSOURCEN.has(nach) or von == nach: return 0
	return _eintrag(TAB_EDEL if ist_edel(von) else TAB_BASIS, n, 1 if ist_edel(nach) else 0, woche)


## Der Kurs eines Tausches: {gib: Einheiten von `von`, bekomme: Einheiten von `nach`}.
## Gold → Ressource: `kaufpreis` Gold je 1; Ressource → Gold: 1 je `erloes` Gold;
## Ressource → Ressource: `tauschrate` je 1. Leer, wenn der Tausch nicht geht.
static func kurs(von: String, nach: String, n: int, woche: String = "") -> Dictionary:
	if n <= 0 or von == nach: return {}
	if von == GOLD:
		var p := kaufpreis(nach, n, woche)
		return {"gib": p, "bekomme": 1} if p > 0 else {}
	if nach == GOLD:
		var e := erloes(von, n, woche)
		return {"gib": 1, "bekomme": e} if e > 0 else {}
	var x := tauschrate(von, nach, n, woche)
	return {"gib": x, "bekomme": 1} if x > 0 else {}


## Wie oft der Kurs mit dem Vorrat höchstens geht.
static func hoechstens(von: String, nach: String, n: int, ressourcen: Dictionary, woche: String = "") -> int:
	var k := kurs(von, nach, n, woche)
	if k.is_empty(): return 0
	return int(int(ressourcen.get(von, 0)) / int(k.gib))


## Tauschen: `male` mal den Kurs. "" = getan, sonst der Grund. Schreibt in
## `ressourcen` hinein (dasselbe Dictionary wie kingdom.resources / spieler.ressourcen).
## Unterschiede zum Original außerhalb des Spiels [Exe: vslot7 0x00c609e0; beobachtet in r137_marktkurse] (A = hergegebene
## Menge, r = Rate): A < 0 nimmt es an (`idiv` schneidet zur Null ab, das Zielgut kann unter 0 fallen), der Port weist ab;
## bei A < r meldet es Erfolg ohne Änderung (Port: „Nichts zu tauschen“); bei n ≤ 0 bricht es mit Division durch 0 ab
## (Port: „Kein Marktplatz“).
static func tauschen(von: String, nach: String, male: int, n: int, ressourcen: Dictionary,
		woche: String = "") -> String:
	if n <= 0: return "Kein Marktplatz"
	var k := kurs(von, nach, n, woche)
	if k.is_empty(): return "Dieser Tausch ist nicht möglich"
	if male <= 0: return "Nichts zu tauschen"
	var gib: int = int(k.gib) * male
	if int(ressourcen.get(von, 0)) < gib:
		return "Nicht genug %s (%d nötig)" % [str(NAME_DE.get(von, von)), gib]
	ressourcen[von] = int(ressourcen.get(von, 0)) - gib
	ressourcen[nach] = int(ressourcen.get(nach, 0)) + int(k.bekomme) * male
	return ""


## S-620: Mail -- einem anderen Spieler Rohstoffe schicken („Mail: Einem anderen Spieler Rohstoffe senden“ [Daten:
## texts.zip UI/MarketplaceAndMail/TTMail.txt]). Eins zu eins, ohne Kurs und ohne Gebühr: „Rest“ und „Schicken“ zeigen
## im Original dieselbe Sorte, und die Summe bleibt der Schatz [Aufnahme 35_wirtschaft_und_handel/15_handel_treiben_gold:
## Rest 33555, Schicken 0]. Bucht `menge` von `von` nach `an` und gibt "" zurück, sonst den Grund.
static func schicken(von: Dictionary, an: Dictionary, r: String, menge: int) -> String:
	if not (r == GOLD or RESSOURCEN.has(r)): return "Unbekannter Rohstoff"
	if menge <= 0: return "Nichts zu schicken"
	# is_same, nicht ==: GDScript vergleicht Dictionaries nach Inhalt -- zwei Spieler mit gleichem Konto wären „derselbe“.
	if is_same(von, an): return "Nicht an sich selbst"
	if int(von.get(r, 0)) < menge:
		return "Nicht genug %s (%d vorhanden)" % [str(NAME_DE.get(r, r)), int(von.get(r, 0))]
	von[r] = int(von.get(r, 0)) - menge
	an[r] = int(an.get(r, 0)) + menge
	return ""


## S-630: Artefaktverkauf am Marktplatz -- Erlös 50 % des Werts (`cost` aus Artifacts.xdb) [Daten:
## Marketplace_ArtifactSellCostOfGoldCoef 0.5], abgerundet [Annahme]. Die Woche des Handels ändert ihn nicht [Annahme:
## ihr Text nennt nur den Tausch]. 0 = nicht verkäuflich (ohne Wert, etwa die Träne von Asha).
const ARTEFAKT_VERKAUF_KOEF := 0.5

static func artefakt_erloes(id: String, artefakte: Dictionary) -> int:
	return int(floor(float(artefakte.get(id, {}).get("cost", 0)) * ARTEFAKT_VERKAUF_KOEF))


## S-630: Ein Artefakt des Helden verkaufen -- angelegt (`platz` = Platz aus Rules_Artifacts.SLOTS) oder aus dem Rucksack
## (`platz` = ""). Bucht den Erlös in `res`, nimmt das Artefakt weg und gibt "" zurück, sonst den Grund.
static func artefakt_verkaufen(held, id: String, platz: String, res: Dictionary, artefakte: Dictionary) -> String:
	if not (held is Dictionary): return "Kein Held"
	var erloes := artefakt_erloes(id, artefakte)
	if erloes <= 0: return "Dieses Artefakt lässt sich nicht verkaufen"
	if platz != "":
		var angelegt: Dictionary = Rules_Held.von(held).artefakte_lesen()
		if str(angelegt.get(platz, "")) != id: return "Das Artefakt liegt nicht dort"
		angelegt.erase(platz)
	else:
		var rucksack: Array = Rules_Held.von(held).rucksack_lesen()
		if not rucksack.has(id): return "Das Artefakt liegt nicht im Rucksack"
		rucksack.erase(id)
	res[GOLD] = int(res.get(GOLD, 0)) + erloes
	return ""

