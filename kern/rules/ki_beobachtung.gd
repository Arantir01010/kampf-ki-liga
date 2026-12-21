## Rules_KI_Beobachtung – die Lage eines Entscheiders als fester Zahlenvektor (L-020).
##
## Der Kern gibt jedem Entscheider eine `lage` (`Rules_Kampf.lage`): den handelnden Stapel, alle lebenden Stapel,
## beschießbare Ziele, Nahkampfstellungen, erreichbare Felder, einsetzbare Handlungen. `Rules_KI_Kampf.wahl` liest
## sie als Dictionary; ein **gelerntes** Netz braucht Zahlen in fester Reihenfolge. Diese Übersetzung steht hier,
## einmal, engine-frei (INV-2) und kopflos prüfbar (INV-10): Im Training schickt sie der Kampfserver
## (`lernen/kampfserver.gd`) an Python, im Port speist sie später das Netz (L-100). Python baut nichts nach –
## was das Netz sieht, kann GDScript deshalb immer liefern (11_lernen/README.md, Zweck).
##
## **Aufbau** (`LAENGE` = 2 · 7 · `MERKMALE` + `GLOBAL` Zahlen, alle grob in 0…1):
##
##   7 Plätze der eigenen Seite, dann 7 Plätze der Gegenseite – „eigen“ ist die Seite des Handelnden, damit dasselbe
##   Netz beide Seiten spielt. Platz k ist der Stapel mit der Kennung A<k>/V<k> (die Aufstellung, `aufstellen`);
##   er bleibt es den ganzen Kampf, auch wenn Nachbarn fallen. Phantome und Gerufene nehmen den ersten freien
##   Platz, Überzählige fallen weg **[Annahme]**; Kriegsmaschinen stehen nicht im Vektor (sie handeln selbst, §9).
##   Für die rechte Seite ist die x-Achse gespiegelt: die eigene Armee steht im Vektor immer links.
##
##   Je Platz (leer = lauter Nullen), siehe `MERKMAL_NAMEN`.
##   Global: Anteil des eigenen Restwerts, Zahl eigener und fremder Stapel, Zahl erreichbarer Felder, „hat eine
##   aktivierte Handlung“ (die Fassung 1 der Aktionsnummern kann sie noch nicht wählen, siehe Rules_KI_Aktionen).
##
## **Fassung 2 (L-240):** je Stapel als letztes Merkmal `zeit_bis_zug` – die Zeit bis zu seinem nächsten Zug auf der
## Zugleiste (`Rules_Kampf.zeit_bis_zug`, in Zügen einer Initiative-10-Kreatur), gekappt bei ZEIT_DECKEL und auf 0…1
## gebracht. Der Handelnde hat 0. Damit sieht das Netz, wer vor seinem nächsten Zug noch handelt – die Züge, die die
## Suche in L-230 verbesserte (warten oder ziehen statt zuschlagen), sind oft genau diese Zeitfragen. Angehängt, damit
## die Stellen der übrigen Merkmale bleiben.
##
## **Fassung 3 (Helden-Stufe 2):** wählbar, Fassung 2 bleibt die Vorgabe und Zahl für Zahl gleich. Je Stapel kommen
## nach `zeit_bis_zug` die Effekte auf ihm dazu (Summen der Modifikatoren aus Rules_Effects, Zahl und längste Restdauer
## der Segnungen und Flüche) und der Kreaturenbonus des eigenen Helden für diese Kreatur (`creature_bonus` aus
## Rules_Modifiers.hero_effective) – `MERKMAL_NAMEN_F3`. Global kommen nach den fünf Zahlen der Fassung 2 je Seite
## (eigene, dann fremde) die wirksamen Heldenwerte als feste Liste (`HELD_WERTE`), die Meisterschaft je Schule,
## Mana-Anteil, Zeit bis zum nächsten Heldenzug, das Zauberbuch als Feld über `ZAUBER_NAMEN` (60 Zauber aus
## data/spells.json) und die drei Kriegsmaschinen als eigene Plätze (vorhanden, TP-Anteil, Zeit bis zum Zug) –
## `global_namen(3)`. Die Lage liefert dafür `helden`, `held_eff` und `held_zeit` (Rules_Kampf.lage) und je Stapel
## `effekt_liste` (Rules_Kampf.ki_stapel). Die Aktionen bleiben Fassung 2.
##
## Die Skalierungen sind **[Annahme]** – sie sollen die Größen nur in einen ähnlichen Bereich bringen; ändert sich
## etwas an Reihenfolge, Länge oder Skalierung, steigt `FASSUNG`, und ein gespeichertes Netz passt nicht mehr
## (`data/kampfnetz.json` trägt die Fassung, L-040/L-100).
class_name Rules_KI_Beobachtung
extends RefCounted

