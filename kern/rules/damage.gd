## Rules_Damage – physical damage pipeline of HoMM5 TotE 3.1 (pure logic, no nodes).
##
## Sources: mechanik_docs/00_kompendium.md §2.4–2.9, 10_kampf.md §3.1/3.2/4/6,
## 90_notizen_fightlogic.txt. Confidence tags as in the docs:
## [offiziell] / [Fan-Messung] / [Annahme].
## Gleitkomma: wo das Original in 32 Bit rechnet (A/D-Faktor, Schadensabschluss, Heldenangriff), rechnet der
## Regelkern Schritt fuer Schritt mit rules/f32.gd -- float32, Rundung zur Null wie das Spiel (R-998). Die Emulation
## lief im Spielmodus (MXCSR 0x7F80); ob der Kampf am laufenden Original so rundet, ist unbestaetigt (rules/f32.gd).
class_name Rules_Damage
extends RefCounted

const F := preload("res://rules/f32.gd")

# ---------------------------------------------------------------------------
# Constants (all cited)
# ---------------------------------------------------------------------------

## A/D-Faktor (10_kampf §3.1 Schritt 3, R6): f = 1 + DamageIncrease·(A−D) fuer A > D, sonst
## 1/(1 + DamageDecrease·(D−A)), Schritt fuer Schritt in float32 wie im Original (`attack_defence_factor`).
## Steigung des Angriffszweigs, +5 % je Punkt.  [Daten: DefaultStats.xdb DamageIncrease 0.05] [Fan-Messung: fightlogic;
## Fan-Handbuch S. 302] (00_kompendium §2.4)
const ATTACK_BONUS_PER_POINT: float = 0.05
## Steigung des Verteidigungszweigs; 1/(1 + 0,05·x) ist die alte Schreibweise 1 − x/(20+x).
## [Daten: DefaultStats.xdb DamageDecrease 0.05] [Fan-Messung: fightlogic] (§2.4)
const DEFENCE_REDUCTION_PER_POINT: float = 0.05
## **Keine Kappung** (R-998). Die alte Regel -- hoechstens x3 (ATTACK_FACTOR_CAP, ab A−D = 40), mindestens x0,1
## (DEFENCE_FACTOR_FLOOR, ab D−A = 180) [Fan-Messung: fightlogic] -- ist fuer das Original widerlegt: weder
## Schaden_Abschluss noch der KI-Helfer kappen, und die Felder DamageIncreaseCap 3 / DamageDecreaseCap 0,1 in
## DefaultStats.xdb liest kein Gleitkommabefehl der Exe (Offsets 0x1d4/0x1dc, Byte-Scan ueber .text). A−D = 60 gibt
## x4, D−A = 200 x1/11. [Exe: Regeln::Schaden_Abschluss 0x00bca100, Konst::f_00bb8800; bestaetigt: Emulation
## (r6_schaden_ad, 3210 + 401 Faelle, R-998)] -- ob die Getter A/D (Slot 0x198/0x19c) oder ein Aufrufer vorher
## begrenzen, ist am laufenden Original nicht gemessen (Probe mit A−D >= 41).
## Rundungszugabe des Schadensabschlusses: trunc(f32(x·f) + 0,0001f), mindestens 1.
## [Exe: Regeln::Schaden_Abschluss 0x00bca100 (0x00bca7fa..0x00bca811); bestaetigt: Emulation (r6_schaden_ad,
## 3210 Faelle, R-998)]
const ABSCHLUSS_ZUGABE: float = 0.0001
## Verteidigen: der Bonus ist ein **additiver** Posten auf den bis dahin fertigen
## Verteidigungswert -- also einschliesslich Heldenanteil, Zaubern und Effekten, und **nach** allen
## Additionen. Damit ist die alte Frage „Kreatur allein oder Kreatur + Held" beantwortet: Kreatur
## + Held. [Exe: Konst::f_00b66530; bestaetigt: Original 07.10.2026, 1000 Bauern (D1) mit Held D44 verteidigen gegen 300 Skelette: 23 Tote = 70 Schaden wie mit Bonus 13 auf D45 (Kreatur allein: 83), R-280] (Logbuch R21, Aufgabe K-310)
##
##   f = ABILITY_TAKE_ROOTS ? 0.5 : 0.3
##   mit HERO_SKILL_HOLD_GROUND: f *= 2   (eigene Konstante je Zweig, kein gemeinsamer Faktor)
##   Bonus = max(1, trunc(D * f + 0.001));  D = D + Bonus
##
## Neu gegenueber der Doku: der Bonus ist **mindestens 1**, und er wird mit derselben
## +0,001-Zugabe abgeschnitten wie der Schaden (R6). Die dokumentierten Prozente stimmen als
## *Ergebnis* (+30 % / +60 % / +50 % / +100 %), nicht als Rechenweg.
const DEFEND_BONUS: float = 0.30
const DEFEND_BONUS_TAKE_ROOTS: float = 0.50
const HOLD_GROUND_MULT: float = 2.0
## Rundungszugabe wie im Original (R6/R21).
const DEFEND_TRUNC_EPS: float = 0.001
## Die alte Fassung: ein zweiter Prozentsatz fuer Standhalten. Sie wird nicht mehr gelesen -- das
## Original multipliziert den Faktor, statt einen eigenen Prozentwert zu fuehren. Als Zitat
## erhalten [offiziell S. 24; AoH Skills].
const STAND_YOUR_GROUND_BONUS: float = 0.60


