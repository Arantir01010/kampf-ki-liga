## Rules_Skills – Fertigkeiten, Fähigkeiten und das Level-Up-Angebot (reine Logik, keine Nodes).
##
## Quellen: mechanik_docs/20_helden_skills.md §1.4 (Angebot, Klassengewichte aus HeroClass.xdb), §2 (Stufenwerte),
## §3 (Fähigkeiten + Voraussetzungen aus Skills.xdb), 00_kompendium §3.3, 50_offene §9 „Level-Up-Angebot“ (Fan-Handbuch
## S. 301–302).  Daten: res://data/skills.json (tools/build_skills_json.py).
##
## Heldendict: hero.skills = {skill_id: Meisterschaft 1..3 (Rassenfertigkeit 4 nur per Amulett/Ultimate)},
##             hero.perks = [perk_id, …], hero.enlightenment_points = bereits verteilte Erleuchtungs-Attribute.
##
## Angebotsregeln (Fan-Handbuch S. 301–302 / 20_helden §1.4):
##  • max. 6 Fertigkeiten inkl. Rassenfertigkeit; Basic/Advanced/Expert erlauben 1/2/3 Fähigkeiten im Zweig.
##  • Angebot = bis zu 2 Fertigkeiten + bis zu 2 Fähigkeiten: 1 neue Fertigkeit (gewichtet nach SkillsProbs der Klasse,
##    nur auf die lernbaren skaliert) + 1 Verbesserung (gleichverteilt); ist nichts zu verbessern → 2 neue; sind alle
##    6 Plätze voll → 2 Verbesserungen.  Fähigkeiten: 1 Standardfähigkeit + 1 Klassen-/Spezialfähigkeit mit erfüllten
##    Voraussetzungen (je gleichverteilt).  „Nie Fertigkeit statt Fähigkeit oder umgekehrt“ → fehlt eine Kategorie,
##    bleibt der Platz leer [Annahme: kein Auffüllen über Kategoriegrenzen].
##  • Rassenfertigkeit wird nie über Expert angeboten (Ultimate nur über den Fähigkeitspfad, §4).
##  • Bei Fähigkeiten wird pro Zweig nur der Zug „nach jeder erlernten Fähigkeit erst eine höhere Stufe“ durch
##    perks_in_skill < mastery abgebildet.
class_name Rules_Skills
extends RefCounted

const DATA_PATH := "res://data/skills.json"
const MAX_SKILLS := 6
const MAX_MASTERY := 3
const MASTERY_DE := ["keine", "Einfach", "Geübt", "Meisterlich", "Perfekt"]
## Barbaren lernen statt Erleuchtung/Zauberei/Magieschulen ihre eigenen Varianten (§1.4) – bereits durch
## HeroClass.xdb SkillsProbs abgebildet (nur gelistete Fertigkeiten sind lernbar).
const ENLIGHTENMENT_SKILLS := ["HERO_SKILL_LEARNING", "HERO_SKILL_BARBARIAN_LEARNING"]
## Erleuchtung: +1 Attribut je 4/3/2 Level (rückwirkend), 20_helden §2.
const ENLIGHTENMENT_DIVISOR := [0, 4, 3, 2]
## Fähigkeiten mit dauerhaftem Attributbonus beim Erlernen (20_helden §3.2, Texte).
const PERK_STAT_BONUS := {
	"HERO_SKILL_SEAL_OF_PROTECTION": {"defence": 2},        # Resistenz: Verteidigung +2
	"HERO_SKILL_STUDENT_AWARD": {"knowledge": 2, "xp": 1000}, # Studierter
	"HERO_SKILL_MASTER_OF_SECRETS": {"spellpower": 2},      # Arkane Erhöhung
	"HERO_SKILL_INSIGHTS": {"spellpower": 2},               # Arkane Brillanz („steigert sich dauerhaft“ – Betrag +2 [Exe: FUN_00c1d3b0 über FUN_00c26210(3,2), Wertnummer 3 = Zauberkraft abgeleitet; bestätigt: Emulation R-993, r116_befaehigungen_rest]; der Zufallszauber dazu fehlt im Port)
	"HERO_SKILL_ACADEMY_AWARD": {"spellpower": 2, "gold": 1000},  # Belohnung des Zauberers
	"HERO_SKILL_CASTER_CERTIFICATE": {"spellpower": 2, "mana": 100},  # Arkane Vortrefflichkeit
	"HERO_SKILL_FOREST_GUARD_EMBLEM": {"attack": 2},        # Schlachtführer
	"HERO_SKILL_DEFEND_US_ALL": {"defence": 2},             # Verteidige Uns
	"HERO_SKILL_BODYBUILDING": {"defence": 2},              # Stehvermögen (+10 % TP nächster Kampf: Rules_Kampf, R-100)
	"HERO_SKILL_SECRETS_OF_DESTRUCTION": {"knowledge": 2},  # Geheimnisse der Zerstörung (R-100; der Zauber dazu in perk_erlernt)
}

