## Rules_Faehigkeiten – Kreaturenfähigkeiten als Daten (K-030).
##
## Die Tabelle `TREFFER` beschreibt, was ein Angreifer beim Treffer auslöst (Auslöser,
## Chance, Bedingung, Wirkung, Quelle); `GETROFFEN`, was ein Verteidiger dem Angreifer
## antut; `MUSTER`, welche Zusatzfelder ein Angriff trifft; `ZUSATZ`, wann ein zweiter
## Schlag folgt. Die passiven Fähigkeiten (Anti-Riese, Schildwall, Vorbereitete Stellung,
## Axt des Gemetzels, Beweglichkeit, Reiterangriff, Auren) stehen als Konstanten hier und
## werden von `Rules_Kampf` in Angriffs-, Verteidigungs- und Schadensrechnung eingerechnet.
##
## Quelle je Zahl: `docs/mechanik/10_kampf.md` §3.3–3.5, §4–§8. Die Auslösechance der
## On-Hit-Fähigkeiten ist die Formel aus §8.1 **[Fan-Handbuch S. 315–316]**; MMH5.5 bestätigt
## die Form (und setzt 40 % ± 5 %, `CreatureAbilitiesChance`) **[Mod: MMH5.5]**. Was das
## Dokument selbst als [unbekannt] führt, trägt hier **[Annahme]** – meist „dieselbe Formel“.
##
## Aktivierte Fähigkeiten (§8.4) stehen seit K-190 in `AKTIVIERT` -- sie kosten die Aktion und
## brauchen eine Bedienung, die Wirkung selbst rechnet aber der Kern. Nicht hier: Blutrausch (§8.7,
## K-060), Stronghold-Sonderwege (Goblin opfern/verschlingen/werfen, K-060), Versetzen
## von Stapeln (Furcht, Pfotenhieb, Harpune, Sprung) – die Wirkung ohne Versetzen ist
## an der Stelle als [Annahme] genannt. `AKTIV` schaltet alles Neue ab: damit lässt sich
## `tests/probe_combat.gd` gegen den Stand vor K-030 halten.
class_name Rules_Faehigkeiten
extends RefCounted

## Schalter für Proben: false = Kampf wie vor K-030 (nur Wut, Großer Schild, Lanzenangriff …).
static var AKTIV := true

# ------------------------------------------------------------- K-884: Kreaturenfähigkeiten „Überarbeitet (Port)“
## Partie-Einstellung „Kreaturenfähigkeiten“ (Einrichtung wie die Art des Stufenaufstiegs, R-991): `ART_ORIGINAL` rechnet
## jede Fähigkeit wie bisher (bitgleich zum Stand vor K-884), `ART_PORT` stärkt die schwachen aus der Rangliste von K-887
## (docs/kampf_faehigkeiten_wirkung.md). Jede Zahl darunter ist **[Annahme: Port-Strategie]**, Nutzerentscheid 16.12.2026.
## Neue `Rules_Kampf` übernehmen `ART_VORGABE`; GameData setzt sie je Partie (Einrichtung, Spielstand), Kampagnen und
## Szenarien ohne Einrichtung bleiben beim Original. Die KI-Einsatzregeln aus K-884/I-937 gelten in beiden Arten.
const ART_ORIGINAL := "original"
const ART_PORT := "port"
static var ART_VORGABE := ART_ORIGINAL

## Unbekanntes (alte Spielstände, fremde Netzpakete) wird zum Original.
static func art(x) -> String:
	return ART_PORT if str(x) == ART_PORT else ART_ORIGINAL

## Nr. 2 Manövrieren: der ausweichende Zentaur schießt mit vollem statt halbem Schaden (Nutzer).
const PORT_MANOEVER_KOEFF := 1.0
## Nr. 11 Präziser Schuss: unter 3 Feldern zählt die Verteidigung nicht, darüber zur Hälfte.
const PORT_PRAEZISER_SCHUSS_FERN := 0.5
## Nr. 8 Feuermal: jeder weitere eintreffende Feuerschaden ×2,5 statt ×2 (Zauber wie bisher, dazu Explosion, Feuerwall,
## Feuer-/Magmaschild, Sengende Aura, Höllenfeuer), Dauer unverändert. Nutzer: „um 2.5“, gelesen als Faktor 2,5 [Annahme].
const PORT_FEUERMAL_MULT := 2.5
## Nr. 9 Sturm herbeirufen: 20 statt 10 Schaden je Sturmlord und Runde.
const PORT_STURM_JE_KREATUR := 20.0
## Nr. 7 Sabotage: Grundwerte erhöht (Nutzer) -- Schwelle das Zwanzig- statt Zehnfache der Gremlin-TP, zwei Züge statt einem.
const PORT_SABOTAGE_KOEFF := 20.0
const PORT_SABOTAGE_ZUEGE := 2.0
## Nr. 1, 3, 10, 13: Einsatz ohne vollen Zugverlust -- der Stapel steht danach auf der halben Zeitleiste (wie Warten).
const PORT_HALBE_LEISTE := 0.5
const PORT_OHNE_ZUGVERLUST := ["ABILITY_BEAR_ROAR", "ABILITY_INVISIBILITY", "ABILITY_ORDER_OF_THE_CHIEF",
	"ABILITY_TREEANT_UNION"]
## Nr. 14 Auferstehung: auch ein lebender eigener Stapel, der mindestens die Hälfte seiner Anfangs-TP verloren hat.
const PORT_AUFERSTEHUNG_SCHWELLE := 0.5
## Nr. 13 Symbiose: Ziel Treant oder Einhorn (Teilwort der Kennung).
const PORT_SYMBIOSE_ZIELE := ["TREANT", "UNICORN"]
## Nr. 12 Willkürliches Zaubern nach Lage: der erste Zauber dieser Listen, den das Ziel annimmt und noch nicht trägt.
const PORT_DSCHINN_FEIND := ["Slow", "Weakness", "Disrupting_Ray", "Curse", "Forgetfulness", "Plague"]
const PORT_DSCHINN_EIGEN := ["Haste", "Bloodlust", "StoneSkin", "Bless", "Deflect_Arrows", "Dispel"]


## Nr. 5 Präsenz des Kommandanten (Port): Goblins und Orks im ganzen Heer, nach dem letzten Teil der Kennung.
static func gruenhaut(key: String) -> bool:
	var n := key.get_slice("/", key.get_slice_count("/") - 1).to_upper()
	return n.contains("GOBLIN") or n.begins_with("ORC")

# ------------------------------------------------------------- Auslösechance (§8.1, R11/R67)
## Der Wurf des Originals hat **zwei** Stufen: eine Grundchance aus dem Stärkeverhältnis, und
## darüber den fähigkeitseigenen `ProcFactor` als Exponent.
##
##   P_V < P_A:  Basis = min(75, 25 + ⌊3·P_A / P_V⌋)      (erst mal 3, dann Ganzzahldivision)
##   sonst:      Basis = max(5,  25 − ⌊3·P_V / P_A⌋)
##   Chance = 100 − ⌊100·(1 − Basis/100)^ProcFactor + 0,5⌋  (ganze Prozent)
##   Wurf:       Zufall(0 … 100) < Chance                   (also Chance / 101)
##
## [Exe: Regeln::Trefferchance_Setzen (Angriff_Zusatzeffekt) 0x00bc3ae0 – `lea eax,[ecx+2*ecx]; idiv`, `pow` bei
## 0xbc3ba0; Regeln::FaehigkeitWurf 0x00bb9ed0; Regeln::Schlag_Nachbereiten 0x00bc2050; bestätigt: Emulation (nz4_faehigkeitswurf_gluecksstreich, 3200 Fälle Trefferchance_Setzen, R-993); bestätigt: R-915, Original
## 07.10.2026 -- Sleeping Strike 10 gegen 40 Fußsoldaten 36 von 65 (55 %, Rechnung 51 %, ohne Faktor 21 %), 1 gegen 20
## 3 von 17 (18 %, Rechnung 14 %, feste Basis 57 %)] (Logbuch R11 mit Berichtigung R-915, R67, Aufgabe K-330)
##
## `P_A`/`P_V` sind die **Gesamt-Trefferpunkte der Stapel**: Steckplatz 119 der Kampfkreatur (0x00b6d100) liest die
## Zeitleiste des Stapels und liefert maxTP · (Anzahl − 1) + TP der obersten Kreatur [Exe: R11-Berichtigung, R-915;
## gelesen] -- bis R-915 war das eine `[Annahme: TP als Näherung]`, R11 vermutete eine Tabelle nach Stufe. Ob P_V den
## Stand vor oder nach dem Schaden des laufenden Schlags nimmt, ist offen; der Port nimmt den Stand, den der Aufrufer
## übergibt. Glücksstreich (`HERO_SKILL_LUCKY_STRIKE`) seit R-993 gebaut: `GLUECKSSTREICH_FAKTOR` (Faktor ×2 in
## Trefferchance_Setzen, 0xbc3b3b–0xbc3b76) und `GLUECKSSTREICH_ZWEITER_WURF` (zweiter Wurf in FaehigkeitWurf).
const CHANCE_BASIS := 0.25            ## 25 % [Fan-Handbuch S. 315–316; Exe: R11]
const CHANCE_JE_VERHAELTNIS := 0.03   ## ± 3 % je Verhältnis
const CHANCE_MIN := 0.05
const CHANCE_MAX := 0.75
const CHANCE_MMH55 := 0.40            ## [Mod: MMH5.5] CreatureAbilitiesChance 40 (± 5 %) – nicht benutzt, dokumentiert

## Die sechzehn ProcFactoren, **aus den Spieldaten gelesen** und dort je im Fraktionsblock ihrer
## Fähigkeit: `RPGStats.json` → `DefaultStats.xdb/combat/Creatures/<Fraktion>`
## `[Daten: RPGStats.json]`, deckungsgleich mit der Ernte aus dem Dekompilat `[Exe: R67]` —
## 16 von 16 Werten stimmen überein, was die Zuordnung unabhängig bestätigt.
## Haven: Bash, Purger · Inferno: Fear · Necropolis: SleepingStrike · Sylvan: BlindingAttack,
## PiercingArrow, WardingArrows · Dungeon: WhipStrike · Fortress: BearRoar, FlameWave, MarkOfFire,
## PawStrike, Wound · Stronghold: Brutality, CrushingBlow, Taunt.
const PROC_FACTOR := {
	"SleepingStrike": 3.0, "FlameWave": 2.0, "PiercingArrow": 2.0, "Purger": 2.0,
	"Bash": 1.5, "WhipStrike": 1.5, "Taunt": 1.2, "BlindingAttack": 1.0,
	"Brutality": 1.0, "MarkOfFire": 1.0, "PawStrike": 1.0, "WardingArrows": 1.0,
	"BearRoar": 0.9, "CrushingBlow": 0.8, "Fear": 0.8, "Wound": 0.7,
}

## Grundchance aus dem Stärkeverhältnis, in **ganzen Prozent** wie im Original (R11).
static func basischance_pct(p_angreifer: int, p_ziel: int) -> int:
	if p_ziel <= 0: return int(CHANCE_MAX * 100.0)
	if p_angreifer <= 0: return int(CHANCE_MIN * 100.0)
	var basis := int(CHANCE_BASIS * 100.0)
	var je := int(CHANCE_JE_VERHAELTNIS * 100.0)
	if p_ziel < p_angreifer:
		return mini(int(CHANCE_MAX * 100.0), basis + (je * p_angreifer) / p_ziel)
	return maxi(int(CHANCE_MIN * 100.0), basis - (je * p_ziel) / p_angreifer)

## Auslösechance einer Trefferfähigkeit in ganzen Prozent: Grundchance, darüber der ProcFactor als Exponent
## (R11/R67): 100 − ⌊100 · (1 − Basis/100)^Faktor + 0,5⌋ [Exe: 0x00bc3ae0, `pow` 0xbc3ba0].
static func ausloesechance_pct(tp_angreifer: int, tp_ziel: int, proc: float = 1.0) -> int:
	var basis := basischance_pct(tp_angreifer, tp_ziel)
	if is_equal_approx(proc, 1.0):
		return basis
	return 100 - int(100.0 * pow(float(100 - basis) / 100.0, maxf(0.0, proc)) + 0.5)