## Additiver Verteidigen-Bonus nach R21. `d` = fertiger Verteidigungswert vor der Haltung.
static func defend_bonus(d: float, take_roots: bool = false, hold_ground: bool = false) -> int:
	var f := DEFEND_BONUS_TAKE_ROOTS if take_roots else DEFEND_BONUS
	if hold_ground:
		f *= HOLD_GROUND_MULT
	return maxi(1, int(d * f + DEFEND_TRUNC_EPS))

## Luck / morale: 10 % per point, capped at 50 % (value itself uncapped since 3.0).  [Fan-Messung: Fan-Handbuch S. 313; HC 21702] (§2.6/2.7)
const LUCK_CHANCE_PER_POINT: float = 0.10
const LUCK_CHANCE_CAP: float = 0.50
const MORALE_CHANCE_PER_POINT: float = 0.10
const MORALE_CHANCE_CAP: float = 0.50
## Der Moralwurf des Originals ist ganzzahlig: `M = clamp(Moral, -5, +5)`, `Chance = 10*M`,
## `Wurf = Rand(1,100)`, Erfolg bei **Wurf < Chance**. Weil die 100 eingeschlossen ist und
## Gleichstand nichts tut, loest Moral +-1..5 mit **9 / 19 / 29 / 39 / 49 %** aus, nicht mit
## 10/20/30/40/50. [Exe: Regeln::MoralWurfGut 0x00b5f360, Regeln::MoralWurfSchlecht 0x00b5f250;
## bestaetigt: Emulation (r1_moral, 3006 Faelle, R-998)] (Logbuch R1, Aufgabe K-310)
const MORALE_CLAMP: int = 5
const MORALE_ROLL_MAX: int = 100
## Good luck doubles, bad luck halves the final damage (applied last).  [offiziell S. 26–27; Fan-Handbuch S. 313]
## [Daten: DefaultStats.xdb LuckAndMorale/GoodLuck_DamageMultiplier 2, BadLuck_DamageMultiplier 0.5]
## [Exe: Regeln::GlueckWurf 0x00b5f460, Offsets 0xacc/0xad0; bestaetigt: Emulation (r2_glueck, 5867 Faelle, R-998)]
const LUCK_GOOD_MULT: float = 2.0
const LUCK_BAD_MULT: float = 0.5
## R2 (K-340): der Gluecksklemmwert und die Wurfobergrenze, wie beim Moralwurf (R1).
## **Achtung, kleiner Unterschied:** R1 wuerfelt `Rand(1,100)`, R2 `Rand(0,100)` -- beide
## mit 101 Ausgaengen, die wirksame Rate ist also in beiden Faellen `Chance/101`:
## 9,9 / 19,8 / 29,7 / 39,6 / 49,5 % fuer |Glueck| 1..5, nicht 10/20/30/40/50 %.
const LUCK_CLAMP: int = 5
const LUCK_ROLL_MAX: int = 100
## Elfenglueck (HERO_SKILL 116) ersetzt den Gluecksfaktor durch eine **andere** Konstante: GlueckWurf und
## GlueckFaktor_Maximal lesen dann Offset 0x6a8 statt 0xacc -- Feld 6 des Blocks Ranger = ElvenLuck_DamageMultiplier.
## [Daten: DefaultStats.xdb Ranger/ElvenLuck_DamageMultiplier 2.25, in allen drei xdb-Fassungen]
## [Exe: Regeln::GlueckWurf 0x00b5f460, Offset 0x6a8; bestaetigt: Emulation (r2_glueck, 5867 Faelle, R-998)] (R2)
const LUCK_GOOD_MULT_ELVEN: float = 2.25

