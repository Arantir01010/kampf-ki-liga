## Rules_Magic – Zaubersystem von HoMM5 ToE 3.1 (reine Logik, keine Nodes).
##
## Quellen: mechanik_docs/30_magie.md §1.1 (Mana = 10·Wissen), §1.2 (Kreis 1–2 frei, 3/4/5 = Basic/Advanced/Expert),
## §1.3 (ATB nach Zauber), §1.6 (Resistenz/Schutz), §2–§5 (Werte Base + PerPower·P je Meisterschaft),
## 50_offene_fragen_geklaert.md §3 (Gildenziehung), §7 (Phantom-ATB 0,4+0,02·L), §8 (Schutz-Stapelung,
## Auferstehungs-Reduktion r −0,1/−0,2). Daten: res://data/spells.json (tools/build_spells_json.py).
class_name Rules_Magic
extends RefCounted

const F := preload("res://rules/f32.gd")   # R-993: float32 mit Rundung zur Null wie das Original (R24)
const SPELLS_PATH := "res://data/spells.json"
const SCHOOLS: Array[String] = ["DESTRUCTIVE", "LIGHT", "DARK", "SUMMONING"]
const SCHOOL_DE := {"DESTRUCTIVE": "Zerstörung", "LIGHT": "Licht", "DARK": "Dunkel", "SUMMONING": "Beschwörung"}
## Schule -> Skill-ID im Heldendict (GameData.hero.skills: id -> Meisterschaft 0..3)
const SCHOOL_SKILL := {"DESTRUCTIVE": "HERO_SKILL_DESTRUCTIVE_MAGIC", "LIGHT": "HERO_SKILL_LIGHT_MAGIC",
	"DARK": "HERO_SKILL_DARK_MAGIC", "SUMMONING": "HERO_SKILL_SUMMONING_MAGIC"}
const SORCERY_SKILL := "HERO_SKILL_SORCERY"
const MASTERY_DE := ["keine", "Einfach", "Geübt", "Meisterlich"]
const MANA_PER_KNOWLEDGE := 10                       ## HeroManaPerKnowledge = 10 [Daten]
## Gilde: Zauber je Stufe 3/3/3/2/2, Bibliothek (Akademie) +1 je Stufe (50_offene §3).
const GUILD_SLOTS: Array[int] = [0, 3, 3, 3, 2, 2]
## Zwei gebundene Schulen je Fraktion (Schlüssel wie towns.json) [Fan-Handbuch S. 186]
const FACTION_SCHOOLS := {
	"Academy": ["SUMMONING", "LIGHT"], "Haven": ["LIGHT", "DARK"], "Preserve": ["LIGHT", "DESTRUCTIVE"],
	"Dwarves": ["LIGHT", "DESTRUCTIVE"], "Inferno": ["DESTRUCTIVE", "DARK"], "Dungeon": ["DESTRUCTIVE", "SUMMONING"],
	"Necromancy": ["DARK", "SUMMONING"], "Stronghold": []}
## Phantomarmee: Start-ATB 0,4 + 0,02·Zauberlevel (50_offene §7)
const PHANTOM_ATB_BASE := 0.4
const PHANTOM_ATB_PER_LEVEL := 0.02
## Auferstehungs-Reduktion je Anwendung (50_offene §8): Auferstehung −0,1, Tote erwecken −0,2
const RESURRECT_REDUCTION := {"Resurrect": 0.1, "Animate_Dead": 0.2}
## K-952: Zauber, die einen ganz gefallenen eigenen Stapel wählen dürfen (`CanSelectDead` true) [Daten: Spell.json,
## docs/mechanik/_spells_out/spells.json: Resurrect, Animate_Dead; dazu Repair, RessurectAllies, SummonBalor als
## Fähigkeiten bzw. andere Wirkungen]. Ein ganz gefallener Stapel kommt mit der Heilmenge zurück.
const AUF_TOTE := ["Resurrect", "Animate_Dead"]

static func waehlt_tote(id: String) -> bool:
	return AUF_TOTE.has(str(spell(id).get("base", id)))
## Magic-proof-Fähigkeiten -> Schutz (10_kampf §7)
const PROOF_ABILITIES := {"ABILITY_MAGIC_PROOF_25": 0.25, "ABILITY_MAGIC_PROOF_50": 0.5, "ABILITY_MAGIC_PROOF_75": 0.75}
const IMMUNITY_ABILITIES := {"FIRE": "ABILITY_IMMUNITY_TO_FIRE", "WATER": "ABILITY_IMMUNITY_TO_WATER",
	"AIR": "ABILITY_IMMUNITY_TO_AIR", "EARTH": "ABILITY_IMMUNITY_TO_EARTH"}
## Nicht-lebende Kreaturen sind immun gegen Verfall, Verwirrung, Blindheit, Raserei, Puppenspieler, Wespenschwarm,
## Regeneration (30_magie §1.6); Vampirismus nicht auf Mechanische/Elementare.
const NONLIVING := ["ABILITY_UNDEAD", "ABILITY_MECHANICAL", "ABILITY_ELEMENTAL"]
## R45 (R-260): im Original gibt es **keinen** gemeinsamen Vorfilter -- der Verteiler hat 46
## Zweige, und jeder Zauber bringt seine eigene Liste mit. Deshalb steht die Liste hier je
## Zauber und nicht mehr als ein Satz fuer alle. [Exe: Kampf::f_00b817f0; bestaetigt: Emulation (r45_zielpruefung, 1494 Faelle, R-993)]
##
## Die beiden **Ausnahmen**, die der Befund ausschreibt, betreffen Wirkungen, die der Port
## nicht als Zauber fuehrt: Ermutigung und Gebet erreichen Elementare, Aasfresser erreicht
## Untote (Todesschrei nicht: er lehnt alle drei Arten ab, R-993). Sie sind im Port Kreaturenfaehigkeiten
## (`ABILITY_SCAVENGER`, `ABILITY_HARM_TOUCH`, `ABILITY_REPAIR`, `ABILITY_SABOTAGE`,
## `ABILITY_FEAR`, `ABILITY_RESURRECT_ALLIES` -- alle in `creatures.json`), und die
## Faehigkeitstabelle liegt in `rules/faehigkeiten.gd`, das dieser Aufgabe nicht gehoert.
## K-330 hat die Zeltfassung derselben Regel (R46) dort schon gebaut; die uebrigen bleiben
## eine benannte Luecke.
const ZIELVERBOT_JE_ZAUBER := {
	"Plague": NONLIVING, "Forgetfulness": NONLIVING, "Blind": NONLIVING,
	"Berserk": NONLIVING, "Hypnotize": NONLIVING, "Wasp_Swarm": NONLIVING,
	"Regeneration": NONLIVING,
}
## Der alte Sammelname bleibt als Quellenliste stehen: die Tabelle oben speist sich aus ihm.
const LIVING_ONLY := ["Plague", "Forgetfulness", "Blind", "Berserk", "Hypnotize", "Wasp_Swarm", "Regeneration"]
## Zauber, die ignoriert Resistenz/Schutz treffen (physisch): Zornesfaust, Steinsplitter (10_kampf §7)
const PHYSICAL := ["MagicFist", "StoneSpikes"]
## Umsetzungsstand im Kampf (scripts/combat.gd); alles andere wird im Zauberbuch als „noch nicht umgesetzt“ gezeigt.
const IMPLEMENTED := ["Magic_Arrow", "MagicFist", "StoneSpikes", "Lightning_Bolt", "Ice_Bolt", "Fireball", "Frost_Ring",
	"Chain_Lightning_Hit", "Meteor_Shower", "Implosion", "DeepFreeze", "Armageddon", "Holy_Word", "Unholy_Word", "Wasp_Swarm",
	"Bless", "Haste", "StoneSkin", "Bloodlust", "Deflect_Arrows", "Regeneration", "Dispel", "Vampirism",
	"Curse", "Slow", "Sorrow", "Disrupting_Ray", "Plague", "Weakness", "Forgetfulness", "Blind",
	"Resurrect", "Animate_Dead", "Phantom",
	"Mass_Bless", "Mass_Haste", "Mass_Stoneskin", "Mass_Bloodlast", "Mass_Deflect_Arrows", "Mass_Curse", "Mass_Slow",
	"Mass_Weakness", "Mass_Disrupting_Ray", "Mass_Plague", "Mass_Forgetfulness",
	# R-010: die restlichen fuenfzehn Kampfzauber (Wirkung in Rules_Kampf.zauber_anwenden und _feldzauber)
	"Firewall", "BladeBarrier", "Land_Mine", "ArcaneCrystal", "Summon_Elementals", "ConjurePhoenix", "SummonHive",
	"Celestial_Shield", "AntiMagic", "Berserk", "Hypnotize", "Teleport", "Mass_Dispel", "Earthquake", "DivineVengeance"]

## R-010: Was an einem umgesetzten Zauber **offen** bleibt -- benannt, damit die Standtabelle in
## 30_magie.md es spiegelt und niemand eine volle Wirkung vermutet.
const ZAUBER_TEILWEISE := {
	"Berserk": "[Text]",
	"Hypnotize": "[Text]",
	"BladeBarrier": "[Text]",
	"ArcaneCrystal": "[Text]",
	"SummonHive": "[Text]",
	"Summon_Elementals": "[Text]",
	"Earthquake": "[Text]",
	"Teleport": "[Text]",
}

## R-010: Abenteuerzauber [Daten: docs/mechanik/_spells_out/spells_tables.md Adventure_Spells; Mindeststufe
## 30_magie §6]. Sie wirken auf der Karte, nicht im Kampf -- ihr Aufrufer ist die Kartenschicht (scripts/);
## Shalassas Schiff gehört zur Seefahrt (S-030). Der Kern kennt nur ihre Zahlen.
const ABENTEUERZAUBER := {
	"Summon_Boat": {"kreis": 2, "mana": 4, "stufe": 0, "name_de": "Shalassas Schiff", "grund": "Küste und freies Schiff -- Seefahrt (S-030)"},
	"Summon_Creatures": {"kreis": 3, "mana": 0, "stufe": 10, "name_de": "Kreaturentransfer", "bewegung_anteil": 0.75, "mana_je_kreatur": 1, "grund": "nächste eigene Stadt -- Kartenschicht"},
	"DimensionDoor": {"kreis": 4, "mana": 15, "stufe": 15, "name_de": "Unverzügliche Reise", "radius_felder": 8, "grund": "R-685"},
	"Town_Portal": {"kreis": 5, "mana": 20, "stufe": 20, "name_de": "Stadttor", "grund": "R-685"},
}

## R-685: Stadttor und Unverzügliche Reise nach der EXE [Exe: NWorld::CCastAdvSpellCmd::vslot7 0x00b2b580, Prüfung
## FUN_00c614c0, Wirkung FUN_00c619a0; unbestätigt]. Die Abenteuerschule kennt keine Meisterschaft (der Wert des Getters
## wird verworfen). Kosten: TrainedCost mit dem Wochenfaktor (Konst::f_00ad4bb0; Chaotische Zauber im Port nicht).
## Nächste eigene Stadt: Abstand² = dx² + dy² + (10·ΔEtage)², bei Gleichstand die erste der Liste (FUN_00ac0df0,
## DepthBetweenFloors 10 [Daten]). Unverzügliche Reise: Ziel auf derselben Etage mit dx² + dy² ≤ 64, braucht die halbe
## Tagesbewegung und kostet sie (FUN_00c63030); kein Tageslimit.
const TUER_RADIUS := 8
const STOCKWERK_ABSTAND := 10
const ABENTEUER_WIRKBAR := ["Town_Portal", "DimensionDoor", "Summon_Boat", "Summon_Creatures"]     # R-685, R-695