## Wahrscheinlichkeit, dass eine Trefferfähigkeit auslöst: Der Wurf ist Zufall(0 … 100) < Chance, also Chance / 101
## [Exe: Regeln::FaehigkeitWurf 0x00bb9ed0; ab 100 immer]. `proc` = 1.0 heißt „nur die Grundchance"; unbekannte
## Fähigkeiten bekommen genau das. Nur noch Anzeige und KI; gewürfelt wird seit R-993 mit `faehigkeit_trifft` (zwei
## ganze Würfe 0..100 mit Glücksstreich statt `randf() < Chance/101`).
static func ausloesechance(tp_angreifer: int, tp_ziel: int, proc: float = 1.0) -> float:
	var pct := ausloesechance_pct(tp_angreifer, tp_ziel, proc)
	if pct >= 100: return 1.0
	if pct <= 0: return 0.0
	return float(pct) / 101.0

## Der ProcFactor einer Fähigkeit: `ABILITY_WHIP_STRIKE` → `WhipStrike` → 1,5. Ohne Eintrag 1,0.
static func proc_factor(ab: String) -> float:
	var name := ab.trim_prefix("ABILITY_").to_lower().replace("_", "")
	for k in PROC_FACTOR:
		if str(k).to_lower() == name: return float(PROC_FACTOR[k])
	return 1.0


## Glücksstreich (HERO_SKILL_LUCKY_STRIKE = 32) des Helden der auslösenden Einheit (NZ4, R47):
## - Faktor ×2: Trefferchance_Setzen fragt HasSkill(32) nur an den Aufrufstellen mit Kennzeichen 1 und rechnet dann
##   mit 2·ProcFactor -- Spott, Brutalität, Bärengebrüll, Schildschlagen, Zermalmender Schlag, Flammenwelle,
##   Prankenhieb (dieser über f_00bca820, abgeleitet).
## - zweiter Wurf: FaehigkeitWurf würfelt nach einem Fehlwurf ein zweites Mal, wenn die Aufrufstelle eine Einheit
##   übergibt und deren Held den Glücksstreich hat -- die zwölf Fähigkeiten unten. Durchbohrender Pfeil und die
##   Matrone bekommen keins von beiden, der Glückswurf (Rules_Damage.roll_luck_ex) auch nicht.
## [Exe: Regeln::Trefferchance_Setzen 0x00bc3ae0, Regeln::FaehigkeitWurf 0x00bb9ed0; bestätigt: Emulation
## (nz4_faehigkeitswurf_gluecksstreich, r47_zweite_schlaege, R-993)]
const GLUECKSSTREICH_FAKTOR := ["ABILITY_TAUNT", "ABILITY_BRUTALITY", "ABILITY_BEAR_ROAR", "ABILITY_BASH",
	"ABILITY_CRUSHING_BLOW", "ABILITY_FLAMEWAVE", "ABILITY_PAW_STRIKE"]
const GLUECKSSTREICH_ZWEITER_WURF := ["ABILITY_FEAR", "ABILITY_FRIGHTFUL_PRESENCE", "ABILITY_BRUTALITY",
	"ABILITY_DEADLY_STRIKE", "ABILITY_BEAR_ROAR", "ABILITY_WARDING_ARROWS", "ABILITY_BLINDING_ATTACK",
	"ABILITY_SLEEPING_STRIKE", "ABILITY_PURGER", "ABILITY_WHIP_STRIKE", "ABILITY_WOUND", "ABILITY_MARK_OF_FIRE"]


## Der ProcFactor, mit dem gewürfelt wird: verdoppelt, wenn `gluecksstreich` und die Fähigkeit in
## GLUECKSSTREICH_FAKTOR steht. [Exe: Regeln::Trefferchance_Setzen 0x00bc3ae0; bestätigt: Emulation
## (nz4_faehigkeitswurf_gluecksstreich, 3200 Fälle, R-993)]
static func proc_factor_wurf(ab: String, gluecksstreich: bool = false) -> float:
	var f := proc_factor(ab)
	return f * 2.0 if gluecksstreich and ab in GLUECKSSTREICH_FAKTOR else f


## FaehigkeitWurf mit vorgegebenen Würfen (reine Form): `wurf`, `wurf2` aus Rand(0,100); der zweite zählt nur mit
## `gluecksstreich` und einer Fähigkeit aus GLUECKSSTREICH_ZWEITER_WURF. Wurfmodus und Sperre baut der Port hier nicht.
## [Exe: Regeln::FaehigkeitWurf 0x00bb9ed0; bestätigt: Emulation (nz4_faehigkeitswurf_gluecksstreich, R-993)]
static func faehigkeit_trifft_wurf(ab: String, chance_pct: int, wurf: int, wurf2: int = -1,
		gluecksstreich: bool = false) -> bool:
	return Rules_Damage.faehigkeit_wurf_hits_wurf(chance_pct, wurf, wurf2, 0,
		gluecksstreich and ab in GLUECKSSTREICH_ZWEITER_WURF)


## FaehigkeitWurf: Chance >= 100 trifft ohne Wurf, <= 0 nie, sonst Rand(0,100) < Chance; nach einem Fehlwurf mit
## Glücksstreich (nur GLUECKSSTREICH_ZWEITER_WURF) ein zweiter Wurf. Gezogen wird nur, was das Original zieht.
## [Exe: Regeln::FaehigkeitWurf 0x00bb9ed0; bestätigt: Emulation (nz4_faehigkeitswurf_gluecksstreich, R-993)]
static func faehigkeit_trifft(ab: String, chance_pct: int, rng: RandomNumberGenerator, gluecksstreich: bool = false) -> bool:
	if chance_pct >= 100: return true
	if chance_pct <= 0 or rng == null: return false
	var w1 := rng.randi_range(0, 100)
	var zweiter := gluecksstreich and ab in GLUECKSSTREICH_ZWEITER_WURF
	var w2 := rng.randi_range(0, 100) if zweiter and w1 >= chance_pct else -1
	return faehigkeit_trifft_wurf(ab, chance_pct, w1, w2, gluecksstreich)


# ------------------------------------------------------------- Passive Zahlen
const ANTI_RIESE_BONUS := 4               ## Anti-Giant: +4 A und +4 V gegen/für große Ziele [Daten: Text]
const VORBEREITET_VERTEIDIGUNG := 5       ## Prepared Position: +5 V, solange nicht bewegt [AoH]
const AXT_DES_GEMETZELS := 2              ## Axe of Slaughter: 2 x Anzahl des **Ziels**, getrennt
                                          ## vom A/D-Faktor addiert (Rules_Kampf.axt_bonus).
                                          ## [Exe: Regeln::Schlag_Schaden 0x00bc00f0; bestaetigt: Emulation (r13_axe_of_slaughter, 5600 Faelle, R-993)] (R13, K-310)
                                          ## Der Faehigkeitstext „je Kreatur im eigenen Stack" ist
                                          ## damit widerlegt [Daten: Text].
const SCHILDWALL_JE_FELD := 10.0          ## Shield Wall: −10 % erlittener Nahkampfschaden je gelaufenem Feld des Angreifers, max 90 % [Daten: Text; AoH]
const SCHILDWALL_MAX := 90.0
const BEWEGLICHKEIT_JE_FELD := 2          ## Agility: +2 V je gelaufenem Feld bis zum nächsten Zug [Daten: Text; AoH]
const REITERANGRIFF_JE_FELD := 0.2        ## Rider Charge: −20 % Ziel-Verteidigung je Feld, min 0 [AoH]
const HEFTIGE_VERGELTUNG := 1.5           ## Fierce Retaliation ×1,5 [Daten: Text]
const KAMPFRAUSCH_BASIS := 1.5            ## Battle Frenzy ×1,5^k für die k-te Vergeltung seit der letzten eigenen Aktion [AoH]
const FEUERSCHILD_ANTEIL := 0.2           ## Fire Shield: 20 % des Nahkampfschadens zurück als Feuer [AoH]
const MAGMASCHILD_ANTEIL := 0.4           ## Magma Shield: 40 % [AoH]
const REGENERATION_TP := 40               ## Regeneration (Wyvern, Chaos-Hydra): +30–50 TP je Zug [Daten: Text] → Mitte **[Annahme]**
const SENGENDE_AURA_JE := 10              ## Searing Aura: 10 Feuerschaden je Hellmare an angrenzende Feinde zu deren Zugbeginn [AoH]
const SCHRECKENSAURA_MORAL := -3          ## Fright Aura: benachbarte Feinde Moral −3 [Daten: Text]
const TAPFERKEITSAURA_MORAL := 1          ## Aura of Bravery: benachbarte Eigene +1 und mindestens +1 [Daten: Text]
const GRAUEN_MORAL := -1                  ## Horror of the Death: alle Feinde Moral −1 [Daten: Text]
const SCHWAECHUNGSAURA := 3               ## Weakening Aura: Nachbarn beider Seiten A/V −3 (Necropolis/WeakeningAuraOffenceDec 3 [Daten: a2p1 DefaultStats.xdb, Patch 3.1], Grundspiel 2), Moral −1; Untote immun [Daten: Text]
const KOMMANDANT_INITIATIVE := 1.0        ## Presence of Commander: benachbarte Eigene Initiative +1 [Daten: Text]
const KOERPERLOS_CHANCE := 0.5            ## Incorporeal: die Hälfte der Angriffe trifft nicht [Daten: RPGStats Necropolis/ChanceToMissToIncorporeal 0,5]; Serienregel in Rules_Kampf.geht_ins_leere (K-986)
const TOEDLICHER_SCHLAG_CHANCE := 0.25    ## Deadly Strike: 25 %, toetet floor(n/2) des Zielstapels --
                                          ## **abgerundet** und **ersetzend**, und nur wenn der normale
                                          ## Schaden weniger toetet. Die Annahme „aufgerundet" ist
                                          ## widerlegt. [Exe: Regeln::Schlag_Schaden 0x00bc00f0, Zweig
                                          ## ABILITY_DEADLY_STRIKE; bestaetigt: Original 07.10.2026, R-280; bestaetigt: Emulation (r12_deadly_strike, 3 776 Faelle, R-998)] (R12, K-310)
const VERGIFTUNG_ZUEGE := 3.0             ## Poisonous Attack / Venom: 3 Züge des Ziels [AoH]; Dungeon/AssasinPoisonCounter 3 gilt fuer
                                          ## jede Giftkreatur [Exe: Konst::f_00bbd7c0 0x00bbd7c0; bestätigt: Emulation (r48_gift, 2 688 Fälle, R-993)]. Patch 3.1 fuehrt ManticorePoisonCounter 10 (Grundspiel 3)
                                          ## [Daten: a2p1 DefaultStats.xdb] -- nach R48 liest der Code ihn nicht, deshalb bleibt es bei 3 (R-350).
## Gift je Zug = k·Stapelgröße: Assassin 1 [Daten: AssasinPoisonDamagePerPower 1], Mantikor 4
## [Daten: Neutral/ManticorePoisonDamagePerPower 4]; Stalker **[Annahme: 2]**. Die Schluessel sind die aus
## creatures.json -- bis R-350 standen hier "Preserve/Manticore" und "Dungeon/Stalker", die es nicht gibt;
## der Mantikor bekam so die Vorgabe 2.
const GIFT_JE_KREATUR := {"Dungeon/Assassin": 1, "Dungeon/3rd/Stalker": 2, "Neutrals/Manticore": 4}
const GIFT_VORGABE := 2                   ## andere Träger **[Annahme]**
const VENOM_JE_KREATUR := 5               ## Venom (Foul Wyvern): 5·Stapelgröße je Zug [AoH]
const WUNDE_ZUEGE := 2.0                  ## Wound: Speed −40 %, Ini −20 % (Fortress/Wound_SpeedDecrease 0,4, _InitiativeDecrease 0,2 [Daten: a2p1 DefaultStats.xdb, Patch 3.1], Grundspiel 0,5/0,3) für 2 Züge [AoH]
const FEUERMAL_ZUEGE := 2.0               ## Mark of Fire: Feuerschaden ×2 für 2 Züge [AoH]
const FEUERMAL_MULT := 2.0
const EINAESCHERN_KOEFF := 1.5             ## K-993 [Daten: RPGStats Dungeon/IncinerateCoef]
const FLAMMENSCHLAG_KOEFF := 1.2           ## K-993 [Daten: Flamestrike_DamageMultipiler]
const SCHLAF_ZUEGE := 2.0                 ## Sleeping Strike: 2 Züge (Necropolis/SleepingStrike_Duration 2 [Daten: a2p1 DefaultStats.xdb, Patch 3.1], Grundspiel und AoH 3); hier wie Blindheit (Zug entfällt, endet beim Treffer) **[Annahme]**
const BOESER_BLICK_GLUECK := -3           ## Evil Eye: Ziel Glück −3 [Daten: Text]
const SCHWAECHENDER_SCHLAG := -2          ## Weakening Strike: A −2, V −2 je Treffer, bis Kampfende [Daten: Text]
const WARNPFEILE_ATB := -0.2              ## Warding Arrows: ATB −0,2 [AoH]