## R-100: Zahlen der Befähigungen aus den Spieldaten. Jeder Wert
## `[Daten: RPGStats.json DefaultStats.xdb/<adventure|combat>/HeroSkills/<Blatt>]`, der Blattname
## steht als Kommentar; Werte, die nur der Fähigkeitstext nennt, tragen `[Daten-Text]`. Wo Text und
## Blatt sich widersprechen, gilt das Blatt (Ablenken 0,15 statt „20 %“, Kriegspfad 350 statt „100“,
## Vertrautes Gelände +2 statt „+1“). Konsumenten: Rules_Modifiers.hero_effective (Heldenwerte),
## Rules_Magic (Verderben, Versiegeln), Rules_Kampf (Auslöser im Kampf), Rules_Rassen.
const PERK_DATEN := {
	"HERO_SKILL_SCOUTING": {"sicht": 4},                                            # adventure/Scouting_VisibilityIncrease [Daten; Exe: CHero::vslot140 0x00c27cf0 c[0x118]; bestätigt: Emulation R-993, r116_befaehigungen_rest]
	"HERO_SKILL_DISGUISE_AND_RECKON": {"sicht": 12},                                # adventure/DisguiseAndReckon_VisibilityIncrease [Daten; Exe: CHero::vslot140 0x00c27cf0 c[0x11C]; bestätigt: Emulation R-993, r116_befaehigungen_rest]
	"HERO_SKILL_ROAD_HOME": {"tempo": 2, "gelaende": "TT_GRASS"},                   # combat/Knight/RoadHome/SpeedBonus, NativeTerrain [Exe: Konst::f_00b6cdb0 0xb6ce54, c[0x554]/c[0x558], Arenagelände; bestätigt: Emulation R-993, r116_befaehigungen_rest]
	"HERO_SKILL_PRAYER": {"verteidigung": 1, "initiative": 0.1, "ritter_faktor": 2},   # Knight/Prayer_DefenceBonus, _InitiativeBonus, WhiteKnight_PrayerMultiplier (R28)
	"HERO_SKILL_ENCOURAGE": {"atb": 0.33},                                          # Knight/Encourage_ATBIncrease (R28)
	"HERO_SKILL_RETRIBUTION": {"schaden_je_moral": 0.05, "deckel": 10.0},           # Knight/Retribution_DamageBonusPerMorale; Deckel 10,0 [Exe: R28; bestätigt: Emulation (r28_ritterblock, R-998)]
	"HERO_SKILL_DEMONIC_FIRE": {"basis": 10, "je_zauberkraft": 10, "mana": 5, "chance": 0.3},   # DemonLord/DemonicFire/BaseDamage, DamagePerSpellPower, ManaCost; 30 % [Daten-Text]
	"HERO_SKILL_DEMONIC_FLAME": {"faktor": 1.5},                                    # [Daten-Text: +50 %]
	"HERO_SKILL_CONSUME_CORPSE": {"tp_je_mana": 30},                                # DemonLord/ConsumeCorpseHPForOneMana
	"HERO_SKILL_CRITICAL_STRIKE": {"chance": 0.3, "faktor": 2.0},                   # DemonLord/CriticalStrike_ChanceToWork 30; ×2 [Daten-Text]
	"HERO_SKILL_DEATH_TREAD": {"tempo": 4},                                         # Necromancer/DeathTread/SpeedBonus
	"HERO_SKILL_SPIRIT_LINK": {"tp_je_mana": 75},                                   # Necromancer/SpiritLink_HPForOneMana
	"HERO_SKILL_DEATH_SCREAM": {"moral": 1, "glueck": 1, "initiative_pct": 10, "grauen_moral": 6},   # Necromancer/DeathScream_MoralePenalty, _InitiativePenalty 0,1; Glück −1 und Heulen des Grauens −6 [Daten-Text]
	"HERO_SKILL_SHAKE_GROUND": {"schaden": 10, "je_zauberkraft": 5, "atb": 0.1},    # Warlock/ShakeGroundDamage, …PerPower, …ATBReduce
	"HERO_SKILL_UNSUMMON": {"je_stufe": 10, "je_meisterschaft": 10},                # Wizard/Unsummon_DamagePerHeroLevel, _DamagePerSkillMastery
	"HERO_SKILL_MELT_ARTIFACT": {"heilung_je_stufe": 10, "atb": 0.25},              # Wizard/MeltArtifact_HealPerArtifactEffectPerHeroLevel, _ATBUsage
	"HERO_SKILL_ELITE_CASTERS": {"mana_faktor": 0.5},                             # [Daten-Text: „nur die Hälfte des üblichen Manas“]; K-640
	"HERO_SKILL_SUN_FIRE": {"je_stufe": 10},                                        # Ranger/SunFireDamagePerHeroLevel
	"HERO_SKILL_SOIL_BURN": {"je_stufe": 3},                                        # Ranger/SoilBurnDamagePerHeroLevel
	"HERO_SKILL_STORM_WIND": {"initiative_pct": 20, "tempo": 2},                    # Ranger/StormWind_InitiativePenalty 0,2, _SpeedPenalty 2 [Daten: a2p1, Patch 3.1; Grundspiel 0,1 und 1]
	"HERO_SKILL_FOG_VEIL": {"initiative_pct": 10, "schaden_pct": 25},               # Ranger/FogVeil_InitiativePenalty 0,1, _DamageDecrease 0,25 [Daten: a2p1, Patch 3.1; Grundspiel 0,1]
	"HERO_SKILL_TAP_RUNES": {"mana_je_wissen": 0.5},                                # Runemage/TapRunes_ManaRestorePerKnowledge
	"HERO_SKILL_RUNIC_ATTUNEMENT": {"moral": 2, "runden": 1},                       # Runemage/RunicAttunement_MoraleBonus, _EffectDurationInRounds
	"HERO_SKILL_OFFENSIVE_FORMATION": {"deckel": 10},                               # Runemage/Offensive_MaxOffenseBonus (R20; Deckel-Offset 0x6cc und Begrenzung bestätigt: Emulation r20_zwergenaura, R-998; Wert 10 [Daten: DefaultStats.xdb]; Formel im Regelkern fehlt (R-100))
	"HERO_SKILL_DEFENSIVE_FORMATION": {"deckel": 10},                               # Runemage/Defensive_MaxDefenseBonus (R20; Deckel-Offset 0x6d0 und Begrenzung bestätigt: Emulation r20_zwergenaura, R-998; Wert 10 [Daten: DefaultStats.xdb]; Formel im Regelkern fehlt (R-100))
	"HERO_SKILL_DISTRACT": {"atb": 0.15},                                           # Runemage/Distract_EnemyHeroInitiativeDrop
	"HERO_SKILL_SET_AFIRE": {"faktor": 0.33, "runden": 3},                          # Runemage/SetAfire_DamageMultiplier, _DamageDurationInRounds
	"HERO_SKILL_MENTORING": {"anteil": 0.25},                                       # Runemage/Mentoring_ExpPecentToGiveToVisitor
	"HERO_SKILL_EMPATHY": {"atb": 0.1},                                             # Runemage/Empathy_ATBAffectionOnMorale
	"HERO_SKILL_PREPARATION": {"auch_ohne_gegenwehr": true},                        # Runemage/Preparation_RetaliateToNER
	"HERO_SKILL_MAGIC_MIRROR": {"stufenfaktor": 2},                                 # combat/MagicMirrorLevelMultiplier (R22)
	"HERO_SKILL_POWERFULL_BLOW": {"kritisch": 0.1},                                 # Barbarian/PowerfullBlow_ChanceToCritical 10
	"HERO_SKILL_PATH_OF_WAR": {"bewegung": 250},                                    # Barbarian/PathOfWar_MovePointsBonus 250 [Daten: a2p1, Patch 3.1; Grundspiel 350]
	"HERO_SKILL_LUCK_OF_THE_BARBARIAN": {"magieschutz_je_glueck": 0.05},            # Barbarian/LuckOfTheBarbarian_MagicProofPerLuck
	"HERO_SKILL_STUNNING_BLOW": {"atb": 0.1},                                       # Barbarian/StunningBlow_ATBDrop
	"HERO_SKILL_DEFEND_US_ALL": {"kreatur": "CREATURE_ORC_WARRIOR", "faktor": 2},   # Barbarian/DefendUsAll_CreatureToCount, _CreatureCountMultiplier
	"HERO_SKILL_BODYBUILDING": {"tp_pct": 10},                                      # Barbarian/Bodybuilding_HPBonusPercent
	"HERO_SKILL_DEATH_TO_NONEXISTENT": {"faktor": 3.0},                             # Barbarian/DeathToNonexistent_DamageToSummonsMult
	"HERO_SKILL_GOBLIN_SUPPORT": {"je_tag": 1},                                     # Barbarian/GoblinSupport_GoblinsIncomePerDay (wirkt in Rules_Kriegsmaschinen, K-140)
	"HERO_SKILL_RESISTANCE": {"magieschutz_pct": 15},                               # [Daten-Text: +15 %]
	"HERO_SKILL_FAST_AND_FURIOUS": {"tempo": 1},                                    # [Daten-Text: +1]
	"HERO_SKILL_MARCH_OF_THE_MACHINES": {"initiative": 2, "tempo": 2},              # [Daten-Text: +2/+2]
	"HERO_SKILL_DEAD_LUCK": {"feind_glueck": -1},                                   # [Daten-Text: −1]
	"HERO_SKILL_MAGIC_CUSHION": {"zauberschaden_pct": -20},                         # [Daten-Text: −20 %]
	"HERO_SKILL_SPELLPROOF_BONES": {"zauberschaden_pct": -20},                      # [Daten-Text: −20 %, nur Untote, nur Zerstörung]
	"HERO_SKILL_FIRE_PROTECTION": {"feuer_faktor": 0.5},                            # [Daten-Text: 50 %]
	"HERO_SKILL_ANCIENT_SMITHY": {"feuer_pct": 10},                                 # [Daten-Text: +10 % Feuerschaden]
	"HERO_SKILL_FOREST_RAGE": {"schaden_max": 1, "fraktion": "Preserve"},           # [Daten-Text: +1 Höchstschaden, sylvanisch]
	"HERO_SKILL_ELEMENTAL_OVERKILL": {"faktor": 2.0},                               # [Daten-Text: doppelt gegen Beschworene]
	"HERO_SKILL_MASTER_OF_FIRE": {"verteidigung_pct": -50},                         # [Daten-Text: −50 % Verteidigung]
	"HERO_SKILL_MEMORY_OF_OUR_BLOOD": {"wut_min": 50, "wut_max": 100},              # [Daten-Text]
	"HERO_SKILL_ABSOLUTE_RAGE": {"wut": 500},                                       # [Daten-Text]
	"HERO_SKILL_BATTLE_ELATION": {"wut": 50},                                       # [Daten-Text]
	"HERO_SKILL_POWER_OF_BLOOD": {"faktor": 1.5},                                   # [Daten-Text: ×1,5 Gewinn und Verlust]
	"HERO_SKILL_ABSOLUTE_CHAINS": {"faktor": 2},                                    # [Daten-Text: Elementarketten ×2]
	"HERO_SKILL_LAST_STAND": {"ueberlebende": 1, "tp": 1},                          # [Daten-Text: die letzte Kreatur überlebt; 1 TP Annahme]
	"HERO_SKILL_ABSOLUTE_CHARGE": {"faktor": 3},                                    # [Daten-Text: Gerechte Strafe dreifach]
	"HERO_SKILL_CUNNING_OF_THE_WOODS": {"raecher_chance": 0.1},                     # [Daten-Text: +10 % kritischer Treffer des Rächers; wirkt in Rules_Rassen.RAECHER_PERKS]
	"HERO_SKILL_HOLY_CHARGE": {"stufen_plus": 3, "atb": 0.5},                         # K-999 [Exe: Kampf_Aktionen, CCombatHero::vslot2_o160; Stufe + 3 bestätigt: Emulation (r111_heldenschlag, R-998)]
	"HERO_SKILL_DEMONIC_STRIKE": {"stufen_plus": 3, "atb": 0.5},                      # K-999
	"HERO_SKILL_MAGIC_BOND": {"atb": 0.5},                                                # K-999
	"HERO_SKILL_COUNTERSPELL": {"kostenfaktor": 2},                                      # K-999 [Exe: Kampf::f_00b87e00]
	"HERO_SKILL_MULTISHOT": {"stufen_plus": 3},                                           # K-999 [Exe: Kampf::f_00b81320]
	"HERO_SKILL_SNIPE_DEAD": {"stufen_plus": 3, "erzfeind_faktor": 2},                   # K-999
	"HERO_SKILL_REFRESH_RUNE": {"atb": 0.0},                                              # K-999 (Text: 50 %)
	"HERO_SKILL_IMBUE_ARROW": {"atb": 1.0},                                               # K-998 [Exe: ImbueArrow_ATBDropOnCast 0]
	"HERO_SKILL_IMBUE_BALLISTA": {},                                                   # K-998 [Exe: Kampf::f_00bbd1d0]
	"HERO_SKILL_EXPLODING_CORPSES": {"zauber": "Fireball", "zauberkraft": 1},          # K-998 [Exe: FUN_00d608c0]
	"HERO_SKILL_EAGLE_EYE": {},                                                         # K-997 [Exe: Kampf::f_00bd2070]
	"HERO_SKILL_ELEMENTAL_VISION": {},                                                  # K-997 [Exe: Konst::f_00c4a3d0]
	"HERO_SKILL_ELEMENTAL_BALANCE": {},                                                 # K-997 [Exe: FUN_00d5c4f0]
	"HERO_SKILL_CHILLING_STEEL": {"anteil": 0.1},                                        # K-997 [Exe: Kampf::f_00bc3280]
	"HERO_SKILL_CHILLING_BONES": {"anteil": 0.05, "schwelle": 0.5},                      # K-997 [Exe: Schlag_Schaden 0x00bc17a0]
	"HERO_SKILL_TELEPORT_ASSAULT": {"atb": 0.5},                                         # K-997 [Exe: 0x00b7f556]
	"HERO_SKILL_WILDFIRE": {"feuer": 50, "verteidigung_faktor": 0.5},                          # K-997 [Exe: Konst::f_00bc33c0, Schaden_Abschluss]
	"HERO_SKILL_FIRE_AFFINITY": {"faktor": 1.4},                                          # K-997 [Exe: 0xfdd1dc]
	"HERO_SKILL_ETERNAL_LIGHT": {"reinigung_faktor": 0.5, "widerstand": 0.5},            # K-997 [Exe: FUN_00d60320, FUN_00c78a90]
	"HERO_SKILL_NAVIGATION": {"faktor": 1.5},                                            # R-705 [Exe: Konst::f_00c1c940]
	"HERO_SKILL_SCHOLAR": {},                                                            # R-705
	"HERO_SKILL_WARCRY_LEARNING": {},                                                    # R-705
	"HERO_SKILL_HAUNT_MINE": {"kreatur": "Necropolis/Manes", "je_zwei_wochen": 5, "hoechstens": 25},   # R-715 [Exe: FUN_00abf960]
	"HERO_SKILL_SPOILS_OF_WAR": {"anteil": 0.02, "zufall": [0.5, 1.0]},                      # R-715 [Exe: Kampf::f_00badfb0]
	"HERO_SKILL_HERALD_OF_DEATH": {},                                                        # R-715 [Exe: FUN_00d014e0, Tabelle 0x0109091c]
	"HERO_SKILL_NO_REST_FOR_THE_WICKED": {"vorrat_je_stufe": 5, "vorrat_grund": 7},             # R-715 [Exe: Kampf::f_00badcc0]
	"HERO_SKILL_GRAIL_VISION": {"radius": 2},                                               # [Exe: CWorld::vslot69, Rules_Puzzle.GUNST_RADIUS]
	"HERO_SKILL_DARK_RITUAL": {},                                                # R-715 [Exe: FUN_00c614c0, FUN_00c619a0]
	"HERO_SKILL_FORTUNATE_ADVENTURER": {"brunnen": "-1 -> +1"},                             # R-735 [Exe: 0xd3d384; bestätigt: Emulation R-993, r116_befaehigungen_rest], Schätze R99
	"HERO_SKILL_SNATCH": {"letzter_schritt": 0},                                 # R-705/R-735 [Exe: FUN_00c1be20]
	"HERO_SKILL_RUNIC_ARMOR": {"zauberkraft": 4},                                    # R-735 [Exe: CCombatHero::vslot9, Arkane Rüstung +4]
}

