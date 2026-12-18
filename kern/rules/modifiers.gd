## Rules_Modifiers – effektive Heldenwerte und Armee-Boni aus Fertigkeiten, Fähigkeiten, Artefakten (+Sets) und
## Spezialisierung (reine Logik, keine Nodes).
##
## Quellen: mechanik_docs/20_helden_skills.md §2 (Stufenwerte: Angriff +5/10/15 % Nahkampfschaden `SkillOffence`,
## Verteidigung −10/20/30 % erlittener Nahkampfschaden, Glück/Führungskraft +1/2/3, Landkunde +10/20/30 %, Zauberei),
## §3.2 (Schießkunst +20 %, Ausweichen −20 %, Lebenskraft +2 TP, Kampfrausch ±1 Schaden, Vermögen +250 Gold),
## §4.1 (Gegenschlag: Gegenwehr +5/10/20/25 %), §6.1 + 50_offene §9 (Spezialisierungen), §7 (Artefakte, Sets),
## 00_kompendium §1.2 (Bewegung: 2500 BP; seit R-875 nach der EXE: Landkunde → 2750/3000/3250, Stiefel ×1,25 danach →
## 3125/3437/3750/4062 -- float32, nach jedem Faktor abgeschnitten; Kundschafter halbiert den Gelände-Malus, Stiefel des
## Freien Weges heben ihn auf).
##
## Anm.: Die Aufgabenstellung nannte für Angriff +10/20/30 % – die Daten (`SkillOffence 0.05/0.1/0.15`, Doc §2 und die
## deutschen Skilltexte) sagen 5/10/15 %; hier gelten die Daten.
class_name Rules_Modifiers
extends RefCounted

const F := preload("res://rules/f32.gd")   ## float32 wie im Original (Tagesbewegung, R-998)

const BASE_MOVEMENT := 2500
## Golems der Akademie [Daten: creatures.json] -- Marsch der Golems (R-100).
const GOLEME := ["Academy/Iron_Golem", "Academy/Steel_Golem", "Academy/3rd/ObsidianGolem"]
const OFFENCE_PCT: Array[int] = [0, 5, 10, 15]
const DEFENCE_PCT: Array[int] = [0, 10, 20, 30]
const RETALIATION_PCT: Array[int] = [0, 5, 10, 20, 25]     # Gegenschlag Basic..Ultimate
const SORCERY_ATB: Array[float] = [0.0, 0.1, 0.2, 0.3]

const SKILL := {"offence": "HERO_SKILL_OFFENCE", "defence": "HERO_SKILL_DEFENCE", "luck": "HERO_SKILL_LUCK",
	"leadership": "HERO_SKILL_LEADERSHIP", "logistics": "HERO_SKILL_LOGISTICS", "sorcery": "HERO_SKILL_SORCERY",
	"training": "HERO_SKILL_TRAINING"}
const PERK := {"pathfinding": "HERO_SKILL_PATHFINDING", "archery": "HERO_SKILL_ARCHERY", "evasion": "HERO_SKILL_EVASION",
	"toughness": "HERO_SKILL_TOUGHNESS", "frenzy": "HERO_SKILL_FRENZY", "estates": "HERO_SKILL_ESTATES",
	"protection": "HERO_SKILL_PROTECTION", "intelligence": "HERO_SKILL_INTELLIGENCE", "holy_charge": "HERO_SKILL_HOLY_CHARGE"}

## Stufenmuster der Spieldaten (R25): `Wert = Base + PerDividedLevel · floor(L / LevelDivisor)`
## [Exe: Konst::f_00ad4bb0 0x00ad4bb0, 0x00bc3dc0, 0x00bc6a90; unbestätigt]. Rules_Kampfschreie
## rechnet dasselbe auf einem Datenknoten aus rassen.json; hier stehen die drei Zahlen je
## Spezialisierung als Konstante (SPEZ_DATEN), weil RPGStats.json nicht als Datei im Port liegt.
static func stufenwert(basis: float, je_stufe: float, teiler: int, level: int) -> float:
	return basis + je_stufe * floor(float(maxi(1, level)) / float(maxi(1, teiler)))


## Zahlen der Spezialisierungen aus den Spieldaten (R-130). Schlüssel = `spec_id` aus
## data/heroes.json (Ebene 1 der drei Namensebenen); der Datenname (Ebene 2) steht im Kommentar,
## damit die Brücke nachprüfbar bleibt. Jeder Wert:
## `[Daten: RPGStats.json DefaultStats.xdb/combat/HeroSpecializations/<Klasse>/<Blatt>]`.
## Dreiergruppen `[Base, LevelDivisor, PerDividedLevel]` folgen `stufenwert`; „Base 0" heißt,
## das Blatt `…Base` existiert und ist 0. Portalhüter fehlt hier: seine Zahl liegt im Block
## `gating` von rassen.json und wirkt in Rules_Rassen.gating_anteil.
const SPEZ_DATEN := {
	"Windspeaker": {"initiative_je_stufe": 0.005},                  # Wizard/FeatherMage_InitiativeBonusPerLevel (Base 0)
	"ShadowDancer": {"fernschaden_je_stufe": 0.02},                  # Warlock/Evasive_DamageReducePerLevel (Base 0)
	"Pounder": {"heldenangriff_je_stufe": 0.05},                     # Barbarian/Offender_HeroAttackDamageBonusPerLevel
	"SwiftStriker": {"atb_je_stufe": 0.01},                          # Ranger/Waylayer_ATBShiftPerLevel (Base 0)
	"CentaurCommander": {"atb_je_stufe": 0.01},                      # Barbarian/CentaurMistress_StartATBBonusPerHeroLevel
	"BorderGuard": {"verteidigung_je_stufe": 1, "teiler": 2, "entfernung_tage": 1},   # Runemage/BorderGuard_DefenceBonusPerLevel, _LevelDivisor, _DistanceFromCityInDays
	"Catalyst": {"kosten_basis": 0.05, "kosten_je_stufe": 0.01},     # Warlock/PowerBargain_CostReduce, _CostReducePerLevel
	"Windrider": {"eile_je_stufe": 0.01},                            # Knight/Expediter_HasteBonusPerLevel
	"RuneArtist": {"feine_rune_basis": 0.2, "feine_rune_je_stufe": 0.01},   # Runemage/Economist_FineRuneChanceBonusBase, …PerLevel
	"FlameWielder": {"zauberkraft": [1, 3, 1]},                      # Wizard/WeilderOfFire_FireballSpellpowerBonus
	"MasterofElements": {"zauberkraft": [1, 3, 1], "elementare": [1, 3, 1]},   # Wizard/MasterOfElements_SpellpowerBonus, _NumElementals
	"Reanimator": {"zauberkraft": [1, 5, 1]},                        # Necromancer/Reanimator_SpellpowerBonus, …LevelDivisor, …PerLevel
	"IronMaiden": {"zauberkraft": [-1, 5, 1]},                       # Demonlord/Bombardier_FireballSpellpower, …LevelDivisor, …PerLevel
	"Disrupter": {"schaden": [10, 3, 10]},                           # Wizard/Disrupter_Damage, _DamageLevelDivisor, _DamagePerLevel
	"Mystic": {"mana": [1, 3, 1]},                                   # Wizard/Inexhaustible_ManaRestorePerTurn
	"Mindreaver": {"mana_je_stufe": 1},                              # Demonlord/Hypnotist_ManaDrainPerLevel
	"WyvernTamer": {"tp": [1, 1, 2]},                                # Barbarian/WyvernTamer_HealthBonus (Teiler 1: R25 widerlegt die Fanangabe 2·L−1)
	"BloodDrinker": {"angriff": [1, 6, 1]},                          # Barbarian/Blooddrinker_OffenceBonusPerStack
	"GoblinKing": {"goblins": [1, 1, 1], "treulosigkeit_je_stufe": 0.01},   # Barbarian/GoblinKing_GoblinsWeeklyIncome, _TreacheryBonusPerLevel
	"Soulhunter": {"gespenster": [0, 1, 1]},                         # Necromancer/Soulhunter_ManesSummonedBase, …PerLevel
	"SwarmQueen": {"schaden_je_stufe": 0.05, "atb_je_drei_stufen": 0.02},   # Ranger/CallOfTheWasp_DamageBonusPerLevel, _ATBReducePerLevel3
	"SwordofSylanna": {"schaden_je_stufe": 0.02},                    # Ranger/ForestGuardian_DamageBonusPerHeroLevel (Base 0)
	"PoisonMaster": {"chance_basis": 0.1, "chance_je_stufe": 0.02},  # Warlock/Poisoner_PlagueProb, _PlagueProbPerLevel
	"SacredHammer": {"chance_basis": 0.2, "chance_je_stufe": 0.03, "zauber": "Bloodlust"},   # Runemage/SacredHammer_ChanceToCastBase, …PerLevel, _SpellToCast (SPELL_BLOODLUST = Rechtschaffene Stärke)
	"SpellTwister": {"chance_basis": 0.4, "chance_je_stufe": 0.02},  # Wizard/Radiant_MirrorProb, _MirrorProbPerLevel
	"GoldenTongue": {"diplomatie_je_stufe": 0.1},                    # Runemage/Courtier_DiplomacyBonusPerLevel
	"MasteroftheRunes": {"chance_extra_rune": 0.25},                 # Runemage/Researcher_ChanceToGetExtraRune
	"KingoftheStoneHalls": {"rune": "SPELL_RUNE_OF_STUNNING"},       # Runemage/MountainKing_ActiveRune
	"AvatarOfDeath": {"mana_je_stufe": 2},                           # Necromancer/AvatarOfDeath_ManaCostPerLevel
	"Warchief": {"kosten": [1, 4, 1]},                               # Barbarian/WarLeader_WarcryCostReducePerHeroLevel (wirkt in Rules_Kampfschreie)
}