## Ranged modifiers (10_kampf §6, 00_kompendium §2.9) – all multiplicative, applied after the additive bonus sums.
const RANGED_DISTANCE_PENALTY: float = 0.5       ## distance > half arena length  [offiziell S. 25; Fan-Handbuch S. 302]
const RANGED_MELEE_PENALTY: float = 0.5          ## shooter fighting in melee     [Fan-Handbuch S. 302]
const RANGED_WALL_PENALTY: float = 0.5           ## target behind intact town wall [Fan-Handbuch S. 308]
const RANGED_OBSTACLE_PENALTY: float = 1.0       ## obstacles give NO penalty in H5 [Fan-Messung: kein Beleg → Annahme "kein Malus"] (§2.9)
const ARENA_LENGTH_STANDARD: int = 12            ## 12 columns in attack direction  [Fan-Messung: AoH Combat / Fan-Handbuch]
const ARENA_LENGTH_SIEGE: int = 14               ## siege 14×14 (Fan-Handbuch S. 308; AoH says 14×16 – conflict) [Fan-Messung]

## Hero attack: kills K(tier, level) creatures, linear in level between K1 (level 1) and K31 (level 31).
## Damage = trunc(HP × K), **ohne Abzug** (K-580) [Exe: Konst::f_00db1540 0x00db1540, gerufen vom Heldenangriff
## NWorld::CCombatHero 0x00daedb0: (int)(((K30 − K1)·(Stufe − 1)/30,0 + K1)·TP); bestätigt: vier Vorschauen im Original
## 3.1, I-430 -- Bauer 6, Goblin-Hexendoktor 10, Harpunierer 10, Scharfrichter 20]. Bis K-580 zog der Port 0,01 ab
## (trunc(HP × K − 0,01) [Fan-Messung: fightlogic]) und lag bei ganzzahligem Produkt einen Punkt zu niedrig.
## Die Tabellen stehen in den Daten als HeroSkills/Melee/HeroDamageLevel1 und …Level30, je acht Einträge
## [Daten: DefaultStats.xdb]; trotz des Namens teilt die Formel durch 30, den zweiten Wert erreicht Stufe 31.
## Index = Kreaturenstufe 1..8.
const HERO_K1: Array[float] = [2.0, 1.0, 0.8, 0.5, 0.3, 0.2, 0.1, 0.01]
const HERO_K31: Array[float] = [12.0, 9.0, 6.5, 4.5, 3.0, 2.0, 1.5, 0.15]
## Divisor der Interpolation. [Exe: Konstante 0xf5e548 = 30,0f in Konst::f_00db1540; bestaetigt: Emulation
## (r84_heldenangriff, 12243 Faelle, R-998)]
const HERO_LEVEL_SPAN: float = 30.0
## Das Original hält die Tabellen als 32-Bit-Float (0,01 wird 0,0099999998, 0,1 wird 0,1000000015) und rechnet in
## **SSE-Einzelgenauigkeit**, nicht in der x87-FPU mit 80 Bit (Befehle 0x00db1650..0x00db167b: subss, cvtdq2ps, mulss,
## cvtdq2ps, divss, addss, mulss, cvttss2si): jeder Schritt wird auf float32 gerundet, im Spielmodus zur Null
## (rules/f32.gd). Ein reell ganzzahliges Produkt landet dadurch oft einen Punkt darunter -- Bauer (3 TP) bei
## Heldenstufe 2: 6, nicht 7. Bis R-998 rechnete der Port in double mit +1e-9 und lag in 6 723 der 12 243 Faelle der
## Probe einen Punkt zu hoch. [Exe: Konst::f_00db1540 0x00db1540; bestaetigt: Emulation (r84_heldenangriff,
## 12243 Faelle, R-998)] Die Tabellenwerte gehen als float32 zum Naechsten ein, wie die Probe sie hinterlegt; wie das
## Spiel die xdb-Zahl in float32 wandelt, ist nicht gemessen [Annahme].
const TRUNC_EPSILON: float = 1e-6


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

static func trunc_dmg(x: float) -> int:
	return int(floor(x + TRUNC_EPSILON))