## R-100: Die Verderben-Fertigkeiten der Barbaren, je Schule dieselben drei Befähigungen. Die
## Fertigkeit selbst senkt die **Meisterschaft des gegnerischen Wirkenden** nach Tabelle
## [Daten: Barbarian/{Basic,Advanced,Expert}ShatterMagic/SpellTrainedDecrease]; fällt sie unter
## „keine“, sinkt die Zauberkraft um 25 %/50 % je Stufe darunter [Daten: …SpellpowerDecreaseFor
## TrainedDrop1BelowNone 0,25, …Drop2 0,5]. Stören ×1,5 Mana [Daten: CorruptMagic_SpellCostIncrease
## 0,5], Dämpfen −25 % Zauberkraft [Daten: WeakenMagic_SpellPowerDecrease 0,25], Verzögern −0,25
## Zeitleiste des Wirkenden [Daten: DetainMagic_CasterExtraATBDrop 0,25]. Versiegeln (Zauberer):
## doppeltes Mana für die Schule [Daten-Text].
const VERDERBEN := {
	"DESTRUCTIVE": {"skill": "HERO_SKILL_SHATTER_DESTRUCTIVE_MAGIC", "stoeren": "HERO_SKILL_CORRUPT_DESTRUCTIVE",
		"daempfen": "HERO_SKILL_WEAKEN_DESTRUCTIVE", "verzoegern": "HERO_SKILL_DETAIN_DESTRUCTIVE", "versiegeln": ""},
	"DARK": {"skill": "HERO_SKILL_SHATTER_DARK_MAGIC", "stoeren": "HERO_SKILL_CORRUPT_DARK",
		"daempfen": "HERO_SKILL_WEAKEN_DARK", "verzoegern": "HERO_SKILL_DETAIN_DARK", "versiegeln": "HERO_SKILL_SUPRESS_DARK"},
	"LIGHT": {"skill": "HERO_SKILL_SHATTER_LIGHT_MAGIC", "stoeren": "HERO_SKILL_CORRUPT_LIGHT",
		"daempfen": "HERO_SKILL_WEAKEN_LIGHT", "verzoegern": "HERO_SKILL_DETAIN_LIGHT", "versiegeln": "HERO_SKILL_SUPRESS_LIGHT"},
	"SUMMONING": {"skill": "HERO_SKILL_SHATTER_SUMMONING_MAGIC", "stoeren": "HERO_SKILL_CORRUPT_SUMMONING",
		"daempfen": "HERO_SKILL_WEAKEN_SUMMONING", "verzoegern": "HERO_SKILL_DETAIN_SUMMONING", "versiegeln": ""},
}
## [Verderben-Meisterschaft 0..3][Meisterschaft des Wirkenden 0..4] -> Abzug
const VERDERBEN_ABZUG := [[0, 0, 0, 0, 0], [1, 1, 1, 0, 0], [2, 2, 2, 1, 0], [2, 2, 2, 1, 1]]
const VERDERBEN_UNTER_NULL := [0.0, 0.25, 0.5]
const STOEREN_KOSTEN := 0.5
const DAEMPFEN_ZAUBERKRAFT := 0.25
const VERZOEGERN_ATB := 0.25
const VERSIEGELN_KOSTEN := 2.0