## Zahlen, die **kein** Datenblatt tragen -- nur die Fanquellen nennen sie
## (20_helden_skills §6.1 / 50_offene §9) [Fan-Messung]:
const SPEZ_FAN := {
	"Protector": {"tp_je_stufen": 5},               # +1 TP je 5 Heldenstufen, dazu der Kommandant
	"BelovedofthePeople": {"gold_je_bauer": 1},     # +1 Gold je Bauer und Tag, dazu der Kommandant
	"ChosenofChaos": {"glueck": 1},                 # +1 Glück, Held und Armee
	"DemonHunter": {"wut_basis": 10, "wut_je_stufe": 2},   # Wutgewinn +10+2·L, wenn Dämonen im Kampf sind
	"Embalmer": {"heilung_je_stufe": 5},            # Zelt +5·L TP (auch Seuchenzelt)
	"SiegeEngineer": {"balliste_angriff_je_stufe": 1, "katapult_chance_je_stufe": 0.02},
	"Souldrinker": {"verteidigung_teiler": 3},      # Leiden nimmt zusätzlich ceil(L/3) Verteidigung (50O; 20H: floor)
	"DeathLord": {"beitritt_basis": 0.5, "beitritt_je_stufe": 0.02},
	"StormofArrows": {"schaden_basis": 0.2, "schaden_je_stufe": 0.02},
	"ParagonKnight": {"licht_mana": 1, "segnung_faktor": 2},
}


## Stufenmuster-Wert einer Spezialisierung: `feld` ist eine Dreiergruppe in SPEZ_DATEN.
static func stufen(id: String, feld: String, level: int) -> float:
	var t = SPEZ_DATEN.get(id, {}).get(feld, [])
	if not (t is Array) or t.size() != 3: return 0.0
	return stufenwert(float(t[0]), float(t[2]), int(t[1]), level)


## Wert, der linear mit der Heldenstufe wächst (Blatt `…PerLevel`, Base 0).
static func je_stufe(id: String, feld: String, level: int) -> float:
	return float(SPEZ_DATEN.get(id, {}).get(feld, 0.0)) * float(maxi(1, level))


## Chance `basis + je_stufe · L` (Giftmischer, Heiliger Hammer, Bannreflektor), auf 1 gedeckelt.
static func chance(id: String, level: int) -> float:
	var d = SPEZ_DATEN.get(id, {})
	return minf(1.0, float(d.get("chance_basis", 0.0)) + float(d.get("chance_je_stufe", 0.0)) * float(maxi(1, level)))


## Eiserne Jungfrau (Deleb): Zauberkraft des Ballisten-Feuerballs `max(1, −1 + floor(L/5))`
## [Daten: Bombardier_FireballSpellpower −1, …LevelDivisor 5, …PerLevel 1; Rundung R25-Muster
## [Annahme] -- 50_offene §9 liest `max(1, ceil(L/5) − 2)`, das weicht ab L = 20 ab].
static func eiserne_jungfrau_zauberkraft(level: int) -> int:
	return maxi(1, int(stufen("IronMaiden", "zauberkraft", level)))


## Grenzwächter (Wulfstan): +ceil(L/2) Verteidigung, sobald der Held mindestens einen Tagesmarsch
## von der eigenen Stadt entfernt steht. Die Entfernung kennt nur die Karte -- sie ist Eingang,
## nicht Annahme [Daten: BorderGuard_DefenceBonusPerLevel 1, _LevelDivisor 2,
## _DistanceFromCityInDays 1; Rundung ceil: Fan-Angabe beider Docs, R25-Muster ergäbe floor].
static func grenzwaechter_verteidigung(level: int, entfernung_tage: float) -> int:
	var d = SPEZ_DATEN.BorderGuard
	if entfernung_tage < float(d.entfernung_tage): return 0
	return int(ceil(float(maxi(1, level)) / float(d.teiler))) * int(d.verteidigung_je_stufe)

## R-992: Tagesmaersche von der naechsten eigenen Stadt -- Luftlinie in Feldern (Tschebyschew; eine andere Etage zaehlt
## wie Rules_Magic.naechste_stadt einen Stockwerkabstand dazu) zu 100 BP je Feld gegen die Tagesbewegung [Annahme: der
## Tagesmarsch des Originals ist nicht gemessen; ein Weg statt der Luftlinie waere nur laenger]. Ohne eigene Stadt
## OHNE_STADT_TAGE [Annahme: „mindestens einen Tagesmarsch von einer seiner Staedte entfernt“ gilt ohne Stadt als
## erfuellt]. `staedte`: [[x, y, Etage], …] wie bei Rules_Magic.naechste_stadt. Die Karte schreibt das Ergebnis vor dem
## Kampf als `_stadt_entfernung_tage` an den Helden (map_view._kampf_beginnen); hero_effective liest es.
const OHNE_STADT_TAGE := 999.0
const BP_JE_FELD := 100.0
static func stadt_entfernung_tage(von: Vector3i, staedte: Array, tagesbewegung: int) -> float:
	if staedte.is_empty(): return OHNE_STADT_TAGE
	var best := -1
	for s in staedte:
		var a: Array = s
		var d := maxi(absi(int(a[0]) - von.x), absi(int(a[1]) - von.y))
		if int(a[2]) != von.z: d += int(Rules_Magic.STOCKWERK_ABSTAND)
		if best < 0 or d < best: best = d
	return float(best) * BP_JE_FELD / float(maxi(1, tagesbewegung))


## R-992: Avatar des Todes (Arantir) -- Werte aus dem Datenblatt [Daten: RPGStats/AvatarOfDeath.xdb: Prototyp
## CREATURE_SHADOW_DRAGON, Health 100 + 10·ZK + 20·L + 20·Wissen, DamageMin 7·ZK + 5·L, DamageMax 10·ZK + 7·L, Offence
## und Defence 8 + 2·L, Initiative 10 + 0,2·L, Speed 6; Faehigkeiten ab Stufe 1 Untot, 8 Fluchangriff, 11 Koerperlos,
## 13 Grauen des Todes, 16 Kummerschlag, 21 Lebensraub, 27 Toedlicher Streich]. `basis` ist der Eintrag des Prototyps
## aus creatures.json (Groesse, Flug, Power, Stufe); ohne ihn die Zahlen des Schattendrachen [Daten: creatures.json].
## Mana 2·L [Daten: AvatarOfDeath_ManaCostPerLevel]. Name „Avatar des Todes“ [Daten-Text: 01_extracted/_archives/texts.zip
## Text/Game/Creatures/Neutrals/AvatarOfDeath.txt -- die ToE-Texte liegen nur dort, nicht in den entpackten Textordnern].
const AVATAR_PROTOTYP := "Necropolis/Shadow_Dragon"
const AVATAR_FAEHIGKEITEN := [[1, "ABILITY_UNDEAD"], [8, "ABILITY_CURSING_ATTACK"], [11, "ABILITY_INCORPOREAL"],
	[13, "ABILITY_HORROR_OF_THE_DEATH"], [16, "ABILITY_SORROW_STRIKE"], [21, "ABILITY_LIFE_DRAIN"], [27, "ABILITY_DEADLY_STRIKE"]]
