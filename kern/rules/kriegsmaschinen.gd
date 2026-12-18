## Rules_Kriegsmaschinen – Balliste, Erste-Hilfe-Zelt und Munitionswagen im Kampf (K-040).
##
## Die drei Maschinen werden in der Schmiede gekauft (S-020, `hero["kriegsmaschinen"]`)
## und treten hier als eigene Stapel im Kampfkern an (`Rules_Kampf.maschinen_aufstellen`).
## Dieses Modul kennt nur ihre **Werte und Wirkung** — wer wann handelt, entscheidet
## der Kern; wie es aussieht, der Kampfbildschirm.
##
## **Das Katapult ist nicht dabei.** Es gehört zur Belagerung (K-020,
## `Rules_Belagerung.katapult_schaden`/`katapult_genauigkeit`/`katapult_trifft`) und hat mit der Balliste
## nur die Fertigkeit gemeinsam. Wer beide zusammenlegt, bekommt bei der Belagerung
## falsche Trefferchancen (Aufgabe K-040, "Nicht brechen").
##
## Quellen: `docs/mechanik/10_kampf.md` §9 [Daten: WarMachines.xdb; Fan-Handbuch],
## `data/skills.json` (Fertigkeits- und Perk-Texte), `notizen/01_mods-inspiration/
## MMH55Stats.xml` [Mod: MMH5.5] nur zur Struktur des Zeltes.
class_name Rules_Kriegsmaschinen
extends RefCounted

const FERTIGKEIT := "HERO_SKILL_WAR_MACHINES"

const BALLISTE := "ballista"
const ZELT := "first_aid_tent"
const WAGEN := "ammo_cart"
const ALLE := [BALLISTE, ZELT, WAGEN]
const NAME_DE := {BALLISTE: "Balliste", ZELT: "Erste-Hilfe-Zelt", WAGEN: "Munitionswagen"}

## Die Fähigkeit, die eine Maschine steuerbar macht und sie nach dem Kampf repariert
## [Daten: skills.json — "Gewährt manuelle Kontrolle … Repariert … nach dem Kampf"; Exe: FUN_00dc9af0 0x00dc9af0;
## Steuerung bestätigt: Emulation (r42_kriegsmaschinen_ziel, 1370 Fälle, R-993)]. Zelt weicht ab: R42 (a) – im Original
## lenkt der Spieler es nur mit zwei Zaubern in der Liste oder einem Heilziel (Kampf::f_00b7c800, unbestätigt).
## Den Wagen repariert die Katapult-Fähigkeit; steuern lässt er sich nie.
const PERK_STEUERUNG := {BALLISTE: "HERO_SKILL_BALLISTA", ZELT: "HERO_SKILL_FIRST_AID"}
const PERK_REPARATUR := {BALLISTE: "HERO_SKILL_BALLISTA", ZELT: "HERO_SKILL_FIRST_AID",
	WAGEN: "HERO_SKILL_CATAPULT"}
const PERK_DRITTER_SCHUSS := "HERO_SKILL_TRIPLE_BALLISTA"

# ------------------------------------------- Befaehigungen auf Maschinen (K-140)
## Alle neun Befähigungen des Zweigs *Kriegsgerät* als Daten. Der Ablauf fragt die
## Tabelle, statt Sonderfälle zu führen -- so kommt eine zehnte ohne Codeänderung dazu.
##
## Kennungen und Wortlaut **[Daten: skills.json, Zweig `perks`]**; die deutschen Namen
## stehen dort ebenfalls. Was die Daten **nicht** hergeben, ist unten je Eintrag benannt.
##
## **Die Schusszahl des Katapults ist der Kern von R41.** Der Spieltext zu *Katapult*
## lautet vollständig: „Gewährt manuelle Kontrolle über das Katapult, das außerdem einen
## zusätzlichen Schuss erhält. Repariert den Munitionswagen nach dem Kampf." Die zweite
## Hälfte stand schon im Port (`PERK_REPARATUR`), die **erste fehlte** -- `docs/kriegsmaschinen.md`
## §3 zitiert nur den Reparaturteil. Damit ist das Katapult symmetrisch zur Balliste:
## 1 Schuss, 2 mit *Katapult*, 3 mit *Bimssteinregen* **[Daten: skills.json; Exe: R41]** -- additiv, nicht verschachtelt
## (`schuesse`, R-993).
const KATAPULT := "catapult"                    ## keine Armeemaschine: es gehört der Belagerung
const PERK_ZWEITER_SCHUSS := {BALLISTE: "HERO_SKILL_BALLISTA", KATAPULT: "HERO_SKILL_CATAPULT"}
const PERK_DRITTER_SCHUSS_JE := {BALLISTE: "HERO_SKILL_TRIPLE_BALLISTA",
	KATAPULT: "HERO_SKILL_TRIPLE_CATAPULT"}

