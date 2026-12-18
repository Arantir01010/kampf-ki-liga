## Rules_Kampfschreie – die Kriegsrufe der Bastion (Aufgabe R-270).
##
## Sechs Rufe der Schule `MAGIC_SCHOOL_WARCRIES`, vom Helden gewirkt wie Zauber, aber mit eigener
## Rechnung: Die Zauberkraft zählt nicht, die Wirkung hängt an der **Heldenstufe** (mit *Gewaltiger
## Schrei* +5), und jeder Ruf bringt Blutrage-Punkte.
##
## | Ruf | Kennung | Stufe | Held ab | Mana | Ziel | Wirkung |
## |---|---|---|---|---|---|---|
## | Sammelruf | `SPELL_WARCRY_RALLING_CRY` | 1 | 2 | 8 | eigene Armee | Moral +1+⌊L/8⌋ für 3 Züge |
## | Ruf des Blutes | `SPELL_WARCRY_CALL_OF_BLOOD` | 1 | 2 | 5 | eigener Stapel | Blutrage L·10 |
## | Beinemachen | `SPELL_WARCRY_WORD_OF_THE_CHIEF` | 2 | 6 | 2 | eigener Stapel | Zeitstrahl +0,1+0,02·L, Rage 30 |
## | Fürchte die Rache | `SPELL_WARCRY_FEAR_MY_ROAR` | 2 | 6 | 7 | feindlicher Stapel | Furcht |
## | Schlachtruf | `SPELL_WARCRY_BATTLECRY` | 3 | 11 | 10 | eigene Armee | Tempo +1, Angriff +1+⌊L/2⌋ |
## | Wut der Horde | `SPELL_WARCRY_SHOUT_OF_MANY` | 3 | 11 | 10 | feindlicher Stapel | Schaden = Kreaturen der Armee |
##
## **Zahlen aus den Spieldaten** (`data/rassen.json`, geschrieben von `scripts/h5_rassen.py`), alle
## `[Daten]`: Block `kriegsrufe` (`DefaultStats.xdb` → `combat/Spells/Warcries`), `kriegsrufe_spez`
## (`combat/HeroSpecializations/Barbarian`), `kriegsrufe_zauber` (Stufe, Heldenstufe, Mana, Ziel aus
## `GameMechanics/Spell/Hero_Abilities/Barbarian/*.xdb`) und `blutrage_held` (Fertigkeitsfaktoren).
##
## **Rechenwege aus dem Dekompilat** (`10_dekompilierung/40_regelfunde.md`):
##   Blutrage-Punkte eines Rufs `[Exe: Konst::f_00d5bee0; bestätigt: Emulation R-993]` (R23),
##   Manakosten eines Rufs `[Exe: Konst::f_00ad4bb0 0x00ad4bb0; bestätigt: Emulation (r24_kampfschrei_mana, 6586 Fälle, R-993); Wochenschritt im Port fehlt]` (R24).
##
## Im Kampf wirken die Rufe erst, wenn der Kampfkern sie als Handlung kennt – das ist eine eigene
## Aufgabe nach K-120. Hier stehen die reinen Regeln ohne Engine-Typen (INV-2).
class_name Rules_Kampfschreie
extends RefCounted

const F := preload("res://rules/f32.gd")   # R-993: float32 mit Rundung zur Null wie das Original (R23)

const SAMMELRUF := "SPELL_WARCRY_RALLING_CRY"
const RUF_DES_BLUTES := "SPELL_WARCRY_CALL_OF_BLOOD"
const BEINEMACHEN := "SPELL_WARCRY_WORD_OF_THE_CHIEF"
const FUERCHTE_DIE_RACHE := "SPELL_WARCRY_FEAR_MY_ROAR"
const SCHLACHTRUF := "SPELL_WARCRY_BATTLECRY"
const WUT_DER_HORDE := "SPELL_WARCRY_SHOUT_OF_MANY"
## In der Reihenfolge des Spiels (Nummern 290–295 `[Exe: ausgabe/spiel/enums/spell.txt]`).
const RUFE: Array[String] = [SAMMELRUF, RUF_DES_BLUTES, BEINEMACHEN, FUERCHTE_DIE_RACHE, SCHLACHTRUF, WUT_DER_HORDE]
const NAME_DE := {SAMMELRUF: "Sammelruf", RUF_DES_BLUTES: "Ruf des Blutes", BEINEMACHEN: "Beinemachen",
	FUERCHTE_DIE_RACHE: "Fürchte die Rache", SCHLACHTRUF: "Schlachtruf", WUT_DER_HORDE: "Wut der Horde"}