## Die Barbaren-Doppel wirken wie ihr Vorbild (gleicher Text in skills.json); `wirkt` fragt beide.
const PERK_ALIAS := {
	"HERO_SKILL_BARBARIAN_ANCIENT_SMITHY": "HERO_SKILL_ANCIENT_SMITHY",
	"HERO_SKILL_BARBARIAN_WEAKENING_STRIKE": "HERO_SKILL_WEAKENING_STRIKE",
	"HERO_SKILL_BARBARIAN_SOIL_BURN": "HERO_SKILL_SOIL_BURN",
	"HERO_SKILL_BARBARIAN_FOG_VEIL": "HERO_SKILL_FOG_VEIL",
	"HERO_SKILL_BARBARIAN_INTELLIGENCE": "HERO_SKILL_INTELLIGENCE",
	"HERO_SKILL_BARBARIAN_ELITE_CASTERS": "HERO_SKILL_ELITE_CASTERS",
	"HERO_SKILL_BARBARIAN_STORM_WIND": "HERO_SKILL_STORM_WIND",
	"HERO_SKILL_BARBARIAN_FIRE_PROTECTION": "HERO_SKILL_FIRE_PROTECTION",
	"HERO_SKILL_BARBARIAN_SUN_FIRE": "HERO_SKILL_SUN_FIRE",
	"HERO_SKILL_BARBARIAN_DISTRACT": "HERO_SKILL_DISTRACT",
	"HERO_SKILL_BARBARIAN_DARK_REVELATION": "HERO_SKILL_DARK_REVELATION",
	"HERO_SKILL_BARBARIAN_MENTORING": "HERO_SKILL_MENTORING",
	"HERO_SKILL_BARBARIAN_MYSTICISM": "HERO_SKILL_MYSTICISM",
}

## Zauber, die eine Befähigung beim Erlernen mitbringt [Daten-Text]. „Auf Geübter Stufe“ (Macht der
## Eile/Zähigkeit) heißt im Port: die Meisterschaft des Helden [Annahme].
const PERK_ZAUBER := {
	"HERO_SKILL_POWER_OF_HASTE": ["Mass_Haste"],
	"HERO_SKILL_POWER_OF_STONE": ["Mass_Stoneskin"],
	"HERO_SKILL_TELEPORT_ASSAULT": ["Teleport"],
	"HERO_SKILL_FIRE_AFFINITY": ["Summon_Elementals"],
	"HERO_SKILL_SHAKE_GROUND": ["Earthquake"],
	"HERO_SKILL_RUNIC_ARMOR": ["Celestial_Shield"],     # R-735: Arkane Rüstung [Exe: FUN_00c1d3b0 Fall 0xc1e3e7, SPELL 0x22; bestätigt: Emulation R-993, r116_befaehigungen_rest]
}

## R-100: Befähigungen, die der Kern **nicht** umsetzt -- je Kennung der Grund. Sie stehen hier,
## damit jede Kennung aus skills.json im Regelkern benannt ist und der Grund neben ihr steht; die
## Tabelle in docs/mechanik/60_fertigkeiten_befaehigungen.md ist daraus gespiegelt. Teilweise
## umgesetzte tragen den Rest hier.
const PERK_OFFEN := {
	"HERO_SKILL_RAISE_ARCHERS": "[Text]",
}


## R-100: Hat der Held die Befähigung -- oder ihr Barbaren-Doppel?
static func wirkt(hero, id: String) -> bool:
	if has_perk(hero, id): return true
	# K-982: der Ring des Bannens gibt die Befähigung Bannen [Daten-Text: RING_OF_UNSUMMONING desc_de]
	if id == "HERO_SKILL_UNSUMMON" and hero is Dictionary and Rules_Artifacts.equipped(hero).has("RING_OF_UNSUMMONING"): return true
	for alias in PERK_ALIAS:
		if PERK_ALIAS[alias] == id and has_perk(hero, alias): return true
	return false


## Zahl einer Befähigung aus PERK_DATEN (0, wenn unbekannt).
static func zahl(id: String, feld: String, vorgabe: float = 0.0) -> float:
	var d = PERK_DATEN.get(id, {})
	return float(d.get(feld, vorgabe)) if d is Dictionary else vorgabe


## R-100: Verderben des Gegners gegen einen Wirkenden dieser Schule und Meisterschaft:
## {meisterschaft: gesenkte Stufe, zauberkraft_faktor: 1 − Dämpfen − Unter-Null-Abzug}.
static func verderben(gegner, schule: String, meisterschaft: int) -> Dictionary:
	var out := {"meisterschaft": meisterschaft, "zauberkraft_faktor": 1.0}
	var v: Dictionary = VERDERBEN.get(schule, {})
	if gegner == null or v.is_empty(): return out
	var st := clampi(mastery(gegner, str(v.skill)), 0, 3)
	var abzug := int(VERDERBEN_ABZUG[st][clampi(meisterschaft, 0, 4)])
	out.meisterschaft = maxi(0, meisterschaft - abzug)
	var unter := clampi(abzug - meisterschaft, 0, 2)
	var faktor := 1.0 - float(VERDERBEN_UNTER_NULL[unter])
	if has_perk(gegner, str(v.daempfen)): faktor -= DAEMPFEN_ZAUBERKRAFT
	out.zauberkraft_faktor = maxf(0.0, faktor)
	return out


## Manakostenfaktor durch den Gegner: Stören ×1,5, Versiegeln ×2.
static func verderben_kostenfaktor(gegner, schule: String) -> float:
	var v: Dictionary = VERDERBEN.get(schule, {})
	if gegner == null or v.is_empty(): return 1.0
	var f := 1.0
	if has_perk(gegner, str(v.stoeren)): f *= 1.0 + STOEREN_KOSTEN
	if str(v.versiegeln) != "" and has_perk(gegner, str(v.versiegeln)): f *= VERSIEGELN_KOSTEN
	return f


## Zeitleistenabzug des Wirkenden nach dem Zauber: Verzögern (Schule) 0,25 + Ablenken 0,15.
static func verderben_verzoegerung(gegner, schule: String) -> float:
	if gegner == null: return 0.0
	var v: Dictionary = VERDERBEN.get(schule, {})
	var d := 0.0
	if not v.is_empty() and has_perk(gegner, str(v.verzoegern)): d += VERZOEGERN_ATB
	if wirkt(gegner, "HERO_SKILL_DISTRACT"): d += zahl("HERO_SKILL_DISTRACT", "atb")
	return d


## Mentor: der Schüler bekommt so viel Erfahrung, dass er 25 % der des Mentors hat
## [Daten: Mentoring_ExpPecentToGiveToVisitor 0,25]. Liefert die Gabe (0, wenn er mehr hat).
static func mentor_erfahrung(mentor, schueler) -> int:
	if not wirkt(mentor, "HERO_SKILL_MENTORING"): return 0
	var ziel := int(floor(float(Rules_Held.von(mentor).xp) * zahl("HERO_SKILL_MENTORING", "anteil")))
	return maxi(0, ziel - Rules_Held.von(schueler).xp)