static func avatar_des_todes(level: int, zauberkraft: int, wissen: int, basis: Dictionary = {}) -> Dictionary:
	var L := maxi(1, level)
	var d: Dictionary = basis.duplicate(true) if not basis.is_empty() \
			else {"CombatSize": 2, "Flying": true, "Power": 3905, "CreatureTier": 7, "Exp": 220}
	d["Health"] = 100 + 10 * zauberkraft + 20 * L + 20 * wissen
	d["MinDamage"] = 7 * zauberkraft + 5 * L
	d["MaxDamage"] = 10 * zauberkraft + 7 * L
	d["AttackSkill"] = 8 + 2 * L
	d["DefenceSkill"] = 8 + 2 * L
	d["Initiative"] = 10.0 + 0.2 * float(L)
	d["Speed"] = 6
	d["Shots"] = 0
	var ab: Array = []
	for e in AVATAR_FAEHIGKEITEN:
		if L >= int(e[0]): ab.append(str(e[1]))
	d["Abilities"] = ab
	d["_name"] = "Avatar des Todes"
	d["_faction"] = "Necropolis"
	d["_id"] = "AvatarOfDeath"
	return d

static func avatar_mana(level: int) -> int:
	return int(SPEZ_DATEN.AvatarOfDeath.mana_je_stufe) * maxi(1, level)