## R-695: Shalassas Schiff [Exe: FUN_00c635b0, FUN_00c62df0]: nur an Land; das erste freie Wasserfeld unter den acht
## Nachbarn in dieser Reihenfolge (Tabelle 0x010910e8); dorthin kommt das nächste unbesetzte Schiff der Etage (dx²+dy²,
## bei Gleichstand das letzte der Liste), ohne Reichweite. Gibt es keins, ist das Mana trotzdem weg.
const SCHIFF_NACHBARN := [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(1, -1), Vector2i(1, 1),
	Vector2i(-1, -1), Vector2i(-1, 1)]
const TEXT_KEIN_SCHIFF := "Kann kein Schiff herbeirufen"                 # [Daten-Text: Summon_Boat/cant_cast.txt]
const TEXT_KEIN_TRANSFER := "Ihr könnt keine Kreaturen transferieren"    # [Daten-Text: Summon_Creatures/cant_cast.txt]

## Index des nächsten Schiffs zu `ziel` in `schiffe` ([Vector2i, …]); -1 ohne Schiff. Gleichstand: das letzte.
static func naechstes_schiff(ziel: Vector2i, schiffe: Array) -> int:
	var best := -1
	var best_d := 0
	for i in range(schiffe.size()):
		var d: Vector2i = Vector2i(schiffe[i]) - ziel
		var dd := d.x * d.x + d.y * d.y
		if best < 0 or dd <= best_d:
			best = i
			best_d = dd
	return best

## R-695: Kreaturentransfer [Exe: CSummonCreaturesCmd::vslot7 0x00b2c4e0, FUN_00c629c0, FUN_00c62bd0]: wirkbar mit
## mindestens 75 % der Tagesbewegung (duration 0,75 [Daten: Summon_Creatures.xdb]); das Fenster zeigt die nächste eigene
## Stadt; jeder Transfer kostet 1 Mana je Kreatur (mindestens 1, mit dem Wochenfaktor), der erste eines Wirkens dazu
## 75 % der Tagesbewegung.
const TRANSFER_ANTEIL := 0.75
static func transfer_bewegung(voll: int) -> int:
	return int(floor(float(maxi(0, voll)) * TRANSFER_ANTEIL))

static func transfer_kosten(n: int, week_id: String = "") -> int:
	var mult := Rules_Weeks.zauberkosten_mult(week_id) if week_id != "" else 1.0
	return maxi(1, int(floor(float(maxi(0, n)) * mult)))

## Wie viele von `n` Kreaturen sich mit `mana` holen lassen (0 = keine).
static func transfer_moeglich(n: int, mana: int, week_id: String = "") -> int:
	var k := n
	while k > 0 and transfer_kosten(k, week_id) > mana: k -= 1
	return k

static func abenteuer_kosten(id: String, week_id: String = "") -> int:
	var basis := int(Dictionary(ABENTEUERZAUBER.get(id, {})).get("mana", 0))
	if basis <= 0: return 0
	var mult := Rules_Weeks.zauberkosten_mult(week_id) if week_id != "" else 1.0
	return maxi(1, int(floor(float(basis) * mult)))

## Index der nächsten Stadt in `staedte` ([[x, y, Etage], …]) vom Feld `von` (x, y, Etage) aus; -1 ohne Stadt.
static func naechste_stadt(von: Vector3i, staedte: Array) -> int:
	var best := -1
	var best_d := 0
	for i in range(staedte.size()):
		var s: Array = staedte[i]
		var dx := int(s[0]) - von.x
		var dy := int(s[1]) - von.y
		var df := (int(s[2]) - von.z) * STOCKWERK_ABSTAND
		var d := dx * dx + dy * dy + df * df
		if best < 0 or d < best_d:
			best = i
			best_d = d
	return best

static func tuer_in_reichweite(von: Vector2i, nach: Vector2i) -> bool:
	var d := nach - von
	return d != Vector2i.ZERO and d.x * d.x + d.y * d.y <= TUER_RADIUS * TUER_RADIUS

## Bewegungskosten der Unverzüglichen Reise: die halbe Tagesbewegung (abgerundet); gewirkt nur mit mindestens so viel.
static func tuer_bewegung(voll: int) -> int:
	return maxi(0, voll) / 2

## R-010 (R34): der Todesschrei der Todesfee ist ein **Zauber** der Kreatur (`SPELL_ABILITY_DEATH_WAIL`,
## Träger Necropolis/3rd/Banshee als KnownSpells, `DeathWailRange` 3 [Daten]), keine Angriffsfähigkeit.
## Kreaturenzauber gibt es im Kern nicht (K-190 kennt aktivierte Fähigkeiten) -- deshalb benannt, nicht gebaut.
## K-977: die Todesklage wirkt seit K-977 als aktivierte Fähigkeit (`Rules_Kampf._todesklage`) -- nichts mehr offen.
const KREATURENZAUBER_OFFEN := {}

const JsonDatei := preload("res://rules/json_datei.gd")   # T-952: der eine Leser, schreibgeschützt
static var _spells: Dictionary = {}


# ---------------------------------------------------------------- Daten
static func spells() -> Dictionary:
	if _spells.is_empty(): _spells = JsonDatei.woerterbuch(SPELLS_PATH)
	return _spells


static func spell(id: String) -> Dictionary:
	return spells().get(id, {})


static func name_de(id: String) -> String:
	return str(spell(id).get("name_de", id))


## Alle (Nicht-Massen-)Zauber einer Schule und Stufe, sortiert nach ID.
static func spells_of(school: String, level: int, include_mass: bool = false) -> Array:
	var out := []
	for id in spells():
		var s: Dictionary = spells()[id]
		if s.school == school and int(s.level) == level and (include_mass or not bool(s.get("mass", false))):
			out.append(id)
	out.sort()
	return out


# ---------------------------------------------------------------- Held
static func mastery(hero, school: String) -> int:
	if hero == null: return 0
	# Arkane Allwissenheit (R-100): alle Zauber auf meisterlicher Stufe [Daten-Text].
	if Rules_Skills.has_perk(hero, "HERO_SKILL_ABSOLUTE_WIZARDY"): return 3
	return clampi(Rules_Held.von(hero).meisterschaft(str(SCHOOL_SKILL.get(school, ""))), 0, 3)


## R-100: Meisterschaft, mit der der Held gegen diesen Gegner wirklich wirkt -- das Verderben des
## Barbaren senkt sie (Rules_Skills.verderben).
static func wirk_meisterschaft(hero, school: String, gegner = null) -> int:
	return int(Rules_Skills.verderben(gegner, school, mastery(hero, school)).meisterschaft)


static func sorcery(hero) -> int:
	if hero == null: return 0
	return clampi(Rules_Held.von(hero).meisterschaft(SORCERY_SKILL), 0, 3)


# ------------------------------------------- Effektive Zauberkraft (R35/R36, R-260)
## R35 nennt sieben Schritte und beantwortet damit die Cap-Frage: es gibt **keine**
## Obergrenze, wohl aber eine **Untergrenze von 1**. Gedeckelt ist nur jeder einzelne
## Stadtbonus, bei 1000. [Exe: NWorld::CCombatHero::vslot9 0x00dacf70; bestaetigt: Emulation (r35_zauberkraft, 2164 Faelle,
## R-998) -- die sechs Abweichungsgruppen des Regelkerns sind behoben, test_emu_r35_zauberkraft.gd verlangt Gleichheit
## in allen Faellen]
## Die Untergrenze behebt die unendliche Dauer bei Zauberkraft 0 (`duration`).
## Nicht nachgebaut ist der Vorabausstieg `FUN_00ad4b30` (Zauberbezug mit [P+0x1c] != 0 -> roher Grundwert, ohne
## Feld +0xec, Zuschlaege und Untergrenze): welche Zauber oder Quellen das Spiel so hineingibt, ist unbekannt (R-998).
const SPELLPOWER_MIN := 1
const STADTBONUS_MAX := 1000
## Die drei Stadtboni des Befunds (`SPELL_TOWN_DARK_GUARDIAN`, `..._DIETY_OF_FIRE`,
## `..._BLAZING_ANVIL`) gibt es im Port nur als **Rohdaten** (`Town_Specializations/`
## in `data/Spell.json`, `BlazingAnvil` im Ausbaubaum) -- kein Weg legt sie an einen Helden.
## Deshalb ein Eingang `stadtboni`, je Bonus geklemmt, Vorgabe leer: die Klemme ist belegt,
## der Betrag kommt, wenn die Stadtseite ihn liefert.
##
## Zuschlaege je Zauber, wenn der Held die Befaehigung hat (die Kennungen stehen in
## `data/skills.json` als **perks**, nicht als skills -- deshalb `has_perk`).
## Alle Zauber des Befunds fuehrt `data/spells.json` bereits -- zwei davon unter einem
## anderen Schluessel (`ArcaneCrystal`, `ConjurePhoenix`). Die Tabelle nennt sie so, wie die
## Daten sie nennen; ein Eintrag mit fremdem Schluessel wuerde still nie greifen.
## R-998 (Emulation, Sprungtabelle 0x00dad414 vollstaendig abgedeckt): Zornesfaust (Fall 2) springt in den Zweig von
## Tote erwecken (+4 Meister der Animation); Elementare beschwoeren (Fall 0x2b) fallen nach dem Beschwoererband in den
## Phoenixzweig durch (+4 Meister der Kreaturen, dazu Meister der Elemente unten). Die 0x3c in diesem Fall ist
## Artefakt 60 (Beschwoererband, R132) -- `HERO_SKILL_DEMONIC_STRIKE`, den der Port bis R-998 hier fuehrte, fragt
## vslot9 nie. Jeder Zuschlag +4 (Runenruestung aus RunicArmor_SpellpowerBonus 4 [Daten])
## [Exe: NWorld::CCombatHero::vslot9 0x00dacf70; bestaetigt: Emulation (r35_zauberkraft, 330 Faelle, R-998)].
const ZUSCHLAG_JE_ZAUBER := {
	"Celestial_Shield": {"perk": "HERO_SKILL_RUNIC_ARMOR", "plus": 4},
	"Unholy_Word": {"perk": "HERO_SKILL_MASTER_OF_SICKNESS", "plus": 4},
	"Holy_Word": {"perk": "HERO_SKILL_MASTER_OF_WRATH", "plus": 4},   # bestätigt: 264 → 312 bei ZK 10 (R-935)
	"Land_Mine": {"perk": "HERO_SKILL_MASTER_OF_QUAKES", "plus": 4},
	"ArcaneCrystal": {"perk": "HERO_SKILL_MASTER_OF_QUAKES", "plus": 4},
	"BladeBarrier": {"perk": "HERO_SKILL_MASTER_OF_QUAKES", "plus": 4},
	"Animate_Dead": {"perk": "HERO_SKILL_MASTER_OF_ANIMATION", "plus": 4},
	"MagicFist": {"perk": "HERO_SKILL_MASTER_OF_ANIMATION", "plus": 4},             # R-998: Fall 2 -> Zweig 0x2a
	"Summon_Elementals": {"perk": "HERO_SKILL_MASTER_OF_CREATURES", "plus": 4},     # R-998: Fall 0x2b -> Phoenixzweig
	"ConjurePhoenix": {"perk": "HERO_SKILL_MASTER_OF_CREATURES", "plus": 4},
}
## Zuschlaege, die an einer **Spezialisierung** haengen und mit der Stufe wachsen (R35).
## R-130: die Kennungen sind jetzt die `spec_id` aus data/heroes.json (Nathir = FlameWielder,
## Zehir = MasterofElements). Vorher standen hier die
## Aufzaehlungsnamen der EXE (`HERO_SPEC_WEILDER_OF_FIRE`), die kein Held traegt -- der Zweig
## ruhte. Die drei Zahlen je Eintrag (Base/LevelDivisor/PerDividedLevel) stehen in
## Rules_Modifiers.SPEZ_DATEN [Daten]; die **Rundung** `Base + Per·floor((L−1)/Div)` gilt an dieser Kette
## [Exe: NWorld::CCombatHero::vslot9 0x00dacf70; bestaetigt: Emulation (r35_zauberkraft, Stufe 1-30, Feldrollen
## Base/Divisor/Per per Sonderlauf 2/4/3, R-998)]. R25 liest an anderen Stellen `floor(L/Div)` -- beide weichen nur
## bei L = k·Div ab; hier ist (L−1) belegt.
## Meister der Elemente (HasSpec 0x26) wirkt auf Phoenix **und** Elementare, Flammenschwinger (HasSpec 0x2b) nur auf
## den Feuerball [Exe: vslot9; bestaetigt: Emulation (r35_zauberkraft, R-998)].
## R-998: Wiederbelebung (Reanimator, Nicolai/Vladimir) auf Tote erwecken gehoert **nicht** in diese Kette -- vslot9
## fragt keine Spezialisierung fuer Fall 0x2a; das Original legt den Zuschlag erst bei der Wirkung an
## (`WIRK_ZUSCHLAG_JE_SPEZIALISIERUNG`, `wirk_zuschlag`).
const ZUSCHLAG_JE_SPEZIALISIERUNG := {
	"Fireball": "FlameWielder",
	"ConjurePhoenix": "MasterofElements",
	"Summon_Elementals": "MasterofElements",
}
## R-998: Zuschlag, den das Original nicht in vslot9, sondern erst bei der Wirkung anlegt. `Konst::f_00b7dc60` (Wert
## der Wiederbelebung, auch die Vorhersage `COMBAT_PREDICTION_FORMAT_RESURRECT`) fragt im Fall 0x2a (Tote erwecken)
## HasSpec 0x20 (`HERO_SPEC_REANIMATOR`) und gibt `FUN_00ad4ec0` (Wertvektor, R17) die Zauberkraft plus
## `Base + (L−1)/Div` (idiv, zur Null); den PerLevel-Wert liest der Fall nicht [Exe: Konst::f_00b7dc60 0x00b7dc60; bestaetigt: Emulation (nz1_reanimator, 2416 Faelle, R-993) --
## Konstanten +0x874 Base / +0x878 Divisor = Reanimator_SpellpowerBonus 1 / …LevelDivisor 5 [Exe: XdbSerialisierer::f_00cf1600 Necromancer +0x68, f_00cf18c0 +0xc/+0x10; Daten]; offen bleibt nur, ob
## die Zauberkraft (Held-vslot 0x244, nicht Register EDI) die aus vslot9 ist [Annahme]; die Offset-Tabelle nennt fuer diese Namen
## +0x8c8.., ihre Unterblock-Namen sind aber verschoben (Necromancer liegt bei 0x868, nicht 0x8bc)].
const WIRK_ZUSCHLAG_JE_SPEZIALISIERUNG := {
	"Animate_Dead": "Reanimator",
}


