## Rules_KI_Wert – die Währung der KI: was ist eine Armee, ein Held, ein Objekt wert?
##
## Kampf-KI (`ki_kampf.gd`) und die spätere Karten-KI brauchen dieselbe Antwort auf
## „was ist das wert". Nur mit einer gemeinsamen Skala kann die KI abwägen, ob sie
## lieber eine Mine nimmt, eine Stadt hält oder einen Gegner schlägt.
##
## **Herkunft der Zahlen:** der Parametersatz der Original-KI von Heroes V,
## `03_assets/json/RPGStats.json` → `DefaultStats.xdb/AI/Adventure`, beschrieben in
## `docs/mechanik/40_wirtschaft_stadt_ki.md` §7.2. Die Konstanten sind **[Daten]**.
## Wie sie zusammengerechnet werden, steht nirgends – jede Formel hier ist
## **[Annahme]** und als solche gekennzeichnet. Die Skala ist dieselbe wie bei
## `Rules_Neutrals`: Grundeinheit ist die `Power` einer Kreatur aus `creatures.json`
## (Bauer 41, Erzengel 6153).
##
## Was hier bewusst *nicht* steht: die Koeffizienten `CreatureOverHealthCoef`,
## `CreatureOverDamageCoef` usw. Mit denen leitet die Original-KI die `Power` einer
## Kreatur aus ihren Werten her – wir haben die `Power` bereits in den Daten und
## brauchen die Herleitung nicht.
class_name Rules_KI_Wert
extends RefCounted

const F := preload("res://rules/f32.gd")   ## float32 wie im Original (Bewegungsterm des Heldenwerts, R-998)

# --------------------------------------------------------------- Konstanten
# Alle [Daten: RPGStats.json DefaultStats.xdb/AI/Adventure], sofern nicht anders vermerkt.

const WERT_HELD := 250                    ## ValueOfHero
const WERT_HELD_STUFE_POW2 := 1000        ## ValueOfHeroLevelPow2
const WERT_FERTIGKEIT_JE_STUFE := 1000    ## ValueOfSkillPerMastery
const WERT_PERK := 1000                   ## ValueOfPerkFeat
const WERT_ATTRIBUT := 300                ## ValueOfAttributeAttack/Defence/SpellPower/Knowledge (alle vier 300)
const WERT_MANAPUNKT := 50                ## ValueOfManaPoint
const WERT_ZAUBER_JE_STUFE := 500         ## ValueOfSpellPerLevel
const WERT_100_BEWEGUNG := 10             ## ValueOfHundredMovePoints -- liest der Heldenwert des Originals nicht (FUN_00cb3850, R-998)
const WERT_KRIEGSMASCHINE := 250          ## ValueOfWarMachine -- je Kriegsmaschine im S des Heldenwerts (R147)
const KOEF_BEWEGUNGSSUMME := 1            ## MovePointsMaxAllTypesSumCoef (float 1,0) -- Koeffizient des Bewegungsterms im S des Heldenwerts
const BONUS_TEILER := 100000.0            ## Bonus = (S + 100 000) / 100 000, S enthält trunc(Σ Bewegung der Arten 0–2 × Koef) [Exe: FUN_00cb3850; bestätigt: Emulation (r107_heldenwert, 1392 Fälle, R-998)]
const ZAUBER_BESCHWOERUNG := "Summon_Creatures"   ## Zauber 0xea des Originals: pauschal WERT_ZAUBER_BESCHWOERUNG (R107)

const WERT_ARTEFAKT := {"minor": 3000, "major": 9000, "relic": 12000}   ## ValueOfMinor/Major/RelicArtifact
const WERT_GRENZWAECHTERSCHLUESSEL := 1500                              ## ValueOfBorderGuardKey
const WERT_GRAL_MIN := 100                                             ## ValueOfGrailMin
const WERT_GRAL_ZIEL := 10000                                          ## ValueOfGrailByObjective
const WERT_GRAL_SOFORTSIEG := 100000                                   ## ValueOfGrailForInstantVictory
const WERT_TALISMAN_BASIS := 10000                                     ## ValueOfTalismanBase -- im Heldenwert × Steckplatz 0x300 (`talisman_term`)
const WERT_TALISMAN_JE_STUFE := 5000                                   ## ValueOfTalismanPerLevel -- im Heldenwert ohne Bedingung addiert (`talisman_term`)

## IncomeMultiplier: Tageseinkommen × 50 = Wert eines einkommenbringenden Objekts.
const EINKOMMEN_MULT := 50

## Die globalen Gewichte aus dem Bewertungsblock des Originals, die hier fehlten (R62, I-240).
## Alle [Daten: RPGStats.json DefaultStats.xdb/AI]; die Deutung steht je Zeile. Der Moral-
## koeffizient CreatureBadMoraleCoef 0,0833 gehört zum Stapelwert und steht in
## Rules_Neutrals.BAD_COEF (A-260).
const WERT_GLUECK_BUFF := 100              ## ValueOfLuckBuff -- Glück wiegt doppelt so viel wie Moral
const WERT_MORAL_BUFF := 50                ## ValueOfMoraleBuff
const WERT_ZAUBER_BESCHWOERUNG := 10000    ## ValueOfSpellSummonCreatures
const KOEF_MAE := {"DefenceCrush": 1.0, "SpellReduce": 1.0, "Movement": 1.0}   ## CreatureMAECoef_*
## SearchOldTargetMultiplier. Das Vortagsziel (Rules_KI.altes_ziel_wert) liest es nicht, dort sind 3/2 einkompiliert [Exe:
## FUN_00d90ae0; bestätigt: Emulation (r103_zielwahl_rang, R-993)]; das strategische Ziel (R104, unten) nimmt den Faktor
## aus Block +0x204 -- dass das dieses Feld ist, ist nicht emuliert [Annahme: Name].
const SUCHE_ALTES_ZIEL := 1.5
const SUCHE_GELAENDEKOSTEN := 100          ## SearchAverageTerrainCost
const SUCHE_ANZIEHUNG := 1000000           ## SearchPositiveAttractorValue = SearchNegativeAttractorValue
## SearchBestPositionRandomFactor -- Zielwert × (75 + Zufall 1…25) / 100 in float32 zur Null (Rules_KI.zufallsfaktor,
## mit_zufall) [Exe: FUN_00d931c0, Block +0x208 als int; Formel bestätigt: Emulation (r104_zielschaetzung, R-993); Name
## des Feldes nicht emuliert].
const SUCHE_ZUFALL := 25
## Die Suche in Wellen (R102, I-635): Grenze des ersten Durchlaufs und die Zahl der Durchläufe sind Sofortwerte
## der Zielwahl [Exe: R102, FUN_00c32400 (0x5dc, +0xe0); bestätigt: Emulation (r102_zielwahl_wellen, R-993)]; die Rollengrenzen stehen in allen vier
## Schwierigkeitsblöcken gleich [Daten: DefaultStats.xdb/AI, RolesSearchNear/FarMaxCost], deshalb hier und nicht
## in Rules_KI_Stufen.
const SUCHE_GRENZE := 1500                 ## erster Durchlauf ohne Rolle (Freelancer), danach verdoppelt
const SUCHE_DURCHLAEUFE := 6               ## höchstens sechs Durchläufe: 1500 … 48 000
const ROLLEN_SUCHE_NAH := 700              ## RolesSearchNearMaxCost -- Commander, Collector, Supplier suchen erst nah
const ROLLEN_SUCHE_FERN := 32000           ## RolesSearchFarMaxCost -- ihr zweiter Durchlauf; einziger, wenn Städte bedroht sind
const SUCHE_ALTES_ZIEL_ZUSCHLAG := 200     ## Grenze mindestens Zielkosten + 200 + Bewegungspunkte, wenn das Vortagsziel steht, nur im ersten Durchlauf [Exe: R102; bestätigt: Emulation (r102_zielwahl_wellen, R-993)]
## Das strategische Ziel aus R104 setzt `CSetHeroAITargetCmd` 0x00b2fb70, nicht der Attraktor des Kartenskripts (I-540) --
## im Port hat es keine Quelle und wird nicht gebaut (R-993); die Zahl bleibt für den Fall, dass eine gefunden wird. Formel:
## B ≥ 0 → trunc_f32(B · m), B < 0 → trunc_f32(B / m), dann + 20 als int64, ohne Zufall, setzt das Zwang-Byte; m aus Block
## +0x204 (SUCHE_ALTES_ZIEL [Annahme: Name]) [Exe: FUN_00d931c0; bestätigt: Emulation (r104_zielschaetzung, 184 Fälle,
## R-993)].
const ATTRAKTOR_ZUSCHLAG := 20
const BEDROHUNG_SCHUTZ_TAGE := 1           ## ThreatsTownProtectDistanceInDays -- Faktor der Bedrohung je Ziel (R106), in allen Blöcken 1
const BONUS_WEG_MAX_KOSTEN := 400          ## CollectPathBonusesMaxCost -- Mitnahme von Boni am Weg
const BONUS_WEG_KAPPE := 100               ## CollectPathBonusesClipValue
const ROLLEN_FREISUCHE := {"sammler": 5, "versorger": 10}   ## RolesCollector/SupplierFreeScanMaxMoves
## Heldenrollen (RolesSpread*Multiplier). Nur der Faktor des Kommandanten ist im Code gefunden --
## in der Abwehrrechnung vor dem Bau (R65, Rules_KI.verteidigung).
const ROLLEN_GEWICHT := {"kommandant": 2.7, "freiberufler": 1.0, "sammler": 0.5, "versorger": 0.25}
## SupplyDayIncomes: im Original nur in der Rohstoffbewertung -- Angebot = Vorrat + 2 × Tageseinkommen, darüber sinkt
## der Wert eines Rohstoffs um Nachfrage/Angebot [Exe: FUN_00d97e40; R141]. Mit dem Versorger hat es nichts zu tun; im Port
## noch nicht verwendet (bis I-765 fälschlich die Abholschwelle der Garnison).
const VERSORGUNG_TAGESEINKOMMEN := 2
## ArmyPowerCoefBonusPerHeroLevel: +10 % je Heldenstufe auf das Gewicht der Rollenvergabe [Daten: DefaultStats.xdb/AI,
## alle Stufen 0,1; Exe: FUN_00cb26e0; R141].
const ARMEE_STUFEN_BONUS := 0.1
## I-540: die Gefahrenkarte der Zielwahl (CheckHeroesDanger 1): Reichweite eines Feindhelden = Tagesbewegung ×
## SearchDangerEnemyMobilityMultiplier + SearchDangerEnemyMobilityBonus [Daten: DefaultStats.xdb/AI, 1 und 300;
## Exe: FUN_00c16400; unbestätigt].
const GEFAHR_MOBILITAET := 1.0
const GEFAHR_BONUS := 300

