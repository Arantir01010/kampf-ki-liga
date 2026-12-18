## Rules_Rassen – die acht Rassenfertigkeiten im Kampf (Aufgabe K-060).
##
## Je Fraktion eine eigene Sonderlogik, aber ein gemeinsamer Zugang: `stufe(held)` liefert die
## Meisterschaft der Rassenfertigkeit (0 = keine, 1 Einfach, 2 Geübt, 3 Meisterlich, 4 Perfekt),
## alles andere hängt daran. Der Kampfkern (`Rules_Kampf`) ruft die Funktionen an genau den
## Stellen, an denen er ohnehin rechnet; die Sonderzustände (Ragepunkte, verbrauchte Portale und
## Runen) stehen am Stapel, nicht hier.
##
## **Die Zahlen kommen aus den Spieldaten**: `data/rassen.json`, geschrieben von
## `scripts/h5_rassen.py` aus `GameMechanics/RPGStats/DefaultStats.xdb` – jede Zahl dort ist
## `[Daten]`. Was in den Daten fehlt, steht hier als Konstante mit Quelle; die Herleitung je
## Regel steht in `docs/mechanik/20_helden_skills.md` §4.
##
## | Fraktion | Fertigkeit | Wirkung im Kampf |
## |---|---|---|
## | Zuflucht | Gegenschlag (`HERO_SKILL_TRAINING`) | Gegenwehrschaden der eigenen Truppen +5/10/20/25 % |
## | Sylvan | Rächer (`HERO_SKILL_AVENGER`) | gegen Erzfeinde 40 % Chance auf doppelten Schaden |
## | Akademie | Artefaktschmied (`HERO_SKILL_ARTIFICIER`) | Mini-Artefakte mit 1/2/3 Effekten (wirken über die Heldenwerte) |
## | Dungeon | Unwiderstehliche Magie (`HERO_SKILL_INVOCATION`) | Zauber gegen Magieschutz 20/40/50/75 %, Elementarketten +5/10/15/20 % |
## | Nekropolis | Nekromantie (`HERO_SKILL_NECROMANCY`) | nach dem Kampf 20/30/40/50 % der getöteten Trefferpunkte als Untote |
## | Inferno | Herbeirufung (`HERO_SKILL_GATING`) | einmal je Stapel: 30/35/40/45 % Verstärkung |
## | Festung | Runenkunde (`HERO_SKILL_RUNELORE`) | Runen der Stufen 1–2/3–4/5, je Kreatur einmal je Rune |
## | Bastion | Blutrage (`HERO_SKILL_DEMONIC_RAGE`) | Ragepunkte, Stufe 1/2/3, Schadensabsorption und Kreaturenboni |
##
## Was **nicht** hierher gehört, weil es außerhalb des Kampfes liegt: die Ausbildung in der
## Zuflucht-Stadt, die Werkstatt des Artefaktschmieds, die Wahl der Erzfeinde in der Gilde der
## Rächer, der Vorrat an Dunkler Energie und die Runenschreine. Diese Aufgabe setzt nur um, was
## im Kampf wirkt, und nennt an jeder Schnittstelle, woher der Wert kommt.
class_name Rules_Rassen
extends RefCounted

const Kreaturkennung := preload("res://rules/kreaturkennung.gd")   # CREATURE_* <-> Schlüssel (T-240)
const F := preload("res://rules/f32.gd")   ## float32 wie das Original, Rundung zur Null (R-998; Herbeirufung R-993)

const DATEN_PFAD := "res://data/rassen.json"

## Rassenfertigkeit je Heldenklasse (`skills.json` führt sie ebenfalls; hier steht sie, damit der
## Kampf ohne den Fertigkeitsbaum auskommt).
const RASSENFERTIGKEIT := {
	"Knight": "HERO_SKILL_TRAINING", "Ranger": "HERO_SKILL_AVENGER", "Wizard": "HERO_SKILL_ARTIFICIER",
	"Warlock": "HERO_SKILL_INVOCATION", "Necromancer": "HERO_SKILL_NECROMANCY", "DemonLord": "HERO_SKILL_GATING",
	"Runemage": "HERO_SKILL_RUNELORE", "Barbarian": "HERO_SKILL_DEMONIC_RAGE"}

## Kritischer Treffer des Rächers: 40 % Chance auf +100 % Schaden gegen Erzfeinde; Bruderschaft
## der Rächer und Erkenne den Feind je +10 % **[Fan-Messung: AoH]** – in den Spieldaten steht
## dazu keine Konstante (`h5_rassen.py` findet unter `Ranger` nur Elfenglück und Verzauberter Pfeil).
const RAECHER_CHANCE := 0.4
const RAECHER_PERK_CHANCE := 0.1
const RAECHER_MULT := 2.0
## R-100: „Erkenne den Feind" heißt in skills.json `HERO_SKILL_CUNNING_OF_THE_WOODS` -- die Kennungen
## `KNOW_YOUR_ENEMY` und `BROTHERHOOD_OF_AVENGERS` gibt es in den 3.1-Daten nicht (die zweite stammt aus
## einer Fanquelle); mit ihnen wirkte der Zuschlag bei keinem Helden.
const RAECHER_PERKS := ["HERO_SKILL_CUNNING_OF_THE_WOODS"]
## Erzfeinde je Fertigkeitsstufe: 1/2/3/4 **[Daten-Text]**.
const RAECHER_ERZFEINDE: Array[int] = [0, 1, 2, 3, 4]

## Unwiderstehliche Magie: Anteil des Zauberschadens, der gegen eine magiegeschützte Kreatur
## trotzdem ankommt (Basic…Perfekt) **[Daten-Text: Skilltexte 3.1; Exe: Tabelle 0x01090ecc in Regeln::WiderstandWurf 0x00b7d870; bestätigt: Emulation R-993 NZ2]**; ohne die Fertigkeit 0.
const MAGIESCHUTZ_ANTEIL: Array[float] = [0.0, 0.2, 0.4, 0.5, 0.75]
## Elementarketten (K-350): `Faktor = 1 + 0,1 · Meisterschaft + 0,1 · Altäre des Chaos`, also
## +10/20/30/40 % je Stufe **[Exe: Konst::f_00c4a3d0 0x00c4a3d0; bestätigt: Original 07.10.2026, Eisblitz 336 → 436 bei Stufe 3 (+30 %), R-280; Befund R71]**; die
## beiden 0,1 liest der Code aus den Daten (`ElementalChainBonusPerInvocationTrained`,
## `ElementalChainBonusPerAltarOfChaos`) **[Daten]**. K-060 rechnete hier mit der Fan-Messung
## „+5/10/15/20 %" [Fan-Messung: AoH, fightlogic]; der Code zählt aber je Meisterschaftsstufe, nicht
## je halber. Nachzuprüfen ist die Messung am Original, nicht der Code (KOL-007).

## Runen der Festung (`Spell/Combat_Spells/RunicMagic`) **[Daten: Kosten und Wirkungsanteile]**.
## `de` ist der Name der Spieldatei (texts.zip, `data/runen_texte.json`) -- bis U-917 standen hier eigene Namen
## („Sturmangriffs“, „Wiederbelebung“ ...), die Leiste des Kampfes und das Protokoll nennen die des Originals.
## `stufe` = Runenstufe 1–5, `kosten` = Rohstoffe (kein Gold, kein Mana), `wirkung` = was im Kampf
## geschieht. Je Kreatur und Rune einmal pro Kampf; das Wirken kostet keine ATB.
const RUNEN := {
	"RUNE_CHARGE": {"stufe": 1, "de": "Rune des Stürmens", "kosten": {"wood": 1},
		"wirkung": "sofort_ziehen", "quelle": "[Daten]"},
	"RUNE_BERSERKER": {"stufe": 1, "de": "Rune der Berserkerwut", "kosten": {"ore": 1},
		"wirkung": "effekt", "effekt": "Berserker", "runden": 1, "quelle": "[Daten]"},
	"RUNE_EXORCISM": {"stufe": 2, "de": "Rune des Exorzismus", "kosten": {"sulfur": 1},
		"wirkung": "reinigung", "quelle": "[Daten]"},
	"RUNE_MAGIC_CONTROL": {"stufe": 2, "de": "Rune der Zauberkontrolle", "kosten": {"gem": 1},
		"wirkung": "effekt", "effekt": "Magiekontrolle", "runden": 3, "quelle": "[Daten]"},
	"RUNE_ELEMENTAL_IMMUNITY": {"stufe": 3, "de": "Rune der Elementaren Immunität", "kosten": {"mercury": 1},
		"wirkung": "effekt", "effekt": "Elementarimmunitaet", "runden": 3, "quelle": "[Daten]"},
	"RUNE_ETHEREALNESS": {"stufe": 3, "de": "Rune der Vergeistigung", "kosten": {"crystal": 1},
		"wirkung": "effekt", "effekt": "Aetherisch", "runden": 1, "quelle": "[Daten]"},
	"RUNE_RESURRECTION": {"stufe": 4, "de": "Rune der Auferstehung", "kosten": {"ore": 1, "gem": 1},
		"wirkung": "beleben", "anteil": 0.4, "quelle": "[Daten: ReviveSpellPercent 0.4]"},
	"RUNE_THUNDERCLAP": {"stufe": 4, "de": "Rune des Donnerschlags", "kosten": {"wood": 1, "mercury": 1},
		"wirkung": "betaeuben", "quelle": "[Daten]"},
	"RUNE_BATTLE_RAGE": {"stufe": 5, "de": "Rune der Kampfeslust", "kosten": {"ore": 1, "crystal": 1},
		"wirkung": "effekt", "effekt": "Kampfeswut", "runden": 3, "quelle": "[Daten]"},
	"RUNE_DRAGON_FORM": {"stufe": 5, "de": "Rune der Drachengestalt", "kosten": {"wood": 1, "sulfur": 1},
		"wirkung": "drachengestalt", "anteil": 0.5, "quelle": "[Daten: DragonFormSpellPercent 0.5]"},
}
## Welche Runenstufen eine Fertigkeitsstufe freigibt (keine/Einfach/Geübt/Meisterlich/Perfekt)
## **[Daten-Text: Skilltexte 3.1]**.
const RUNEN_STUFEN: Array[int] = [0, 2, 4, 5, 5]