## Zuschlag einer Spezialisierung auf die Zauberkraft, Rundung wie R35 (siehe oben).
static func spezialisierungs_zuschlag(spez: String, level: int) -> int:
	var t = Rules_Modifiers.SPEZ_DATEN.get(spez, {}).get("zauberkraft", [])
	if not (t is Array) or t.size() != 3: return 0
	return int(t[0]) + int(t[2]) * int(floor(float(maxi(1, level) - 1) / float(maxi(1, int(t[1])))))
## Zuschlaege je Schule. Daemmerlicht wirkt auf **beide** Schulen (+3), Pariah nur auf
## Dunkel (+5) -- aus dem Code bestaetigt [Exe: vslot9 0x00dacf70, Schule ueber FUN_00ad4b90; bestaetigt: Emulation
## (r35_zauberkraft, R-998)].
const ZUSCHLAG_JE_SCHULE := {
	"DARK": [{"perk": "HERO_SKILL_PARIAH", "plus": 5}, {"perk": "HERO_SKILL_TWILIGHT", "plus": 3}],
	"LIGHT": [{"perk": "HERO_SKILL_TWILIGHT", "plus": 3}],
}
## Hat der **Gegner** Dunkelheit abschuetteln, wird der ganze Wert halbiert -- und zwar
## **nach** allen Zuschlaegen, nicht auf den Grundwert, **nur** bei Zaubern der Schule Dunkel (Zweig Schule 1;
## Licht und die anderen Schulen fragen die Fertigkeit nicht) und **abgeschnitten** Richtung 0 (`mulss`/`cvttss2si`:
## -1,5 -> -1, nicht -2). Power Feed kommt erst danach dazu.
## `[Daten: ShrugDarkness_EnemySpellpowerMultiplier 0,5; Exe: NWorld::CCombatHero::vslot9 0x00dacf70; bestaetigt:
## Emulation (r35_zauberkraft, 2164 Faelle, R-998)]`. Bis R-998 halbierte der Port jede Schule und rundete ab (floor).
const SHRUG_DARKNESS_PERK := "HERO_SKILL_SHRUG_DARKNESS"
const SHRUG_DARKNESS_SCHULE := "DARK"
## R3 (K-340): Zwergenglueck gibt dem **Ziel**-Helden einen zweiten Widerstandswurf gegen dieselbe Chance
## [Exe: Regeln::WiderstandWurf 0x00b7d870; bestätigt: Emulation (r3_widerstand, 3012 Fälle, R-998)].
const ZWERGENGLUECK_PERK := "HERO_SKILL_DWARVEN_LUCK"
const SHRUG_DARKNESS_MULT := 0.5
## R36: Macht ueber Magie legt beim Gegner einen Abzug an -- `floor(Zauberkraft des Barbaren / 2)`
## [Exe: FUN_00d55210; bestaetigt: R-280, Original 07.10.2026 -- eigener Barbar mit Zauberkraft 20 und Macht ueber
## Magie, der Feindheld wirkt Blitzstrahl (11 + 11 * ZK): ohne die Befaehigung bei ZK 6 77 Schaden, mit ihr 22
## (= max(1, 6 - 10)) und bei ZK 15 66 (= 15 - 10)]. Bis R-280 nahm der Port Angriff + Verteidigung `[Annahme,
## widerlegt]`; die Beschreibung der Befaehigung sagt es selbst: „in Relation zur Zauberkraft des Barbaren“.
const MIGHT_OVER_MAGIC_PERK := "HERO_SKILL_MIGHT_OVER_MAGIC"
## R35 Schritt 6: Power Feed als Summand. `SPELL_ABILITY_POWER_FEED` gibt es im Port
## nirgends -- kein Zauber, kein Effekt, keine Faehigkeit. Der Summand ist ein Eingang mit
## Vorgabe 0, damit die Kette vollstaendig ist.

# ------------------------------------------- Schadenskette und Meister (R17/R31, R-260)
## R17: die Multiplikatorenstufe der Kette kennt zwei Faktoren, die dem Port fehlten.
## Das Feuermal war da (nur bei Feuerschaden), die **Verwundbarkeit** nicht. Im Port ist sie
## der Zauber `Disrupting_Ray` (name_de "Verwundbarkeit") [Daten: spells.json].
## `[Daten: Academy/VulnerabilityDamageCoef 1,5; Exe: Konst::f_00b861a0; unbestaetigt]`
const VERWUNDBARKEIT_EFFEKT := "Disrupting_Ray"
const VERWUNDBARKEIT_MULT := 1.5
## R31: die zwei Meister-Werte, beide 0,3, beide trotz des Namens `Empowered...`.
## Meister der Stuerme kuerzt den Zeitleistenfortschritt des Ziels **relativ** um 30 %
## (`neu = alt - alt*0,3`), nicht um einen festen Betrag.
## [Exe: Konst::f_00bd1790, Konst::f_00bd1b90; unbestaetigt]
const MEISTER_STUERME_PERK := "HERO_SKILL_MASTER_OF_LIGHTNINGS"
const MEISTER_STUERME_ATB := 0.3
## Meister des Eises: `EmpoweredIceFreezeDuration` 0,3. **Welche Einheit** die 0,3 traegt,
## sagt der Code nicht (`[Annahme]` des Befunds: ein Zeitleistenanteil wie beim Sturm).
## Deshalb hier als Zeitleistenabzug. `ATB.Combatant.frozen` gibt es, wird aber **bewusst
## nicht** gesetzt: nichts im Port hebt es wieder auf -- der Stapel handelte nie wieder.
const MEISTER_EIS_PERK := "HERO_SKILL_MASTER_OF_ICE"
const MEISTER_EIS_ATB := 0.3
## Die Zuordnung Element -> Meister folgt dem Code (er waehlt die Fertigkeitsnummer nach dem
## Element: Eis 43, Feuer 44, Sturm 45). Im Port ist Eis das Element WATER, Sturm AIR.
## Eingeschraenkt auf **Schadenszauber** `[Annahme]`: die Fundstellen liegen im Schadensweg,
## und in unseren Daten tragen auch `Unholy_Word` (WATER) und `Disrupting_Ray` (AIR) diese
## Elemente -- ohne die Einschraenkung froeste ein Fluch das Ziel ein.
const MEISTER_ELEMENT := {"WATER": "eis", "AIR": "stuerme"}

## Effektive Zauberkraft (Grundwert + Artefakte/Sets, Rules_Modifiers) – gilt für Schaden, Dauer und Anzeige.
## Die Kette aus R35 (`zauberkraft_kette` = vslot9) und dazu der Zuschlag, den das Original erst bei der
## Wirkung anlegt (`wirk_zuschlag`: Wiederbelebung auf Tote erwecken, R-998). `id` und `gegner` haben
## Vorgabewerte: ohne sie rechnet die Funktion nur mit Stadtboni, Power Feed
## und Untergrenze -- deshalb bleibt `rules/ki_kampf.gd` (nicht in dieser Aufgabe)
## unveraendert richtig, statt halb angeschlossen zu sein.
## Ein Held mit `null` liefert weiter **0**: die Untergrenze 1 gilt fuer echte Helden,
## sonst bekaeme ein fuehrerloser Stapel Zauberkraft geschenkt.
static func spellpower(hero, id: String = "", gegner = null, stadtboni: Array = [],
		power_feed: int = 0) -> int:
	if hero == null: return 0
	return zauberkraft_kette(hero, id, gegner, stadtboni, power_feed) + wirk_zuschlag(hero, id)