## ValueOfTown und das Bedrohungsmodell hängen an der Spielstärke und stehen in
## Rules_KI_Stufen (I-050: eine Stelle für alle Zahlen je Stufe).

## Wert einer Ressourceneinheit in Gold. **[Annahme]** – in den KI-Daten steht kein
## Umrechnungskurs, und einen Marktplatz-Kurs gibt das Regelwerk auch nicht her
## (`40_wirtschaft` §2.1: „Tauschraten umso besser, je mehr Marktplätze").
## Der Ansatz orientiert sich an den Minenerträgen [Daten: Kingdom.MINE_TYPES]:
## Goldmine 1000 Gold/Tag, Sägewerk 2 Holz/Tag, seltene Mine 1 Einheit/Tag. Mit
## 250 bzw. 500 Gold steht die Goldmine oben, dann Holz/Erz, dann die seltenen.
## Das ist der **einzige Stellknopf** für die Gewichtung der Ressourcen
## untereinander – wenn die KI später Holz über- oder unterschätzt, wird hier gedreht.
const RES_GOLD := {"gold": 1.0, "wood": 250.0, "ore": 250.0,
	"mercury": 500.0, "crystal": 500.0, "sulfur": 500.0, "gem": 500.0}


# ------------------------------------------------------------------- Armee
## Wert eines Kreaturenstapels. Deckungsgleich mit `Rules_Neutrals.stack_strength`
## (Power × Anzahl, dann Moral/Glück/Initiative) – bewusst dieselbe Formel, damit
## die Beitrittsentscheidung der Neutralen und die Abwägung der KI dieselbe Skala
## benutzen. Die Koeffizienten dort (`GOOD_COEF`, `BAD_COEF`) sind die der KI-Daten
## (`CreatureGoodMoraleCoef` 0,0173, `CreatureBadMoraleCoef` 0,0833 seit A-260).
static func stapel_wert(power: int, count: int, morale: int = 0, luck: int = 0,
		initiative: float = 10.0, initiative_pct: float = 0.0) -> float:
	return Rules_Neutrals.stack_strength(power, count, morale, luck, initiative, initiative_pct)


## I-540: die Stärke eines Helden, wie die Karten-KI sie rechnet [Exe: FUN_00cb27e0 0xcb27e0–0xcb2b4c; bestätigt: Emulation (r154_gefahrenkarte, 547 Fälle, R-993; Rundung der Feigheit an R169 gebunden: im Spielmodus FPCW 0x0C7F 24 Bit zur Null, im CRT-Modus = Doku-Formel); Stufenfaktor
## bestätigt: Kampfannahme bis 66 Bauern gegen 100 bei Stufe < 10, bis 132 bei Stufe 13, R-945]: je
## Stapel Anzahl · max(1, Power) · trunc(1 + Stufe · ArmyPowerCoefBonusPerHeroLevel) -- der Stufenfaktor wird VOR dem
## Multiplizieren abgeschnitten (Stufe 1–9: 1, 10–19: 2); gegen einen Menschen × (1 + CowardiceVersusHuman) (`feigheit`,
## 0xcb2b17). R-993: Die Summe ist eine Ganzzahl (int64); die Feigheit ist ein float32-Datenwert (0,1f), 1 + Feigheit und
## das Produkt rechnet das Original auf der x87 mit 24 Bit zur Null und schneidet ab -- 700 gegen einen Menschen ist 769,
## nicht 770 [Exe: FUN_00cb27e0 0xcb2b17–0xcb2b2b, FUN_00cbb830; bestätigt: Emulation (r154_gefahrenkarte, 547 Fälle,
## R-993); die Rundung zur Null hängt an R169 (rules/f32.gd), im CRT-Modus gälte trunc(Summe · (1 + 0,1f)) = 770].
## Ohne Feigheit (0) kein Faktor: das Original multipliziert nur gegen einen Menschen. Angriff, Verteidigung,
## Fertigkeiten, Artefakte und Kriegsmaschinen gehen nicht ein.
## I-959 (R154-2), Belagerung: `modus` 2 zählt Schützen (Shots > 0, Kreatursatz +0x4c) × SiegeShootersCoef, `modus` 1
## Flieger (Flying, Byte +0x60) × SiegeFlyerCoef; der Stapel geht dann als trunc(acc + Anzahl · Stufenfaktor · Power ·
## Koeffizient) in double ein; Modus 0 und 3 ohne Faktor. Der Zusatzterm `zusatz` = {key, count} (ein Kreaturpaar, das der
## Armeeholer des Helden mitgibt) zählt nur bei Kreatur ≠ 0 (key nicht leer und nicht "None") und Anzahl > 0:
## trunc(f32(f32(Anzahl · Stufenfaktor · trunc(max(1, Power) · 100)) / 100)), eine unbekannte Kreatur mit 1 statt
## Power · 100 -- vor der Feigheit [Exe: FUN_00cb27e0 0xcb2862–0xcb2895 (Koeffizienten AI +0x2e0/+0x2f4), 0xcb29e6–0xcb2ac9;
## bestätigt: Emulation (r154_gefahrenkarte Gruppen belagerung 64 und zusatz 96 Fälle, R-993; im Regelkern seit I-959)].
## Welche Paare das Spiel als Zusatz übergibt, ist unbekannt (R154); die Gefahrenkarte des Ports übergibt keines.
static func staerke(army: Array, creatures: Dictionary, stufe: int = 1, feigheit: float = 0.0, modus: int = 0,
		zusatz: Dictionary = {}) -> float:
	var summe := 0
	var tf := int(stufenfaktor(stufe))
	for s in army:
		var st := Rules_Armeestapel.von(s)
		var c: Dictionary = creatures.get(st.key, {})
		var prod := int(st.count) * tf * maxi(1, int(c.get("Power", 0)))
		var m := belagerungs_koef(c, modus)
		summe = summe + prod if m == 1.0 else int(float(summe) + float(prod) * m)
	var zk := str(zusatz.get("key", ""))
	if zk != "" and zk != "None" and int(zusatz.get("count", 0)) > 0:
		var p100 := int(maxf(1.0, float(int(creatures.get(zk, {}).get("Power", 0)))) * 100.0) if creatures.has(zk) else 1
		summe += F.trunc_i(F.div(F.r(float(int(zusatz.get("count", 0)) * tf * p100)), 100.0))
	if feigheit != 0.0:
		summe = F.trunc_i(F.mul(float(summe), F.add(1.0, F.naechst(feigheit))))
	return float(summe)


## SiegeShootersCoef und SiegeFlyerCoef: der Faktor der Belagerung in `staerke` [Daten: DefaultStats.xdb AI/Adventure 2 und
## 2, Konstantenblock +0x2e0/+0x2f4 (Feldreihenfolge × 4 + 0x14, I-959); Exe: FUN_00cb27e0].
const BELAGERUNG_SCHUETZEN := 2.0
const BELAGERUNG_FLIEGER := 2.0