## Blutrage: Schadensabsorption in **Prozent**, indiziert nach der **Meisterschaft der
## Blutrage** (ohne / Einfach / Geuebt / Meisterlich / Perfekt) -- **nicht** nach der
## Ragestufe des Stapels, wie der Port es bis K-370 rechnete. Der Feldname sagt es
## (`...PerHeroSkill`), und der Code belegt es:
##   `Konst::f_00bbb5a0` und `Konst::f_00bcae40` lesen `Absorption[i]` bei Wurzel + 0x4c0,
##   wobei `i` aus der Heldenkette `(**(held + 0x174))(0xac)` kommt -- Steckplatz 0x174 am
##   **Helden** ist die Meisterschaftsabfrage (auf 0..4 geklammert, Befund R54/R29 und
##   `50_exe_landkarte.md` 9.1), und 0xac = 172 ist `HERO_SKILL_DEMONIC_RAGE`
##   (`ausgabe/spiel/enums/hero_skill.txt`). Der Wert wird auf 0..100 geklemmt und durch
##   100 geteilt. Dass es der Absorptionsweg ist, zeigt der Aufrufer `Konst::f_00bc63b0`
##   mit den Protokolltexten "RP spend" und "Demonic Rage: damage reduced by ".
## [Daten: a2p1-data, Patch 3.1] [Exe: Konst::f_00bbb5a0 0x00bbb5a0,
## Konst::f_00bcae40 0x00bcae40; unbestaetigt] (K-370)
##
## Damit ist auch der fuenfte Wert erreichbar -- mit der Ragestufe 0..3 war er es nie.
## Die Werte stehen in `data/rassen.json`; die Vorgabe hier ist nur der Notnagel, wenn die
## Datei fehlt. **Stand 3.0 als Zitat:** 0/50/60/70/80 und Transfer 1100
## (`01_extracted/data/.../DefaultStats.xdb`); 3.1 ueberschreibt das
## (`01_extracted/a2p1-data/.../DefaultStats.xdb`).
const RAGE_ABSORPTION_VORGABE: Array = [0, 50, 55, 60, 65]
const RAGE_ABSORPTION_30: Array = [0, 50, 60, 70, 80]      ## Zitat, Stand 3.0
## Die Rage-Stufe eines Stapels sind drei Zaubereffekte; gefragt wird von oben nach unten, die
## höchste anliegende gewinnt **[Exe: FUN_00d5a280 0x00d5a280; unbestätigt, Befund R51]**.
## Index = Stufe. Wer die Effekte setzt und löscht, sagt der Befund nicht (Rules_Kampf.rage_pruefen).
const RAGE_EFFEKTE: Array[String] = ["", "SPELL_DEMON_RAGE_LEVEL_1", "SPELL_DEMON_RAGE_LEVEL_2", "SPELL_DEMON_RAGE_LEVEL_3"]
## Rageverlust beim Absorbieren: `Koeffizient × absorbierter Schaden / Hoechst-TP des
## Stapels`. Patch 3.1 fuehrt **1200**, der Stand 3.0 fuehrte 1100
## **[Daten: a2p1-data, Patch 3.1: HealthToRageTransferCoef 1200]** (K-370).
## Im Original liegt der Koeffizient bei Wurzel + 0x4cc, direkt hinter dem
## Absorptionsvektor, und wird in denselben zwei Funktionen als **Divisor** benutzt.
const RAGE_TRANSFER_VORGABE := 1200.0
const RAGE_TRANSFER_30 := 1100.0                           ## Zitat, Stand 3.0
## Rage-Boni je Kreatur und Ragestufe **[Fan-Messung: AoH ToE-Demo]** – in den Spieldaten stehen
## nur die Bonus*typen* (`Table_DemonRageBonusTypeInfo`), nicht ihre Werte je Kreatur. Erfasst sind
## die Kreaturen der Bastion, die `docs/mechanik/20_helden_skills.md` §4.8 nennt; Lindwürmer haben
## keine Rage. `tp`/`angriff`/`verteidigung`/`schaden`/`speed`/`initiative` sind Zuschläge,
## `faehigkeit` schaltet eine Kreaturenfähigkeit frei, `aus` schaltet eine ab.
const RAGE_BONI := {
	"Orcs/Goblin1": [{"tp": 1}, {"verteidigung": 3, "aus": ["ABILITY_TREACHERY"]}, {"aus": ["ABILITY_COWARDICE"], "faehigkeit": ["ABILITY_NO_ENEMY_RETALIATION"]}],
	"Orcs/Goblin2": [{"tp": 2}, {"angriff": 3}, {"faehigkeit": ["ABILITY_NO_ENEMY_RETALIATION"]}],
	"Orcs/Centaur1": [{"angriff": 6}, {"initiative": 2}, {"faehigkeit": ["ABILITY_NO_RANGE_PENALTY"]}],
	"Orcs/Centaur2": [{"angriff": 6}, {"initiative": 2}, {"faehigkeit": ["ABILITY_NO_RANGE_PENALTY"]}],
	"Orcs/Orc1": [{"speed": 1, "tp": 5}, {"schaden": 3}, {"faehigkeit": ["ABILITY_BASH"]}],
	"Orcs/Orc2": [{"speed": 1, "tp": 5}, {"schaden": 3}, {"faehigkeit": ["ABILITY_BASH"]}],
	"Orcs/Shaman1": [{"initiative": 2}, {"tp": 7}, {"verteidigung": 15}],
	"Orcs/Shaman2": [{"initiative": 2}, {"tp": 7}, {"verteidigung": 15}],
	"Orcs/OrcChief1": [{"speed": 1, "angriff": 2}, {"tp": 10}, {"faehigkeit": ["ABILITY_DOUBLE_ATTACK"]}],
	"Orcs/OrcChief2": [{"speed": 1, "angriff": 2}, {"tp": 10}, {"faehigkeit": ["ABILITY_DOUBLE_ATTACK"]}],
	"Orcs/Cyclop1": [{"schaden": 5}, {"faehigkeit": ["ABILITY_FEAR_ATTACK"]}, {"faehigkeit": ["ABILITY_FEAR_ATTACK"]}],
	"Orcs/Cyclop2": [{"schaden": 5}, {"faehigkeit": ["ABILITY_FEAR_ATTACK"]}, {"faehigkeit": ["ABILITY_FEAR_ATTACK"]}],
}
## Kreaturen ohne Rage **[Fan-Messung: AoH]**.
const RAGE_OHNE := ["Orcs/Wyvern1", "Orcs/Wyvern2"]

const JsonDatei := preload("res://rules/json_datei.gd")   # T-952: der eine Leser, schreibgeschützt
static var _daten: Dictionary = {}


## Die Spieldaten (einmal geladen). Fehlt die Datei, bleiben alle Wirkungen aus.
static func daten() -> Dictionary:
	if _daten.is_empty():
		_daten = JsonDatei.woerterbuch(DATEN_PFAD)
		if _daten.is_empty(): _daten = {"_fehlt": true}
	return _daten


static func zahl(block: String, feld: String, vorgabe: float) -> float:
	var b = daten().get(block, {})
	if not (b is Dictionary): return vorgabe
	return float(b.get(feld, vorgabe))


## Wie `zahl`, nur fuer **Listenfelder**: der Absorptionsvektor ist eine Liste, und `zahl`
## kann nur Zahlen (K-370).
static func liste(block: String, feld: String, vorgabe: Array) -> Array:
	var b = daten().get(block, {})
	if not (b is Dictionary): return vorgabe
	var v = b.get(feld, null)
	return Array(v) if v is Array else vorgabe


# ============================================================ Zugang
## Rassenfertigkeit des Helden ("" = keine, z. B. neutrale Armee).
static func fertigkeit(held) -> String:
	if held == null: return ""
	return str(RASSENFERTIGKEIT.get(Rules_Held.von(held).klasse, ""))


## Meisterschaft der Rassenfertigkeit: 0 keine, 1 Einfach, 2 Geübt, 3 Meisterlich, 4 Perfekt.
## Perfekt (Ultimate) kommt über die Absolute Fähigkeit oder das Amulett der Perfekten Beherrschung
## (`ultimate` bzw. `amulett_beherrschung` am Helden) und geht über Meisterlich hinaus.
static func stufe(held) -> int:
	var id := fertigkeit(held)
	if id == "": return 0
	var hs := Rules_Held.von(held)
	var s := hs.meisterschaft(id)
	if s <= 0: return 0
	if hs.ultimate or hs.amulett_beherrschung:
		return 4
	return mini(s, 3)


static func hat_perk(held, perk_id: String) -> bool:
	if held == null: return false
	return Rules_Held.von(held).hat_talent(perk_id)