## Die Kette aus R35, Schritt fuer Schritt -- das Gegenstueck zu `NWorld::CCombatHero::vslot9` 0x00dacf70
## [Exe; bestaetigt: Emulation (r35_zauberkraft, 2164 Faelle, R-998)]. Einzige Zutat des Ports, die vslot9 nicht kennt:
## das Verderben des Gegners (R-100), in der Probe nicht beruehrt.
static func zauberkraft_kette(hero, id: String = "", gegner = null, stadtboni: Array = [],
		power_feed: int = 0) -> int:
	if hero == null: return 0
	var p := int(Rules_Modifiers.hero_effective(hero).spellpower)
	for b in stadtboni:                                  # Schritt 2, je Bonus geklemmt
		p += clampi(int(b), 0, STADTBONUS_MAX)
	p -= might_over_magic_abzug(gegner)                  # Schritt 3 (R36)
	if id != "":
		var s := spell(id)
		var base := str(s.get("base", id))
		var schule := str(s.get("school", ""))
		# R-100: Verderben des Gegners -- Dämpfen −25 % und der Abzug unter „keine“ (Rules_Skills.verderben),
		# abgerundet [Annahme: Rundung]; vor den Zuschlägen je Zauber [Annahme: Reihenfolge].
		var vf := float(Rules_Skills.verderben(gegner, schule, mastery(hero, schule)).zauberkraft_faktor)
		if vf < 1.0: p = int(floor(float(p) * vf))
		var z: Dictionary = ZUSCHLAG_JE_ZAUBER.get(base, {})   # Schritt 4
		if not z.is_empty() and Rules_Skills.has_perk(hero, str(z.perk)): p += int(z.plus)
		# R-815: Beschwörerband -- Elementare beschwören +4 Zauberkraft, einmal, auch bei zwei Stuecken (FUN_00b4c270(0x3c)
		# zaehlt die angelegten) [Exe: CCombatHero::vslot9 0x00dacf70 Fall 0x2b; R132; bestaetigt: Emulation
		# (r35_zauberkraft, R-998)]
		if base == "Summon_Elementals" and Rules_Artifacts.traegt(hero, "BAND_OF_CONJURER"): p += 4
		var spez := str(ZUSCHLAG_JE_SPEZIALISIERUNG.get(base, ""))
		if spez != "" and spez == _spezialisierung(hero):
			p += spezialisierungs_zuschlag(spez, Rules_Held.von(hero).level)
		for e in ZUSCHLAG_JE_SCHULE.get(schule, []):   # Schritt 5
			if Rules_Skills.has_perk(hero, str(e.perk)): p += int(e.plus)
		# Dunkelheit abschuetteln: nur Schule Dunkel, abgeschnitten -- int() schneidet Richtung 0 ab wie `cvttss2si`;
		# float(p) * 0,5 ist fuer |p| < 2^24 in float32 exakt, ein float32-Schritt (rules/f32.gd) aendert nichts (R-998).
		if schule == SHRUG_DARKNESS_SCHULE and Rules_Skills.has_perk(gegner, SHRUG_DARKNESS_PERK):
			p = int(float(p) * SHRUG_DARKNESS_MULT)
	p += power_feed                                      # Schritt 6, nach Dunkelheit abschuetteln
	return maxi(SPELLPOWER_MIN, p)                       # Schritt 7


## R-998: der Zuschlag aus `WIRK_ZUSCHLAG_JE_SPEZIALISIERUNG` (Konst::f_00b7dc60 Fall 0x2a, siehe dort): Wiederbelebung
## gibt Tote erwecken `Base + floor((L−1)/Div)` -- auf die fertige Zauberkraft, also **nach** der Untergrenze 1.
## Ohne die Spezialisierung oder bei einem anderen Zauber 0.
static func wirk_zuschlag(hero, id: String) -> int:
	if hero == null or id == "": return 0
	var spez := str(WIRK_ZUSCHLAG_JE_SPEZIALISIERUNG.get(str(spell(id).get("base", id)), ""))
	if spez == "" or spez != _spezialisierung(hero): return 0
	var t = Rules_Modifiers.SPEZ_DATEN.get(spez, {}).get("zauberkraft", [])
	if not (t is Array) or t.size() != 3: return 0
	return int(t[0]) + int(floor(float(maxi(1, Rules_Held.von(hero).level) - 1) / float(maxi(1, int(t[1])))))


## R36 (R-260): der Abzug, den ein Gegner mit Macht ueber Magie verursacht.
## Beide Seiten koennen den Effekt gleichzeitig tragen; der Code legt ihn je Richtung an.
static func might_over_magic_abzug(gegner) -> int:
	if not Rules_Skills.has_perk(gegner, MIGHT_OVER_MAGIC_PERK): return 0
	var e := Rules_Modifiers.hero_effective(gegner)
	return int(floor(float(int(e.spellpower)) / 2.0))     # [Annahme: wirksame Zauberkraft samt Artefakten]


## Maximales Mana = 10 × Wissen (30_magie §1.1, HeroManaPerKnowledge). Wissen = effektiver Wert inkl. Artefakte
## (Rules_Modifiers), Mana-Affinität (Intelligence_ManaPointsBonus 1,5 [Daten]) multipliziert, abgerundet.
static func max_mana(hero) -> int:
	if hero == null: return 0
	var e := Rules_Modifiers.hero_effective(hero)
	return int(floor(MANA_PER_KNOWLEDGE * int(e.knowledge) * float(e.mana_mult)))


## Dunkles Ritual (R-480): Abenteuerhandlung der Befähigung `HERO_SKILL_DARK_RITUAL` – der Held opfert den Tag, das
## Mana steigt auf das Maximum; der Mystiker der Finsternis (`HERO_SPEC_DARK_ACOLYTE`) füllt darüber hinaus um
## **2·Stufe** [Exe: Fall SPELL_ABILITY_DARK_RITUAL um 0x00c62025, FUN_00c633a0 0x00c633a0; unbestätigt, Logbuch R88]
## [Daten-Text: Dark_Acolyte/Description.txt]. Mehr Mana als das Ergebnis geht nicht verloren [Annahme]. Liefert den
## Zuwachs. Den Tag (Bewegungspunkte) nimmt der Aufrufer.
static func dunkles_ritual(hero) -> int:
	if hero == null or not Rules_Skills.wirkt(hero, "HERO_SKILL_DARK_RITUAL"): return 0
	var ziel := max_mana(hero) + dunkles_ritual_extra(hero)
	var vorher := Rules_Held.von(hero).mana
	if vorher >= max_mana(hero): return 0          # R-715: gesperrt ab dem Maximum [Exe: FUN_00c614c0, vslot 4 < vslot 300]
	Rules_Held.von(hero).mana = ziel
	return ziel - vorher

## Warum das Ritual jetzt nicht geht ("" = es geht; A-390): nur mit der Befähigung, nur zu Beginn des Tages (volle
## Bewegungspunkte) [Daten-Text: „Kann nur zu Beginn eines Tages ausgeführt werden“], nicht bei vollem Mana.
static func dunkles_ritual_grund(hero, mp: int, max_mp: int) -> String:
	if hero == null or not Rules_Skills.wirkt(hero, "HERO_SKILL_DARK_RITUAL"): return "Euer Held beherrscht das Dunkle Ritual nicht."
	if mp < max_mp: return "[Text]"
	if Rules_Held.von(hero).mana >= max_mana(hero): return "Das Mana ist schon voll."   # R-715 [Exe: FUN_00c614c0]
	return ""

## Zuschlag des Mystikers der Finsternis über das Maximum: 2·Stufe [Exe: FUN_00c633a0; unbestätigt].
static func dunkles_ritual_extra(hero) -> int:
	if hero == null or _spezialisierung(hero) != "DarkMystic": return 0
	return 2 * maxi(1, Rules_Held.von(hero).level)


## Manaregeneration pro Tag = Wissen (10 % des Maximums, 00_kompendium §3.1 / 20_helden §1 [Fan-Messung]); Manafülle
## (HERO_SKILL_MYSTICISM/BARBARIAN_MYSTICISM) ×2 [offiziell], Woche der Meditation ×2 (Rules_Weeks mana_regen_mult).
## [Annahme: Wissen = effektives Wissen inkl. Artefakte; Reihenfolge der Verdopplungen multiplikativ (×4 bei beidem).]
static func mana_regen_per_day(hero, week_id: String = "") -> int:
	if hero == null: return 0
	var e := Rules_Modifiers.hero_effective(hero)
	var regen := float(int(e.knowledge))
	if Rules_Skills.has_perk(hero, "HERO_SKILL_MYSTICISM") or Rules_Skills.has_perk(hero, "HERO_SKILL_BARBARIAN_MYSTICISM"): regen *= 2.0
	regen *= float(Rules_Weeks.week(week_id).get("mana_regen_mult", 1.0))
	return int(floor(regen))


## Tagesbeginn: Mana um die Regeneration erhöhen, höchstens bis zum Maximum. Mana über dem Maximum (Quelle der
## Erneuerung ×2, Arkane Vortrefflichkeit +100) bleibt unangetastet [Annahme: kein Abbau über dem Maximum].
static func regenerate(hero, week_id: String = "") -> int:
	if hero == null: return 0
	var h := Rules_Held.von(hero)
	var before := h.mana
	var mx := max_mana(hero)
	if before >= mx: return 0
	h.mana = mini(mx, before + mana_regen_per_day(hero, week_id))
	return h.mana - before


## S-600: Tagesbeginn in einer Stadt mit Magiergilde: Mana auf das Maximum, ein Überschuss (Quelle ×2) bleibt [Messung
## am Original: 25.09.2026, S-590 -- 5 → 20 am Morgen in der eigenen wie in der verbündeten Stadt, beim Betreten nichts].
## Liefert den Zuwachs.
static func gilde_auffuellen(hero) -> int:
	if hero == null: return 0
	var h := Rules_Held.von(hero)
	var vorher := h.mana
	h.mana = maxi(vorher, max_mana(hero))
	return h.mana - vorher


static func known_spells(hero) -> Array:
	if hero == null: return []
	var out: Array = Rules_Held.von(hero).zauber_lesen().duplicate()
	out.append_array(meister_massenzauber(hero))            # R-550
	for a in Rules_Artifacts.artefakt_zauber(hero):         # R-815: Folianten, Beschwörerband
		if not out.has(a): out.append(a)
	out.sort_custom(func(a, b):
		var sa := spell(a); var sb := spell(b)
		if int(sa.get("level", 9)) != int(sb.get("level", 9)): return int(sa.get("level", 9)) < int(sb.get("level", 9))
		return str(sa.get("school", "")) < str(sb.get("school", "")))
	return out


static func knows(hero, id: String) -> bool:
	return hero != null and (Rules_Held.von(hero).kennt_zauber(id) or meister_massenzauber(hero).has(id) \
		or Rules_Artifacts.artefakt_zauber(hero).has(id))


## R-550: Die Meister-Fähigkeiten der Dunkel- und Lichtmagie (MEISTER_ZAUBER) geben die Massenfassung der Zauber ihrer
## Liste, deren Grundzauber der Held kennt -- ohne Grundzauber keine Massenfassung [Messung am Original: 25.09.2026,
## KnowHeroSpell(Mass_Plague) wird mit Meister der Krankheit und bekanntem Verfall 1, Mass_Disrupting_Ray bleibt nil,
## solange Verwundbarkeit unbekannt ist; R-550]. Die Massenfassungen, die schon in `spells` stehen, zählen dort.
static func meister_massenzauber(hero) -> Array:
	var aus: Array = []
	if hero == null or not (hero is Dictionary): return aus
	var perks: Array = Rules_Held.von(hero).talente_lesen()
	if perks.is_empty(): return aus
	var eigene: Array = Rules_Held.von(hero).zauber_lesen()
	for perk in MEISTER_ZAUBER:
		if not perks.has(perk): continue
		for id in MEISTER_ZAUBER[perk]:
			var s := spell(str(id))
			if not bool(s.get("mass", false)) or eigene.has(str(id)) or aus.has(str(id)): continue
			if eigene.has(str(s.get("base", ""))): aus.append(str(id))
	return aus


## Höchster lernbarer Kreis einer Schule: 2 ohne Skill, 3/4/5 bei Basic/Advanced/Expert (30_magie §1.2).
static func max_level(hero, school: String) -> int:
	# Magische Einsicht (R-100): alle Zauber des dritten Kreises, ungeachtet der Schule [Daten-Text].
	if Rules_Skills.wirkt(hero, "HERO_SKILL_WISDOM"): return maxi(3, 2 + mastery(hero, school))
	return 2 + mastery(hero, school)


static func can_learn(hero, id: String) -> bool:
	var s := spell(id)
	if s.is_empty() or hero == null: return false
	return int(s.level) <= max_level(hero, str(s.school))


## Zauber ins Zauberbuch; liefert true, wenn neu gelernt.
static func learn(hero, id: String) -> bool:
	if not (hero is Dictionary) or spell(id).is_empty(): return false
	var buch := Rules_Held.von(hero).spells              # D-030: legt das Zauberbuch an, wenn es fehlt
	if buch.has(id): return false
	buch.append(id)
	return true