## *Runisches Kriegsgerät*: +3 Initiative für **alle** Maschinen
## **[Daten: skills.json; 20_helden_skills.md Zeile 142 nennt den Datenwert 3]**.
const PERK_INITIATIVE := "HERO_SKILL_RUNIC_MACHINES"
const INITIATIVE_BONUS := 3.0

## *Seuchenzelt*: das Zelt schadet Feinden, statt Eigene zu heilen.
## **Die Höhe des Schadens steht in keiner Quelle** -- weder in `RPGStats.json` (93 Treffer
## auf Plague/Tent/WarMachine, keiner davon ein Schadenswert) noch in der Doku. Sie ist hier
## **hergeleitet**: die Spezialisierung *Balsamierer* gibt „Zelt +5 TP·L; **Seuchenzelt-Schaden
## ebenso**" (20_helden_skills.md Zeile 660, 50_offene_fragen_geklaert.md Zeilen 200 und 406).
## Ein Bonus kann nur dann auf beides gleich wirken, wenn beide dieselbe Größe sind -- also
## Schaden = Heilung = 10/20/50/100 je Fertigkeitsstufe **[Annahme: hergeleitet aus der
## Balsamierer-Angabe; am Original zu messen]**.
const PERK_SEUCHENZELT := "HERO_SKILL_LAST_AID"

## *Fernsteuerung*: übernimmt zu Kampfbeginn eine feindliche Kriegsmaschine
## **[Daten: skills.json]**. Wie **ausgewählt** wird, sagt keine Quelle -- der Port nimmt
## die erste feindliche Maschine **[Annahme]**.
const PERK_FERNSTEUERUNG := "HERO_SKILL_REMOTE_CONTROL"

## *Goblinhilfe*: „Wenn der Held einen Munitionswagen in seiner Armee hat, schließt sich ihm
## **jeden Tag** ein Goblin an" **[Daten: skills.json; 20_helden_skills.md Zeile 169 nennt 1]**.
## Das ist eine **Tagesregel**, keine Kampfregel: sie gehört an den Tageswechsel
## (`rules/runde.gd tageswechsel`), der einer anderen Aufgabe gehört. Hier steht deshalb nur
## die Auskunft, **wie viele** -- wer sie anschließt, ist benannt und noch offen (K-140).
const PERK_GOBLINHILFE := "HERO_SKILL_GOBLIN_SUPPORT"
const GOBLIN_JE_TAG := 1
const GOBLIN_KREATUR := "Orcs/Goblin1"          ## [Daten: creatures.json]

## *Verzauberte Balliste*: „Verzauberter Pfeil wirkt jetzt auch auf Ballisten." Seit K-998 wirkt jeder Ballistenschuss
## den Pfeilzauber des Helden mit, aus dessen Mana (`Rules_Kampf.maschinen_zug` -> `_pfeil_wirken`) [Exe: Kampf::f_00bbd1d0].
const PERK_VERZAUBERTE_BALLISTE := "HERO_SKILL_IMBUE_BALLISTA"

## Eine Maschine mit **eigener** Befähigung hat doppelte Trefferpunkte
## **[Daten: RPGStats.json `WarMachines_PerkSpecificHealthMultiplier` 2; 20_helden_skills.md
## Zeile 117 und 50_offene_fragen_geklaert.md Zeile 111 lösen den Wert als „doppelte TP" auf]**.
## Der Port rechnete bisher nur `Grundwert + 100 je Stufe`.
const TP_FAKTOR_MIT_PERK := 2.0