# ------------------------------------------------- Versetzen und Mana (K-200)
## Wer ein Ziel versetzt, schiebt es genau ein Feld -- Pfotenhieb zur Seite, Harpune heran
## **[Fan-Messung: AoH, 10_kampf.md Zeilen 201 und 414]**.
const PFOTENHIEB_FELDER := 1
const HARPUNE_FELDER := 1
## Angriffssprung (K-630): eine **aktivierte** Faehigkeit (`CombatAbilities.xdb` ABILITY_LEAP -> ActivatedSpell
## SPELL_ABILITY_LEAP) [Daten]. Die Schadensrechnung multipliziert bei Handlung 0x140 (= 320 SPELL_ABILITY_LEAP,
## enums/spell.txt) mit `Base + 1 + Felder x JeFeld`, fuer den Angriff mit den Attack-, fuer die Vergeltung mit den
## Retaliate-Werten [Exe: Regeln::Schaden_AngriffVerteidigung 0x00bc99f0; unbestaetigt]. Werte [Daten: a2p1
## DefaultStats.xdb Inferno/Leap_*, Patch 3.1]: Angriff 0 + 1 + 0,1 je Feld, Vergeltung 2 + 1 + 0 je Feld = **x3** --
## so vergolten 34 Bauern im Original mit 112 = floor(34 x 1,05 x 1,05 x 3) (K-570). Bis K-630 stand hier der Faktor 2
## und der Zuschlag hing an jedem Laufangriff.
const SPRUNG_ANGRIFF_BASIS := 0.0         ## Leap_AttackDamageBonusBase
const SPRUNG_JE_FELD := 0.1               ## Leap_AttackDamageBonusPerPathCell
const SPRUNG_VERGELTUNG_BASIS := 2.0      ## Leap_RetaliateDamageBonusBase (Grundspiel 1, R-350)
const SPRUNG_VERGELTUNG_JE_FELD := 0.0    ## Leap_RetaliateDamageBonusPerPathCell
const SPRUNG_VERGELTUNG := SPRUNG_VERGELTUNG_BASIS + 1.0   ## Faktor ohne Felder: 3
const SPRUNG_WEITE_MIN := 3               ## Leap_JumpDistanceMin
const SPRUNG_WEITE_MAX := 8               ## Leap_JumpDistanceMax
## Nicht verschiebbar, solange der Stapel auf seinem Startfeld steht -- gegen Beschwoerung
## anderer, Pfotenhieb und Harpune **[AoH, 10_kampf.md Zeile 341]**. Traeger in unseren
## Daten: `Dwarf/3rd/StoneDefender` **[Daten: creatures.json]**.
const VERSETZEN_SPERRE := "ABILITY_HOLD_GROUND"

## Mana je Kreatur des Stapels **[Fan-Messung: AoH, 10_kampf.md Zeilen 396 und 397]**, von den Daten gedeckt:
## `Inferno/ManaStealPerWeekPopulation` 4 je Wochenzuwachs (Unhold, Quaelgeist, Scheusal: 16) = 0,25 je Kreatur,
## `SyphonManaCoef` 0,5 davon = 0,125 [Daten: DefaultStats.xdb]. Gerechnet wird **je Stapel** und **aufgerundet**
## [Fan-Messung K-948, 13.10.2026, Original A2C3M4: 77 Unholde stahlen zu Kampfbeginn 20 Mana (19,25), 3 Scheusale
## saugten 1 (0,375)]. Bis K-948 rundete der Port ab, nach I-430 (22.09.2026, h_0730: zwei Stapel zu 7 Unholden stahlen
## 2 Mana) -- aufgerundet wären es 4; der Feindheld hatte dort vermutlich nur 2 Mana, die Messung ist offen.
## Das Scheusal raubt nicht von selbst, es ist eine **aktivierte** Fähigkeit (`AKTIVIERT`, K-948).
const MANARAUB_JE_KREATUR := 0.125       ## Syphon Mana (Quasit)
const MANADIEBSTAHL_JE_KREATUR := 0.25   ## Mana Stealer (Imp), bei Kampfbeginn
const MANAVERNICHTER_JE_KREATUR := 0.25  ## Mana Destroyer (Familiar), erster eigener Zug
## Die Mana-Faehigkeiten, die von selbst wirken, am Heldenmana. `wann`: kampfbeginn | erster_zug.
## `stiehlt` = das Mana wandert zum eigenen Helden, sonst wird es nur zerstoert. `aufrunden`: die Menge je Stapel
## aufgerundet (gemessen beim Unhold, K-948), sonst abgerundet.
##
## K-590: Der Port fuehrt Kreaturenmana (`Rules_Kampf.Stapel.mana`). Mana-Entzug (Schreckgespenst) wirkt am Treffer
## (`Rules_Kampf.mana_entzug`), die Manazufuhr (Druidenaeltester) und seit K-948 das Mana Absaugen (Scheusal) sind
## aktivierte Faehigkeiten (`AKTIVIERT`) -- sie stehen deshalb nicht in dieser Tabelle.
const MANA := {
	"ABILITY_MANA_STEALER": {"wann": "kampfbeginn", "je": MANADIEBSTAHL_JE_KREATUR, "stiehlt": true, "aufrunden": true,
		"quelle": "[Text]"},
	"ABILITY_MANA_DESTROYER": {"wann": "erster_zug", "je": MANAVERNICHTER_JE_KREATUR, "stiehlt": false, "aufrunden": false,
		"quelle": "[Text]"},
}
const PEITSCHE_KRAFT := 3                 ## Whip Strike: Slow/Weakness/Frenzy mit Zauberkraft 3 [AoH]
const BLENDUNG_KRAFT := 8                 ## Blinding Attack: Blind mit Zauberkraft 8 [AoH]
const FLUCH_KRAFT := 3                    ## Cursing/Hexing/Sorrow Strike: Zauberkraft der Kreatur **[Annahme: 3]** (Dauer = Kraft Züge)
const NICHT_LEBEND := ["ABILITY_UNDEAD", "ABILITY_MECHANICAL", "ABILITY_ELEMENTAL"]

# ---------------------------------------------- Verwurzelung und Zorn des Waldes (R47/R57)
## Die Verwurzelung tritt im Dekompilat in **zwei** Gestalten mit verschiedenen Nummern auf:
## als Kreaturenfaehigkeit `ABILITY_ENTANGLING_ROOTS` (0x31) -- die traegt der Treant -- und
## als Effekt `SPELL_ABILITY_ENTANGLING_ROOTS` (172), der auf dem Getroffenen liegt. R57 fragt
## die Faehigkeit, R47 den Effekt; die beiden auseinanderzuhalten ist der Kern der Stelle.
const WURZELN_AB := "ABILITY_ENTANGLING_ROOTS"
const WURZELN_EFFEKT := "Entangling_Roots"
## Zorn des Waldes liegt als Effekt an (`SPELL_ABILITY_RAGE_OF_THE_FOREST`, 0x149) und verneint
## die **Abfrage** der Verwurzelung -- gebaut in `Kampf.Stapel.hat` (R57).
## Nicht zu verwechseln mit `ABILITY_ENRAGED`: das ist die Wut, die im Port als `enraged_bonus`
## waechst, wenn ein eigener Stapel faellt (kampf.gd, K-030) -- ein anderer Mechanismus.
## Traeger beider Kennungen in unseren Daten: `Preserve/3rd/AngerTreant` [Daten: creatures.json].
const ZORN_DES_WALDES_AB := "ABILITY_RAGE_OF_THE_FOREST"
const ZORN_DES_WALDES_EFFEKT := "Rage_of_the_Forest"

# ------------------------------------------------ Beschworene Objekte: die Abfrage (R56)
## Ein beschworenes **Objekt** (Insektenstock, Klingenwall) hat im Original keinen
## Faehigkeitsdatensatz -- die Abfrage antwortet auf genau drei Nummern und sonst immer nein.
## Das Objekt kennt dabei seinen Ursprungszauber selbst; die Faehigkeiten folgen daraus.
## [Exe: CCombatSpawn 0x28c; unbestaetigt] (R56, K-330)
const BESCHWORUNG_IMMER := "ABILITY_MECHANICAL"
const BESCHWORUNG_SONDER := {
	"SummonHive": "ABILITY_IMMUNITY_TO_MAGIC",
	"BladeBarrier": "ABILITY_BLADE_BARRIER",
}