# ============================================================ Zuflucht: Gegenschlag
## Aufschlag auf den Schaden einer **Vergeltung** der eigenen Truppen, in Prozent
## (5/10/20/25 % je Stufe) **[Daten: Training.*DamageBonus; Exe: Regeln::Schaden_AngriffVerteidigung 0x00bc99f0;
## bestätigt: Emulation (r28_ritterblock, R-998)]**. Das Original wendet den Bonus als eigenen Faktor an (geklammert auf
## 0..10); `Rules_Kampf` addiert ihn zu den übrigen Prozentaufschlägen -- allein gleich, zusammen mit anderen Aufschlägen
## (Nebelschleier, Vergessen) kann der Port abweichen.
static func gegenwehr_pct(held) -> int:
	if fertigkeit(held) != "HERO_SKILL_TRAINING": return 0
	var s := stufe(held)
	if s <= 0: return 0
	var t = daten().get("training", {})
	var felder := ["BasicDamageBonus", "AdvancedDamageBonus", "ExpertDamageBonus", "ExtraExpertDamageBonus"]
	var vorgaben := [0.05, 0.1, 0.2, 0.25]
	var w: float = float((t as Dictionary).get(felder[s - 1], vorgaben[s - 1])) if t is Dictionary else float(vorgaben[s - 1])
	return int(round(w * 100.0))


# ============================================================ Sylvan: Rächer
## Erzfeinde des Helden: Liste von Kreaturenschlüsseln (`hero.erzfeinde`, gewählt in der Gilde der
## Rächer – außerhalb des Kampfes). Mehr als die Stufe erlaubt zählen nicht.
static func erzfeinde(held) -> Array:
	if fertigkeit(held) != "HERO_SKILL_AVENGER": return []
	var liste := Rules_Held.von(held).erzfeinde_lesen()
	var grenze: int = int(RAECHER_ERZFEINDE[clampi(stufe(held), 0, 4)])
	return (liste as Array).slice(0, grenze)


## Ist diese Kreatur ein Erzfeind? Die Basiskreatur bringt beide Aufwertungen mit
## **[Daten-Text]**: verglichen wird über `BaseCreature` bzw. den Schlüsselstamm.
static func ist_erzfeind(held, def_key: String, def_daten: Dictionary = {}) -> bool:
	var liste := erzfeinde(held)
	if liste.is_empty() or def_key == "": return false
	if liste.has(def_key): return true
	var basis := str(def_daten.get("BaseCreature", ""))
	if basis != "":
		var kurz := basis.replace("CREATURE_", "").replace("_", "").to_lower()
		for k in liste:
			if str(k).get_file().replace("_", "").to_lower() == kurz: return true
	return false


## Chance auf den kritischen Treffer gegen einen Erzfeind (0…1).
static func raecher_chance(held) -> float:
	if fertigkeit(held) != "HERO_SKILL_AVENGER" or stufe(held) <= 0: return 0.0
	var c := RAECHER_CHANCE
	for p in RAECHER_PERKS:
		if hat_perk(held, p): c += RAECHER_PERK_CHANCE
	return c


# ============================================================ Akademie: Artefaktschmied
## Wie viele Effekte ein selbst geschmiedetes Mini-Artefakt tragen darf (1/2/3) **[Daten-Text]**;
## Perfekt halbiert nur die Kosten. Die Wirkung im Kampf tragen die Artefakte selbst
## (`Rules_Artifacts` → `hero_effective`), nicht diese Fertigkeit.
static func mini_artefakt_effekte(held) -> int:
	if fertigkeit(held) != "HERO_SKILL_ARTIFICIER": return 0
	return clampi(stufe(held), 0, 3)


static func mini_artefakt_kosten_faktor(held) -> float:
	return 0.5 if (fertigkeit(held) == "HERO_SKILL_ARTIFICIER" and stufe(held) >= 4) else 1.0


# ============================================================ Dungeon: Unwiderstehliche Magie
## Anteil des Zauberschadens, der gegen eine magiegeschützte Kreatur ankommt (0 = nichts).
static func magieschutz_anteil(held) -> float:
	if fertigkeit(held) != "HERO_SKILL_INVOCATION": return 0.0
	return MAGIESCHUTZ_ANTEIL[clampi(stufe(held), 0, 4)]


## Elementarketten-Zuschlag in Prozent auf Angriffe und Zauber: der Zuschlagsteil des Faktors
## aus R71 (siehe oben), `(0,1 · Meisterschaft + 0,1 · Altäre) × 100`. Die Meisterschaft zählt
## 0 bis 4 wie im Original (T-380).
static func elementarkette_pct(held, altaere: int = 0) -> int:
	if fertigkeit(held) != "HERO_SKILL_INVOCATION": return 0
	# K-997: ohne Elementarsicht keine Kette [Exe: Konst::f_00c4a3d0 -- Rasse 6 und HERO_SKILL_ELEMENTAL_VISION]
	if not hat_perk(held, "HERO_SKILL_ELEMENTAL_VISION"): return 0
	var s := clampi(stufe(held), 0, 4)
	if s <= 0: return 0
	var je_stufe: float = zahl("unwiderstehlich", "ElementalChainBonusPerInvocationTrained", 0.1)
	var je_altar: float = zahl("unwiderstehlich", "ElementalChainBonusPerAltarOfChaos", 0.1)
	var pct := int(round((je_stufe * s + je_altar * altaere) * 100.0))
	# Wut der Elemente (R-100): Elementarketten richten doppelten Schaden an [Daten-Text].
	if hat_perk(held, "HERO_SKILL_ABSOLUTE_CHAINS"): pct *= int(Rules_Skills.zahl("HERO_SKILL_ABSOLUTE_CHAINS", "faktor", 2.0))
	return pct


## K-997: Elementmarken (0 keine, 1 Luft, 2 Feuer, 3 Wasser, 4 Erde [Exe: FUN_00c4a150]). Die Kette greift nur zwischen
## Gegenelementen, Luft↔Erde und Feuer↔Wasser, und nie mit 0 [Exe: Konst::f_00c4a3d0].
const ELEMENT_NR := {"ELEMENT_AIR": 1, "ELEMENT_FIRE": 2, "ELEMENT_WATER": 3, "ELEMENT_EARTH": 4,
	"AIR": 1, "FIRE": 2, "WATER": 3, "EARTH": 4}
const ELEMENT_GEGEN := {1: 4, 4: 1, 2: 3, 3: 2}
## Die zweite und dritte Wahl des Wurfs [Exe: Tabellen 0xfcb3dc und 0xfcb3f0].
const ELEMENT_TAUSCH_A := {1: 2, 2: 1, 3: 4, 4: 3}
const ELEMENT_TAUSCH_B := {1: 3, 2: 4, 3: 1, 4: 2}

static func element_nr(name) -> int:
	return int(ELEMENT_NR.get(str(name), 0))

## Die Marke einer Kreaturart in einer Woche: Grundelement `MagicElement.First` [Daten], dann der Wurf 0..100 --
## unter 50 bleibt es, 50–74 Tabelle A, ab 75 Tabelle B [Exe: FUN_00c92970, FUN_00c92a40]. Die Saat ist im Original
## die der Welt, die Woche und die Kreatur; der Port nimmt die Karte als Saat [Annahme]. Das Original würfelt einmal nach,
## wenn die neue Marke der alten gleicht -- das fehlt hier [Annahme: ohne Nachwurf].
static func kreatur_element(key: String, daten: Dictionary, woche_nr: int, saat: int) -> int:
	var me = daten.get("MagicElement", {})
	var grund := element_nr((me as Dictionary).get("First", "")) if me is Dictionary else 0
	if grund == 0: return 0
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([saat, woche_nr, key])
	var r := rng.randi_range(0, 100)
	if r < 50: return grund
	if r < 75: return int(ELEMENT_TAUSCH_A[grund])
	return int(ELEMENT_TAUSCH_B[grund])

## Wirkt die Kette von Element `angriff` auf Marke `ziel`?
static func kette_greift(angriff: int, ziel: int) -> bool:
	return angriff != 0 and ziel != 0 and int(ELEMENT_GEGEN.get(angriff, -1)) == ziel


# ============================================================ Nekropolis: Nekromantie
## Erweckungsquote in Prozent: 10 + 10 je Stufe (`RaisePercentBase`, `RaisePercentPerSkillLevel`),
## dazu Herr der Untoten +5, Knochensäulen +10 je Gebäude, Gral +50, Amulett +10 **[Daten]**.
static func nekromantie_pct(held, verstaerker: int = 0, gral: bool = false) -> int:
	var s := stufe(held) if fertigkeit(held) == "HERO_SKILL_NECROMANCY" else 0
	# R-510: MakeHeroNecromancer des Kartenskripts -- Nekromantie dieser Stufe ohne die Fertigkeit [Daten: 51_skript_api]
	if held is Dictionary: s = maxi(s, int(held.get("nekromant_stufe", 0)))
	if s <= 0: return 0
	var p := zahl("nekromantie", "RaisePercentBase", 10.0) + zahl("nekromantie", "RaisePercentPerSkillLevel", 10.0) * s
	if hat_perk(held, "HERO_SKILL_LORD_OF_UNDEAD"): p += zahl("nekromantie", "LordOfUndeadBonus", 5.0)
	p += verstaerker * zahl("nekromantie", "NecromancyAmplifierBonus", 10.0)
	if gral: p += zahl("nekromantie", "GrailBonus", 50.0)
	if bool(held.get("amulett_nekromantie", false)): p += zahl("nekromantie", "NecroPendantBonus", 10.0)
	# R-725: Satz der Todesumarmung ab vier Teilen +20 [Exe: Konst::f_00c77850, Konst+0x119c]
	if int(Rules_Artifacts.set_counts(held).get("death_embrace", 0)) >= 4: p += TODESUMARMUNG_QUOTE
	return int(round(p))