## Attack/defence factor f_AD per 10_kampf §3.1 step 3 -- ohne Kappung, jeder Schritt in float32 wie die SSE-Befehle
## des Originals (0x00bca308..0x00bca378): diff = A − D; A > D: f = DamageIncrease·diff + 1, sonst
## f = 1/(1 − DamageDecrease·diff); Gleichstand laeuft ueber den zweiten Zweig (f = 1). Die Steigungen gehen als
## float32 zum Naechsten ein, wie sie in der Konstantentabelle stehen.
## [Exe: Regeln::Schaden_Abschluss 0x00bca100, Konst::f_00bb8800; bestaetigt: Emulation (r6_schaden_ad,
## 3210 + 401 Faelle, R-998)]
static func attack_defence_factor(attack: float, defence: float) -> float:
	var diff: float = F.sub(F.r(attack), F.r(defence))
	if diff > 0.0:
		return F.add(F.mul(F.naechst(ATTACK_BONUS_PER_POINT), diff), 1.0)
	return F.div(1.0, F.sub(1.0, F.mul(F.naechst(DEFENCE_REDUCTION_PER_POINT), diff)))


## Der Schadensabschluss des Originals auf dem reinen A/D-Weg (keine Faehigkeiten, kein Held): `x` mal f_AD mal `z`,
## je Schritt in float32, plus 0,0001f, abgeschnitten (cvttss2si), mindestens 1. Welcher von x und z der Rohschaden
## ist, ist unbelegt; beide werden nur multipliziert (die Tabelle der Probe hat z = 1). Die Faehigkeits- und
## Heldenzweige der Funktion sind nicht emuliert -- `creature_damage` rechnet die Prozentposten weiter in double.
## [Exe: Regeln::Schaden_Abschluss 0x00bca100; bestaetigt: Emulation (r6_schaden_ad, 3210 Faelle, R-998)]
static func schaden_abschluss(x: float, attack: float, defence: float, z: float = 1.0) -> int:
	return maxi(1, _abschluss(x, attack_defence_factor(attack, defence), z))


## Der Kern des Abschlusses ohne "mindestens 1": f32(f32(x·f_AD)·z) + 0,0001f, abgeschnitten. Die Zugabe gleicht die
## float32-Rundung aus -- ohne sie fiele z. B. 30 x 0,8 (f_AD bei D−A = 5, als float32 0,79999995) auf 23 statt 24.
## [Exe: Regeln::Schaden_Abschluss 0x00bca100; bestaetigt: Emulation (r6_schaden_ad, 3210 Faelle, R-998)]
static func _abschluss(x: float, f_ad: float, z: float = 1.0) -> int:
	var p: float = F.mul(F.mul(F.r(x), f_ad), F.r(z))
	return F.trunc_i(F.add(p, F.naechst(ABSCHLUSS_ZUGABE)))


static func _stat(stats: Dictionary, keys: Array, default: float = 0.0) -> float:
	for k in keys:
		if stats.has(k):
			return float(stats[k])
	return default


# ---------------------------------------------------------------------------
# Creature damage
# ---------------------------------------------------------------------------

## Physical creature damage (00_kompendium §2.4, 10_kampf §3.1 steps 1–6, 8).
## attacker: {attack|AttackSkill, min_dmg|MinDamage, max_dmg|MaxDamage}
## defender: {defence|DefenceSkill}
## attack_bonus_pct / defence_bonus_pct: sum of additive percent bonuses in PERCENT (e.g. 20.0 for Advanced Defence).
## extra_mult: product of multiplicative special factors (distance ×0.5, wall ×0.5, …); luck is NOT applied here.
## Returns {"min": int, "max": int, "rolled": int, "factor": float}. Randomness only affects "rolled"
## (base = n × random_float(min,max), non-integer  [Fan-Messung: fightlogic]).
## f_AD kommt ohne Kappung in float32 (`attack_defence_factor`), abgeschnitten wird wie im Schadensabschluss des
## Originals (`_abschluss`: float32 zur Null, + 0,0001f; R-998). Prozentposten und extra_mult gehen dort als ein
## Faktor z hinter f_AD ein -- die Reihenfolge der Posten im Original ist nicht emuliert [Annahme]. Das "mindestens 1"
## des Originals (10_kampf.md Z. 262) setzt diese Funktion nicht auf; exakt wie das Original ist der reine A/D-Weg
## (`schaden_abschluss`).
static func creature_damage(attacker: Dictionary, defender: Dictionary, stack_size: int,
		attack_bonus_pct: float = 0.0, defence_bonus_pct: float = 0.0,
		rng: RandomNumberGenerator = null, extra_mult: float = 1.0) -> Dictionary:
	var a := _stat(attacker, ["attack", "AttackSkill"])
	var d := _stat(defender, ["defence", "DefenceSkill"])
	var dmin := _stat(attacker, ["min_dmg", "MinDamage"])
	var dmax := _stat(attacker, ["max_dmg", "MaxDamage"])
	var f_ad := attack_defence_factor(a, d)
	var f_bonus := (1.0 + attack_bonus_pct / 100.0) * (1.0 - defence_bonus_pct / 100.0) * extra_mult
	var mult := f_ad * f_bonus
	var n := float(stack_size)
	# Grundwurf wie im Original: bei n > 3 werden **drei** Wuerfe gezogen und hochskaliert,
	# bei n <= 3 genau n Wuerfe summiert -- nicht ein Wurf mal n. Mittelwert bleibt gleich,
	# die Streuung ist die des Originals (bei grossen Stapeln deutlich enger).
	# [Exe: Regeln::Schaden_Basis 0x00bc96e0; bestaetigt: Emulation (r6_schaden_ad, 564 Faelle, R-998)] (Logbuch R6, Aufgabe K-310)
	var base := n * dmin
	if rng != null:
		if dmax <= dmin:
			base = n * dmin
		elif stack_size > 3:
			var summe := 0.0
			for i in range(3):
				summe += rng.randf_range(dmin, dmax)
			base = (n / 3.0) * summe
		else:
			var s2 := 0.0
			for i in range(maxi(1, stack_size)):
				s2 += rng.randf_range(dmin, dmax)
			base = s2
	return {
		"min": _abschluss(n * dmin, f_ad, f_bonus),
		"max": _abschluss(n * dmax, f_ad, f_bonus),
		"rolled": _abschluss(base, f_ad, f_bonus),
		"factor": mult,
	}