# ------------------------------------------------------------- On-Hit (Angreifer)
## Reihenfolge = Reihenfolge der Auswertung. Felder:
##   chance      "formel" (§8.1) | Zahl (feste Chance) | 1.0 (immer)
##   vor_treffer true = Ziel-TP vor dem Treffer in die Formel (Bash, Warding, Paw)
##   nur_fern / nur_nah
##   nicht_gegen Fähigkeiten, gegen die es nicht wirkt
##   nur_lebende true = nicht gegen Untote/Mechanische/Elementare
##   wirkung     art + Parameter
const TREFFER := {
	"ABILITY_BASH": {"chance": "formel", "vor_treffer": true, "nur_nah": true,
		"nicht_gegen": ["ABILITY_MECHANICAL"], "wirkung": {"art": "bash"},
		"quelle": "§8.3 Bash [AoH]: keine Vergeltung, ATB := 0"},
	"ABILITY_PIERCING_ARROW": {"chance": "formel", "nur_fern": true, "wirkung": {"art": "rueckstoss", "felder": 1},
		"quelle": "[Text]"},
	"ABILITY_CRUSHING_BLOW": {"chance": "formel", "nur_nah": true, "wirkung": {"art": "initiative_null"},
		"quelle": "[Text]"},
	"ABILITY_FLAMEWAVE": {"chance": "formel", "nur_nah": true, "wirkung": {"art": "feuerwoge", "laenge": FEUERWOGE_LAENGE},
		"quelle": "[Text]"},
	"ABILITY_STORMSTRIKE": {"chance": 1.0, "wirkung": {"art": "sturmstreich"},
		"quelle": "[Text]"},
	"ABILITY_PAW_STRIKE": {"chance": "formel", "vor_treffer": true, "nur_nah": true,
		"wirkung": {"art": "pfotenhieb", "felder": PFOTENHIEB_FELDER},
		"quelle": "[Text]"},
	"ABILITY_HARPOON_STRIKE": {"chance": 1.0, "wirkung": {"art": "heranziehen", "felder": HARPUNE_FELDER},
		"quelle": "[Text]"},
	"ABILITY_WARDING_ARROWS": {"chance": "formel", "vor_treffer": true, "nur_fern": true,
		"wirkung": {"art": "atb", "delta": WARNPFEILE_ATB},
		"quelle": "§8.3 Warding Arrows [AoH]: ATB −0,2"},
	# R45 (2): die Zielpruefung lehnt auch Untote, Mechanische und Elementare ab
	# [Exe: Kampf::f_00b817f0 Fall 0xa0; bestätigt: Emulation (r45_zielpruefung, R-993)]
	"ABILITY_FEAR": {"chance": "formel", "nicht_gegen": ["ABILITY_IMMUNITY_TO_MIND_CONTROL", "ABILITY_UNDEAD", "ABILITY_MECHANICAL", "ABILITY_ELEMENTAL"],
		"wirkung": {"art": "furcht"},
		"quelle": "[Text]"},
	"ABILITY_BLINDING_ATTACK": {"chance": "formel", "nicht_gegen": ["ABILITY_IMMUNITY_TO_BLIND", "ABILITY_IMMUNITY_TO_MIND_CONTROL"],
		"wirkung": {"art": "zauber", "id": "Blind", "meisterschaft": 1, "kraft": BLENDUNG_KRAFT},
		"quelle": "§8.3 Blinding Attack [AoH]: Blind mit SP 8, endet beim Treffer"},
	"ABILITY_WHIP_STRIKE": {"chance": "formel",
		"wirkung": {"art": "zufallszauber", "ids": ["Slow", "Weakness", "Berserk"], "meisterschaft": 1, "kraft": PEITSCHE_KRAFT},
		"quelle": "§8.3 Whip Strike [AoH]: Slow, Weakness oder Frenzy mit SP 3"},
	"ABILITY_WOUND": {"chance": "formel",
		"wirkung": {"art": "eigen", "id": "Wound", "name": "Wunde", "dauer": WUNDE_ZUEGE, "positiv": false,
			"mods": {"speed_pct": -40.0, "initiative_pct": -20.0}},
		"quelle": "[Text] % f"},
	"ABILITY_MARK_OF_FIRE": {"chance": "formel",
		"wirkung": {"art": "eigen", "id": "Mark_of_Fire", "name": "Feuermal", "dauer": FEUERMAL_ZUEGE, "positiv": false,
			"mods": {"fire_taken_mult": FEUERMAL_MULT}},
		"quelle": "§8.3 Mark of Fire [AoH]: Feuerschaden ×2 für 2 Züge"},
	"ABILITY_DEADLY_STRIKE": {"chance": TOEDLICHER_SCHLAG_CHANCE,
		"wirkung": {"art": "halbieren"},
		"quelle": "§8.3 Deadly Strike [Daten: Text]: 25 %, tötet die Hälfte"},
	"ABILITY_VORPAL_SWORD": {"chance": 1.0,
		"wirkung": {"art": "extra_tote", "anzahl": 1},
		"quelle": "§8.3 Vorpal Sword [AoH]: jeder Schlag tötet eine Kreatur mehr"},
	"ABILITY_CURSING_ATTACK": {"chance": 1.0,
		"wirkung": {"art": "zauber", "id": "Weakness", "meisterschaft": 2, "kraft": FLUCH_KRAFT},
		"quelle": "§8.3 Cursing Attack [AoH]: Weakness (Advanced), erneuert"},
	"ABILITY_HEXING_ATTACK": {"chance": 1.0,
		"wirkung": {"art": "zufallszauber", "ids": ["Weakness", "Slow", "Sorrow", "Disrupting_Ray"], "meisterschaft": 3, "kraft": FLUCH_KRAFT},
		"quelle": "[Text]"},
	"ABILITY_SORROW_STRIKE": {"chance": 1.0,
		"wirkung": {"art": "zauber", "id": "Sorrow", "meisterschaft": 3, "kraft": FLUCH_KRAFT},
		"quelle": "[Text]"},
	"ABILITY_POISONOUS_ATTACK": {"chance": 1.0, "nur_lebende": true,
		"wirkung": {"art": "gift", "je": "tabelle"},
		"quelle": "§8.3 Poisonous Attack [AoH]: 3 Züge, k·Stapelgröße je Zug"},
	"ABILITY_VENOM": {"chance": 1.0, "nur_lebende": true,
		"wirkung": {"art": "gift", "je": VENOM_JE_KREATUR},
		"quelle": "§8.3 Venom [AoH]: 3 Züge, 5·Stapelgröße je Zug"},
	"ABILITY_WEAKENING_STRIKE": {"chance": 1.0,
		"wirkung": {"art": "eigen", "id": "Weakening_Strike", "name": "Schwächender Schlag", "dauer": INF, "positiv": false,
			"mods": {"attack": float(SCHWAECHENDER_SCHLAG), "defence": float(SCHWAECHENDER_SCHLAG)}},
		"quelle": "[Text]"},
	"ABILITY_EVIL_EYE": {"chance": 1.0,
		"wirkung": {"art": "eigen", "id": "Evil_Eye", "name": "Böser Blick", "dauer": INF, "positiv": false,
			"mods": {"luck": float(BOESER_BLICK_GLUECK)}},
		"quelle": "§4 Evil Eye [Daten: Text]: Ziel Glück −3"},
	"ABILITY_PURGER": {"chance": "formel",
		"wirkung": {"art": "reinigen"},
		"quelle": "[Text]"},
	"ABILITY_SLEEPING_STRIKE": {"chance": "formel", "nur_lebende": true,
		"wirkung": {"art": "eigen", "id": "Sleep", "name": "Schlaf", "dauer": SCHLAF_ZUEGE, "positiv": false,
			"mods": {"blind": true}},
		"quelle": "[Text]"},
	"ABILITY_LIFE_DRAIN": {"chance": 1.0, "nur_lebende": true,
		"wirkung": {"art": "lebensraub", "anteil": 0.5},
		"quelle": "[Text] % d"},
}

# ------------------------------------------------------------- Beim Getroffenwerden (Verteidiger)
const GETROFFEN := {
	"ABILITY_FIRE_SHIELD": {"nur_nah": true, "wirkung": {"art": "feuerschild", "anteil": FEUERSCHILD_ANTEIL},
		"quelle": "§8.3 Fire Shield [AoH]: 20 % des Nahkampfschadens als Feuer zurück"},
	"ABILITY_MAGMA_SHIELD": {"nur_nah": true, "wirkung": {"art": "feuerschild", "anteil": MAGMASCHILD_ANTEIL},
		"quelle": "§8.3 Magma Shield [AoH]: 40 %"},
	"ABILITY_ACID_BLOOD": {"nur_nah": true, "wirkung": {"art": "saeureblut", "koeff": SAEUREBLUT_KOEFF},
		"quelle": "[Text] % d"},
}

# ------------------------------------------------------------- Angriffsmuster (§3.4)
## art: "atem" (Ziel und das Feld dahinter), "front3" (drei Felder vor dem Angreifer), "umkreis"
## (alle Nachbarfelder des Angreifers), "kreuz" (Ziel + 4 orthogonale Nachbarn), "3x3" (um das
## Ziel), "kette" (die drei nächsten Feinde des Ziels), "linie" (Schusslinie bis zum Rand).
## `eigene` = trifft auch eigene Stapel (DamageAll); `koeff` = Schadensanteil der Nebenziele.
## Gesiebt wird in **zwei** Stufen (R34): erst Freund/Feind -- im Original der Zustand der Kreatur
## (Kampf::f_00b57200, vslot +0x4c: 1 = nie, 2 = nur bei gleichem Besitzer, sonst drin, auch eigene Stapel
## [Exe: Kampf::f_00b57200 0x00b57200; bestätigt: Emulation (r34_zielliste, R-993)]), im Port `eigene`
## (bei der Todeswolke abweichend, R34) --, dann die
## einzelnen Ausnahmen aus `nicht_gegen`. `nur_lebende` (Untote, Mechanische **und**
## Elementare in einem) ist dafuer zu grob und steht hier nur noch bei den Trefferfaehigkeiten.
const MUSTER := {
	"ABILITY_FIRE_BREATH": {"art": "atem", "eigene": true, "koeff": 1.0, "fern": false, "quelle": "§3.4 Deep_Dragon_Pattern [Daten]: DamageAll"},
	"ABILITY_ACID_BREATH": {"art": "atem", "eigene": false, "koeff": 1.0, "fern": false, "quelle": "§3.4 AcidBreath [Daten]"},
	"ABILITY_LIQUID_FLAME_BREATH": {"art": "atem", "eigene": false, "koeff": 1.0, "fern": false, "quelle": "§3.4 wie Säurehauch; Feuerwall nicht umgesetzt [Annahme]"},
	"ABILITY_LIGHTNING_BREATH": {"art": "atem", "eigene": false, "koeff": 1.0, "fern": false, "quelle": "[Text]"},
	"ABILITY_RAINBOW_BREATH": {"art": "atem", "eigene": false, "koeff": 1.0, "fern": false, "quelle": "§3.4 Rainbow Breath: 1–5 Felder [AoH] → ein Feld [Annahme]"},
	"ABILITY_THREE_HEADED_ATTACK": {"art": "front3", "eigene": false, "koeff": 1.0, "fern": false, "quelle": "§3.4 Three-headed [Daten]"},
	"ABILITY_SPRAY_ATTACK": {"art": "front3", "eigene": false, "koeff": 1.0, "fern": false, "quelle": "§3.4 SprayAttack [Daten]"},
	"ABILITY_SIX_HEADED_ATTACK": {"art": "umkreis", "eigene": false, "koeff": 1.0, "fern": false, "quelle": "§3.4 SixHeadedAttack [Daten]"},
	"ABILITY_WAR_DANCE": {"art": "umkreis", "eigene": false, "koeff": 0.5, "fern": false, "quelle": "§3.4 War Dance [Daten]: Nebenziele 50 %"},
	# K-530: Form nur aus den Daten (`art` "daten": ohne Datenmuster bleibt es beim Hauptziel).
	"ABILITY_WHIRLWIND": {"art": "daten", "eigene": false, "koeff": 1.0, "fern": false, "quelle": "[Text]"},
	"ABILITY_CRUSHING_BLOW": {"art": "daten", "eigene": false, "koeff": 1.0, "fern": false, "quelle": "[Text]"},
	# K-540: Form, Anteil und Trifft-Eigene aus ChampionCharge.xdb (Rules_Faehigkeiten.faehigkeits_muster).
	"ABILITY_CHAMPION_CHARGE": {"art": "lanze", "eigene": true, "koeff": 0.5, "fern": false, "quelle": "[Text]"},
	"ABILITY_CROSS_ATTACK": {"art": "kreuz", "eigene": false, "koeff": 1.0, "fern": true, "quelle": "§3.4 Fortress/CrossAttack [Daten]"},
	"ABILITY_DEATH_CLOUD": {"art": "3x3", "eigene": false, "koeff": 0.5, "fern": true, "nicht_gegen": ["ABILITY_UNDEAD"], "quelle": "[Text]"},
	"ABILITY_CHAIN_SHOT": {"art": "kette", "eigene": false, "koeff": 0.5, "fern": true, "nicht_gegen": ["ABILITY_DEMONIC"], "quelle": "§3.4 Chain Shot [AoH]: 3 nächste Gegner ×0,5, überspringt Dämonische"},
	"ABILITY_MAGIC_ATTACK": {"art": "linie", "eigene": true, "koeff": 1.0, "fern": true, "quelle": "§3.4 Magic Attack [AoH]: alle auf der Schusslinie, auch eigene"},
}

## K-520: die Angriffsmuster der Kreaturen aus den Spieldaten (`data/angriffsmuster.json`, geschrieben von
## `tools/build_angriffsmuster_json.py` aus `PatternAttack`, a2p1 ueberlagert). Sie gehen vor MUSTER, und zwar
## **je Kreatur**, nicht je Faehigkeit: `trifft_eigene` (DamageAll) und `neben` (DamageToOtherTargetsCoefficient).
## Dieselbe ABILITY_FIRE_BREATH traegt beim Drachen 1,0 und trifft Eigene, beim Feuerspeienden Hoellenhund
## 0,75 und nur Feinde [Daten: a2p1 Inferno/FirebreatherHound.xdb, Patch 3.1; Grundspiel 1]. Smaragd- und
## Golddrache fuehren den Saeurehauch inline mit DamageAll = true [Daten], die Musterdatei AcidBreath.xdb
## (Lavadrache) mit false.
const MUSTER_DATEN_PFAD := "res://data/angriffsmuster.json"
const JsonDatei := preload("res://rules/json_datei.gd")   # T-952: der eine Leser, schreibgeschützt
static var _muster_daten: Dictionary = {}
static var _faehigkeits_muster: Dictionary = {}

static func _muster_laden() -> void:
	if not _muster_daten.is_empty():
		return
	var doc := JsonDatei.woerterbuch(MUSTER_DATEN_PFAD)
	if doc.get("kreaturen") is Dictionary: _muster_daten = doc.kreaturen
	if doc.get("faehigkeiten") is Dictionary: _faehigkeits_muster = doc.faehigkeiten
	if _muster_daten.is_empty(): _muster_daten = {"_fehlt": true}

## Das Datenmuster einer Kreatur ({} = keins).
static func muster_daten(key: String) -> Dictionary:
	_muster_laden()
	var m = _muster_daten.get(key, {})
	return m if m is Dictionary else {}

## K-540: das Muster einer **Faehigkeit** ({} = keins) -- `ChampionChargePattern` (Lange Lanze) und `AcidicHydraPattern`
## (Aetzendes Blut) haengen nicht an einer Kreatur, sondern in DefaultStats; das Werkzeug schreibt sie unter
## `faehigkeiten` in dieselbe Datei, in derselben Form wie `muster_daten` [Daten].
static func faehigkeits_muster(ab: String) -> Dictionary:
	_muster_laden()
	var m = _faehigkeits_muster.get(ab, {})
	return m if m is Dictionary else {}

