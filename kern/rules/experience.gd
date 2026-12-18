## Rules_Experience – hero XP table and level lookup (HoMM5 TotE 3.1), pure logic.
##
## Source: [offiziell: HOMM5_Hero_Level_and_Experience.txt] -- 50_offene_fragen_geklaert §11 (R-785): Zuwächse L2..L12
## 1000,1000,1200,1400,1600,1800,2000,2200,2500,2800,3100; ab L13 inc(L) = inc(L-1)·f(L), f = 1,2 bis L25, dann
## 1,2 + 0,1·(L-25); als Gleitkomma aufsummiert, je Stufe gerundet. Bis R-785 stand die Fan-Handbuch-Tabelle (S. 298), die
## ab L15 je Stufe abrundet (L15 34140 statt 34141 … L40 1215939194 statt 1216586989).
class_name Rules_Experience
extends RefCounted

const MAX_LEVEL: int = 40

## XP_TABLE[level] = total XP required to reach that level (index 0 unused).
const XP_TABLE: Array[int] = [
	0,            # (unused)
	0,            # 1
	1000,         # 2
	2000,         # 3
	3200,         # 4
	4600,         # 5
	6200,         # 6
	8000,         # 7
	10000,        # 8
	12200,        # 9
	14700,        # 10
	17500,        # 11
	20600,        # 12
	24320,        # 13
	28784,        # 14
	34141,        # 15
	40569,        # 16
	48283,        # 17
	57539,        # 18
	68647,        # 19
	81977,        # 20
	97972,        # 21
	117166,       # 22
	140200,       # 23
	167839,       # 24
	201007,       # 25
	244126,       # 26
	304491,       # 27
	395040,       # 28
	539917,       # 29
	786208,       # 30
	1229533,      # 31
	2071850,      # 32
	3756484,      # 33
	7294215,      # 34
	15077224,     # 35
	32978144,     # 36
	75940353,     # 37
	183345874,    # 38
	462600229,    # 39
	1216586989,   # 40
]

## Combat XP bonuses.  [Fan-Handbuch S. 297] (00_kompendium §2.14)
const XP_DEFEATED_HERO: int = 500
const XP_CAPTURED_TOWN: int = 500
const ENLIGHTENMENT_XP_BONUS: Array[float] = [0.0, 0.05, 0.10, 0.15]


## Total XP needed for `level` (clamped to 1..40).
static func xp_for_level(level: int) -> int:
	return XP_TABLE[clampi(level, 1, MAX_LEVEL)]


## Level reached with `xp` total experience (1..40).
static func level_for_xp(xp: int) -> int:
	var lvl := 1
	for l in range(2, MAX_LEVEL + 1):
		if xp >= XP_TABLE[l]:
			lvl = l
		else:
			break
	return lvl


## XP still missing to the next level (0 at max level).
static func xp_to_next_level(xp: int) -> int:
	var lvl := level_for_xp(xp)
	if lvl >= MAX_LEVEL:
		return 0
	return XP_TABLE[lvl + 1] - xp


## R5 (K-340): Erfahrung fuer getoetete Einheiten = **Anzahl x Erfahrungswert** der Kreatur.
## Ist das Kennzeichen gesetzt, gibt es **0** -- `[Annahme]` des Befunds: beschworene oder
## auferweckte Einheiten. Die Rechnung stand bisher im Darsteller (`scripts/combat.gd`),
## also nicht kopflos pruefbar; jetzt hier.
## [Exe: NWorld::SFLB0_GetUnitExperienceValue 0x00c538c0; bestaetigt: Konsole, drei Kaempfe am 21.09.2026
## (5 Bauern +20, 20 Bauern +80, 6 Wichtel +78; 40_regelfunde.md R5, T-290)]
##
## **Auferweckte** kann der Port nicht unterscheiden:** Auferstehung geschieht **innerhalb**
## eines Stapels, die Einheiten sind keine eigenen Traeger. Ausgeschlossen wird deshalb, was
## der Port kennt: Phantome und Herbeigerufene. Das ist die benannte Luecke des Befunds.
static func kill_xp(anzahl: int, exp_wert: int, beschworen: bool = false) -> int:
	if beschworen or anzahl <= 0 or exp_wert <= 0: return 0
	return anzahl * exp_wert