const TODESUMARMUNG_QUOTE := 20.0
const TODESUMARMUNG_RABATT := 25.0


## Untotentyp für eine gefallene Kreatur (`TransformTable`, 134 Zeilen) **[Daten]**.
## `creature_id` darf die CREATURE_-Kennung sein oder das `_id` aus `creatures.json` ("Peasant");
## `key` ist der Kreaturenschlüssel ("Inferno/Cerberius"), wenn der Aufrufer ihn kennt.
##
## Reihenfolge seit T-240: Kennung direkt, dann der Schlüssel über `Rules_Kreaturkennung`
## rückwärts, erst danach der Namensvergleich. Der allein verfehlte die Kreaturen, deren Datei
## anders heißt als ihre Kennung — `Cerberius` ist `CREATURE_CERBERI`, `Centaur2` ist
## `CREATURE_CENTAUR_NOMAD` — und die fielen still aus der Erweckung (00_stolpersteine.md 20.1).
static func untotentyp(creature_id: String, key: String = "") -> String:
	var tabelle = daten().get("untotentyp", {})
	if not (tabelle is Dictionary) or (creature_id == "" and key == ""): return ""
	if (tabelle as Dictionary).has(creature_id): return str(tabelle[creature_id])
	var aus_schluessel := Kreaturkennung.kennung(key) if key != "" else ""
	if aus_schluessel != "" and (tabelle as Dictionary).has(aus_schluessel):
		return str(tabelle[aus_schluessel])
	if creature_id == "": return ""
	var want := creature_id.replace("CREATURE_", "").replace("_", "").to_lower()
	for tot in (tabelle as Dictionary):
		if str(tot).replace("CREATURE_", "").replace("_", "").to_lower() == want:
			return str(tabelle[tot])
	return ""


# ------------------------------------------------ Dunkle Energie (ToE 3.1, K-250)
## In ToE 3.1 erweckt nicht mehr die Quote allein, sondern ein **Vorrat**: die Dunkle
## Energie. Sie gehoert dem Spieler (allen Helden gemeinsam) und wird zu Wochenbeginn
## zurueckgesetzt.
##
##   `Pool = EnergyBase + Heldenbonus + EnergyPerNecromancyAmplifier x Knochensaeulen
##           + EnergyForGrailBuilding x Gral`   (200 / 150 / 150) **[Daten: rassen.json]**
##
## Der **Heldenbonus** stand in der Doku nur als Tabelle mit dem Hinweis `Nival_runden[...]`
## -- die Rundungsart war offen. Nachgerechnet gegen alle 24 Stuetzwerte der Tabelle
## (`50_offene_fragen_geklaert.md` S. 292): **Abrunden** trifft 24 von 24, kaufmaennisches
## Runden nur 16 von 24 (es liegt an acht Stellen um genau 1 zu hoch, z. B. Stufe 1/Level 10:
## 10 statt 9). Damit ist die Rundungsart belegt und nicht mehr geraten (K-250).
##
##   `Heldenbonus = floor(Stufe x (L - 5)^1,4)` fuer L > 6, sonst die Stufe selbst (1..4)
##   **[Fan-Messung: AoH-Tabelle; Rundung in K-250 gegen die Tabelle bestimmt]**
static func nekromantie_heldenbonus(held) -> int:
	var st := stufe(held)
	if st <= 0: return 0
	var l := Rules_Held.von(held).level if held != null else 1
	if l <= 6: return st
	return int(floor(float(st) * pow(float(l - 5), 1.4)))


## Der Vorrat eines Spielers. `verstaerker` = Knochensaeulen, `gral` = Gralsbau.
static func dunkle_energie_pool(held, verstaerker: int = 0, gral: bool = false) -> float:
	if held == null or fertigkeit(held) != "HERO_SKILL_NECROMANCY": return 0.0
	var p := zahl("nekromantie", "EnergyBase", 200.0)
	p += float(nekromantie_heldenbonus(held))
	p += zahl("nekromantie", "EnergyPerNecromancyAmplifier", 150.0) * float(maxi(0, verstaerker))
	if gral: p += zahl("nekromantie", "EnergyForGrailBuilding", 150.0)
	return p


## R-310: Die Gebäude, die den Vorrat füllen. Je Knochensäule einer eigenen Stadt 150, dazu der Gral der Nekropolis
## (Grabmal der Verlorenen) 150 [Daten: towns.json, rassen.json; Daten-Text: die Knochensäule „stellt ihnen weitere 150
## Punkte Dunkelenergie zur Verfügung (zusätzlich für jede Stadt)“, das Grabmal „versorgt sie mit zusätzlichen 150 Punkten
## Dunkelmagie“].
const KNOCHENSAEULE := "NecromancyAmplifier"
const GRAL_NEKROPOLIS := "ObeliskOfConfinedSouls"


## R-310: Der Wochenvorrat eines SPIELERS: EnergyBase einmal, dazu der Heldenbonus jedes seiner Helden -- wer keine
## Nekromantie hat, trägt nichts bei --, je Knochensäule 150 und der Gral 150 [Daten: rassen.json]. Ohne einen einzigen
## Nekromanten gibt es keinen Vorrat, wie bei `dunkle_energie_pool` für einen Helden ohne Nekromantie.
static func dunkle_energie_woche(helden: Array, verstaerker: int = 0, gral: bool = false) -> float:
	var nekromanten := 0
	var bonus := 0
	for h in helden:
		if h is Dictionary and fertigkeit(h) == "HERO_SKILL_NECROMANCY":
			nekromanten += 1
			bonus += nekromantie_heldenbonus(h)
	if nekromanten == 0: return 0.0
	var p := zahl("nekromantie", "EnergyBase", 200.0) + float(bonus)
	p += zahl("nekromantie", "EnergyPerNecromancyAmplifier", 150.0) * float(maxi(0, verstaerker))
	if gral: p += zahl("nekromantie", "EnergyForGrailBuilding", 150.0)
	return p


## Was eine erweckte Kreatur an Energie kostet: `Staerke / CreaturePowerPointsForOneEnergy`
## (25) **[Daten]**, und zwar **ganzzahlig** (R-390): ein Skelett (Stärke 54, rechnerisch 2,16) kostet im Original 2
## Punkte, ein Skelettschütze (84, 3,36) 3 [Messung Original 3.1, I-430: 12 Skelette 24 Punkte, 200 -> 176; 6
## Skelettschützen 18 Punkte, 201 -> 183]. Beide Messpunkte liegen unter ,5 und entscheiden es nicht; das Original schneidet ab
## [Exe: FUN_00c77270; bestätigt: Emulation (r114_nekromantie, R-998) -- das +0,5f trifft den schon ganzzahligen Quotienten].
## Das Amulett der Nekromantie senkt die **Kosten**
## um 10 % (`NecroPendant_CreatureCostDisountPercents`) -- nicht die Quote --, vor dem Abschneiden [Annahme].
## Die Formel steht in FUN_00c77270 (R-725, s. u.); R72 hatte sie im Dekompilat nicht erreicht.
static func energie_kosten(power: float, held = null) -> float:
	# R-725 [Exe: FUN_00c77270; bestätigt: Emulation (r114_nekromantie, 696 Fälle, R-998)]: Rabatt = Amulett 10 + Satz der Todesumarmung (ab 4 Teilen) 25, höchstens 100;
	# je Kreatur max(1, trunc(Stärke·(100 − Rabatt) / (25·100))) -- abgeschnitten, mindestens 1. Deckt die Messung I-430
	# (Skelett 54 -> 2, Skelettschütze 84 -> 3). Außerhalb der Spieldaten rechnet das Original Stärke·(100 − Rabatt) in 32 Bit
	# (Überlauf ab Stärke 21 474 837 ohne Rabatt, dann gilt max(1, …)), der Port in Gleitkomma (beobachtet in r114_nekromantie).
	var teiler := zahl("nekromantie", "CreaturePowerPointsForOneEnergy", 25.0)
	if teiler <= 0.0: return 0.0
	var rabatt := 0.0
	if held != null and bool(held.get("amulett_nekromantie", false)):
		rabatt += zahl("nekromantie", "NecroPendant_CreatureCostDisountPercents", 10.0)
	if held != null and int(Rules_Artifacts.set_counts(held).get("death_embrace", 0)) >= 4: rabatt += TODESUMARMUNG_RABATT
	rabatt = minf(100.0, rabatt)
	return float(maxi(1, int(power * (100.0 - rabatt) / (teiler * 100.0))))