## Die Zellen eines Datenmusters fuer einen **Nahkampf eines 1-Feld-Angreifers** auf `fa`, Angriffsrichtung `d`
## (K-520). Die Zellen stehen relativ zum Angreifer, x in Angriffsrichtung. Gewaehlt wird die Variante, deren
## AngleRotateTo der Richtung entspricht (0, 45 … 315); ein Muster mit nur einer Variante (Ring des
## Kampftaenzers) gilt in jede Richtung. Die Muster der 1-Feld-Kreaturen sind zur Angriffsachse symmetrisch,
## deshalb spielt die Lage der y-Achse keine Rolle. Leer = nicht anwendbar. Grosse Angreifer: muster_zellen_gross (K-530).
static func muster_zellen(md: Dictionary, fa: Vector2i, d: Vector2i) -> Array:
	var varianten := Array(md.get("varianten", []))
	var wahl: Dictionary = {}
	if varianten.size() == 1:
		wahl = varianten[0]
	elif d != Vector2i.ZERO and not bool(md.get("zum_ziel_drehen", false)):
		var winkel := posmod(int(round(rad_to_deg(atan2(float(d.y), float(d.x))))), 360)
		for v in varianten:
			if int(v.get("winkel", -1)) == winkel:
				wahl = v
				break
	var aus: Array = []
	for z in wahl.get("zellen", []):
		aus.append(fa + Vector2i(int(z[0]), int(z[1])))
	return aus

## K-530: Die Zellen eines Datenmusters fuer einen **2x2-Angreifer** (`feld` = seine Ecke mit kleinstem x und y, wie
## Rules_Kampf.Stapel.felder). Bezugspunkt (0, 0) der Musterzellen ist die Ecke mit dem **groessten** x und y: Der Ring
## der Chaoshydra -- zwoelf Zellen um x, y in {-1, 0} -- umschliesst genau den Block, den die Kreatur dann belegt
## [Daten: angriffsmuster.json Dungeon/Chaos_Hydra, ebenso Dungeon/3rd/AcidicHydra]. Die Achsen wie bei K-520: Zelle
## (dx, dy) -> Feld + (dx, dy), Winkel aus atan2(dy, dx). Die Varianten sind unter Spiegelung an der Angriffsachse
## geschlossen (Winkel t <-> -t, Hydra und Schwerterwirbel), eine umgekehrte y-Achse aenderte deshalb nichts.
## Welche Variante:
##   - eine einzige (Ring) gilt immer;
##   - RotateToMainTarget (`zum_ziel_drehen`): die erste in der Reihenfolge der Daten, die ein Feld des Hauptziels
##     enthaelt [Annahme] -- Drachenatem, Blutaugenstrahl, Zermalmender Schlag;
##   - sonst AngleRotateTo: die Variante, deren Winkel dem Winkel von der Mitte des Angreifers zur Mitte des Ziels am
##     naechsten liegt, bei Gleichstand die erste [Annahme]. Einen Winkel zwischen zwei Stapeln bildet das Original
##     als atan2 ihrer Positionsdifferenz [Exe: Regeln::Schlag_Muster 0x00bc92a0; unbestaetigt]; dass die Musterwahl
##     ihn so nutzt, ist nicht gelesen -- Hydra und Schwerterwirbel.
## Leer, wenn keine Variante passt.
static func muster_zellen_gross(md: Dictionary, feld: Vector2i, groesse: int, ziel_felder: Array) -> Array:
	var varianten := Array(md.get("varianten", []))
	if varianten.is_empty() or ziel_felder.is_empty():
		return []
	var ursprung := feld + Vector2i(groesse - 1, groesse - 1)
	var wahl: Dictionary = {}
	if varianten.size() == 1:
		wahl = varianten[0]
	elif bool(md.get("zum_ziel_drehen", false)):
		for v in varianten:
			for z in v.get("zellen", []):
				if ziel_felder.has(ursprung + Vector2i(int(z[0]), int(z[1]))):
					wahl = v
					break
			if not wahl.is_empty():
				break
	else:
		var mitte_a := Vector2(feld) + Vector2(groesse - 1, groesse - 1) * 0.5
		var mitte_z := Vector2.ZERO
		for c in ziel_felder:
			mitte_z += Vector2(c)
		mitte_z /= float(ziel_felder.size())
		var winkel := rad_to_deg(atan2(mitte_z.y - mitte_a.y, mitte_z.x - mitte_a.x))
		var beste := INF
		for v in varianten:
			var diff := absf(fposmod(float(v.get("winkel", 0)) - winkel + 180.0, 360.0) - 180.0)
			if diff < beste - 0.001:
				beste = diff
				wahl = v
	var aus: Array = []
	for z in wahl.get("zellen", []):
		aus.append(ursprung + Vector2i(int(z[0]), int(z[1])))
	return aus

# ------------------------------------------------------------- K-540: die übrigen Fähigkeiten, Zahlen
## Präziser Schuss (Scharfschütze): unter 3 Feldern zählt die Verteidigung des Ziels nicht
## [Daten: DefaultStats Haven/PreciseShotRange 3; Text „weniger als 3 Felder bis zum Ziel“].
const PRAEZISER_SCHUSS_REICHWEITE := 3
## Kraftpfeil (Arkaner Schütze): Schüsse ignorieren 50 % der Verteidigung [Daten: Sylvan/PiercingArrowCoef 0,5; Text].
const KRAFTPFEIL_KOEFF := 0.5
## Tobsucht (Knochenbrecher): erleidet er Schaden, +5 Angriff und +2 Initiative für 2 Zeiteinheiten
## [Daten: Fortress/BattleRage_AttackBonus 5, _InitiativeBonus 2, _EffectDuration 2; Text].
const TOBSUCHT_EFFEKT := "Battle_Rage"
const TOBSUCHT_ANGRIFF := 5.0
const TOBSUCHT_INITIATIVE := 2.0
const TOBSUCHT_DAUER := 2.0
## Verwundbarkeitsauren (Elementargargoyle): 50 % mehr Schaden durch Zauber des Elements, für ihn und alle angrenzenden
## Einheiten, auch die eigenen [Daten: Academy/VulnerabilityDamageCoef 1,5; Text]. Eis ist im Port das Element WATER.
const VERWUNDBARKEITSAUREN := {"ABILITY_AURA_OF_FIRE_VULNERABILITY": "FIRE", "ABILITY_AURA_OF_ICE_VULNERABILITY": "WATER",
	"ABILITY_AURA_OF_LIGHTNING_VULNERABILITY": "AIR"}
const VERWUNDBARKEITSAURA_MULT := 1.5
## Energiekanal (Erzmagier): steht er in der Armee, kosten alle Zauber des Helden 25 % weniger [Daten: Text].
const ENERGIEKANAL_MULT := 0.75
## Verzauberte Rüstung (Magnetgolem): Zauber mit magischem Schaden heilen die Hälfte, mit Auferstehung
## [Daten: Academy/EnchantedObsidian_DamageToHealCoef 0,5; Text]; physische Zauber (Rules_Magic.PHYSICAL) treffen.
const OBSIDIAN_HEILANTEIL := 0.5
## Destruktiv-Magnet (Magnetgolem): je Wochenwachstum im Stapel 5 % des Flächenzauberschadens der eigenen Einheiten
## [Daten: Academy/MagicMagnetism_DamageRedirectPercentPerWeeklyGrowth 5]; nicht bei Armageddon [Daten: Text].
const MAGNETISMUS_PCT_JE_WACHSTUM := 5.0
## Kind des Lichts (Lichteinhorn): jeder Lichtzauber ohne Schaden wirkt auch auf es, mindestens Meisterlich
## [Daten: Sylvan/BondOfLight_MinDuplicatedEffectMastery 3; Text].
const KIND_DES_LICHTS_MEISTERSCHAFT := 3
## Magie Dämpfen (Kampfmagier): schützt die benachbarten eigenen Einheiten vor Fernangriffen von Magiern [Daten: Text].
## „Magier“ = Schützen mit Magischem Angriff (Magier, Erzmagier, Kampfmagier) [Annahme].
const MAGIE_DAEMPFEN_MAGIER := "ABILITY_MAGIC_ATTACK"
## Lange Lanze (Lanzenreiter): erst wenn er vor dem Angriff mehr als zwei Felder zieht [Daten: Haven/ChampionChargeMinimalDistance 2;
## Text „mehr als zwei Felder weit“]. Ob das Original mit >= oder > vergleicht, ist nicht gelesen; der Text entscheidet
## fuer > [Annahme]. Die Zelle hinter dem Ziel und die 50 % stehen im Muster ChampionCharge.xdb [Daten].
const LANGE_LANZE_MINDESTWEG := 2
## Feuerwoge (Flammenfürst): eine Woge über fünf Reihen [Daten: Fortress/FlameWave_WaveLength 5; ProcFactor 2 in a2p1,
## im Grundspiel FlameWave_ChanceCoef 1], als Kegel: Reihe n ist 2n−1 Felder breit, 9 in der fünften, und ein Feind in
## Reihe n bekommt 1/n des Schadens [Fan-Messung: AoH, 10_kampf §3.4 „Kegel 5 Felder lang, 9 breit; Reihe n erhält D/n“].
## Reihe 1 ist das Hauptziel, das den Schlag schon hat; nur Feinde [Daten: Text „allen Feinden“]. Den „Zufallsradius um
## die Zielrichtung“ aus dem Spieltext bildet der Port nicht ab [Annahme: fester Kegel].
const FEUERWOGE_LAENGE := 5
## Sturmstreich (Thane, Donnerthane): Blitzschaden in Höhe des Schlagschadens auf das Ziel, dann Sprung auf einen
## angrenzenden Feind, bis die Kette abreisst [Daten: Text]. Physischer Schaden ohne Immunitäts- oder Magieschutzprüfung,
## auch Luftimmune nehmen ihn (K-988) [Exe: Kampf::f_00bc3750, Schaden_Abschluss 0x00bca100; R125]. Jedes Glied bekommt im
## Port denselben Betrag; das Original rechnet je Glied Angriff gegen dessen Verteidigung aus demselben Grundwurf (R122) --
## so tut es der Sturmblitz (K-993), der Sturmstreich noch nicht.
## Ätzendes Blut (Säurehydra): im Nahkampf getroffen, Säure über vier Felder zum Angreifer hin, 25 % des normalen Schadens
## der Hydra auf jeden darauf [Daten: Text „25% des normalen Schadens“; Muster AcidBlood.xdb mit DamageAll].
const SAEUREBLUT_KOEFF := 0.25
## Rudeljäger (Wolf): greift ein Wolf an, greifen „alle anderen Einheiten dieser Kreatur“ mit an, „die dazu in der Lage
## sind“ [Daten: Text] -- alle Wolfsstapel, die das Ziel erreichen können, und zwar bevor es vergilt [Fan-Messung: AoH,
## 10_kampf §3.3]. Sie ziehen dazu an das Ziel; blind oder im Schlaf können sie nicht; vergolten wird ihnen nicht, und
## die Aktion kostet sie nichts [Annahme].
## Echsenbiss (Echsenritter, Echsenhusar): greift ein eigener Stapel einen Feind an, der an die Echse grenzt, beißt sie
## mit dem halben regulären Schaden zu [Daten: Text]; einmal je Angriff, auch bei Schüssen, ohne Vergeltung [Annahme].
const ECHSENBISS_KOEFF := 0.5
## Verspotten (Ork-Kriegshetzer): mit der Chance nach §8.1 und ProcFactor 1,2 [Daten: Stronghold/Taunt_ProcFactor 1,2]
## lenkt er einen Angriff auf einen angrenzenden eigenen Stapel auf sich [Daten: Text]. Im Nahkampf nur, wenn auch der
## Angreifer an ihn grenzt, Schüsse immer; das Stärkeverhältnis ist Kriegshetzer gegen Angreifer [Annahme].
## Manövrieren (Zentaur): im Nahkampf verwundet, weicht er auf das nächste freie Feld seiner Reichweite aus, das nicht an
## den Angreifer grenzt, und schießt von dort mit dem halben Schaden [Daten: Text]. Im Port ist das seine Vergeltung: es
## verbraucht sie und einen Schuss; ohne solches Feld oder ohne Munition vergilt er wie sonst [Annahme].
const MANOEVER_KOEFF := 0.5
## Husarenangriff (Echsenhusar): auf dem Weg zum Hauptziel je ein Schlag gegen jeden Feind am Weg, 25 %, ohne Gegenwehr;
## die letzten Wegpunkte zählen nicht [Daten: Dungeon/RideByAttack_DamageCoef 0,25, RideByAttack_LastPointsToExclude 1;
## Text].
const HUSAR_KOEFF := 0.25
const HUSAR_LETZTE_OHNE := 1
## Heulen (Wolf): einmal je Kampf „eine Einheit derselben Stärke“ [Daten: Text], automatisch beim ersten Angriff
## [Fan-Messung: AoH, 10_kampf §8; Daten: ActivatedSpell SPELL_NONE in CombatAbilities.xdb, also nichts zum Anklicken].
## Im Port ein gerufener Wolfsstapel derselben Anzahl am nächsten freien Feld, vor dem Schlag; seine Leiste beginnt
## zufällig bis 0,5 [Daten: Neutral/HowlMaxATBValueAtStart 0,5; Annahme: zufällig].
const HEULEN_ATB_MAX := 0.5