## Faktor eines Kreatursatzes in `staerke` je Modus: Modus 2 Schützen, Modus 1 Flieger, sonst 1 [Exe: FUN_00cb27e0
## 0xcb2862–0xcb2895; bestätigt: Emulation (r154_gefahrenkarte, R-993)].
static func belagerungs_koef(kreatur: Dictionary, modus: int) -> float:
	if modus == 2 and int(kreatur.get("Shots", 0)) > 0:
		return BELAGERUNG_SCHUETZEN
	if modus == 1 and bool(kreatur.get("Flying", false)):
		return BELAGERUNG_FLIEGER
	return 1.0


## Der Stufenfaktor der Stärke allein: trunc(1 + Stufe · 0,1) -- Stufe 1–9: 1, 10–19: 2 [Exe: FUN_00cb27e0; bestätigt:
## Kampfannahme bis 132 Bauern gegen 100 bei Stufe 13, R-945]. I-845: die Kampfannahme (R105) multipliziert damit den
## Armeewert des Helden; Neutrale haben keinen Helden, ihr Faktor ist 1.
static func stufenfaktor(stufe: int) -> float:
	return floorf(1.0 + float(stufe) * ARMEE_STUFEN_BONUS)


## Wert einer ganzen Armee. army = [{key, count}], creatures = `GameData.creatures`.
static func armee_wert(army: Array, creatures: Dictionary, morale: int = 0, luck: int = 0,
		initiative_pct: float = 0.0) -> float:
	return Rules_Neutrals.army_strength(army, creatures, morale, luck, initiative_pct)


## I-963: Armeewert der Garnison einer Stadt -- das Maß der KI-Liga (`tests/ki_liga.gd`, Spalte garnison). Hält ein
## Held die Garnison (die Karte setzt Garnisonshelden, der Zusatz `stadt_halten` aus I-979 den Stadthalter), ist **seine
## Armee** die Garnison (S-080, `Rules_Town.garnison_reihe`) und `Rules_Town.garnison` leer -- wer nur `garnison` zählt,
## sieht in einer Stadt mit Stadthalter keine Truppen und rechnet die Stadthalter-Fassung schlechter, als sie steht.
## Ohne Stadt (null) 0.
static func garnison_wert(t, creatures: Dictionary) -> float:
	if t == null: return 0.0
	return armee_wert(t.garnison_reihe(), creatures)


## Wert je Trefferpunkt einer Kreatur: `Power / Health`. Damit wird angerichteter
## Schaden zu Wert – 540 TP Schaden an Erzengeln (Power 6153, TP 250) sind
## 540 × 24,6 = 13 290, also gut zwei tote Erzengel. **[Annahme]**, aber die
## einzige Umrechnung, die Schaden und Armeewert widerspruchsfrei verbindet.
static func wert_je_tp(power: int, health: int) -> float:
	if health <= 0: return 0.0
	return float(power) / float(health)


## Verhältnis zweier Armeewerte; 0 auf der Gegenseite ⇒ sehr große Zahl statt Division durch null.
static func relative_staerke(eigen: float, feind: float) -> float:
	if feind <= 0.0: return 1e9 if eigen > 0.0 else 1.0
	return eigen / feind


## R-993: Welche Attraktorstufe des Kartenskripts für den bewertenden Helden an einem Objekt gilt -- der erste passende
## Eintrag des Helden (SetAIHeroAttractor); nur wenn er fehlt oder 0 ist, der des Spielers (SetAIPlayerAttractor). Ein
## späterer Heldeneintrag zählt nicht, andere Helden desselben Spielers auch nicht. `held_stufen`: die Stufen der
## passenden Einträge des bewertenden Helden in ihrer Reihenfolge [Exe: CEventValuePool::vslot0 0x00c17f60, Befehle
## 0xc18189–0xc181a3; bestätigt: Emulation (r154_gefahrenkarte, 1008 erreichbare Fälle, R-993)]. Bis dahin nahm der Port
## die höchste positive Stufe über den Spieler und alle seine Helden (scripts/kartenskript_welt.gd `attraktor`).
static func attraktor_stufe(held_stufen: Array, spieler_stufe: int) -> int:
	if not held_stufen.is_empty() and int(held_stufen[0]) != 0:
		return int(held_stufen[0])
	return spieler_stufe


# ------------------------------------------------------------------- Held
## I-725, R-998: Der Heldenwert der Karten-KI [Exe: FUN_00cb3850, Befehle 0xcb3b57–0xcb3bdc; R107 berichtigt; Verknüpfung
## 250 + Bonus·(Armee+1), Commander ×2 und die Terme von S bestätigt: Emulation (r107_heldenwert, 1392 Fälle;
## r147_feindhelden, 420 Fälle; R-998) -- Attribute, Fertigkeiten, Artefakte und Armeewert liefern im Original
## Hilfsfunktionen, die die Emulation als Stummel mit derselben Formel führte (nicht bestätigt)]:
##   Heldenwert = trunc(ValueOfHero + Bonus · (Armeewert + 1)),  Bonus = (S + 100 000) / 100 000,
## beim Commander (Rolle 1 des Originals, R102) doppelt; in double gerechnet und Richtung null auf int64 abgeschnitten
## (0x94a130). S ist die Summe ohne den Grundwert, in der Reihenfolge des Originals (`held_s_aus`):
##   Attribute (FUN_00cb37a0: 300 je Punkt [Daten; Exe: FUN_00cb37a0 Σ int32(Slot+0x10..+0x1c · ValueOfAttribute* +0x290..+0x29c), Summe int64; bestätigt: Emulation (r141_heldenrollen, 4096 Fälle im Spielbereich, R-993; je Summand 32-Bit-Überlauf ab 7 158 279 Punkten)]) + Fertigkeiten (FUN_00cb4e40: 1000 je
##   Meisterschaftsstufe und Perk [Daten; Verknüpfung Annahme]) + Artefakte (FUN_00cb4d10; im Port `artefakt_wert`
##   [Annahme]) + trunc(1000 · Lb²) mit der gebrochenen Stufe Lb (`stufe_bruch`) + 50 · Mana, nur wenn der Held Zauber
##   kennt + 500 · Stufe je Zauber, der Kreaturentransfer (Zauber 0xea) pauschal ValueOfSpellSummonCreatures +
##   Talisman (`talisman_term`, ohne Bedingung) + 250 je Kriegsmaschine + Bewegung (`bewegung_term`).
## Der Armeewert ist `FUN_00cb30e0` = Σ Anzahl · 100 · max(1, Power) mal Zuschlägen aus `FUN_00cb2c80`, die nicht
## gelesen sind -- hier `armee_punkte`. Die Armee trägt fast den ganzen Wert, S skaliert sie nur: Ein frischer Held
## bringt rund das 1,1-Fache seiner Armee (Stufe 1, Talisman-Grundterm, ein paar Attribute), einer auf Stufe 20 rund
## das Fünffache. Bis I-725 rechnete der Port
## (Grundwert + S) · Bewegungsbonus („Summe × Bonus“, R107) und zählte die Armee daneben (I-805); bis R-998 fehlten in S
## Talisman und Kriegsmaschinen, Mana zählte auch ohne Zauber, die Bewegung nur 10 je 100 Punkte, und die Stufe war ganz.

## E(41) der Stufentabelle des Originals: 2^31 − 1 [Exe: FUN_00c1bfb0; bestätigt: Emulation (r107_heldenwert, R-998)].
## Rules_Experience endet bei Stufe 40; ohne diese Grenze wäre die gebrochene Stufe dort nicht bestimmt.
const STUFE_XP_GRENZE := 2147483647


## Gebrochene Stufe Lb = L + (xp − E(L)) / (E(L+1) − E(L)) als reine Rechnung [Exe: FUN_00cb3850 mit FUN_00c1c0c0/
## FUN_00c1bfb0; bestätigt: Emulation (r107_heldenwert, 1392 Fälle; r147_feindhelden, 420 Fälle; R-998)]. Für xp < 0
## teilt das Original durch E(1) − E(0) = 0 (int64-Indefinite, undefiniert); hier zählt dann die ganze Stufe.
static func stufe_bruch_aus(xp: int, stufe: int, e_von: int, e_bis: int) -> float:
	if e_bis <= e_von:
		return float(stufe)
	return float(xp - e_von) / float(e_bis - e_von) + float(stufe)