## R-705: Was ein Heldentreffen lehrt [Exe: CMeetHeroCmd::vslot7 0x00b28380 -> Konst::f_00b3bf60 (Mentor) und
## FUN_00b40f10 (Zauber, Kriegsrufe), unbestätigt]: in beiden Richtungen, erst a -> b, dann b -> a. Mentor gibt dem anderen
## so viel Erfahrung, dass er 25 % der seinen hat (mentor_erfahrung, jedes Treffen, nur der Unterschied). Hat einer der
## beiden Gelehrter, lernt jeder die Zauber des anderen, die er lernen kann (Rules_Magic.can_learn; Abenteuerzauber ab
## ihrer Heldenstufe); hat einer Kriegsrufkunde, ebenso die Kriegsrufe -- lernen kann sie, wer Barbar ist
## (HERO_SKILL_DEMONIC_RAGE) und die Heldenstufe des Rufs hat [Annahme: andere brauchen eine Fertigkeit, die die EXE
## nicht verrät]. Ändert die Zauberbücher; die Erfahrung liefert es als {xp_a, xp_b}, gutschreiben muss der Aufrufer.
static func treffen_lernen(a: Dictionary, b: Dictionary) -> Dictionary:
	var aus := {"xp_a": 0, "xp_b": 0, "zauber_a": [], "zauber_b": []}
	aus.xp_b = mentor_erfahrung(a, b)
	var b_xp := Rules_Held.von(b).xp + int(aus.xp_b)          # die Gegenrichtung rechnet mit dem neuen Stand
	if wirkt(b, "HERO_SKILL_MENTORING"):
		aus.xp_a = maxi(0, int(floor(float(b_xp) * zahl("HERO_SKILL_MENTORING", "anteil"))) - Rules_Held.von(a).xp)
	var gelehrt := wirkt(a, "HERO_SKILL_SCHOLAR") or wirkt(b, "HERO_SKILL_SCHOLAR")
	var rufe := wirkt(a, "HERO_SKILL_WARCRY_LEARNING") or wirkt(b, "HERO_SKILL_WARCRY_LEARNING")
	for paar in [[a, b, "zauber_b"], [b, a, "zauber_a"]]:
		var lehrer := Rules_Held.von(paar[0])              # D-030
		var schueler_h := Rules_Held.von(paar[1])
		var schueler: Dictionary = paar[1]
		for id in lehrer.zauber_lesen().duplicate():
			var sid := str(id)
			if schueler_h.kennt_zauber(sid): continue
			var ruf := Rules_Kampfschreie.ist_ruf(sid)
			var kann := false
			if ruf:
				kann = rufe and mastery(schueler, "HERO_SKILL_DEMONIC_RAGE") > 0 and schueler_h.level >= Rules_Kampfschreie.held_ab(sid)
			elif Rules_Magic.ABENTEUERZAUBER.has(sid):
				kann = gelehrt and schueler_h.level >= int(Rules_Magic.ABENTEUERZAUBER[sid].get("stufe", 0))
			else:
				kann = gelehrt and Rules_Magic.can_learn(schueler, sid)
			if not kann: continue
			schueler_h.spells.append(sid)
			(aus[paar[2]] as Array).append(sid)
	return aus


## R-100: Wirkungen beim Erlernen einer Befähigung -- Attributboni (PERK_STAT_BONUS), Zauber
## (PERK_ZAUBER), Finstere Enthüllung (sofort eine Stufe: Erfahrung auf die nächste Schwelle,
## die Stufenprüfung übernimmt der Aufrufer), Geheimnisse der Zerstörung (ein unbekannter
## Zerstörungszauber Kreis 1–3), Arkane Allwissenheit (alle Zauber). Liefert den Meldungszusatz.
static func perk_erlernt(hero: Dictionary, id: String, rng: RandomNumberGenerator, kingdom_resources = null) -> String:
	var h := Rules_Held.von(hero)                        # D-030
	var msg := ""
	var bonus: Dictionary = PERK_STAT_BONUS.get(id, {})
	for k in bonus:
		match k:
			"gold":
				if kingdom_resources != null: kingdom_resources["gold"] = int(kingdom_resources.get("gold", 0)) + int(bonus[k])
			"xp": h.xp += int(bonus[k])                   # Stufenprüfung übernimmt der Aufrufer
			"mana": h.mana += int(bonus[k])
			_: h.set(k, int(h.get(k)) + int(bonus[k]))   # PERK_STAT_BONUS: attack ... knowledge (Stolperstein 143.1)
		msg += ", %s %+d" % [Rules_Hero.STAT_DE.get(k, k), int(bonus[k])]
	for sp in PERK_ZAUBER.get(id, []):
		if Rules_Magic.learn(hero, str(sp)): msg += ", Zauber %s" % Rules_Magic.name_de(str(sp))
	var kern := str(PERK_ALIAS.get(id, id))
	if kern == "HERO_SKILL_BODYBUILDING": h.stehvermoegen_offen = true   # +10 % TP im nächsten Kampf (Rules_Kampf)
	match kern:
		"HERO_SKILL_DARK_REVELATION":
			var naechste := Rules_Experience.xp_for_level(h.level + 1)
			if h.xp < naechste:
				h.xp = naechste
				msg += ", eine Stufe sofort"
		"HERO_SKILL_SECRETS_OF_DESTRUCTION":
			var kandidaten: Array = []
			for sid in Rules_Magic.spells():
				var s: Dictionary = Rules_Magic.spell(str(sid))
				if str(s.get("school", "")) == "DESTRUCTIVE" and int(s.get("level", 9)) <= 3 and not Rules_Magic.knows(hero, str(sid)):
					kandidaten.append(str(sid))
			if not kandidaten.is_empty():
				var wahl := str(kandidaten[rng.randi_range(0, kandidaten.size() - 1)]) if rng != null else str(kandidaten[0])
				Rules_Magic.learn(hero, wahl)
				msg += ", Zauber %s" % Rules_Magic.name_de(wahl)
		"HERO_SKILL_ABSOLUTE_WIZARDY":
			var n := 0
			for sid in Rules_Magic.spells():
				if Rules_Magic.learn(hero, str(sid)): n += 1
			msg += ", %d Zauber" % n
	return msg

const JsonDatei := preload("res://rules/json_datei.gd")   # T-952: der eine Leser, schreibgeschützt
static var _data: Dictionary = {}


# ---------------------------------------------------------------- Daten
static func data() -> Dictionary:
	if _data.is_empty(): _data = JsonDatei.woerterbuch(DATA_PATH)
	return _data

static func skills() -> Dictionary: return data().get("skills", {})
static func perks() -> Dictionary: return data().get("perks", {})
static func skill(id: String) -> Dictionary: return skills().get(id, {})
static func perk(id: String) -> Dictionary: return perks().get(id, {})
static func is_skill(id: String) -> bool: return skills().has(id)
static func is_perk(id: String) -> bool: return perks().has(id)

static func racial_skill(cls: String) -> String:
	return str(data().get("racial", {}).get(cls, ""))

## Gewichte neuer Fertigkeiten je Klasse (HeroClass.xdb SkillsProbs); nur diese sind für die Klasse lernbar.
static func class_probs(cls: String) -> Dictionary:
	return data().get("class_probs", {}).get(cls, {})

## Deutscher Name einer Fertigkeit auf Stufe m (1..4) bzw. einer Fähigkeit.
static func name_de(id: String, mastery: int = 1) -> String:
	if is_skill(id):
		var n: Array = skill(id).get("name_de", [])
		if n.is_empty(): return id
		return str(n[clampi(mastery, 1, n.size()) - 1])
	if is_perk(id): return str(perk(id).get("name_de", id))
	return id

## Grundname der Fertigkeit ohne Stufenpräfix („Einfache Landkunde“ → „Landkunde“).
static func base_name_de(id: String) -> String:
	var n := name_de(id, 1)
	for pre in ["Einfache ", "Einfacher ", "Einfaches "]:
		if n.begins_with(pre): return n.substr(pre.length())
	return n

static func desc_de(id: String, mastery: int = 1) -> String:
	if is_skill(id):
		var d: Array = skill(id).get("desc_de", [])
		if d.is_empty(): return ""
		return str(d[clampi(mastery, 1, d.size()) - 1])
	return str(perk(id).get("desc_de", ""))


# ---------------------------------------------------------------- Held
## Neue Helden: Rassenfertigkeit Basic (20_helden §1.1); Startfertigkeiten/-fähigkeiten aus der Heldentabelle §6.2.
static func init_hero(hero: Dictionary, start_skills: Dictionary = {}, start_perks: Array = []) -> void:
	var h := Rules_Held.von(hero)                        # D-030
	var sk := {}
	var racial := racial_skill(h.klasse_oder("Knight"))
	if racial != "": sk[racial] = 1
	for id in start_skills: sk[id] = int(start_skills[id])
	h.skills = sk
	h.perks = Array(start_perks).duplicate()
	h.enlightenment_points = 0