const FASSUNG := 2                       ## Vorgabe: was der Kern schreibt, wenn niemand eine Fassung nennt
const FASSUNGEN := [2, 3]                ## lesbare Fassungen (Helden-Stufe 2)
const PLAETZE := 7                      ## Stapel je Seite (Armeeplätze des Originals)
const SPALTEN := 12                     ## Rules_Kampf.SPALTEN_FREI – Belagerungen (14 × 14) kennt die Fassung 1 nicht
const ZEILEN := 10                      ## Rules_Kampf.ZEILEN_FREI
const MERKMAL_NAMEN := ["vorhanden", "ist_handelnder", "anzahl", "tp_je", "tp_spitze_anteil", "gesamt_tp", "power",
	"tier", "angriff", "verteidigung", "min_schaden", "max_schaden", "tempo", "initiative", "schuetze", "schuss_bereit",
	"flieger", "gross", "x", "y", "abstand", "vergeltung_offen", "verteidigt", "gewartet", "nahkampf_erreichbar",
	"beschiessbar", "zeit_bis_zug"]
const MERKMALE := 27
## Zeit bis zum nächsten Zug, ab der das Merkmal 1 ist: zwei Züge einer Initiative-10-Kreatur [Annahme] -- so weit voraus
## ändert sich die Lage ohnehin, und Langsamere (Initiative unter 5) liegen damit alle am Deckel.
const ZEIT_DECKEL := 2.0
const GLOBAL_NAMEN := ["restwert_anteil", "eigene_stapel", "fremde_stapel", "erreichbare_felder", "hat_handlung"]
const GLOBAL := 5
const LAENGE := 2 * PLAETZE * MERKMALE + GLOBAL      ## 383 (Fassung 1: 369)

# ---------------------------------------------------------------- Fassung 3 (Helden-Stufe 2)
## Je Stapel zusätzlich: Effektsummen [Schlüssel, Teiler] aus Rules_Effects (NUMERIC_KEYS, Segen/Fluch-Spanne, Flags).
const EFFEKT_SUMMEN := [["attack", 20.0], ["defence", 20.0], ["initiative_pct", 50.0], ["speed", 3.0],
	["damage_pct", 100.0], ["luck", 5.0], ["morale", 5.0], ["ranged_taken_pct", 100.0], ["dot", 200.0],
	["lifesteal_pct", 100.0], ["regen_pct", 100.0], ["forget_pct", 100.0], ["min_t", 1.0], ["max_t", 1.0],
	["antimagic_level", 5.0]]
## Kreaturenbonus des eigenen Helden [Schlüssel, Teiler] (Rules_Modifiers.specialization: Kommandanten u. a.)
const BONUS_WERTE := [["attack", 10.0], ["defence", 10.0], ["hp", 20.0], ["initiative", 5.0], ["speed", 3.0],
	["atb_start", 1.0]]