## Beim Stadtbesuch: alle Gildenzauber lernen, deren Kreis der Held beherrschen darf; Mana auffüllen (30_magie §1.1).
## guild: {level(int|String): [ids]}. Liefert die neu gelernten IDs.
## `auffuellen` false: nur lernen, das Mana bleibt -- die Gilde des Verbündeten (S-590: am Original lernte der Besucher
## Eile und Feuerfalle, das Mana blieb bei 5 von 20 [Messung am Original: 25.09.2026, A2M8]).
static func learn_from_guild(hero, guild: Dictionary, auffuellen := true) -> Array:
	var learned := []
	if hero == null: return learned
	for lvl in guild:
		for id in guild[lvl]:
			if can_learn(hero, str(id)) and learn(hero, str(id)): learned.append(str(id))
	if auffuellen: Rules_Held.von(hero).mana = maxi(Rules_Held.von(hero).mana, max_mana(hero))     # auffüllen, Überschuss (Quelle ×2) bleibt
	return learned


# ---------------------------------------------------------------- Werte je Meisterschaft
## Wert der Spalte m (0 keine … 3 Expert): Base + PerPower·P, m auf den letzten Eintrag gedeckelt (30_magie §2)
## [Exe: FUN_00ad4ec0/FUN_00ad4f30; bestätigt: Emulation (r17_zauberschaden, 4 560 Fälle, R-998)]; abgerundet wird erst in damage().
static func value(id: String, m: int, power: int, field: String = "damage") -> float:
	var s := spell(id)
	var arr = s.get(field)
	if not (arr is Array) or arr.is_empty(): return 0.0
	var e: Array = arr[clampi(m, 0, arr.size() - 1)]
	return float(e[0]) + float(e[1]) * float(power)


static func damage(id: String, m: int, power: int) -> int:
	return int(floor(value(id, m, power, "damage") + Rules_Damage.TRUNC_EPSILON))


## Dauer in Ini-10-Zügen (duration Base + PerPower·P, meist P). 0 → INF für Effekte „bis Kampfende“ (Verwundbarkeit).
static func duration(id: String, m: int, power: int) -> float:
	var s := spell(id)
	if not (s.get("duration") is Array): return INF
	var d := value(id, m, power, "duration")
	return d if d > 0.0 else INF


## Grundkosten des Zaubers aus den Spieldaten.
static func mana_cost(id: String) -> int:
	return int(spell(id).get("cost", 0))

# ---------------------------------------------------------------- Manakosten-Modifikatoren (Runde 18)
## Alle Quellen stammen aus den deutschen Originaltexten des Spiels
## (texts/Text/Game/Skills|Artifacts|Heroes/**/Description.txt):
##
##   Arkane Ausbildung (HERO_SKILL_ARCANE_TRAINING)     −20 % auf alle Zauber
##   Chaotische Zauber (HERO_SKILL_CHAOTIC_SPELLS)      zufällig 0…−50 %, beim Wirken ermittelt
##   Arkane Aufladung (HERO_SKILL_EMPOWERED_SPELLS)     ×2 auf Schadenszauber (dafür +50 % Schaden)
##   Meister-Fertigkeiten der Dunkel-/Lichtmagie        geben die Massenfassung; sie kostet 2 × den Grundzauber (K-905)
##   Ring der Magier (Ring_of_magi)                     ×0,5 auf alle Zauber
##   Spezialisierung Vorbildlicher Ritter (ParagonKnight) −1 auf Lichtmagie
##   Spezialisierung Stürmer (Beater, im Port Rusher)   ×0,5 auf Teleportation (R24)
##   Spezialisierung Handel um Macht (Power_Bargain)    −(5 % + 1 % je Heldenstufe) auf aufgeladene Zauber
##   Woche der Magie / von Macht und Magie              ×0,5      Woche des Äthers  ×2
##
## Reihenfolge (R24, K-905; wie `Kampf::f_00b75840` Konst::f_00ad4bb0 und danach die Kampfaufschläge ruft, jeder Schritt
## ganzzahlig, Ergebnis nie negativ, keine Untergrenze 1): Grundkosten -- die Massenfassung kostet 2 × den Grundzauber
## (`FUN_00ad3e50`), die aufgeladene Fassung ×2 (`FUN_00ad4230`) -- → Mondwoche (div 2 / ×2) → Stürmer-Teleportation div 2 →
## Ring der Magier div 2 → Handel um Macht (nur aufgeladen) → Arkane Ausbildung trunc(min(0,8f·K, K − 1)) (`kosten_schritte`)
## → Energiekanal ×0,75 → Versiegeln ×2 → Vorbildlicher Ritter −1 → Verderben (Stören) ×1,5 (`kampf_aufschlaege`). Chaotische
## Zauber stecken nicht in den Kosten, sondern würfeln beim Abbuchen (`chaos_kosten`, nur mit rng).
## „Elitezauberer“ (halbe Kosten für KREATUREN-Zauber) betrifft nicht den Helden und steht hier nicht.
## [Exe: Konst::f_00ad4bb0 0x00ad4bb0, Kampf::f_00b75840 0x00b75840; bestätigt: Emulation (k905_manakosten, 15738 Fälle, K-905)]
const PERK_ARKANE_AUSBILDUNG := "HERO_SKILL_ARCANE_TRAINING"
const PERK_CHAOTISCHE_ZAUBER := "HERO_SKILL_CHAOTIC_SPELLS"
const PERK_ARKANE_AUFLADUNG := "HERO_SKILL_EMPOWERED_SPELLS"
const ARTEFAKT_RING_DER_MAGIER := "ARTIFACT_RING_OF_MAGI"
## `HERO_SPEC_BEATER` (Nummer 13) heißt im Port `Rusher` (Gamor, Grok, „Stürmer“): Teleportation kostet
## die Hälfte [Daten-Text: Heroes/Specializations/Inferno/Beater] [Exe: Konst::f_00ad4bb0 0x00ad4bb0; bestätigt: Emulation (r24_kampfschrei_mana, 6586 Fälle, R-993)] (R24).
const SPEZ_STUERMER := "Rusher"
## R-130: Godric heisst in data/heroes.json `ParagonKnight`; die Abfrage stand bis dahin auf
## "White_Knight" und auf der Schule "SPELL_SCHOOL_LIGHT", waehrend spells.json "LIGHT" fuehrt --
## zweimal tot. Sinitar (`Catalyst`, Datenname PowerBargain): aufgeladene Zauber kosten
## −(5 % + 1 %·L) [Daten: PowerBargain_CostReduce 0,05, _CostReducePerLevel 0,01].
const SPEZ_VORBILDLICHER_RITTER := "ParagonKnight"
const SPEZ_BESCHLEUNIGER := "Catalyst"
## Meister-Fertigkeit -> Zauber, deren Massenfassung sie freigibt (`meister_massenzauber`). K-905: In die Kosten geht die Fertigkeit nicht
## ein -- die Massenfassung kostet 2 × den Grundzauber (`grundkosten`, `ist_massenfassung`), der Einzelzauber den Grundpreis.
## Die Originaltexte nennen die Zauber deutsch; hier stehen unsere Zauber-IDs (data/spells.json).
##   Meister des Geistes:   Verlangsamung, Verwirrung        Meister der Flüche: Schwäche, Leiden
##   Meister der Krankheit: Verfall, Verwundbarkeit          Meister des Zorns:  Rechtschaffene Stärke, Eile
##   Meister der Entsagung: Geschosse ablenken, Zähigkeit    Meister des Segens: Göttliche Kraft, Reinigung
## Fehlt ein Zauber bei uns noch, steht er trotzdem in der Liste – er wirkt dann einfach nicht.
const MEISTER_ZAUBER := {
	"HERO_SKILL_MASTER_OF_MIND": ["Slow", "Mass_Slow", "Forgetfulness", "Mass_Forgetfulness"],
	"HERO_SKILL_MASTER_OF_CURSES": ["Curse", "Mass_Curse", "Weakness", "Mass_Weakness"],
	"HERO_SKILL_MASTER_OF_SICKNESS": ["Plague", "Mass_Plague", "Disrupting_Ray", "Mass_Disrupting_Ray"],
	"HERO_SKILL_MASTER_OF_WRATH": ["Bloodlust", "Mass_Bloodlast", "Haste", "Mass_Haste"],
	"HERO_SKILL_MASTER_OF_ABJURATION": ["Deflect_Arrows", "Mass_Deflect_Arrows", "StoneSkin", "Mass_Stoneskin"],
	"HERO_SKILL_MASTER_OF_BLESSING": ["Bless", "Mass_Bless", "Dispel", "Mass_Dispel"]}

## K-905: Zauber, zu denen das Spiel eine aufgeladene Fassung kennt (`FUN_00ad4230`: SPELL_EMPOWERED_* → Grundzauber 1-10, 0xed,
## 0x117). Feuerwand hat keine -- sie wird im Original nicht verdoppelt, im Port bis K-905 als Zerstörungszauber schon.
## [Exe: FUN_00ad4230 0x00ad4230; bestätigt: Emulation (k905_manakosten, 15738 Fälle, K-905)]
const AUFGELADENE_FASSUNG := ["Magic_Arrow", "MagicFist", "Lightning_Bolt", "Ice_Bolt", "Fireball", "Frost_Ring",
	"Chain_Lightning_Hit", "Meteor_Shower", "Implosion", "Armageddon", "StoneSpikes", "DeepFreeze"]


## Hat dieser Zerstörungszauber eine aufgeladene Fassung (Arkane Aufladung)?
static func hat_aufgeladene_fassung(id: String) -> bool:
	var s := spell(id)
	return str(s.get("school", "")) == "DESTRUCTIVE" and AUFGELADENE_FASSUNG.has(str(s.get("base", id)))


## K-905: Grundkosten aus dem Datensatz. Bei der Massenfassung (Meister-Fertigkeiten) gilt der Datensatz des Grundzaubers --
## das Original liest den eigenen Kostenwert des Massenzaubers nie (`FUN_00ad3e50` liefert den Grundzauber, `add edi,edi` verdoppelt;
## die Spieldaten nennen Mass_Weakness 14 und Mass_Dispel 10 statt 10 und 20). Die Meister-Fertigkeit selbst wird nicht
## abgefragt: Verlangsamung allein kostet mit ihr nicht mehr.
## [Exe: Konst::f_00ad4bb0 0x00ad4bb0; bestätigt: Emulation (k905_manakosten, 15738 Fälle, K-905)]
static func grundkosten(id: String) -> int:
	return mana_cost(str(spell(id).get("base", id))) if ist_massenfassung(id) else mana_cost(id)


## K-905: ist dies die Massenfassung eines Zaubers (SPELL_MASS_*, `FUN_00ad3e50` ≠ 0)? Sie kostet das Doppelte des Grundzaubers.
static func ist_massenfassung(id: String) -> bool:
	var s := spell(id)
	return bool(s.get("mass", false)) and str(s.get("base", id)) != id


## K-905: Handel-um-Macht-Faktor clamp(1 − Basis − L·je, 0,5, 1) in float32 [Exe: Konst::f_00ad4bb0 0x00ad4bb0, Konstanten
## +0x900/+0x904; bestätigt: Emulation (k905_manakosten, 3360 Fälle, K-905)]; L < 1 gilt als 1 [Annahme: Port-Absicherung].
static func handel_um_macht_faktor(level: int, basis: float, je_stufe: float) -> float:
	return clampf(F.sub(F.sub(1.0, F.naechst(basis)), F.mul(float(maxi(1, level)), F.naechst(je_stufe))), 0.5, 1.0)