## Werte je Stufe der Fertigkeit, Index 0 = ohne, 1–3 = Einfach/Geübt/Meisterlich
## [Daten: WarMachines.xdb, Index 0–3; Index 4 (Ultimate) ist ungenutzt].
## Trefferpunkte +100 je Stufe [Fan-Handbuch]. Stufe 3 aller Maschinen im Original
## [Daten: MMH55Stats.xml "Change all War Machines tier from 3"].
const TP_JE_STUFE := 100
const STUFE_KREATUR := 3
const WERTE := {
	BALLISTE: {"tp": 250, "ini": 10, "groesse": 2, "schuss": 100,
		"angriff": [5, 10, 12, 15], "verteidigung": [5, 10, 12, 15],
		"schaden_min": [2, 2, 2, 5], "schaden_max": [3, 4, 5, 5]},
	## Heilung je Einsatz [Fan-Handbuch]; Fluchentfernung ab Geübt bis Kreis 1,
	## ab Meisterlich bis Kreis 3 (10_kampf §9). Drei Einsätze [Daten].
	ZELT: {"tp": 100, "ini": 10, "groesse": 2, "einsaetze": 3,
		"heilung": [10, 20, 50, 100], "reinigung": [0, 0, 1, 3]},
	## Der Wagen handelt nie (Initiative 0) und wirkt nur, solange er steht:
	## Schützen der eigenen Seite haben unbegrenzte Munition [Fan-Handbuch] und
	## +1/+2/+3 Angriff je Fertigkeitsstufe [Daten: skills.json, Fertigkeitstext —
	## das Kompendium hängt den Bonus an einen Perk, der Spieltext an die Stufe].
	WAGEN: {"tp": 100, "ini": 0, "groesse": 1, "verteidigung": 5,
		"angriff_schuetzen": [0, 1, 2, 3]}}

## Wert der Maschine für die KI [Daten: DefaultStats ValueOfWarMachine].
const WERT_KI := 250


## Stufe der Kriegsmaschinen-Fertigkeit des Helden, 0 ohne Held.
static func stufe(hero) -> int:
	return clampi(Rules_Skills.mastery(hero, FERTIGKEIT), 0, 3)


static func name_de(id: String) -> String:
	return str(NAME_DE.get(id, id))


## Höchst-Trefferpunkte einer Maschine bei dieser Fertigkeitsstufe.
static func tp(id: String, st: int) -> int:
	return int(WERTE[id].tp) + TP_JE_STUFE * clampi(st, 0, 3)


## Darf der Spieler die Maschine selbst lenken? Nur mit der passenden Fähigkeit
## [Daten: skills.json]; ohne sie handelt sie von selbst.
static func steuerbar(id: String, hero) -> bool:
	return PERK_STEUERUNG.has(id) and Rules_Skills.has_perk(hero, str(PERK_STEUERUNG[id]))


## R42 (a): Lenkt der Spieler die Maschine wirklich selbst? Steuerbar und -- beim Zelt -- eine Zauberliste mit
## mindestens zwei Zaubern (vslot 0x248, Eintraege zu 0x14 Byte, >= 0x28) oder ein Ziel fuer
## SPELL_EFFECT_FIRST_AID_TENT_HEAL (189, Kampf::f_00b7c800); sonst zieht die KI. Dass f_00b7c800 "ein Heilziel"
## prueft, ist aus der Zaubernummer erschlossen (in der Probe ein Stummel). Nicht gebaut, weil ohne Port-Gegenstueck
## und unbekannter Bedeutung: Heldenfeld [Heldenbasis+4] < 0 (automatisch) und Kennzeichen [this-0x60] (nie automatisch).
## [Exe: FUN_00dc9af0 (CCombatWarMachine Platz 54); bestätigt: Emulation (r42_kriegsmaschinen_ziel, R-993)]
static func von_hand(steuerbar_: bool, id: String, zauberzahl: int, heilziel: bool) -> bool:
	if not steuerbar_: return false
	if id != ZELT: return true
	return zauberzahl >= 2 or heilziel