## Spezialisierungen (IDs = `spec_id` aus `data/heroes.json`, NICHT der XDB-Ordnername unter
## Text/Game/Heroes/Specializations — die beiden weichen bei dreien der neun hier ab, siehe
## ACHTUNG unten; Formeln 50_offene §9 / 20_helden §6.1):
##  CavalryCommander (Klaus): Sturmangriff ×(1 + 10 % + 1 %·L) statt des normalen Jousting-Bonus [Annahme: ersetzt
##    die +5 %/Feld-Basis multiplikativ], Gerechte Strafe +1 %·L.
##  Pathfinder (Rutger, Benedikt): BP +ceil((L+1)/2) %, multiplikativ nach Landkunde/Stiefeln.
##  Rusher (Grok): BP +5 % + floor((L+3)/4) %.   Tracker (Urghat): BP +floor(L/3) %, Gelände-Malus −2 %·L.
##  Suzerain (Isabel): +250 Gold/Tag.   BattleHardened (Vinrael): XP +2 %·L.
##  Kreaturen-Kommandanten (ArcherCommander Dougal, InfantryCommander Bertrand, GriffinTrainer Irina):
##    genannte Kreaturen +ceil(L/2) Angriff und Verteidigung.
## ACHTUNG (R-110, 09.09.2026): Vier Schlüssel trafen bis hierher keinen echten `spec_id`
## aus `data/heroes.json` — der Code war nach dem XDB-Ordnernamen benannt (Text/Game/Heroes/
## Specializations/Haven/Archer_Commander.xdb usw.), heroes.json führt denselben Helden aber
## unter einem anderen `spec_id`: "Wanderer" (real: `Pathfinder`, 4 Helden), "Archer_Commander"/
## "Infantry_Commander" (real ohne Unterstrich: `ArcherCommander`/`InfantryCommander`), und
## "Griffon_Commander" (real: `GriffinTrainer` — komplett anderes Wort, nicht nur ohne
## Unterstrich). Die vier Formeln standen im Code, wirkten aber bei keinem einzigen Helden
## (12 Heldeninstanzen betroffen) — jetzt auf die echten `spec_id`-Werte korrigiert.
const SPECIALIZATIONS := {
	"CavalryCommander": {"de": "Kommandant der Kavallerie", "type": "cavalry"},
	"Pathfinder": {"de": "Kundschafter", "type": "movement"},
	"Rusher": {"de": "Stürmer", "type": "movement"},
	"Tracker": {"de": "Spürhund", "type": "movement"},
	"Suzerain": {"de": "Lehnsherr", "type": "gold"},
	"BattleHardened": {"de": "Kampferprobt", "type": "xp"},
	"ArcherCommander": {"de": "Kommandant der Bogenschützen", "type": "commander", "creatures": ["Haven/Archer", "Haven/Marksman", "Haven/Renegates/Longbowman"]},
	"InfantryCommander": {"de": "Kommandant der Infanterie", "type": "commander", "creatures": ["Haven/Footman", "Haven/Swordsman", "Haven/Renegates/Vindicator"]},
	"GriffinTrainer": {"de": "Greifenabrichter", "type": "commander", "creatures": ["Haven/Griffin", "Haven/Royal_Griffin", "Haven/Renegates/BattleGriffin"]},
	"AuraofSwiftness": {"de": "Rasch und Heftig", "type": "initiative"},
	"Intimidate": {"de": "Einschüchtern", "type": "initiative"},
	"MasterofInitiative": {"de": "Meister der Initiative", "type": "initiative"},
	"Spellbreaker": {"de": "Bannbrecher", "type": "resistance"},
	# R-130: die übrigen Spezialisierungen aus 50_offene §16.1. Deutsche Namen
	# [Daten: heroes.json spec_de]; `type` sagt, wo die Formel liegt: commander/hp = Kreaturen-
	# bonus hier, held = reiner Heldenwert hier, magie = Rules_Magic, rassen = Rules_Rassen,
	# kampf = Auslöser in Rules_Kampf, maschine = Rules_Kriegsmaschinen, grenze = benannte Grenze.
	"Protector": {"de": "Protektor", "type": "commander", "creatures": ["Dwarf/Defender", "Dwarf/Stout_Defender", "Dwarf/3rd/StoneDefender"]},
	"BelovedofthePeople": {"de": "Liebling des Volkes", "type": "commander", "creatures": ["Haven/Peasant", "Haven/Militiaman", "Haven/Renegates/Landlord"]},
	"CentaurCommander": {"de": "Zentaurkommandant", "type": "commander", "creatures": ["Orcs/Centaur1", "Orcs/Centaur2", "Orcs/3rd/CentaurMaradeur"]},
	"WyvernTamer": {"de": "Lindwurmbändiger", "type": "hp", "creatures": ["Orcs/Wyvern1", "Orcs/Wyvern2", "Orcs/3rd/WyvernPaokai"]},
	"Soulhunter": {"de": "Seelenjäger", "type": "kampf", "creatures": ["Necropolis/Manes", "Necropolis/Ghosts", "Necropolis/3rd/Poltergeist"]},
	"Windspeaker": {"de": "Windflüsterer", "type": "held"},
	"ChosenofChaos": {"de": "Auserwählter des Chaos", "type": "held"},
	"ShadowDancer": {"de": "Schattentänzer", "type": "held"},
	"Pounder": {"de": "Stampfer", "type": "held"},
	"SwiftStriker": {"de": "Rasches Zuschlagen", "type": "held"},
	"BorderGuard": {"de": "Grenzwächter", "type": "held"},
	"Catalyst": {"de": "Beschleuniger", "type": "magie"},
	"Windrider": {"de": "Windreiter", "type": "magie"},
	"FlameWielder": {"de": "Flammenschwinger", "type": "magie"},
	"MasterofElements": {"de": "Meister der Elemente", "type": "magie"},
	"Reanimator": {"de": "Wiederbelebung", "type": "magie"},
	"Souldrinker": {"de": "Seelentrinker", "type": "magie"},
	"ParagonKnight": {"de": "Vorbildlicher Ritter", "type": "magie"},
	"RuneArtist": {"de": "Runenkünstler", "type": "rassen"},
	"GateKeeper": {"de": "Portalhüter", "type": "rassen"},
	"Warchief": {"de": "Kriegshäuptling", "type": "rassen"},
	"IronMaiden": {"de": "Eiserne Jungfrau", "type": "kampf"},
	"Disrupter": {"de": "Störer", "type": "kampf"},
	"Mystic": {"de": "Mystiker", "type": "kampf"},
	"Mindreaver": {"de": "Verstandesräuber", "type": "kampf"},
	"BloodDrinker": {"de": "Bluttrinker", "type": "kampf"},
	"SwarmQueen": {"de": "Schwarmkönigin", "type": "kampf"},
	"SwordofSylanna": {"de": "Sylannas Schwert", "type": "kampf"},
	"PoisonMaster": {"de": "Giftmischer", "type": "kampf"},
	"SacredHammer": {"de": "Heiliger Hammer", "type": "kampf"},
	"DemonHunter": {"de": "Dämonenjäger", "type": "kampf"},
	"StormofArrows": {"de": "Pfeilregen", "type": "kampf", "creatures": ["Preserve/Wood_Elf", "Preserve/Grand_Elf", "Preserve/3rd/SharpShooter",
		"Preserve/Druid", "Preserve/Druid_Elder", "Preserve/3rd/HighDruid"]},
	"Embalmer": {"de": "Balsamierer", "type": "maschine"},
	"SiegeEngineer": {"de": "Belagerungsmeister", "type": "maschine"},
	"GoblinKing": {"de": "Goblinkönig", "type": "grenze"},
	"GoldenTongue": {"de": "Goldene Stimme", "type": "grenze"},
	"DeathLord": {"de": "Fürst des Todes", "type": "grenze"},
	"MasteroftheRunes": {"de": "Meister der Runen", "type": "grenze"},
	"KingoftheStoneHalls": {"de": "König der Steinhallen", "type": "grenze"},
	"AvatarOfDeath": {"de": "Avatar des Todes", "type": "grenze"},
	"Banshee": {"de": "Todesfee", "type": "kampf"},   # R-400: Rules_Kampf.todesfee_heulen, Faktor aus rassen.json
	"SpellTwister": {"de": "Bannreflektor", "type": "grenze"},
	"Spellwringer": {"de": "Bannzerstörer", "type": "kampf"},        # R-480: Rules_Kampf._bannzerstoerer
	"Stormcaller": {"de": "Blitzrufer", "type": "kampf"},
	"Dragonblessed": {"de": "Von den Drachen Gesegnet", "type": "kampf"},
	"ElvenFury": {"de": "Elfenzorn", "type": "kampf", "creatures": ["Preserve/Blade_Juggler", "Preserve/War_Dancer", "Preserve/3rd/BladeSinger",
		"Preserve/Wood_Elf", "Preserve/Grand_Elf", "Preserve/3rd/SharpShooter", "Preserve/Druid", "Preserve/Druid_Elder", "Preserve/3rd/HighDruid"]},
	"VesselOfElrath": {"de": "Elraths Gefäß", "type": "grenze"},
	"CovenMistress": {"de": "Herrin des Hexensabbats", "type": "kampf"},   # R-480: Rules_Kampf._hexensalve
	"DarkMystic": {"de": "Mystiker der Finsternis", "type": "magie"},      # R-480: Rules_Magic.dunkles_ritual
	# R-370: Kreaturen-Kommandanten aus den Spezialisierungstexten -- „+1 auf Angriff und Verteidigung für jeweils
	# zwei Stufen des Helden, beginnend mit der ersten Stufe“ = ceil(L/2) wie die übrigen `commander`
	# [Daten-Text: texts.zip Text/Game/Heroes/Specializations/<Blatt>/Description.txt]; die drei Kreaturen je Text.
	"BlackHand": {"de": "Schwarze Hand", "type": "commander", "creatures": ["Dungeon/Scout", "Dungeon/Assassin", "Dungeon/3rd/Stalker"]},   # Dungeon/Savage
	"BladeMaster": {"de": "Klingenmeister", "type": "commander", "creatures": ["Preserve/Blade_Juggler", "Preserve/War_Dancer", "Preserve/3rd/BladeSinger"]},   # Preserve/Blade_Master
	"BladeoftheKhan": {"de": "Klinge des Khans", "type": "commander", "creatures": ["Orcs/OrcChief1", "Orcs/OrcChief2", "Orcs/3rd/OrcchiefChieftain"]},   # Stronghold/OrcElder
	"BloodMistress": {"de": "Blutherrin", "type": "commander", "creatures": ["Dungeon/Witch", "Dungeon/Blood_Witch", "Dungeon/3rd/BloodWitch2"]},   # Dungeon/Seducer
	"FistoftheKhan": {"de": "Faust des Khans", "type": "commander", "creatures": ["Orcs/Orc1", "Orcs/Orc2", "Orcs/3rd/OrcWarmonger"]},   # Stronghold/GrimFighter
	"GolemCrafter": {"de": "Golemschmied", "type": "commander", "creatures": ["Academy/Iron_Golem", "Academy/Steel_Golem", "Academy/3rd/ObsidianGolem"]},   # Academy/Machinist
	"GremlinMaster": {"de": "Gremlinmeister", "type": "commander", "creatures": ["Academy/Gremlin", "Academy/Master_Gremlin", "Academy/3rd/GremlinSaboteur"]},   # Academy/Artisan
	"HoundMaster": {"de": "Hundemeister", "type": "commander", "creatures": ["Inferno/HellHound", "Inferno/Cerberius", "Inferno/3rd/FirebreatherHound"]},   # Inferno/Breeder
	"KeeperoftheFlame": {"de": "Hüter der Flamme", "type": "commander", "creatures": ["Dwarf/Rune_Mage", "Dwarf/Flame_Mage", "Dwarf/3rd/FlameKeeper"]},   # Fortress/Magister
	"MasteroftheHunt": {"de": "Meister der Jagd", "type": "commander", "creatures": ["Preserve/Wood_Elf", "Preserve/Grand_Elf", "Preserve/3rd/SharpShooter"]},   # Preserve/Hunter
	"Mentor": {"de": "Mentor", "type": "commander", "creatures": ["Academy/Magi", "Academy/Arch_Magi", "Academy/3rd/CombatMage"]},   # Academy/Mentor
	"Rider": {"de": "Reiter", "type": "commander", "creatures": ["Dwarf/Bear_Raider", "Dwarf/Blackbear_Raider", "Dwarf/3rd/WhiteBearRider"]},   # Fortress/Rider
	"SharpBlade": {"de": "Scharfe Klinge", "type": "commander", "creatures": ["Dwarf/Axe_Fighter", "Dwarf/Axe_Thrower", "Dwarf/3rd/Harpooner"]},   # Fortress/Axe_Master
	"SlaveDriver": {"de": "Sklaventreiber", "type": "commander", "creatures": ["Dungeon/Minotaur", "Dungeon/Minotaur_King", "Dungeon/3rd/MinotaurCaptain"]},   # Dungeon/Slaveholder
	"Temptress": {"de": "Verführerin", "type": "commander", "creatures": ["Inferno/Succubus", "Inferno/InfernalSuccubus", "Inferno/3rd/SuccubusSeducer"]},   # Inferno/Temptress
	"UnicornMaiden": {"de": "Einhornmaid", "type": "commander", "creatures": ["Preserve/Unicorn", "Preserve/War_Unicorn", "Preserve/3rd/WhiteUnicorn"]},   # Preserve/Unicorn_Trainer
	"VampirePrincess": {"de": "Vampirprinzessin", "type": "commander", "creatures": ["Necropolis/Vampire", "Necropolis/Vampire_Lord", "Necropolis/3rd/Nosferatu"]},   # Necropolis/Vamipre_Princess
	"ZombieLord": {"de": "Zombiefürst", "type": "commander", "creatures": ["Necropolis/Walking_Dead", "Necropolis/Zombie", "Necropolis/3rd/DiseaseZombie"]},   # Necropolis/Zombie_Leader
	"LizardBreeder": {"de": "Echsenzüchter", "type": "kampf"},   # R-370: Echsenbiss ×(1,2 + 0,01·L), Rules_Kampf._mitangriffe [Exe: R88]
}


static func spec_name_de(id: String) -> String:
	return str(SPECIALIZATIONS.get(id, {}).get("de", id))