## Endgültige Manakosten eines Zaubers für diesen Helden (so, wie `Kampf::f_00b75840` sie anzeigt und abbucht).
##   week_id     – laufende Woche (Kampfwochen ändern die Kosten)
##   rng         – nur beim Abbuchen nötig: „Chaotische Zauber“ würfeln (`chaos_kosten`); der Zauberbuchpreis ohne rng
##                 zeigt wie im Original den vollen Betrag
## `gegner` (R-100): der feindliche Held -- sein Stören (×1,5) und Versiegeln (×2) verteuern die Schule.
static func mana_cost_for(hero, id: String, week_id: String = "", rng: RandomNumberGenerator = null, gegner = null,
		energiekanal: bool = false) -> int:
	return kosten_ab_grund(grundkosten(id), hero, id, week_id, rng, gegner, energiekanal)


## K-905: alles von mana_cost_for ab den Grundkosten `k` des Datensatzes (Prüfstelle der Emulation: beliebiges K, echter Held).
static func kosten_ab_grund(k: int, hero, id: String, week_id: String, rng: RandomNumberGenerator, gegner,
		energiekanal: bool) -> int:
	if k < 0: return 0         # K = 0 läuft durch: unter Versiegeln kostet auch ein Gratiszauber 1 (kampf_aufschlaege, delta)
	if ist_massenfassung(id): k *= 2                    # FUN_00ad3e50: Datensatz des Grundzaubers, verdoppelt
	var schule := str(spell(id).get("school", ""))
	var perks: Array = Rules_Held.von(hero).talente_lesen() if hero != null else []
	# Arkane Aufladung verdoppelt die Kosten der **Zerstoerungszauber** (die Befaehigung gehoert zur Zerstoerungsmagie)
	# [Daten: skills.json]. R-130: vorher stand hier `s.damage != 0` -- das Feld ist bei **jedem** Zauber eine Wertetabelle,
	# und `Array != 0` brach zur Laufzeit ab, sobald ein Held die Befaehigung trug. K-905: nur die Zauber mit aufgeladener
	# Fassung, vor der Woche (add edi,edi nach FUN_00ad4230) [Exe: Konst::f_00ad4bb0; bestätigt: Emulation (k905_manakosten)]
	var aufgeladen := perks.has(PERK_ARKANE_AUFLADUNG) and hat_aufgeladene_fassung(id)
	if aufgeladen: k *= 2
	var spez := _spezialisierung(hero) if hero != null else ""
	# Artefakte liegen als {Slot: ID} vor (Rules_Modifiers), ältere Testdaten als Liste.
	var arts: Array = Rules_Held.von(hero).artefakt_kennungen() if hero != null else []
	# Handel um Macht (Beschleuniger, R-130): −(5 % + 1 %·L) auf aufgeladene Zauber -- im Original der Faktor
	# clamp(1 − Basis − L·je, 0,5, 1), nur mit Spezialisierung 0x31 und aufgeladener Fassung (FUN_00ad4230 ≠ 0), Konstanten
	# +0x900/+0x904 [Exe: Konst::f_00ad4bb0 0x00ad4bb0; bestätigt: Emulation (k905_manakosten, 3360 Fälle, K-905)]
	var pb := 1.0
	if spez == SPEZ_BESCHLEUNIGER and aufgeladen:
		var c = Rules_Modifiers.SPEZ_DATEN[SPEZ_BESCHLEUNIGER]
		pb = handel_um_macht_faktor(Rules_Held.von(hero).level, float(c.kosten_basis), float(c.kosten_je_stufe))
	k = kosten_schritte(k, week_id, spez == SPEZ_STUERMER and id == "Teleport", arts.has(ARTEFAKT_RING_DER_MAGIER), pb,
		perks.has(PERK_ARKANE_AUSBILDUNG))
	var abzug := 0
	if hero != null and spez == SPEZ_VORBILDLICHER_RITTER and schule == "LIGHT":
		abzug = int(Rules_Modifiers.SPEZ_FAN[SPEZ_VORBILDLICHER_RITTER]["licht_mana"])
	k = kampf_aufschlaege(k, schule, energiekanal, gegner, abzug)
	if rng != null and perks.has(PERK_CHAOTISCHE_ZAUBER): k = chaos_kosten(k, rng)
	return k


## K-905: die Aufschläge des Kampfs in der Reihenfolge von `Kampf::f_00b75840`, nach Konst::f_00ad4bb0, je Schritt ganzzahlig:
## Energiekanal ×0,75 (abgeschnitten) → Versiegeln der Schule ×2 → Vorbildlicher Ritter −`abzug` → Verderben/Stören
## ×(1 + 0,5) (abgeschnitten) → max(0). `delta` bildet die Kleinstfälle des Originals ab: bleibt der Betrag beim Energiekanal
## gleich (nur bei 0), zählt −1; beim Versiegeln gleich (nur bei 0), +1 -- ein Zauber, der durch Woche, Ring oder Stürmer auf
## 0 fiel, kostet unter Versiegeln also 1. Rufe (Schule Kriegsrufe) laufen nicht hierüber (`Rules_Kampfschreie.manakosten`).
## [Exe: Kampf::f_00b75840 0x00b75840; bestätigt: Emulation (k905_manakosten, 15738 Fälle, K-905)]
static func kampf_aufschlaege(k: int, schule: String, energiekanal: bool, gegner, abzug: int) -> int:
	var delta := 0
	if energiekanal:
		var k2 := F.trunc_i(F.mul(float(k), F.naechst(Rules_Faehigkeiten.ENERGIEKANAL_MULT)))
		delta += (1 if k2 != k else 0) - 1
		k = k2
	var v: Dictionary = Rules_Skills.VERDERBEN.get(schule, {})
	var feind: bool = gegner != null and not v.is_empty()
	if feind and str(v.versiegeln) != "" and Rules_Skills.has_perk(gegner, str(v.versiegeln)):
		delta += 1 if k * 2 == k else 0
		k *= 2
	k -= abzug
	if feind and Rules_Skills.has_perk(gegner, str(v.stoeren)):
		k = F.trunc_i(F.mul(F.add(F.naechst(Rules_Skills.STOEREN_KOSTEN), 1.0), float(k)))
	return maxi(0, k + delta)


## Chaotische Zauber (HERO_SKILL_CHAOTIC_SPELLS, K-905): mit 50 % (FaehigkeitWurf, Wurf < 50 bei Rand(0,100)) kostet der Zauber
## trunc(r · K) mit r gleichverteilt in [0,6; 0,9] (float32), höchstens K − 1, mindestens 0. Das Original würfelt beim Abbuchen
## (`CCombatHero::vslot137_o284` 0x00dae760 im Kampf, `CHero::vslot88_o28` 0x00c25590 auf der Karte: dort Rand % 100 < 50 und
## 0,6f + 0,3f·u), nicht in der Kostenfunktion. Der Zauberbuchpreis zeigt den vollen Betrag.
## [Exe: CCombatHero::vslot137_o284 0x00dae760; Befehlsliste gelesen, unbestätigt (nicht emuliert)]
const CHAOS_CHANCE := 50
const CHAOS_VON := 0.6
const CHAOS_BIS := 0.9


static func chaos_kosten(k: int, rng: RandomNumberGenerator) -> int:
	if k <= 0 or rng == null: return k
	if not Rules_Damage.faehigkeit_wurf_hits_wurf(CHAOS_CHANCE, rng.randi_range(0, 100)): return k
	var r := F.naechst(rng.randf_range(F.naechst(CHAOS_VON), F.naechst(CHAOS_BIS)))
	return clampi(F.trunc_i(F.mul(r, float(k))), 0, k - 1)


## R24: die ganzzahligen Schritte von Konst::f_00ad4bb0 im Zauberzweig auf die Grundkosten K (aufgeladen schon ×2):
##   1. Mondwoche (`kosten_woche`)                        [bestätigt: Emulation (r24_kampfschrei_mana, R-993)]
##   2. Stürmer-Teleportation K div 2 (Zauber 0x20, Spezialisierung 0xd)          [bestätigt: dieselbe Emulation]
##   3. Artefakt FUN_00b4c270(0x2f) K div 2 = Ring der Magier (types.xml ArtifactEffect 47; ein oder zwei Ringe, einmal)
##                                                                         [bestätigt: Emulation (k905_manakosten, K-905)]
##   4. Handel um Macht: K = trunc(pb · K), pb = clamp(1 − Basis − L·je, 0,5, 1)  [bestätigt: Emulation (k905_manakosten, K-905)]
##   5. Arkane Ausbildung (Fertigkeit 0x2a): K = trunc(min(0,8f · K, K − 1))       [bestätigt: dieselbe Emulation]
##   6. max(0, K) -- keine Untergrenze 1 (cmovs)                                   [bestätigt: dieselbe Emulation]
## [Exe: Konst::f_00ad4bb0 0x00ad4bb0]
static func kosten_schritte(k: int, week_id: String, stuermer_teleport: bool, artefakt: bool, pb: float, arkan: bool) -> int:
	k = kosten_woche(k, week_id)
	if stuermer_teleport: k = k / 2
	if artefakt: k = k / 2
	if pb < 1.0: k = F.trunc_i(F.mul(pb, float(k)))
	if arkan: k = F.trunc_i(minf(F.mul(float(k), F.naechst(0.8)), float(k - 1)))
	return maxi(0, k)


## R24: Mondwoche auf ganzzahlige Kosten -- Faktor 0,5 als K div 2, 2 als 2K (`Rules_Weeks.zauberkosten_mult`), vor
## allen Nachlässen; ohne Woche unverändert. [Exe: FUN_00c76690 (aus Konst::f_00ad4bb0); bestätigt: Emulation
## (r24_kampfschrei_mana, R-993); dass das Argument die laufende Woche ist, ist abgeleitet]
static func kosten_woche(k: int, week_id: String) -> int:
	if week_id == "": return k
	var wm := Rules_Weeks.zauberkosten_mult(week_id)
	if wm == 0.5: return k / 2
	return int(floor(float(k) * wm))


## Die Spezialisierung steht zur Laufzeit unter `specialization` (town.gd, game_data.gd, duell.gd);
## ältere Testhelden tragen `spec`.
static func _spezialisierung(hero) -> String:
	return Rules_Held.von(hero).spezialisierung_mit_rueckfall()


## K-970: Zauber, die nur in der Belagerung wirken. Im Kampf ohne Mauern zeigt das Original das Erdbeben grau im Buch
## (Symbol entsättigt, Schnellinfo mit Beschreibung, ohne Grund), ein Klick darauf tut nichts, commandDoSpell lehnt ab
## („can't perform special 41 … for some deeply hidden reason“), das Mana bleibt [Messung am Original: 25.09.2026, K-970 --
## Einzelspieler, StartCombat gegen 5 Bauern, Mana 210/220 vor und nach Klick und Konsolenbefehl; G-710 im Sandfeld].
## Der Grund ist Wortlaut des Ports [Annahme]: das Original nennt keinen, nur die Beschreibung „Bei einer Belagerung …“.
const NUR_BELAGERUNG := ["Earthquake"]
const GRUND_NUR_BELAGERUNG := "Nur bei einer Belagerung"


## Grund, warum ein Kampfzauber an diesem Ort nicht wirkt (leer = wirkt): ein Belagerungszauber ohne Belagerung.
static func ort_grund(id: String, belagerung: bool) -> String:
	if not belagerung and NUR_BELAGERUNG.has(str(spell(id).get("base", id))): return GRUND_NUR_BELAGERUNG
	return ""