const FERTIGKEIT_SCHREI := "HERO_SKILL_VOICE"                  ## Einfacher/Geübter/Meisterlicher Schrei
const PERK_ERPROBTER_SCHREI := "HERO_SKILL_VOICE_TRAINING"     ## Kriegsrufe 20 % billiger
const PERK_GEWALTIGER_SCHREI := "HERO_SKILL_MIGHTY_VOICE"      ## +5 Heldenstufe für die Wirkung
const PERK_SCHREI_DER_RAGE := "HERO_SKILL_VOICE_OF_RAGE"       ## doppelte Blutrage (Ruf des Blutes ×1,5)
## `HERO_SPEC_WAR_LEADER` (Nummer 75) heißt im Port `Warchief` (Gotai, „Kriegshäuptling“)
## [Daten: heroes.json; Text/Game/Heroes/Specializations/Stronghold/WarLeader].
const SPEZ_KRIEGSHAEUPTLING := "Warchief"
## Der Held nach einem Ruf: sein nächster Zug kommt 10/20/30 % früher, je Stufe der Kriegsruf-Fertigkeit
## [Daten-Text: skills.json HERO_SKILL_VOICE „verzögert den nächsten Zug des Helden um 10 % weniger“].
const ATB_JE_SCHREISTUFE := 0.1
## Furcht (Fürchte die Rache): 50 % + 5 % je Stufe Unterschied zwischen Held und Ziel – in keiner
## Datendatei [Fan-Messung: AoH, 30_magie.md §8.1].
const FURCHT_GRUND := 0.5
const FURCHT_JE_STUFE := 0.05
## Dauer des Schlachtrufs in Zügen: steht nicht in den Daten, der Spieltext nennt einen Zug
## [Daten-Text: 30_magie.md §8.1].
const SCHLACHTRUF_ZUEGE := 1


# ============================================================ Daten
static func daten() -> Dictionary:
	return Rules_Rassen.daten()


static func _wert(block: String, feld: String, vorgabe: float) -> float:
	return Rules_Rassen.zahl(block, feld, vorgabe)


## Stufenmuster der Unterknoten: Base + PerDividedLevel · ⌊L / LevelDivisor⌋ (R25, `[Exe]`) – so rechnet
## das Spiel `RallingCry_MoraleBonus`, `Battlecry_*` und `WarLeader_WarcryCostReducePerHeroLevel`.
static func stufenwert(knoten, l: int, vorgabe: float) -> float:
	if not (knoten is Dictionary): return vorgabe
	var teiler := maxi(1, int(knoten.get("LevelDivisor", 1)))
	return float(knoten.get("Base", 0)) + float(knoten.get("PerDividedLevel", 0)) * floor(float(l) / float(teiler))


static func ist_ruf(id: String) -> bool:
	return RUFE.has(id)


## Stufe, Heldenstufe, Mana und Ziel eines Rufs aus der Spieldatei.
static func ruf(id: String) -> Dictionary:
	var b = daten().get("kriegsrufe_zauber", {})
	return b.get(id, {}) if b is Dictionary else {}


static func stufe(id: String) -> int: return int(ruf(id).get("Level", 0))
static func held_ab(id: String) -> int: return int(ruf(id).get("RequiredHeroLevel", 0))
static func grundkosten(id: String) -> int: return int(ruf(id).get("TrainedCost", 0))
static func name_de(id: String) -> String: return str(NAME_DE.get(id, id))


## Die Rufe, die der Held kennt – sie stehen wie Zauber in seinem Zauberbuch (`spells`).
static func bekannte(held) -> Array:
	var out: Array = []
	if held == null: return out
	var sp: Array = Rules_Held.von(held).zauber_lesen()
	for id in RUFE:
		if sp.has(id): out.append(id)
	return out


# ============================================================ Stufe des Rufers
static func _hat_perk(held, perk: String) -> bool:
	return held != null and Rules_Held.von(held).hat_talent(perk)


static func _spezialisierung(held) -> String:
	return Rules_Held.von(held).spezialisierung_mit_rueckfall() if held != null else ""