## Gebrochene Stufe eines Helden aus seiner Erfahrung, die Schwellen aus Rules_Experience, über Stufe 40 mit E(41) =
## STUFE_XP_GRENZE. Die Stufentabelle des Originals (FUN_00c1bfb0) weicht ab Stufe 15 um wenige Punkte von
## Rules_Experience ab (R-998, Bericht R107) -- das ist Sache der Stufenregel, nicht des Heldenwerts.
## Port-Zusatz: Liegt die Erfahrung unter der Schwelle der eingetragenen Stufe (Held nur mit Stufe angelegt: Kartenhelden,
## Proben), zählt die eingetragene Stufe ganz [Annahme: Port -- im Original folgt die Stufe immer aus der Erfahrung].
static func stufe_bruch(hero) -> float:
	var h := Rules_Held.von(hero)
	var xp := h.xp
	var l := Rules_Experience.level_for_xp(xp)
	if h.level > l:
		return float(h.level)
	var e_bis := STUFE_XP_GRENZE if l >= Rules_Experience.MAX_LEVEL else Rules_Experience.xp_for_level(l + 1)
	return stufe_bruch_aus(xp, l, Rules_Experience.xp_for_level(l), e_bis)


## Stufenterm trunc(ValueOfHeroLevelPow2 · Lb²) [Exe: FUN_00cb3850, Wandler 0x94a130; bestätigt: Emulation
## (r107_heldenwert, 1392 Fälle, R-998)].
static func stufe_term(lb: float) -> int:
	return int(float(WERT_HELD_STUFE_POW2) * lb * lb)


## Talisman-Term Steckplatz 0x300 · ValueOfTalismanBase + ValueOfTalismanPerLevel, ohne Bedingung addiert [Exe: FUN_00cb3850
## Befehle 0xcb3a13–0xcb3a36, Feldnamen aus dem XDB-Serialisierer f_00ce2b70; Formel bestätigt: Emulation (r107_heldenwert,
## r147_feindhelden, R-998)]. Was Steckplatz 0x300 liefert (Talismanzahl, -stufe?), ist offen; der Port gibt 0
## [Annahme: Steckplatz 0x300 ohne Talisman = 0] -- jeder Held trägt damit + ValueOfTalismanPerLevel.
static func talisman_term(steckplatz: int = 0) -> int:
	return steckplatz * WERT_TALISMAN_BASIS + WERT_TALISMAN_JE_STUFE


## Bewegungsterm trunc(float32(Σ Bewegung der Arten 0–2) · MovePointsMaxAllTypesSumCoef) [Exe: FUN_00cb3850 0xcb3b0e:
## int32-Summe, cvtdq2ps, mulss, Wandler 0x94a040; bestätigt: Emulation (r147_feindhelden, 420 Fälle, R-998)] -- bei
## Koeffizient 1 ein Punkt je Bewegungspunkt. float32 nach rules/f32.gd (Rundungsart des Originals); erst über 2^24
## entscheidet sie. Welche Bewegung die Arten 0–2 sind (Höchst- oder Restpunkte), ist offen; der Port gibt seine
## Bewegungspunkte als Summe [Annahme].
static func bewegung_term(summe: int) -> int:
	return F.trunc_i(F.mul(F.r(float(summe)), float(KOEF_BEWEGUNGSSUMME)))


## S des Originals aus seinen Teilen, reine Rechnung in der Reihenfolge von FUN_00cb3850 (Belege am Heldenwert oben).
## `attr`, `fertigkeiten`, `artefakte`: die Werte der Hilfsfunktionen; `lb`: gebrochene Stufe; `zauberstufen`: Stufe je
## bekanntem Zauber, 0 für den Kreaturentransfer (0xea: pauschal, ohne nach der Stufe zu fragen); `talisman`: Steckplatz
## 0x300; `maschinen`: Zahl der Kriegsmaschinen; `bewegung`: Summe der Bewegungsarten 0–2.
static func held_s_aus(attr: int, fertigkeiten: int, artefakte: int, lb: float, mana: int, zauberstufen: Array,
		talisman: int, maschinen: int, bewegung: int) -> int:
	var s := attr + fertigkeiten + artefakte + stufe_term(lb)
	if not zauberstufen.is_empty():
		s += WERT_MANAPUNKT * mana                       # Mana nur mit Zaubern (Steckplatz 0xcc nicht leer)
	for z in zauberstufen:
		s += WERT_ZAUBER_BESCHWOERUNG if int(z) == 0 else WERT_ZAUBER_JE_STUFE * int(z)
	s += talisman_term(talisman)
	s += WERT_KRIEGSMASCHINE * maschinen
	s += bewegung_term(bewegung)
	return s


## S eines Helden aus seinem Datensatz (`held_s_aus`). `bewegungspunkte`: Summe der Bewegungsarten (im Port seine
## Bewegungspunkte; ohne Angabe 0), `talisman`: Steckplatz 0x300 [Annahme: 0, s. `talisman_term`].
static func held_s(hero, bewegungspunkte: int = 0, talisman: int = 0) -> int:
	if hero == null: return 0
	var h := Rules_Held.von(hero)
	var attr := WERT_ATTRIBUT * (h.attack + h.defence + h.spellpower + h.knowledge)
	var fert := WERT_PERK * h.talente_lesen().size()
	for id in h.fertigkeiten_lesen():
		fert += WERT_FERTIGKEIT_JE_STUFE * h.meisterschaft(str(id))
	var art := 0.0
	for id in Rules_Artifacts.equipped(hero):
		art += artefakt_wert(str(id))
	for id in h.rucksack_lesen():
		art += artefakt_wert(str(id))
	var zst: Array = []
	for id in Rules_Magic.known_spells(hero):
		zst.append(0 if str(id) == ZAUBER_BESCHWOERUNG else int(Rules_Magic.spell(str(id)).get("level", 1)))
	return held_s_aus(attr, fert, int(art), stufe_bruch(hero), h.mana, zst, talisman,
		h.kriegsmaschinen_lesen().size(), bewegungspunkte)


## Eigenwert eines Helden ohne seine Armee: ValueOfHero + S (`held_s`). Eine Port-Größe für Ziele, die den Helden selbst
## wiegen [Annahme: Port-Strategie]; der Heldenwert des Originals ist `heldenwert`. Bis R-998 multiplizierte der Port hier
## (Grundwert + S) mit einem Bewegungsbonus und verdoppelte beim Kommandanten -- die Lesart „Summe × Bonus“ aus R107, die
## die Emulation widerlegt (r107_heldenwert, r147_feindhelden).
static func held_wert(hero, bewegungspunkte: int = 0) -> float:
	if hero == null: return 0.0
	return float(WERT_HELD + held_s(hero, bewegungspunkte))


## Der Heldenwert aus S, Armeewert und Rolle, reine Rechnung [Exe: FUN_00cb3850, Befehle 0xcb3b57–0xcb3bdc; R107 berichtigt;
## bestätigt: Emulation (r147_feindhelden, 420 Fälle; r107_heldenwert, 1392 Fälle; R-998)]: trunc(ValueOfHero + Bonus ·
## (Armee + 1)), Bonus = (S + 100 000) / 100 000, beim Kommandanten doppelt (addsd x+x); in double, Richtung null
## abgeschnitten (int64) -- auch bei negativem S und Totalen über 2^31.
static func heldenwert_aus(s: float, armee: float, kommandant: bool = false) -> float:
	var bonus := (s + BONUS_TEILER) / BONUS_TEILER
	if kommandant: bonus += bonus
	return float(int(float(WERT_HELD) + bonus * (armee + 1.0)))


## Der Heldenwert eines Helden (Belege oben): `heldenwert_aus(held_s(hero, bewegungspunkte), armee, kommandant)`.
static func heldenwert(hero, armee: float, bewegungspunkte: int = 0, kommandant: bool = false) -> float:
	if hero == null: return float(WERT_HELD)
	return heldenwert_aus(float(held_s(hero, bewegungspunkte)), armee, kommandant)