# ------------------------------------------------------------- Zusatzschläge (§3.3)
## bedingung: "immer" | "getoetet" (eine Kreatur des Ziels fiel) | "formel" (Wurf nach §8.1).
## `nicht_blind` und `nicht_bei_effekt` sind Sperren am **Angreifer**: der Code prueft sie,
## bevor er die zweite Aktion ueberhaupt ausloest (R47).
const ZUSATZ := {
	"ABILITY_DOUBLE_ATTACK": {"fern": false, "bedingung": "immer", "r8": true, "quelle": "[Text]"},
	"ABILITY_ELVES_DOUBLE_SHOT": {"fern": true, "bedingung": "immer", "r8": true, "quelle": "[Text]"},
	"ABILITY_DOUBLE_SHOT": {"fern": true, "bedingung": "immer", "r8": true, "quelle": "[Text]"},
	"ABILITY_CLEAVE": {"fern": false, "bedingung": "getoetet", "quelle": "[Text]"},
	"ABILITY_BRUTALITY": {"fern": false, "bedingung": "formel", "quelle": "§3.3 Brutality [Daten: Text]: Chance [unbekannt] → Formel [Annahme]"},
	# K-923: ABILITY_STRIKE_AND_RETURN steht hier nicht mehr. K-330 las die "zweite Angriffsaktion" aus R47 als zweiten
	# Schlag; das Original schlaegt einmal und kehrt zurueck [Daten: Text "kehrt nach dem Angriff zurueck"; Messung am
	# Original k969_20261010_141838 Fall 2: 10 Blutfurien toeten je Zug 2-3 Fusssoldaten, ein zweiter Schlag ergaebe
	# mindestens 5]. Die zweite Aktion ist die Rueckkehr selbst, mit denselben Sperren (blind, verwurzelt) --
	# Rules_Kampf.nahkampf [Annahme: Deutung von R47].
}


# ------------------------------------------- Schlagzahl aus einem Effekt (R8, K-320)
## Die Rune des Berserkers gibt **+1 Nahkampfschlag** -- und zwar als **Effekt**, nicht als
## Faehigkeit; deshalb eine eigene Tabelle neben `ZUSATZ`. Beim Schiessen zaehlt sie nicht.
## [Exe: Regeln::Angriffszahl 0x00b6dce0 (Slot 112); bestaetigt: Emulation (r8_angriffszahl, 1600 Faelle, R-998)]
const SCHLAG_EFFEKTE := {
	"Berserker": {"fern": false, "quelle": "[Text]"},
}

# ------------------------------------------------- Vergeltung: Kennungen (R4, K-320)
## Rune der Kampfeswut am Angreifer nimmt dem Ziel die Vergeltung (R4 Punkt 2).
## Die Rune heisst im Port `RUNE_BATTLE_RAGE` und legt den Effekt `Kampfeswut` an
## `[Daten: Rules_Rassen.RUNEN]`; der Befund nennt sie `SPELL_RUNE_OF_BATTLERAGE` (255).
const RUNE_KAMPFESWUT_EFFEKT := "Kampfeswut"
## Berserkerwut (`SPELL_ABILITY_BERSERKER_RAGE`, 245) ist **keins** der drei aehnlich
## klingenden Dinge im Port: nicht die Blutrage der Bastion (`rage_stufe`, K-060/K-350),
## nicht die Zwergenrune `Berserker`, nicht der Gedankenkontrollzauber `Berserk`. Sie
## bekommt deshalb eine eigene Kennung; heute legt sie kein Weg an, der Zweig ist benannt
## und wirkungslos. R4 Punkt 8 und R19 Schritt 8 fragen sie.
const BERSERKERWUT_EFFEKT := "Berserker_Rage"
## Angriffsarten, gegen die es keine Vergeltung gibt (R4 Punkte 3, 4 und 10). Im Original
## sind es Zaubernummern der Angriffsart; im Port die Kennung der ausloesenden Faehigkeit.
## K-993: der Nahkampf reicht `_angriffsart` durch -- heute nennt nur Einäschern eine Art; Sturmblitz und Flammenschlag
## greifen gar nicht an (keine Vergeltung ohne Angriff) [Exe: R122].
const KEINE_VERGELTUNG_ARTEN := [
	"ABILITY_SCATTER_SHOT",        ## 158, "COMBAT_NO_RETALIATE"
	"ABILITY_FROST_BREATH",        ## 184
	"ABILITY_STORMBOLT",           ## 247, "COMBAT_NO_ENEMY_RETALIATE"
	"ABILITY_INCINERATE",          ## 322
	"ABILITY_FLAMESTRIKE",         ## 345
	"ABILITY_BATTLE_DIVE_FINISH",  ## 155
]

# ==================================================== Aktivierte Fähigkeiten (§8.4, K-190)
## Sie kosten die **Aktion** (`atb.end_action(c, "normal")`), brauchen meist ein Ziel und sind
## im Original als `ActivatedSpell` in `CombatAbilities.xdb` geführt. Der Träger nennt sie
## zusätzlich als `KnownSpells` mit Meisterschaft -- **immer `MASTERY_ADVANCED`**, wo überhaupt
## ein Eintrag steht (24 von 40 Trägern haben `KnownSpells: ""`) **[Daten: creatures.json;
## 10_kampf.md Zeile 300]**. Deshalb eine einzige Spalte für alle:
const AKTIVIERT_MEISTERSCHAFT := 2        ## Advanced = Spalte 2 von 0..3 (`Rules_Magic.value`)

## --- Zahlen aus `DefaultStats.xdb/combat/Creatures/**` **[Daten: RPGStats.json]**.
## Das ist derselbe Knoten, aus dem `scripts/h5_rassen.py` schon die Rassenzahlen zieht; hier
## stehen sie als Konstanten, weil `data/` und `scripts/` anderen Aufgaben gehören (K-190).
const STURZFLUG_ANTEIL := 0.75            ## Haven/PackDive_DamageMultiplier (im Patch aus Haven/renegates herausgezogen, Wert gleich)
const STURZFLUG_VERZUG := 1               ## PackDive_DelayBeforAttack: ein Zug abwesend
const STURZFLUG_MINDESTZAHL := 5          ## nur ab 5 Kreaturen **[AoH]**, nicht in den Daten
const REPARIEREN_JE_KREATUR := 5          ## Academy/GremlinRepairPowerPreCreature
const SABOTAGE_KOEFF := 10.0              ## Academy/SabotageCoef: 10 [Daten: a2p1 DefaultStats.xdb, Patch 3.1], Grundspiel 5 (R-350)
const WIRBELWIND_RUNDEN := 3.0            ## Academy/Dash_Duration
const WIRBELWIND_INI_FAKTOR := 2.0        ## Academy/Dash_InitiativeFactor
const STURM_JE_KREATUR := 10.0            ## Academy/CallStorm_DamagePerCreature
const STURM_RUNDEN := 3.0                 ## Academy/CallStorm_DurationInRounds
const STURM_SCHUSSMALUS_JE := 0.01        ## Academy/CallStorm_ShootPenaltyPerCreature
const STURM_SCHUSSMALUS_MAX := 0.9        ## Academy/CallStorm_MaxShootPenalty
const UNSICHTBAR_RUNDEN := 3.0            ## Dungeon/Invisibility_DurationInRounds
const BAERENGEBRUELL_RUNDEN := 2.0        ## Fortress/BearRoar_EffectDuration
const BAERENGEBRUELL_TP_ANTEIL := 0.1     ## Fortress/BearRoar_HealthBonus
const BAERENGEBRUELL_MORAL := 1           ## Fortress/BearRoar_MoraleBonus
const BAERENGEBRUELL_KLEIN_MULT := 2.0    ## Fortress/BearRoar_SmallCreaturesChanceMult
const TODESKLAGE_KONST := 10.0            ## Necropolis/DeathWailDamageConst
const TODESKLAGE_KOEFF := 2.0             ## Necropolis/DeathWailDamageCoef: 2 [Daten: a2p1 DefaultStats.xdb, Patch 3.1], Grundspiel 1 (R-350)
const TODESKLAGE_REICHWEITE := 3          ## Necropolis/DeathWailRange
const TODESKLAGE_TEILER := 2.0            ## Necropolis/DeathWailDamageArgument: je Feld Abstand geteilt (100/50/25 %) [Exe: R135, Konst::f_00d61830 0x00d61830; Formel bestätigt: Emulation (r135_todesklage, 4855 Fälle, R-993)]
## K-590: Mana-Entzug -- „1 Manapunkt pro Kreatur in der Gruppe“ **[Daten: Text Mana_Drain/Long_Description]**.
const MANA_ENTZUG_JE_KREATUR := 1
const MAGIE_VERDERBEN_MANA := 2.0         ## Stronghold/DefileMagicManaCoef
const MAGIE_VERDERBEN_KRAFT := 0.5        ## Stronghold/DefileMagicSpellPowerCoef
const HAEUPTLINGSORDER_SCHADEN := 1.0     ## Stronghold/OrderOfTheChiefDamageCoef
const HAEUPTLINGSORDER_INI := 1.0         ## Stronghold/OrderOfTheChiefInitiativeCoef
const HAEUPTLINGSORDER_INI_MAX := 60.0    ## Stronghold/OrderOfTheChiefInitiativeMax (Hundertstel ATB)
const GOBLIN_OPFERN_MANA_JE_TP := 2.0     ## Stronghold/SacrificeGoblin_ManaRestorePerHP
const GOBLIN_OPFERN_MAX := 5              ## Stronghold/SacrificeGoblinMaxTimesStacked
const GOBLIN_OPFERN_REICHWEITE := 1       ## Stronghold/SacrificeGoblinRange
const AASFRESSER_ANTEIL := 0.2            ## Stronghold/ScavengerCoef
const VERSCHLINGEN_REICHWEITE := 1        ## Stronghold/SwallowGoblinRange
const SYMBIOSE_ZIEL := "CREATURE_TREANT"  ## Sylvan/TreeanUnionTargetBaseCreature

## --- Zahlen aus `data/Spell.json`, Spalte Advanced **[Daten: Spell.json]**.
## `Base` und `PerPower` je Meisterschaft; nur diese drei Einträge tragen echte Werte, alles
## andere ist dort der Vorgabewert `(1, 1)` -- er steht **109 mal** in der Datei und bedeutet
## nichts. Die Staffel 11/14/17/20 bei *Goblins opfern* und *Fallen legen* ist die Staffel des
## Blitzstrahls und des Feuerballs (vier Treffer in 504 Einträgen) und damit eine **kopierte
## Vorlage**, keine Fähigkeitszahl -- deshalb steht sie hier nicht (K-190).
const EXPLOSION_BASIS := 9.0              ## Inferno/Explosion damage[2] = (9, 9)
const EXPLOSION_JE_KRAFT := 9.0
const BLITZE_JE_KRAFT := 30.0             ## Academy/CallLightning damage[2] = (0, 30)