## Schüsse einer Maschine je Zug: (2 mit der Dreifach-Befähigung, sonst 1) + 1 mit der eigenen Befähigung
## [Daten: skills.json]. Die Summanden sind **unabhängig** (R41, R-993): Dreifach ohne Grundbefähigung gibt 2 --
## im Spiel sperren das die `prereqs`, folgenlos ausser für skriptgesetzte Helden. Nicht gebaut: der Zusatzschuss
## +1 aus einem Sonderbit (Heldenobjekt Steckplatz +0x314, ggf. CHero+0x238; dasselbe Merkmal verdoppelt die
## Zeltheilung, Kampf::f_00b7fca0) -- seine Quelle im Spiel ist unbekannt (Folgeaufgabe R41-b).
## [Exe: NWorld::CCombatWarMachine::vslot112_o204 0x00dca2a0; bestätigt: Emulation (r41_kriegsmaschinen_schuss, R-993)]
##
## **K-140/R41:** Das galt bisher nur für die Balliste. Das Katapult zählt genauso
## (*Katapult* / *Bimssteinregen*); `id` bleibt hinten und vorbelegt, damit die
## vorhandenen Aufrufer und Zusicherungen unverändert tragen.
static func schuesse(hero, id: String = BALLISTE) -> int:
	var n := 2 if Rules_Skills.has_perk(hero, str(PERK_DRITTER_SCHUSS_JE.get(id, ""))) else 1
	if Rules_Skills.has_perk(hero, str(PERK_ZWEITER_SCHUSS.get(id, ""))): n += 1
	return n


## Initiativzuschlag für **jede** Maschine des Helden (*Runisches Kriegsgerät*).
static func initiative_bonus(hero) -> float:
	return INITIATIVE_BONUS if Rules_Skills.has_perk(hero, PERK_INITIATIVE) else 0.0


## Trefferpunkt-Faktor: doppelt, wenn der Held die Befähigung **zu dieser Maschine** hat.
## Den Wagen macht die Katapult-Befähigung nicht stärker -- sie repariert ihn nur; stark
## macht eine Maschine nur ihre **eigene** Steuerungsbefähigung **[Annahme: so liest sich
## „Maschine mit eigener Fähigkeit"]**.
static func tp_faktor(hero, id: String) -> float:
	var perk := str(PERK_STEUERUNG.get(id, ""))
	if perk == "" or not Rules_Skills.has_perk(hero, perk): return 1.0
	return TP_FAKTOR_MIT_PERK


## Trägt das Zelt dieses Helden die Seuche? Dann schadet es Feinden, statt zu heilen.
static func seuchenzelt(hero) -> bool:
	return Rules_Skills.has_perk(hero, PERK_SEUCHENZELT)


## Schaden eines Seuchenzelt-Einsatzes -- dieselbe Größe wie die Heilung, siehe die
## Herleitung an `PERK_SEUCHENZELT` **[Annahme]**.
static func zelt_schaden(st: int, hero = null) -> int:
	return heilung(st, hero)


## Erweckt das Zelt dieses Helden zusätzlich? Mit *Erste Hilfe* ist der Deckel der Heilung
## der **Anfangsbestand** des Kampfes statt der lebenden Anzahl (Kompendium „+Auferstehung";
## die vier Anzeigetexte COMBAT_FAT_HEAL / _REMOVE_CURSE / _RESURRECT / _RESURRECT_REMOVE_CURSE
## belegen, dass Heilen, Fluchentfernung und Auferstehung getrennt geschaltet sind --
## 10_kampf.md Zeile 433) **[Daten: Texte; Exe: Kampf::f_00b817f0, unbestaetigt]**.
static func zelt_erweckt(hero) -> bool:
	return Rules_Skills.has_perk(hero, str(PERK_STEUERUNG[ZELT]))


## Übernimmt der Held zu Kampfbeginn eine feindliche Maschine (*Fernsteuerung*)?
static func fernsteuerung(hero) -> bool:
	return Rules_Skills.has_perk(hero, PERK_FERNSTEUERUNG)