## Erweckung nach dem Kampf: `gefallene` = [{key, id, anzahl, tp_je, untot, mechanisch, elementar, goettlich}]
## der **gegnerischen** Verluste. Liefert {kreatur_id, anzahl, tp} – `kreatur_id` ist die
## CREATURE_-Kennung des Untoten, die der Aufrufer über `creatures.json` auflöst.
##
## Formel §4.5: `TP_erweckt = Σ TP der getöteten lebenden Gegner × Quote`; Anzahl
## `= floor(TP_erweckt / TP des Untoten)`, gedeckelt auf die Zahl der getöteten Kreaturen
## **[Fan-Messung: AoH]**. Untote, Mechanische, Elementare und Göttliche zählen nicht.
##
## **K-250:** liefert der Aufrufer `power_von` (Stärke der erweckten Kreatur), gilt zusätzlich
## die **Dunkle Energie** von ToE 3.1: die Zahl ist dann auch durch den Vorrat gedeckelt, und
## die Rückgabe nennt `kosten_je`, `energie_gesamt`, `energie_verbraucht`, `energie_uebrig`.
## Ohne `power_von` bleibt alles wie zuvor -- die Aufrufer in `scripts/` (combat.gd,
## map_view.gd) gehören anderen Aufgaben und laufen unverändert weiter.
## `energie` < 0 heißt: den Vorrat selbst rechnen (`dunkle_energie_pool`).
static func erweckung(held, gefallene: Array, untot_tp: Callable, verstaerker: int = 0,
		gral: bool = false, power_von: Callable = Callable(), energie: float = -1.0) -> Dictionary:
	# R-725 [Exe: Konst::f_00c77b80; bestätigt: Emulation (r114_nekromantie, 5120 Fälle, R-998); Kampf::f_00bada90 unbestätigt]:
	# je Eintrag der Verlustliste des Verlierers
	#   t = trunc(Quote · TP_tot · Gefallene / 100),  erweckt = min(Gefallene, trunc(t / TP_neu)),
	# Untotentyp aus der TransformTable -- wer dort fehlt, ersteht nicht (keine Merkmalsprüfung). Gleiche Typen werden
	# zusammengelegt, mehrere Typen je Kampf. Die Dunkle Energie deckelt jeden Stapel für sich [Annahme: das Original
	# bietet an und bucht erst beim Aufnehmen, Rules_Handlungen.erwecken deckelt dann mit dem Rest].
	# Außerhalb der Spieldaten (beobachtet in r114_nekromantie) unterscheidet sich das Original: Es erweckt nur, wenn die
	# Zielkreatur CreatureTown == TOWN_NECROMANCY trägt (Datensatz +0x98 == 7; alle Ziele der TransformTable aus 3.1 tun das,
	# der Port prüft es nicht), rechnet Quote · TP · Gefallene in 32 Bit (Überlauf ab 57 267 Gefallenen bei 150 % und 250 TP:
	# Original 0, Port = Gefallene) und bricht bei TP_neu = 0 ab (der Port überspringt den Eintrag).
	var pct := nekromantie_pct(held, verstaerker, gral)
	if pct <= 0 or gefallene.is_empty(): return {}
	var je_typ := {}
	var reihe: Array = []
	var tp_summe := 0
	for g in gefallene:
		if not (g is Dictionary): continue
		var anzahl := int(g.get("anzahl", 0))
		if anzahl <= 0: continue
		var typ := untotentyp(str(g.get("id", "")), str(g.get("key", "")))
		if typ == "": continue
		var tp_neu := int(untot_tp.call(typ))
		if tp_neu <= 0: continue
		var t := int(float(pct) * float(int(g.get("tp_je", 0))) * float(anzahl) / 100.0)
		var n := mini(anzahl, t / tp_neu)
		if n < 1: continue
		tp_summe += t
		if not je_typ.has(typ): reihe.append(typ)
		je_typ[typ] = int(je_typ.get(typ, 0)) + n
	if reihe.is_empty(): return {}
	var vorrat: float = -1.0
	if power_von.is_valid(): vorrat = energie if energie >= 0.0 else dunkle_energie_pool(held, verstaerker, gral)
	var stapel: Array = []
	var angebot_kosten := 0.0
	for typ in reihe:
		var e := {"kreatur_id": str(typ), "anzahl": int(je_typ[typ])}
		if power_von.is_valid():
			var kosten := energie_kosten(float(power_von.call(typ)), held)
			e["kosten_je"] = kosten
			if kosten > 0.0: e["anzahl"] = mini(int(e.anzahl), int(floor(vorrat / kosten)))
			if int(e.anzahl) <= 0: continue
			angebot_kosten += float(e.anzahl) * kosten
		stapel.append(e)
	if stapel.is_empty(): return {}
	var aus := {"kreatur_id": str(stapel[0].kreatur_id), "anzahl": int(stapel[0].anzahl), "tp": tp_summe, "quote": pct,
		"stapel": stapel}
	if power_von.is_valid():
		aus["kosten_je"] = float(stapel[0].get("kosten_je", 0.0))
		aus["energie_gesamt"] = vorrat
		aus["energie_verbraucht"] = float(stapel[0].anzahl) * float(stapel[0].get("kosten_je", 0.0))
		aus["energie_uebrig"] = maxf(0.0, vorrat - angebot_kosten)
	return aus


# ============================================================ Inferno: Herbeirufung
## Anteil des Stapels, der als Verstärkung erscheint (0 = keine Herbeirufung): Grundanteil Portion[Stufe−1] **[Daten]**
## plus die Zuschläge Portalmeister +0,2, Portalschwemme +1,0 × Grundanteil (sie verdoppelt nur den Grundanteil, nicht
## die übrigen Zuschläge), Chaosportale +0,1 je Gebäude, Portalhüter +0,01 je Heldenstufe; das Set „Wille Urgashs“
## (2 Teile) multipliziert die Summe der Zuschläge mit 1 + 25/100, der Grundanteil bleibt. Gerechnet in float32 zur
## Null in der Reihenfolge des Originals, der Gesamtanteil auf [0, 1000] geklemmt [Exe: Konst::f_00d5d1c0 0x00d5d1c0;
## bestätigt: Emulation (r85_chaosportale, 15 178 Fälle, R-993)]. Das Original klammert jede Konstante auf [-1, 1000];
## mit den Datenwerten wirkungslos, hier weggelassen. Satz 10 des Originals = `urgash` in data/artifacts.json [Daten:
## beschreibung_klasse „2|Demonlord“ +25 % Herbeirufung; DefaultStats Demonic_2DemonLord_GatingBonusPercents = 25].
## Der Höllenwebstuhl heißt im deutschen Spiel „Chaosportale“; sein Text „beschleunigen die Herbeirufung um 10 %“
## meint den Anteil, nicht die Zeitleiste: Die Anteilsrechnung liest InfernalLoomPortionBonus zusammen mit einem
## Gebäudezähler („Infernal Looms bonus = … buildings“) [Exe: Konst::f_00d5d1c0 0x00d5d1c0, 40_regelfunde.md R85;
## bestätigt: Emulation (r85_chaosportale, 15 178 Fälle, R-993)]. `webstuehle` = Zahl der Chaosportale des Spielers;
## der Kampf reicht sie über `webstuehle_der_seite` durch (K-650). Was „Gebäude aller Städte“ zählt, ist offen.
const URGASH_GATING_PROZENT := 25.0   ## Demonic_2DemonLord_GatingBonusPercents [Daten: DefaultStats.xdb a2p1 Z. 6001]
static func gating_anteil(held, glueck: int = 0, webstuehle: int = 0, kritisch := false) -> float:
	if fertigkeit(held) != "HERO_SKILL_GATING": return 0.0
	var s := stufe(held)
	if s <= 0: return 0.0
	var g = daten().get("gating", {})
	var liste = (g as Dictionary).get("PortionOfSummonedByGatingLevel", [0.3, 0.35, 0.4, 0.45]) if g is Dictionary else [0.3, 0.35, 0.4, 0.45]
	var basis := F.naechst(float(liste[clampi(s - 1, 0, liste.size() - 1)]))
	# R-993: Zuschläge in float32 zur Null aufsummiert, Reihenfolge wie Konst::f_00d5d1c0 (Portalmeister, Schwemme,
	# Chaosportale, Portalhüter, Set) [Exe: Konst::f_00d5d1c0 0x00d5d1c0; bestätigt: Emulation (r85_chaosportale, R-993)]
	var summe := 0.0
	if hat_perk(held, "HERO_SKILL_GATING_MASTERY"): summe = F.naechst(zahl("gating", "GatingMasteryPortionBonus", 0.2))
	if kritisch: summe = F.add(F.mul(F.naechst(zahl("gating", "CriticalGatingPortionBonus", 1.0)), basis), summe)
	summe = F.add(F.mul(float(webstuehle), F.naechst(zahl("gating", "InfernalLoomPortionBonus", 0.1))), summe)
	# Portalhüter (Biara, Nymus; R-130): +0,01 je Heldenstufe. Vorher fragte die Zeile
	# `spec_id == "Gatekeeper"` -- das Laufzeitfeld heißt `specialization`, die Kennung
	# `GateKeeper` (data/heroes.json); die Zeile traf nie. Das Original nimmt die Heldenstufe direkt (R-993).
	if Rules_Held.von(held).spezialisierung_mit_rueckfall("spec_id") == "GateKeeper":
		summe = F.add(F.mul(float(Rules_Held.von(held).level),
			F.naechst(zahl("gating", "GatekeeperHeroSpecPerLevelPortionBonus", 0.01))), summe)
	if Rules_Artifacts.satz(held, "urgash") >= 2:
		summe = F.mul(F.add(F.mul(URGASH_GATING_PROZENT, F.naechst(0.01)), 1.0), summe)
	return clampf(F.add(summe, basis), 0.0, 1000.0)