const DAUER_DECKEL := 3.0                ## Restdauer in Ini-10-Zügen, ab der das Merkmal 1 ist; „bis Kampfende“ = 1
const MERKMAL_NAMEN_F3 := ["eff_angriff", "eff_verteidigung", "eff_initiative_pct", "eff_tempo", "eff_schaden_pct",
	"eff_glueck", "eff_moral", "eff_fernschaden_pct", "eff_verfall", "eff_lebensraub_pct", "eff_regeneration_pct",
	"eff_vergessen_pct", "eff_min_t", "eff_max_t", "eff_antimagie", "eff_blind", "segen_zahl", "flueche_zahl",
	"segen_dauer", "flueche_dauer", "bonus_angriff", "bonus_verteidigung", "bonus_tp", "bonus_initiative",
	"bonus_tempo", "bonus_atb_start"]
## Wirksame Heldenwerte je Seite [Schlüssel aus Rules_Modifiers.hero_effective, Teiler, Abzug] -- (Wert − Abzug)/Teiler.
## Nur, was im Kampf wirkt (keine Bewegung, Sicht, Gold, Erfahrung).
const HELD_WERTE := [["attack", 30.0, 0.0], ["defence", 30.0, 0.0], ["spellpower", 30.0, 0.0], ["knowledge", 30.0, 0.0],
	["luck", 5.0, 0.0], ["morale", 5.0, 0.0], ["offence_pct", 100.0, 0.0], ["defence_pct", 100.0, 0.0],
	["archery_pct", 100.0, 0.0], ["evasion_pct", 100.0, 0.0], ["hp", 5.0, 0.0], ["damage", 5.0, 0.0],
	["creature_attack", 10.0, 0.0], ["speed", 3.0, 0.0], ["initiative_pct", 50.0, 0.0], ["initiative_plus", 10.0, 0.0],
	["retaliation_pct", 100.0, 0.0], ["sorcery", 3.0, 0.0], ["sorcery_atb", 1.0, 0.0], ["enlightenment", 3.0, 0.0],
	["mana_mult", 1.0, 1.0], ["enemy_morale", 5.0, 0.0], ["enemy_luck", 5.0, 0.0], ["magic_proof_pct", 100.0, 0.0],
	["jousting_mult", 1.0, 1.0], ["holy_charge_pct", 100.0, 0.0], ["hp_pct", 100.0, 0.0], ["shooter_attack", 10.0, 0.0],
	["enemy_initiative_pct", 50.0, 0.0], ["enemy_ranged_pct", 100.0, 0.0], ["hero_attack_pct", 100.0, 0.0],
	["atb_start", 1.0, 0.0], ["enemy_shooter_initiative_pct", 50.0, 0.0], ["enemy_shooter_damage_pct", 100.0, 0.0],
	["enemy_flyer_initiative_pct", 50.0, 0.0], ["enemy_flyer_speed", 3.0, 0.0], ["spell_taken_pct", 100.0, 0.0],
	["undead_destructive_taken_pct", 100.0, 0.0], ["fire_spell_taken_mult", 1.0, 1.0], ["fire_damage_pct", 100.0, 0.0],
	["summon_damage_mult", 1.0, 1.0], ["summon_spell_mult", 1.0, 1.0], ["morale_damage_pct", 100.0, 0.0],
	["machine_morale", 1.0, 0.0]]
const SCHULEN := ["DESTRUCTIVE", "LIGHT", "DARK", "SUMMONING"]   ## Reihenfolge im Vektor (Rules_Magic.SCHOOLS)
## Das Zauberbuch als Feld: die 60 Zauber aus data/spells.json, sortiert. Ändert sich die Liste, steigt die Fassung.
const ZAUBER_NAMEN := ["Animate_Dead", "AntiMagic", "ArcaneCrystal", "Armageddon", "Berserk", "BladeBarrier", "Bless",
	"Blind", "Bloodlust", "Celestial_Shield", "Chain_Lightning_Hit", "ConjurePhoenix", "Curse", "DeepFreeze",
	"Deflect_Arrows", "Dispel", "Disrupting_Ray", "DivineVengeance", "Earthquake", "Fireball", "Firewall",
	"Forgetfulness", "Frost_Ring", "Haste", "Holy_Word", "Hypnotize", "Ice_Bolt", "Implosion", "Land_Mine",
	"Lightning_Bolt", "MagicFist", "Magic_Arrow", "Mass_Bless", "Mass_Bloodlast", "Mass_Curse", "Mass_Deflect_Arrows",
	"Mass_Dispel", "Mass_Disrupting_Ray", "Mass_Forgetfulness", "Mass_Haste", "Mass_Plague", "Mass_Slow",
	"Mass_Stoneskin", "Mass_Weakness", "Meteor_Shower", "Phantom", "Plague", "Regeneration", "Resurrect", "Slow",
	"Sorrow", "StoneSkin", "StoneSpikes", "SummonHive", "Summon_Elementals", "Teleport", "Unholy_Word", "Vampirism",
	"Wasp_Swarm", "Weakness"]