## D-030: `hero` ist ein Helden-Dictionary oder null -- gelesen über Rules_Held, ohne etwas anzulegen.
static func mastery(hero, id: String) -> int:
	if not (hero is Dictionary): return 0
	return Rules_Held.von(hero).meisterschaft(id)

static func has_perk(hero, id: String) -> bool:
	return hero is Dictionary and Rules_Held.von(hero).hat_talent(id)

static func skill_count(hero) -> int:
	return Rules_Held.von(hero).fertigkeiten_lesen().size() if hero is Dictionary else 0

static func enlightenment(hero) -> int:
	var m := 0
	for id in ENLIGHTENMENT_SKILLS: m = maxi(m, mastery(hero, id))
	return m

## Fähigkeiten des Helden in einem Zweig.
static func perks_in_skill(hero, skill_id: String) -> Array:
	var out := []
	for p in Rules_Held.von(hero).talente_lesen():
		if str(perk(p).get("skill", "")) == skill_id: out.append(p)
	return out

## Fertigkeiten, die die Klasse lernen kann und der Held noch nicht hat.
static func learnable_skills(hero) -> Array:
	var out := []
	var h := Rules_Held.von(hero)                        # D-030
	for id in class_probs(h.klasse_oder("Knight")):
		if not h.fertigkeiten_lesen().has(id): out.append(id)
	out.sort()
	return out

static func upgradable_skills(hero) -> Array:
	var out := []
	var sk := Rules_Held.von(hero).fertigkeiten_lesen()      # D-030
	for id in sk:
		if int(sk[id]) < MAX_MASTERY: out.append(id)
	out.sort()
	return out

## Fähigkeit erlernbar? Fertigkeit vorhanden, freier Platz im Zweig (1/2/3 nach Stufe), Voraussetzungen der Klasse.
## Rückgabe "" = ok, sonst Grund (deutsch).
static func perk_check(hero, perk_id: String) -> String:
	var p := perk(perk_id)
	if p.is_empty(): return "unbekannte Fähigkeit"
	var k := _perk_kontext(hero)
	return _perk_grund(p, perk_id, k.cls, k.skills, k.habe, k.zweig)

## Was perk_check am Helden braucht, einmal gelesen (T-975): Klasse, Fertigkeiten, erlernte Fähigkeiten als Menge und
## die Zahl der erlernten Fähigkeiten je Zweig (jeder Eintrag der Liste zählt, wie bei perks_in_skill).
## available_perks prüft damit alle Fähigkeiten, ohne den Helden je Fähigkeit neu zu lesen.
## R-993: `skills` trägt an der Rassenfertigkeit die wirksame Meisterschaft (wirksame_meisterschaft), sonst die Stufe.
static func _perk_kontext(hero) -> Dictionary:
	var h := Rules_Held.von(hero)                        # D-030
	var habe := {}
	var zweig := {}
	for q in h.talente_lesen():
		habe[q] = true
		var s := str(perk(q).get("skill", ""))
		zweig[s] = int(zweig.get(s, 0)) + 1
	var cls := h.klasse_oder("Knight")
	var sk: Dictionary = h.fertigkeiten_lesen()
	var rs := racial_skill(cls)
	if int(sk.get(rs, 0)) > 0:
		var w := wirksame_meisterschaft(hero, rs)
		if w != int(sk.get(rs, 0)):
			sk = sk.duplicate()                          # den Helden nicht verändern
			sk[rs] = w
	return {"cls": cls, "skills": sk, "habe": habe, "zweig": zweig}


## R-993: wirksame Meisterschaft einer Fertigkeit -- die Stufe, an der Rassenfertigkeit der Klasse plus
## `racial_skill_plus` der Artefakte (Amulett der Perfekten Beherrschung); liegt die Summe außerhalb 0..4, dann 0
## [Exe: 0x00c25830; bestätigt: Emulation (r126_stufenaufstieg, R-993)]. Der Zweigdeckel (_perk_grund) und der Mentor
## (Rules_Objects.mentor_skill_frei) rechnen damit.
static func wirksame_meisterschaft(hero, sid: String) -> int:
	if not (hero is Dictionary): return 0
	var h := Rules_Held.von(hero)
	var m := h.meisterschaft(sid)
	if sid != "" and sid == racial_skill(h.klasse_oder("Knight")):
		m += int(Rules_Artifacts.modifiers(hero).get("racial_skill_plus", 0))
	return m if m >= 0 and m <= 4 else 0

## Der Kern von perk_check: dieselbe Reihenfolge der Gründe, `p` = perk(perk_id), der Held als _perk_kontext.
## `kurz`: nur "" (frei) oder nicht gefragt -- der Grund ist dann der Platzhalter "x"; die Gründe zu formatieren
## (Namen nachschlagen) war der größte Posten im Level-Up-Angebot (T-975).
static func _perk_grund(p: Dictionary, perk_id: String, cls: String, skills: Dictionary, habe: Dictionary, zweig: Dictionary, kurz: bool = false) -> String:
	if p.is_empty(): return "unbekannte Fähigkeit"
	if habe.has(perk_id): return "bereits erlernt"
	var sid := str(p.get("skill", ""))
	var m := int(skills.get(sid, 0))                    # wirksame Meisterschaft (_perk_kontext)
	if m <= 0: return "x" if kurz else "Fertigkeit %s fehlt" % base_name_de(sid)
	# R-993: Deckel des Zweigs = wirksame Meisterschaft, an der Rassenfertigkeit der Klasse ab wirksam 3 gilt 4; die
	# Ultimative zählt im Zweig ihrer Grundfertigkeit mit und unterliegt demselben Deckel (vorher vom Deckel
	# ausgenommen, die Rassenfertigkeit mit der Stufe gedeckelt) [Exe: FUN_00b42a20; bestätigt: Emulation
	# (r126_stufenaufstieg, R-993)]
	var deckel := 4 if m >= 3 and sid == racial_skill(cls) else m
	if int(zweig.get(sid, 0)) >= deckel:
		return "x" if kurz else "kein freier Fähigkeitsplatz (Stufe %s)" % MASTERY_DE[mini(m, MASTERY_DE.size() - 1)]
	match str(p.type):
		"class", "ultimate":
			if str(p.get("class", "")) != cls: return "x" if kurz else "nur für %s" % str(p.get("class", ""))
		"special":
			if not p.get("prereqs", {}).has(cls): return "x" if kurz else "für %s nicht verfügbar" % cls
	var pre: Array = p.get("prereqs", {}).get(cls, [])
	for q in pre:
		if not habe.has(q): return "x" if kurz else "benötigt %s" % name_de(q)
	return ""

static func perk_available(hero, perk_id: String) -> bool:
	return perk_check(hero, perk_id) == ""

## Die beiden Töpfe des Stufenaufstiegs: `standard` = Standard- und Klassenfähigkeiten, sonst Spezial- und Ultimate-
## Fähigkeiten (R-775) [Exe: FUN_00c1ef70, Fähigkeitsarten STANDART/CLASS gegen SPECIAL/UNIQUE; R126; unbestätigt].
const TOPF_STANDARD := ["standard", "class"]
static func available_perks(hero, standard: bool) -> Array:
	var out := []
	var alle := perks()
	var k := _perk_kontext(hero)                         # T-975: der Held einmal gelesen, nicht je Fähigkeit
	var cls: String = k.cls
	var skills: Dictionary = k.skills
	var habe: Dictionary = k.habe
	var zweig: Dictionary = k.zweig
	for id in alle:
		var p: Dictionary = alle[id]
		if TOPF_STANDARD.has(str(p.get("type", ""))) != standard: continue
		if _perk_grund(p, str(id), cls, skills, habe, zweig, true) == "": out.append(id)
	out.sort()
	return out