## Stufe, mit der die Wirkung gerechnet wird: Heldenstufe, mit *Gewaltiger Schrei* +5
## (`MightyVoice_HeroLevelBonus` [Daten]; „bei der Berechnung der Auswirkungen eines Kriegsrufes“
## [Daten-Text]). Dass die Blutrage des Rufs des Blutes davon mitzählt, zeigt `[Exe: Konst::f_00d5c050 0x00d5c050; bestätigt: Emulation R-993]` (nur für Zauber der Schule MAGIC_SCHOOL_WARCRIES); R23 nennt
## die „Casterstufe“, ohne den Zuschlag zu zeigen.
static func rufer_stufe(held) -> int:
	if held == null: return 0
	var l := Rules_Held.von(held).level
	if _hat_perk(held, PERK_GEWALTIGER_SCHREI): l += int(_wert("blutrage_held", "MightyVoice_HeroLevelBonus", 5.0))
	return l


# ============================================================ Blutrage (R23)
## Blutrage-Punkte eines Rufs (R23), ganzzahlig:
##   Grundwert je Ruf (int) – Stufe 1/2/3: `RPToArmyOnWarcryLevel1/2/3` (20/30/40), Ruf des Blutes: Rufer-Stufe
##   × `CallOfBlood_RPPerCasterLevel` (10) –, mit *Schrei der Rage* trunc(f32(Grund) · Faktor) (×2, beim Ruf des
##   Blutes ×1,5; cvtdq2ps/mulss/cvttss2si), dann + Heldenstufe mit der Spezialisierung Kriegshäuptling. Ohne
##   *Schrei der Rage* ist der Faktor 1,0 (.rdata 0x00f493c4) und das Produkt exakt -- deshalb nur mit dem Perk.
##   Mit Spieldaten ist das Produkt immer ganz; das Abschneiden wirkt erst bei Bruchfaktoren (Mods).
##   [Exe: Konst::f_00d5bee0, f_00d5c050, 0x00ad4640; bestätigt: Emulation (r23_blutrage_punkte, R-993)]
static func rage_punkte(held, id: String) -> int:
	if not ist_ruf(id): return 0
	var grund := 0
	if id == RUF_DES_BLUTES:
		grund = rufer_stufe(held) * int(_wert("kriegsrufe", "CallOfBlood_RPPerCasterLevel", 10.0))
	else:
		var s := clampi(stufe(id), 1, 3)
		grund = int(_wert("kriegsrufe", "RPToArmyOnWarcryLevel%d" % s, [20.0, 30.0, 40.0][s - 1]))
	if _hat_perk(held, PERK_SCHREI_DER_RAGE):
		var faktor := _wert("blutrage_held", "VoiceOfRage_RageMultCallOfBlood", 1.5) if id == RUF_DES_BLUTES \
			else _wert("blutrage_held", "VoiceOfRage_RageMultOther", 2.0)
		grund = F.trunc_i(F.mul(float(grund), F.naechst(faktor)))
	if _spezialisierung(held) == SPEZ_KRIEGSHAEUPTLING:
		grund += Rules_Held.von(held).level
	return grund


## Wohin die Punkte gehen: Die Stufenrufe geben sie der Armee (`RPToArmyOnWarcry…`), der Ruf des Blutes
## dem Zielstapel [Daten-Text: 30_magie.md §8.1]. Der Port führt die Blutrage je Seite
## (`Rules_Kampf.rage`), beide landen dort also im selben Vorrat – ob sie im Original am Stapel stehen,
## klärt K-350 (R51).
static func rage_an(id: String) -> String:
	return "ziel" if id == RUF_DES_BLUTES else "armee"


## Anbindung an die Blutrage (`Rules_Rassen`): Punktestand und Ragestufe vor und nach dem Ruf.
static func rage_nach_ruf(held, rp_vorher: float, id: String) -> Dictionary:
	var rp := maxf(0.0, rp_vorher) + rage_punkte(held, id)
	return {"rp": rp, "stufe": Rules_Rassen.rage_stufe(held, rp),
		"stufe_vorher": Rules_Rassen.rage_stufe(held, maxf(0.0, rp_vorher))}