const MASCHINEN := ["ballista", "first_aid_tent", "ammo_cart"]   ## Rules_Kriegsmaschinen.BALLISTE, ZELT, WAGEN
## Je Seite: vorhanden, Stufe, HELD_WERTE, 4 Schulen, Mana-Anteil, Mana (log), Zeit bis zum Heldenzug, Zauberzahl,
## 60 Zauber, 3 Maschinen × 3
const SEITE_F3 := 2 + 44 + 4 + 4 + 60 + 9
const MERKMALE_F3 := MERKMALE + 26       ## 53
const GLOBAL_F3 := GLOBAL + 2 * SEITE_F3 ## 251
const LAENGE_F3 := 2 * PLAETZE * MERKMALE_F3 + GLOBAL_F3   ## 993


static func merkmale_zahl(fassung: int) -> int: return MERKMALE_F3 if fassung == 3 else MERKMALE
static func global_zahl(fassung: int) -> int: return GLOBAL_F3 if fassung == 3 else GLOBAL
static func laenge(fassung: int) -> int: return LAENGE_F3 if fassung == 3 else LAENGE


static func merkmal_namen(fassung: int) -> Array:
	return MERKMAL_NAMEN + MERKMAL_NAMEN_F3 if fassung == 3 else MERKMAL_NAMEN


static func global_namen(fassung: int) -> Array:
	if fassung != 3: return GLOBAL_NAMEN
	var aus: Array = GLOBAL_NAMEN.duplicate()
	for seite in ["eigen", "feind"]:
		aus.append_array(["%s_held" % seite, "%s_stufe" % seite])
		for w in HELD_WERTE: aus.append("%s_%s" % [seite, w[0]])
		for sc in SCHULEN: aus.append("%s_schule_%s" % [seite, sc.to_lower()])
		aus.append_array(["%s_mana_anteil" % seite, "%s_mana" % seite, "%s_zeit_bis_heldenzug" % seite, "%s_zauberzahl" % seite])
		for z in ZAUBER_NAMEN: aus.append("%s_zauber_%s" % [seite, z])
		for m in MASCHINEN: aus.append_array(["%s_%s" % [seite, m], "%s_%s_tp" % [seite, m], "%s_%s_zeit" % [seite, m]])
	return aus


## Platznummer aus der Kennung: "A3"/"V3" -> 3; Phantome ("P1"), Gerufene ("A2_ruf9"), Maschinen ("AM1") -> -1.
static func platznummer(id: String) -> int:
	if id.length() < 2 or not (id.begins_with("A") or id.begins_with("V")): return -1
	var rest := id.substr(1)
	if not rest.is_valid_int(): return -1
	var n := int(rest)
	return n if n >= 0 and n < PLAETZE else -1