## Chance der Portalschwemme (Kritische Herbeirufung) in ganzen Prozent: 10 % + 5 % je Glückspunkt, negatives Glück
## zählt als 0 **[Daten]**, in float32 zur Null gerechnet, dann ×100 abgeschnitten und auf [0, 100] geklemmt -- 14 bei
## Glück 1, 24 bei Glück 3, ab Glück 19 gedeckelt bei 100 [Exe: Konst::f_00d5d1c0 0x00d5d3cd–0x00d5d4b2; bestätigt:
## Emulation (r85_chaosportale, R-993)]. Gewürfelt wird mit FaehigkeitWurf: Chance ≥ 100 immer, sonst
## Rand(0,100) < Chance (R12; Aufrufer rules/kampf.gd gating). R-993: liefert seit der Angleichung eine ganze Zahl
## (vorher die Wahrscheinlichkeit 0..1 als float).
static func gating_kritisch_chance(held, glueck: int) -> int:
	if not hat_perk(held, "HERO_SKILL_CRITICAL_GATING"): return 0
	var c := F.naechst(zahl("gating", "CriticalGatingConstantProb", 0.1))
	if glueck > 0:
		c = F.add(F.mul(float(glueck), F.naechst(zahl("gating", "CriticalGatingPerLuckPointProb", 0.05))), c)
	return int(clampf(F.mul(c, 100.0), 0.0, 100.0))


## Höchste Kreaturenstufe, die herbeirufen darf: 1–2 / 1–4 / alle außer Teufel / alle
## **[Daten-Text]**. Der Teufel (Stufe 7) bleibt auf Meisterlich ausgeschlossen.
static func gating_erlaubt(held, tier: int, ist_teufel := false) -> bool:
	if fertigkeit(held) != "HERO_SKILL_GATING": return false
	var s := stufe(held)
	if s <= 0: return false
	if s == 1: return tier <= 2
	if s == 2: return tier <= 4
	if s == 3: return not ist_teufel
	return true


## ATB des Rufers nach der Herbeirufung (Flinkes Portal lässt mehr übrig) **[Daten]**.
static func gating_rufer_atb(held) -> float:
	if hat_perk(held, "HERO_SKILL_QUICK_GATING"): return zahl("gating", "QuickGatingStartATB", 0.75)
	return zahl("gating", "CallerStartATB", 0.5)


static func gating_gerufen_atb(held) -> float:
	if hat_perk(held, "HERO_SKILL_ABSOLUTE_GATING"): return 1.0     # Urgashs Ruf: sofortiges Erscheinen [Daten-Text]
	return zahl("gating", "GatedStartATB", 0.0)


# ============================================================ Festung: Runenkunde
## Runen, die der Held im Kampf einsetzen kann: gelernt **und** von der Runenkunde-Stufe erlaubt (R-470).
##
## Runen lernt der Held wie Zauber -- im Runenschrein seiner Stadt oder am Magmaschrein der Karte, nicht
## mit der Fertigkeit [Fan-Messung: eigene Probe S-440, keine Heldendatei der Zwerge enthält Runen]. Das Feld
## `runen` am Helden führt die gelernten. Fehlt es (Spielstand vor R-470, Duellhelden, Regeltests), gilt die
## alte Regel: alle Runen, die die Stufe erlaubt [Annahme: Übergang, damit alte Stände keine Runen verlieren].
static func runen(held) -> Array:
	var grenze := runen_grenze(held)
	if grenze <= 0: return []
	# Ohne Eintrag `runen` die alte Regel (siehe oben) -- deshalb die Frage nach dem Schlüssel, nicht nach dem Inhalt.
	var hat_runen: bool = held is Dictionary and Rules_Held.von(held).runen_gefuehrt()
	var gelernt: Array = Rules_Held.von(held).runen_lesen() if hat_runen else []
	var aus: Array = []
	for id in RUNEN:
		if int(RUNEN[id]["stufe"]) > grenze: continue
		if hat_runen and not gelernt.has(id): continue
		aus.append(id)
	aus.sort()
	return aus


## Höchster Runenkreis, den die Runenkunde-Stufe erlaubt (0 = keine Runenkunde).
static func runen_grenze(held) -> int:
	if held == null or fertigkeit(held) != "HERO_SKILL_RUNELORE": return 0
	var s := stufe(held)
	return int(RUNEN_STUFEN[clampi(s, 0, 4)]) if s > 0 else 0


## K-912: Die Reihenfolge der Knöpfe auf der Runenleiste des Originals: nach der Zaubernummer (SPELL_RUNE_OF_CHARGE 249 bis
## SPELL_RUNE_OF_DRAGONFORM 258), **nicht** nach dem Runenkreis: Stürmen, Berserkerwut, Zauberkontrolle, Exorzismus, Elementare
## Immunität, Donnerschlag, Kampfeslust, Vergeistigung, Auferstehung, Drachengestalt **[Messung am Original, 27.10.2026: Svea
## (Runenmagier), alle zehn Runen gelernt, Tooltip jedes Knopfes gelesen; Daten: enums/spell.txt 249–258]**. `runen()` bleibt
## alphabetisch: `Rules_Kampf.rune_einsetzen` (Protokolle vor U-917) nimmt die erste freie Rune in dieser Reihenfolge.
const RUNEN_LEISTE: Array[String] = ["RUNE_CHARGE", "RUNE_BERSERKER", "RUNE_MAGIC_CONTROL", "RUNE_EXORCISM",
	"RUNE_ELEMENTAL_IMMUNITY", "RUNE_THUNDERCLAP", "RUNE_BATTLE_RAGE", "RUNE_ETHEREALNESS", "RUNE_RESURRECTION", "RUNE_DRAGON_FORM"]


## K-912: Die gelernten Runen in der Reihenfolge der Leiste des Originals (`RUNEN_LEISTE`).
static func runen_leiste(held) -> Array:
	var gelernt: Array = runen(held)
	var aus: Array = []
	for id in RUNEN_LEISTE:
		if gelernt.has(id): aus.append(id)
	return aus


## Die beiden Runen eines Runenkreises (1–5), sortiert.
static func runen_des_kreises(kreis: int) -> Array:
	var aus: Array = []
	for id in RUNEN:
		if int(RUNEN[id]["stufe"]) == kreis: aus.append(id)
	aus.sort()
	return aus


## Darf der Held diese Rune lernen? Nur mit Runenkunde, und nur bis zum Kreis, den seine Stufe erlaubt
## **[Annahme bis S-450: ob der Schrein auch höhere Kreise lehrt, ist am Original nicht gemessen]**.
static func rune_lernbar(held, rune_id: String) -> bool:
	if not RUNEN.has(rune_id): return false
	return int(RUNEN[rune_id]["stufe"]) <= runen_grenze(held)


## Rune lernen; true, wenn sie neu ist. Legt das Feld `runen` an (ab da gilt die Lernregel).
static func rune_lernen(held, rune_id: String) -> bool:
	if not rune_lernbar(held, rune_id): return false
	var gelernt: Array = Rules_Held.von(held).runen       # legt das Feld an (ab da gilt die Lernregel)
	if gelernt.has(rune_id): return false
	gelernt.append(rune_id)
	return true


## R-992: Meister der Runen (Inga): „Bei jedem Erreichen einer neuen Heldenstufe kann der Held spontan eine neue Rune
## erlernen“ [Daten-Text: a1-texts Text/Game/Heroes/Specializations/Fortress/Researcher/Description.txt], Chance 0,25
## [Daten: Researcher_ChanceToGetExtraRune, Rules_Modifiers.SPEZ_DATEN]. Gezogen wird gleichverteilt aus den Runen, die
## die Runenkunde-Stufe erlaubt und die der Held noch nicht kennt [Annahme]. Ohne gefuehrtes Feld `runen` (alte Regel:
## alle Runen, R-470) nichts -- sonst verloere der Held mit dem Anlegen des Feldes die uebrigen Runen. Gerufen aus
## Rules_Hero.add_xp je erreichter Stufe, vor der Fertigkeitswahl des Aufstiegs [Annahme]. Liefert die Rune oder "".
static func zusatzrune_bei_aufstieg(held, rng: RandomNumberGenerator) -> String:
	if held == null or rng == null or Rules_Held.von(held).specialization != "MasteroftheRunes": return ""
	if not Rules_Held.von(held).runen_gefuehrt(): return ""
	if rng.randf() >= float(Rules_Modifiers.SPEZ_DATEN.MasteroftheRunes.chance_extra_rune): return ""
	var gelernt: Array = Rules_Held.von(held).runen_lesen()
	var offen: Array = []
	for id in RUNEN:
		if rune_lernbar(held, id) and not gelernt.has(id): offen.append(id)
	if offen.is_empty(): return ""
	offen.sort()
	var id := str(offen[rng.randi_range(0, offen.size() - 1)])
	rune_lernen(held, id)
	return id


## R-992: Koenig der Steinhallen (Tolghar): „Alle Kreaturen in der Armee des Helden sind dauerhaft mit der Rune des
## Donnerschlags belegt (die sich zu Beginn jedes Zuges der Kreatur automatisch erneuert)“ [Daten-Text: a1-texts
## Specializations/Fortress/Mountain_King; Daten: MountainKing_ActiveRune SPELL_RUNE_OF_STUNNING = RuneOfStunning = Rune des
## Donnerschlags, data/runen_texte.json]. Rules_Kampf fragt es bei jedem Angriff seiner Stapel (RUNE_STUNNING).
const RUNE_STUNNING := "RUNE_THUNDERCLAP"
static func donnerschlag_dauerhaft(held) -> bool:
	return held != null and Rules_Held.von(held).specialization == "KingoftheStoneHalls"