## I-980, Port-Zusatz `gebaeude` [Annahme: Port-Strategie, Nutzerentscheid 15.10.2026; Grundsatz I-974]: Was der Besuch
## eines Kartengebäudes, das den Helden dauerhaft stärkt, diesem Helden wert ist -- in Punkten wie jedes Ziel (I-805).
## Der Heldenwert des Originals (R107, `heldenwert`) macht einen Primärwertpunkt fast wertlos: Er skaliert die Armee nur
## um 300 / 100 000 je Punkt, bei einem Heer der Stärke 5 000 rund 15 Gold -- die Port-KI ließ deshalb jedes Gebäude
## außer dem Obelisken liegen (I-984 Abweichung 2). Hier zählt der Kampfnutzen: Ein Punkt Angriff oder Verteidigung ist
## rund 5 % mehr Schaden bzw. weniger Verlust [Annahme nach der Schadensformel, 10_kampf.md §2: 5 % je Punkt
## Unterschied], Zauberkraft und Wissen die Hälfte, eine Stufe so viel wie ein Angriffspunkt (Attribut und Fertigkeit).
## Grundlage ist das Heer des Helden in Punkten, mindestens GEBAEUDE_ARMEE_MIN (ein frischer Held soll die Gebäude am Weg
## nicht übersehen). 0, wenn er es schon besucht hat, es nichts bringt oder die Kosten den Nutzen übersteigen.
const GEBAEUDE_ANTEIL := {"attack": 0.05, "defence": 0.05, "spellpower": 0.025, "knowledge": 0.025}
const GEBAEUDE_STUFE_ANTEIL := 0.05
const GEBAEUDE_ARMEE_MIN := 300000.0      ## Punkte, rund ein Heer der Stärke 3 000 [Annahme]
## Was die Gebäude geben (Rules_Objects.visit, dieselben Zahlen): kanonischer Name -> {Wert: Punkte} oder {"stufe": n}.
const GEBAEUDE_WIRKUNG := {
	"Mercenary_Camp": {"attack": 1}, "Marletto_Tower": {"defence": 1}, "Planetarium": {"spellpower": 1},
	"Crystal_Of_Revelation": {"knowledge": 1}, "Arena": {"attack": 2}, "War_Academy": {"attack": 1},
	"Magic_School": {"spellpower": 1}, "Library_Of_Enlightenment": {"spellpower": 2, "knowledge": 2},
	"Dolmen_Of_Knowledge": {"xp": 1000}, "Tree_of_Knowledge": {"stufe": 1},
}

static func gebaeude_besuch_wert(name_kanon: String, held, armee_pkt: float, besucht: bool, obj: Dictionary = {}) -> float:
	if held == null or besucht or not GEBAEUDE_WIRKUNG.has(name_kanon):
		return 0.0
	var h := Rules_Held.von(held)
	var w: Dictionary = GEBAEUDE_WIRKUNG[name_kanon]
	if name_kanon == "Library_Of_Enlightenment" and h.level < Rules_Objects.LIBRARY_MIN_LEVEL:
		return 0.0
	var anteil := 0.0
	for k in w:
		if GEBAEUDE_ANTEIL.has(k):
			anteil += float(GEBAEUDE_ANTEIL[k]) * float(w[k])
	if w.has("stufe"):
		anteil += GEBAEUDE_STUFE_ANTEIL * float(w.stufe)
	if w.has("xp"):
		var xp := int(h.xp)
		var stufen := Rules_Experience.level_for_xp(xp + int(w.xp)) - Rules_Experience.level_for_xp(xp)
		if stufen <= 0:
			stufen = 0
			anteil += GEBAEUDE_STUFE_ANTEIL * float(w.xp) / float(maxi(1, Rules_Experience.xp_to_next_level(xp)))
		anteil += GEBAEUDE_STUFE_ANTEIL * float(stufen)
	var wert := maxf(armee_pkt, GEBAEUDE_ARMEE_MIN) * anteil
	if name_kanon == "Tree_of_Knowledge":
		# 0 gratis, 1 = 2000 Gold, 2 = 10 Edelsteine, fest je Baum (Rules_Objects); ungewürfelt der Mittelwert
		var gold := punkte("gold", float(Rules_Objects.TREE_GOLD))
		var edel := punkte("gem", float(Rules_Objects.TREE_GEMS))
		match int(obj.get("_variant", -1)):
			0: pass
			1: wert -= gold
			2: wert -= edel
			_: wert -= (gold + edel) / 3.0
	return maxf(0.0, wert)


## I-980, Port-Zusatz `hauptheld` [Annahme: Port-Strategie, Nutzerentscheid 15.10.2026; Grundsatz I-974]: Was `xp`
## Erfahrung dem Helden im Heldenwert des Originals bringen (R107, `heldenwert`): je erreichte Stufe L+1 der Zuwachs von
## ValueOfHeroLevelPow2 · L² (1000 · (2L + 1)) und dazu ein Primärwert (300) und eine Fertigkeitsstufe oder ein Talent
## (1000) [Annahme: was ein Aufstieg bringt], ein Rest unter der nächsten Stufe anteilig [Annahme]; die Summe skaliert wie
## in R107 das Heer (÷ 100 000 · (Heer + 1)), beim Kommandanten doppelt. Anders als `gebaeude_besuch_wert` (Kampfnutzen,
## 5 % je Stufe) wächst der Wert einer Stufe mit der Stufe -- auf Stufe 10 ist sie 25 % des Heeres wert, beim Kommandanten
## 50 %. Grundlage ist das Heer in Punkten (`armee_punkte`), mindestens GEBAEUDE_ARMEE_MIN.
static func erfahrung_wert(held, armee_pkt: float, xp: int, kommandant: bool = true) -> float:
	if held == null or xp <= 0:
		return 0.0
	var x := int(Rules_Held.von(held).xp)
	var stufe := Rules_Experience.level_for_xp(x)
	var rest := xp
	var s := 0.0
	while rest > 0 and stufe < Rules_Experience.MAX_LEVEL:
		var spanne := Rules_Experience.xp_for_level(stufe + 1) - Rules_Experience.xp_for_level(stufe)
		var bis := Rules_Experience.xp_for_level(stufe + 1) - x
		var je_stufe := float(WERT_HELD_STUFE_POW2 * (2 * stufe + 1) + WERT_ATTRIBUT + WERT_FERTIGKEIT_JE_STUFE)
		if rest >= bis:
			s += je_stufe * float(bis) / float(maxi(1, spanne))
			rest -= bis
			x += bis
			stufe += 1
		else:
			s += je_stufe * float(rest) / float(maxi(1, spanne))
			rest = 0
	return s / BONUS_TEILER * (maxf(armee_pkt, GEBAEUDE_ARMEE_MIN) + 1.0) * (2.0 if kommandant else 1.0)


## I-980 (hauptheld): erwartete Erfahrung einer Truhe -- Menge 1…3 gleich wahrscheinlich, je Menge TRUHE_XP_JE_MENGE
## (Rules_Economy.schatz_oeffnen) [Daten: SCHATZ_SPANNE Chest 1–3; Annahme: Mittelwert statt Wurf].
const TRUHE_XP_ERWARTET := 2 * Rules_Economy.TRUHE_XP_JE_MENGE

## I-980 (hauptheld): ein Erfahrungsgebäude für den Kommandanten im Heldenwert (`erfahrung_wert`): Lernstein 1000, Baum
## des Wissens bis zur nächsten Stufe, abzüglich seiner Kosten wie in `gebaeude_besuch_wert`; 0 nach dem Besuch.
static func gebaeude_erfahrung_wert(name_kanon: String, held, armee_pkt: float, besucht: bool, obj: Dictionary = {}) -> float:
	if held == null or besucht:
		return 0.0
	var xp := 0
	match name_kanon:
		"Dolmen_Of_Knowledge": xp = int(GEBAEUDE_WIRKUNG[name_kanon].xp)
		"Tree_of_Knowledge": xp = Rules_Experience.xp_to_next_level(int(Rules_Held.von(held).xp))
		_: return 0.0
	var wert := erfahrung_wert(held, armee_pkt, xp, true)
	if name_kanon == "Tree_of_Knowledge":
		var gold := punkte("gold", float(Rules_Objects.TREE_GOLD))
		var edel := punkte("gem", float(Rules_Objects.TREE_GEMS))
		match int(obj.get("_variant", -1)):
			0: pass
			1: wert -= gold
			2: wert -= edel
			_: wert -= (gold + edel) / 3.0
	return maxf(0.0, wert)


## Wert eines Artefakts nach seiner Klasse (`data/artifacts.json`, Feld `class`).
static func artefakt_wert(id: String) -> float:
	var kl := str(Rules_Artifacts.get_artifact(id).get("class", "minor"))
	return float(WERT_ARTEFAKT.get(kl, WERT_ARTEFAKT["minor"]))


# ---------------------------------------------------------------- Punkte (I-805, R142)
## Die Skala der Bewertungen des Originals: Ein Kreaturstapel ist `100 · max(1, Power)` je Kreatur wert (FUN_00cb2c40,
## FUN_00cb2c80, `mulsd 0xf5e510` = 100,0 [Exe; R142; bestätigt: Emulation (r142_rohstoffwerte, 172 Fälle, R-993)]);
## Heldenwert (R107), Artefakte, Stadt und Rohstoffe stehen auf
## derselben Skala. `armee_wert` (Power × Anzahl, mit Rules_Neutrals geteilt) ist ein Hundertstel davon -- für Verhältnisse
## (R105) gleich, als Wert neben Held, Artefakt oder Rohstoff mit ARMEE_PUNKTE zu nehmen (`armee_punkte`).
const ARMEE_PUNKTE := 100.0

static func armee_punkte(army: Array, creatures: Dictionary) -> float:
	return armee_wert(army, creatures) * ARMEE_PUNKTE