static func can_cast(hero, id: String) -> String:
	if hero == null: return "Kein Held"
	if not knows(hero, id): return "Zauber unbekannt"
	# R-480: der Bannzerstörer der Gegenseite hat den Zauber für diesen Kampf gesperrt (Rules_Kampf._bannzerstoerer).
	if Rules_Held.von(hero).kampf_gesperrt_lesen().has(id): return "In diesem Kampf gesperrt (Bannzerstörer)"
	var noetig := mana_cost_for(hero, id)
	if Rules_Held.von(hero).mana < noetig: return "Nicht genug Mana (%d nötig)" % noetig
	if not IMPLEMENTED.has(id): return "Noch nicht umgesetzt"
	# R-550: Ein Massenzauber über dem Kreis, den die Schule des Helden erlaubt, ist bekannt, aber nicht wirkbar
	# [Messung am Original: 24.09.2026 Kollektives Leiden und Kollektive Verwirrung (Kreis 3) ohne Dunkelmagie nicht im
	# Zauberbuch, commandDoSpell abgelehnt; 25.09.2026 mit Dunkelmagie wirkbar; Kreis 1 und 2 ohne Schule wirkbar. Die
	# Einzelzauber Blindheit (4) und Puppenspieler (5) wirkte derselbe Held ohne Schule -- die Grenze gilt nur für
	# Massenzauber, Deutung R-550].
	var s := spell(id)
	if bool(s.get("mass", false)) and int(s.get("level", 1)) > max_level(hero, str(s.get("school", ""))):
		return "Massenzauber braucht die Schule (Kreis %d)" % int(s.get("level", 1))
	return ""


## ATB-Aktionsart nach dem Zauber (10_kampf §2 / 50_offene §7): Massenzauber 0,5, sonst Zauberei-Stufe.
static func atb_kind(id: String) -> String:
	return "hero_mass_spell" if bool(spell(id).get("mass", false)) else "hero_spell"


# ---------------------------------------------------------------- Effekte (Rules_Effects-Dictionaries)
## Statuseffekt eines Segens/Fluchs für Meisterschaft m, Zauberkraft P, Heldenstufe L. {} wenn kein Effektzauber.
## `spez` (R-130) ist die Spezialisierung des Wirkenden: Windreiter staerkt die Eile, Seelentrinker
## das Leiden; ohne sie rechnet die Funktion wie vorher.
static func effect_for(id: String, m: int, power: int, caster_level: int = 1, spez: String = "") -> Dictionary:
	var s := spell(id)
	if s.is_empty(): return {}
	var base := str(s.get("base", id))
	var v := value(base, m, power, "damage")
	var dur := duration(base, m, power)
	var mods := {}
	var positive := true
	match base:
		"Haste":
			# Windreiter (Alaric, Freyda, Maeve; R-130): Eile +1 %·L des Wirkenden
			# [Daten: Expediter_HasteBonusPerLevel 0,01].
			if spez == "Windrider": v += Rules_Modifiers.je_stufe("Windrider", "eile_je_stufe", caster_level)
			mods = {"initiative_pct": v * 100.0}
		"Slow": mods = {"initiative_pct": -v * 100.0}; positive = false
		"Bless": mods = {"min_t": v}
		"Curse": mods = {"max_t": v}; positive = false
		"StoneSkin": mods = {"defence": v}
		"Bloodlust": mods = {"attack": v}
		"Weakness":
			mods = {"attack": -v}; positive = false
			# Seelentrinker (Raven, R-130): Leiden nimmt zusaetzlich ceil(L/3) Verteidigung
			# [Fan-Messung 50_offene §9; 20_helden §6.1 liest floor(L/3) -- Konflikt offen].
			if spez == "Souldrinker":
				mods["defence"] = -int(ceil(float(maxi(1, caster_level)) / float(Rules_Modifiers.SPEZ_FAN["Souldrinker"]["verteidigung_teiler"])))
		"Disrupting_Ray": mods = {"defence": -v}; positive = false
		"Sorrow": mods = {"luck": -v, "morale": -v}; positive = false
		"Deflect_Arrows": mods = {"ranged_taken_pct": -v * 100.0}
		"Plague": mods = {"dot": v}; positive = false
		"Regeneration": mods = {"regen_pct": 75.0 + 5.0 * float(power)}
		"Forgetfulness": mods = {"forget_pct": v}; positive = false
		"Blind": mods = {"blind": true}; positive = false
		"Vampirism": mods = {"lifesteal_pct": v}
		"AntiMagic": mods = {"antimagic_level": int(v)}
		"Berserk": mods = {"damage_pct": v * 100.0 * float(power)}; positive = false
		"Celestial_Shield":
			# Arkane Rüstung (R-010): nimmt 25/25/25/50 % jedes Schadens auf, bis die Schild-TP
			# 250+250P / 500+50P / 600+60P / 600+60P aufgebraucht sind [Daten: damage = Anteil, duration = Schild-TP;
			# 30_magie §5]; kein Zeitablauf, nur der Schild endet (Rules_Kampf.schaden_anwenden).
			mods = {"schild_anteil": v, "schild_tp": duration(base, m, power)}
			dur = INF
		"Hypnotize":
			# Puppenspieler (R-010): das Ziel wechselt die Seite; seine Initiative ×min(1, 0,01P/0,03P) [Daten: damage];
			# Dauer 0,15P/0,2P/0,25P/0,25P [Daten: duration] -- Rules_Kampf setzt und löst den Seitenwechsel.
			mods = {"hypnose": true, "initiative_pct": (minf(1.0, v) - 1.0) * 100.0}; positive = false
		_: return {}
	return Rules_Effects.make(base, str(s.get("name_de", base)), dur, positive, mods, int(s.get("level", 1)), caster_level)


# ---------------------------------------------------------------- Ziele, Resistenz, Schutz
## Zielgültigkeit: HOSTILE = Feindstapel, FRIEND = eigener Stapel, NEUTRAL = beliebiger Stapel.
static func valid_target(id: String, caster_side: int, target_side: int) -> bool:
	match str(spell(id).get("target", "HOSTILE")):
		"HOSTILE": return target_side != caster_side
		"FRIEND": return target_side == caster_side
		_: return true


## Ist der Stapel (Abilities) gegen den Zauber immun? Liefert den Grund oder "".
static func immunity_reason(id: String, abilities: Array) -> String:
	var s := spell(id)
	var base := str(s.get("base", id))
	if abilities.has("ABILITY_IMMUNITY_TO_MAGIC"): return "Magieimmunität"
	if PHYSICAL.has(base): return ""
	# K-540: Verzauberte Rüstung -- gegen alle Magie immun außer Schaden; Schadenszauber heilen ihn (Rules_Kampf).
	if abilities.has("ABILITY_ENCHANTED_OBSIDIAN") and str(s.get("kind", "")) != "damage": return "Verzauberte Rüstung"
	var el := str(s.get("element", "NONE"))
	if IMMUNITY_ABILITIES.has(el) and abilities.has(IMMUNITY_ABILITIES[el]): return "Immunität gegen %s" % _element_de(el)
	# R45: je Zauber die eigene Liste; fehlt ein Eintrag, gilt kein Verbot.
	for ab in ZIELVERBOT_JE_ZAUBER.get(base, []):
		if abilities.has(str(ab)): return "nicht lebend"
	if base == "Vampirism" and (abilities.has("ABILITY_MECHANICAL") or abilities.has("ABILITY_ELEMENTAL")): return "nicht lebend"
	if base == "Slow" and abilities.has("ABILITY_IMMUNITY_TO_SLOW"): return "Immunität gegen Verlangsamung"
	if base == "Blind" and abilities.has("ABILITY_IMMUNITY_TO_BLIND"): return "Immunität gegen Blindheit"
	if base == "Curse" and abilities.has("ABILITY_IMMUNITY_TO_CURSE"): return "Immunität gegen Schwäche"
	if base == "Berserk" and (abilities.has("ABILITY_IMMUNITY_TO_BERSERK") or abilities.has("ABILITY_IMMUNITY_TO_MIND_CONTROL")): return "Immunität"
	if base == "Hypnotize" and (abilities.has("ABILITY_IMMUNITY_TO_HYPNOTIZE") or abilities.has("ABILITY_IMMUNITY_TO_MIND_CONTROL")): return "Immunität"
	if base == "Holy_Word" and not (abilities.has("ABILITY_UNDEAD") or abilities.has("ABILITY_DEMONIC")): return "nur Untote und Dämonen"
	if base == "Unholy_Word" and (abilities.has("ABILITY_UNDEAD") or abilities.has("ABILITY_DEMONIC")): return "nicht gegen Untote und Dämonen"
	return ""


static func _element_de(el: String) -> String:
	return {"FIRE": "Feuer", "WATER": "Wasser", "AIR": "Luft", "EARTH": "Erde"}.get(el, el)


## Magieschutz eines Stapels (0..1) aus Fähigkeiten: Magic-proof 25/50/75 %, Feuerschutz 50 % gegen Feuer;
## Stapelung 1 − P = Π(1 − Pi) (50_offene §8).
static func protection(abilities: Array, element: String = "NONE") -> float:
	var keep := 1.0
	for a in PROOF_ABILITIES:
		if abilities.has(a): keep *= 1.0 - float(PROOF_ABILITIES[a])
	if element == "FIRE" and abilities.has("ABILITY_FIRE_PROOF_50"): keep *= 0.5
	return 1.0 - keep


## Kombination natürlicher Schutz N mit Zusatzschutz P: Gesamt = N + (1−N)·P (30_magie §1.6).
static func combine_protection(natural: float, extra: float) -> float:
	return natural + (1.0 - natural) * extra


## Schadensminderung durch Schutz; Zornesfaust/Steinsplitter ignorieren ihn. K-907: wie der Zauberschaden des
## Originals -- der Schutz geht als ganze Prozent r = clamp(trunc(prot · 100), 0, 100) ein (WiderstandWurf), der
## Schaden ist trunc((1 − r/100) · S) in float32 zur Null, **ohne** Rundungszuschlag (+0,5 hat nur der Schlagzusatz
## Kampf::f_00b7dc10, im Port Rules_Kampf.zauberschaden_nach_widerstand). [Exe: Kampf::f_00b7d030 0x00b7d030,
## Regeln::WiderstandWurf 0x00b7d870; bestätigt: Emulation (k907_zauberschaden, 1617 Fälle, K-907)]
static func reduce_damage(id: String, dmg: int, prot: float) -> int:
	if PHYSICAL.has(str(spell(id).get("base", id))): return dmg
	return schaden_nach_schutz(dmg, schutz_prozent(prot))


## K-907: Schutzanteil (0..1) als ganze Prozent, wie WiderstandWurf ihn zurückgibt: clamp(trunc(f32(prot) · 100), 0, 100)
## in float32 zur Null. Ein Anteil, der als Dezimalbruch in double vorliegt, kann dabei 1 verlieren (0,29 → 28) -- so
## rechnet auch das Original mit float32-Anteilen. [Exe: Regeln::WiderstandWurf 0x00b7d870; bestätigt: Emulation
## (nz2_invocation_widerstand, R-993; k907_zauberschaden, K-907)]
static func schutz_prozent(prot: float) -> int:
	return clampi(F.trunc_i(F.mul(F.naechst(clampf(prot, 0.0, 1.0)), 100.0)), 0, 100)


## K-907: Zauberschaden nach dem Widerstandswurf, Kampf::f_00b7d030: S' = trunc((1 − r/100) · S), dann
## trunc(S' · faktor) (Faktor = viertes Argument, fast alle Zauber 1,0) -- float32 zur Null, kein +0,5.
## [Exe: Kampf::f_00b7d030 0x00b7d030 (0x00b7d0b7..0x00b7d0ee); bestätigt: Emulation (k907_zauberschaden, 897 Fälle, K-907)]
static func schaden_nach_schutz(dmg: int, r: int, faktor: float = 1.0) -> int:
	var s := F.trunc_i(F.mul(F.sub(1.0, F.div(float(r), 100.0)), F.r(float(dmg))))
	if faktor == 1.0: return s
	return F.trunc_i(F.mul(F.r(float(s)), F.naechst(faktor)))


## Magieresistenz: additive Chance, dass der Zauber komplett fehlschlägt (30_magie §1.6; Einhorn-Aura 30 %).
## Ein Anteil 0..1; `resisted` wuerfelt ihn in ganzen Prozent (`Rand(1,100) < Chance`, R-998).
static func resistance(abilities: Array, extra: float = 0.0) -> float:
	var r := extra
	if abilities.has("ABILITY_AURA_OF_MAGIC_RESISTANCE"): r += 0.3
	return clampf(r, 0.0, 1.0)