# ============================================================ Manakosten (R24)
## Manakosten eines Rufs (R24), schrittweise ganzzahlig, das Ergebnis nie negativ:
##   0. Mondwoche zuerst: Woche der Magie und von Macht und Magie K div 2, Woche des Äthers 2K
##      (`Rules_Magic.kosten_woche`; FUN_00c76690). Dass das Stapelargument die laufende Woche ist, ist abgeleitet
##      (Enum-Index 62/75/82, Aufrufer).
##   1. *Erprobter Schrei* (Fertigkeitsstufe 0xbc > 0): K = trunc(min((1,001 − `VoiceTraining_WarcryCostDiscount`) · K,
##      K − 1)) – 20 % Nachlass; der K−1-Term bindet mit d = 0,2 nie.
##   2. Kriegshäuptling: K −= `WarLeader_WarcryCostReducePerHeroLevel` = 1 + ⌊L/4⌋ (L = Heldenstufe).
##   Stürmer, Arkane Ausbildung und Artefakte fragt der Rufzweig nicht ab (sie stehen in `Rules_Magic.mana_cost_for`).
##   [Exe: Konst::f_00ad4bb0 0x00ad4bb0; bestätigt: Emulation (r24_kampfschrei_mana, R-993); Woche abgeleitet]
static func manakosten(held, id: String, woche: String = "") -> int:
	var k := float(Rules_Magic.kosten_woche(grundkosten(id), woche))
	if grundkosten(id) <= 0: return 0
	if _hat_perk(held, PERK_ERPROBTER_SCHREI):
		var nachlass := _wert("blutrage_held", "VoiceTraining_WarcryCostDiscount", 0.2)
		k = floor(minf((1.001 - nachlass) * k, k - 1.0))
	if _spezialisierung(held) == SPEZ_KRIEGSHAEUPTLING:
		var knoten = daten().get("kriegsrufe_spez", {}).get("WarLeader_WarcryCostReducePerHeroLevel")
		k -= stufenwert(knoten, Rules_Held.von(held).level, 1.0)
	return maxi(0, int(k))


## Leer, wenn der Held den Ruf jetzt wirken kann, sonst der Grund. `mana` < 0: das Mana des Helden;
## `woche` die laufende Mondwoche (R24, Kosten wie `manakosten`).
static func wirkbar(held, id: String, mana: int = -1, woche: String = "") -> String:
	if not ist_ruf(id): return "kein Kriegsruf"
	if not bekannte(held).has(id): return "unbekannt"
	if Rules_Held.von(held).level < held_ab(id): return "erst ab Heldenstufe %d" % held_ab(id)
	var m := Rules_Held.von(held).mana if mana < 0 else mana
	if m < manakosten(held, id, woche): return "zu wenig Mana"
	return ""


## Zeitstrahl des Helden nach dem Ruf: 0,1/0,2/0,3 je Stufe der Kriegsruf-Fertigkeit, sonst 0.
static func held_atb_nach_ruf(held) -> float:
	return ATB_JE_SCHREISTUFE * float(Rules_Skills.mastery(held, FERTIGKEIT_SCHREI))


# ============================================================ Wirkungen
## Was der Ruf tut, als Daten für den Kampfkern. `lage`: `armee_kreaturen` (Wut der Horde),
## `ziel_stufe` (Fürchte die Rache). Die Blutrage steht getrennt in `rage_punkte`.
static func wirkung(held, id: String, lage: Dictionary = {}) -> Dictionary:
	var l := rufer_stufe(held)
	var w = daten().get("kriegsrufe", {})
	if not (w is Dictionary): w = {}
	match id:
		SAMMELRUF:
			return {"ziel": "eigene_armee", "moral": int(stufenwert(w.get("RallingCry_MoraleBonus"), l, 1.0)),
				"zuege": int(w.get("RallingCry_Duration", 3))}
		RUF_DES_BLUTES:
			return {"ziel": "eigener_stapel"}
		BEINEMACHEN:
			return {"ziel": "eigener_stapel", "held_schlaegt": true,
				"atb_plus": float(w.get("WordOfTheChief_ATBBonusBase", 0.1)) + float(w.get("WordOfTheChief_ATBBonusPerCasterLevel", 0.02)) * float(l),
				"rage_ziel": float(w.get("WordOfTheChief_RPBonus", 30))}
		FUERCHTE_DIE_RACHE:
			var chance := FURCHT_GRUND + FURCHT_JE_STUFE * float(l - int(lage.get("ziel_stufe", l)))
			return {"ziel": "feindlicher_stapel", "furcht_chance": clampf(chance, 0.0, 1.0)}
		SCHLACHTRUF:
			return {"ziel": "eigene_armee", "tempo": int(stufenwert(w.get("Battlecry_SpeedBonus"), l, 1.0)),
				"angriff": int(stufenwert(w.get("Battlecry_OffenceBonus"), l, 1.0)), "zuege": SCHLACHTRUF_ZUEGE}
		WUT_DER_HORDE:
			return {"ziel": "feindlicher_stapel",
				"schaden": int(lage.get("armee_kreaturen", 0)) * int(w.get("ShoutOfMany_DamagePerCreatureInArmy", 1))}
	return {}