## Applies the luck result (10_kampf §3.1 step 7: luck is applied LAST on the truncated total).
## luck_result: +1 good, −1 bad, 0 none (see roll_luck).
static func apply_luck(damage: int, luck_result: int) -> int:
	if luck_result > 0:
		return trunc_dmg(damage * LUCK_GOOD_MULT)
	if luck_result < 0:
		return trunc_dmg(damage * LUCK_BAD_MULT)
	return damage


# ---------------------------------------------------------------------------
# Hero attack (00_kompendium §2.5)
# ---------------------------------------------------------------------------

## Number of creatures "killed" K(tier, level), linear interpolation K1→K31 (extrapolates beyond 31) -- in der
## Reihenfolge des Originals ((K31 − K1)·(Stufe − 1)/30 + K1), mit den Tabellenwerten als 32-Bit-Float (K-580) und
## jedem Schritt in float32 zur Null (subss, cvtdq2ps, mulss, divss, addss; R-998).
## [Exe: Konst::f_00db1540 0x00db1540; bestaetigt: Emulation (r84_heldenangriff, 12243 Faelle, R-998)]
static func hero_kill_coefficient(hero_level: int, creature_tier: int) -> float:
	var t: int = clampi(creature_tier, 1, HERO_K1.size()) - 1
	var k1: float = F.naechst(HERO_K1[t])
	var x: float = F.sub(F.naechst(HERO_K31[t]), k1)
	x = F.mul(x, F.r(float(hero_level - 1)))
	x = F.div(x, HERO_LEVEL_SPAN)
	return F.add(x, k1)


## Hero damage = trunc(HP × K): das Produkt in float32 zur Null, abgeschnitten wie cvttss2si. Ignores A/D and all
## skill percents [Fan-Messung: fightlogic]; ohne Abzug (K-580, s. o.).
## [Exe: Konst::f_00db1540 0x00db1540; bestaetigt: Emulation (r84_heldenangriff, 12243 Faelle, R-998)]
static func hero_damage(hero_level: int, creature_tier: int, target_hp: int) -> int:
	return F.trunc_i(F.mul(hero_kill_coefficient(hero_level, creature_tier), F.r(float(target_hp))))


## Ein Wert, wie ihn eine 32-Bit-Float-Variable des Originals hält (zum Naechsten, wie Tabellenwerte und Konstanten);
## Rechenschritte runden mit rules/f32.gd `F.r` (zur Null).
static func _f32(x: float) -> float:
	return F.naechst(x)


# ---------------------------------------------------------------------------
# Luck & morale
# ---------------------------------------------------------------------------

static func luck_chance(luck: int) -> float:
	return minf(LUCK_CHANCE_CAP, LUCK_CHANCE_PER_POINT * absi(luck))


## Nennchance des Moralwurfs (10 % je Punkt, gekappt). Die **wirksame** Rate liegt einen
## Prozentpunkt darunter, weil der Wurf ganzzahlig ist -- siehe `morale_chance_pct`/`roll_morale`.
static func morale_chance(morale: int) -> float:
	return minf(MORALE_CHANCE_CAP, MORALE_CHANCE_PER_POINT * absi(morale))