const ROHSTOFFE := ["gold", "wood", "ore", "mercury", "crystal", "sulfur", "gem"]
## WeakMoneyForDeniedBuildings [Daten: DefaultStats.xdb/AI, +0x248 = 0,1; Exe: FUN_00d97610; R142].
const WERT_ABGELEHNT := 0.1
## Ohne Tabelle (kein KI-Zug, Proben): RES_GOLD × GOLD_PUNKTE_RUECKFALL [Annahme: Gold rund 100 Punkte -- zwischen den
## 38 und 273, die die Tabelle auf ZK_64_7 rechnet].
const GOLD_PUNKTE_RUECKFALL := 100.0
## Die Rohstoffwerte des Spielers am Zug (`rohstoff_werte`), von der Partie zu Beginn jedes KI-Zugs gesetzt; leer =
## Rückfall.
static var rohstoff_tabelle: Dictionary = {}

## Wert einer Einheit eines Rohstoffs in Punkten: die Tabelle des Tages, sonst der Rückfall.
static func _rohstoff_wert(res: String) -> float:
	if rohstoff_tabelle.has(res):
		return float(rohstoff_tabelle[res])
	return float(RES_GOLD.get(res, 1.0)) * GOLD_PUNKTE_RUECKFALL


## Geldwert eines Rohstoffbündels in Punkten, wie KI::Geldwert FUN_00cb3ca0 ihn rechnet: Gold zuerst, dann Holz, Erz,
## Quecksilber, Kristall, Schwefel, Edelsteine (ROHSTOFFE); je Schritt acc = int64(f32(f32(Menge · Wert) + acc)) --
## Produkt und Summe auf der x87 mit 24 Bit zur Null, nach jedem Rohstoff auf int64 abgeschnitten (`__dtol3`/`__ltod3`).
## Bis R-993 summierte der Port in double ohne Abschneiden, in der Reihenfolge des Dictionarys, und lieferte Brüche
## [Exe: KI::Geldwert FUN_00cb3ca0 0x00cb3ca0; bestätigt: Emulation (r142_rohstoffwerte, 630 Fälle, R-993); Reihenfolge
## und Abschneiden je Schritt in jedem FPU-Modus beobachtet (CRT-Gegenprobe), 24 Bit zur Null über 2^24 an R169 gebunden
## (rules/f32.gd), am laufenden Spiel unbestätigt (R-997)]. Schlüssel außerhalb der sieben Rohstoffe zählen nicht: Das
## Bündel des Originals hat genau diese sieben Felder.
static func punkte_bundle(d: Dictionary) -> float:
	var acc := 0
	for r in ROHSTOFFE:
		acc = _geld_schritt(_rohstoff_wert(r), float(d.get(r, 0)), acc)
	return float(acc)


## Menge eines Rohstoffs in Punkten: dieselbe Funktion mit einem Bündel aus einem Feld, also trunc(f32(Menge · Wert)) --
## Minen, Schätze und die gain points der Bauwahl gehen über FUN_00cb3ca0 [Exe: FUN_00cb3ca0; bestätigt: Emulation
## (r142_rohstoffwerte, R-993)].
static func punkte(res: String, menge: float) -> float:
	return float(_geld_schritt(_rohstoff_wert(res), menge, 0))


## Ein Schritt des Geldwerts: int64(f32(f32(Menge · Wert) + acc)) [Exe: FUN_00cb3ca0 fmul/fadd, `__dtol3` 0x94a130,
## `__ltod3` 0x94a1e0; bestätigt: Emulation (r142_rohstoffwerte, R-993)]. Die Summe aus dem float32-Produkt und dem
## int64 ist in double exakt; erst ihre Rundung auf 24 Bit entscheidet.
static func _geld_schritt(wert: float, menge: float, acc: int) -> int:
	return F.trunc_i(F.r(F.mul24(wert, menge) + float(acc)))   # I-959: exaktes 24-Bit-Produkt zentral in rules/f32.gd