## Spezialisierungs-Modifikatoren für Level L: {movement_spec_pct, terrain_penalty_pct, jousting_mult, holy_charge_pct,
## gold_per_day, xp_pct, creature_bonus: {key: {attack, defence}}}
static func specialization(id: String, level: int) -> Dictionary:
	var L := maxi(1, level)
	var out := {}
	match id:
		"CavalryCommander":
			out["jousting_mult"] = 1.0 + 0.10 + 0.01 * L
			out["holy_charge_pct"] = L
		# Tagesbewegung: der Prozentsatz dient der Anzeige, gerechnet wird mit bewegung_spez_faktor (BEWEGUNG_SPEZ, R-998)
		"Pathfinder", "Rusher": out["movement_spec_pct"] = bewegung_spez_pct(id, L)
		"Tracker":
			out["movement_spec_pct"] = bewegung_spez_pct(id, L)
			out["terrain_penalty_pct"] = -2 * L
		"Suzerain": out["gold_per_day"] = 250
		"BattleHardened": out["xp_pct"] = 2 * L
		# R-110 (regelpruefer-Recherche, 50_offene §9 / 20_helden §6.1 -- Formeln decken sich
		# in beiden Docs, keine Konfliktfußnote):
		"AuraofSwiftness": out["initiative_pct"] = L            # Rasch und Heftig: eigene Initiative +1 %·L
		"Intimidate": out["enemy_initiative_pct"] = -L          # Einschüchtern: gegnerische Initiative −1 %·L
		"MasterofInitiative":                                    # Meister der Initiative: beide Richtungen
			out["initiative_pct"] = L
			out["enemy_initiative_pct"] = -L
		"Spellbreaker": out["magic_proof_pct"] = 5 + L          # Bannbrecher: Magieresistenz 5 %+1 %·L
		# R-130: reine Heldenwerte (Zahlen in SPEZ_DATEN/SPEZ_FAN, Quellen dort).
		"Windspeaker": out["initiative_pct"] = je_stufe(id, "initiative_je_stufe", L) * 100.0   # +0,5 %·L, bleibt Gleitkomma
		"ChosenofChaos": out["luck"] = int(SPEZ_FAN.ChosenofChaos.glueck)                        # Held und Armee: Glück läuft über held_eff
		"ShadowDancer": out["enemy_ranged_pct"] = -int(round(je_stufe(id, "fernschaden_je_stufe", L) * 100.0))   # feindlicher Fernschaden −2 %·L
		"Pounder": out["hero_attack_pct"] = int(round(je_stufe(id, "heldenangriff_je_stufe", L) * 100.0))         # Heldenangriff +5 %·L
		"SwiftStriker": out["atb_start"] = je_stufe(id, "atb_je_stufe", L)                       # Start-ATB der ganzen Armee +0,01·L
		"CentaurCommander":                                                                     # Kommandant, dazu Start-ATB der Zentauren +0,01·L
			var zc := _kommandant(id, L)
			for k in zc: zc[k]["atb_start"] = je_stufe(id, "atb_je_stufe", L)
			out["creature_bonus"] = zc
		"Protector":                                                                            # Kommandant, dazu +1 TP je 5 Stufen [Exe: Konst::f_00aba230, Spez. 0x43 an Grundkreatur 0x5c; bestätigt: Emulation (r113_befaehigungen_karte, R-993)]
			var pc := _kommandant(id, L)
			for k in pc: pc[k]["hp"] = int(L / int(SPEZ_FAN.Protector.tp_je_stufen))
			out["creature_bonus"] = pc
		"WyvernTamer":                                                                          # Lindwürmer Base + Per·floor((L−1)/Teiler) = 2·L−1 TP, kein Angriff/Verteidigung [Exe: Konst::f_00aba230 0x00aba377; bestätigt: Emulation (r113_befaehigungen_karte, 42 Fälle, R-993; A-967)]
			var wc := {}
			# A-967: f_00aba230 rechnet mit L−1 (dec eax vor idiv); stufen()/stufenwert() bleiben das allgemeine R25-Muster
			var tw: Array = SPEZ_DATEN[id]["tp"]
			var wurm_tp := int(tw[0]) + int(tw[2]) * ((maxi(1, L) - 1) / maxi(1, int(tw[1])))
			for k in SPECIALIZATIONS[id]["creatures"]: wc[k] = {"attack": 0, "defence": 0, "hp": wurm_tp}
			out["creature_bonus"] = wc
		_:
			var s: Dictionary = SPECIALIZATIONS.get(id, {})
			if s.get("type", "") == "commander": out["creature_bonus"] = _kommandant(id, L)
	return out


## Kreaturen-Kommandant: +ceil(L/2) Angriff und Verteidigung für die Kreaturen des Eintrags
## (Basis und beide Aufwertungen).
static func _kommandant(id: String, L: int) -> Dictionary:
	var b := int(ceil(L / 2.0))
	var cb := {}
	for k in SPECIALIZATIONS.get(id, {}).get("creatures", []): cb[k] = {"attack": b, "defence": b}
	return cb


## Anzahl der Kreaturen mit einem der Schlüssel in der Armee des Helden (`army`: [{key, count}]).
static func _anzahl_in_armee(hero, keys: Array) -> int:
	var n := 0
	for st in Rules_Held.von(hero).armee_lesen():
		if st is Dictionary and keys.has(Rules_Armeestapel.von(st).key): n += Rules_Armeestapel.von(st).count
	return n


## „Nival-Runden" (50_offene §8): ceil(x) − 1 – bei ganzzahligem Ergebnis wird 1 abgezogen (2750 → 2749).
static func nival_floor(x: float) -> int:
	return int(ceil(x)) - 1

## Bewegungsspezialisierungen [Exe: Konst::f_00c1c940 0x00c1c97d-0x00c1cad2, R140; bestätigt: Emulation
## (r140_tagesbewegung, 960 Fälle Stufe 1-40, R-998)]: die Funktion fragt nur diese drei Spezialisierungen ab (Slot
## +0x190 mit 9, 13, 72), rechnet basis + ceil(Stufe / teiler) · je_stufe in SSE, kappt auf [0, 100] (FMin/FMax) und
## addiert auf der x87-FPU `eins` -- 1,0001f (0xfbc87c) bei Kundschafter und Spürhund, 1,0f (0xf493c4) beim Stürmer.
## Zahlen [Daten: data/GameMechanics/RPGStats/DefaultStats.xdb]: Pathfinder = HERO_SPEC_LOGISTICS (9),
## Knight/Wanderer_MPBonusBase 0, _PerLevel 0,01, _LevelDivisor 2 (Z. 1905-1907); Rusher = HERO_SPEC_BEATER (13),
## Demonlord/Beater_MPBonusBase 0,05, _PerLevel 0,01, _LevelDivisor 4 (Z. 1914-1916); Tracker = HERO_SPEC_RASH (72)
## [Daten: Urghat, data/MapObjects/Stronghold/Hero2.(AdvMapHeroShared).xdb Z. 35], Rash_MovePointsIncreasePerPevel 0,01
## (Z. 1996) mal Stufe ohne Teiler (teiler 1 rechnet dasselbe) -- +1 %·L, nicht +1 % je 3 L wie die Fan-Quelle in
## 20_helden_skills.md §6.1. Die Datenwerte gelten als nächster float32-Wert geladen [Annahme, wie die Probe; 0,05 zur
## Null geladen (0,049999997) ergäbe in allen 320 Stürmerfällen der Tabelle dieselben Werte].
const BEWEGUNG_SPEZ := {
	"Pathfinder": {"basis": 0.0, "je_stufe": 0.01, "teiler": 2, "eins": 1.0001},
	"Rusher": {"basis": 0.05, "je_stufe": 0.01, "teiler": 4, "eins": 1.0},
	"Tracker": {"basis": 0.0, "je_stufe": 0.01, "teiler": 1, "eins": 1.0001},
}


## Prozentsatz der Bewegungsspezialisierung zur Anzeige: (basis + ceil(L / teiler) · je_stufe) in Prozent --
## Kundschafter ceil(L/2) % (vorher floor(L/2) + 1, bei geraden Stufen 1 % zu viel), Stürmer 5 + ceil(L/4) %, Spürhund L %.
static func bewegung_spez_pct(id: String, level: int) -> int:
	var d: Dictionary = BEWEGUNG_SPEZ.get(id, {})
	if d.is_empty(): return 0
	var stufen := ceili(float(maxi(1, level)) / float(maxi(1, int(d.teiler))))
	return int(round((float(d.basis) + float(d.je_stufe) * stufen) * 100.0))