# ---------------------------------------------------------------- Fertigkeitenrad (U-991)
## Alle Fertigkeiten, die die Klasse lernen kann: die Rassenfertigkeit zuerst, dann nach Klassengewicht
## (HeroClass.xdb SkillsProbs) absteigend, bei Gleichstand nach Kennung -- 13 je Klasse [Daten: HeroClass.xdb].
static func class_skills(cls: String) -> Array:
	var probs := class_probs(cls)
	var racial := racial_skill(cls)
	var rest: Array = []
	for id in probs:
		if str(id) != racial: rest.append(str(id))
	rest.sort_custom(func(a, b):
		var pa := int(probs.get(a, 0))
		var pb := int(probs.get(b, 0))
		return pa > pb if pa != pb else str(a) < str(b))
	var out: Array = []
	if racial != "": out.append(racial)
	out.append_array(rest)
	return out

## Kann die Klasse diese Befähigung überhaupt lernen? Dieselbe Regel wie perk_check, nur ohne Helden: Standard für
## jede Klasse, Klassen- und Ultimativfähigkeit nur für ihre Klasse, Spezialfähigkeit nur, wenn `prereqs` die Klasse
## nennt [Daten: Skills.xdb].
static func perk_fuer_klasse(cls: String, perk_id: String) -> bool:
	var p := perk(perk_id)
	if p.is_empty(): return false
	var t := str(p.get("type", ""))
	if t == "standard": return true
	if t == "class" or t == "ultimate": return str(p.get("class", "")) == cls
	if t == "special": return p.get("prereqs", {}).has(cls)
	return false

## Befähigungen eines Zweigs, die die Klasse lernen kann, in der Reihenfolge der Daten. Summe über die 13 Zweige
## = die Fähigkeitenzahl des Skillwheels 3.0 je Klasse (71_skillwheel_abgleich §1: Ritter 94, Barbar 80,
## Dämonenfürst 103 …) [Fan-Messung: Skillwheel 3.0], geprüft in tests/regeln/test_fertigkeitenrad.gd.
static func class_perks(cls: String, skill_id: String) -> Array:
	var out: Array = []
	for pid in skill(skill_id).get("perks", []):
		if perk_fuer_klasse(cls, str(pid)): out.append(str(pid))
	return out

## Voraussetzungen einer Befähigung für die Klasse (Kennungen anderer Befähigungen) [Daten: Skills.xdb SkillPrerequisites].
static func perk_prereqs(cls: String, perk_id: String) -> Array:
	return Array(perk(perk_id).get("prereqs", {}).get(cls, []))

## Stand einer Befähigung für den Helden: "erlernt", "verfuegbar" (perk_check ohne Einwand) oder "gesperrt" mit dem
## Grund aus perk_check; `voraussetzungen` je Voraussetzung {id, hat}.
static func perk_stand(hero, perk_id: String) -> Dictionary:
	var cls := Rules_Held.von(hero).klasse_oder("Knight") if hero != null else "Knight"
	var vor: Array = []
	for q in perk_prereqs(cls, perk_id):
		vor.append({"id": str(q), "hat": has_perk(hero, str(q))})
	if hero == null:
		return {"stand": "gesperrt", "grund": "kein Held", "voraussetzungen": vor}
	if has_perk(hero, perk_id):
		return {"stand": "erlernt", "grund": "", "voraussetzungen": vor}
	var grund := perk_check(hero, perk_id)
	return {"stand": "verfuegbar" if grund == "" else "gesperrt", "grund": grund, "voraussetzungen": vor}

## Das Rad eines Helden: je Fertigkeit der Klasse {id, rasse, meisterschaft, chance, befaehigungen: [{id, stand,
## grund, voraussetzungen}], fertigkeit: fertigkeit_stand} -- die Sicht, die ui/fertigkeitenrad.gd zeichnet.
static func rad(hero) -> Array:
	var cls := Rules_Held.von(hero).klasse_oder("Knight") if hero != null else "Knight"
	var probs := class_probs(cls)
	var racial := racial_skill(cls)
	var out: Array = []
	for sid in class_skills(cls):
		var bef: Array = []
		for pid in class_perks(cls, str(sid)):
			var st := perk_stand(hero, str(pid))
			st["id"] = str(pid)
			bef.append(st)
		out.append({"id": str(sid), "rasse": str(sid) == racial, "meisterschaft": mastery(hero, str(sid)),
			"chance": int(probs.get(sid, 0)), "befaehigungen": bef,
			"fertigkeit": fertigkeit_stand(hero, str(sid))})       # R-991: lernbar/verbesserbar/gesperrt mit Grund
	return out


# ---------------------------------------------------------------- Angebot
static func _weighted(cands: Array, weights: Dictionary, rng: RandomNumberGenerator) -> String:
	var total := 0
	for c in cands: total += int(weights.get(c, 0))
	if total <= 0: return str(cands[rng.randi_range(0, cands.size() - 1)])
	var roll := rng.randi_range(0, total - 1)
	var acc := 0
	for c in cands:
		acc += int(weights.get(c, 0))
		if roll < acc: return str(c)
	return str(cands[-1])

static func _uniform(cands: Array, rng: RandomNumberGenerator) -> String:
	return str(cands[rng.randi_range(0, cands.size() - 1)])

## R-991: Art des Stufenaufstiegs, eine Einstellung der Partie vor Spielbeginn (Einrichtung, Spielstand, Netzspiel) --
## für alle Spieler gleich, KI eingeschlossen. "original": zufällige Angebote wie im Original (unten, je Saat
## unverändert); "rad": freie Wahl am Fertigkeitenrad aus allem, was nach denselben Regeln erreichbar ist
## [Port-Zusatz, Nutzerwunsch 16.12.2026; Vorbild Fan-Werkzeug Skillwheel 3.0, 71_skillwheel_abgleich].
const AUFSTIEG_ORIGINAL := "original"
const AUFSTIEG_RAD := "rad"
const AUFSTIEG_ARTEN := [AUFSTIEG_ORIGINAL, AUFSTIEG_RAD]

## Gültige Art oder die Vorgabe (Original) -- für Werte aus Spielstand, Netz und Einrichtung.
static func aufstieg_art(art) -> String:
	return str(art) if AUFSTIEG_ARTEN.has(str(art)) else AUFSTIEG_ORIGINAL

## Level-Up-Angebot: {"skills": [{id, angebot_art: "new"|"upgrade", mastery}], "perks": [{id}]}.
## (`angebot_art`, nicht `kind`: `kind` ist im Projekt die Art eines Kartenobjekts, D-040.)
## R-991: `art` AUFSTIEG_RAD liefert statt der Ziehung alles Erreichbare (rad_angebot, ohne Würfel); jede andere Art
## ist das Original, Ziehung und Würfelfolge wie vor R-991 (tests/regeln/test_stufenaufstieg_art.gd, Fingerabdruck).
static func offer(hero: Dictionary, rng: RandomNumberGenerator, art: String = AUFSTIEG_ORIGINAL) -> Dictionary:
	if art == AUFSTIEG_RAD: return rad_angebot(hero)
	var out := {"skills": [], "perks": []}
	var learn := learnable_skills(hero)
	var upg := upgradable_skills(hero)
	var probs := class_probs(Rules_Held.von(hero).klasse_oder("Knight"))
	var slots_free := skill_count(hero) < MAX_SKILLS
	var picked_new := []
	var picked_upg := []
	# 1 neue + 1 Verbesserung; fehlt eine Kategorie: zweite aus der anderen
	var want_new := 1 if slots_free and not learn.is_empty() else 0
	var want_upg := 1 if not upg.is_empty() else 0
	if want_new == 0 and not upg.is_empty(): want_upg = 2
	if want_upg == 0 and slots_free and not learn.is_empty(): want_new = 2
	for i in range(want_new):
		var rest := learn.filter(func(s): return not picked_new.has(s))
		if rest.is_empty(): break
		picked_new.append(_weighted(rest, probs, rng))
	for i in range(want_upg):
		var rest := upg.filter(func(s): return not picked_upg.has(s))
		if rest.is_empty(): break
		picked_upg.append(_uniform(rest, rng))
	for s in picked_new: out.skills.append({"id": s, "angebot_art": "new", "mastery": 1})
	for s in picked_upg: out.skills.append({"id": s, "angebot_art": "upgrade", "mastery": mastery(hero, s) + 1})
	# R-775: je Topf eine Fähigkeit; ist ein Topf leer, kommt sie aus allen verfügbaren (nie dieselbe zweimal)
	# [Exe: FUN_00c218f0 -- FUN_00c1ef70(0,1,0), sonst (0,1,1); dann (Fähigkeit1,0,1), sonst (Fähigkeit1,1,1); R126]
	var std_topf := available_perks(hero, true)           # T-975: je Topf einmal, nicht viermal
	var spc_topf := available_perks(hero, false)
	var alle: Array = std_topf + spc_topf
	var std := std_topf
	if std.is_empty(): std = alle
	var erste := ""
	if not std.is_empty():
		erste = _uniform(std, rng)
		out.perks.append({"id": erste})
	var spc := spc_topf.filter(func(x): return x != erste)
	if spc.is_empty(): spc = alle.filter(func(x): return x != erste)
	if not spc.is_empty(): out.perks.append({"id": _uniform(spc, rng)})
	return out