## Wie viele Goblins sich dem Helden je Tag anschließen (*Goblinhilfe*): nur mit
## Munitionswagen in der Armee. **Wer das anschließt, fehlt noch** -- der Tageswechsel
## liegt in `rules/runde.gd` und gehört einer anderen Aufgabe (K-140, benannte Grenze).
static func goblins_je_tag(hero) -> int:
	if not Rules_Skills.has_perk(hero, PERK_GOBLINHILFE): return 0
	return GOBLIN_JE_TAG if Rules_Held.von(hero).kriegsmaschinen_lesen().has(WAGEN) else 0


## Repariert der Held diese Maschine nach dem Kampf? Die eigene Befähigung -- bei der Balliste auch
## *Brennende Pfeile* (R-100) [Daten-Text].
static func repariert(hero, id: String) -> bool:
	if Rules_Skills.has_perk(hero, str(PERK_REPARATUR.get(id, ""))): return true
	return id == BALLISTE and Rules_Skills.wirkt(hero, "HERO_SKILL_WILDFIRE")


## Eiserne Jungfrau (Deleb, R-130): die Balliste dieses Helden schießt Feuerbälle (Rules_Kampf._feuerball_schuss).
static func feuerball_balliste(hero) -> bool:
	return hero != null and Rules_Held.von(hero).specialization == "IronMaiden"


## Belagerungsmeister (Andreas, Glen, Vittorio; R-130): Balliste +1·L Angriff [Fan-Messung]. Die
## Katapult-Genauigkeit rechnet seit K-946 `Rules_Kampf.katapult_setzen` über
## `Rules_Belagerung.katapult_genauigkeit` (+2·⌊(L+2)/3⌋ [Exe: R162; bestätigt: Emulation (r162_katapult, R-998); L = Platz 0x23c, Annahme Heldenstufe]).
static func belagerungsmeister_angriff(hero) -> int:
	if hero == null or Rules_Held.von(hero).specialization != "SiegeEngineer": return 0
	return int(Rules_Modifiers.SPEZ_FAN.SiegeEngineer.balliste_angriff_je_stufe) * maxi(1, Rules_Held.von(hero).level)


## Heilung eines Zelteinsatzes. R-130: Balsamierer (Kaspar) +5·L TP [Fan-Messung] -- und weil der
## Seuchenzelt-Schaden dieselbe Größe ist (siehe PERK_SEUCHENZELT), wächst er mit.
static func heilung(st: int, hero = null) -> int:
	var h := int(WERTE[ZELT].heilung[clampi(st, 0, 3)])
	if hero != null and Rules_Held.von(hero).specialization == "Embalmer":
		h += int(Rules_Modifiers.SPEZ_FAN.Embalmer.heilung_je_stufe) * maxi(1, Rules_Held.von(hero).level)
	return h


## Bis zu welchem Zauberkreis das Zelt Flüche entfernt (0 = gar nicht).
static func reinigung(st: int) -> int:
	return int(WERTE[ZELT].reinigung[clampi(st, 0, 3)])


## Angriffsbonus des Wagens für die Schützen seiner Seite.
static func schuetzen_bonus(st: int) -> int:
	return int(WERTE[WAGEN].angriff_schuetzen[clampi(st, 0, 3)])


## Modell je Maschine: `AnimCharacter` aus GameMechanics/CreatureVisual/WarMachines/*.xdb [Daten] (K-380). Unter
## `_character` im Datensatz lädt die Kampfszene es wie eine Kreatur (GameData.model_path → models_anim/…glb,
## exportiert von scripts/export_creatures.py); fehlt das glb, bleibt der Platzhalter aus combat.gd.
const CHARAKTER := {BALLISTE: "/Characters/Creatures/WarMachines/Ballista.(Character).xdb",
	ZELT: "/Characters/Creatures/WarMachines/FirstAidTent.(Character).xdb",
	WAGEN: "/Characters/Creatures/WarMachines/AmmoWagon.(Character).xdb"}