## --- Zahlen ohne Datenfundstelle **[Fan-Messung: AoH, 10_kampf.md §8.4]**
const STREUFEUER_ANTEIL := 0.5            ## Scatter Shot: 3x3, alle 50 %
const HANDAUFLEGEN_EINSAETZE := 1
const FOLTERMEISTER_JE_TP := 120          ## Summon Balor: je Balor 120 TP des gefallenen Stapels
const FOLTERMEISTER_JE_RUFER := 2         ## bis zu 2 Balors je Erzteufel
const SYMBIOSE_TP_JE_DRYADE := 4          ## Treant Union: +4 TP je Dryade am Treant
const SYMBIOSE_TP_JE_TREANT := 20         ## und +20 TP je Ziel-Treant an den Dryaden

## Die aktivierten Fähigkeiten als Daten. Felder:
##   name        deutscher Spieltext **[Daten: texts.zip]** -- nicht erfunden
##   ziel        "feind" | "eigener" | "eigener_toter" | "beliebig" | "feld" | "selbst"
##               (aus `Target`/`CanSelectDead` in `Spell.json` **[Daten]**)
##   ziel_kreatur  optional: nur Stapel dieser Kreaturenart taugen als Ziel -- Teilwort der Kennung, z. B. "GOBLIN"
##               **[Daten-Text]** (K-450); `Rules_Kampf.ziel_erlaubt` und die Kampf-KI halten sich daran
##   einsaetze   Einsätze je Kampf; 0 = unbegrenzt
##   flaeche     "" | "ring" (Achterring ohne Zielfeld) | "3x3" | "radius" | "streifen"
##               **[Exe: R33, Kampf::f_00b7be30; ""/ring/3x3 bestaetigt: Emulation (r33_flaechenzauber_felder, R-993); streifen/radius unbestaetigt -- streifen weicht vom Original ab, siehe R33-Nachtrag]**
##   wirkung     art + Parameter; `art` "offen" heißt: im Port (noch) nicht abbildbar, mit Grund
##   quelle      Wortlaut der Herkunft
##
## **Nicht in dieser Tabelle**, obwohl §8.4 sie nennt: Harpunenangriff, Angriffssprung, Furcht,
## Manaraub/-diebstahl/-vernichter und Beschwörung anderer -- die stehen schon in `TREFFER`,
## `MANA` bzw. als `Rules_Kampf.beschwoerung_anderer` (K-030, K-200), und ein zweiter Eintrag
## würde sie doppelt auslösen.
const AKTIVIERT := {
	# K-996: Berserkerwut -- aktiviert, keine Kosten, gilt bis Kampfende (Stufe 2 fest im Code); danach greift der Stapel
	# sofort das nächste erreichbare Ziel an: erst Feinde, dann eigene, sonst verteidigt er [Exe: Regeln::Kampf_Aktionen
	# 0x00b77250 Fall 0xf5, FUN_00d4c840 -> FUN_00d4de00/FUN_00d4d010; Daten-Text: Berserker_Rage_desc; Stufe 2 und Dauer 0x7ffffffe bestätigt: Emulation (Weg Slot 0x25c -> FUN_00b60c90 -> FUN_00c79650, r118_berserkerwut, R-993; FUN_00b57c00 statisch), Zielwahl FUN_00d4d010 bestätigt: Emulation, Filter/Schuss/Verteidigen unbestätigt].
	"ABILITY_BERSERKER_RAGE": {"name": "Berserkerwut", "ziel": "selbst", "einsaetze": 0, "flaeche": "",
		"wirkung": {"art": "berserkerwut"},
		"quelle": "[Text]"},
	"ABILITY_SCATTER_SHOT": {"name": "Streufeuer", "ziel": "feind", "einsaetze": 0, "flaeche": "3x3",
		"wirkung": {"art": "streuschuss", "anteil": STREUFEUER_ANTEIL},
		"quelle": "[Text]"},
	"ABILITY_BATTLE_DIVE": {"name": "Sturzangriff", "ziel": "feld", "einsaetze": 0, "flaeche": "",
		"wirkung": {"art": "sturzangriff", "mult": 2.0},
		"quelle": "[Text]"},
	"ABILITY_PACK_DIVE": {"name": "Sturzflug", "ziel": "feld", "einsaetze": 1, "flaeche": "streifen",
		"wirkung": {"art": "sturzangriff", "mult": STURZFLUG_ANTEIL, "verzug": STURZFLUG_VERZUG,
			"mindestzahl": STURZFLUG_MINDESTZAHL},
		"quelle": "[Text]"},
	"ABILITY_LAY_HANDS": {"name": "Handauflegen", "ziel": "eigener", "einsaetze": HANDAUFLEGEN_EINSAETZE, "flaeche": "",
		"wirkung": {"art": "heilen_voll", "erwecken": false},
		"quelle": "[Text]"},
	"ABILITY_RESURRECT_ALLIES": {"name": "Verbündete Wiederbeleben", "ziel": "eigener_toter", "einsaetze": 1, "flaeche": "",
		"wirkung": {"art": "erwecken_stapel", "tp_je_kreatur": 100},
		"quelle": "[Text]"},
	"ABILITY_EXPLOSION": {"name": "Explosion", "ziel": "selbst", "einsaetze": 0, "flaeche": "ring",
		"wirkung": {"art": "flaechenschaden", "basis": EXPLOSION_BASIS, "je_kraft": EXPLOSION_JE_KRAFT,
			"element": "FIRE"},
		"quelle": "[Text]"},
	"ABILITY_BALOR_SUMMONIG": {"name": "Foltermeister Herbeirufen", "ziel": "eigener_toter", "einsaetze": 1, "flaeche": "",
		"wirkung": {"art": "beschwoeren", "kreatur": "Inferno/Balor", "je_rufer": FOLTERMEISTER_JE_RUFER,
			"tp_je_stueck": FOLTERMEISTER_JE_TP},
		"quelle": "[Text]"},
	"ABILITY_SEDUCE": {"name": "Verführung", "ziel": "feind", "einsaetze": 1, "flaeche": "",
		"wirkung": {"art": "verfuehrung"},     # K-976: eigene Regel (R136)
		"quelle": "[Text]"},
	"ABILITY_DEATH_WAIL": {"name": "Todesklage", "ziel": "selbst", "einsaetze": 0, "flaeche": "radius",
		"wirkung": {"art": "flaechenschaden", "konst": TODESKLAGE_KONST, "koeff": TODESKLAGE_KOEFF,
			"radius": TODESKLAGE_REICHWEITE, "je_moral": true, "nur_lebende": true, "abstandsstaffel": true},
		"quelle": "[Text]"},
	"ABILITY_AMMO_STEAL": {"name": "Munition Stehlen", "ziel": "feind", "einsaetze": 0, "flaeche": "",
		"wirkung": {"art": "munition_stehlen"},
		"quelle": "[Text]"},
	"ABILITY_REPAIR": {"name": "Reparieren", "ziel": "eigener", "einsaetze": 1, "flaeche": "",
		"wirkung": {"art": "heilen_je", "je_kreatur": REPARIEREN_JE_KREATUR, "erwecken": true,
			"nur_mechanisch": true},
		"quelle": "[Text]"},
	"ABILITY_SABOTAGE": {"name": "Sabotage", "ziel": "feind", "einsaetze": 0, "flaeche": "",
		"wirkung": {"art": "aussetzen", "koeff": SABOTAGE_KOEFF, "nur_mechanisch": true},
		"quelle": "[Text]"},
	"ABILITY_RANDOM_CASTER": {"name": "Willkürliches Zaubern (Dunkelmagie)", "ziel": "feind", "einsaetze": 3, "flaeche": "",
		# K-976: Liste nach der EXE (Kampf::f_00b87b90; R136; bestätigt: Emulation (r136_verfuehrung, 358 Fälle, R-993), Original hängt bei _BLESS Licht vor Dunkel an) -- ohne Kummer, mit Seuche und Vergesslichkeit; Kraft = Zauberkraft der Kreatur
		"wirkung": {"art": "zufallszauber", "ids": ["Curse", "Slow", "Disrupting_Ray", "Plague", "Weakness", "Forgetfulness"],
			"meisterschaft": AKTIVIERT_MEISTERSCHAFT, "kraft": -1},
		"quelle": "[Text]"},
	"ABILITY_RANDOM_CASTER_BLESS": {"name": "Willkürliches Zaubern (Dunkel- oder Lichtmagie)", "ziel": "beliebig", "einsaetze": 3, "flaeche": "",
		"wirkung": {"art": "zufallszauber", "ids": ["Curse", "Slow", "Disrupting_Ray", "Plague", "Weakness", "Forgetfulness",
			"Bless", "Haste", "StoneSkin", "Dispel", "Bloodlust", "Deflect_Arrows"],
			"meisterschaft": AKTIVIERT_MEISTERSCHAFT, "kraft": -1},
		"quelle": "[Text]"},
	# K-994: Glücksrad -- Wurf 1..3 gleichverteilt, gegen Fremde negativ; Glück des Ziels ± so viel (Summe ±5), Dauer =
	# Zauberkraft der Kreatur in Runden, neu gewirkt ersetzt [Exe: Kampf_Aktionen Fall 0x14c, Effektstaerke_Hilfe
	# 0x00bd0b70, Konst::f_00d534a0; Logbuch R121; bestätigt: Emulation (r121_gluecksrad, alle 96 Vorzeichenfälle, R-993);
	# Plus nur ohne Fremdsteuerung mit Lenker = Eigner, Annahme]; drei Einsätze [Daten: DjinnVizier SpellPoints1 3].
	# K-993: Einäschern (Roter Drache) -- aktiviert, beliebig oft, nur gegen ein angrenzendes Ziel: ein Nahkampf ohne
	# Bewegung mit Angriffsart 322 (keine Vergeltung, kein Atem), Schaden ×IncinerateCoef [Exe: Kampf_Aktionen Fall 0x142,
	# Kampf::f_00b817f0, Schaden_AngriffVerteidigung 0x00bc99f0, Schlag_Werte_A 0x00bc7870; Logbuch R122; Abstand und Faktor (Felder 0, ohne Held/Effekte) bestätigt: Emulation (r122_einaeschern, R-993), Atemmuster unbestätigt].
	"ABILITY_INCINERATE": {"name": "Einäschern", "ziel": "feind", "einsaetze": 0, "flaeche": "",
		"wirkung": {"art": "einaeschern", "koeff": EINAESCHERN_KOEFF},
		"quelle": "[Exe: R122; Daten: RPGStats Dungeon/IncinerateCoef 1,5]"},
	# K-993: Flammenschlag (Flammenfürst) -- einmal je Kampf [Daten: SpellPoints1 1], beliebiges Ziel ohne Bewegung und
	# ohne Vergeltung: Grundschaden ×Flamestrike_DamageMultipiler, ohne Glück, danach immer das Feuermal
	# [Exe: Kampf_Aktionen 0xb7abd8, Konst::f_00bbb0a0, FUN_00d5f000; R122; Ladung > 0 und Faktor 0x159 bestätigt: Emulation (r122_einaeschern, Kampf::f_00bbb480, Schaden_AngriffVerteidigung, R-993); Einsatzzahl 1/SpellPoints1 unbestätigt].
	"ABILITY_FLAMESTRIKE": {"name": "Flammenschlag", "ziel": "feind", "einsaetze": 1, "flaeche": "",
		"wirkung": {"art": "flammenschlag", "koeff": FLAMMENSCHLAG_KOEFF},
		"quelle": "[Text]"},
	# K-993: Sturmblitz (Donnerthan) -- einmal je Kampf, beliebiges Ziel, braucht Sturmstreich: die Blitzkette des
	# Sturmstreichs aus **einem** Grundwurf, je Glied gegen dessen Verteidigung, ohne Glück und ohne Vergeltung
	# [Exe: Kampf_Aktionen 0xb7944c, Kampf::f_00bbaf20 -> f_00bc3750, f_00bc88e0; R122; Sturmstreich-Pflicht und Ladung > 0 bestätigt: Emulation (r122_einaeschern, Kampf::f_00bbafb0, R-993), Kette unbestätigt].
	"ABILITY_STORMBOLT": {"name": "Sturmblitz", "ziel": "feind", "einsaetze": 1, "flaeche": "",
		"wirkung": {"art": "sturmblitz"},
		"quelle": "[Exe: R122; Daten: ThunderThane SpellPoints1 1]"},
	"ABILITY_LUCK_GAMBLER": {"name": "Glücksrad", "ziel": "beliebig", "einsaetze": 3, "flaeche": "",
		"wirkung": {"art": "gluecksrad", "min": 1, "max": 3},
		"quelle": "[Text]"},
	"ABILITY_CALL_LIGHTNING": {"name": "Blitze Herbeirufen", "ziel": "feind", "einsaetze": 0, "flaeche": "",
		"wirkung": {"art": "direktschaden", "je_kraft": BLITZE_JE_KRAFT, "element": "AIR",
			"ignoriert_magieschutz": true},
		"quelle": "[Text]"},
	"ABILITY_CALL_STORM": {"name": "Sturm Herbeirufen", "ziel": "feld", "einsaetze": 0, "flaeche": "3x3",
		"wirkung": {"art": "wolke", "je_kreatur": STURM_JE_KREATUR, "runden": STURM_RUNDEN,
			"schussmalus_je": STURM_SCHUSSMALUS_JE, "schussmalus_max": STURM_SCHUSSMALUS_MAX},
		"quelle": "[Text]"},
	"ABILITY_INVISIBILITY": {"name": "Unsichtbarkeit", "ziel": "selbst", "einsaetze": 1, "flaeche": "",
		"wirkung": {"art": "eigen", "id": "Invisibility", "name_de": "Unsichtbarkeit",
			"dauer": UNSICHTBAR_RUNDEN, "positiv": true, "mods": {"unsichtbar": true}},
		"quelle": "[Text]"},
	"ABILITY_BEAR_ROAR": {"name": "Bärengebrüll", "ziel": "feind", "einsaetze": 0, "flaeche": "",
		"wirkung": {"art": "baerengebruell", "runden": BAERENGEBRUELL_RUNDEN,
			"tp_anteil": BAERENGEBRUELL_TP_ANTEIL, "moral": BAERENGEBRUELL_MORAL,
			"klein_mult": BAERENGEBRUELL_KLEIN_MULT},
		"quelle": "[Text]"},
	"ABILITY_SET_SNARES": {"name": "Fallenstellen", "ziel": "feld", "einsaetze": 0, "flaeche": "",
		"wirkung": {"art": "falle"},
		"quelle": "[Text]"},
	"ABILITY_DEFILE_MAGIC": {"name": "Magie Verderben", "ziel": "feind", "einsaetze": 0, "flaeche": "",
		"wirkung": {"art": "magie_verderben"},
		"quelle": "[Text]"},
	# K-450: geopfert und verschlungen werden **Goblins** [Daten-Text: Creature_abilities/Sacrifice_goblin und
	# Swallow_goblin/description.txt -- „benachbarte Goblins“, „einen Goblin von einer Einheit in ihrer Nachbarschaft“].
	# Ohne die Beschränkung opferte die Himmelstochter den eigenen Zyklopen.
	"ABILITY_SACRIFICE_GOBLIN": {"name": "Goblins Opfern", "ziel": "eigener", "ziel_kreatur": "GOBLIN", "einsaetze": 0, "flaeche": "",
		"wirkung": {"art": "goblin_opfern", "mana_je_tp": GOBLIN_OPFERN_MANA_JE_TP,
			"max": GOBLIN_OPFERN_MAX, "reichweite": GOBLIN_OPFERN_REICHWEITE},
		"quelle": "[Text]"},
	"ABILITY_ORDER_OF_THE_CHIEF": {"name": "Häuptlingsorder", "ziel": "eigener", "einsaetze": 0, "flaeche": "",
		"wirkung": {"art": "haeuptlingsorder", "schaden_koeff": HAEUPTLINGSORDER_SCHADEN,
			"ini_koeff": HAEUPTLINGSORDER_INI, "ini_max": HAEUPTLINGSORDER_INI_MAX},
		"quelle": "[Text]"},
	"ABILITY_SWALLOW_GOBLIN": {"name": "Goblins Verschlingen", "ziel": "eigener", "ziel_kreatur": "GOBLIN", "einsaetze": 0, "flaeche": "",
		"wirkung": {"art": "verschlingen", "reichweite": VERSCHLINGEN_REICHWEITE, "erwecken": false},
		"quelle": "[Text]"},
	# K-994: Goblins werfen ist keine aktivierte Handlung, sondern ein Schuss -- die Goblins der angrenzenden eigenen
	# Stapel sind die Munition (Rules_Kampf.goblin_munition, schiessen) [Exe: R121, Konst::f_00b6ad80, Kampf_Aktion_C; Munitionssumme bestätigt: Emulation (r121_gluecksrad, 209 Fälle, R-993)].
	"ABILITY_SCAVENGER": {"name": "Aasfresser", "ziel": "eigener_toter", "einsaetze": 0, "flaeche": "",
		"wirkung": {"art": "heilen_anteil", "anteil": AASFRESSER_ANTEIL, "erwecken": true},
		"quelle": "[Text] % d"},
	"ABILITY_TREEANT_UNION": {"name": "Symbiose", "ziel": "eigener", "einsaetze": 1, "flaeche": "",
		"wirkung": {"art": "symbiose", "tp_je_quelle": SYMBIOSE_TP_JE_DRYADE,
			"tp_je_ziel": SYMBIOSE_TP_JE_TREANT, "ziel_basis": SYMBIOSE_ZIEL},
		"quelle": "[Text]"},
	# K-948: Mana Absaugen -- aktiviert, vom Feindhelden zur eigenen Zauberkreatur, aufgerundet, über deren Höchstmana
	# hinaus [Daten: Text ABILITY_SYPHON_MANA „kann feindlichen Helden Mana stehlen und eigenen Kreaturen zuführen
	# (Fähigkeit muss aktiviert werden)“; Fan-Messung K-948, 13.10.2026: „Scheusal saugt vom gegnerischen Helden 1 Mana zu
	# Foltermeister ab“, 3 Scheusale, Foltermeister danach 24/20].
	"ABILITY_SYPHON_MANA": {"name": "Mana Absaugen", "ziel": "selbst", "einsaetze": 0, "flaeche": "",
		"wirkung": {"art": "manaraub", "je": MANARAUB_JE_KREATUR},
		"quelle": "[Text]"},
	"ABILITY_MANA_FEED": {"name": "Mana-Leitung", "ziel": "selbst", "einsaetze": 0, "flaeche": "",
		"wirkung": {"art": "manazufuhr"},
		"quelle": "[Text]"},
	# K-994: Kraftübertragung -- der Held bekommt min(Zauberkraft des Stapels, sein Wissen) bis Kampfende; nur einmal je
	# Seite, endet mit dem Druiden [Exe: Kampf_Aktionen Fall 0x14d, Konst::f_00b7e880, CCombatHero::vslot9; R121; Prüfung f_00b7e880 bestätigt: Emulation (r121_gluecksrad, 507 Fälle; Wirkung bei Wert 0 offen, R-993)].
	"ABILITY_POWER_FEED": {"name": "Kraftübertragung", "ziel": "selbst", "einsaetze": 0, "flaeche": "",
		"wirkung": {"art": "kraftzufuhr"},
		"quelle": "[Text]"},
	"ABILITY_LEAP": {"name": "Angriffssprung", "ziel": "feind", "einsaetze": 0, "flaeche": "",
		"wirkung": {"art": "sprung", "min": SPRUNG_WEITE_MIN, "max": SPRUNG_WEITE_MAX},
		"quelle": "[Text]"},
	"ABILITY_DASH": {"name": "Wirbelwind", "ziel": "selbst", "einsaetze": 0, "flaeche": "",
		"wirkung": {"art": "eigen", "id": "Dash", "name_de": "Wirbelwind", "dauer": WIRBELWIND_RUNDEN,
			"positiv": true, "mods": {"initiative_pct": (WIRBELWIND_INI_FAKTOR - 1.0) * 100.0}},
		"quelle": "[Text]"},
	"ABILITY_HARM_TOUCH": {"name": "Todesberührung", "ziel": "feind", "einsaetze": 0, "flaeche": "",
		"wirkung": {"art": "todesberuehrung"},
		"quelle": "[Text]"},
}