## Die lebenden Stapel auf ihre Plätze verteilt: {eigene: [7], feinde: [7]}, leere Plätze sind null.
## `Rules_KI_Aktionen` zählt Ziele nach denselben Plätzen – deshalb steht die Verteilung hier und nur hier.
static func plaetze(lage: Dictionary) -> Dictionary:
	var ich: Dictionary = lage.get("handelnder", {})
	var seite := int(ich.get("seite", 0))
	var eigene: Array = []
	var feinde: Array = []
	eigene.resize(PLAETZE)
	feinde.resize(PLAETZE)
	var rest_eigene: Array = []
	var rest_feinde: Array = []
	for s in lage.get("stapel", []):
		if int(s.get("anzahl", 0)) <= 0 or str(s.get("maschine", "")) != "": continue
		var mein := int(s.get("seite", 0)) == seite
		var n := platznummer(str(s.get("id", "")))
		var liste: Array = eigene if mein else feinde
		if n >= 0 and liste[n] == null:
			liste[n] = s
		elif mein:
			rest_eigene.append(s)
		else:
			rest_feinde.append(s)
	_auffuellen(eigene, rest_eigene)
	_auffuellen(feinde, rest_feinde)
	return {"eigene": eigene, "feinde": feinde}


static func _auffuellen(liste: Array, rest: Array) -> void:
	for s in rest:
		for k in range(liste.size()):
			if liste[k] == null:
				liste[k] = s
				break


## Die x-Koordinate eines Ankerfelds aus Sicht des Handelnden: für die rechte Seite (1) gespiegelt, mit der Größe
## der Kreatur, deren Anker es ist (ein 2 × 2-Stapel in Spalte 10 steht gespiegelt in Spalte 0).
static func x_gespiegelt(x: int, groesse: int, seite: int) -> int:
	return x if seite == 0 else (SPALTEN - maxi(1, groesse)) - x


static func _log_norm(wert: float, hoechst: float) -> float:
	return clampf(log(1.0 + maxf(wert, 0.0)) / log(1.0 + hoechst), 0.0, 1.5)


static func _merkmale(s: Dictionary, ich: Dictionary, ziele: Dictionary, schuss: Dictionary) -> Array:
	var seite := int(ich.get("seite", 0))
	var groesse := maxi(1, int(s.get("groesse", 1)))
	var feld: Vector2i = s.get("feld", Vector2i.ZERO)
	var tp_je := maxf(1.0, float(s.get("tp_je", 1)))
	var id := str(s.get("id", ""))
	return [
		1.0,
		1.0 if id == str(ich.get("id", "")) else 0.0,
		_log_norm(float(s.get("anzahl", 0)), 10000.0),
		_log_norm(tp_je, 1000.0),
		clampf(float(s.get("tp_spitze", 0)) / tp_je, 0.0, 1.0),
		_log_norm(float(Rules_KI_Kampf.gesamt_tp(s)), 100000.0),
		_log_norm(float(s.get("power", 0)), 10000.0),
		clampf(float(s.get("tier", 1)) / 7.0, 0.0, 1.0),
		clampf(float(s.get("angriff", 0.0)) / 60.0, 0.0, 2.0),
		clampf(float(s.get("verteidigung", 0.0)) / 60.0, 0.0, 2.0),
		_log_norm(float(s.get("min_schaden", 0.0)), 200.0),
		_log_norm(float(s.get("max_schaden", 0.0)), 200.0),
		clampf(float(s.get("tempo", 0)) / 12.0, 0.0, 2.0),
		clampf(float(s.get("initiative", 0.0)) / 20.0, 0.0, 2.0),
		1.0 if bool(s.get("schuetze", false)) else 0.0,
		1.0 if bool(s.get("schuss_bereit", false)) else 0.0,
		1.0 if bool(s.get("flieger", false)) else 0.0,
		1.0 if groesse > 1 else 0.0,
		clampf(float(x_gespiegelt(feld.x, groesse, seite)) / float(SPALTEN - 1), 0.0, 1.0),
		clampf(float(feld.y) / float(ZEILEN - 1), 0.0, 1.0),
		clampf(float(Rules_KI_Kampf.feld_abstand(ich, s)) / float(SPALTEN), 0.0, 1.5),
		1.0 if bool(s.get("vergeltung_offen", false)) else 0.0,
		1.0 if bool(s.get("verteidigt", false)) else 0.0,
		1.0 if bool(s.get("gewartet", false)) else 0.0,
		1.0 if ziele.has(id) else 0.0,
		1.0 if schuss.has(id) else 0.0,
		clampf(float(s.get("zeit_bis_zug", ZEIT_DECKEL)) / ZEIT_DECKEL, 0.0, 1.0)]