## Der Kreaturendatensatz einer Maschine — dieselben Schlüssel wie creatures.json,
## damit der Kampfkern sie wie einen Stapel behandeln kann. `eff` ist
## `Rules_Modifiers.hero_effective(hero)` (Angriff und Wissen mit Artefakten);
## fehlt es, zählen die nackten Attribute.
##
## Balliste: Schaden (2–3 …) × M, M = Angriff + Wissen des Helden [Fan-Handbuch].
## M steckt damit **im Schaden**; die üblichen Heldenzuschläge auf Angriff und
## Schaden bekommen Maschinen nicht noch einmal (`Rules_Kampf.angriffswert`)
## **[Annahme]**. Maschinen sind mechanisch: Moral 0, keine Erfahrung, keine
## Vergeltung [Fan-Handbuch].
static func daten(id: String, hero, eff: Dictionary = {}) -> Dictionary:
	var st := stufe(hero)
	var w: Dictionary = WERTE[id]
	# K-140: die eigene Befähigung verdoppelt die Trefferpunkte, *Runisches Kriegsgerät*
	# hebt die Initiative -- beides steckt hier, damit `tp(id, st)` seine Bedeutung behält.
	# Der Wagen handelt nie (Ini 0) und bekommt deshalb auch keinen Zuschlag.
	var ini := float(w.ini)
	if ini > 0.0: ini += initiative_bonus(hero)
	var d := {"_name": name_de(id), "_faction": "Neutrals", "_maschine": id,
		"Health": int(floor(float(tp(id, st)) * tp_faktor(hero, id))),
		"Initiative": ini, "Speed": 0,
		"CombatSize": int(w.groesse), "Shots": 0, "Exp": 0,
		"Power": WERT_KI, "CreatureTier": STUFE_KREATUR,
		"AttackSkill": 0, "DefenceSkill": 0, "MinDamage": 0, "MaxDamage": 0,
		"Abilities": ["ABILITY_MECHANICAL"], "_character": str(CHARAKTER.get(id, ""))}
	match id:
		BALLISTE:
			# `eff`: effektive Werte (Rules_Modifiers.hero_effective) -- ohne sie die des Helden
			var m: int = int(eff.get("attack", Rules_Held.von(hero).attack if hero != null else 0)) \
				+ int(eff.get("knowledge", Rules_Held.von(hero).knowledge if hero != null else 0))
			m = maxi(1, m)
			d["AttackSkill"] = int(w.angriff[st]) + belagerungsmeister_angriff(hero)   # R-130
			d["DefenceSkill"] = int(w.verteidigung[st])
			d["MinDamage"] = int(w.schaden_min[st]) * m
			d["MaxDamage"] = int(w.schaden_max[st]) * m
			d["Shots"] = int(w.schuss)
			# K-974: Die Feuerballiste klingt wie im Original nach Sounds/_(Sound)/WarMachines/BallistaWildfire [Daten].
			if feuerball_balliste(hero): d["_klang"] = "Kriegsmaschine/ballista_wildfire"
		WAGEN:
			d["DefenceSkill"] = int(w.verteidigung)
	return d


## Aus dem Maschinenstand einer Seite (`Rules_Kampf.maschinen_stand()[seite]`) die
## Kennungen der zerstörten Maschinen.
static func zerstoerte(stand: Dictionary) -> Array:
	var out := []
	for id in stand:
		if not bool(stand[id]): out.append(str(id))
	return out


## Nach dem Kampf: Was der Held behält. `zerstoert` sind die Kennungen der im
## Kampf gefallenen Maschinen. Der Verlierer verliert alles — sein Held ist ohnehin
## fort. Der Sieger behält die heilen Maschinen; zerstörte kommen nur zurück, wenn
## die passende Fähigkeit sie repariert [Daten: skills.json]. Schreibt
## `hero["kriegsmaschinen"]` und liefert die verlorenen Kennungen.
static func nach_kampf(hero, zerstoert: Array, gewonnen: bool) -> Array:
	if hero == null or not Rules_Held.von(hero).hat("kriegsmaschinen"): return []
	var verloren: Array = []
	var behalten: Array = []
	for id in Rules_Held.von(hero).kriegsmaschinen:
		var weg: bool = not gewonnen or (zerstoert.has(id)
			and not repariert(hero, id))
		if weg: verloren.append(id)
		else: behalten.append(id)
	Rules_Held.von(hero).kriegsmaschinen = behalten
	return verloren