## Die Rohstoffwerte eines KI-Spielers für heute [Exe: FUN_00d97e40, FUN_00d97420, FUN_00d97610; R142; Angebot/
## Nachfrage-Schritt ((Nachfrage / Angebot) · Wert) und Untergrenze bestätigt: Emulation (r142_rohstoffwerte, 234 Fälle,
## R-993), die letzte Stelle hängt am FPU-Modus (R169, unbestätigt); Kreatur- und Gebäudeteil unbestätigt].
## `staedte`: seine Rules_Town; `vorrat`, `einkommen`: Rohstoff → Menge (Tageseinkommen [Deutung von CPlayer +0x58]).
## - Kreaturen: je Stadt und Behausungseintrag {Kreaturen, Anzahl} (der Vorrat, CAdvMapTown Chunk 7) die stärkste Kreatur
##   des Eintrags, Wert V = 100 · max(1, Power); nur bei Anzahl > 0 je Rohstoff mit Kosten c > 0: Wert = max(Wert, V / c),
##   Nachfrage += c · Anzahl. Einen Wochenzuwachs-Term gibt es nicht: FUN_00d97420 ruft FUN_00d96fd0 genau einmal je
##   Eintrag mit dem Gewicht 1,0 (Literal 0x3ff0000000000000) [Exe: FUN_00d97420 0x00d97420, FUN_00d96fd0 0x00d96fd0,
##   gelesen I-962; Probe am Spielstand save_105 der Messpartie I-400e, Tag 15: Kreaturnachfrage Gold der beiden KI =
##   Σ Vorrat × Kosten (20·35 + 14·45 = 1330 bzw. 14·55 + 9·70 = 1400), der Rest der gespeicherten Nachfrage sind Zehntel
##   von Gebäudekosten]. Bis I-962 zählte der Port den Wochenzuwachs mit w = (Tag % 7 + 1) / 7 dazu [Deutung, widerlegt].
## - Gebäude [Exe: FUN_00d97610, FUN_00d97190, CAdvMapTown::vslot43_o248 0x00acaf50 (Baugrund), vslot22_o248 (verlangte
##   Stadtstufe), vslot30/31_o248 (Σ gebaute / Σ Höchststufen); I-962, 28.10.2026]: P = Σ über die sieben Behausungen:
##   WeeklyGrowth · V der stärksten Kreatur aus Grund- und Aufwertungsbehausung, gebaut oder nicht (FUN_00d981b0 über
##   die Kreaturliste des Eintrags; das Original multipliziert den Zuwachs der stärksten Kreatur, nicht den der Grundstufe).
##   Stadtkosten_r = Σ Kosten aller Gebäudestufen der Stadt. Je ungebauter Stufe den Baugrund wie CanBuild mit dem
##   Scheinvorrat 1 000 000 (Rohstoffe entscheiden nie): Gral ohne Träne 9, Kapitol anderswo 8, über der Kartengrenze 2,
##   verlangte Stadtstufe > gebaute Stufen (vslot 0x78 = Zahl der Gebäude) → 10, Voraussetzung fehlt → 4, die Stadt hat
##   gerade gebaut → 6, sonst 0. Nur 0, 4 und 10 zählen: v = P / Stadtkosten_r, bei 4 und 10 mal
##   (Höchststufen − verlangte Stufe) / Höchststufen × WERT_ABGELEHNT mit Höchststufen = Σ Höchststufe aller Gebäude
##   (vslot 0x7c; towns.json: ein Datensatz je Stufe, Akademie 36, Sylvan 38); Wert_r = max(Wert_r, v) nur für Rohstoffe,
##   die die Stufe selbst kostet [Exe: Schleife 0xd978a2]; je Gebäude nur die nächste Stufe (gebaut + 1), spätere
##   Stufen fragt CanBuild nicht; die Nachfrage wächst je Stadt um die größten Kosten (bei 4
##   und 10 ein Zehntel, gerundet). Grund 6 im Port = `last_build_day` gestern oder heute [Deutung: an save_105 zählt bei
##   beiden KI kein baubares Gebäude voll, obwohl der Scheinvorrat alles bezahlbar macht, an save_106/107/109 (Tag 18, 20,
##   26) stehen die vollen Kosten baubarer Gebäude in der Nachfrage -- die Bewertung sieht also den Baumerker der Stadt,
##   und ob sie gerade gebaut hat, entscheidet]. Probe an save_105 (Tag 15, Messpartie I-400e): Nachfrage und alle
##   sieben Geldwerte beider KI auf vier Stellen gleich dem gespeicherten Block `ki` (test_ki_wert, Python-Nachbau
##   10_dekompilierung/ausgabe/entwuerfe/i962/); save_128: die fünf Rohstoffe ohne Nachfrage gleich (1,0); save_109 Grün:
##   alle sechs Rohstoffe außer Gold gleich, wenn Grund 0 voll zählt (Gold trägt den Kreaturvorrat vor den Käufen).
## - Angebot = Vorrat + SupplyDayIncomes × Einkommen; ist es größer als die Nachfrage, (Nachfrage / Angebot) × Wert.
##   Zuletzt jeder Wert mindestens 1. Das Mittel (W0 + … + W5) / 7 vor der Untergrenze, das das Original an +0x50 ablegt,
##   fehlt im Port (ein Leser ist unbekannt); das Angebot rechnet das Original in int32 (läuft über, im Spiel unerreichbar).
static func rohstoff_werte(staedte: Array, vorrat: Dictionary, einkommen: Dictionary, tag: int,
		creatures: Dictionary) -> Dictionary:
	var wert := {}
	var nachfrage := {}
	for r in ROHSTOFFE:
		wert[r] = 0.0
		nachfrage[r] = 0.0
	for t in staedte:
		if t == null:
			continue
		# I-962: P über alle sieben Behausungen, stärkste Kreatur aus Grund- und Aufwertungsstufe (gebaut oder nicht),
		# mal ihrem WeeklyGrowth [Exe: FUN_00d97610 0xd976f2-0xd9772d mit FUN_00d981b0; save_105 exakt]
		var potential := 0.0
		for tier in range(1, 8):
			var d: Dictionary = Dictionary(t.data.get("dwellings", {})).get(str(tier), {})
			var p_v := 0.0
			var p_key := ""
			for bid in [d.get("base", ""), d.get("upgraded", "")]:
				for key in t.building(str(bid)).get("creatures", []):
					var v := 100.0 * maxf(1.0, float(Dictionary(creatures.get(str(key), {})).get("Power", 1)))
					if v > p_v:
						p_v = v
						p_key = str(key)
			if p_key != "":
				potential += float(Dictionary(creatures.get(p_key, {})).get("WeeklyGrowth", 0)) * p_v
		for tier in range(1, 8):
			var best_v := 0.0
			var best_key := ""
			for key in t.recruitable(tier):
				var v := 100.0 * maxf(1.0, float(Dictionary(creatures.get(str(key), {})).get("Power", 1)))
				if v > best_v:
					best_v = v
					best_key = str(key)
			if best_key == "":
				continue
			var kosten: Dictionary = t.recruit_cost(best_key, 1)
			var jetzt := float(t.available.get(tier, 0))
			# I-962: nur der heutige Vorrat zählt (FUN_00d96fd0 mit Gewicht 1,0; ohne Vorrat nichts) -- kein Wochenzuwachs
			if jetzt <= 0.0:
				continue
			for r in kosten:
				var c := float(kosten[r])
				if c <= 0.0 or not wert.has(str(r)):
					continue
				wert[str(r)] = maxf(float(wert[str(r)]), best_v / c)
				nachfrage[str(r)] = float(nachfrage[str(r)]) + c * jetzt
		var stadtkosten := {}
		var hoechststufen := 0     # vslot 0x7c: Σ Höchststufe aller Gebäude = Zahl der Datensätze (Platzhalter eingeschlossen)
		for b in t.buildings():
			hoechststufen += 1
			if Rules_Town.platzhalter(b):
				continue
			for r in Dictionary(b.get("cost", {})):
				stadtkosten[str(r)] = float(stadtkosten.get(str(r), 0.0)) + float(b.cost[r])
		var stufe: int = t.level()   # vslot 0x78: Σ gebaute Stufen
		# Grund 6 (CanBuild: „heute schon gebaut“): die Tagesvorbereitung sieht den Baumerker des Vortags [Deutung, s. o.]
		var gerade_gebaut: bool = t.last_build_day > 0 and t.last_build_day >= tag - 1
		# CanBuild fragt je Gebäude nur die nächste Stufe (gebaut + 1): je Typ die kleinste ungebaute Stufe
		var naechste := {}
		for b in t.buildings():
			if Rules_Town.platzhalter(b) or t.is_built(str(b.get("id", ""))):
				continue
			var typ := str(b.get("type", ""))
			if not naechste.has(typ) or int(b.get("upgrade", 1)) < int(naechste[typ]):
				naechste[typ] = int(b.get("upgrade", 1))
		var groesste := {}
		for b in t.buildings():
			var id := str(b.get("id", ""))
			if Rules_Town.platzhalter(b) or t.is_built(id) or t.ueber_grenze(b):
				continue                                   # gebaut (3) / über der Kartengrenze (2): zählt nicht
			if int(b.get("upgrade", 1)) != int(naechste.get(str(b.get("type", "")), -1)):
				continue                                   # erst die nächste Stufe; spätere Stufen fragt das Original nicht
			if str(b.get("kind", "")) == "grail" or t.kapitol_gesperrt(b):
				continue                                   # Gral ohne Träne (9) / Kapitol anderswo (8): zählt nicht
			var verlangt := int(b.get("level", 0))
			var grund := 0
			if stufe < verlangt:
				grund = 10
			else:
				for p in b.get("prereqs", []):
					if not t.is_built(str(p)):
						grund = 4
						break
			if grund == 0 and gerade_gebaut:
				continue                                   # Grund 6: baubar, aber die Stadt hat gerade gebaut
			var faktor := 1.0
			if grund != 0:
				faktor = float(hoechststufen - verlangt) / float(maxi(1, hoechststufen)) * WERT_ABGELEHNT
			for r in Dictionary(b.get("cost", {})):
				var c := float(b.cost[r])
				# nur Rohstoffe, die diese Stufe selbst kostet [Exe: FUN_00d97610, Schleife 0xd978a2]
				if c <= 0.0 or not wert.has(str(r)) or float(stadtkosten.get(str(r), 0.0)) <= 0.0:
					continue
				wert[str(r)] = maxf(float(wert[str(r)]), potential / float(stadtkosten[str(r)]) * faktor)
				var beitrag := c if grund == 0 else floorf(c * WERT_ABGELEHNT + 0.5)
				groesste[str(r)] = maxf(float(groesste.get(str(r), 0.0)), beitrag)
		for r in groesste:
			if nachfrage.has(r): nachfrage[r] = float(nachfrage[r]) + float(groesste[r])
	for r in ROHSTOFFE:
		var angebot := float(vorrat.get(r, 0)) + float(VERSORGUNG_TAGESEINKOMMEN) * float(einkommen.get(r, 0))
		# R-993: erst Nachfrage / Angebot, dann mal Wert -- bis dahin Wert · Nachfrage / Angebot (letzte Stelle verschieden)
		# [Exe: KI::Rohstoffwerte FUN_00d97e40 0x00d97e40; bestätigt: Emulation (r142_rohstoffwerte, 234 Fälle, R-993);
		# im CRT-Modus bitgleich, im Spielmodus nach R169 rechnet das Original double zur Null (an R-997 gebunden)]
		if angebot > float(nachfrage[r]):
			wert[r] = float(nachfrage[r]) / angebot * float(wert[r])
		wert[r] = maxf(1.0, float(wert[r]))
	return wert


# ---------------------------------------------------------------- Objekte
## Ressourcenmenge in Gold (siehe `RES_GOLD`). **[Annahme]** -- für Rechnungen in echtem Gold (Markt, Rücklage); Werte
## neben Held, Artefakt und Armee nehmen `punkte` (I-805).
static func gold_wert(res: String, menge: float) -> float:
	return menge * float(RES_GOLD.get(res, 1.0))


## Ein ganzes Ressourcen-Dictionary in Gold, z. B. ein Tageseinkommen.
static func gold_wert_bundle(d: Dictionary) -> float:
	var g := 0.0
	for r in d: g += gold_wert(str(r), float(d[r]))
	return g


## Wert eines Gebäudes, das täglich etwas einbringt (Stadt-Zusatzeinkommen): Tageseinkommen in Gold × `IncomeMultiplier`
## (50) [Daten für den Faktor]. Bleibt in Gold -- die Gebäudewerte der Ausweich-Bauwahl (GEBAEUDE_FEST) stehen auf dieser
## Skala; Minen als Kartenziel rechnen `minen_wert` in Punkten (I-805).
static func einkommen_wert(einkommen: Dictionary) -> float:
	return gold_wert_bundle(einkommen) * float(EINKOMMEN_MULT)


## Wert einer Mine nach Typ, wie ihn `Kingdom.MINE_TYPES` beschreibt.
## In Punkten: erst der Geldwert des Tagesertrags (`punkte`, FUN_00cb3ca0: int64, je Schritt abgeschnitten), dann
## × IncomeMultiplier (EINKOMMEN_MULT, Konstantenblock +0x2c8) als int64-Produkt -- ein Wert 0,3 je Erz ergibt 0, nicht 15
## [Exe: KI::Einkommenswert FUN_00cb3ec0 (FUN_00cb3ca0, cdq, __allmul), gerufen von CAdvMapMine/CAdvMapAbanMine/
## CAdvMapDwarvenWarren::vslot0_o172; bestätigt: Emulation (i959_einkommenswert, 859 Fälle, I-959); seit I-805].
static func minen_wert(res: String, ertrag_pro_tag: float) -> float:
	return float(int(punkte(res, ertrag_pro_tag)) * EINKOMMEN_MULT)