## R-991: Angebot am Fertigkeitenrad -- jede neue Fertigkeit, die die Klasse lernen kann (solange einer der sechs Plätze
## frei ist), jede Verbesserung bis Meisterlich und jede Fähigkeit, die perk_check zulässt (Voraussetzungen, Plätze je
## Zweig nach Meisterschaft, Rassenfertigkeit mit vier Plätzen ab Meisterlich, Klassen- und Spezialfähigkeiten nur für
## ihre Klassen). Dieselben Regeln wie die Ziehung, nur ohne Zufall: was offer() ziehen könnte, steht hier, und nichts
## sonst. Reihenfolge wie im Rad (class_skills), Fähigkeiten nach Zweig in Datenreihenfolge. Würfelt nicht.
static func rad_angebot(hero: Dictionary) -> Dictionary:
	var out := {"skills": [], "perks": [], "art": AUFSTIEG_RAD}
	var cls := Rules_Held.von(hero).klasse_oder("Knight")
	var lernbar := learnable_skills(hero)
	var besser := upgradable_skills(hero)
	var frei := skill_count(hero) < MAX_SKILLS
	var reihe := class_skills(cls)
	for sid in besser:                                   # Fertigkeiten außerhalb der Klasse (Startwerte) hinten
		if not reihe.has(sid): reihe.append(sid)
	var verfuegbar := {}
	for pid in available_perks(hero, true) + available_perks(hero, false): verfuegbar[pid] = true
	for sid in reihe:
		if besser.has(sid):
			out.skills.append({"id": sid, "angebot_art": "upgrade", "mastery": mastery(hero, sid) + 1})
		elif frei and lernbar.has(sid):
			out.skills.append({"id": sid, "angebot_art": "new", "mastery": 1})
	var gesehen := {}
	for sid in reihe:
		for pid in skill(str(sid)).get("perks", []):
			if verfuegbar.has(str(pid)) and not gesehen.has(str(pid)):
				gesehen[str(pid)] = true
				out.perks.append({"id": str(pid)})
	for pid in verfuegbar:                               # Sicherheitsnetz: Fähigkeiten ohne Zweig in der Reihe
		if not gesehen.has(pid): out.perks.append({"id": pid})
	return out

## R-991: Stand einer Fertigkeit am Rad -- "verbesserbar", "lernbar" oder "gesperrt" mit Grund (deutsch), dieselben
## Regeln wie offer()/rad_angebot: höchstens MAX_SKILLS Fertigkeiten, Verbesserung bis Meisterlich (die vierte Stufe
## der Rassenfertigkeit nur über das Amulett, §4), neu nur, was die Klasse lernen kann.
static func fertigkeit_stand(hero, sid: String) -> Dictionary:
	if not (hero is Dictionary): return {"stand": "gesperrt", "grund": "kein Held"}
	var m := mastery(hero, sid)
	if m > 0:
		if m >= MAX_MASTERY: return {"stand": "gesperrt", "grund": "höchste Meisterschaft (%s) erreicht" % MASTERY_DE[mini(m, MASTERY_DE.size() - 1)]}
		return {"stand": "verbesserbar", "grund": ""}
	if skill_count(hero) >= MAX_SKILLS:
		return {"stand": "gesperrt", "grund": "schon %d Fertigkeiten (höchstens %d)" % [skill_count(hero), MAX_SKILLS]}
	if not learnable_skills(hero).has(sid):
		return {"stand": "gesperrt", "grund": "für %s nicht lernbar" % Rules_Held.von(hero).klasse_oder("Knight")}
	return {"stand": "lernbar", "grund": ""}

## Gewählte Option anwenden: {"id": …} aus offer().skills oder .perks. Liefert Beschreibung (deutsch) oder "" bei Fehler.
## kingdom_resources: optionales Ressourcen-Dict (Belohnung des Zauberers +1000 Gold).
static func apply_choice(hero: Dictionary, choice: Dictionary, rng: RandomNumberGenerator, kingdom_resources = null) -> String:
	var id := str(choice.get("id", ""))
	if is_skill(id):
		var m := mastery(hero, id)
		if m == 0 and skill_count(hero) >= MAX_SKILLS: return ""
		if m >= MAX_MASTERY: return ""
		Rules_Held.von(hero).skills[id] = m + 1
		sync_enlightenment(hero, rng)
		return "%s erlernt" % name_de(id, m + 1)
	if is_perk(id):
		if not perk_available(hero, id): return ""
		Rules_Held.von(hero).perks.append(id)
		return "Fähigkeit %s erlernt" % name_de(id) + perk_erlernt(hero, id, rng, kingdom_resources)   # R-100
	return ""

## Erleuchtung rückwirkend: Ziel = floor(Level / (4|3|2)) Zusatzattribute; fehlende Punkte werden nach Klassengewichten
## verteilt (20_helden §2, Algorithmus §1.4 „rückwirkend“). Liefert die vergebenen Attribute.
static func sync_enlightenment(hero: Dictionary, rng: RandomNumberGenerator) -> Array:
	var m := enlightenment(hero)
	var out := []
	if m <= 0: return out
	var h := Rules_Held.von(hero)
	var target: int = h.level / int(ENLIGHTENMENT_DIVISOR[m])
	while h.enlightenment_points < target:
		out.append(Rules_Hero.level_up_stat(hero, rng))
		h.enlightenment_points += 1
	return out


## R-715: Spuk in der Mine -- beim Erobern einer Mine ziehen Gespenster (CREATURE_MANES) als Garnison ein:
## min(((Tag0 / 7 + 2) / 2) · 5, 25), Tag0 = Tag − 1, ganzzahlig -- Woche 1–2: 5, 3–4: 10 … ab Woche 9: 25
## [Exe: FUN_00abf960 aus CAdvMapMine::vslot3_o328 0x00d2ad50; Literale 5, 7, 25]. Einmal beim Erobern, nicht wöchentlich.
const SPUK_KREATUR := "Necropolis/Manes"
static func spuk_geister(tag: int) -> int:
	var tag0 := maxi(0, tag - 1)
	return mini(((tag0 / 7 + 2) / 2) * 5, 25)


## R-735: Was ein anderer Spieler von der Armee eines Helden sieht [Exe: CHero::vslot9_o28 0x00c286a0 -> FUN_00c494a0]:
## 0 genaue Zahlen (eigener oder verbündeter Betrachter; oder ein Held des Betrachters mit Erkundung hat ihn in Sicht),
## 1 nur das Mengenwort, 3 nur der stärkste Stapel ohne Zahl. Tarnen und Erkunden senkt die Stufe um eins: in Sicht 1,
## sonst 3. Ohne Tarnung außer Sicht: 1.
const ARMEE_GENAU := 0
const ARMEE_MENGENWORT := 1
const ARMEE_STAERKSTER := 3
static func armee_sicht(eigen_oder_verbuendet: bool, erkundet: bool, getarnt: bool) -> int:
	if eigen_oder_verbuendet: return ARMEE_GENAU
	if getarnt: return ARMEE_MENGENWORT if erkundet else ARMEE_STAERKSTER
	return ARMEE_GENAU if erkundet else ARMEE_MENGENWORT