## R3 (K-340): der Widerstandswurf des Originals hat **drei** Schichten um den eigentlichen
## Wurf: `WiderstandChance` liefert in Sonderfaellen 100 (widerstanden, ohne Wurf) oder 0
## (kein Widerstand), und misslingt der Wurf, wuerfelt ein Ziel-Held mit **Zwergenglueck**
## ein zweites Mal. [Exe: Regeln::WiderstandWurf 0x00b7d870; bestätigt: Emulation (r3_widerstand, 3012 Fälle,
## R-998); Regeln::WiderstandChance 0x00b86fd0; unbestaetigt]
##
## Der Wurf ist ganzzahlig wie im Original: widerstanden, wenn `Rand(1,100) < Chance` -- am Originalcode
## beobachtet (R-998, Probe r3_widerstand). Chance 100 widersteht ohne Wurf, Chance <= 0 nie, ebenfalls ohne Wurf;
## Zwergenglueck wuerfelt nur nach einem misslungenen ersten Wurf ein zweites Mal gegen **dieselbe** Chance
## (P = 1 − (1−p)², keine Verdopplung). Bis R-998 wuerfelte der Port `randf() < r` und widerstand damit auch bei
## Wurf = Chance (c % statt (c−1) %). Dass (c−1) % herauskommt, setzt voraus, dass Rand(1,100) beide Grenzen
## einschliesst (Dekompilat 0x00c300d0, 40_regelfunde.md; in der Probe ist Rand ein Stummel) -- so wuerfelt
## `randi_range(1, 100)`. Der Portwiderstand ist ein Anteil aus mehreren Quellen (Aura, `extra`); er geht auf ganze
## Prozent gerundet in den Wurf [Annahme: Rundung -- was `WiderstandChance` im Original liefert, ist gestummelt
## geblieben]. Die Einhorn-Aura (30) widersteht damit zu 29 %, falls das Original fuer sie genau 30 liefert.
const WIDERSTAND_WURF_MAX := 100       # Rand(1,100) [Exe: Regeln::WiderstandWurf 0x00b7d870; bestätigt: Emulation (r3_widerstand, R-998)]


static func resisted(id: String, abilities: Array, rng: RandomNumberGenerator, extra: float = 0.0,
		ziel_held = null, wurfmodus: int = 0) -> bool:
	if PHYSICAL.has(str(spell(id).get("base", id))): return false
	var c := widerstand_chance_pct(id, abilities, wurfmodus)
	if c < 0:                                      # nichts Besonderes: der gewoehnliche Widerstand in ganzen Prozent
		c = roundi(resistance(abilities, extra) * 100.0)
	if c >= 100: return true                       # widerstanden ohne Wurf
	if c <= 0: return false                        # kein Widerstand, ohne Wurf
	if resisted_wurf(c, rng.randi_range(1, WIDERSTAND_WURF_MAX)): return true
	# Zwergenglueck: ein zweiter Wurf gegen dieselbe Chance, wenn der erste misslang.
	if Rules_Skills.has_perk(ziel_held, ZWERGENGLUECK_PERK): return resisted_wurf(c, rng.randi_range(1, WIDERSTAND_WURF_MAX))
	return false


## Reine Form eines Widerstandswurfs (R3, R-998): widersteht das Ziel bei der ganzzahligen Chance `chance_pct` mit
## dem Wurf `wurf` (1..100)? Chance >= 100 immer (bei genau 100 wuerfelt das Original gar nicht, darueber wuerfelt
## es und widersteht trotzdem), Chance <= 0 nie, sonst `wurf < chance_pct`.
## [Exe: Regeln::WiderstandWurf 0x00b7d870; bestätigt: Emulation (r3_widerstand, 3012 Fälle, R-998)]
static func resisted_wurf(chance_pct: int, wurf: int) -> bool:
	if chance_pct >= 100: return true
	return chance_pct > 0 and wurf < chance_pct


## Die Sonderfaelle von `WiderstandChance` (R3), soweit gelesen: 100 = widersteht immer,
## 0 = widersteht nie, -1 = nichts Besonderes (dann gilt der gewoehnliche Widerstand).
## Unheiliges Wort gegen Untote und Daemonen und Heiliges Wort gegen alles **ausser**
## Untoten, Daemonischen und Faehigkeit 105 (Nummer im Befund nicht aufgeloest) liefern 100 --
## im Port deckt `immunity_reason` denselben Ausgang ueber die **Immunitaet** ab; beide Wege
## fuehren zum selben Ergebnis, und hier steht der des Befunds.
static func widerstand_chance_pct(id: String, abilities: Array, wurfmodus: int = 0) -> int:
	if wurfmodus == 2: return 0
	var base := str(spell(id).get("base", id))
	var untot_oder_daemon: bool = abilities.has("ABILITY_UNDEAD") or abilities.has("ABILITY_DEMONIC")
	if base == "Unholy_Word" and untot_oder_daemon: return 100
	if base == "Holy_Word" and not untot_oder_daemon: return 100
	return -1




# ---------------------------------------------------------------- Fläche
## Zellen einer Flächenwirkung relativ zum Zielfeld: 3x3, 5x5, ring (8 Nachbarn ohne Zentrum), cross (Zentrum + 4).
## R-010 (R33): Feuerwall und Klingenwall treffen die senkrechte Dreierlinie -- spells.json führt für den
## Klingenwall keine Fläche (Spell.xdb nennt sie nicht), deshalb steht das Muster hier [Exe: Kampf::f_00b7be30].
const LINIE3 := ["Firewall", "BladeBarrier"]


static func area_cells(id: String, center: Vector2i) -> Array:
	var out := []
	var form := "line3" if LINIE3.has(str(spell(id).get("base", id))) else str(spell(id).get("area", ""))
	match form:
		"3x3", "5x5", "ring":
			var r := 2 if form == "5x5" else 1
			var ring := form == "ring"
			for dx in range(-r, r + 1):
				for dy in range(-r, r + 1):
					if ring and dx == 0 and dy == 0: continue
					out.append(center + Vector2i(dx, dy))
		"cross":
			out = [center, center + Vector2i(1, 0), center + Vector2i(-1, 0), center + Vector2i(0, 1), center + Vector2i(0, -1)]
		"line3":
			# R33 (R-010): senkrechte Dreierlinie -- Zielfeld, darüber, darunter (Feuerwall, Klingenwall)
			# [Exe: Kampf::f_00b7be30; bestaetigt: Emulation (r33_flaechenzauber_felder, 3336 Faelle, R-993)].
			out = [center, center + Vector2i(0, -1), center + Vector2i(0, 1)]
		_: out = [center]
	return out


static func is_area(id: String) -> bool:
	var a := str(spell(id).get("area", ""))
	return a != "" and a != "all"


static func hits_all(id: String) -> bool:
	return str(spell(id).get("area", "")) == "all"


# ---------------------------------------------------------------- Heilung / Auferstehung
## Auferstehung/Tote erwecken (50_offene §8): r startet 1, −0,1 je Auferstehung, −0,2 je Tote erwecken;
## maxTP_eff = round(r·maxTP), mindestens floor(1 %·maxTP) und ≥ 1. `uses`: {"Resurrect": n, "Animate_Dead": n}.
static func effective_max_hp(max_hp: int, uses: Dictionary) -> int:
	var r := 1.0
	for k in uses: r -= float(RESURRECT_REDUCTION.get(k, 0.0)) * int(uses[k])
	return maxi(maxi(1, int(floor(0.01 * max_hp))), int(round(r * float(max_hp))))


## Heilung anwenden: heilt/erweckt bis maximal start_count Kreaturen. Liefert {count, top_hp, raised}.
static func heal(count: int, top_hp: int, hp: int, start_count: int, amount: int) -> Dictionary:
	var total := (count - 1) * hp + top_hp if count > 0 else 0
	var new_total := mini(total + amount, start_count * hp)
	var nc := int(ceil(float(new_total) / float(hp)))
	return {"count": nc, "top_hp": new_total - (nc - 1) * hp, "raised": nc - count}


static func phantom_start_atb(hero_level: int) -> float:
	return PHANTOM_ATB_BASE + PHANTOM_ATB_PER_LEVEL * float(hero_level)


# ---------------------------------------------------------------- Magiergilde (50_offene §3)
## Zieht die Zauber einer Gildenstufe: je gebundener Schule ein Zauber; Stufe 1–3 zusätzlich ein Zufallszauber aus
## den beiden anderen Schulen; Bibliothek +1 aus allen vier Schulen. Gleichverteilung innerhalb der Schule [Annahme].
## Liefert eine Liste von IDs (ohne Massenvarianten).
static func guild_draw(faction: String, level: int, rng: RandomNumberGenerator, library: bool = false, exclude: Array = []) -> Array:
	var bound: Array = FACTION_SCHOOLS.get(faction, [])
	if bound.is_empty(): return []
	var out := []
	var taken: Array = exclude.duplicate()
	for sc in bound:
		var pick := _pick(spells_of(sc, level), taken, rng)
		if pick != "": out.append(pick); taken.append(pick)
	if level <= 3:
		var others := []
		for sc in SCHOOLS:
			if not bound.has(sc): others.append_array(spells_of(sc, level))
		var pick := _pick(others, taken, rng)
		if pick != "": out.append(pick); taken.append(pick)
	if library:
		var all := []
		for sc in SCHOOLS: all.append_array(spells_of(sc, level))
		var pick := _pick(all, taken, rng)
		if pick != "": out.append(pick); taken.append(pick)
	return out


static func _pick(cands: Array, taken: Array, rng: RandomNumberGenerator) -> String:
	var free := cands.filter(func(id): return not taken.has(id))
	if free.is_empty(): return ""
	return str(free[rng.randi_range(0, free.size() - 1)])


static func guild_slots(level: int, library: bool = false) -> int:
	if level < 1 or level > 5: return 0
	return GUILD_SLOTS[level] + (1 if library else 0)


# ---------------------------------------------------------------- Texte
## Kurzbeschreibung für das Zauberbuch, z. B. "Zerstörung 1 · 4 Mana · 56 Schaden" oder "Licht 1 · 4 Mana · Ini +20 % für 3 Züge".
static func short_effect(id: String, hero) -> String:
	var s := spell(id)
	if s.is_empty(): return id
	# R35 (R-260): die Anzeige muss **denselben** Zauber nennen, den die Rechnung meint. Ohne die
	# Kennung zeigte das Zauberbuch einen Wert, der von der Wirkung abweicht, sobald ein Zuschlag
	# je Zauber oder Schule greift -- ein stiller Widerspruch zwischen Anzeige und Kampf.
	var m := mastery(hero, str(s.school)); var p := spellpower(hero, id)
	var base := str(s.get("base", id))
	var txt := ""
	match str(s.kind):
		"damage":
			txt = "%d Schaden" % damage(base, m, p)
			if hits_all(id): txt += " auf alle"
			elif is_area(id): txt += " (Fläche %s)" % str(s.area)
		"buff", "debuff":
			var e := effect_for(id, m, p)
			txt = Rules_Effects.describe(e) if not e.is_empty() else "Effekt"
		"heal": txt = "%d TP heilen" % damage(base, m, p)
		"summon": txt = "Phantom bis Stufe %d" % int(value(base, m, p)) if base == "Phantom" else "Beschwörung"
		_: txt = "Reinigung %d %%" % int(value(base, m, p) * 100) if base == "Dispel" else "–"
	return "%s %d · %d Mana · %s%s" % [SCHOOL_DE.get(s.school, s.school), int(s.level), int(s.cost), txt,
		" [Massenzauber]" if bool(s.get("mass", false)) else ""]