## Die Lage als Vektor fester Länge und Reihenfolge (`LAENGE`).
static func vektor(lage: Dictionary, fassung: int = FASSUNG) -> PackedFloat32Array:
	if fassung == 3: return _vektor_f3(lage)
	var v := PackedFloat32Array()
	v.resize(LAENGE)
	var ich: Dictionary = lage.get("handelnder", {})
	var ziele: Dictionary = lage.get("ziele", {})
	var schuss: Dictionary = lage.get("schuss", {})
	var p := plaetze(lage)
	var basis := 0
	var eigen_wert := 0.0
	var feind_wert := 0.0
	var n_eigene := 0
	var n_feinde := 0
	for eigen in [true, false]:
		var liste: Array = p.eigene if eigen else p.feinde
		for s in liste:
			if s != null:
				var m := _merkmale(s, ich, ziele, schuss)
				for j in range(MERKMALE): v[basis + j] = float(m[j])
				if eigen:
					eigen_wert += Rules_KI_Kampf.stapel_restwert(s)
					n_eigene += 1
				else:
					feind_wert += Rules_KI_Kampf.stapel_restwert(s)
					n_feinde += 1
			basis += MERKMALE
	v[basis] = eigen_wert / maxf(1.0, eigen_wert + feind_wert)
	v[basis + 1] = float(n_eigene) / float(PLAETZE)
	v[basis + 2] = float(n_feinde) / float(PLAETZE)
	v[basis + 3] = clampf(float(Dictionary(lage.get("felder", {})).size()) / float(SPALTEN * ZEILEN), 0.0, 1.0)
	v[basis + 4] = 1.0 if not Array(lage.get("handlungen", [])).is_empty() else 0.0
	return v


# ---------------------------------------------------------------- Fassung 3
## Die Effekte auf einem Stapel und der Kreaturenbonus seines Helden (26 Zahlen, MERKMAL_NAMEN_F3).
static func _merkmale_f3(s: Dictionary, eff_seite: Dictionary) -> Array:
	var liste: Array = s.get("effekt_liste", [])
	var aus: Array = []
	for e in EFFEKT_SUMMEN:
		aus.append(clampf(float(Rules_Effects.mod(liste, str(e[0]))) / float(e[1]), -2.0, 2.0))
	aus.append(1.0 if Rules_Effects.flag(liste, "blind") else 0.0)
	var segen := 0
	var flueche := 0
	var d_segen := 0.0
	var d_flueche := 0.0
	for e in liste:
		var rest := float(e.get("remaining", 0.0))
		var d := 1.0 if rest == INF else clampf(rest / DAUER_DECKEL, 0.0, 1.0)
		if bool(e.get("positive", false)):
			segen += 1
			d_segen = maxf(d_segen, d)
		else:
			flueche += 1
			d_flueche = maxf(d_flueche, d)
	aus.append_array([clampf(segen / 4.0, 0.0, 2.0), clampf(flueche / 4.0, 0.0, 2.0), d_segen, d_flueche])
	var cb: Dictionary = Dictionary(eff_seite.get("creature_bonus", {})).get(str(s.get("key", "")), {})
	for b in BONUS_WERTE:
		aus.append(clampf(float(cb.get(str(b[0]), 0.0)) / float(b[1]), -2.0, 2.0))
	return aus