## Chance in ganzen Prozent, wie das Original sie fuehrt: `10 * clamp(|Moral|, 0, 5)`.
## [Exe: Regeln::MoralWurfGut 0x00b5f360; bestaetigt: Emulation (r1_moral, 3006 Faelle, R-998)] (R1)
static func morale_chance_pct(morale: int) -> int:
	return 10 * clampi(absi(morale), 0, MORALE_CLAMP)


## Der ganzzahlige Moralwurf des Originals mit vorgegebenem Wurf: Erfolg, wenn `Wurf < 10*clamp(|M|,0,5)`.
## Reine Form fuer den Emulationstest (tests/daten/emulation/r1_moral.json, R-998): Moral -7..7 x Wurf 1..100,
## gute und schlechte Moral je eine Originalfunktion, beide symmetrisch.
## [Exe: Regeln::MoralWurfGut 0x00b5f360, MoralWurfSchlecht 0x00b5f250; bestaetigt: Emulation (r1_moral, 3006 Faelle, R-998)] (R1)
static func morale_roll_hits_wurf(morale: int, wurf: int) -> bool:
	return morale != 0 and wurf < morale_chance_pct(morale)


## Der ganzzahlige Moralwurf des Originals: Erfolg, wenn `Rand(1,100) < 10*M`.
## Liefert true bei Erfolg. [Exe: Regeln::MoralWurfGut 0x00b5f360; bestaetigt: Emulation (r1_moral, R-998)] (R1)
static func morale_roll_hits(morale: int, rng: RandomNumberGenerator) -> bool:
	if morale == 0 or rng == null:
		return false
	return morale_roll_hits_wurf(morale, rng.randi_range(1, MORALE_ROLL_MAX))


## Chance in ganzen Prozent, wie das Original sie fuehrt: `10 * clamp(|Glueck|, 0, 5)`.
## [Exe: Regeln::GlueckWurf 0x00b5f460; bestaetigt: Emulation (r2_glueck, 5867 Faelle, R-998)] (R2, K-340)
static func luck_chance_pct(luck: int) -> int:
	return 10 * clampi(absi(luck), 0, LUCK_CLAMP)


## Der ganzzahlige Glueckswurf des Originals mit vorgegebenem Wurf: Erfolg, wenn `Wurf < 10*clamp(|L|,0,5)`.
## Reine Form fuer den Emulationstest (R-998). [Exe: Regeln::FaehigkeitWurf 0x00bb9ed0; bestaetigt: Emulation (r2_glueck, 5867 Faelle, R-998)] (R2, K-340)
static func luck_roll_hits_wurf(luck: int, wurf: int) -> bool:
	return luck != 0 and wurf < luck_chance_pct(luck)


## Der ganzzahlige Gluecksswurf des Originals: Erfolg, wenn `Rand(0,100) < 10*L`.
## [Exe: Regeln::FaehigkeitWurf 0x00bb9ed0; bestaetigt: Emulation (r2_glueck, 5867 Faelle, R-998)] (R2, K-340)
static func luck_roll_hits(luck: int, rng: RandomNumberGenerator) -> bool:
	if luck == 0 or rng == null:
		return false
	return luck_roll_hits_wurf(luck, rng.randi_range(0, LUCK_ROLL_MAX))


## Der allgemeine Prozentwurf des Originals mit vorgegebenen Wuerfen (Reine Form fuer den Emulationstest, R-998):
## Chance >= 100 trifft ohne Wurf (auch im Wurfmodus 2), Chance <= 0 nie (auch im Wurfmodus 1); dazwischen trifft
## Wurfmodus 1 immer, 2 nie, sonst `wurf < chance` mit `wurf` aus Rand(0,100). Uebergibt der Aufrufer eine Einheit,
## deren Held den Gluecksstreich (HERO_SKILL 32) hat, bekommt ein Fehlwurf einen zweiten Wurf `wurf2` gegen dieselbe
## Chance -- das tun 16 von 46 Aufrufstellen (15 erreichbar; Furcht, Schreckliche Gegenwart, Brutalitaet, Todesschlag, Baerengebruell, Schutzpfeile, Blendender Angriff, Schlafender Schlag, Laeuterer, Peitschenhieb, Wunde, Feuermal -- NZ4), der Glueckswurf nicht. Den zweiten Wurf in
## Wurfmodus 3 verhaelt sich wie Modus 0 (zweiter Rand-Aufruf beobachtet, nz4_faehigkeitswurf_gluecksstreich, R-993).
## [Exe: Regeln::FaehigkeitWurf 0x00bb9ed0; bestaetigt: Emulation (r2_glueck, 5867 Faelle, R-998); bestaetigt: Emulation (nz4_faehigkeitswurf_gluecksstreich, 3875 Faelle, R-993)] (R2, NZ4)
static func faehigkeit_wurf_hits_wurf(chance: int, wurf: int, wurf2: int = -1, modus: int = 0,
		gluecksstreich: bool = false) -> bool:
	if chance >= 100:
		return true
	if chance <= 0:
		return false
	if modus == 1 or modus == 2:
		return modus == 1
	if wurf < chance:
		return true
	return gluecksstreich and wurf2 >= 0 and wurf2 < chance