## Rohstoffkosten einer Rune; Perfekt erlässt Holz und Erz **[Daten-Text]**.
static func rune_kosten(held, rune_id: String) -> Dictionary:
	var r = RUNEN.get(rune_id, {})
	if not (r is Dictionary): return {}
	var k: Dictionary = (r["kosten"] as Dictionary).duplicate()
	if stufe(held) >= 4:
		k.erase("wood")
		k.erase("ore")
	return k


## K-912: Was ein Einsatz kostet, wenn die Feine Rune greift (`rune_gratis_chance`): der erste Einsatz nichts, der zweite (Große
## Rune) `RUNE_ZWEITER_EINSATZ_KOSTEN_FEIN` statt `RUNE_ZWEITER_EINSATZ_KOSTEN` mal die Grundkosten -- bei den Grundkosten 1 aller
## Runen zwei Einheiten je Rohstoff **[Messung am Original, 27.10.2026, siehe `RUNE_ZWEITER_EINSATZ_KOSTEN_FEIN`]**.
static func rune_kosten_fein(held, rune_id: String, zweiter: bool) -> Dictionary:
	if not zweiter: return {}
	var k: Dictionary = rune_kosten(held, rune_id)
	for res in k: k[res] = int(k[res]) * RUNE_ZWEITER_EINSATZ_KOSTEN_FEIN
	return k


## Texte der Runen aus den Spieldaten (`data/runen_texte.json`, scripts/h5_runen_texte.py): Name und Beschreibung der
## Spieldatei, Bildname, die vier Statustexte der Runenleiste und das Protokollmuster [Daten: texts.zip, U-917].
const RUNEN_TEXTE_PFAD := "res://data/runen_texte.json"
static var _runen_texte: Dictionary = {}

static func runen_texte() -> Dictionary:
	if _runen_texte.is_empty():
		_runen_texte = JsonDatei.woerterbuch(RUNEN_TEXTE_PFAD)
		if _runen_texte.is_empty(): _runen_texte = {"_fehlt": true}
	return _runen_texte


## Name der Rune wie in der Spieldatei; ohne Datei der eigene (`RUNEN[...].de`), sonst die Kennung.
static func rune_name(rune_id: String) -> String:
	var r = Dictionary(runen_texte().get("runen", {})).get(rune_id, {})
	if r is Dictionary and str((r as Dictionary).get("name", "")) != "": return str(r.name)
	return str(Dictionary(RUNEN.get(rune_id, {})).get("de", rune_id))


## Beschreibung der Rune wie in der Spieldatei ("" ohne Datei).
static func rune_beschreibung(rune_id: String) -> String:
	var r = Dictionary(runen_texte().get("runen", {})).get(rune_id, {})
	return str((r as Dictionary).get("text", "")) if r is Dictionary else ""


## Dateiname des Runenbilds (Runes128/<Name>.(Texture).png), "" ohne Datei.
static func rune_bild(rune_id: String) -> String:
	var r = Dictionary(runen_texte().get("runen", {})).get(rune_id, {})
	return str((r as Dictionary).get("bild", "")) if r is Dictionary else ""


## Statustext einer Rune auf der Runenleiste: "normal", "benutzt", "dreifach", "nicht_moeglich" [Daten: RunesBar/SpellsStatus*].
static func rune_status(zustand: String) -> String:
	var vorgabe := {"normal": "Normal", "benutzt": "Benutzt", "dreifach": "Dreifache Kosten", "nicht_moeglich": "Nicht möglich"}
	return str(Dictionary(runen_texte().get("status", {})).get(zustand, vorgabe.get(zustand, zustand)))


## Zweiter Einsatz derselben Rune möglich (Große Rune)? 0 = nein, sonst der Wert des Datenfelds **[Daten: StrongRune_2ndUseCostMultiplier]**.
## Was der Einsatz kostet, steht in `RUNE_ZWEITER_EINSATZ_KOSTEN` (U-917) -- das Datenfeld liest die EXE nicht.
static func rune_zweiter_einsatz_faktor(held) -> float:
	if not hat_perk(held, "HERO_SKILL_STRONG_RUNE"): return 0.0    # 0 = kein zweiter Einsatz
	return zahl("runenkunde", "StrongRune_2ndUseCostMultiplier", 2.0)


## U-917: Der zweite Einsatz derselben Rune kostet das Dreifache der Rohstoffe **[offiziell: AoH S. 297, „Dreifache Kosten“;
## Daten-Text: texts.zip SpellEffectStrongRuneDesc „für das Dreifache der Rohstoffkosten“ und RunesBar/SpellsStatusIncreasedCost
## „Dreifache Kosten“]**. Das Datenfeld `StrongRune_2ndUseCostMultiplier` (2) liest die EXE an keiner Stelle (R32); es bleibt
## das Zeichen, dass es den zweiten Einsatz gibt (`rune_zweiter_einsatz_faktor` > 0).
## K-912: **am Original gemessen** -- Svea (Runenmagier der Festung, Große und Feine Rune), 67 gewirkte Einsätze auf sechs Stapeln,
## Vorrat vor und nach dem Einsatz aus dem Spielspeicher gelesen: bei den 29 zweiten Einsätzen derselben Rune sank jeder Rohstoff
## der Rune 15-mal um 3 und 14-mal um 2 (Grundkosten 1), bei den 38 ersten 23-mal um 1 und 15-mal um 0 -- die Feine Rune wirkt
## also im Gefecht und macht den Einsatz um eine Einheit je Rohstoff billiger, den ersten gratis
## **[Messung am Original 27.10.2026, Aufzeichnung k912_nacht_20261027/k912_log.txt, 04:10 bis 04:30]**.
const RUNE_ZWEITER_EINSATZ_KOSTEN := 3
## K-912: Greift die Feine Rune beim zweiten Einsatz, kostet er das Zweifache der Grundkosten statt des Dreifachen (gleiche Messung).
const RUNE_ZWEITER_EINSATZ_KOSTEN_FEIN := 2


## Chance, dass eine Rune gratis wirkt (Feine Rune) **[Daten: FineRune_ChanceToActivateRuneForFree]**.
static func rune_gratis_chance(held) -> float:
	if not hat_perk(held, "HERO_SKILL_FINE_RUNE"): return 0.0
	var p := zahl("runenkunde", "FineRune_ChanceToActivateRuneForFree", 50.0) / 100.0
	# Runenkünstler (Brand, R-130): +20 % + 1 %·L auf diese Chance
	# [Daten: Economist_FineRuneChanceBonusBase 0,2, …PerLevel 0,01]; nur mit der Befähigung,
	# denn ohne sie gibt es keine feine Rune [Annahme].
	if Rules_Held.von(held).specialization == "RuneArtist":
		var d = Rules_Modifiers.SPEZ_DATEN.RuneArtist
		p += float(d.feine_rune_basis) + float(d.feine_rune_je_stufe) * float(maxi(1, Rules_Held.von(held).level))
	return minf(1.0, p)


# ============================================================ Bastion: Blutrage
## Stufe, die ein Punktestand ERREICHT: 0 bis 3 (Grenzen 200/500/1000, Perfekt −25 %) **[Daten]**.
## Das ist die Schwelle, nicht die Stufe des Stapels -- die steht seit K-350 als Zustand am Stapel
## (drei Stufeneffekte, die höchste gewinnt: `RAGE_EFFEKTE`, `Rules_Kampf.rage_pruefen`).
static func rage_stufe(held, rp: float) -> int:
	if fertigkeit(held) != "HERO_SKILL_DEMONIC_RAGE": return 0
	if stufe(held) <= 0: return 0
	var senkung: float = 1.0
	if stufe(held) >= 4: senkung = 1.0 - zahl("blutrage_held", "UltimateBloodRage_RageForLevelDecrease", 0.25)
	var grenzen: Array = [zahl("blutrage", "RPForLevel1", 200.0) * senkung,
		zahl("blutrage", "RPForLevel2", 500.0) * senkung,
		zahl("blutrage", "RPForLevel3", 1000.0) * senkung]
	var n := 0
	for g in grenzen:
		if rp >= g: n += 1
	return n


## Anteil des Schadens, den die Rage absorbiert. `meisterschaft` ist die Stufe der
## Blutrage-Fertigkeit des **Helden** (0..4, `stufe(held)`) -- siehe den Beleg oben.
static func rage_absorption_stufe(meisterschaft: int) -> float:
	var l := liste("blutrage", "DamageAbsorbtionPerHeroSkill", RAGE_ABSORPTION_VORGABE)
	if l.is_empty(): return 0.0
	return clampf(float(l[clampi(meisterschaft, 0, l.size() - 1)]) / 100.0, 0.0, 1.0)


## Dasselbe fuer Anzeigen und Tests. `rp` wird **nicht mehr** gebraucht: die Absorption
## haengt an der Meisterschaft, nicht am Punktestand (K-370). Der Parameter bleibt, damit
## vorhandene Aufrufer nicht brechen.
static func rage_absorption(held, rp: float = 0.0) -> float:
	return rage_absorption_stufe(stufe(held))


## Ragepunkte, die das Absorbieren kostet: `1100 × absorbierter Schaden / Höchst-TP des Stapels`
## **[Daten: HealthToRageTransferCoef]**.
static func rage_verlust(absorbiert: float, stapel_max_tp: float) -> float:
	if stapel_max_tp <= 0.0: return 0.0
	return zahl("blutrage", "HealthToRageTransferCoef", RAGE_TRANSFER_VORGABE) * absorbiert / stapel_max_tp