## Combat XP with modifiers: week ("folly" ×0.5, "honor" ×2), Enlightenment mastery 0..3, artifact bonus in percent.
## R-995: ganzzahlig wie das Original -- XP + (Prozent · XP) / 100 mit ganzzahliger Division, Prozent = 5 · Erleuchtung
## + Zuschläge (Artefakte 10/20, Set Gelehrte 15, Spezialisierung `xp_pct`)
## [Exe: NWorld::CHero::vslot103_o28 0x00c25d40; bestätigt: Emulation (r165_erfahrungsmodifikator, 5472 Fälle, R-998); bestätigt:
## Original 15.10.2026, Erleuchtung Experte, 25 Bauern Σ 100 -> 115 (die Gleitkommarechnung floor(100 · 1,15) gab 114),
## dazu 20 -> 23, 28 -> 32, 40 -> 46, 140 -> 161]. Kampferprobt (+2 %·L) fragt vslot103_o28 nicht ab (beobachtet in
## r165_erfahrungsmodifikator); wo das Original es einrechnet, ist nicht gelesen [Annahme: im selben Prozentwert]. Die Woche
## danach auf das Ergebnis [Annahme: Reihenfolge ungemessen]. Randunterschiede ohne Spielbelang: Der Port klemmt die
## Erleuchtung auf 0..3 (das Original rechnet Stufe 4 linear weiter) und rechnet 64-bittig (das Original läuft bei
## Prozent · XP > 2^31 − 1 über, bei 60 % für XP > 35 791 394).
static func combat_xp(base_xp: int, enlightenment: int = 0, artifact_bonus_pct: float = 0.0, week: String = "none") -> int:
	var prozent := 5 * clampi(enlightenment, 0, 3) + int(round(artifact_bonus_pct))
	var xp := base_xp + (prozent * base_xp) / 100
	match week:
		"folly":
			xp = int(floor(float(xp) * 0.5))
		"honor":
			xp *= 2
	return xp


## R-420: Faktor der Kampferfahrung gegen **neutrale** Stapel nach der Schwierigkeit der Partie.
## Außerhalb der Kampagne 2/1/1/1 (leicht..heldenhaft) = Rules_Economy.NEUTRAL_EXP_COEF
## [Daten: DefaultStats.xdb NeutralsNotInCampaign/ExpCoefs; bestaetigt: Original, Hotseat Erbschaft leicht,
## 21.09.2026 -- neun Siege, jeder Summe Exp x 2, z. B. 22 Gremlins (Exp 6) 264, 16 Magnetgolems 1088;
## 09_spielagent/81_hotseat_nacht.md]; in der Kampagne 2/1/0,77/0,67 [Daten: NeutralsInCampaign/ExpCoefs,
## unbestaetigt -- der Port hat noch keine Kampagne, R-090].
## Kämpfe gegen Helden bekommen den Faktor nicht [Annahme: ungemessen]; der Fluchtfaktor
## (Rules_Neutrals.FLEE_XP_MULT) wird mit ihm multipliziert, nicht ersetzt.
const NEUTRAL_EXP_COEF_KAMPAGNE: Dictionary = {"easy": 2.0, "normal": 1.0, "hard": 0.77, "heroic": 0.67}


static func neutral_xp_faktor(schwierigkeit: String, kampagne: bool = false) -> float:
	var tabelle: Dictionary = NEUTRAL_EXP_COEF_KAMPAGNE if kampagne else Rules_Economy.NEUTRAL_EXP_COEF
	return float(tabelle.get(schwierigkeit, 1.0))


## Erfahrung eines Kampfes gegen Neutrale vor den Heldenmodifikatoren (Erleuchtung, Woche, Artefakte -- die
## rechnet GameData.add_hero_xp danach über combat_xp): Summe Exp x Fluchtfaktor x Schwierigkeitsfaktor, abgerundet.
static func neutral_kampf_xp(summe_exp: float, xp_mult: float, schwierigkeit: String, kampagne: bool = false) -> int:
	return int(floor(summe_exp * xp_mult * neutral_xp_faktor(schwierigkeit, kampagne)))