## Der **vollstaendige** Glueckswurf aus R2, in der Reihenfolge des Originals (K-340, berichtigt nach der Emulation
## R-998). Liefert `{ergebnis, faktor, grund}`: `ergebnis` +1/0/-1 wie bisher, `faktor` der Multiplikator (nur der
## macht Elfenglueck darstellbar) und `grund` den Log-Text des Originals. `opts`:
##   `wuerfelt`          false = kein Glueckswurf (Schritt 1: der Nachschlag in der Kampftabelle je Einheitentyp,
##                       Kennzeichen 0 -> 1,0 ohne Wurf; welche Typen das sind, ist `[unbekannt]`, `[Annahme]` des
##                       Befunds: Kriegsmaschinen u. ae.)
##   `absolutes_glueck`  Angreifer-Held, `absoluter_schutz` Verteidiger-Held
##   `elfenglueck`       Angreifer-Held: Faktor LUCK_GOOD_MULT_ELVEN statt LUCK_GOOD_MULT
##   `wurfmodus`         der Wurfmodus des Kampfes: 1 = immer, 2 = nie, sonst wuerfeln
##   `wuerfe`            vorgegebene Wuerfe 0..100 statt `rng` (Emulationstest); nur der erste zaehlt
##   `gluecksstreich`    wirkt hier **nicht** und wird ignoriert: GlueckWurf ruft FaehigkeitWurf ohne Einheit
##                       (push 0 / push 0) -- der zweite Wurf gilt nur fuer Faehigkeitswuerfe mit Einheit
##                       (`faehigkeit_wurf_hits_wurf`). Bis R-998 wuerfelte der Port hier ein zweites Mal.
## Die **Reihenfolge** ist die des Codes: absolutes Glueck trifft ohne Wurf, wenn der Gegner keinen absoluten Schutz
## hat. Sonst wird gewuerfelt. Der absolute Schutz wirkt **nach** dem Wurf und nur ohne absolutes Glueck beim
## Angreifer: ein Gluecksstreffer wird normal (1,0), **jeder andere Schlag** -- neutral oder Pech, auch mit
## Elfenglueck -- wird Pech (Schwelle 0xf493c4 = 1,0: f > 1 -> 1,0, sonst BadLuck 0xad0). Haben beide ihr Absolut,
## wird gewoehnlich gewuerfelt, ohne Schutzwirkung.
## Reichweite: Kennzeichen, Absolut und Schutz gelten im Original nur auf dem Weg ueber GlueckWuerfeln_Absolut
## (Einstieg vtordisp-Thunk 0x00b70be6); GlueckWurf wird ausserdem ueber vier vtordisp-Thunks direkt erreicht
## (0x00b638f5, 0x00c8335f, 0x00db0e51, 0x00dc93f6), dort ohne sie. Welche Schlaege das sind, ist [unbekannt]; der
## Port wendet sie auf jeden Glueckswurf an.
## [Exe: Regeln::GlueckWuerfeln_Absolut 0x00b6c9b0 -> Regeln::GlueckWurf 0x00b5f460 ->
## Regeln::FaehigkeitWurf 0x00bb9ed0; bestaetigt: Emulation (r2_glueck, 5867 Faelle, R-998)] (R2, K-340)
static func roll_luck_ex(luck: int, rng: RandomNumberGenerator, opts: Dictionary = {}) -> Dictionary:
	if not bool(opts.get("wuerfelt", true)):
		return {"ergebnis": 0, "faktor": 1.0, "grund": "kein Gluecksswurf"}
	var modus := int(opts.get("wurfmodus", 0))
	var absolut := bool(opts.get("absolutes_glueck", false))
	var gegen_schutz := bool(opts.get("absoluter_schutz", false))
	var gut: float = LUCK_GOOD_MULT_ELVEN if bool(opts.get("elfenglueck", false)) else LUCK_GOOD_MULT
	if absolut and not gegen_schutz:
		return {"ergebnis": 1, "faktor": gut, "grund": "Absolutes Glueck"}
	var l := clampi(luck, -LUCK_CLAMP, LUCK_CLAMP)
	var treffer := false
	if modus == 1:
		treffer = l != 0
	elif modus != 2:
		var wuerfe: Array = opts.get("wuerfe", [])
		treffer = luck_roll_hits_wurf(l, int(wuerfe[0])) if not wuerfe.is_empty() else luck_roll_hits(l, rng)
	if gegen_schutz and not absolut:
		if treffer and l > 0:
			return {"ergebnis": 0, "faktor": 1.0, "grund": "Gluecksstreffer auf normal zurueckgesetzt"}
		return {"ergebnis": -1, "faktor": LUCK_BAD_MULT, "grund": "Absoluter Schutz: Pech"}
	if not treffer:
		return {"ergebnis": 0, "faktor": 1.0, "grund": ""}
	if l > 0:
		return {"ergebnis": 1, "faktor": gut, "grund": "Glueck"}
	return {"ergebnis": -1, "faktor": LUCK_BAD_MULT, "grund": "Pech"}