## I-960: Wert einer Außenbehausung der Karte als Ziel -- ihr Wochenwachstum zu den Anwerbekosten, auf den Tag umgelegt
## (Geldwert je Rohstoff in Punkten, `punkte_bundle`) × IncomeMultiplier, wie das Tageseinkommen einer Stadt (Stadtziel).
## [Annahme: Port-Strategie; das Original bewertet Behausungen unter den besitzbaren Objekten (R106), die Formel ist nicht
## gelesen]. Karten-Behausungen häufen nicht auf (Rules_Behausung, [offiziell]): der Wochenvorrat ist das Wachstum.
static func aussenbehausung_wert(keys: Array, creatures: Dictionary, week_id: String = "") -> float:
	var tag := {}
	for key in keys:
		var n := Rules_Behausung.wachstum(str(key), creatures, week_id)
		var preis: Dictionary = Rules_Behausung.preis(str(key), 1, creatures)
		for r in preis:
			tag[r] = float(tag.get(r, 0.0)) + float(n) * float(preis[r]) / 7.0
	return punkte_bundle(tag) * float(EINKOMMEN_MULT)


## Wert einer Stadt je Spielstärke (ValueOfTown, Rules_KI_Stufen). Das *Einkommen*
## der Stadt kommt über `einkommen_wert` obendrauf – `ValueOfTown` ist der
## strategische Sockel (Rekrutierung, Nachschub, Verlustbedingung). **[Annahme]**
## zur Trennung. `staerke` ist eine Spielstärke ("anfaenger" … "meister"); eine
## Schwierigkeit ("hard") wird über die Kopplung des Originals übersetzt.
static func stadt_wert(staerke: String = "normal") -> float:
	var st := staerke if Rules_KI_Stufen.STAERKEN.has(staerke) else Rules_KI_Stufen.standard_staerke(staerke)
	return float(Rules_KI_Stufen.wert(st, "wert_stadt"))


## Wert eines aufsammelbaren Ressourcenhaufens, in Punkten (I-805; Schätze im Original `0x00d214a0`, R142).
static func haufen_wert(res: String, menge: float) -> float:
	return punkte(res, menge)


# ---------------------------------------------------------------- Gebäude
## Feste Werte für Gebäude, deren Nutzen sich nicht aus Einkommen oder Wachstum
## ableiten lässt. Alle **[Annahme]** -- die KI-Daten kennen keine Rangfolge für
## Gebäude (40_wirtschaft §7.2 nennt nur Koeffizienten für Armee und Objekte).
## Skala: Gold, wie bei `einkommen_wert`. Zum Vergleich: Stadthalle (+500 Gold/Tag)
## kommt auf 25 000, die Behausung der Stufe 1 auf rund 2 400.
const GEBAEUDE_FEST := {
	"fort": 3000.0,          ## Stadtmauer: erst die Belagerung macht die Stadt haltbar
	"tavern": 2000.0,        ## Helden anwerben, Diebesgilde, +1 Moral für Verteidiger
	"marketplace": 1500.0,   ## Tauschen -- wertvoll, sobald eine Ressource fehlt
	"blacksmith": 500.0,     ## zwei Kriegsmaschinen à ValueOfWarMachine
	"special": 3000.0,       ## Sondergebäude (Ställe, Übungsplatz ...): sehr verschieden, Mittelwert
	"shipyard": 500.0,       ## ohne Wasser wertlos; die Karte weiss es, die Stadt nicht
	"grail": 50000.0,        ## nur mit Träne baubar; dann das Beste, was es gibt
}

## Wie viele Zauber eine Gildenstufe bringt. **[Annahme]**: drei, wie die Gilde der
## Zuflucht (Rules_Magic.guild_draw zieht je Stufe aus zwei Schulen).
const GILDE_ZAUBER_JE_STUFE := 3


## Wert eines noch nicht gebauten Gebäudes für die KI, in Gold.
##
## Gerechnet wird, was das Gebäude **zusätzlich** bringt, nicht, was die Stadt danach
## insgesamt hat -- sonst wäre das Kapitol auf Stufe 3 so viel wert wie auf Stufe 0.
##
## - Hallen: Mehreinkommen je Tag × IncomeMultiplier (50). **[Daten für den Faktor]**
## - Behausungen: das Wochenwachstum in Anwerbekosten (Gold, seltene Rohstoffe nach
##   RES_GOLD), auf den Tag gebrochen, × IncomeMultiplier -- die Behausung "erwirtschaftet"
##   jede Woche Truppen für diese Summe. Aufwertungen bringen nur den Mehrpreis der
##   aufgewerteten Kreatur. **[Annahme]** in der Übertragung; die Original-KI rechnet
##   Kreaturen über ihre Power, hier zählt Gold, damit Halle und Behausung dieselbe
##   Skala haben.
## - Zitadelle und Burg: das Mehrwachstum (`growth_pct` aus towns.json) aller gebauten
##   Behausungen, bewertet wie eine Behausung, dazu der feste Fort-Wert für Graben und
##   Türme. **[Daten für die Prozente]**
## - Magiergilde: ValueOfSpellPerLevel (500) × Stufe × Zauber je Stufe. **[Daten für 500]**
## - Alles andere: GEBAEUDE_FEST.
static func gebaeude_wert(b: Dictionary, town, creatures: Dictionary) -> float:
	var art := str(b.get("kind", ""))
	match art:
		"hall":
			var jetzt := float(Rules_Economy.hall_income(int(town.hall_level())))
			var danach := float(Rules_Economy.hall_income(int(b.get("upgrade", 1)) - 1))
			return einkommen_wert({"gold": maxf(0.0, danach - jetzt)})
		"silo":
			var r: String = str(Rules_Town.SILO.get(str(town.faction), "crystal"))
			return einkommen_wert({r: 1})
		"dwelling":
			return _behausung_wert(b, town, creatures)
		"fort":
			var fest := float(GEBAEUDE_FEST["fort"])
			var pct := float(Dictionary(b.get("effect", {})).get("growth_pct", 0.0))
			if pct <= 0.0:
				return fest
			# Mehrwachstum über alle gebauten Behausungen, gegen den heutigen Stand.
			var heute_pct := 0.0
			if town.has_castle(): heute_pct = Rules_Economy.CASTLE_GROWTH_BONUS
			elif town.has_citadel(): heute_pct = Rules_Economy.CITADEL_GROWTH_BONUS
			var mehr := 0.0
			for tier in range(1, 8):
				if town.dwelling(tier).is_empty():
					continue
				var key: String = town.base_creature(tier)
				var basis := float(creatures.get(key, {}).get("WeeklyGrowth", 0))
				var je := gold_wert_bundle(town.recruit_cost(key, 1))
				mehr += basis * (pct - heute_pct) * je
			return fest + mehr / 7.0 * float(EINKOMMEN_MULT)
		"magic_guild":
			return float(WERT_ZAUBER_JE_STUFE) * float(int(b.get("upgrade", 1))) * float(GILDE_ZAUBER_JE_STUFE)
		_:
			return float(GEBAEUDE_FEST.get(art, 1000.0))


## Wert einer Behausung (Basis) oder ihrer Aufwertung, siehe gebaeude_wert.
static func _behausung_wert(b: Dictionary, town, creatures: Dictionary) -> float:
	var tier := int(b.get("tier", 1))
	var kreaturen: Array = Array(b.get("creatures", []))
	if kreaturen.is_empty():
		return 0.0
	var neu := str(kreaturen[0])
	var wachstum := 0.0
	var je := 0.0
	if int(b.get("upgrade", 1)) <= 1:
		# Basis: Wachstum, das es nach dem Bau gäbe (mit Zitadelle/Burg/Gral der Stadt).
		var basis := int(creatures.get(neu, {}).get("WeeklyGrowth", 0))
		wachstum = float(Rules_Economy.weekly_growth(basis, {"citadel": town.has_citadel(),
			"castle": town.has_castle(), "grail": town.has_grail()}))
		je = gold_wert_bundle(town.recruit_cost(neu, 1))
	else:
		# Aufwertung: dasselbe Wachstum, aber nur der Mehrpreis der besseren Kreatur.
		wachstum = float(town.weekly_growth(tier))
		var alt: String = town.base_creature(tier)
		je = maxf(0.0, gold_wert_bundle(town.recruit_cost(neu, 1)) - gold_wert_bundle(town.recruit_cost(alt, 1)))
	return wachstum * je / 7.0 * float(EINKOMMEN_MULT)