## Wirkt der Träger gegen dieses Ziel? (Bedingungen eines Tabelleneintrags)
static func erlaubt(eintrag: Dictionary, def, ranged: bool) -> bool:
	if bool(eintrag.get("nur_fern", false)) and not ranged: return false
	if bool(eintrag.get("nur_nah", false)) and ranged: return false
	for ab in eintrag.get("nicht_gegen", []):
		if def.hat(str(ab)): return false
	if bool(eintrag.get("nur_lebende", false)) and not lebend(def): return false
	return true


static func lebend(s) -> bool:
	for ab in NICHT_LEBEND:
		if s.hat(ab): return false
	return true


## Antwortet die Faehigkeitsabfrage eines beschworenen **Objekts** (R56).
## `ursprungszauber` ist der Zauber, aus dem es entstand. Alles Beschworene gilt als
## mechanisch; Insektenstock und Klingenwall bekommen je eine weitere Kennung, alles andere
## wird verneint. Gilt **nur** fuer Objekte: beschworene **Kreaturen** (Phantom, Elementare,
## Herbeirufung) erben die Faehigkeiten ihrer Vorlage und sind hiervon nicht betroffen.
static func beschworen_hat(ursprungszauber: String, ab: String) -> bool:
	if ab == BESCHWORUNG_IMMER: return true
	if ab == "": return false
	return str(BESCHWORUNG_SONDER.get(ursprungszauber, "")) == ab


## Die Faehigkeiten eines beschworenen Objekts als Liste -- fuer den Tag, an dem der Port
## solche Objekte anlegt (heute erzeugt kein Zauberweg eines, siehe Aufgabentext R56).
static func beschworen_faehigkeiten(ursprungszauber: String) -> Array:
	var out := [BESCHWORUNG_IMMER]
	if BESCHWORUNG_SONDER.has(ursprungszauber): out.append(str(BESCHWORUNG_SONDER[ursprungszauber]))
	return out


## Würfelt die Auslösung eines Eintrags.
## Wurf einer Trefferfaehigkeit. `ab` = Faehigkeitskennung, damit der ProcFactor gezogen werden
## kann (R11/R67, K-330); ohne Kennung gilt Faktor 1,0 -- also die reine Grundchance. `gluecksstreich` = der Held
## des Angreifers hat HERO_SKILL_LUCKY_STRIKE (Faktor ×2 bzw. zweiter Wurf je nach Fähigkeit, NZ4). Feste Chancen
## (Tödlicher Schlag 25) gehen als ganze Prozent in denselben Wurf.
## [Exe: Regeln::Trefferchance_Setzen 0x00bc3ae0 -> Regeln::FaehigkeitWurf 0x00bb9ed0; bestätigt: Emulation
## (nz4_faehigkeitswurf_gluecksstreich, R-993)]
static func ausgeloest(eintrag: Dictionary, att, tp_ziel: int, rng: RandomNumberGenerator,
		ab: String = "", gluecksstreich: bool = false) -> bool:
	var chance = eintrag.get("chance", 1.0)
	var pct := 0
	if chance is String:
		pct = ausloesechance_pct(att.gesamt_tp(), tp_ziel, proc_factor_wurf(ab, gluecksstreich))
	else:
		if float(chance) >= 1.0: return true
		pct = int(round(float(chance) * 100.0))
	return faehigkeit_trifft(ab, pct, rng, gluecksstreich)


## Gift je Zug für einen Träger.
static func gift_je_zug(att) -> int:
	return int(GIFT_JE_KREATUR.get(att.key, GIFT_VORGABE)) * att.anzahl

## Die aktivierten Fähigkeiten eines Trägers, in der Reihenfolge der Tabelle (K-190).
## `nur_wirksam` lässt die Einträge weg, deren Wirkung im Port noch offen ist -- der Kern
## soll nichts anbieten, was er nicht ausführen kann.
static func aktivierte(faehigkeiten: Array, nur_wirksam: bool = true) -> Array:
	var out := []
	for ab in AKTIVIERT:
		if not faehigkeiten.has(ab): continue
		if nur_wirksam and str(AKTIVIERT[ab].wirkung.get("art", "")) == "offen": continue
		out.append(ab)
	return out


## Der deutsche Name einer aktivierten Fähigkeit **[Daten: texts.zip]**; sonst die Kennung.
static func aktiviert_name(ab: String) -> String:
	return str(AKTIVIERT.get(ab, {}).get("name", ab))


## Einsätze je Kampf (0 = unbegrenzt).
static func aktiviert_einsaetze(ab: String) -> int:
	return int(AKTIVIERT.get(ab, {}).get("einsaetze", 0))