## Schaden mit einem Gluecksfaktor aus `roll_luck_ex`. Abgeschnitten wie jeder Schaden.
static func apply_luck_factor(damage: int, faktor: float) -> int:
	return trunc_dmg(float(damage) * faktor)


## Rolls luck for one attack/shot/retaliation. Returns +1 (double), −1 (half) or 0.
static func roll_luck(luck: int, rng: RandomNumberGenerator) -> int:
	if luck == 0:
		return 0
	if rng.randf() < luck_chance(luck):
		return 1 if luck > 0 else -1
	return 0


## Rolls morale. Returns +1 (good: ATB := 0.5 after action), −1 (bad: action lost) or 0.
static func roll_morale(morale: int, rng: RandomNumberGenerator) -> int:
	if morale == 0:
		return 0
	if morale_roll_hits(morale, rng):
		return 1 if morale > 0 else -1
	return 0


# ---------------------------------------------------------------------------
# Ranged modifiers (10_kampf §6)
# ---------------------------------------------------------------------------

## Half arena length threshold: standard > 6 fields, siege > 7 fields. Measured as the straight-line (Euclidean)
## distance between the nearest occupied cells of shooter and target -- K-710, 24.09.2026 at the original (console
## shots with `displace`): 6/0 full, 6/1 (6.08) half, 5/3 (5.83) and 4/4 (5.66) full, 5/0 full; 2x2 target: its
## nearest cell counts [Messung am Original]. Siege > 7 follows the same measure [Annahme].
static func range_threshold(arena_length: int = ARENA_LENGTH_STANDARD) -> int:
	return arena_length / 2


## Multiplicative ranged factor. opts keys (all optional, default false/0):
##   distance_q (int: squared Euclidean distance of the nearest cells -- what the penalty looks at),
##   distance (int: straight-line distance, used as distance_q = distance² when distance_q is missing),
##   arena_length (int), no_range_penalty (bool: Magi/Crossbowman …),
##   range_penalty (bool: Assassin/Scout/Cyclops – always ×0.5 when shooting),
##   behind_wall (bool), obstacle (bool – no effect in H5),
##   is_melee (bool: shooter attacks in melee), no_melee_penalty (bool).
static func ranged_multiplier(opts: Dictionary) -> float:
	var m := 1.0
	if opts.get("is_melee", false):
		if not opts.get("no_melee_penalty", false) and not opts.get("range_penalty", false):
			m *= RANGED_MELEE_PENALTY
		return m
	var arena: int = int(opts.get("arena_length", ARENA_LENGTH_STANDARD))
	var dist: int = int(opts.get("distance", 0))
	var dist_q: int = int(opts.get("distance_q", dist * dist))
	var schwelle: int = range_threshold(arena)
	if opts.get("range_penalty", false):
		m *= RANGED_DISTANCE_PENALTY
	elif dist_q > schwelle * schwelle and not opts.get("no_range_penalty", false):
		m *= RANGED_DISTANCE_PENALTY
	if opts.get("behind_wall", false):
		m *= RANGED_WALL_PENALTY
	if opts.get("obstacle", false):
		m *= RANGED_OBSTACLE_PENALTY
	return m