## Ragepunkte für ein Ereignis. `art` ist einer der Schlüssel unten; die Zahlen stehen in den
## Spieldaten (`combat.Creatures.Stronghold.DemonRage`) **[Daten]**.
const RAGE_EREIGNIS := {
	"nahkampf": "MeleeAtackRP", "fernkampf": "RangedAttackRP", "zauber": "CastSpellRP",
	"fluch_erlitten": "ReceiveCurseRP", "gegner_getoetet": "EnemyStackKilledRP",
	"eigener_getoetet": "FriendlyStackKilledRP", "eigener_getoetet_wuetend": "FriendlyStackKilledRPEnraged",
	"verteidigen": "DefendRP", "warten": "WaitRP", "schlechte_moral": "BadMoraleRP",
	"goblin_opfern": "UseGoblinRP", "feigheit": "UseCowardiceRP", "blind": "BlindedRPPerTurn",
	"marionette": "ActionRPUnderHypnotize", "bash": "ReceiveBashRP", "furcht": "ReceiveFearRP",
	"lebensentzug": "LifeDrainedRP", "geschwaecht": "WeakenedRP", "start": "StartRP"}


static func rage_punkte(art: String, berserk := false) -> float:
	var feld := str(RAGE_EREIGNIS.get(art, ""))
	if feld == "": return 0.0
	var rp := zahl("blutrage", feld, 0.0)
	if berserk: rp *= zahl("blutrage", "RPCoefUnderBerserk", 2.0)
	return rp


## Boni einer Kreatur auf dieser Ragestufe: alle Stufen bis `stufe` summiert
## (Stufe 2 behält die Boni der Stufe 1) **[Fan-Messung: AoH]**.
static func rage_boni(key: String, stufe_rage: int) -> Dictionary:
	if stufe_rage <= 0 or RAGE_OHNE.has(key): return {}
	var reihen = RAGE_BONI.get(key, [])
	if not (reihen is Array) or (reihen as Array).is_empty(): return {}
	var aus := {"tp": 0, "angriff": 0, "verteidigung": 0, "schaden": 0, "speed": 0, "initiative": 0,
		"faehigkeit": [], "aus": []}
	for i in range(mini(stufe_rage, (reihen as Array).size())):
		var r: Dictionary = reihen[i]
		for feld in ["tp", "angriff", "verteidigung", "schaden", "speed", "initiative"]:
			aus[feld] = int(aus[feld]) + int(r.get(feld, 0))
		for feld in ["faehigkeit", "aus"]:
			for x in (r.get(feld, []) as Array):
				if not (aus[feld] as Array).has(x): (aus[feld] as Array).append(x)
	return aus


## Hat die Kreatur überhaupt Blutrage? (`ABILITY_DEMON_RAGED` in den Kreaturendaten.)
static func hat_rage(faehigkeiten: Array, key: String) -> bool:
	return faehigkeiten.has("ABILITY_DEMON_RAGED") and not RAGE_OHNE.has(key)


## A-967: Heldenteil der TP je Kreatur für `tp_je_kreatur` -- einmal je Held lesen ({} = ohne Heldenobjekt).
## hp = hero_effective `hp` (Zähigkeit 0x27 +2, Lebensring = Artefakt 0x15 +2 je Stück, Waffen der Macht = Satz 8 mit
## 2 Teilen +2), spez = creature_bonus (Protektor L/5 an der Verteidigerlinie, Lindwurmbändiger 2L−1), stufe7 =
## Drachensatz (Satz 1, 4 Teile) +20 an Stufe 7, prozent = hero_effective `hp_pct` (Schrein der Mutter Erde).
static func tp_boni(held) -> Dictionary:
	if held == null: return {}
	var eff := Rules_Modifiers.hero_effective(held)
	var am: Dictionary = Rules_Artifacts.modifiers(held)
	return {"hp": int(eff.get("hp", 0)), "spez": Dictionary(eff.get("creature_bonus", {})),
		"stufe7": int(am.get("tier7_hp", 20)) if am.has("tier7_attack") else 0, "prozent": int(eff.get("hp_pct", 0))}


## A-967: TP je Kreatur wie Konst::f_00aba230 (ECX = Stapel; Held P, Woche G), die Kampf-TP des Originals (Aufrufer
## CCombatCreature::vslot3/vslot20, Keine Ruhe, Stadt, Schwarzmarkt): t = Health + Health/5 in der Woche der Stärke
## (WEEK_OF_TOUGHNESS = 0x53, FUN_00c76620, ganzzahlig) + Stapelzuschlag (Byte 4 des Stapelsatzes +0x38 mit Vorzeichen,
## Kampf::f_00b95a90); ohne Heldenobjekt bleibt es dabei. Mit Held: t + hp + spez + stufe7 (tp_boni), dann
## (t·clamp(100 + prozent, 0, 1000) + 50) / 100 mit C-Division [Exe: Konst::f_00aba230 0x00aba230, FUN_00c76620
## 0x00c76620; bestätigt: Emulation (r113_befaehigungen_karte, 7669 Fälle; Keine Ruhe 2726 Fälle, A-967)].
## Prozent = Original P-Slot +0x330 Feld +0x10, im Port hp_pct des Helden [Annahme: Zuordnung über die Rolle im Code,
## die Quelle des Slots ist nicht emuliert]. Den Stapelzuschlag setzt im Port nichts (0) [Annahme: Quelle unbekannt].
## `boni` aus tp_boni; {} = Original ohne Heldenobjekt (P null oder Feld +4 der virtuellen Basis < 0).
static func tp_je_kreatur(key: String, d: Dictionary, boni: Dictionary, woche: String = "", zuschlag: int = 0) -> int:
	var h := int(d.get("Health", 0))
	var staerke := woche != "" and str(Rules_Weeks.week(woche).get("orig", "")) == "WEEK_OF_TOUGHNESS"
	var t := h + (h / 5 if staerke else 0) + zuschlag
	if boni.is_empty(): return t
	t += int(boni.get("hp", 0)) + int(Dictionary(Dictionary(boni.get("spez", {})).get(key, {})).get("hp", 0))
	if int(d.get("CreatureTier", 0)) == 7: t += int(boni.get("stufe7", 0))
	return (t * clampi(100 + int(boni.get("prozent", 0)), 0, 1000) + 50) / 100


## R-715: Keine Ruhe den Bösen -- nach einem Sieg kehrt ein Teil **eines** eigenen gefallenen Untoten-Stapels zurück:
## Vorrat B = 5·Stufe + 7; Kandidaten sind untote Stapel mit Verlusten, deren TP je Kreatur höchstens B sind; zufällig
## einer, Skelette nur, wenn sonst keiner geht; zurück kommen min(B / Health, Verluste) -- Feld 0x64 ist Health, nicht
## Exp (R-725). Der Filter nimmt die TP je Kreatur wie Konst::f_00aba230 (tp_je_kreatur: Woche der Stärke,
## Stapelzuschlag, Heldenboni, Prozentzuschlag), die Zahl Health ohne Boni [Exe: Kampf::f_00badcc0, erster Schritt
## von CCombat::vslot55; bestätigt: Emulation (r113_befaehigungen_karte, 2726 Fälle, A-967)]. Die Zahl kann 0 sein
## (TP unter Health durch negativen Zuschlag/Prozent): das Original wählt den Stapel trotzdem und ruft den
## Stapelerzeuger mit 0 -- der Port liefert dann {key, count 0}, der Aufrufer legt nichts an. `verluste` =
## [{key, count, tp_zuschlag?}], `woche` = Rules_Weeks-Kennung, `heldenboni` false = Original ohne Heldenobjekt
## für f_00aba230 (im Port nur in der Probe).
static func keine_ruhe(held, verluste: Array, creatures: Dictionary, rng: RandomNumberGenerator, woche: String = "",
		heldenboni: bool = true) -> Dictionary:
	if held == null or not Rules_Skills.wirkt(held, "HERO_SKILL_NO_REST_FOR_THE_WICKED"): return {}
	var b := 5 * maxi(1, Rules_Held.von(held).level) + 7
	var andere: Array = []
	var skelette: Array = []
	var boni = null                         # Heldenteil der TP, erst gelesen, wenn ein Untoter Verluste hat
	for e in verluste:
		var st := Rules_Armeestapel.von(e)
		var d: Dictionary = creatures.get(st.key, {})
		var ab: Array = d.get("Abilities", []) if d.get("Abilities") is Array else []
		if st.count <= 0 or not ab.has("ABILITY_UNDEAD"): continue
		if boni == null: boni = tp_boni(held) if heldenboni else {}
		if tp_je_kreatur(st.key, d, boni, woche, int(st.daten.get("tp_zuschlag", 0))) > b: continue
		if st.key == "Necropolis/Skeleton": skelette.append(e)
		else: andere.append(e)
	var wahl: Array = andere if not andere.is_empty() else skelette
	if wahl.is_empty(): return {}
	var e = wahl[rng.randi_range(0, wahl.size() - 1)]
	var tp := maxi(1, int(Dictionary(creatures.get(Rules_Armeestapel.von(e).key, {})).get("Health", 1)))
	return Rules_Armeestapel.neu(Rules_Armeestapel.von(e).key, mini(b / tp, Rules_Armeestapel.von(e).count)).daten