## Faktor der Spezialisierung auf die Tagesbewegung im Rechenweg des Originals (BEWEGUNG_SPEZ), jeder Schritt float32
## in der Rundungsart des Spiels (rules/f32.gd): Kundschafter f32(f32(ceil(L/2)·0,01f) + 1,0001f), Spürhund
## f32(f32(L·0,01f) + 1,0001f), Stürmer f32(f32(f32(ceil(L/4)·0,01f) + 0,05f) + 1,0f). 0.0 = keine Bewegungsspezialisierung.
static func bewegung_spez_faktor(id: String, level: int) -> float:
	var d: Dictionary = BEWEGUNG_SPEZ.get(id, {})
	if d.is_empty(): return 0.0
	var stufen := ceili(float(maxi(1, level)) / float(maxi(1, int(d.teiler))))     # ceil wie dec/add/idiv, Teiler >= 1 (cmovg)
	var x := F.add(F.mul(float(stufen), F.naechst(float(d.je_stufe))), F.naechst(float(d.basis)))
	x = clampf(x, 0.0, 100.0)                                                         # FMin(x, 100), FMax(x, 0)
	return F.add(x, F.naechst(float(d.eins)))


## Tagesbewegung [Exe: Konst::f_00c1c940 0x00c1c940 (CHero::vslot136), Logistik 0xc1cb10 Faktor 0,1f·L + 1,0001f (0xfbc87c, auch bei L = 0), Stiefel
## 0xc1cb2e Faktor 0,25f·S + 1,0; R-875, Logbuch R140; bestätigt, Fan-Messung R-875 und A-700; bestätigt: Emulation (r140_tagesbewegung, 16 Fälle ohne Spezialisierung, R-998)]:
## Grundwert 2500, je Faktor in float32 multipliziert und abgeschnitten (cvttss2si): zuerst die Spezialisierung
## (`spec_faktor` aus bewegung_spez_faktor), dann die Logistik, dann die Stiefel -- 2750/3000/3250, mit Stiefeln
## 3125/3437/3750/4062. Vorher „Nival-Runden" nach dem Handbuch (2749 … 4061), um 1 daneben.
## Reihenfolge und Rechenweg [Exe: Konst::f_00c1c940 0x00c1c97d-0x00c1cb3a; bestätigt: Emulation (r140_tagesbewegung,
## 1048 Fälle: 16 ohne, 960 mit Spezialisierung, 72 mit Grundwert 2500/3750/100000 und Logistik 0-5, R-998)]: die
## Spezialisierung wirkt VOR Logistik und Stiefeln auf den Grundwert, in derselben Funktion (0xc1c97d-0xc1cad2) --
## bis R-998 stand sie hier zuletzt. Die Brem-Werte aus R-875 (Kundschafter Stufe 1: L1 2777, L1+Stiefel 3471, L2 3030,
## L2+Stiefel 3787, L3 3282, L3+Stiefel 4102 [Fan-Messung R-875]) folgen auch aus dieser Reihenfolge. Die Tabelle stammt
## aus dem Gleitkomma-Modus des Spiels (24 Bit, zur Null, rules/f32.gd; am laufenden Original unbestätigt) -- zur
## Nächsten gerundet lägen 288 Stürmerwerte der Stufen 5-40 um 1-3 höher (Stufe 5: 2675 statt 2674), ebenso
## 12 Cheatwerte. `grundwert` steht für Fälle außerhalb von 2500 (Cheat 100000, P + P/2 aus FUN_00c76530); die
## Stallwoche (+600) addiert der Aufrufer danach (Rules_Objects.STABLES_MP).
static func movement_points(logistics: int, boots_pct: int = 0, spec_faktor: float = 0.0, grundwert: int = BASE_MOVEMENT) -> int:
	var bp := grundwert
	if spec_faktor != 0.0: bp = _f32_mal(bp, spec_faktor)
	bp = _f32_mal(bp, F.add(F.mul(F.naechst(0.1), float(maxi(0, logistics))), F.naechst(1.0001)))
	if boots_pct != 0: bp = _f32_mal(bp, F.r(1.0 + boots_pct / 100.0))
	return bp


## R-875: ganzzahlig × Faktor in float32 wie die EXE (mulss bzw. fmul unter 24 Bit, Rundungsart nach rules/f32.gd),
## dann abgeschnitten (cvttss2si). `faktor` ist schon ein float32-Wert.
static func _f32_mal(n: int, faktor: float) -> int:
	return F.trunc_i(F.mul(F.r(float(n)), faktor))

## Geländefaktor nach Kundschafter (Malus halbiert), Stiefel des Freien Weges (kein Malus) und Spürhund (−2 %·L des
## Malus). Straßen (< 1) bleiben unverändert.
static func terrain_factor(base: float, pathfinding: bool, no_penalty: bool, penalty_pct: int = 0) -> float:
	if base <= 1.0: return base
	if no_penalty: return 1.0
	var extra := base - 1.0
	if pathfinding: extra *= 0.5
	if penalty_pct != 0: extra *= maxf(0.0, 1.0 + penalty_pct / 100.0)
	return 1.0 + extra