## Eine Seite des globalen Teils der Fassung 3 (SEITE_F3 Zahlen).
static func _seite_f3(lage: Dictionary, seite: int) -> Array:
	var aus: Array = []
	var held = Dictionary(lage.get("helden", {})).get(seite)
	var eff: Dictionary = Dictionary(lage.get("held_eff", {})).get(seite, {})
	var hat := held is Dictionary and not eff.is_empty()
	var hs: Rules_Held = Rules_Held.von(held) if held is Dictionary else null
	aus.append(1.0 if hat else 0.0)
	aus.append(clampf(float(hs.level) / 20.0, 0.0, 2.0) if hat else 0.0)
	for w in HELD_WERTE:
		var x = eff.get(str(w[0]), 0.0) if hat else 0.0
		var f := (1.0 if bool(x) else 0.0) if x is bool else float(x)
		aus.append(clampf((f - float(w[2])) / float(w[1]), -2.0, 2.0) if hat else 0.0)
	var magie: Dictionary = eff.get("magic", {}) if hat else {}
	for sc in SCHULEN: aus.append(clampf(float(magie.get(sc, 0)) / 3.0, 0.0, 1.5))
	var mana := float(hs.mana) if hat else 0.0
	var mana_max := floorf(float(Rules_Magic.MANA_PER_KNOWLEDGE) * float(eff.get("knowledge", 0)) * float(eff.get("mana_mult", 1.0))) if hat else 0.0
	aus.append(clampf(mana / maxf(1.0, mana_max), 0.0, 2.0) if hat else 0.0)
	aus.append(_log_norm(mana, 500.0))
	aus.append(clampf(float(Dictionary(lage.get("held_zeit", {})).get(seite, ZEIT_DECKEL)) / ZEIT_DECKEL, 0.0, 1.0) if hat else 1.0)
	var buch: Array = hs.zauber_lesen() if hat else []
	aus.append(clampf(buch.size() / 20.0, 0.0, 2.0))
	for z in ZAUBER_NAMEN: aus.append(1.0 if buch.has(z) else 0.0)
	var masch := {}
	for st in lage.get("stapel", []):
		var m := str(st.get("maschine", ""))
		if m != "" and int(st.get("seite", -1)) == seite and int(st.get("anzahl", 0)) > 0: masch[m] = st
	for m in MASCHINEN:
		if masch.has(m):
			var st: Dictionary = masch[m]
			aus.append(1.0)
			aus.append(clampf(float(st.get("tp_spitze", 0)) / maxf(1.0, float(st.get("tp_je", 1))), 0.0, 1.0))
			aus.append(clampf(float(st.get("zeit_bis_zug", ZEIT_DECKEL)) / ZEIT_DECKEL, 0.0, 1.0))
		else:
			aus.append_array([0.0, 0.0, 1.0])
	return aus


static func _vektor_f3(lage: Dictionary) -> PackedFloat32Array:
	var alt := vektor(lage, 2)
	var v := PackedFloat32Array()
	v.resize(LAENGE_F3)
	var ich: Dictionary = lage.get("handelnder", {})
	var seite := int(ich.get("seite", 0))
	var held_eff: Dictionary = lage.get("held_eff", {})
	var p := plaetze(lage)
	var k := 0
	for eigen in [true, false]:
		var liste: Array = p.eigene if eigen else p.feinde
		var eff_seite: Dictionary = held_eff.get(seite if eigen else 1 - seite, {})
		for s in liste:
			var basis_alt := k * MERKMALE
			var basis := k * MERKMALE_F3
			for j in range(MERKMALE): v[basis + j] = alt[basis_alt + j]
			if s != null:
				var m := _merkmale_f3(s, eff_seite)
				for j in range(m.size()): v[basis + MERKMALE + j] = float(m[j])
			k += 1
	var g := 2 * PLAETZE * MERKMALE_F3
	for j in range(GLOBAL): v[g + j] = alt[2 * PLAETZE * MERKMALE + j]
	g += GLOBAL
	for s_ in [seite, 1 - seite]:
		var teil := _seite_f3(lage, s_)
		for j in range(teil.size()): v[g + j] = float(teil[j])
		g += teil.size()
	return v