## Effektive Werte des Helden. Alle Schlüssel sind immer vorhanden (0/false, wenn nichts wirkt):
##  attack, defence, spellpower, knowledge – Grundwert + Artefakte (+ Sets)
##  luck, morale – hero.luck/morale + Glück/Führungskraft-Fertigkeit + Artefakte
##  offence_pct, defence_pct – Angriff/Verteidigung-Fertigkeit (Nahkampf-Schaden ± %)
##  archery_pct (+20), evasion_pct (−20), hp (+2 Lebenskraft, Ring der Lebenskraft), damage (±1 Kampfrausch/Halskette),
##  creature_attack (Set „Waffen der Macht"), speed, initiative_pct (Artefakte)
##  retaliation_pct (Gegenschlag), sorcery (0..3), sorcery_atb, magic: {Schule: Meisterschaft}, mana_mult (Mana-Affinität)
##  movement (BP/Tag), logistics, movement_pct (Stiefel), movement_spec_pct, pathfinding, terrain_no_penalty,
##  terrain_penalty_pct, xp_pct, gold_per_day, enemy_morale, enemy_luck, magic_proof_pct,
##  jousting_mult, holy_charge_pct, creature_bonus, specialization, specialization_de, enlightenment,
##  hp_pct (Schrein der Mutter Erde); hero.temp (Rules_Objects) addiert sich auf attack/defence/luck/morale/initiative_pct/speed
##  sight (Krone der Vieläugigkeit -> Rules_Spieler.sicht_des_helden), shooter_attack (Baumgeborener Köcher ->
##  Rules_Kampf.angriffswert, nur Schützen), enemy_initiative_pct (Stab der Quälereien -> Rules_Kampf.initiative_von,
##  wirkt auf den Gegner, nicht den Träger selbst) [R-110: drei Artefaktwirkungen, die artifacts.json trug, vorher
##  aber nirgends ankamen]. sea_movement_pct (Goldener Sextant) läuft nicht hierüber: Seebewegung samt Sextant,
##  Schifffahrt und Leuchtturm rechnet Rules_Boote.see_bp (R-705).
##  R-130: enemy_ranged_pct (Schattentänzer -> Rules_Kampf.schadens_prozent, Fernschaden gegen die eigene Seite),
##  hero_attack_pct (Stampfer -> Rules_Kampf.held_angriff), atb_start (Rasches Zuschlagen -> Startaufstellung der
##  Zeitleiste); creature_bonus trägt jetzt neben attack/defence auch hp (Protektor, Lindwurmbändiger) und
##  atb_start (Zentaurkommandant). initiative_pct wird beim Windflüsterer zur Gleitkommazahl (+0,5 %·L).
static func hero_effective(hero) -> Dictionary:
	var e := {"attack": 0, "defence": 0, "spellpower": 0, "knowledge": 0, "luck": 0, "morale": 0,
		"offence_pct": 0, "defence_pct": 0, "archery_pct": 0, "evasion_pct": 0, "hp": 0, "damage": 0, "creature_attack": 0,
		"speed": 0, "initiative_pct": 0, "initiative_plus": 0, "retaliation_pct": 0, "sorcery": 0, "sorcery_atb": 0.0, "magic": {}, "mana_mult": 1.0,
		"movement": BASE_MOVEMENT, "logistics": 0, "movement_pct": 0, "movement_spec_pct": 0, "pathfinding": false,
		"terrain_no_penalty": false, "terrain_penalty_pct": 0, "xp_pct": 0, "gold_per_day": 0, "enemy_morale": 0, "enemy_luck": 0,
		"magic_proof_pct": 0, "jousting_mult": 1.0, "holy_charge_pct": 0, "creature_bonus": {},
		"specialization": "", "specialization_de": "", "enlightenment": 0, "sets": [], "hp_pct": 0,
		"sight": 0, "shooter_attack": 0, "enemy_initiative_pct": 0,
		"enemy_ranged_pct": 0, "hero_attack_pct": 0, "atb_start": 0.0,
		"enemy_shooter_initiative_pct": 0, "enemy_shooter_damage_pct": 0, "enemy_flyer_initiative_pct": 0, "enemy_flyer_speed": 0,
		"spell_taken_pct": 0, "undead_destructive_taken_pct": 0, "fire_spell_taken_mult": 1.0, "fire_damage_pct": 0,
		"summon_damage_mult": 1.0, "summon_spell_mult": 1.0, "faction_damage_max": {}, "morale_damage_pct": 0,
		"machine_morale": false, "bewegungsart": ""}
	if hero == null: return e
	var hs := Rules_Held.von(hero)
	for k in ["attack", "defence", "spellpower", "knowledge", "luck", "morale"]: e[k] = int(hs.get(k))   # Eigenschaften der Sicht
	# Fertigkeiten
	var lvl := hs.level
	e.luck += clampi(Rules_Skills.mastery(hero, SKILL.luck), 0, 3)
	e.morale += clampi(Rules_Skills.mastery(hero, SKILL.leadership), 0, 3)
	e.offence_pct = OFFENCE_PCT[clampi(Rules_Skills.mastery(hero, SKILL.offence), 0, 3)]
	e.defence_pct = DEFENCE_PCT[clampi(Rules_Skills.mastery(hero, SKILL.defence), 0, 3)]
	e.logistics = clampi(Rules_Skills.mastery(hero, SKILL.logistics), 0, 3)
	e.sorcery = Rules_Magic.sorcery(hero)
	e.sorcery_atb = SORCERY_ATB[e.sorcery]
	e.enlightenment = Rules_Skills.enlightenment(hero)
	for s in Rules_Magic.SCHOOLS: e.magic[s] = Rules_Magic.mastery(hero, s)
	# Artefakte + Sets
	var am := Rules_Artifacts.modifiers(hero)
	# Artefakte, die eine Fertigkeitsstufe schenken (racial_skill_plus), heben den Gegenschlag über die wirksame
	# Meisterschaft: + racial_skill_plus nur an der Rassenfertigkeit der Klasse (Ausbildung = Ritter), außerhalb
	# 0..4 gilt 0 [Exe: FUN_00b42a20; bestätigt: Emulation (r126_stufenaufstieg, R-993); A-967 statt eigener Rechnung
	# mit Klemmung]. Index 0 = ungelernt, 1..3 = Basic/Advanced/Expert, 4 = die Ultimate-Stufe (25 %), die nur über ein
	# solches Artefakt erreichbar ist. Werte in RETALIATION_PCT weiter oben.
	e.retaliation_pct = RETALIATION_PCT[Rules_Skills.wirksame_meisterschaft(hero, SKILL.training)]
	for k in ["attack", "defence", "spellpower", "knowledge", "luck", "morale", "hp", "damage", "creature_attack", "speed",
			"initiative_pct", "xp_pct", "gold_per_day", "enemy_morale", "enemy_luck", "magic_proof_pct",
			"sight", "shooter_attack", "enemy_initiative_pct"]:
		e[k] = int(e[k]) + int(am.get(k, 0))
	e.movement_pct = int(am.get("movement_pct", 0))
	e.terrain_no_penalty = int(am.get("terrain_no_penalty", 0)) > 0
	e.sets = Rules_Artifacts.active_sets(hero)
	# Fähigkeiten
	if Rules_Skills.has_perk(hero, PERK.pathfinding): e.pathfinding = true
	if Rules_Skills.has_perk(hero, PERK.archery): e.archery_pct += 20
	if Rules_Skills.has_perk(hero, PERK.evasion): e.evasion_pct -= 20
	if Rules_Skills.has_perk(hero, PERK.toughness): e.hp += 2
	if Rules_Skills.has_perk(hero, PERK.frenzy): e.damage += 1
	if Rules_Skills.has_perk(hero, PERK.estates): e.gold_per_day += 250
	if Rules_Skills.has_perk(hero, PERK.protection): e.magic_proof_pct += 15
	if Rules_Skills.wirkt(hero, PERK.intelligence): e.mana_mult = 1.5      # auch das Barbaren-Doppel (R-100)
	# R-100: Befähigungen mit reinen Heldenwerten -- Zahlen und Quellen in Rules_Skills.PERK_DATEN;
	# die Konsumenten stehen in der Schlüsselliste oben.
	if Rules_Skills.wirkt(hero, "HERO_SKILL_SCOUTING"): e.sight += int(Rules_Skills.zahl("HERO_SKILL_SCOUTING", "sicht"))
	if Rules_Skills.wirkt(hero, "HERO_SKILL_DISGUISE_AND_RECKON"): e.sight += int(Rules_Skills.zahl("HERO_SKILL_DISGUISE_AND_RECKON", "sicht"))
	# S-660: Halle der Intrigen (Kingdom._stadtboni_auffrischen schreibt die Zahl der Hallen an den Hexenmeister)
	e.knowledge = int(e.knowledge) + hs.intrigen
	# R-815: Buch der Macht -- Zauberkraft und Wissen je +max(1, Meisterschaft Erleuchtung) [Exe: FUN_00c2ee80 CHero+0x25c,
	# CHero::vslot6_o28/vslot7_o28; R132] (der Spieltext sagt +2 bei Geübt, die EXE gibt die Meisterschaft)
	if Rules_Artifacts.traegt(hero, "BOOK_OF_POWER"):
		var buch := maxi(1, maxi(Rules_Skills.mastery(hero, "HERO_SKILL_LEARNING"), Rules_Skills.mastery(hero, "HERO_SKILL_BARBARIAN_LEARNING")))
		e.spellpower = int(e.spellpower) + buch
		e.knowledge = int(e.knowledge) + buch
	# S-670: Gralsboni des Reichs (Kingdom._stadtboni_auffrischen): Glück +2 (Zuflucht, Sylvan), Angriff +4 (Bastion)
	e.luck = int(e.luck) + hs.gral_glueck
	e.attack = int(e.attack) + hs.gral_angriff
	# R-745: Zwergenkönige (2 Teile) beim Runenmagier -- Zauberkraft + max(1, 10 %) [Exe: CHero::vslot6_o28 0x00c27eaf;
	# Daten: Dwarven_2Dwarf_SpellpowerPercents 10]
	if hs.klasse == "Runemage" and Rules_Artifacts.satz(hero, "dwarven_kings") >= 2:
		e.spellpower = int(e.spellpower) + maxi(1, int(int(e.spellpower) * 10 / 100))
	if Rules_Skills.wirkt(hero, "HERO_SKILL_RESISTANCE"): e.magic_proof_pct += int(Rules_Skills.zahl("HERO_SKILL_RESISTANCE", "magieschutz_pct"))
	if Rules_Skills.wirkt(hero, "HERO_SKILL_FAST_AND_FURIOUS"): e.speed += int(Rules_Skills.zahl("HERO_SKILL_FAST_AND_FURIOUS", "tempo"))
	if Rules_Skills.wirkt(hero, "HERO_SKILL_DEAD_LUCK"): e.enemy_luck += int(Rules_Skills.zahl("HERO_SKILL_DEAD_LUCK", "feind_glueck"))
	if Rules_Skills.wirkt(hero, "HERO_SKILL_FOG_VEIL"):
		e.enemy_shooter_initiative_pct -= int(Rules_Skills.zahl("HERO_SKILL_FOG_VEIL", "initiative_pct"))
		e.enemy_shooter_damage_pct -= int(Rules_Skills.zahl("HERO_SKILL_FOG_VEIL", "schaden_pct"))
	if Rules_Skills.wirkt(hero, "HERO_SKILL_STORM_WIND"):
		e.enemy_flyer_initiative_pct -= int(Rules_Skills.zahl("HERO_SKILL_STORM_WIND", "initiative_pct"))
		e.enemy_flyer_speed -= int(Rules_Skills.zahl("HERO_SKILL_STORM_WIND", "tempo"))
	if Rules_Skills.wirkt(hero, "HERO_SKILL_MAGIC_CUSHION"): e.spell_taken_pct += int(Rules_Skills.zahl("HERO_SKILL_MAGIC_CUSHION", "zauberschaden_pct"))
	if Rules_Skills.wirkt(hero, "HERO_SKILL_SPELLPROOF_BONES"): e.undead_destructive_taken_pct += int(Rules_Skills.zahl("HERO_SKILL_SPELLPROOF_BONES", "zauberschaden_pct"))
	if Rules_Skills.wirkt(hero, "HERO_SKILL_FIRE_PROTECTION"): e.fire_spell_taken_mult = Rules_Skills.zahl("HERO_SKILL_FIRE_PROTECTION", "feuer_faktor", 1.0)
	if Rules_Skills.wirkt(hero, "HERO_SKILL_ANCIENT_SMITHY"): e.fire_damage_pct += int(Rules_Skills.zahl("HERO_SKILL_ANCIENT_SMITHY", "feuer_pct"))
	if Rules_Skills.wirkt(hero, "HERO_SKILL_DEATH_TO_NONEXISTENT"): e.summon_damage_mult = Rules_Skills.zahl("HERO_SKILL_DEATH_TO_NONEXISTENT", "faktor", 1.0)
	if Rules_Skills.wirkt(hero, "HERO_SKILL_ELEMENTAL_OVERKILL"): e.summon_spell_mult = Rules_Skills.zahl("HERO_SKILL_ELEMENTAL_OVERKILL", "faktor", 1.0)
	if Rules_Skills.wirkt(hero, "HERO_SKILL_FOREST_RAGE"):
		e.faction_damage_max[str(Rules_Skills.PERK_DATEN.HERO_SKILL_FOREST_RAGE.fraktion)] = int(Rules_Skills.zahl("HERO_SKILL_FOREST_RAGE", "schaden_max"))
	if Rules_Skills.wirkt(hero, "HERO_SKILL_RETRIBUTION"): e.morale_damage_pct = int(round(Rules_Skills.zahl("HERO_SKILL_RETRIBUTION", "schaden_je_moral") * 100.0))
	if Rules_Skills.wirkt(hero, "HERO_SKILL_ARTIFICIAL_GLORY"): e.machine_morale = true
	# Spezialisierung
	var spec := hs.specialization
	e.specialization = spec
	e.specialization_de = spec_name_de(spec) if spec != "" else ""
	var sm := specialization(spec, lvl)
	for k in sm:
		match k:
			"creature_bonus", "jousting_mult": e[k] = sm[k]
			_: e[k] = e.get(k, 0) + sm[k]
	# R-992: Grenzwaechter (Wulfstan) -- +1 Verteidigung je zwei Heldenstufen ab der ersten, wenn er mindestens einen
	# Tagesmarsch von einer seiner Staedte entfernt kaempft [Daten-Text: a1-texts Specializations/Fortress/Border_Guard;
	# Daten: BorderGuard_*]. Die Entfernung schreibt die Karte vor dem Kampf an den Helden (`stadt_entfernung_tage`);
	# ohne Eintrag (KI-Kaempfe ohne Karte, Duell, Regeltests ohne Feld) gilt 0 = kein Bonus.
	if spec == "BorderGuard":
		e.defence = int(e.defence) + grenzwaechter_verteidigung(lvl, float(hs.daten.get("_stadt_entfernung_tage", 0.0)))
	# Liebling des Volkes (Ellaine, R-130): +1 Gold je Bauer und Tag [Fan-Messung], zusätzlich zur Fähigkeit
	# Steuerzahler, die jeder Bauer ohnehin hat (R-340, Rules_Economy.steuerzahler_gold): „all Peasants, Conscripts and
	# Brutes in hero's army earn another +1 gold piece … in addition to their Tax Payer ability“ [Daten:
	# a2p1-texts Specializations/Haven/Squire/Description.txt]. Bauern sind die Kreaturen ihres Kommandanten-Eintrags --
	# alle drei tragen ABILITY_TAXPAYER [Daten: creatures.json]. Landet über gold_per_day in Kingdom (scripts/kingdom.gd).
	if spec == "BelovedofthePeople":
		var bauern: Array = SPECIALIZATIONS[spec]["creatures"]
		e.gold_per_day = int(e.gold_per_day) + _anzahl_in_armee(hero, bauern) * int(SPEZ_FAN[spec]["gold_je_bauer"])
	# Vorübergehende Boni von Kartenobjekten bis zum nächsten Kampf (Rules_Objects: Feenring, Tempel, Schrein aller Götter …)
	var tmp: Dictionary = hs.temp_lesen()
	for k in ["attack", "defence", "luck", "morale", "initiative_pct", "speed"]:
		e[k] = e[k] + int(tmp.get(k, 0))          # kein int(): initiative_pct darf Gleitkomma sein (Windflüsterer)
	e["hp_pct"] = int(tmp.get("hp_pct", 0))
	# A-720: Schrein aller Götter Tag 5 -- ganze Initiativpunkte, vor allen Prozentfaktoren (Rules_Kampf.initiative_von)
	e["initiative_plus"] = int(tmp.get("initiative", 0))
	# R-100: Marsch der Golems (+2 Initiative und Schnelligkeit für Golems) kommt zum Kreaturenbonus
	# der Spezialisierung dazu; Barbarenglück (+5 % Magieschutz je Glückspunkt) rechnet nach allen
	# Glücksposten, negatives Glück zählt nicht [Annahme].
	if Rules_Skills.wirkt(hero, "HERO_SKILL_MARCH_OF_THE_MACHINES"):
		var cb: Dictionary = e.creature_bonus
		for k in GOLEME:
			var eintrag: Dictionary = cb.get(k, {"attack": 0, "defence": 0})
			eintrag["initiative"] = int(eintrag.get("initiative", 0)) + int(Rules_Skills.zahl("HERO_SKILL_MARCH_OF_THE_MACHINES", "initiative"))
			eintrag["speed"] = int(eintrag.get("speed", 0)) + int(Rules_Skills.zahl("HERO_SKILL_MARCH_OF_THE_MACHINES", "tempo"))
			cb[k] = eintrag
		e.creature_bonus = cb
	if Rules_Skills.wirkt(hero, "HERO_SKILL_LUCK_OF_THE_BARBARIAN"):
		e.magic_proof_pct = int(e.magic_proof_pct) + int(round(Rules_Skills.zahl("HERO_SKILL_LUCK_OF_THE_BARBARIAN", "magieschutz_je_glueck") * 100.0 * float(maxi(0, int(e.luck)))))
	e.movement = movement_points(e.logistics, e.movement_pct, bewegung_spez_faktor(spec, lvl))
	# A-700: Engelsflügel (Art 2) oder Schwebestiefel (Art 4) -- der Tag bekommt den Luftvorrat statt des Landvorrats
	# [Exe: CHero::vslot66_o28 0x00c24ac0, vslot62 aus vslot136_o28 0x00c27760, Konst::f_00c1c940; R133]. Luft = Basis:
	# ohne Logistik und ohne Stiefel der Geschwindigkeit [Fan-Messung A-700: Held mit Logistik 1 und Stiefeln der
	# Geschwindigkeit hat mit Flügeln 2500 am Tag, ohne 3437, mit Schwebestiefeln wieder 2500]. Die Spezialisierung
	# schreibt Konst::f_00c1c940 auch in den dritten Wert Held+0x154 (Emulation R-998, r140_tagesbewegung: Kundschafter
	# Stufe 10 -> 2625); ob +0x154 der Luftvorrat ist, ist offen (R133) -- sie zählt hier deshalb weiter nicht [Annahme].
	e.bewegungsart = bewegungsart(hero)
	if e.bewegungsart != "": e.movement = luftvorrat()
	return e


## A-700: Bewegungsart des Helden nach seinen angelegten Artefakten: "luft" (Engelsflügel), "schweben" (Schwebestiefel),
## sonst "". Beide zusammen: die Flügel -- sie tragen auch über Wasser [Annahme].
static func bewegungsart(hero) -> String:
	if Rules_Artifacts.traegt(hero, "ANGEL_WINGS"): return "luft"
	if Rules_Artifacts.traegt(hero, "BOOTS_OF_LEVITATION"): return "schweben"
	return ""


## A-700: Luftvorrat am Tag = Basis [Exe: Konst::f_00c1c940; R133; Fan-Messung A-700: 2500].
static func luftvorrat() -> int:
	return BASE_MOVEMENT
