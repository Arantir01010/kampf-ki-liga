## Rules_Kampf – der Kampf als Regelwerk, ohne Szene.
##
## Bis hierher steckten die Kampfentscheidungen in `scripts/combat.gd`: Wer wohin
## kann, wen er erreicht, ob zurückgeschlagen wird, wie viel Schaden ankommt. Die
## *Formeln* lagen schon richtig in `Rules_Damage`, `Rules_ATB`, `Rules_Effects`
## und `Rules_Belagerung` — ungeprüft war, **wann** sie gerufen werden. Genau das
## steht jetzt hier und ist kopflos prüfbar.
##
## **Der Schnitt.** `Stapel` trägt den ganzen Regelzustand einer Einheit und kein
## einziges Engine-Objekt (INV-2). Der `CStack` des Kampfbildschirms behält die Knoten und
## verweist auf einen `Stapel`; alle Regelfelder reicht es dorthin durch. Damit
## gibt es **eine** Wahrheit über Anzahl, Trefferpunkte und Position, und der
## Darsteller kann sie nicht auseinanderlaufen lassen.
##
## **Was hier nicht hingehört:** Drehungen und Animationen (INV-4 — wer `look_at`
## in den Kern zieht, holt den Fehler zurück), Knoten, Kameras, Eingaben. Und die
## vier genannten Regelmodule bleiben unverändert: Der Kern **ruft** sie, er
## ersetzt sie nicht.
##
## Quellen: `docs/mechanik/10_kampf.md` §1 (Raster), §3 (Schadenskette), §5
## (Vergeltung), §6 (Fernkampf), §9 (Kriegsmaschinen), §10 (Belagerung),
## §11 (Kampfende); `docs/00_stolpersteine.md` §10.
class_name Rules_Kampf
extends RefCounted

## Feldgröße auf freiem Feld. Bei einer Belagerung 14 × 14 — deshalb sind es
## Felder und keine Konstanten (`docs/00_stolpersteine.md` §10.1).
const Kreaturkennung := preload("res://rules/kreaturkennung.gd")   # K-480: Wachposten im Kern
const F := preload("res://rules/f32.gd")   # R-998: float32 mit Rundung zur Null wie das Original (Heldenschlag R111)
const SPALTEN_FREI := 12
const ZEILEN_FREI := 10
const SPALTEN_BELAGERUNG := 14
const ZEILEN_BELAGERUNG := 14

## Diagonale kostet 141 statt 100 Bewegungspunkten [Fan-Handbuch S. 299].
const DIAG_KOSTEN := 1.41

const RICHTUNGEN: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]


# ============================================================ Der Stapel
## Eine Einheit im Kampf, als reiner Zustand — nichts aus der Engine, nur Regelwerte.
class Stapel extends RefCounted:
	var id := ""
	var key := ""
	var seite := 0
	var daten: Dictionary = {}          ## Kreaturendaten aus creatures.json
	## K-974: Kennung für Klang.kreatur -- die eigene, wenn die Daten keine Klangvariante tragen (Feuerballiste).
	var klang_key: String:
		get: return str(daten.get("_klang", key))
	var name_de := ""
	var fraktion := ""

	var anzahl := 0
	var start_anzahl := 0
	var tp_je := 1                      ## Höchst-Trefferpunkte je Kreatur
	var tp_spitze := 1                  ## Trefferpunkte der obersten Kreatur
	var groesse := 1                    ## 1 = ein Feld, 2 = zwei mal zwei
	var feld := Vector2i.ZERO
	var start_feld := Vector2i.ZERO     ## Feld vor der Bewegung (Strike and Return)

	var schuss := 0                     ## verbleibende Munition
	var mana := 0                       ## K-590: Kreaturenmana des Stapels (`SpellPoints`), setzt `aufnehmen`
	var mana_max := 0                   ## K-590: Anfangsmana -- Obergrenze beim Auffuellen
	var vergeltungen := 1
	var lebt := true
	var faehigkeiten: Array = []
	var effekte: Array = []             ## Rules_Effects-Dictionaries
	var enraged_bonus := 0
	var spez_tp := 0                    ## R-130: TP je Kreatur aus der Heldenspezialisierung (Protektor, Lindwurmbändiger)
	var held_tempo := 0                 ## R-100: Schnelligkeit aus Befähigungen des Helden (und Sturmwind des Gegners)
	var letztes_aufgebot := false       ## R-100: die letzte Kreatur hat schon einmal überlebt
	var frags := 0                      ## R-010: getötete Kreaturen × Stufe (Göttliche Vergeltung), Beschworene zählen nicht
	var hypnose_seite := -1             ## R-010: ursprüngliche Seite, solange der Puppenspieler wirkt
	var uebergelaufen := false          ## K-670: durch Treulosigkeit endgültig auf die andere Seite gewechselt
	var ist_stock := false              ## R-010: Insektenstock -- handelt selbst (Wespenschwarm)
	var stock_p := 0                    ## R-010: Zauberkraft des Beschwörers für den Stock
	## R19 Schritt 3 und 5 (K-320): zwei Schritte des Originals, deren **Ausloeser** nicht
	## gelesen ist. Schritt 3 addiert 1, wenn eine Kennung der zweiten Konstantentabelle
	## zutrifft (`[Annahme]` des Befunds: Heimatgelaende -- im Port gibt es im Kampf kein
	## Gelaende und in den Kreaturendaten kein `NativeTerrain`, nur `CreatureTown`).
	## Schritt 5 verdoppelt den Wert, wenn der Stapelzeiger es meldet (`[Annahme]`:
	## Blutrausch-Stufe -- `rage_stufe` waere der Kandidat, bleibt aber Annahme und wird
	## nicht verdrahtet). Beide stehen als Schalter da, aus: die Rechnung ist vollstaendig,
	## geraten wird nichts.
	var auf_heimatgelaende := false
	var werte_verdoppelt := false
	var gelaufene_felder := 0           ## in dieser Aktion (Lanzenangriff, §3.5)
	var sprung_felder := 0              ## K-630: > 0 nur waehrend eines Angriffssprungs (Weite in Feldern)
	var feige_vor = null                ## K-620: Feigheit ausgeloest -- vor wem der Stapel flieht (bis `feigheit_fluchten`)
	var ist_phantom := false
	var res_uses: Dictionary = {}       ## Auferstehungen je Quelle
	var basis_moral := 0
	var comb = null                     ## Rules_ATB.Combatant
	## Fähigkeiten (K-030): je bewegt (Vorbereitete Stellung), Vergeltungen seit der letzten
	## eigenen Aktion (Kampfrausch), Wiedergeburt verbraucht (Phönix), zuletzt Gefallene (Wiedergeburt).
	var bewegt := false
	var vergeltungen_folge := 0
	var wiedergeboren := false
	var letzte_tote := 0

	## Rassenfertigkeiten (K-060, Rules_Rassen): Ragestufe der Bastion und die daraus folgenden
	## Zuschläge, das einmal je Kampf verbrauchte Portal (Inferno) und die schon gewirkten Runen
	## (Festung). Sie stehen am Stapel, weil sie zu ihm gehören -- der Punktestand der Rage
	## dagegen gehört der Seite (`Rules_Kampf.rage`).
	## Rage-Stufe als Zustand (K-350, Befund R51): die anliegenden Stufeneffekte 1..3, `rage_stufe`
	## ist ihr Höchstwert. `rage_stufe` NIE direkt setzen -- nur über `Rules_Kampf.rage_pruefen` bzw.
	## `rage_effekt_entfernen`, sonst laufen Stufe und Effekte auseinander. `rage_hinzu`/`rage_weg`
	## merken, welche Fähigkeiten die Rage angelegt bzw. abgeschaltet hat (umkehrbare Schicht).
	var rage_effekte: Array = []
	var rage_stufe := 0
	var rage_bonus: Dictionary = {}
	## K-240: der aufgeloeste Bonus eines angelegten Mini-Artefakts (Akademie). Aufgeloest
	## beim Aufstellen, weil das Wissen des Helden dann feststeht -- wie `rage_bonus`.
	## Schluessel: angriff, verteidigung, tp, glueck, moral, tempo, initiative_pct,
	## zersetzung (senkt die Verteidigung des **Ziels**), magieschutz, schaden.
	var mini_bonus: Dictionary = {}
	## K-998: das Mini-Artefakt selbst (Armee-Eintrag `miniartefakt`) -- geht mit den Überlebenden zurück ins Heer,
	## Artefakt verzehren tilgt es.
	var miniartefakt = null
	var rage_hinzu: Array = []
	var rage_weg: Array = []
	var gating_benutzt := false
	var gerufen := false                ## durch Herbeirufung entstanden: zählt nicht für den Sieg
	## R121: Zauber, aus dem der Stapel entstand (Original: Herkunft Slot 0x90 -> Slot 8 = Zaubernummer), "" = keiner.
	## K-905: `_beschwoeren` setzt ihn für die per Zauber gerufenen Stapel (Elementare "Summon_Elementals", Phönix
	## "ConjurePhoenix", Insektenstock "SummonHive"); Herbeigerufene durch Fähigkeiten und das Elementare Gleichgewicht haben keinen.
	## Das Glücksrad gibt einem Stapel aus "ArcaneCrystal" (SPELL_ARCANE_CRYSTAL 0x11a) nie ein Plus. Der Arkane Kristall des
	## Ports ist ein Feldobjekt (`feldwirkungen`/`hindernisse`), nie ein Stapel -- das Glücksrad kann ihn nicht anvisieren, die
	## Prüfung bleibt also bis dahin ohne Wirkung (die Regel selbst ist am Stapelfeld getestet: test_emu_r121_gluecksrad).
	var herkunft_zauber := ""
	var im_portal := false              ## K-560: gerufen, wartet noch hinter seinem Portal (nicht im Feld)
	var runen_benutzt: Array = []
	var rune_im_zug := false            ## K-912: in diesem Zug wurde schon eine Rune gewirkt -- das Original erlaubt eine je Zug und Stapel
	var donnerschlag := false           ## R-992: Rune des Donnerschlags liegt auf dem naechsten Angriff (rune_wirken)
	var element := 0                    ## K-997: Elementmarke der Kreaturart (Rules_Rassen.kreatur_element), 0 = keine
	var satz_angriff := 0               ## R-745: Drachensatz (4 Teile) für Stufe-7-Kreaturen
	var satz_verteidigung := 0
	var tod_folge := 0                  ## K-999: wann er fiel (oberste Leiche)
	var leiche_weg := false             ## K-999: vom Seelentrinker verzehrt

	## Herkunft und Anführer (K-080): Auf einer Seite können zwei Armeen stehen --
	## die des Besucherhelden und die Garnison der Stadt. `herkunft` sagt, wohin
	## die Überlebenden zurückgehen; `anfuehrer` ist der Held, dessen Werte für
	## diesen Stapel gelten (null = der Held der Seite, `ohne_anfuehrer` = keiner).
	var herkunft := ""
	var anfuehrer = null
	var anfuehrer_eff: Dictionary = {}
	var ohne_anfuehrer := false

	## Kriegsmaschinen (K-040, Rules_Kriegsmaschinen): ein Stapel mit Anzahl 1,
	## der nicht für den Sieg zählt, nie vergilt und keine Heldenzuschläge bekommt.
	var ist_maschine := false
	var maschine := ""                  ## Kennung: ballista / first_aid_tent / ammo_cart
	var stufe := 0                      ## Kriegsmaschinen-Fertigkeit des Besitzers (0–3)
	var einsaetze := 0                  ## Zelt: verbleibende Einsätze
	var schuesse := 1                   ## Balliste: Schüsse je Zug
	var steuerbar := false              ## darf der Spieler sie lenken? (Fähigkeit)

	## Aktivierte Fähigkeiten (§8.4, K-190). `einsaetze` oben gehört dem Zelt; eine
	## Fähigkeit zählt **je Kennung**, weil ein Stapel mehrere haben kann.
	var ab_einsaetze: Dictionary = {}   ## Fähigkeitskennung -> schon verbraucht
	## Sturzangriff/Sturzflug: der Greif ist einen Zug lang weg und schlägt dann ein.
	var tauchgang: Dictionary = {}      ## {} oder {feld, mult, name}

	## K-963: In der Luft (Sturzangriff/Sturzflug) ist der Stapel für alle abwesend -- kein Ziel von Angriff, Schuss,
	## Einzel- oder Flächenzauber, belegt keine Zelle [Exe: Kampf::f_00b57250/f_00b57200/f_00b57100 -- Zustand 1
	## „abwesend“ nach dem Abflug, Kampf_Aktionen Fall 0x9a 0xb782f2]. Er bleibt in der Zeitleiste und zählt weiter.
	func abwesend() -> bool: return not tauchgang.is_empty()

	## Alle Felder, die dieser Stapel belegt.
	func felder() -> Array:
		var out := []
		for dx in range(groesse):
			for dy in range(groesse):
				out.append(feld + Vector2i(dx, dy))
		return out

	## R57 (K-330): Zorn des Waldes hebt die Verwurzelung **in der Abfrage** auf -- die
	## Faehigkeit bleibt in der Liste, nur die Antwort ist nein. Wer sie stattdessen entfernt,
	## gibt sie nach Kampfende nicht zurueck.
	## [Exe: Kampf::f_00b6e300 0x00b6e300; unbestaetigt]
	func hat(ab: String) -> bool:
		if ab == Rules_Faehigkeiten.WURZELN_AB \
				and Rules_Effects.has(effekte, Rules_Faehigkeiten.ZORN_DES_WALDES_EFFEKT):
			return false
		return faehigkeiten.has(ab)
	func wert(k: String) -> int: return int(daten.get(k, 0))

	## Schütze = Shots > 0 in den Daten (§6); der Nahkampfmalus gilt auch ohne Munition.
	func ist_schuetze() -> bool: return int(daten.get("Shots", 0)) > 0
	func kann_schiessen() -> bool:
		return schuss > 0 and Rules_Effects.mod(effekte, "forget_pct") < 1.0

	func gesamt_tp() -> int: return (anzahl - 1) * tp_je + tp_spitze

	## Effektive Werte inklusive Statuseffekte.
	func eff_angriff() -> float: return Rules_Effects.attack(effekte, float(wert("AttackSkill")))
	func eff_verteidigung() -> float:
		# K-540: Gepanzert -- Zauber und Effekte, die die Verteidigung senken, wirken nicht [Daten: Text].
		if Rules_Faehigkeiten.AKTIV and hat("ABILITY_ARMORED"):
			return maxf(0.0, float(wert("DefenceSkill")) + Rules_Effects.mod_ohne_senkung(effekte, "defence"))
		return Rules_Effects.defence(effekte, float(wert("DefenceSkill")))
	func eff_tempo() -> int: return Rules_Effects.speed(effekte, wert("Speed") + int(mini_bonus.get("tempo", 0)) + held_tempo)   # Wind (K-240), Befähigungen (R-100)
	func eff_initiative() -> float:
		return Rules_Effects.initiative(effekte, float(daten.get("Initiative", 10)))
	func eff_max_tp() -> int: return Rules_Magic.effective_max_hp(tp_je, res_uses)

	## Fliegt oder überwindet sonst die Mauer (§10.3: Flieger und Teleportierer).
	func fliegt(mit_belagerung: bool) -> bool:
		if bool(daten.get("Flying", false)): return true
		return mit_belagerung and Rules_Belagerung.ueberwindet_mauer(daten)


# ============================================================ Das Feld
var spalten := SPALTEN_FREI
var zeilen := ZEILEN_FREI
var stapel: Array = []                  ## alle Stapel beider Seiten
## K-840: die Armeen beider Seiten vor der Aufstellung ({Seite: [{key, count}]}). Die Merker der Autoaufstellung
## brauchen den Gegner, und der Angreifer steht vor dem Verteidiger. Szene und Schnellkampf setzen sie.
var armeen_vorab: Dictionary = {}
var portale: Array = []            ## K-560: Gerufene hinter ihrem Portal, noch nicht in `stapel`
var nach_id: Dictionary = {}            ## id -> Stapel
var besetzt: Dictionary = {}            ## Vector2i -> Stapel
var hindernisse: Dictionary = {}        ## Vector2i -> true (unpassierbar, §5)
var feldwirkungen: Dictionary = {}      ## R-010: Vector2i -> {art, schaden, bis, seite, ...} -- Feuerwall, Feuerfalle, Klingenwall, Kristall
var phoenix_gerufen := {0: false, 1: false}   ## R-010: „nur 1 Phönix" je Seite
## K-982: die zuletzt per Zauber gerufenen Stapel je Seite -- Neuwirken ersetzt sie [Exe: FUN_00d5ede0, FUN_00d5e940; R131]
var zauber_gerufen := {0: {}, 1: {}}


## K-982: trägt der Held der Gegenseite den Ring des Bannens? Dann halbieren sich Beschwörungen: Elementare max(1, n div 2),
## Phönix-TP int(TP) div 2 ohne Mindestwert (`elementar_zahl`, `phoenix_wert`) [Exe: FUN_00d5c4f0, FUN_00abcc40; bestätigt:
## Emulation (r131_ring_des_bannens, R-993)], Insektenstock-TP int(TP) div 2 ohne Mindestwert (`ring_halbiert`) [Exe: Konst::f_00c81b10
## 0x00c81f14-0x00c81f1f; bestätigt: Emulation (k905_manakosten, 360 Fälle, K-905)]. Der Ring-Zähler (Zähler > 0)
## [Exe: CHero::vslot198_o28 0x00c2e920] ist nicht emuliert, angenommen = Ring angelegt.
func ring_bannen_gegen(seite: int) -> bool:
	var g = helden.get(1 - seite)
	return g is Dictionary and Rules_Artifacts.equipped(g).has("RING_OF_UNSUMMONING")


## R128/R131: Zahl der gerufenen Elementare vor dem Wochenfaktor. n = max(1, Tabellenwert) abgeschnitten (maxss 1,0f,
## cvttss2si); mit Feueraffinität n = trunc(f32(n) · 1,4f) -- zur Null bei n = 5k eins weniger als ⌊1,4n⌋ (5 -> 6);
## mit dem Ring des Bannens am Gegenhelden max(1, n div 2).
## [Exe: FUN_00d5c4f0 0x00d5c563-0x00d5c572 (cvtdq2ps, mulss 0x00fdd1dc = 1,4f, cvttss2si); bestätigt: Emulation
## (r128_hypnose_teleport, r131_ring_des_bannens, R-993); die Feueraffinität nur im Gleitkommamodus zur Null (R169, R-997)]
static func elementar_zahl(wert: float, feuer: bool, ring: bool) -> int:
	var n := maxi(1, int(floor(wert)))
	if feuer: n = int(F.mul(float(n), F.naechst(1.4)))
	if ring: n = maxi(1, n / 2)
	return n


## K-905: der Wochenfaktor der Elementare (Woche des Elements): n + n/2 bei summon_mult 1,5 -- `FUN_00c76890` rechnet n + n/2 ganzzahlig,
## floor(n · 1,5) ist dasselbe. Die Trefferbedingung (welche Woche zu welchem Element) prüft der Aufrufer.
## [Exe: FUN_00c76890 0x00c76890; bestätigt: Emulation (r128_hypnose_teleport, 360 Trefferfälle, R-993)]
static func elementar_woche(n: int, woche: String) -> int:
	return int(floor(float(n) * float(Rules_Weeks.week(woche).get("summon_mult", 1.0))))


## K-905: Ring des Bannens am Insektenstock (und Kristall): das Feld wird durch 2 geteilt, abgeschnitten, ohne Mindestwert 1
## (cdq; sub eax,edx; sar eax,1 -- negativ rundet zur Null). Gilt nur mit angelegtem Ring (`ring`).
## [Exe: Konst::f_00c81b10 0x00c81f14-0x00c81f1f; bestätigt: Emulation (k905_manakosten, 360 Fälle, K-905)]
static func ring_halbiert(wert: int, ring: bool) -> int:
	return wert / 2 if ring else wert


## R131: ein Phönixwert aus ConjuredPhoenix.xdb [Daten: Health 300 + 30/Power, MinDamage 0 + 10/Power, MaxDamage
## 0 + 15/Power; die Glieder je Stufe und Wissen sind dort 0 und fehlen hier]: s = f32(f32(P · je_kraft) / Teiler) + Basis,
## geklemmt auf 0..10000 (FMin/FMax -- auch der Schaden), dann + 0,0001 und abgeschnitten (kein round()). Teiler =
## int(Tabellenwert des Zaubers bei Kraft 0) = 4/3/2/1. Die Ring-Halbierung der TP macht der Aufrufer (int(TP) div 2).
## [Exe: FUN_00abcc40/FUN_00abcd20/FUN_00abcdd0, Konst::f_00d5eac0; bestätigt: Emulation (r131_ring_des_bannens, R-993);
## float32 zur Null = Lesart der Befehlsliste (R169)]
static func phoenix_wert(p: int, teiler: int, basis: float, je_kraft: float) -> int:
	var s := F.add(F.div(F.mul(float(p), F.naechst(je_kraft)), float(maxi(1, teiler))), F.naechst(basis))
	s = clampf(s, 0.0, 10000.0)
	return F.trunc_i(F.add(s, 0.0001)) if F.RUNDUNG_ZUR_NULL else int(s + 0.0001)


## K-982: der vorige per Zauber gerufene Stapel dieser Art fällt (Neuwirken ersetzt ihn). Liefert ihn oder null.
func _gerufenen_ersetzen(seite: int, art: String):
	var alt = Dictionary(zauber_gerufen.get(seite, {})).get(art)
	if alt == null or not alt.lebt: return null
	schaden_anwenden(alt, alt.gesamt_tp())
	gefallen(alt)
	return alt
var seelenjaeger_stapel := {0: null, 1: null}  ## R-360: der gerufene Gespensterstapel des Seelenjägers je Seite
## S-660: Sonderbauten der Spieler je Seite ({altar: 0/1/2 oder -1 unbekannt, urchaos, schaedelhaufen}) -- die Karte setzt
## sie; ohne Angabe gilt -1 (Tests, Schnellkampf ohne Karte): keine Sperre der Elementarkette.
var sonderbauten := {0: {}, 1: {}}
func _altar_frei(seite: int) -> bool:
	return int(Dictionary(sonderbauten.get(seite, {})).get("altar", -1)) != 0
func _urchaos(seite: int) -> int:
	return int(Dictionary(sonderbauten.get(seite, {})).get("urchaos", 0))

## K-997: Saat und Woche der Elementmarken (die Karte setzt sie; -1 = keine Marken, dann keine Kette).
var element_saat := -1
var element_woche := 1
var kreaturen: Dictionary = {}          ## R-010: creatures.json für Beschwörungen -- `aufstellen` merkt es sich, der Darsteller setzt es
## R-010: Element der Elementare nach Geländeart [Annahme: Zuordnung; die Daten nennen nur „nach Gelände"].
## R-560: Elementare beschwören -- je Geländeart des Kampforts eine oder zwei Kandidaten, gleich wahrscheinlich gezogen
## mit dem Würfel des Kampfs [Exe: FUN_00d5e100 0x00d5e100, Tabelle 0x00d5e2a8; bestätigt: Emulation (r128_hypnose_teleport, 28 Fälle, R-993); Messung am Original: dieselbe
## Stelle rief fünfmal Erde, eine andere Heldin Luft -- passt zu Gras (Luft/Erde) und einem Würfel aus dem Kampfort].
## Straßen, kleines Wasser, TT_NONE und Unbekanntes: nur Erde. Feuerkrieger ruft immer Feuer (FUN_00d5c4f0).
const ELEMENTARE_JE_GELAENDE := {
	"TT_DIRT": ["Neutrals/Water_Elemental", "Neutrals/Earth_Elemental"],
	"TT_SUBTERRANEAN": ["Neutrals/Water_Elemental", "Neutrals/Earth_Elemental"],
	"TT_GRASS": ["Neutrals/Air_Elemental", "Neutrals/Earth_Elemental"],
	"TT_TAIGA": ["Neutrals/Air_Elemental", "Neutrals/Earth_Elemental"],
	"TT_SAND": ["Neutrals/Fire_Elemental", "Neutrals/Air_Elemental"],
	"TT_WASTELAND": ["Neutrals/Fire_Elemental", "Neutrals/Air_Elemental"],
	"TT_SNOW": ["Neutrals/Water_Elemental", "Neutrals/Air_Elemental"],
	"TT_BIG_WATER": ["Neutrals/Water_Elemental", "Neutrals/Air_Elemental"],
	"TT_LAVA": ["Neutrals/Fire_Elemental", "Neutrals/Earth_Elemental"],
	"TT_DWARVENMINES": ["Neutrals/Fire_Elemental", "Neutrals/Earth_Elemental"]}
const ELEMENTAR_VORGABE := "Neutrals/Earth_Elemental"
## R-560: Woche des Elements, in der die Beschwörung ×1,5 ruft [Exe: FUN_00c76890 0x00c76890, WEEK_OF_WATER/FIRE/EARTH/AIR
## gegen das Element der Kreatur; Rechnung n + n/2 bestätigt: Emulation (r128_hypnose_teleport, 360 Trefferfälle, Trefferbedingung aus der Sprungtabelle des Originals, R-993), Zuordnung Woche -> Element unbestätigt; die Zahl steht in Rules_Weeks „summon_mult“].
const ELEMENTAR_WOCHE := {"Neutrals/Fire_Elemental": "fire", "Neutrals/Water_Elemental": "water",
	"Neutrals/Earth_Elemental": "earth", "Neutrals/Air_Elemental": "air"}
## Insektenstock [Daten: 30_magie §5 -- TP 10/25/50/100, Ini 2/5/5/10 + 0,25P, Vert. = Heldenstufe, Stufe 8, Power 10 000].
const STOCK_TP := [10, 25, 50, 100]
const STOCK_INI := [2.0, 5.0, 5.0, 10.0]
## Beschworener Phönix [Daten: RPGStats/ConjuredPhoenix.xdb über 30_magie §5 -- TP 300+30P, Schaden 10P–15P, A/V 10+2L, Ini 15].
const PHOENIX_KEY := "Neutrals/Phoenix"


## W-150: Die Kreatur, die ein Beschwörungszauber ruft (Schlüssel wie in creatures.json) -- dieselbe Stelle für die
## Beschwörung im Kern und für den Effekt, mit dem sie im Darsteller erscheint. Leer, wenn der Zauber nichts ruft.
## R-560: Elementare nach den Kandidaten der Geländeart (ELEMENTARE_JE_GELAENDE), gezogen mit `rng`; ohne Würfel der
## erste. Mit Feuerkrieger immer Feuer [Daten-Text; Exe: FUN_00d5c4f0]. Der Kern zieht einmal in `zauber_beginnen`.
static func beschwoerung_kreatur(id: String, gelaende_art: String, held, rng: RandomNumberGenerator = null) -> String:
	match str(Rules_Magic.spell(id).get("base", id)):
		"Summon_Elementals":
			if held != null and Rules_Skills.wirkt(held, "HERO_SKILL_FIRE_AFFINITY"): return "Neutrals/Fire_Elemental"
			var kandidaten: Array = ELEMENTARE_JE_GELAENDE.get(gelaende_art, [ELEMENTAR_VORGABE])
			if kandidaten.size() == 1 or rng == null: return str(kandidaten[0])
			return str(kandidaten[rng.randi_range(0, kandidaten.size() - 1)])
		"ConjurePhoenix":
			return PHOENIX_KEY
	return ""
var graben: Dictionary = {}             ## Vector2i -> true (Belagerungsgraben)
var belagerung = null                   ## Rules_Belagerung.Zustand oder null
## K-480: Türme und Katapult in der Initiativleiste -- Kennung -> Bauwerk ("TURM_<Name>" -> Name, "KATAPULT"). Die Szene
## führt ihre Züge mit Darstellung (combat.gd._belagerungs_zug), `ausspielen` ohne (Schnellkampf).
var belagerungs_kaempfer: Dictionary = {}
var katapult_held = null                ## wessen Katapult: Schusszahl (Rules_Kriegsmaschinen.schuesse, R41)
var katapult_stufe := 0                 ## Kriegsmaschinen-Meisterschaft des Angreifers: Schaden (10_kampf §10.3)
## Fähigkeit „Katapult“: im Original zielt dann der Mensch selbst, sonst die Kampf-KI (R162). K-938: die Szene wartet dann
## auf den Klick auf ein Bauwerk und zeichnet ihn als Entscheidung des Katapults auf; der Schnellkampf und die KI-Seite
## zielen über `katapult_zielen`. Die Genauigkeit hängt nicht daran.
var katapult_zielt := false
## K-884: Kreaturenfähigkeiten wie im Original oder Überarbeitet (Port) -- Partie-Einstellung, Vorgabe aus
## `Rules_Faehigkeiten.ART_VORGABE` (GameData setzt sie je Partie, der Schnellkampf nimmt `opts.faehigkeiten_art`).
var faehigkeiten_art := Rules_Faehigkeiten.ART_VORGABE
func port() -> bool:
	return faehigkeiten_art == Rules_Faehigkeiten.ART_PORT
var katapult_genauigkeit := Rules_Belagerung.KATAPULT_GENAUIGKEIT_GRUND   ## K-946: Treffer auf das Ziel in % (R162)
var woche := ""                         ## laufende Mondwoche (Kampfwochen)
var gelaende := ""                      ## R-100: Geländeart des Kampffelds (TT_GRASS …), vom Aufrufer gesetzt; Vertrautes Gelände,
                                        ## Heimatgelände (K-550). combat.gd nimmt es aus combat_setup.gelaende, der Schnellkampf aus opts.
## K-650: gebaute Chaosportale (Infernal_Loom) in den Städten des Spielers, dem der Held der Seite gehört -- je Seite
## [0, 1]. Sie erhöhen den Anteil der Herbeirufung um 0,1 je Gebäude [Exe: R85, Rules_Rassen.gating_anteil]. Der
## Zähler hängt am Besitzer des Helden, nicht an der Stadt des Kampfes; Neutrale haben keine. Vom Aufrufer gesetzt:
## combat.gd aus combat_setup.webstuehle, der Schnellkampf aus opts.webstuehle.
var webstuehle := [0, 0]
## R-100: Eiszauber (Eisiger Tod) und die Feuerzauber des Meisters des Feuers [Daten-Text; Kennungen spells.json].
const EIS_ZAUBER := ["Ice_Bolt", "Frost_Ring", "DeepFreeze"]
const FEUER_ZERSETZUNG := ["Fireball", "Firewall", "Armageddon"]
var helden := {0: null, 1: null}
## K-994: Kraftübertragung je Seite -- {wert, stapel}; wirkt, solange der übertragende Stapel lebt [Exe: f_00b578a0].
var kraftzufuhr := {0: {}, 1: {}}
## K-987: Magie verderben am Helden -- je Seite die Kennungen der Schänder, die den Helden dieser Seite verdorben haben.
var held_verdorben := {0: [], 1: []}
var held_eff := {0: {}, 1: {}}
## Ragepunkte je Seite (Bastion, K-060). Der Vorrat gehört dem Helden, nicht dem Stapel.
## `rage_schwelle` ist die Stufe, die der Punktestand zuletzt erreicht hat: überschreitet er eine
## Schwelle, legt `rage_pruefen()` den Stufeneffekt an die Stapel, unterschreitet er sie, nimmt er
## ihn weg (K-350) -- die Stufe am Stapel wird nicht mehr aus den Punkten neu gerechnet.
var rage := {0: 0.0, 1: 0.0}
var rage_schwelle := {0: 0, 1: 0}
## Σ Power·Anfangszahl je Seite (Wut, §8.3) -- Maschinen und Phantome zählen nicht (K-030).
var armee_power := {0: 0, 1: 0}
## Ereignisse des letzten `schlagen` (Fähigkeiten, Lebensraub, Feuerschild): der Darsteller liest
## sie fürs Protokoll, der kopflose Lauf ignoriert sie.
var letzte_ereignisse: Array = []
## K-860: was der letzte `schlagen` tat -- für die Szene, die den Schlag nur noch zeigt: {angreifer, ziel, schaden, getoetet,
## glueck (-1/0/1), faktor, notizen, ins_leere, abgefangen (Blutrage), tp_vorher, fernkampf, vergeltung, tod (Ereignisse von
## `gefallen`, nur wenn der Schlag den Tod selbst gebucht hat)}.
var letzter_schlag: Dictionary = {}
## K-870: der Ablauf eines Schlagabtauschs für die Szene -- jeder Schritt, den nahkampf/schiessen/husarenangriff gehen, mit
## dem Stand danach. Nur mit `ablauf_an` (die Szene zeigt ihn nach); der Kern rechnet gleich, ob aufgezeichnet wird oder
## nicht. Schritte: heulen {stapel, neu, anzahl} · verspotten {stapel, von, zu} · schlag {rolle, schlag (letzter_schlag),
## ereignisse, nachher} · bewegen {stapel, weg} · rueckkehr {stapel, nach} · manoever {stapel, nach} · feigheit {fluchten}.
var ablauf_an := false
var ablauf: Array = []
var _rolle := "angriff"
## K-993: Angriffsart des laufenden Nahkampfs (Einäschern) -- `vergilt` und das Muster fragen sie [Exe: R4, R122].
var _angriffsart := ""
## K-450: Wie oft `ausspielen` einen Stapel mit 0 Kreaturen nachträglich abmelden musste. Soll 0 bleiben -- jede Zahl
## darüber heißt, dass ein Weg Kreaturen nimmt, ohne den Tod zu buchen (siehe `_tote_buchen`, Stolperstein 13.6).
var tote_nachgebucht := 0
## Kämpfer der Helden in der Initiativleiste (K-110) -- nur der kopflose Lauf legt sie hier an
## (`helden_aufstellen`); der Darsteller führt seine eigenen (`hero_combs`).
var held_comb := {0: null, 1: null}
var phantome := 0                       ## laufende Nummer der Phantomarmeen (P1, P2 …)
## Zuschläge einer ganzen Seite ohne Helden -- die Eigenart einer belagerten Stadt
## (S-090: Verteidiger A/V +1/+2, Angreifer −1/−2). Schlüssel attack, defence.
var seiten_bonus := {0: {}, 1: {}}


## Feldgröße festlegen. Muss **vor** Aufstellung und Raster geschehen — bei einer
## Belagerung ist das Feld 14 × 14 statt 12 × 10 (`00_stolpersteine.md` §10.1).
func feld_setzen(mit_belagerung: bool) -> void:
	spalten = SPALTEN_BELAGERUNG if mit_belagerung else SPALTEN_FREI
	zeilen = ZEILEN_BELAGERUNG if mit_belagerung else ZEILEN_FREI


func aufnehmen(s: Stapel) -> void:
	stapel.append(s)
	nach_id[s.id] = s
	# K-997: jede Kreatur trägt die Marke ihrer Art, Maschinen keine [Exe: Kampf::f_00b64e80 0x00b658d2]
	if element_saat >= 0 and not s.ist_maschine: s.element = Rules_Rassen.kreatur_element(s.key, s.daten, element_woche, element_saat)
	s.ab_einsaetze = {}                 # K-190: jeder Kampf beginnt mit vollen Einsätzen
	# K-590: Kreaturenmana = `SpellPoints` je **Stapel**, unabhaengig von der Stapelgroesse [Daten: creatures.json
	# SpellPoints; dass es nicht mit der Zahl waechst: Annahme -- die Zauberkraft der Kreaturen waechst mit ihr, das
	# Mana steht in den Daten als eine Zahl je Kreaturenart]. Hier, damit Aufstellung, Beschwoerung und Phantom es teilen.
	s.mana_max = maxi(0, int(s.daten.get("SpellPoints", 0)))
	# R-745: Sar-Issus (2 Teile) verdoppelt das Mana der Zauberer im Heer [Exe: Konst::f_00aba500; Daten:
	# Magis_2_Casters_SpellpowerMultiplier 2 -- der Name sagt Zauberkraft, der Code multipliziert das Mana]
	if s.mana_max > 0 and not s.ist_maschine: s.mana_max *= maxi(1, int(Rules_Artifacts.modifiers(held_von(s)).get("caster_mana_mult", 1)))
	s.mana = s.mana_max
	belegen(s)
	if not s.ist_maschine:
		armee_power[s.seite] = int(armee_power.get(s.seite, 0)) + s.wert("Power") * s.start_anzahl


func belegen(s: Stapel) -> void:
	for c in s.felder(): besetzt[c] = s


func freigeben(s: Stapel) -> void:
	for c in s.felder():
		if besetzt.get(c) == s: besetzt.erase(c)


## Stapel versetzen (Belegung mitführen).
func setzen(s: Stapel, ziel: Vector2i) -> void:
	freigeben(s)
	if ziel != s.feld: s.bewegt = true
	s.feld = ziel
	belegen(s)


## Einen Stapel versetzen, wenn das Zielfeld frei und im Feld ist (K-200). Liefert das
## Ereignis oder {} -- der Kern bucht die Belegung sofort, die Figur folgt im Darsteller.
##
## **Nicht verschiebbar**, wer `ABILITY_HOLD_GROUND` traegt und noch auf seinem Startfeld
## steht (`10_kampf.md` Zeile 341); `start_feld` wird zu jedem eigenen Zug neu gesetzt.
func versetzen(s: Stapel, ziel: Vector2i, grund: String = "") -> Dictionary:
	if s == null or not s.lebt: return {}
	if ziel == s.feld: return {}
	if Rules_Faehigkeiten.AKTIV and s.hat(Rules_Faehigkeiten.VERSETZEN_SPERRE) and s.feld == s.start_feld:
		return {}
	if versperrt(ziel, s.groesse, s): return {}
	var von := s.feld
	setzen(s, ziel)
	return {"art": "versetzt", "stapel": s, "von": von, "nach": ziel, "name": grund}


## Wohin ein Stapel vor `weg_von` flieht: so weit wie moeglich in der Gegenrichtung, bis
## das naechste Feld versperrt oder der Rand erreicht ist (Furcht, K-200). `s.feld`, wenn
## kein Schritt moeglich ist.
func flucht_ziel(s: Stapel, weg_von: Stapel) -> Vector2i:
	var d := Vector2i(signi(s.feld.x - weg_von.feld.x), signi(s.feld.y - weg_von.feld.y))
	if d == Vector2i.ZERO: d = Vector2i(1 if s.seite == 0 else -1, 0)
	var ziel := s.feld
	for _i in range(maxi(spalten, zeilen)):
		var naechstes := ziel + d
		if versperrt(naechstes, s.groesse, s): break
		ziel = naechstes
	return ziel


## Beschwoerung anderer (Erzdaemon, §8.4): versetzt **eine beliebige** Einheit in
## Bewegungsreichweite neben sich -- auch eine feindliche **[Daten: Text, 10_kampf.md
## Zeile 394]**. Der Kern prueft Reichweite, Belegung und die Verschiebesperre; **wer**
## gerufen wird, entscheidet der Aufrufer (Spieler oder KI).
func beschwoerung_anderer(att: Stapel, ziel: Stapel) -> Dictionary:
	if att == null or ziel == null or not att.hat("ABILITY_SUMMON_OTHER"): return {}
	# K-995: nicht auf Standhaltende und Maschinen; Reichweite nach dem Tempo des **Erzdämons**, Luftlinie; dorthin das
	# freie Nachbarfeld, das dem Ziel am nächsten liegt [Exe: Kampf_Aktionen Fall 0x141, Kampf::f_00b85800; Daten:
	# SummonOther_CalcDistanceIgnoreObstacles true, DistanceDecrease 0; Annahme: Gleichstand = erstes Feld statt Zufall]
	if ziel.ist_maschine or ziel.hat("ABILITY_HOLD_GROUND"): return {}
	if abstand(att, ziel) > att.eff_tempo(): return {}
	var felder: Array = []
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			if dx == 0 and dy == 0: continue
			var f: Vector2i = att.feld + Vector2i(dx, dy)
			if not versperrt(f, ziel.groesse, ziel): felder.append(f)
	felder.sort_custom(func(a, b): return Vector2(a - ziel.feld).length() < Vector2(b - ziel.feld).length())
	for f in felder:
		var ev := versetzen(ziel, f, "ABILITY_SUMMON_OTHER")
		if not ev.is_empty(): return ev
	return {}


# ============================================================ Geometrie
func im_feld(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < spalten and c.y < zeilen


## Ist der Ankerplatz für einen Stapel dieser Größe versperrt?
##
## Für das Tor macht es einen Unterschied, **wer** durch will: dem Verteidiger
## öffnet es sich, dem Angreifer erst, wenn es gefallen ist (§10.3). Ohne
## bekannten Stapel — also in der Aufstellung — gilt die strengere Sicht.
func versperrt(anker: Vector2i, groesse: int, ausser: Stapel = null) -> bool:
	var ist_verteidiger: bool = ausser != null and ausser.seite == 1
	for dx in range(groesse):
		for dy in range(groesse):
			var c := anker + Vector2i(dx, dy)
			if not im_feld(c): return true
			if hindernisse.has(c): return true
			if belagerung != null and not belagerung.begehbar(c, ist_verteidiger): return true
			var o = besetzt.get(c)
			if o != null and o != ausser: return true
			if not portale.is_empty():                       # K-560: ein offenes Portal hält sein Feld frei
				var p = portal_auf(c)
				if p != null and p != ausser: return true
	return false


## Tschebyschow-Abstand zwischen den nächstgelegenen Feldern beider Stapel (§1.1).
func abstand(a: Stapel, b: Stapel) -> int:
	var best := 1 << 30
	for ca in a.felder():
		for cb in b.felder():
			best = mini(best, maxi(absi(ca.x - cb.x), absi(ca.y - cb.y)))
	return best


## K-710: Quadrat des geraden (euklidischen) Abstands der naechsten Felder. Danach richtet sich der Distanzmalus
## des Fernkampfs -- am Original gemessen (24.09.2026): 6/0 voll, 6/1 halb, beim 2x2-Ziel zaehlt sein naechstes Feld.
## Chebyshev (`abstand`) bleibt fuer alles andere (Reichweiten, Praeziser Schuss, Nachbarschaft).
func abstand_quadrat(a: Stapel, b: Stapel) -> int:
	var best := 1 << 30
	for ca in a.felder():
		for cb in b.felder():
			var dx: int = ca.x - cb.x
			var dy: int = ca.y - cb.y
			best = mini(best, dx * dx + dy * dy)
	return best


func angrenzend(a: Stapel, b: Stapel) -> bool:
	return abstand(a, b) <= 1


## Stünde `s` mit dem Anker auf `anker`, wäre er dann an `t` angrenzend?
func anker_angrenzend(s: Stapel, anker: Vector2i, t: Stapel) -> bool:
	for dx in range(s.groesse):
		for dy in range(s.groesse):
			var c := anker + Vector2i(dx, dy)
			for ct in t.felder():
				if maxi(absi(c.x - ct.x), absi(c.y - ct.y)) <= 1: return true
	return false


func lebende() -> Array:
	var out := []
	for o in stapel:
		if o.lebt: out.append(o)
	return out


func gegner(s: Stapel) -> Array:
	var out := []
	for o in stapel:
		if o.lebt and o.seite != s.seite and not o.abwesend(): out.append(o)      # K-963: in der Luft kein Ziel
	return out


func gegner_angrenzend(s: Stapel) -> bool:
	for o in stapel:
		if o.lebt and o.seite != s.seite and not o.abwesend() and angrenzend(s, o): return true
	return false


# ============================================================ Bewegung
## Dijkstra über Ankerfelder: gerade 1, diagonal 1,41, Grenze ist das Tempo.
## Flieger überqueren besetzte Felder, landen aber nur auf freien.
##
## Ergebnis: `{Ankerfeld: {kosten: float, vorher: Vector2i}}`, ohne das Startfeld.
##
## I-550: dieselbe Rechnung wie vorher, Feld für Feld und in derselben Reihenfolge (Regeltest test_kampf_wegsuche hält
## die alte Fassung als Referenz). `versperrt` kommt erst, wenn der Weg zum Feld billiger wäre, für Flieger gar nicht
## (dort zählt die Antwort nicht), und je Feld nur einmal je Aufruf -- vorher trug diese Prüfung mit rund 260 Aufrufen
## je Wegsuche ein Drittel der Kernzeit (L-190). Die offene Liste bleibt in Einfügereihenfolge; ihre Kosten stehen
## daneben in einem Feld, gewählt wird wie bisher das erste Feld mit den kleinsten Kosten.
func erreichbar(s: Stapel) -> Dictionary:
	var tempo := float(s.eff_tempo())
	var fliegt := s.fliegt(belagerung != null)
	if kompiliert_erlaubt and _h5kern_da():
		return _erreichbar_kompiliert(s, tempo, fliegt)
	var g := s.groesse
	var kosten := {s.feld: 0.0}
	var vorher := {}
	var offen: Array = [s.feld]
	var offen_k := PackedFloat64Array([0.0])
	var in_offen := {s.feld: true}
	var gesperrt := {}                 # Feld -> bool, je Aufruf einmal (der Zustand ändert sich währenddessen nicht)
	while not offen.is_empty():
		var bi := 0
		var bk: float = offen_k[0]
		for i in range(1, offen_k.size()):
			if offen_k[i] < bk:
				bk = offen_k[i]
				bi = i
		var akt: Vector2i = offen[bi]
		offen.remove_at(bi)
		offen_k.remove_at(bi)
		in_offen.erase(akt)
		var k_akt: float = kosten[akt]
		for d in RICHTUNGEN:
			var nb: Vector2i = akt + d
			var k: float = k_akt + (DIAG_KOSTEN if d.x != 0 and d.y != 0 else 1.0)
			if k > tempo + 1e-6: continue
			if nb.x < 0 or nb.y < 0 or nb.x + g > spalten or nb.y + g > zeilen: continue
			if k >= float(kosten.get(nb, INF)): continue
			if not fliegt:
				var v = gesperrt.get(nb)
				if v == null:
					v = versperrt(nb, g, s)
					gesperrt[nb] = v
				if v: continue
			kosten[nb] = k
			vorher[nb] = akt
			if in_offen.has(nb):
				offen_k[offen.find(nb)] = k
			else:
				offen.append(nb)
				offen_k.append(k)
				in_offen[nb] = true
	var out := {}
	for f in kosten:
		if f == s.feld: continue
		var v = gesperrt.get(f)
		if v == null: v = versperrt(f, g, s)
		if not v:
			out[f] = {"kosten": kosten[f], "vorher": vorher[f]}
	return out


# ---------------------------------------------- L-190: kompilierte Wegsuche
## Die Schleife von `erreichbar` gibt es auch kompiliert (erweiterung/h5kern, C++ über godot-cpp): dieselbe Rechnung in
## derselben Reihenfolge, Prüfsumme für Prüfsumme gleich (test_kampf_wegsuche, probe_kernzeit). Geladen wird sie nur,
## wenn die DLL gebaut ist -- ohne sie rechnet der Kern wie bisher in GDScript, auch im Regeltestlauf (INV-10).
## `kompiliert_erlaubt = false` schaltet sie ab (Vergleich gegen die GDScript-Fassung).
const H5KERN_KONFIG := "res://erweiterung/h5kern/h5kern.gdextension"
const H5KERN_DLL := "res://erweiterung/h5kern/bin/h5kern.windows.template_release.x86_64.dll"
## T-971: unter Linux (Cloud-Sitzungen) dieselben Quellen als .so -- `_h5kern_da` nimmt die Bibliothek des Systems.
const H5KERN_SO := "res://erweiterung/h5kern/bin/libh5kern.linux.template_release.x86_64.so"
static var kompiliert_erlaubt := true
static var _h5kern := -1            # -1 ungeprüft, 0 nicht da, 1 geladen


## T-929: In der Export-EXE liegt die Erweiterung nicht im Paket (erweiterung/.gdignore, eine DLL laesst sich nicht aus dem
## PCK laden), sondern neben der EXE: `h5kern/h5kern.gdextension` mit relativem Pfad auf `h5kern/bin/<dll>` (EXE_BAUEN.bat).
static func _h5kern_konfig() -> String:
	var bibliothek := H5KERN_DLL if OS.get_name() == "Windows" else (H5KERN_SO if OS.get_name() == "Linux" else "")
	if bibliothek == "": return ""
	if FileAccess.file_exists(H5KERN_KONFIG) and FileAccess.file_exists(bibliothek): return H5KERN_KONFIG
	var neben := OS.get_executable_path().get_base_dir().path_join("h5kern")
	if FileAccess.file_exists(neben.path_join("h5kern.gdextension")) \
			and FileAccess.file_exists(neben.path_join("bin").path_join(bibliothek.get_file())):
		return neben.path_join("h5kern.gdextension")
	return ""


static func _h5kern_da() -> bool:
	if _h5kern < 0:
		_h5kern = 0
		var konfig := _h5kern_konfig()
		if konfig != "":
			if not ClassDB.class_exists(&"H5Kern"):
				GDExtensionManager.load_extension(konfig)
			if ClassDB.class_exists(&"H5Kern"):
				# dieselbe Reihenfolge der Richtungen wie RICHTUNGEN, sonst wäre `vorher` bei Gleichstand ein anderes Feld
				var r: PackedInt32Array = ClassDB.class_call_static(&"H5Kern", &"richtungen")
				var gleich := r.size() == 16
				for i in range(8):
					if gleich and (r[2 * i] != RICHTUNGEN[i].x or r[2 * i + 1] != RICHTUNGEN[i].y): gleich = false
				_h5kern = 1 if gleich else 0
	return _h5kern == 1


## Die Sperrmaske für `s` -- je Feld, was `versperrt(anker, groesse, s)` Feld für Feld prüft: Hindernis, Mauer
## (Belagerung, aus Sicht der Seite), fremder Stapel, offenes Portal. Die Anker und die Wegsuche rechnet H5Kern.
func _erreichbar_kompiliert(s: Stapel, tempo: float, fliegt: bool) -> Dictionary:
	var sperre := PackedByteArray()
	sperre.resize(spalten * zeilen)
	for c in hindernisse:
		if im_feld(c): sperre[c.x + c.y * spalten] = 1
	for c in besetzt:
		var o = besetzt[c]
		if o != null and o != s and im_feld(c): sperre[c.x + c.y * spalten] = 1
	for p in portale:
		if p == s: continue
		for c in p.felder():
			if im_feld(c): sperre[c.x + c.y * spalten] = 1
	if belagerung != null:
		var ist_verteidiger: bool = s.seite == 1
		for y in range(zeilen):
			for x in range(spalten):
				if not belagerung.begehbar(Vector2i(x, y), ist_verteidiger): sperre[x + y * spalten] = 1
	var r: Array = ClassDB.class_call_static(&"H5Kern", &"erreichbar", sperre, spalten, zeilen, s.feld, s.groesse, tempo, fliegt)
	var f: PackedInt32Array = r[0]
	var w: PackedFloat64Array = r[1]
	var out := {}
	for i in range(w.size()):
		out[Vector2i(f[4 * i], f[4 * i + 1])] = {"kosten": w[i], "vorher": Vector2i(f[4 * i + 2], f[4 * i + 3])}
	return out


## Weg vom Startfeld zum Ziel, aus einem Ergebnis von `erreichbar`. Ohne das Startfeld.
func pfad(erreichbare: Dictionary, ziel: Vector2i) -> Array:
	var p: Array = [ziel]
	while erreichbare.has(p[0]):
		p.push_front(erreichbare[p[0]].vorher)
	p.pop_front()
	return p


## K-996: der automatische Angriff der Berserkerwut -- das nächste Ziel (Abstand; bei Gleichstand das erste -- das Original würfelt [Exe: FUN_00d4d010;
## bestätigt: Emulation (r118_berserkerwut, R-993)], Port-Abweichung) unter den Feinden, dann unter den eigenen Stapeln; wer schießen kann, schießt auf den nächsten
## Feind, sonst hinlaufen und zuschlagen [Exe: FUN_00d4de00, FUN_00d4d010, f_00bcd5e0/f_00bcf5c0]. false = kein Ziel.
func _berserker_angriff(s: Stapel, rng: RandomNumberGenerator) -> bool:
	if not s.lebt or s.anzahl <= 0: return false
	var feinde: Array = stapel.filter(func(o): return o.lebt and o.anzahl > 0 and o.seite != s.seite and not o.ist_maschine)
	var eigene: Array = stapel.filter(func(o): return o.lebt and o.anzahl > 0 and o.seite == s.seite and o != s and not o.ist_maschine)
	if kann_schiessen(s) and not feinde.is_empty():
		feinde.sort_custom(func(a, b): return abstand(s, a) < abstand(s, b))
		schiessen(s, feinde[0], rng)
		return true
	var er := erreichbar(s)
	for liste in [feinde, eigene]:
		var bester = null
		var feld = null
		for t in liste:
			var f = angriffsfeld(s, t, er)
			if f == null: continue
			if bester == null or abstand(s, t) < abstand(s, bester): bester = t; feld = f
		if bester != null:
			if feld != s.feld: gehen(s, feld, rng)
			if s.lebt and s.anzahl > 0 and angrenzend(s, bester): nahkampf(s, bester, rng)
			return true
	return false


## K-995: die lebenden Schänder, die `s` verdorben haben.
func _verderber(s: Stapel) -> Array:
	for e in s.effekte:
		if e is Dictionary and str(e.get("id", "")) == MAGIE_VERDORBEN:
			return Array(e.get("schaender", [])).filter(func(i): return nach_id.get(i) != null and nach_id[i].lebt)
	return []

## K-995: Ausgang für den Zauber des verdorbenen Stapels (0 = nicht verdorben) [Exe: FUN_00d62c90; bestätigt: Emulation (r120_todesberuehrung, 6000 Fälle, R-993)]: Goblinstärke =
## Summe der Wochen der lebenden Schänder, Zielstärke = Wochen + 1.
func _magie_verderben_wurf(s: Stapel, rng: RandomNumberGenerator) -> int:
	var liste := _verderber(s)
	if liste.is_empty(): return 0
	var n_g := 0
	for i in liste: n_g += wochen(nach_id[i])
	return goblin_wurf(VERDERBEN_TABELLE, wochen(s) + 1, n_g, rng)

func _verderben_loesen(s: Stapel) -> void:
	for e in s.effekte.duplicate():
		if e is Dictionary and str(e.get("id", "")) == MAGIE_VERDORBEN: s.effekte.erase(e)

## K-995: Wochenstärke eines Stapels -- max(1, ⌊Zahl / Wochenwachstum⌋) [Exe: FUN_00aba5c0; bestätigt: Emulation (r120_todesberuehrung, über FUN_00d62c90/FUN_00dc3090, R-993)].
func wochen(s: Stapel) -> int:
	return maxi(1, int(s.anzahl / maxi(1, int(s.daten.get("WeeklyGrowth", 1)))))

## K-995: Der Würfel der Goblinfähigkeiten [Exe: FUN_00d626f0; bestätigt: Emulation (r120_todesberuehrung, 14241 Fälle, R-993)]: Starttabelle p (vier Anteile in Prozent), je Punkt
## Unterschied zwischen Ziel- und Goblinstärke wandern 5 % -- sind die Goblins stärker, vom höchsten Ausgang (mit noch
## ≥ 10 %) zum ersten, sonst vom niedrigsten zum vierten; dann Wurf 0..100 über die Summen. Liefert 1..4.
static func goblin_wurf(p_start: Array, n_ziel: int, n_goblin: int, rng: RandomNumberGenerator) -> int:
	var p: Array = p_start.duplicate()
	for i in range(absi(n_ziel - n_goblin)):
		if n_goblin > n_ziel:
			for j in [3, 2, 1]:
				if int(p[j]) >= 10: p[j] = int(p[j]) - 5; p[0] = int(p[0]) + 5; break
		else:
			for j in [0, 1, 2]:
				if int(p[j]) >= 10: p[j] = int(p[j]) - 5; p[3] = int(p[3]) + 5; break
	var wurf := rng.randi_range(0, 100) if rng != null else 50
	var summe := 0
	for j in 4:
		summe += int(p[j])
		if summe >= wurf: return j + 1
	return 4

const MAGIE_VERDORBEN := "DefileMagic"
const FALLE_TABELLE := [25, 25, 25, 25]
const VERDERBEN_TABELLE := [10, 40, 40, 10]

## K-995: eine feindliche Falle auf dem Weg (`weg` ohne Startfeld). Liefert {index, ausgang, feld} oder {}: Ausgang 1 hält am
## Fallenfeld, 2 zwei Felder weniger, 3 eines weniger, 4 Fehlzündung (die Zeitleiste des Stellers auf 0) [Exe: FUN_00dc3090;
## bestätigt: Emulation (r120_todesberuehrung, 4800 Fälle, R-993) für Zielstärke = Wochen + Stufe + 1 bei Aufwertung, den Verbrauch (die Exe setzt Byte +0x75 der Falle auf 0) und die Zeitleiste des Stellers nur bei Ausgang 4].
func _falle_auf_weg(s: Stapel, weg: Array, rng: RandomNumberGenerator) -> Dictionary:
	for i in weg.size():
		var c: Vector2i = weg[i]
		for dx in range(s.groesse):
			for dy in range(s.groesse):
				var f := c + Vector2i(dx, dy)
				var fw = feldwirkungen.get(f)
				if fw == null or str(fw.get("art", "")) != "falle" or int(fw.seite) == s.seite: continue
				var n_ziel := wochen(s) + int(s.wert("CreatureTier")) + (1 if bool(s.daten.get("Upgrade", false)) else 0)
				var aus := goblin_wurf(FALLE_TABELLE, n_ziel, int(fw.staerke), rng)
				feldwirkungen.erase(f)
				if aus == 4:
					var steller = nach_id.get(str(fw.get("steller", "")))
					if steller != null and steller.comb != null and atb != null: atb.set_atb(steller.comb, 0.0)
				return {"index": i, "ausgang": aus, "feld": f}
	return {}

## K-890: Gelaufene Felder einer Bewegung von `von` über `weg` (`pfad`) -- für Läufer die Schritte des Wegs (um Hindernisse
## herum mehr als der Abstand), für Flieger der Abstand (ihr Weg ist nur das Zielfeld). Bis K-890 zählte die Szene die
## Wegfelder (ein Flieger lief damit immer 1 Feld), der Kern den Abstand; Lanzenangriff, Schildwall, Beweglichkeit und
## Reiterangriff lasen also je nach Weg andere Zahlen.
func laufweite(von: Vector2i, weg: Array) -> int:
	if weg.is_empty(): return 0
	return maxi(weg.size(), abstand_felder(von, weg[weg.size() - 1]))


## Günstigstes erreichbares Feld, von dem aus `t` angreifbar ist — oder `null`.
## Steht `s` schon daneben, ist es das eigene Feld und kostet nichts.
## I-550: nur Anker, die überhaupt an `t` grenzen können -- ein Anker k der Größe gs grenzt höchstens an t, wenn
## k.x in [t.x − gs, t.x + gt] liegt und ebenso k.y (Tschebyschow 1 zwischen den Rechtecken). Die Wahl bleibt dieselbe:
## das erste Feld in der Reihenfolge von `erreichbare` mit den kleinsten Kosten.
func angriffsfeld(s: Stapel, t: Stapel, erreichbare: Dictionary):
	if angrenzend(s, t): return s.feld
	var bestes = null
	var beste_kosten := INF
	var x0: int = t.feld.x - s.groesse
	var x1: int = t.feld.x + t.groesse
	var y0: int = t.feld.y - s.groesse
	var y1: int = t.feld.y + t.groesse
	for k in erreichbare:
		if k.x < x0 or k.x > x1 or k.y < y0 or k.y > y1: continue
		if anker_angrenzend(s, k, t) and float(erreichbare[k].kosten) < beste_kosten:
			beste_kosten = float(erreichbare[k].kosten)
			bestes = k
	return bestes


# ============================================================ Angriffsrichtung (U-320)
## Im Original wählt die Lage der Maus im Zielfeld, von welcher Seite angegriffen wird – der Zeiger zeigt es mit einem
## von acht Richtungsschwertern (`Attack_Up` … `Attack_RightDown` [Daten: hwcursors/]); der eigene Stapel steht danach
## dort. Die acht Richtungen im Feldraster (x wie die Spalten, y wie die Zeilen), im Uhrzeigersinn ab +y.
const ANGRIFFS_RICHTUNGEN := [Vector2i(0, 1), Vector2i(1, 1), Vector2i(1, 0), Vector2i(1, -1), Vector2i(0, -1), Vector2i(-1, -1),
	Vector2i(-1, 0), Vector2i(-1, 1)]


## Sektor der Mauslage: `versatz` von der Mitte des Zielfelds in Feldeinheiten → Richtung zum Nachbarfeld, von dem aus
## angegriffen wird; acht Sektoren zu 45° [Annahme: gleich breit, das Original teilt das Sechseck in sechs]. In der
## Feldmitte gilt die Richtung zum Angreifer hin nicht – dann +y.
static func angriff_sektor(versatz: Vector2) -> Vector2i:
	if versatz.length() < 0.0001: return ANGRIFFS_RICHTUNGEN[0]
	var i := int(round(atan2(versatz.x, versatz.y) / (PI / 4.0)))
	return ANGRIFFS_RICHTUNGEN[posmod(i, 8)]


## Je machbarer Richtung um das Zielfeld `zelle` (ein Feld von `t`) der Anker, von dem aus `s` angreift: der Stapel
## deckt das Nachbarfeld in dieser Richtung, grenzt an `t` und ist erreichbar (oder steht schon dort). Bei mehreren
## Ankern (große Stapel) der billigste. {Richtung: Anker}.
func angriffs_richtungen(s: Stapel, t: Stapel, erreichbare: Dictionary, zelle: Vector2i) -> Dictionary:
	var aus := {}
	var ziel_felder: Array = t.felder()
	var kandidaten: Array = erreichbare.keys()
	if not kandidaten.has(s.feld): kandidaten.append(s.feld)
	for r in ANGRIFFS_RICHTUNGEN:
		var c: Vector2i = zelle + r
		if ziel_felder.has(c): continue
		var bester = null
		var kosten := INF
		for k in kandidaten:
			if c.x < k.x or c.y < k.y or c.x >= k.x + s.groesse or c.y >= k.y + s.groesse: continue
			if not anker_angrenzend(s, k, t): continue
			var kk := 0.0 if k == s.feld else float(erreichbare[k].kosten)
			if kk < kosten:
				kosten = kk
				bester = k
		if bester != null: aus[r] = bester
	return aus


## U-933: Angriff ohne Mauslage im Zielfeld -- der Klick auf die Kachel des Feindes in der Initiativleiste: vom nächsten
## erreichbaren Feld, das sind die kleinsten Wegkosten (wie `angriffsfeld`), steht der Angreifer schon daneben, bleibt er
## stehen; bei Gleichstand die erste Richtung in ANGRIFFS_RICHTUNGEN [Annahme]. {richtung, feld}, {} ohne machbares Feld
## (dann geschieht beim Klick nichts).
func angriff_naechstes_feld(s: Stapel, t: Stapel, erreichbare: Dictionary, zelle: Vector2i) -> Dictionary:
	var moeglich := angriffs_richtungen(s, t, erreichbare, zelle)
	var beste := {}
	var kosten := INF
	for r in ANGRIFFS_RICHTUNGEN:
		if not moeglich.has(r): continue
		var f: Vector2i = moeglich[r]
		var k := 0.0 if f == s.feld else float(erreichbare[f].kosten)
		if k < kosten:
			kosten = k
			beste = {"richtung": r, "feld": f}
	return beste


## Angriff aus der Richtung unter der Maus: {richtung, feld} – die gewünschte Richtung (angriff_sektor), wenn sie geht,
## sonst die machbare mit dem kleinsten Winkel dazu [Annahme: so zeigt das Original immer ein machbares Schwert]; {}
## ohne machbare Richtung.
func angriff_aus_richtung(s: Stapel, t: Stapel, erreichbare: Dictionary, zelle: Vector2i, versatz: Vector2) -> Dictionary:
	var moeglich := angriffs_richtungen(s, t, erreichbare, zelle)
	if moeglich.is_empty(): return {}
	var wunsch := angriff_sektor(versatz)
	if moeglich.has(wunsch): return {"richtung": wunsch, "feld": moeglich[wunsch]}
	var w0 := ANGRIFFS_RICHTUNGEN.find(wunsch)
	var beste: Vector2i = moeglich.keys()[0]
	var abstand_best := 99
	for r in moeglich:
		var d := posmod(ANGRIFFS_RICHTUNGEN.find(r) - w0, 8)
		d = mini(d, 8 - d)
		if d < abstand_best:
			abstand_best = d
			beste = r
	return {"richtung": beste, "feld": moeglich[beste]}


## U-320: Schießt `att` auf `def` mit Strafe (Entfernung, Mauer)? Dann zeigt das Original den Zeiger mit Zusatz
## (`Cursor_Shoot_Penalty` [Daten: hwcursors/]); die Strafe selbst rechnet schadens_mult.
func schuss_mit_strafe(att: Stapel, def: Stapel) -> bool:
	return Rules_Damage.ranged_multiplier({"distance": abstand(att, def), "distance_q": abstand_quadrat(att, def),
		"arena_length": Rules_Damage.ARENA_LENGTH_SIEGE if belagerung != null else Rules_Damage.ARENA_LENGTH_STANDARD,
		"behind_wall": belagerung != null and belagerung.schuss_ueber_mauer(att.feld, def.feld),
		"no_range_penalty": att.hat("ABILITY_NO_RANGE_PENALTY"),
		"range_penalty": att.hat("ABILITY_RANGE_PENALTY")}) < 1.0


# ============================================================ Anführer
## Der Held, dessen Werte für diesen Stapel gelten: sein eigener Anführer (zweite
## Armee einer Seite, K-080), sonst der Held der Seite -- oder keiner.
func held_von(s: Stapel):
	if s.ohne_anfuehrer: return null
	if s.anfuehrer != null: return s.anfuehrer
	return helden[s.seite]


## R-130/R-100: Zuschläge des Helden am Stapel -- TP (Protektor, Lindwurmbändiger) und Schnelligkeit
## (Aura der Schnelligkeit, Marsch der Golems, Vertrautes Gelände auf Gras [Daten: RoadHome], Todesmarsch
## bei der Belagerung als Angreifer [Annahme: Angreifer], Sturmwind des Gegners gegen Flieger). Am Stapel
## gemerkt, weil die Blutrage tp_je aus den Kreaturendaten neu rechnet und `eff_tempo` den Kampf nicht
## kennt. `aufstellen` ruft es; der Darsteller in `_place_army`, weil er seine Stapel selbst anlegt.
func zuschlaege_setzen(s: Stapel) -> void:
	if s.ist_maschine: return
	var tempo := 0
	if s.fliegt(false): tempo += int(Dictionary(held_eff.get(1 - s.seite, {})).get("enemy_flyer_speed", 0))
	var h = held_von(s)
	if h != null:
		var e: Dictionary = eff_von(s)
		var cb: Dictionary = Dictionary(e.get("creature_bonus", {})).get(s.key, {})
		s.spez_tp = int(cb.get("hp", 0))
		if s.spez_tp > 0:
			s.tp_je += s.spez_tp
			s.tp_spitze = s.tp_je
		tempo += int(e.get("speed", 0)) + int(cb.get("speed", 0))
		tempo += heimaterde_bonus(h, gelaende, int(Rules_Skills.zahl("HERO_SKILL_ROAD_HOME", "tempo")))
		if Rules_Skills.wirkt(h, "HERO_SKILL_DEATH_TREAD") and belagerung != null and s.seite == 0:
			tempo += int(Rules_Skills.zahl("HERO_SKILL_DEATH_TREAD", "tempo"))
		# R-745: Drachensatz (4 Teile) -- Stufe-7-Kreaturen +5 Angriff, +5 Verteidigung, +20 TP [Exe: Konst::f_00ab9920,
		# f_00ab9a40, f_00aba230; Daten: Dragonish_4_*]
		var am: Dictionary = Rules_Artifacts.modifiers(h)
		if am.has("tier7_attack") and int(s.wert("CreatureTier")) == 7:
			s.satz_angriff = int(am.get("tier7_attack", 5)); s.satz_verteidigung = int(am.get("tier7_defence", 5))
			s.tp_je += int(am.get("tier7_hp", 20)); s.tp_spitze = s.tp_je
	# R-745: Todesumarmung (2 Teile) beim Gegner -- Tempo −1 [Exe: Konst::f_00b6cdb0 0x00b6d085]
	if Rules_Artifacts.satz(helden.get(1 - s.seite), "death_embrace") >= 2:
		tempo += int(Rules_Artifacts.modifiers(helden.get(1 - s.seite)).get("enemy_speed", -1))
	s.held_tempo = tempo


## Die wirksamen Werte dazu (Rules_Modifiers.hero_effective).
func eff_von(s: Stapel) -> Dictionary:
	if s.ohne_anfuehrer: return {}
	if s.anfuehrer != null: return s.anfuehrer_eff
	return held_eff[s.seite]


## K-947: Der Magieschutz des Heldenstands (Befähigung Schutz +15 %, Bannbrecher, Resistenz …, Rules_Modifiers
## `magic_proof_pct`) senkt den Schaden, den die Kreaturen des Helden durch magische Angriffe erleiden. Anteil 0..1, wird
## wie ein Mini-Artefakt-Schutz mit dem natürlichen Schutz der Kreatur zu `N + (1 − N)·P` verbunden.
## [Daten-Text: 20_helden §Verteidigung „um 15 %“; Beleg K-949: Feuerball 140 → 120, 84 → 72, Ballistenfeuer 60 → 51 gegen
## Gilraen; 0,85 ergibt 119/71/51 -- zwei der drei Zahlen liegen um 1 höher, Ursache offen]
## K-907: Ursache geklärt -- das Original gibt den Anteil als 1 − Behalten in float32 zurück (Schutz: Behalten 0,85f,
## Anteil 0,14999998), WiderstandWurf schneidet ihn auf r = 14 ganze Prozent ab, und der Zauberschaden schneidet ab
## (Rules_Magic.reduce_damage): 140/84/60 → 120/72/51 wie gemessen. Der additive Prozentwert des Ports bleibt (das
## Original multipliziert die Behalten-Faktoren, Port-Lesart). [Exe: Konst::f_00b869b0 0x00b869b0 (Fertigkeit 0x25
## → 0,85; Rückgabe fld1 − FMax(0, FMin(Behalten, 1))); Rundung bestätigt: Emulation (k907_zauberschaden, K-907) und
## Original (K-949: 120/72/51)]
func heldenmagieschutz(o: Stapel) -> float:
	var pct := float(eff_von(o).get("magic_proof_pct", 0))
	return F.sub(1.0, F.naechst(clampf(1.0 - pct / 100.0, 0.0, 1.0)))


## R19 Schritt 3 (K-320): der Bonus, wenn die Kennung der zweiten Konstantentabelle
## zutrifft -- `[Annahme]` des Befunds: Heimatgelaende (`NativeTerrain` im Ritterblock).
## Der Wert ist gelesen (+1); der Ausloeser steht seit K-550 in HEIMATGELAENDE.
const HEIMATGELAENDE_BONUS := 1

## K-550: das Heimatgelände je Fraktion (`_faction` in creatures.json) -- das Standardgelände ihrer Rasse im
## Zufallskartengenerator [Daten: a2p1 GameMechanics/RefTables/RMGPresetTable.xdb, DefaultTile je RACE_* → Type des
## AdvMapTile]; die Duell-Arenen ordnen dieselben Gelände denselben Städten zu (Grass → Zuflucht und Sylvaner, Lava →
## Inferno, Dirt → Nekropolis, Subterra → Dungeon, Sand → Akademie, Snow → Zwerge) [Daten: DuelArenasTable.(DuelArenas)].
## Gemessen auf Gras: Zuflucht und Sylvaner +1 Angriff und +1 Verteidigung, Zwerge, Akademie und Inferno nicht
## [Messung Original 3.1, I-430]. Neutral aufgestellte Kreaturen tragen die Fraktion ihrer Herkunft (der neutrale
## Windtänzer bekam den Bonus); echte Neutrale (Elementare, Wölfe …) haben keine Heimat. Die Zwergenarena
## „Subterra_Dwarven“ (Duelle) deutet auf ein zweites Gelände der Zwerge (Minen) -- nicht übernommen [offen].
const HEIMATGELAENDE := {"Haven": "TT_GRASS", "Preserve": "TT_GRASS", "Academy": "TT_SAND", "Dungeon": "TT_SUBTERRANEAN",
	"Necropolis": "TT_DIRT", "Inferno": "TT_LAVA", "Dwarf": "TT_SNOW", "Orcs": "TT_TAIGA"}


## Steht der Stapel auf dem Heimatgelände seiner Fraktion (K-550)? Ohne bekanntes Gelände (Duell, Tests) nie; der
## Schalter `auf_heimatgelaende` setzt den Bonus auch ohne Gelände.
func heimisch(s: Stapel) -> bool:
	if s.auf_heimatgelaende: return true
	if gelaende == "" or s.ist_maschine: return false
	return str(HEIMATGELAENDE.get(s.fraktion, "")) == gelaende

## R19 Schritt 9 (K-320): liegt der Nekromanten-Satz-Malus an, wird der **ganze** Wert mit
## `(1 - p/100)` multipliziert. `p` steht in der Konstantentabelle bei 0x1198, und der Name
## an diesem Offset ist im Befund ausdruecklich **nicht gesichert**; unsere zehn Artefakt-
## saetze `[Daten: data/artifacts.json]` kennen keinen Nekromanten-Malus. Deshalb ein
## Prozentwert je Kampf, Vorgabe 0 -- die Rechnung steht, die Zahl erfindet niemand.
var satz_malus_pct := 0.0

func satz_malus_faktor() -> float:
	return 1.0 - satz_malus_pct / 100.0


## R2 (K-340): die vier Befaehigungen des Gluecksswurfs. Sie stehen hier und nicht in
## `rules/damage.gd`, weil dort reine Rechnung liegt -- ein Mathematikmodul soll keine
## Helden kennen (INV-2). Alle vier sind in `data/skills.json` **perks**, keine skills.
const ABSOLUTES_GLUECK_PERK := "HERO_SKILL_ABSOLUTE_LUCK"
const ABSOLUTER_SCHUTZ_PERK := "HERO_SKILL_ABSOLUTE_PROTECTION"
const ELFENGLUECK_PERK := "HERO_SKILL_ELVEN_LUCK"
const GLUECKSSTREICH_PERK := "HERO_SKILL_LUCKY_STRIKE"
## Der Wurfmodus des Kampfes (R2 Punkt 5: `CCombat`-Feld 0xa8, `CCombatRollModeCmd`):
## 1 = jeder Wurf gelingt, 2 = keiner. Fuer Proben und Aufzeichnungen, Vorgabe 0.
var wurfmodus := 0


## NZ4/R47: Hat der Held der auslösenden Einheit den Glücksstreich? Das Original fragt HasSkill(32) am Helden der Seite
## der übergebenen Einheit (Einheit -> Seite -> Held); der Port nimmt den Helden, dessen Werte für den Stapel gelten.
## [Exe: Regeln::FaehigkeitWurf 0x00bb9ed0, Regeln::Trefferchance_Setzen 0x00bc3ae0; bestätigt: Emulation
## (nz4_faehigkeitswurf_gluecksstreich, R-993)]
func gluecksstreich(s: Stapel) -> bool:
	return s != null and Rules_Skills.has_perk(held_von(s), GLUECKSSTREICH_PERK)

## Die Gluecksumstaende eines Schlags, aufgeloest aus den Helden beider Seiten (R2).
## Oeffentlich, damit der Regeltest sie pruefen kann, ohne einen Kampf zu spielen.
func glueck_opts(att: Stapel, def: Stapel) -> Dictionary:
	var ha = held_von(att) if att != null else null
	var hv = held_von(def) if def != null else null
	return {
		"wuerfelt": att == null or not att.ist_maschine,
		"absolutes_glueck": Rules_Skills.has_perk(ha, ABSOLUTES_GLUECK_PERK),
		"absoluter_schutz": Rules_Skills.has_perk(hv, ABSOLUTER_SCHUTZ_PERK),
		"elfenglueck": Rules_Skills.has_perk(ha, ELFENGLUECK_PERK),
		"wurfmodus": wurfmodus,
	}


## Heimaterde (HERO_SKILL_ROAD_HOME): Tempobonus der Kreaturen auf dem Heimatgelaende des Helden. Das Original klammert
## den Bonus auf >= 0 (`cmovle`, 0x00b6ceb1) -- mit dem Datenwert 2 folgenlos, nur mit negativen Konstanten erreichbar.
## [Exe: 0x00b6ceb1; bestätigt: Emulation (r116_befaehigungen_rest, R-993)]
static func heimaterde_bonus(h, gelaende: String, bonus: int) -> int:
	if not Rules_Skills.wirkt(h, "HERO_SKILL_ROAD_HOME") or gelaende != str(Rules_Skills.PERK_DATEN.HERO_SKILL_ROAD_HOME.gelaende):
		return 0
	return maxi(0, bonus)


# ============================================================ Vergeltung
## Schlägt `def` zurück, wenn `att` ihn im Nahkampf angreift? (§5)
##
## Kein Rückschlag bei „Keine Feindvergeltung", bei Schlag-und-Rückkehr (der
## Angreifer steht danach nicht mehr da), gegen Geblendete und gegen Verwirrte,
## die ihre Vergeltung vergessen. Sonst genau einmal je eigenem Zug — oder
## beliebig oft mit „Unbegrenzte Vergeltung".
## R4 (K-320) nennt **fuenfzehn** Bedingungen in Pruefreihenfolge; sie stehen hier in
## derselben Ordnung und mit den Nummern des Befunds, damit sich beides nachlesen laesst.
## `angriffsart` ist im Original die Zaubernummer der Angriffsart, im Port die Kennung der
## ausloesenden Faehigkeit; leer = gewoehnlicher Schlag. Kein Aufrufer nennt sie bisher,
## der Vorgabewert haelt das alte Verhalten.
## Nah- und Fernkampf laufen ueber **eine** Pruefliste (`_vergeltung_pruefliste`), wie im Original eine Funktion:
## Punkte 1-6 und 8-14 in beiden, Punkt 7 nur fern, Punkt 15 (Feigheit) nur nah (R-993).
## [Exe: Regeln::VergeltungPruefen 0x00bca9b0; bestätigt: Emulation (r4_vergeltung, R-993) -- Kontrollfluss, Reihenfolge,
## Zaubernummern, Stufengrenzen und Grundtexte; die Bedeutung der Steckplaetze 23/120/121 und FUN_00d84640 bleibt unbestaetigt]
##
## Was der Port **nicht** abbilden kann, steht benannt statt geraten:
##   * Punkt 5 (Hypnose desselben Spielers), 6 (laufende Herbeirufung), die Ausnahme zu 9
##     (Vorbereitung + Kennzeichen 0x6f4) und 11 (Unsichtbarkeit) haengen an Effekten, die
##     der Port nicht fuehrt.
##   * Punkt 8 sind **zwei getrennte Sperren** (K-996, R-993; keine Ausnahme zur Blindheit): Berserkerwut am Angreifer
##     ab Effektstufe 2, Blindheit am Verteidiger ab Effektstufe 3 (Stufe = Feld +0x20 des Effekts). Was diese Stufe im
##     Spiel ist (Meisterschaft 0..3 oder 1..4?), ist ungemessen, und unser `level` ist der Zauberkreis -- der Port
##     sperrt deshalb bei **jeder** Stufe. Benannte Luecke, nicht geraten (test_emu_r4_vergeltung: berserker_stufe,
##     blind_stufe).
##   * Die Ausnahme zu Punkt 14 (fuenftes Argument + ABILITY_BLADE_BARRIER) ist doppelt
##     wirkungslos: das Argument ist ungelesen, und die Faehigkeit traegt keine Kreatur
##     unserer Daten.
##   * Punkt 15 prueft zusaetzlich eine Position (`FUN_00d84640`, Inhalt ungelesen). Die
##     Feigheit wirkt hier weiter unbedingt -- eine erfundene Positionsbedingung waere
##     schlechter als eine benannte Luecke.
func vergilt(att: Stapel, def: Stapel, angriffsart: String = "") -> bool:
	if att == null or def == null: return false
	# Nicht in VergeltungPruefen (R4, R-993); sie koennen beim Aufrufer liegen, der ungelesen ist -- bleiben deshalb:
	# K-670: eben übergelaufen -- der Getroffene steht jetzt auf der Seite des Angreifers und schlägt nicht zurück.
	if def.uebergelaufen and def.seite == att.seite: return false
	# Schlag und Rueckkehr (§5): keine Vergeltung; die Rueckkehr selbst kommt erst nach der ganzen Schlagfolge (R47).
	if att.hat("ABILITY_STRIKE_AND_RETURN"): return false
	return _vergeltung_pruefliste(att, def, angriffsart, false)


## Vergilt `def` einen Fernangriff mit einem eigenen Schuss? (§5 Ranged Retaliate, K-030):
## Sukkubus-Linie, nicht im Nahkampf gebunden, schussbereit, Vergeltung übrig. Dieselbe Pruefliste wie `vergilt`
## (R4, R-993: vorher fehlten hier die Punkte 2, 3/4/10, 8 Berserkerwut, 12, 13 und 14).
func vergilt_fern(att: Stapel, def: Stapel, angriffsart: String = "") -> bool:
	if att == null or def == null: return false
	# Port-Schalter und Stellung (nicht im Nahkampf gebunden): nicht in VergeltungPruefen, Aufrufer ungelesen -- bleiben.
	if not Rules_Faehigkeiten.AKTIV or gegner_angrenzend(def): return false
	return _vergeltung_pruefliste(att, def, angriffsart, true)


## R4: die eine Pruefliste des Originals, Nummern des Befunds in Pruefreihenfolge. `fern` = Fernangriff
## (Punkt 7 nur fern, Punkt 15 nur nah). Liefert, ob `def` vergilt.
## [Exe: Regeln::VergeltungPruefen 0x00bca9b0; bestätigt: Emulation (r4_vergeltung, R-993)]
func _vergeltung_pruefliste(att: Stapel, def: Stapel, angriffsart: String, fern: bool) -> bool:
	# 1. Kein Verteidiger, oder sein Steckplatz 23 (Kriegsmaschine: Kennzeichen an -0x18, im Port `ist_maschine`).
	#    Die Maschinenpruefung am **Angreifer** kennt VergeltungPruefen nicht; sie bleibt, weil der Aufrufer ungelesen
	#    ist (ruft er die Pruefung bei Maschinenschuessen, vergaelte ein Schuetze mit Gegenwehr auf Entfernung, Punkt 7).
	if def == null or def.ist_maschine or att.ist_maschine: return false
	# 2. Rune der Kampfeswut am Angreifer.
	if Rules_Effects.has(att.effekte, Rules_Faehigkeiten.RUNE_KAMPFESWUT_EFFEKT): return false
	# 3., 4., 10. Angriffsarten, die keine Vergeltung zulassen.
	if angriffsart != "" and Rules_Faehigkeiten.KEINE_VERGELTUNG_ARTEN.has(angriffsart): return false
	# 7. Fernangriff: nur mit Gegenwehr auf Entfernung (34) und Schuss (Steckplatz 120: Schuss uebrig oder Munitionswagen).
	if fern and (not def.hat("ABILITY_RANGED_RETALIATE") or not def.ist_schuetze() or not kann_schiessen(def)): return false
	# 8. Zwei getrennte Sperren (K-996): Berserkerwut am Angreifer, dann Blindheit am Verteidiger -- die Stufengrenzen
	#    (>= 2 / >= 3) sind die benannte Luecke im Kopf von `vergilt`.
	if Rules_Effects.has(att.effekte, Rules_Faehigkeiten.BERSERKERWUT_EFFEKT): return false
	if Rules_Effects.flag(def.effekte, "blind"): return false
	# 9. Keine Feindvergeltung.
	if att.hat("ABILITY_NO_ENEMY_RETALIATION"): return false
	# 12. Ein schlafendes Ziel vergilt nie -- anders als Blindheit **ohne** Stufe.
	if Rules_Effects.has(def.effekte, "Sleep"): return false
	if Rules_Faehigkeiten.AKTIV:
		# 13. Flinker Streich gegen ein verlangsamtes Ziel.
		if att.hat("ABILITY_FAST_ATTACK") and Rules_Effects.has(def.effekte, "Slow"): return false
		# 15. Feigheit, nur im Nahkampf: der Goblin flieht statt zu vergelten (die Flucht selbst: `feigheit_fluchten`, K-620).
		if not fern and def.hat("ABILITY_COWARDICE"): return false
	# 14. Vergeltung uebrig? Vergessen ab Staerke 1 nimmt sie ganz.
	if Rules_Effects.mod(def.effekte, "forget_pct") >= 1.0: return false
	return def.vergeltungen > 0 or def.hat("ABILITY_UNLIMITED_RETALIATION")


# ============================================================ Schaden
## Der Schadensmultiplikator eines Angriffs — **die einzige Stelle**, an der er
## entsteht. Vorher rechneten ihn `combat.gd` und `ki_schnellkampf.gd` getrennt,
## und sie konnten auseinanderlaufen (KOL-001).
##
## `ranged` = Fernangriff. `entfernung` nur dafür nötig.
## Liefert `{mult, notizen}` — die Notizen sind die Begründungen fürs
## Kampfprotokoll. Sie stehen hier und nicht im Darsteller, weil sie die
## *Regel* benennen; wer die Regel ändert, ändert die Begründung mit.
func schadens_mult(att: Stapel, def: Stapel, ranged: bool, entfernung: int = 0) -> Dictionary:
	var m := 1.0
	var notizen: Array = []
	if ranged:
		# Der Distanzmalus misst den geraden Abstand der Felder (K-710), nicht `entfernung` (Chebyshev) -- alle
		# Aufrufer uebergeben ohnehin den Abstand der aktuellen Felder.
		m = Rules_Damage.ranged_multiplier({"distance": entfernung, "distance_q": abstand_quadrat(att, def),
			"arena_length": Rules_Damage.ARENA_LENGTH_SIEGE if belagerung != null
				else Rules_Damage.ARENA_LENGTH_STANDARD,
			"behind_wall": belagerung != null and belagerung.schuss_ueber_mauer(att.feld, def.feld),
			"no_range_penalty": att.hat("ABILITY_NO_RANGE_PENALTY"),
			"range_penalty": att.hat("ABILITY_RANGE_PENALTY")})
	elif att.ist_schuetze():
		m = Rules_Damage.ranged_multiplier({"is_melee": true,
			"no_melee_penalty": att.hat("ABILITY_NO_MELEE_PENALTY"),
			"range_penalty": att.hat("ABILITY_RANGE_PENALTY")})
	# Kampfwoche: Woche der Macht erhöht den nicht-magischen Schaden.
	if woche != "":
		var w := Rules_Weeks.physischer_schaden_mult(woche)
		if w != 1.0:
			m *= w
			notizen.append("%s ×%.1f" % [Rules_Weeks.original_name(woche), w])
	# K-540: Magie Dämpfen -- ein benachbarter eigener Kampfmagier schützt vor den Schüssen der Magier völlig [Daten: Text].
	if ranged and Rules_Faehigkeiten.AKTIV and att.hat(Rules_Faehigkeiten.MAGIE_DAEMPFEN_MAGIER) \
			and _nachbar_mit(def, "ABILITY_ELDRITCH_AURA", true):
		m = 0.0
		notizen.append("Magie Dämpfen: kein Schaden")
	# Großer Schild halbiert Fernkampfschaden (§3.1 Schritt 5, §6).
	if ranged and def.hat("ABILITY_LARGE_SHIELD"):
		m *= Rules_Damage.RANGED_MELEE_PENALTY
		notizen.append("Großer Schild ×0.5")
	elif ranged and Rules_Faehigkeiten.AKTIV and _nachbar_mit(def, "ABILITY_SHIELD_OTHER", true):
		# Schild des Anderen (§6): ein Nachbar mit der Fähigkeit deckt wie ein Großer Schild [Annahme: ×0,5].
		m *= Rules_Damage.RANGED_MELEE_PENALTY
		notizen.append("Schild des Anderen ×0.5")
	# Kampfrausch und Heftige Vergeltung (§5, K-030): der Vergeltende schlägt härter.
	if Rules_Faehigkeiten.AKTIV and att.vergeltungen_folge > 0 and att.hat("ABILITY_BATTLE_FRENZY"):
		m *= pow(Rules_Faehigkeiten.KAMPFRAUSCH_BASIS, att.vergeltungen_folge)
		notizen.append("Kampfrausch ×%.2f" % pow(Rules_Faehigkeiten.KAMPFRAUSCH_BASIS, att.vergeltungen_folge))
	return {"mult": m, "notizen": notizen}


## Hat der Stapel einen angrenzenden Nachbarn mit dieser Fähigkeit? `eigene` = nur dieselbe Seite.
func _nachbar_mit(s: Stapel, ab: String, eigene: bool) -> bool:
	for o in stapel:
		if o == s or not o.lebt or not o.hat(ab): continue
		if eigene and o.seite != s.seite: continue
		if angrenzend(s, o): return true
	return false


## K-884 Nr. 5 [Annahme: Port-Strategie]: Präsenz des Kommandanten erreicht im Port jeden Goblin und Ork des eigenen
## Heeres, nicht nur die Nachbarn (die Nachbarregel bleibt daneben bestehen).
func _kommandant_im_heer(s: Stapel) -> bool:
	if not port() or not Rules_Faehigkeiten.gruenhaut(str(s.key)): return false
	for o in stapel:
		if o != s and o.lebt and o.seite == s.seite and o.hat("ABILITY_PRESENCE_OF_COMMANDER"): return true
	return false


## K-884 Nr. 8 [Annahme: Port-Strategie]: im Port verstärkt das Feuermal **jeden** eintreffenden Feuerschaden, nicht nur
## Feuerzauber (dort wirkt es wie bisher über `fire_taken_mult`). `dmg` ist der Schaden nach dem Feuerschutz.
func feuermal_port(s: Stapel, dmg: int) -> int:
	if not port() or dmg <= 0: return dmg
	var mal := Rules_Effects.mod(s.effekte, "fire_taken_mult")
	return int(round(float(dmg) * mal)) if mal > 0.0 else dmg


## K-884 Nr. 8: das Feuermal als Effekt -- im Port ×2,5 statt ×2, Dauer wie im Original.
func feuermal_effekt() -> Dictionary:
	return Rules_Effects.make("Mark_of_Fire", "Feuermal", Rules_Faehigkeiten.FEUERMAL_ZUEGE, false,
		{"fire_taken_mult": Rules_Faehigkeiten.PORT_FEUERMAL_MULT if port() else Rules_Faehigkeiten.FEUERMAL_MULT})


## Symbiose: das Ziel muss ein Treant sein [Daten: RPGStats.json TreeanUnionTargetBaseCreature]; im Port (K-884 Nr. 13,
## `w.ziele`) auch ein Einhorn [Annahme: Port-Strategie].
func _symbiose_ziel(ziel: Stapel, w: Dictionary) -> bool:
	for teil in w.get("ziele", ["TREANT"]):
		if str(ziel.daten.get("_id", "")).to_upper().contains(str(teil)) or str(ziel.key).to_upper().contains(str(teil)):
			return true
	return false


## Munition stehlen: wer den Schuss bekommt. Im Original der Poltergeist selbst; im Port (K-884 Nr. 4 [Annahme:
## Port-Strategie]) der eigene Schütze mit der größten Macht (Power × Zahl, bei Gleichstand der erste), sonst er selbst.
func _munition_empfaenger(s: Stapel) -> Stapel:
	if not port(): return s
	var bester: Stapel = null
	var macht := -1
	for o in stapel:
		if o == s or not o.lebt or o.anzahl <= 0 or o.seite != s.seite or o.ist_maschine or not o.ist_schuetze(): continue
		var m: int = int(o.daten.get("Power", 0)) * o.anzahl
		if m > macht:
			macht = m
			bester = o
	return bester if bester != null else s


## Willkürliches Zaubern nach Lage (K-884 Nr. 12 [Annahme: Port-Strategie]): der erste Zauber der Liste der Zielseite,
## den das Ziel annimmt (`gueltig`) und noch nicht trägt -- Vergesslichkeit nur auf Schützen, Blutdurst nicht auf
## Schützen, Bannen nur bei einem Fluch. "" = keiner passt, dann wie im Original zufällig.
func _zauber_nach_lage(s: Stapel, ziel: Stapel, gueltig: Array) -> String:
	var liste: Array = Rules_Faehigkeiten.PORT_DSCHINN_EIGEN if ziel.seite == s.seite else Rules_Faehigkeiten.PORT_DSCHINN_FEIND
	for id in liste:
		if not gueltig.has(id) or Rules_Effects.has(ziel.effekte, str(id)): continue
		if id == "Forgetfulness" and not ziel.ist_schuetze(): continue
		if id == "Bloodlust" and ziel.ist_schuetze(): continue
		if id == "Dispel" and not ziel.effekte.any(func(e): return not bool(e.positive)): continue
		return str(id)
	return ""


## Prozentaufschläge auf den Schaden: Zaubereffekte des Angreifers, Angriff bzw.
## Schießkunst des Helden, Verteidigung bzw. Ausweichen des Verteidigers,
## Geschosse ablenken, Verwirrung, Lanzenangriff (§3.1 Schritt 2, §3.5).
##
## `vergeltung`: Verwirrung lässt einen Anteil den **Fernangriff oder die
## Vergeltung** vergessen — beim normalen Nahkampfschlag wirkt sie nicht.
func schadens_prozent(att: Stapel, def: Stapel, ranged: bool, vergeltung: bool = false) -> Dictionary:
	var pct := Rules_Effects.mod(att.effekte, "damage_pct")
	var notizen: Array = []
	var ea: Dictionary = eff_von(att)
	var ed: Dictionary = eff_von(def)
	if held_von(att) != null:
		var sk_a := int(ea.get("archery_pct", 0)) if ranged else int(ea.get("offence_pct", 0))
		if sk_a != 0:
			pct += sk_a
			notizen.append("%s %+d %%" % ["Schießkunst" if ranged else "Angriff", sk_a])
	if held_von(def) != null:
		var sk_d := int(ed.get("evasion_pct", 0)) if ranged else -int(ed.get("defence_pct", 0))
		if sk_d != 0:
			pct += sk_d
			notizen.append("%s %d %%" % ["Ausweichen" if ranged else "Verteidigung", sk_d])
		# Schattentänzer (Shadya, R-130): Fernschaden gegen ihre Truppen −2 %·L
		# [Daten: Evasive_DamageReducePerLevel 0,02].
		var sd := int(ed.get("enemy_ranged_pct", 0)) if ranged else 0
		if sd != 0:
			pct += sd
			notizen.append("Schattentänzer %d %%" % sd)
		# Nebelschleier (R-100): feindliche Schützen −25 % Schaden [Daten: a2p1 FogVeil_DamageDecrease 0,25; Grundspiel 0,1].
		var nv := int(ed.get("enemy_shooter_damage_pct", 0)) if ranged and att.ist_schuetze() else 0
		if nv != 0:
			pct += nv
			notizen.append("Nebelschleier %d %%" % nv)
	if ranged and Rules_Effects.has(def.effekte, "Deflect_Arrows"):
		pct += Rules_Effects.mod(def.effekte, "ranged_taken_pct")
		notizen.append("Geschosse ablenken")
	# Gegenschlag (Zuflucht, K-060): der Held erhöht den Schaden der Vergeltung seiner Truppen.
	if vergeltung and not att.ist_maschine:
		var gw: int = Rules_Rassen.gegenwehr_pct(held_von(att))
		if gw > 0:
			pct += gw
			notizen.append("Gegenschlag +%d %%" % gw)
	var vergessen := Rules_Effects.mod(att.effekte, "forget_pct")
	if vergessen > 0.0 and (ranged or vergeltung):
		pct -= vergessen * 100.0
		notizen.append("Verwirrung −%d %%" % int(vergessen * 100))
	if att.hat("ABILITY_JOUSTING") and not ranged and att.gelaufene_felder > 0:
		pct += 5.0 * att.gelaufene_felder * (float(ea.get("jousting_mult", 1.0)) if held_von(att) != null else 1.0)
		notizen.append("Lanzenangriff +%d %%" % int(pct))
	if Rules_Faehigkeiten.AKTIV and not ranged and def.hat("ABILITY_SHIELD_WALL") and att.gelaufene_felder > 0:
		# Schildwall (§3.5): −10 % je Feld, das der Angreifer gelaufen ist, höchstens 90 %.
		var wall := minf(Rules_Faehigkeiten.SCHILDWALL_MAX, Rules_Faehigkeiten.SCHILDWALL_JE_FELD * att.gelaufene_felder)
		pct -= wall
		notizen.append("Schildwall −%d %%" % int(wall))
	return {"pct": pct, "notizen": notizen}


## Angriffs- und Verteidigungswert inklusive Held (Attribut, Kreaturen-Kommandant,
## kreaturenspezifischer Bonus) und Verteidigungshaltung (+30 % Verteidigung, §3.1).
## Angriffswert eines Stapels: Kreatur, Statuseffekte, Enraged und der Held
## (Attribut, Kreaturen-Kommandant, kreaturenspezifischer Bonus).
## R19 (K-320): beide Werte sind im Original **gleich gebaut** und enden auf `max(0, Wert)`.
## Der Port hatte die Summanden, aber nicht die Schritte 3, 5, 8, 9 und keine Untergrenze.
## Reihenfolge des Befunds: Grundwert und Held, Effekte, Heimatgelaende, Verteidigen-Bonus
## (nur Verteidigung, R21), Verdopplung, Formation (R20), Artefakte, dann Berserkerwut bzw.
## Zorn des Waldes, zuletzt der Satz-Malus.
## [Exe: Konst::f_00b6d390 (Angriff), Konst::f_00b66530 (Verteidigung); Befund R19 bestaetigt: Emulation (r19_angriff_verteidigung, 6364 Faelle, R-998); kampf.gd nur in der Teilmenge ohne Satzfaktor/Formation/Zusatz/Abzug bestaetigt (2020 Faelle) -- weicht ab: Satzfaktor ohne Abschneiden, Wut als elif, Formation fehlt (R20), Kappung nach Schritt 1 fehlt, Grundwert vorab auf 0 geklemmt]
##
## **Schritt 6 (Formation) fehlt hier bewusst:** das ist R20 und gehoert R-100, die ihn als
## offene Nacharbeit fuehrt. `HERO_SKILL_OFFENSIVE_FORMATION` und
## `HERO_SKILL_DEFENSIVE_FORMATION` stehen in `data/skills.json`, im Regelkern wirkt keine.
func angriffswert(s: Stapel) -> float:
	var a := _angriffswert_roh(s)
	if heimisch(s): a += float(HEIMATGELAENDE_BONUS)     # R19 Schritt 3 (K-550)
	if s.werte_verdoppelt: a *= 2.0
	# Schritt 8: Berserkerwut addiert den **ganzen** Verteidigungswert, Zorn des Waldes die
	# **Haelfte** mit Ganzzahldivision. Beide holen dafuer den Verteidigungswert -- der
	# Angriffswert haengt am Verteidigungswert, nicht umgekehrt.
	# K-996: der Angriff liest die **rohe** Verteidigung (f_00b66530), nicht die angezeigte, die unter der Wut 0 ist
	if Rules_Effects.has(s.effekte, Rules_Faehigkeiten.BERSERKERWUT_EFFEKT):
		a += _verteidigung_ohne_wut(s)
	elif Rules_Effects.has(s.effekte, Rules_Faehigkeiten.ZORN_DES_WALDES_EFFEKT):
		a += float(int(_verteidigung_ohne_wut(s)) / 2)
	return maxf(0.0, a * satz_malus_faktor())


func _angriffswert_roh(s: Stapel) -> float:
	var a := s.eff_angriff() + s.enraged_bonus
	# Maschinen tragen den Helden schon in ihren Werten (Balliste: Schaden × (Angriff
	# + Wissen)); der Zuschlag käme sonst doppelt (Rules_Kriegsmaschinen) [Annahme].
	if s.ist_maschine: return a
	# Munitionswagen: +1/+2/+3 Angriff für die Schützen seiner Seite, solange er steht (§9).
	if s.ist_schuetze(): a += float(wagen_bonus(s.seite))
	a += float(Dictionary(seiten_bonus.get(s.seite, {})).get("attack", 0))
	a += float(s.rage_bonus.get("angriff", 0))          # Blutrage (K-060)
	a += float(s.mini_bonus.get("angriff", 0))         # Mini-Artefakt Kraft (K-240)
	a += float(s.satz_angriff)                         # R-745: Drachensatz
	a += _aura_angriff_verteidigung(s)
	if held_von(s) == null: return a
	var e: Dictionary = eff_von(s)
	var cb: Dictionary = e.get("creature_bonus", {}).get(s.key, {})
	# Baumgeborener Köcher u. ä. (R-110): nur für Schützen des Helden, nicht für Nahkämpfer.
	var schuetzen_bonus := float(e.get("shooter_attack", 0)) if s.ist_schuetze() else 0.0
	return a + float(e.get("attack", 0)) + float(e.get("creature_attack", 0)) + float(cb.get("attack", 0)) + schuetzen_bonus


## Verteidigungswert. `mit_haltung` rechnet die Verteidigungshaltung ein
## (+30 % Verteidigung, §3.1 — sie kürzt *nicht* den Schaden um 30 %).
## Verteidigungswert mit den Schritten aus R19 (siehe `angriffswert`). Schritt 8 gibt es hier
## nicht: die Wut-Zuschlaege wirken nur auf den Angriff.
func verteidigungswert(s: Stapel, mit_haltung: bool = true) -> float:
	# K-996: unter Berserkerwut 0, unter Waldeszorn halbiert (v − v/2) [Exe: CCombatCreature Slot 103, 0x00b6d770; bestätigt: Emulation (r118_berserkerwut, R-993)]
	if Rules_Effects.has(s.effekte, Rules_Faehigkeiten.BERSERKERWUT_EFFEKT): return 0.0
	var v := _verteidigung_ohne_wut(s, mit_haltung)
	if Rules_Effects.has(s.effekte, Rules_Faehigkeiten.ZORN_DES_WALDES_EFFEKT): v -= float(int(v) / 2)
	return v


func _verteidigung_ohne_wut(s: Stapel, mit_haltung: bool = true) -> float:
	var v := _verteidigungswert_roh(s, mit_haltung)
	if s.werte_verdoppelt: v *= 2.0
	return maxf(0.0, v * satz_malus_faktor())


func _verteidigungswert_roh(s: Stapel, mit_haltung: bool = true) -> float:
	var v := s.eff_verteidigung()
	if not s.ist_maschine: v += float(Dictionary(seiten_bonus.get(s.seite, {})).get("defence", 0))
	v += float(s.rage_bonus.get("verteidigung", 0))     # Blutrage (K-060)
	v += float(s.mini_bonus.get("verteidigung", 0))    # Mini-Artefakt Abwehr (K-240)
	v += float(s.satz_verteidigung)                    # R-745: Drachensatz
	if Rules_Faehigkeiten.AKTIV and not s.ist_maschine:
		var aura := _aura_angriff_verteidigung(s)
		if aura < 0.0 and s.hat("ABILITY_ARMORED"): aura = 0.0        # K-540: Gepanzert
		v += aura
		# Vorbereitete Stellung: +5 V, solange der Stapel nie bewegt wurde; Beweglichkeit: +2 V je
		# gelaufenem Feld bis zum nächsten Zug (§3.5, §8.3).
		if s.hat("ABILITY_PREPARED_POSITION") and not s.bewegt: v += float(Rules_Faehigkeiten.VORBEREITET_VERTEIDIGUNG)
		if s.hat("ABILITY_AGILITY"): v += float(Rules_Faehigkeiten.BEWEGLICHKEIT_JE_FELD * s.gelaufene_felder)
	if held_von(s) != null and not s.ist_maschine:
		var e: Dictionary = eff_von(s)
		var cb: Dictionary = e.get("creature_bonus", {}).get(s.key, {})
		v += float(e.get("defence", 0)) + float(cb.get("defence", 0))
	# R19 Schritt 3 vor Schritt 4: das Heimatgelände zählt schon in den Verteidigen-Bonus hinein (K-550).
	if heimisch(s): v += float(HEIMATGELAENDE_BONUS)
	if mit_haltung and s.comb != null and s.comb.defending:
		# R21 (K-310): additiver Posten auf den fertigen Wert, mindestens 1, mit +0,001
		# abgeschnitten -- nicht der Faktor 1,3. Wurzeln schlagen und Standhalten haben eigene
		# Konstanten. [Exe: Konst::f_00b66530; bestaetigt: Original (R-280) und Emulation (r19_angriff_verteidigung, Damage.defend_bonus in 1580 Faellen, Offsets 0x538/0x2c0/0x55c/0x560, R-998)]
		var wurzeln := Rules_Faehigkeiten.AKTIV and s.hat("ABILITY_TAKE_ROOTS")
		var h_von = held_von(s)
		var standhalten := h_von != null and Rules_Skills.has_perk(h_von, "HERO_SKILL_HOLD_GROUND")
		v += float(Rules_Damage.defend_bonus(v, wurzeln, standhalten))
	return v


## Schadensspanne inklusive Statuseffekten und Heldenzuschlag.
func schadensspanne(s: Stapel) -> Array:
	var spanne := Rules_Effects.damage_range(s.effekte,
		float(s.wert("MinDamage")), float(s.wert("MaxDamage")))
	var plus := float(eff_von(s).get("damage", 0)) if held_von(s) != null and not s.ist_maschine else 0.0
	# R13 (K-310): die Axt des Gemetzels gehoert **nicht** in die Spanne -- sie rechnet mit der
	# Anzahl des **Ziels** und wird getrennt vom A/D-Faktor addiert (siehe axt_bonus).
	# [Exe: Regeln::Schlag_Schaden 0x00bc00f0, Zweig ABILITY_AXE_OF_SLAUGHTER; bestaetigt: Emulation (r13_axe_of_slaughter, 5600 Faelle, R-993)]
	plus += float(s.rage_bonus.get("schaden", 0))       # Blutrage (K-060)
	# K-240: Mini-Artefakt Schaden. Die Groesse ist endgueltig unbekannt (R73/R74), der
	# Posten ist 0 und steht benannt da, damit die Luecke sichtbar bleibt.
	plus += float(s.mini_bonus.get("schaden", 0))
	# Wut der Natur (R-100): +1 Höchstschaden für sylvanische Kreaturen [Daten-Text].
	var max_plus := 0.0
	if held_von(s) != null and not s.ist_maschine:
		max_plus = float(Dictionary(eff_von(s).get("faction_damage_max", {})).get(s.fraktion, 0))
	return [spanne[0] + plus, spanne[1] + plus + max_plus]


## Axt des Gemetzels (R13): `trunc(f32(AxeOfSlaughterDamageHits (2) x Anzahl(Zielstapel)) x F)`, in float32 zur Null
## (imul, cvtdq2ps, mulss, cvttss2si). `F` ist **nicht** der Faktor des Hauptschadens (die fruehere `[Annahme]`
## Gluecksfaktor ist widerlegt): gewoehnlicher Schlag, Runenschlag und die Kampf-Aufrufer legen F = 1,0 fest an, nur
## der Vergeltungsschlag reicht seinen Vergeltungsfaktor durch (Aufrufstelle in `schaden`). Der Bonus wird **getrennt**
## gefuehrt und **nach** dem A/D-Faktor addiert. Die Anzahl ist die des **Ziels**, nicht die des eigenen Stapels;
## der Faehigkeitstext legt das Gegenteil nahe und ist damit widerlegt.
## [Exe: Regeln::Schlag_Schaden 0x00bc00f0; bestätigt: Emulation (r13_axe_of_slaughter, R-993)] (K-310)
func axt_bonus(att: Stapel, def: Stapel, faktor: float = 1.0) -> int:
	if not Rules_Faehigkeiten.AKTIV or not att.hat("ABILITY_AXE_OF_SLAUGHTER"):
		return 0
	return F.trunc_i(F.mul(F.r(float(Rules_Faehigkeiten.AXT_DES_GEMETZELS * def.anzahl)), F.r(faktor)))


## Angriffs- und Verteidigungswerte eines Schlagabtauschs, zusammengefasst.
func kampfwerte(att: Stapel, def: Stapel, ranged: bool = false, entfernung: int = 0) -> Dictionary:
	var spanne := schadensspanne(att)
	var a := angriffswert(att)
	var v := verteidigungswert(def)
	var gepanzert := Rules_Faehigkeiten.AKTIV and def.hat("ABILITY_ARMORED")     # K-540
	# Brennende Pfeile (R-100, K-997): die Balliste des Zauberers halbiert die Verteidigung des Ziels -- der Text sagt
	# „ignoriert“, der Code teilt durch 2 [Exe: Regeln::Schaden_Abschluss 0x00bca100]; den Feuerschaden bucht `_lauffeuer`.
	if att.ist_maschine and att.maschine == Rules_Kriegsmaschinen.BALLISTE and Rules_Skills.wirkt(held_von(att), "HERO_SKILL_WILDFIRE"): v *= 0.5
	# K-240: Zersetzung senkt die Verteidigung des **Ziels** -- sie sitzt am Angreifer, nicht
	# am Getroffenen (Textbeleg: "Senkt die Verteidigung des Feindes"). Dieselbe Bauart wie
	# der Reiterangriff darunter; nie unter 0.
	var zersetzung := float(att.mini_bonus.get("zersetzung", 0))
	if zersetzung > 0.0 and not gepanzert: v = maxf(0.0, v - zersetzung)
	if Rules_Faehigkeiten.AKTIV:
		# Anti-Riese: +4 A gegen große Ziele, +4 V gegen große Angreifer (§8.3).
		if att.hat("ABILITY_ANTI_GIANT") and def.groesse >= 2: a += float(Rules_Faehigkeiten.ANTI_RIESE_BONUS)
		if def.hat("ABILITY_ANTI_GIANT") and att.groesse >= 2: v += float(Rules_Faehigkeiten.ANTI_RIESE_BONUS)
		# Reiterangriff: −20 % Ziel-Verteidigung je gelaufenem Feld, mindestens 0 (§3.5).
		if att.hat("ABILITY_RIDER_CHARGE") and att.gelaufene_felder > 0 and not gepanzert:
			v *= maxf(0.0, 1.0 - Rules_Faehigkeiten.REITERANGRIFF_JE_FELD * att.gelaufene_felder)
		# K-540: Kraftpfeil -- Schüsse ignorieren die Hälfte der Verteidigung; Präziser Schuss -- unter drei Feldern
		# zählt sie gar nicht [Daten]. Beides senkt nicht, es übergeht: Gepanzert schützt davor nicht [Annahme].
		if ranged and att.hat("ABILITY_PIERCING_ARROW"): v *= 1.0 - Rules_Faehigkeiten.KRAFTPFEIL_KOEFF
		if ranged and att.hat("ABILITY_PRECISE_SHOT") and entfernung < Rules_Faehigkeiten.PRAEZISER_SCHUSS_REICHWEITE: v = 0.0
		# K-884 Nr. 11 [Annahme: Port-Strategie]: darüber übergeht der Präzise Schuss die Hälfte der Verteidigung
		elif ranged and att.hat("ABILITY_PRECISE_SHOT") and port(): v *= Rules_Faehigkeiten.PORT_PRAEZISER_SCHUSS_FERN
	return {"angriff": a, "verteidigung": v, "min_schaden": spanne[0], "max_schaden": spanne[1]}


## Schaden eines Angriffs. Ohne `rng` kommt der Mindestwert heraus; `min`/`max`
## stehen immer daneben, damit die KI ohne Zufall schätzen kann.
func schaden(att: Stapel, def: Stapel, ranged: bool, entfernung: int = 0,
		rng: RandomNumberGenerator = null, vergeltung: bool = false,
		extra_mult: float = 1.0) -> Dictionary:
	var w := kampfwerte(att, def, ranged, entfernung)
	var m := schadens_mult(att, def, ranged, entfernung)
	var p := schadens_prozent(att, def, ranged, vergeltung)
	var mult := float(m.mult) * extra_mult
	# R-100: Macht der Tugend (+5 % je Moralpunkt, Deckel 10,0 [Exe: R28, Regeln::Schaden_AngriffVerteidigung 0x00bc99f0; bestätigt: Emulation (r28_ritterblock, R-998); Daten: Retribution_DamageBonusPerMorale]),
	# Feuerzorn (+10 % Feuerschaden, nicht gegen Feuerimmune [Daten-Text]), Zurück ins Nichts (×3 gegen
	# Beschworene [Daten: DeathToNonexistent_DamageToSummonsMult]).
	if held_von(att) != null and not att.ist_maschine:
		var ea2: Dictionary = eff_von(att)
		var mdp := int(ea2.get("morale_damage_pct", 0))
		if mdp > 0:
			var moral := moral_von(att)
			if moral > 0:
				var tugend := minf(float(moral) * float(mdp) / 100.0, Rules_Skills.zahl("HERO_SKILL_RETRIBUTION", "deckel", 10.0))
				mult *= 1.0 + tugend
				m.notizen.append("Macht der Tugend +%d %%" % int(round(tugend * 100.0)))
		var feuer := int(ea2.get("fire_damage_pct", 0))
		if feuer != 0 and Rules_Magic.protection(def.faehigkeiten, "FIRE") < 1.0:
			p.pct += feuer
			m.notizen.append("Feuerzorn +%d %%" % feuer)
		var sdm := float(ea2.get("summon_damage_mult", 1.0))
		if sdm != 1.0 and (def.gerufen or def.ist_phantom):
			mult *= sdm
			m.notizen.append("Zurück ins Nichts ×%d" % int(sdm))
	# Angriffssprung (K-630): Faktor `Base + 1 + Felder x JeFeld` -- im Sprungangriff mit den Attack-Werten, in der
	# Vergeltung darauf (dort ist `def` der Springer) mit den Retaliate-Werten [Exe: Regeln::Schaden_AngriffVerteidigung].
	if Rules_Faehigkeiten.AKTIV and not ranged and not vergeltung and att.sprung_felder > 0:
		var f_a := Rules_Faehigkeiten.SPRUNG_ANGRIFF_BASIS + 1.0 + Rules_Faehigkeiten.SPRUNG_JE_FELD * att.sprung_felder
		mult *= f_a
		m.notizen.append("Angriffssprung ×%.1f" % f_a)
	if vergeltung and Rules_Faehigkeiten.AKTIV and def.sprung_felder > 0:
		var f_v := Rules_Faehigkeiten.SPRUNG_VERGELTUNG_BASIS + 1.0 + Rules_Faehigkeiten.SPRUNG_VERGELTUNG_JE_FELD * def.sprung_felder
		mult *= f_v
		m.notizen.append("Vergeltung auf den Sprung ×%.0f" % f_v)
	if vergeltung and Rules_Faehigkeiten.AKTIV and att.hat("ABILITY_FIERCE_RETALIATION"):
		mult *= Rules_Faehigkeiten.HEFTIGE_VERGELTUNG      # Heftige Vergeltung ×1,5 (§5)
		m.notizen.append("Heftige Vergeltung ×1.5")
	# Rächer (Sylvan, K-060): gegen einen Erzfeind 40 % Chance auf doppelten Schaden. Ohne
	# Zufallsquelle (Vorschau der KI) wird der Erwartungswert genommen, damit die Bewertung stimmt.
	var eh = held_von(att)
	if Rules_Rassen.ist_erzfeind(eh, def.key, def.daten):
		# Sylannas Schwert (Anwen, R-130): +2 %·L Schaden gegen den Erzfeind
		# [Daten: ForestGuardian_DamageBonusPerHeroLevel 0,02].
		if Rules_Held.von(eh).specialization == "SwordofSylanna":
			var sy := Rules_Modifiers.je_stufe("SwordofSylanna", "schaden_je_stufe", Rules_Held.von(eh).level)
			mult *= 1.0 + sy
			m.notizen.append("Sylannas Schwert +%d %%" % int(round(sy * 100.0)))
		var chance: float = Rules_Rassen.raecher_chance(eh)
		if chance > 0.0:
			if rng == null:
				mult *= 1.0 + chance * (Rules_Rassen.RAECHER_MULT - 1.0)
			elif rng.randf() < chance:
				mult *= Rules_Rassen.RAECHER_MULT
				m.notizen.append("Rächer ×%.1f" % Rules_Rassen.RAECHER_MULT)
	# Elementarketten (Dungeon, K-060): Zuschlag auf Angriffe und Zauber, nicht durch
	# Widerstand kürzbar -- hier auf den Angriff.
	# K-997/S-660: nur zwischen Gegenelementen und mit einem Altar der Elemente des Spielers; je Altar der Ur-Elemente +10 %
	# [Exe: FUN_00c49db0/FUN_00c49e00, Konst::f_00c4a3d0, Spielerzähler +0x04/+0x1c]
	var ek: int = Rules_Rassen.elementarkette_pct(eh, _urchaos(att.seite)) \
		if Rules_Rassen.kette_greift(att.element, def.element) and _altar_frei(att.seite) else 0
	if ek > 0:
		p.pct += ek
		m.notizen.append("Elementarketten +%d %%" % ek)
	var r := Rules_Damage.creature_damage(
		{"AttackSkill": w.angriff, "MinDamage": w.min_schaden, "MaxDamage": w.max_schaden},
		{"DefenceSkill": w.verteidigung}, att.anzahl,
		float(p.pct), 0.0, rng, mult)
	# R13 (K-310): die Axt des Gemetzels kommt **nach** dem A/D-Faktor dazu, mit der Anzahl des Ziels, als eigener
	# Posten -- `mult` (Tugend, Beschwoerung, Raecher, Sprung, Heftige Vergeltung, extra_mult) skaliert sie nicht.
	# Gewoehnlicher Schlag und Runenschlag: F = 1,0 (`mov [esp], 0x3f800000` an fuenf Aufrufstellen). Vergeltungsschlag:
	# sein Vergeltungsfaktor, halbiert, wenn der Vergeltende Manoevrieren (ABILITY_MANEURE, 110) hat und schiessen kann
	# (Steckplatz 0x1e0) [Exe: Regeln::Schlag_Schaden 0x00bc00f0, Aufrufer Regeln::Angriff_Vergeltungsschlag 0x00bbbcb0;
	# bestätigt: Emulation (r13_axe_of_slaughter, R-993)]. Den Grundwert des Vergeltungsfaktors (Argument 11) legt
	# AngriffAusfuehren an: 1,0 an der ersten Aufrufstelle (0x00bbb839), an der zweiten (0x00bbb978..0x00bbb99e) 1,0 ohne
	# Zielliste, sonst 1 − Angriff_Zielzahl(Ziele − 1)/100 (Regeln::Angriff_Zielzahl 0x00bc3a30) -- der Port nimmt 1,0
	# [Exe: Regeln::AngriffAusfuehren 0x00bbb760, Befehlsliste; unbestätigt; Zielliste-Zweig nicht gebaut]. K-907: die eigene
	# Totenrechnung des Bonus (Kampf::f_00b57310: D/hp + (oben <= D mod hp), geklammert, Phantome ganz) gibt dieselben Toten
	# wie schaden_anwenden [bestätigt: Emulation (k907_axt_tote, 5760 Fälle, K-907)]; ob das Ziel dabei den Hauptschlag schon
	# trägt und ob Glück den Bonus trifft, bleibt offen -- der Port addiert ihn auf den Wurf.
	var axt_f := 1.0
	if vergeltung and Rules_Faehigkeiten.AKTIV and att.hat("ABILITY_MANEURE") and kann_schiessen(att): axt_f = 0.5
	var axt := axt_bonus(att, def, axt_f)
	if axt > 0:
		r["min"] = int(r.min) + axt
		r["max"] = int(r.max) + axt
		r["rolled"] = int(r.rolled) + axt
		m.notizen.append("Axt des Gemetzels +%d (2 x %d Ziele)" % [axt, def.anzahl])
	r["notizen"] = Array(p.notizen) + Array(m.notizen)
	return r


## Erwarteter Schaden ohne Zufall: Mittel aus Mindest- und Höchstwert. Das ist,
## womit die KI rechnet — Glück und Moral heben sich über viele Aktionen auf.
func erwarteter_schaden(att: Stapel, def: Stapel, ranged: bool, entfernung: int = 0) -> float:
	var r := schaden(att, def, ranged, entfernung)
	return (float(r.min) + float(r.max)) * 0.5


## Schaden anwenden. Trefferpunktmodell: Restsumme, daraus Anzahl und Spitzen-TP.
## Liefert die Zahl der Gefallenen. Ein Phantom verschwindet beim ersten Schaden.
func schaden_anwenden(def: Stapel, dmg: int) -> int:
	var vorher := def.anzahl
	# Arkane Rüstung (R-010): der Schild nimmt seinen Anteil, bis seine TP aufgebraucht sind [Daten].
	if dmg > 0 and Rules_Effects.has(def.effekte, "Celestial_Shield"):
		for e in def.effekte:
			if str(e.get("id", "")) != "Celestial_Shield": continue
			var mods: Dictionary = e.get("modifiers", {})
			var nimmt := mini(int(floor(float(dmg) * float(mods.get("schild_anteil", 0.0)))), int(mods.get("schild_tp", 0)))
			if nimmt > 0:
				dmg -= nimmt
				mods["schild_tp"] = int(mods.get("schild_tp", 0)) - nimmt
				if int(mods["schild_tp"]) <= 0: def.effekte.erase(e)
			break
	if def.ist_phantom and dmg > 0:
		def.anzahl = 0
		def.tp_spitze = 0
	else:
		var rest := def.gesamt_tp() - dmg
		if rest <= 0 and _letztes_aufgebot(def):
			def.anzahl = int(Rules_Skills.zahl("HERO_SKILL_LAST_STAND", "ueberlebende", 1.0))
			def.tp_spitze = int(Rules_Skills.zahl("HERO_SKILL_LAST_STAND", "tp", 1.0))
			def.letztes_aufgebot = true
		elif rest <= 0:
			def.anzahl = 0
			def.tp_spitze = 0
		else:
			def.anzahl = int(ceil(float(rest) / float(def.tp_je)))
			def.tp_spitze = rest - (def.anzahl - 1) * def.tp_je
	if vorher - def.anzahl > 0: def.letzte_tote = vorher - def.anzahl
	# K-540: Tobsucht -- erleidet der Stapel Schaden (gleich woher), +5 Angriff und +2 Initiative, erneuert statt gestapelt
	# [Daten: BattleRage_*; Annahme: erneuert].
	if dmg > 0 and def.anzahl > 0 and Rules_Faehigkeiten.AKTIV and def.hat("ABILITY_BATTLE_RAGE"):
		Rules_Effects.add(def.effekte, Rules_Effects.make(Rules_Faehigkeiten.TOBSUCHT_EFFEKT, "Tobsucht",
			Rules_Faehigkeiten.TOBSUCHT_DAUER, true,
			{"attack": Rules_Faehigkeiten.TOBSUCHT_ANGRIFF, "initiative": Rules_Faehigkeiten.TOBSUCHT_INITIATIVE}))
	if dmg > 0 and def.anzahl > 0: _geistbindung(def, dmg)             # K-999
	if dmg > 0 and def.anzahl > 0: treulosigkeit_pruefen(def)          # K-670
	return vorher - def.anzahl


# ============================================================ Treulosigkeit (K-670)
## Treulosigkeit der Goblins (ABILITY_TREACHERY): Fällt ein Stapel unter TREULOSIGKEIT_PROZENT seiner Anfangszahl,
## wechselt der Rest die Seite [Daten: Fähigkeitstext „Wenn die Zahl dieser Kreaturen unter 30% ihrer ursprünglichen
## Zahl fällt, wechseln sie die Seiten.“; Schwelle DefaultStats Stronghold/Treachery 30]. Beobachtet am Original (L-050,
## Duell 3, 23.09.2026): 11 von 40 Goblins (27,5 %) standen nach einem Greifenangriff auf der Seite des Angreifers, der
## Kampf war vorbei. Den Leser der Schwelle enthält der Export des Dekompilats nicht (Stronghold-Block 0x3fc + 0xfc; kein
## Zugriff auf 0x4f8 in regeln_*.c) -- Zeitpunkt deshalb [Annahme: nach jedem Schaden, gleich woher], Wechsel endgültig
## [Annahme], Anfangszahl = `start_anzahl`.
## Goblinkönig (Kilghan): eigene Goblins −1 %·L, die des Gegners +1 %·L [Daten: GoblinKing_TreacheryBonusPerLevel 0,01;
## Richtung nach 50_offene_fragen_geklaert.md, Fanquelle].
const TREULOSIGKEIT_PROZENT := 30.0


## Schwelle in Prozent der Anfangszahl für diesen Stapel (Seite des Eigentümers, auch unter dem Puppenspieler).
func treulosigkeit_schwelle(s: Stapel) -> float:
	var eigen := s.hypnose_seite if s.hypnose_seite >= 0 else s.seite
	var p := TREULOSIGKEIT_PROZENT
	for seite in [0, 1]:
		var h = helden.get(seite)
		if h == null or Rules_Held.von(h).specialization != "GoblinKing": continue
		var bonus := Rules_Modifiers.je_stufe("GoblinKing", "treulosigkeit_je_stufe", Rules_Held.von(h).level) * 100.0
		p += -bonus if seite == eigen else bonus
	return clampf(p, 0.0, 100.0)


## Nach Schaden: unter die Schwelle gefallen → der Rest läuft über, endgültig. Ein Puppenspieler-Stapel wechselt auf die
## Seite gegenüber seinem Eigentümer (die, der er gerade dient) und bleibt dort. Liefert true beim Wechsel.
func treulosigkeit_pruefen(s: Stapel) -> bool:
	if s.uebergelaufen or s.start_anzahl <= 0 or s.anzahl <= 0 or not Rules_Faehigkeiten.AKTIV: return false
	if not s.hat("ABILITY_TREACHERY"): return false
	if float(s.anzahl) * 100.0 >= treulosigkeit_schwelle(s) * float(s.start_anzahl): return false
	var eigen := s.hypnose_seite if s.hypnose_seite >= 0 else s.seite
	var neu := 1 - eigen
	for e in s.effekte.duplicate():
		if str(e.get("id", "")) == "Hypnotize": s.effekte.erase(e)
	s.hypnose_seite = -1
	s.seite = neu
	s.uebergelaufen = true
	if s.comb != null: s.comb.side = neu
	letzte_ereignisse.append({"art": "treulosigkeit", "stapel": s, "seite": neu})
	return true


## Einen vernichteten Stapel abmelden: aus der Initiative nehmen und sein Feld
## freigeben. **Getrennt von `schaden_anwenden`**, weil der Darsteller den Tod
## erst nach der Sterbeanimation bucht — würde der Kern ihn sofort buchen, wäre
## das Feld schon frei, während die Kreatur noch darauf steht, und der ganze
## Kampf liefe anders ab. Genau das ist beim Umbau einmal passiert.
func gefallen(s: Stapel) -> Array:
	var ereignisse: Array = []
	# Wiedergeburt (Phönix, §8.3): einmal je Kampf mit der zuletzt gefallenen Anzahl zurück.
	if Rules_Faehigkeiten.AKTIV and s.hat("ABILITY_REBIRTH") and not s.wiedergeboren and s.letzte_tote > 0:
		s.wiedergeboren = true
		s.anzahl = s.letzte_tote
		s.tp_spitze = s.tp_je
		ereignisse.append({"art": "wiedergeburt", "stapel": s, "anzahl": s.anzahl})
		return ereignisse
	s.lebt = false
	if s.comb != null: s.comb.alive = false
	_tod_zaehler += 1
	s.tod_folge = _tod_zaehler              # K-999
	freigeben(s)
	if skript != null: skript.tod(s)         # R-490: UnitDeath(name)
	# R-992: Avatar des Todes -- stirbt er, verliert der Held sein gesamtes Mana [offiziell: 30_magie §1 (Handbuch); Daten:
	# AvatarOfDeath.xdb]. Die Zwei-Tage-Sperre fuer eine neue Beschwoerung [Fan: 50_offene §9] braucht die Karte und bleibt offen.
	if s.herkunft_zauber == "AvatarOfDeath" and helden.get(s.seite) != null:
		var hv = helden[s.seite]
		var weg: int = Rules_Held.von(hv).mana
		Rules_Held.von(hv).mana = 0
		ereignisse.append({"art": "avatar_tot", "stapel": s, "seite": s.seite, "mana": weg})
	# Wut (§8.3, Fan-Handbuch): beim Tod eines eigenen Stapels A += floor(A_Kreatur · Power_tot /
	# Power_Armee), mindestens 1, kumulativ bis Kampfende. Eine zerstörte Maschine ist kein
	# gefallener Kamerad. [Annahme: A = Angriffswert der wütenden Kreatur, Power_tot = Power ·
	# Anfangszahl des toten Stapels] -- bis K-030 stand das im Darsteller.
	if not s.ist_maschine:
		var power_tot := s.wert("Power") * s.start_anzahl
		for o in stapel:
			if o.lebt and o.seite == s.seite and o != s and o.hat("ABILITY_ENRAGED"):
				var bonus := maxi(1, int(floor(float(o.wert("AttackSkill")) * float(power_tot) / float(maxi(1, int(armee_power.get(o.seite, 0)))))))
				o.enraged_bonus += bonus
				ereignisse.append({"art": "wut", "stapel": o, "bonus": bonus, "gesamt": o.enraged_bonus})
	# R-130: Spezialisierungen des Gegners, die am Tod dieses Stapels hängen (Phantome zählen
	# nicht, Herbeigerufene schon [Annahme]).
	if not s.ist_maschine and not s.ist_phantom:
		ereignisse.append_array(_spez_nach_tod(s))
		ereignisse.append_array(_schutzengel(s))      # R-100
	return ereignisse


## Schutzengel (R-100): fallen alle Truppen des Ritters, kehrt der stärkste gefallene Stapel mit voller
## Anfangszahl auf sein Startfeld zurück, einmal je Kampf [Daten-Text; Annahme: ohne Engel-Modell, volle
## Zahl, Startfeld; nichts, wenn es belegt ist].
func _schutzengel(s: Stapel) -> Array:
	var h = helden.get(s.seite)
	if h == null or Rules_Held.von(h).schutzengel_benutzt or not Rules_Skills.wirkt(h, "HERO_SKILL_GUARDIAN_ANGEL"): return []
	for o in stapel:
		if o.lebt and o.seite == s.seite and not o.ist_maschine and not o.ist_phantom: return []
	var bester = null
	for o in stapel:
		if o.lebt or o.seite != s.seite or o.ist_maschine or o.ist_phantom or o.start_anzahl <= 0: continue
		if andere_armee(o): continue       # K-230: im Duell 3x3 nur Gefallene der eigenen Armee
		if bester == null or o.wert("Power") * o.start_anzahl > bester.wert("Power") * bester.start_anzahl: bester = o
	if bester == null or versperrt(bester.start_feld, bester.groesse, null): return []
	Rules_Held.von(h).schutzengel_benutzt = true
	bester.lebt = true
	bester.anzahl = bester.start_anzahl
	bester.tp_spitze = bester.tp_je
	bester.feld = bester.start_feld
	belegen(bester)
	if bester.comb != null: bester.comb.alive = true
	return [{"art": "schutzengel", "stapel": bester}]


## Bluttrinker (Garuna, Quroq): je getötetem Feindstapel +1+floor(L/6) Angriff für die ganze Armee,
## bis Kampfende [Daten: Blooddrinker_OffenceBonusPerStack 1/6/1] -- über `seiten_bonus`, das
## `_angriffswert_roh` schon liest. Seelenjäger (Giovanni, Naadir): „Eine kleine Menge von Gespenstern taucht immer
## dann für die Dauer des Kampfes auf, wenn eine Feindeinheit im Kampf vollständig vernichtet wird“ [Daten: Text des
## Originals, I-430] -- je vernichtetem Feindstapel L Gespenster [Daten: Soulhunter_ManesSummonedBase 0,
## …PerLevel 1] als gerufener Stapel, der nach dem Kampf verschwindet (R-360). Weitere kommen zu diesem gerufenen Stapel
## dazu, er steht in der eigenen Randspalte nahe der Mitte [Annahme: wie eine Aufstellung]; ohne Platz oder ohne einen
## lebenden eigenen Stapel als Rufer nichts. Bis R-360 füllte der Port einen vorhandenen Gespensterstapel der Armee bis
## zu dessen Anfangszahl auf und tat ohne ihn nichts [Fan: Deckel] -- der Text kennt keins von beiden.
func _spez_nach_tod(s: Stapel) -> Array:
	var ev: Array = []
	var gs := 1 - s.seite
	var gh = helden.get(gs)
	if gh == null: return ev
	var L := maxi(1, Rules_Held.von(gh).level)
	match Rules_Held.von(gh).specialization:
		"BloodDrinker":
			var plus := int(Rules_Modifiers.stufen("BloodDrinker", "angriff", L))
			var sb: Dictionary = seiten_bonus.get(gs, {})
			sb["attack"] = int(sb.get("attack", 0)) + plus
			seiten_bonus[gs] = sb
			ev.append({"art": "bluttrinker", "seite": gs, "bonus": plus, "gesamt": int(sb.attack)})
		"Soulhunter":
			var n := int(Rules_Modifiers.stufen("Soulhunter", "gespenster", L))
			if n <= 0: return ev
			var da = seelenjaeger_stapel.get(gs)
			if da != null and da.lebt and da.anzahl > 0:
				da.anzahl += n
				da.start_anzahl += n
				ev.append({"art": "seelenjaeger", "stapel": da, "anzahl": n, "neu": false})
				return ev
			var key := str(Rules_Modifiers.SPECIALIZATIONS.Soulhunter.creatures[0])   # Necropolis/Manes: die Gespenster
			var d: Dictionary = kreaturen.get(key, {})
			var rufer = null
			for o in stapel:
				if o.lebt and o.anzahl > 0 and o.seite == gs and not o.ist_maschine:
					rufer = o
					break
			var feld = freies_feld(gs, maxi(1, int(d.get("CombatSize", 1))), zeilen / 2)
			if d.is_empty() or rufer == null or feld == null: return ev
			var neu := _gerufener_stapel(rufer, key, d, n, feld)
			seelenjaeger_stapel[gs] = neu
			ev.append({"art": "seelenjaeger", "stapel": neu, "anzahl": n, "neu": true})
	return ev


# ============================================================ Belagerung
## Grabenfelder aus `Rules_Belagerung` übernehmen. Nach `feld_setzen` aufrufen.
func graben_setzen() -> void:
	graben.clear()
	if belagerung == null: return
	for f in Rules_Belagerung.graben_felder(): graben[f] = true


## Steht der Stapel im Graben? Wird **nach** der Bewegung geprüft (§10.2).
func im_graben(s: Stapel) -> bool:
	if belagerung == null or graben.is_empty() or not s.lebt: return false
	for c in s.felder():
		if graben.has(c): return true
	return false


## Grabenschaden für diesen Stapel, 0 wenn er nicht darin steht.
func graben_schaden(s: Stapel) -> int:
	if not im_graben(s): return 0
	return belagerung.graben_schaden()


## K-480: Der Belagerungszustand aus dem Aufbau der Szene bzw. des Schnellkampfs ({festungsstufe, stadttyp,
## gebaute_stufen, mauer_tp, turm_mult, …} wie Partie.belagerung_fuer).
static func belagerung_aus(b: Dictionary):
	var z = Rules_Belagerung.Zustand.new(int(b.get("festungsstufe", 1)), str(b.get("stadttyp", "TOWN_HEAVEN")),
		int(b.get("gebaute_stufen", 0)), int(b.get("mauer_tp", 0)), float(b.get("turm_mult", 1.0)))
	if bool(b.get("befestigung", false)): z.befestigung()        # S-660
	return z


## K-480: Was eine Belagerung außer Mauern und Graben stellt -- für den Schnellkampf, nach Armeen, Helden und
## Kriegsmaschinen aufzurufen: die Moral der Taverne für die Verteidiger (K-130), den Wachposten der Stadt, das
## Katapult des Angreifers und Türme und Katapult in der Initiativleiste. Die Szene stellt Wachposten und Taverne selbst
## (mit Modell und Protokollzeile) und ruft nur `katapult_setzen` und `belagerungs_kaempfer_anmelden`.
func belagerung_einrichten(b: Dictionary, held_angreifer, creatures: Dictionary) -> void:
	if belagerung == null:
		return
	wachposten_aufstellen(int(b.get("stadtstufe", 0)), int(b.get("monat", 1)), creatures)
	katapult_setzen(held_angreifer)
	belagerungs_kaempfer_anmelden()


## Das Katapult des Angreifers (10_kampf §10.3): Schaden und Genauigkeit nach seiner Kriegsmaschinen-Meisterschaft (R162),
## beim Belagerungsmeister mit dessen Stufe; zielen dürfte nur, wer die Fähigkeit „Katapult“ hat; die Schusszahl nach
## Rules_Kriegsmaschinen (R41).
func katapult_setzen(held) -> void:
	katapult_held = held
	katapult_stufe = Rules_Skills.mastery(held, "HERO_SKILL_WAR_MACHINES") if held != null else 0
	katapult_zielt = held != null and Rules_Skills.has_perk(held, "HERO_SKILL_CATAPULT")
	var meister := 0
	if held != null and Rules_Held.von(held).specialization == "SiegeEngineer":
		meister = maxi(1, Rules_Held.von(held).level)
	katapult_genauigkeit = Rules_Belagerung.katapult_genauigkeit(katapult_stufe, meister)


## K-920: Die Taverne der belagerten Stadt (K-130): +Moral für die Verteidiger über `seiten_bonus` -- vor den Armeen zu
## setzen, `armee_moral` liest sie. Szene und Schnellkampf rufen es an derselben Stelle (bis K-920 setzte der Kern sie erst
## nach dem Aufstellen).
func taverne_setzen(b: Dictionary) -> void:
	if belagerung == null or not bool(b.get("taverne", false)): return
	var tv: Dictionary = seiten_bonus.get(1, {})
	tv["morale"] = int(tv.get("morale", 0)) + Rules_Belagerung.taverne_moral(true)
	seiten_bonus[1] = tv


## K-920: Die Eigenart der Stadt (S-090) für eine Seite: Angriff, Verteidigung, Glück, Moral über `seiten_bonus` -- für
## Szene und Schnellkampf gleich, vor den Armeen. `sb` wie `setup.stadt_bonus` ({seite: "verteidiger"|"angreifer", …}).
func stadt_bonus_setzen(sb: Dictionary) -> void:
	if sb.is_empty(): return
	var seite := 1 if str(sb.get("seite", "verteidiger")) == "verteidiger" else 0
	_stadt_bonus_addieren(seite, sb)
	# S-670: Gebäudeboni der Verteidiger neben einer Eigenart der Angreiferseite
	if sb.get("verteidiger_extra") is Dictionary: _stadt_bonus_addieren(1, sb.verteidiger_extra)


## S-670: Stadtboni einer Seite zu `seiten_bonus` addieren (vorher überschrieb die Eigenart, was schon dort stand). Der Gral:
## die Verteidigung des Helden (+6 Amboss) kommt zu der jedes Stapels dazu [Exe: R129; ob sie doppelt zählt, ist
## unbestätigt]; Zauberkraft über `held_zusatzkraft`, Wissen als Mana (+10 je Punkt).
func _stadt_bonus_addieren(seite: int, sb: Dictionary) -> void:
	var ziel: Dictionary = seiten_bonus.get(seite, {})
	var h_def := int(sb.get("held_verteidigung", 0)) if helden.get(seite) != null else 0
	for k in ["attack", "defence", "luck", "morale", "held_zauberkraft"]:
		var plus := int(sb.get(k, 0)) + (h_def if k == "defence" else 0)
		if plus != 0 or not ziel.has(k): ziel[k] = int(ziel.get(k, 0)) + plus
	if bool(sb.get("runen_frei", false)): ziel["runen_frei"] = true
	seiten_bonus[seite] = ziel
	var wissen := int(sb.get("held_wissen", 0))
	if wissen > 0 and helden.get(seite) is Dictionary:
		# [Exe: 0x00dafe00, 0xd560b7: steigt das Höchstmana, bekommt das Mana den Unterschied; Annahme: es bleibt nach dem Kampf]
		Rules_Held.von(helden[seite]).mana = Rules_Held.von(helden[seite]).mana + wissen * 10


## Schießende Türme (Seite 1) und das Katapult (Seite 0, nur mit Helden -- jeder hat eines, aber nur der Angreifer bringt
## es an die Mauer, Kompendium §2.10) als Maschinen in der Initiativleiste: Sie handeln, zählen aber nicht für Sieg und
## Niederlage (§11). Initiative 10 für beide [Kompendium §2.10 für das Katapult; Annahme für die Türme].
func belagerungs_kaempfer_anmelden() -> void:
	if belagerung == null or atb == null:
		return
	for name in belagerung.schiessende_tuerme():
		var c = atb.add_combatant("TURM_" + str(name), 10.0, 1, 0, false, true, true)
		belagerungs_kaempfer[str(c.id)] = str(name)
	if katapult_held != null:
		var k = atb.add_combatant("KATAPULT", 10.0, 0, 0, false, true, true)
		belagerungs_kaempfer[str(k.id)] = "KATAPULT"


## Ein Turm schießt (10_kampf §10.2): auf den nächsten Stapel des Angreifers, Schaden nur nach der Stadtstufe -- ohne
## Verteidigung, Fertigkeiten und Glück; die Blutrage fängt ab wie jeden Schaden. {} ohne Ziel, sonst
## {ziel: Stapel, schaden, abgefangen, tot}.
func turm_schuss(name: String) -> Dictionary:
	var ziel = turm_ziel(name)
	if ziel == null:
		return {}
	var dmg: int = belagerung.turm_schaden_von(name)
	var ab: Dictionary = rage_absorbieren(ziel, dmg)
	var abgefangen := int(ab.get("absorbiert", 0))
	if abgefangen > 0: dmg = int(ab.get("schaden", dmg))
	var tot := schaden_anwenden(ziel, dmg)
	tote_buchen(ziel, tot, 1)                                        # T-960
	# K-920: den Tod bucht der Kern gleich, wie bei `schlagen` (die Szene tat es nach dem Treffer). Bis K-920 blieb ein
	# vom Turm vernichteter Stapel im Kern bis zu seinem Zug stehen und bekam einen leeren Zug in der Leiste.
	var tod = gefallen(ziel) if ziel.anzahl <= 0 and ziel.lebt else null
	return {"ziel": ziel, "schaden": dmg, "abgefangen": abgefangen, "tot": tot, "tod": tod}


## Wie oft das Katapult in seinem Zug schießt: einmal, zweimal mit *Katapult*, dreimal mit *Bimssteinregen* (R41).
func katapult_schuesse() -> int:
	return Rules_Kriegsmaschinen.schuesse(katapult_held, Rules_Kriegsmaschinen.KATAPULT)


## Ein Zug des Katapults (10_kampf §10.3, R162): **ein** Ziel aus katapult_ziele() für alle katapult_schuesse() Schüsse
## des Zuges [Exe: Regeln::Schuss_Ausfuehren 0x00bcf780; unbestätigt]. Im Original wählt es die Kampf-KI (ohne die Fähigkeit
## *Katapult* auch für den Menschen) nach ihrer Lagebewertung (K-938, katapult_zielen). Zufallszüge in dieser Folge:
## Mischen der Kandidaten, dann je Schuss Wurf 1..100, Ersatzziel (nur beim Fehlwurf),
## Schaden -- der Schnellkampf ruft das hier, die Szene geht dieselben Schritte; Kampfwiederholungen (K-150) bleiben treu.
## [] ohne Ziel, sonst je Schuss das Ergebnis von katapult_schuss. Die Szene geht denselben Weg in Schritten
## (katapult_zielen, dann katapult_schuss je Schuss), um jeden Treffer zu zeigen.
## K-938: `wahl` ist das Bauwerk, das ein Mensch mit der Fähigkeit *Katapult* angeklickt hat (aus dem Protokoll); ist es
## kein zulässiges Ziel, wählt der Kern.
func katapult_zug(rng: RandomNumberGenerator, wahl: String = "") -> Array:
	var gezielt := wahl if wahl != "" and katapult_ziele().has(wahl) else katapult_zielen(rng)
	if gezielt == "":
		return []
	var aus: Array = []
	for i in range(katapult_schuesse()):
		aus.append(katapult_schuss(rng, gezielt))
	return aus


## K-938: Das Ziel eines Katapultzuges, wie die Kampf-KI des Originals es wählt (R164) -- "" ohne Ziel. Je Bauwerk aus
## katapult_ziele() ein Kandidat; die Folge wird gemischt (Fisher-Yates) und der erste mit dem höchsten Wert genommen
## [Exe: FUN_00d7d610 0x00d7d610, Mischen 0x00d7dcf8; Mischen bestätigt: Emulation (r164_katapult_ki, 877 Fälle, R-993), gleichverteilt unter Annahme eines gleichverteilten Gebers; Holen und Setzen des Gebers 0x00d7dcb9-0x00d7dcf5 (FUN_00c2fe80, Geber-Slot 4) nicht emuliert; Wahl unbestätigt]. Der Wert ist die Änderung der Lage durch den Schuss
## (katapult_wert); ein Treffer, der nichts einreißt, kostet jedes Bauwerk gleich viel Lebenspunkte -- dann ist es ein
## Gleichstand, also eine gleichverteilte Wahl.
func katapult_zielen(rng: RandomNumberGenerator) -> String:
	var ziele := katapult_ziele()
	if ziele.is_empty():
		return ""
	for i in range(ziele.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t = ziele[i]; ziele[i] = ziele[j]; ziele[j] = t
	var bester := str(ziele[0])
	var bester_wert := katapult_wert(bester)
	for z in ziele.slice(1):
		var w := katapult_wert(str(z))
		if w > bester_wert:                  # ersetzt wird nur bei echtem Vorteil
			bester = str(z); bester_wert = w
	return bester


## K-938: Was der Einsturz von `ziel` der Angreiferseite in der Lagebewertung der Kampf-KI bringt (R164), in Einheiten
## des Schadensterms (Anzahl · mittlerer Schaden, Gewicht 1000 in FUN_00d73550). 0, wenn ein Schuss das Bauwerk nicht
## einreißt -- dann senkt er nur die Lebenspunkte des Verteidigers, für jedes Ziel um dasselbe.
## - Turm: der stehende Turm zählt seinen Turmschaden in der Kraft des Verteidigers -- Belagerung.turm_schaden_von
##   (Grundwert 70/50, ×1,25 mit SPELL_TOWN_TOWERS vor dem Faktor, F = Stufenfaktor gebaute/Gesamt) [Exe:
##   CCombatTownBuilding::vslot3_o160 0x00dc8340; Rechenweg bestätigt: Emulation (r164_katapult_ki, R-993); F =
##   Stufenfaktor und P unbestätigt; die 50 des Originals gilt nur ohne Objekt P, das der Port nicht kennt; offen
##   FUN_00c76600 (+ Hälfte bei Kennung 0x49/0x4b)].
## - Mauer, Tor: der Weg öffnet sich -- eigene Bodennahkämpfer erreichen den Gegner (Faktor 0 → 1), die Schützen des
##   Verteidigers verlieren ihren Doppelwert (unbedroht ×2), dafür kommen seine Nahkämpfer heraus und bedrohen die
##   eigenen Schützen [Exe: FUN_00d71ab0 0x00d71ab0, FUN_00d71f30 (Rechenweg bestätigt: Emulation (r164_katapult_ki, 4615 Fälle, R-993)), FUN_00d83390].
## Vereinfachung [Annahme]: Einsturz, wenn die Lebenspunkte höchstens den mittleren Katapultschaden betragen (das Original
## spielt den gewürfelten Schuss in der Vorausschau FUN_00d7d400 durch, samt Abweichung); die Erreichbarkeit wird nicht
## geflutet, sondern als „Weg offen oder nicht“ genommen; Flieger und Mauerüberwinder zählen wie im Original nicht als
## gesperrt.
func katapult_wert(ziel: String) -> float:
	if belagerung == null or not belagerung.heil(ziel): return 0.0
	var spanne: Array = Rules_Belagerung.KATAPULT_SCHADEN[clampi(katapult_stufe, 0, Rules_Belagerung.KATAPULT_SCHADEN.size() - 1)]
	if int(belagerung.tp.get(ziel, 0)) > (int(spanne[0]) + int(spanne[1])) / 2: return 0.0
	if ziel.ends_with("_TOWER"): return float(belagerung.turm_schaden_von(ziel))     # R164 (R-993), siehe Kopf
	if not (ziel == "GATE" or ziel.begins_with("WALL_")): return 0.0
	if not belagerung.mauer_geschlossen(): return 0.0
	var wert := 0.0
	for s in lebende():
		if s.ist_maschine: continue
		var kraft := float(katapult_kraft(s.anzahl, float(s.wert("MinDamage")), float(s.wert("MaxDamage"))))
		var schuetze: bool = s.ist_schuetze()
		var gesperrt: bool = not schuetze and not s.fliegt(true)
		if s.seite == 0:
			if gesperrt: wert += kraft              # eigene Nahkämpfer kommen an den Gegner
			elif schuetze: wert -= kraft            # eigene Schützen verlieren ihren Doppelwert
		else:
			if gesperrt: wert -= kraft              # Nahkämpfer des Verteidigers kommen heraus
			elif schuetze: wert += kraft            # seine Schützen sind nicht mehr unbedroht
	return wert


## Ein Katapultschuss auf `gezielt` [Exe: Kampf::f_00bd04d0 0x00bd04d0, R162; Genauigkeit bestätigt K-939]: trifft mit
## der Genauigkeit (katapult_genauigkeit); sonst schlägt er in ein zufälliges **anderes stehendes** Bauwerk ein. Ist das
## Ziel schon gefallen (zweiter Schuss eines Zugs nach dem Fall, oder gezielt auf Trümmer), geht der Schuss ebenso auf ein
## anderes stehendes Bauwerk [Fan-Messung K-939: rund 20 Schüsse auf ein gefallenes Tor, keiner in die Trümmer, alle auf
## stehende Mauern; je Belagerung höchstens so viele Mauertreffer wie Mauerabschnitte]. Nur ohne stehendes Bauwerk
## verpufft er (`truemmer`). Schaden nach der Kriegsmaschinen-Meisterschaft. Fällt dabei ein Turm, scheidet sein Kämpfer
## aus. {ziel (getroffen), gezielt, abgewichen, treffer (immer wahr), schaden, rest (TP danach), zerstoert (eben
## gefallen), truemmer}.
func katapult_schuss(rng: RandomNumberGenerator, gezielt: String) -> Dictionary:
	var ziel := gezielt
	var trifft: bool = Rules_Belagerung.katapult_trifft(katapult_genauigkeit, rng)
	if not trifft or not belagerung.heil(gezielt):
		var andere: Array = belagerung.katapult_ziele(false, gezielt)
		if not andere.is_empty():
			ziel = str(andere[rng.randi_range(0, andere.size() - 1)])
	var dmg: int = Rules_Belagerung.katapult_schaden(katapult_stufe, rng)
	var stand: bool = belagerung.heil(ziel)
	var ab: int = belagerung.schaden(ziel, dmg)
	var zerstoert: bool = stand and belagerung.zerstoert(ziel)
	if zerstoert and atb != null:
		var kaempfer = atb.get_combatant("TURM_" + ziel)
		if kaempfer != null: kaempfer.alive = false
	return {"ziel": ziel, "gezielt": gezielt, "abgewichen": ziel != gezielt, "treffer": true, "schaden": ab,
		"rest": int(belagerung.tp.get(ziel, 0)), "zerstoert": zerstoert, "truemmer": not stand}


## Der Wachposten der Stadt (K-130) im Kern: ein führerloser Stapel Verteidiger (Rules_Belagerung.wachposten) auf seinem
## Feld, sonst auf dem ersten freien im Umkreis von zwei Feldern (wie combat.gd._wachposten_aufstellen); seine
## Überlebenden gehen in keine Armee zurück (`herkunft` „wachposten“). null ohne Wachposten.
func wachposten_aufstellen(stadtstufe: int, monat: int, creatures: Dictionary):
	var w: Dictionary = Rules_Belagerung.wachposten(stadtstufe, monat,
		belagerung != null and (belagerung.existiert("GATE") or belagerung.existiert("WALL_0")))
	if w.is_empty():
		return null
	var key := _kreatur_schluessel(str(w.kreatur), creatures)
	if key == "":
		return null
	var soll: Vector2i = w.feld
	var feld := Vector2i(-1, -1)
	if not versperrt(soll, 1, null):
		feld = soll
	else:
		for dy in range(-2, 3):
			for dx in range(-2, 3):
				var c: Vector2i = soll + Vector2i(dx, dy)
				if feld.x < 0 and c.x >= 0 and c.x < spalten and c.y >= 0 and c.y < zeilen and not versperrt(c, 1, null):
					feld = c
	if feld.x < 0:
		return null
	# K-920: direkt aufs Feld und unter der Kennung der Szene („WACHPOSTEN“), damit ein Protokoll der Szene hier
	# nachläuft; bis K-920 stellte `aufstellen` ihn erst woanders hin, unter „V<n>“.
	return stapel_neu({"key": key, "count": int(w.anzahl)}, 1, feld, "WACHPOSTEN", creatures, 0, "wachposten", null, {},
		true)


## CREATURE_* -> Kreaturenschlüssel, wie GameData.creature_key_for: erst die Tabelle (T-240), dann nach dem Namen.
static func _kreatur_schluessel(kennung: String, creatures: Dictionary) -> String:
	var aus_tabelle := str(Kreaturkennung.schluessel(kennung))
	if aus_tabelle != "":
		return aus_tabelle
	var will := kennung.replace("CREATURE_", "").replace("_", "").to_lower()
	for key in creatures:
		if str(creatures[key].get("_id", "")).replace("_", "").to_lower() == will:
			return str(key)
	return ""


## Nächster lebender Stapel **der Seite `seite`** zu einem Feld — die Zielwahl
## der Türme. Ein Turm gehört dem Verteidiger und sucht sich Seite 0.
func naechster_stapel_zu(feld: Vector2i, seite: int):
	var bester = null
	var beste := 1 << 30
	for o in stapel:
		if not o.lebt or o.seite != seite: continue
		for c in o.felder():
			var d: int = maxi(absi(c.x - feld.x), absi(c.y - feld.y))
			if d < beste:
				beste = d
				bester = o
	return bester


## Worauf ein Turm schießt: der nächste Stapel des Angreifers, oder `null`.
func turm_ziel(name: String):
	if belagerung == null or not belagerung.heil(name): return null
	return naechster_stapel_zu(
		Rules_Belagerung.TURM_FELD.get(name, Vector2i(spalten - 1, zeilen / 2)), 0)


## Worauf das Katapult zielen darf (K-946, R162): heile Mauerabschnitte, das Tor und die Seitentürme vom ersten Zug an,
## den Hauptturm erst, wenn kein Seitenturm mehr steht [Exe: Kampf::f_00bcfd60 0x00bcfd60; unbestätigt]. Bis K-946 nahm
## der Port Türme erst nach Mauer und Tor -- das stand nirgends im Code des Originals. Die Wahl daraus trifft katapult_zug.
func katapult_ziele() -> Array:
	if belagerung == null: return []
	return belagerung.katapult_ziele()


# ------------------------------------------------ Zermalmender Schlag gegen Bauwerke (K-600)
## Schaden je Kreatur [Daten: Stronghold/CrushigBlowCoef 10 (so geschrieben)]: beim Bauwerk ersetzt Anzahl · Koeffizient
## den ganzen Schaden [Exe: Regeln::Schlag_Schaden 0x00bc00f0, R6; unbestätigt]. Spieltext: „kann bei Belagerungen
## Stadtmauern und Türme demolieren“ [Daten]. Gezielt wird wie bei einem Stapel: hinziehen, angrenzend zuschlagen
## [Annahme]; ohne Glückswurf und ohne Gegenwehr [Annahme].
const ZERMALMEN_BAUWERK_JE_KREATUR := 10


## Kann `s` Bauwerke angreifen? Zermalmender Schlag, Belagerung, nur der Angreifer [Annahme: der Verteidiger zerschlägt
## seine eigene Mauer nicht].
func bauwerke_angreifbar(s: Stapel) -> bool:
	return belagerung != null and Rules_Faehigkeiten.AKTIV and s.lebt and s.anzahl > 0 and s.seite == 0 \
		and s.hat("ABILITY_CRUSHING_BLOW")


## Grenzt `s`, den Anker auf `anker` gedacht, an ein Feld des Bauwerks `name`?
func an_bauwerk(s: Stapel, anker: Vector2i, name: String) -> bool:
	var ziel: Array = Rules_Belagerung.felder(name)
	for dx in range(s.groesse):
		for dy in range(s.groesse):
			var c := anker + Vector2i(dx, dy)
			for f in ziel:
				if maxi(absi(c.x - f.x), absi(c.y - f.y)) <= 1: return true
	return false


## Die Bauwerke, die `s` jetzt erreichen und schlagen kann: [{ziel, feld, kosten, turm}] mit dem billigsten Feld je
## Bauwerk; Mauer und Tor vor den Türmen, dann nach Weg [Annahme].
func bauwerk_lage(s: Stapel) -> Array:
	var aus: Array = []
	if not bauwerke_angreifbar(s): return aus
	var erreichbare := erreichbar(s)
	for name in belagerung.tp:
		var n := str(name)
		if not belagerung.heil(n): continue
		var bestes = null
		var kosten := INF
		if an_bauwerk(s, s.feld, n):
			bestes = s.feld
			kosten = 0.0
		else:
			for k in erreichbare:
				if float(erreichbare[k].kosten) < kosten and an_bauwerk(s, k, n):
					kosten = float(erreichbare[k].kosten)
					bestes = k
		if bestes != null:
			aus.append({"ziel": n, "feld": bestes, "kosten": kosten, "turm": n.ends_with("TOWER")})
	aus.sort_custom(func(a, b):
		if bool(a.turm) != bool(b.turm): return not bool(a.turm)
		return float(a.kosten) < float(b.kosten))
	return aus


## Zermalmender Schlag gegen ein angrenzendes, intaktes Bauwerk. Fällt ein Turm, verlässt er die Initiativleiste wie
## beim Katapult; ein gefallener Mauerabschnitt ist begehbar (Rules_Belagerung.Zustand.durchlass). {} wenn nicht erlaubt.
func bauwerk_schlagen(s: Stapel, name: String) -> Dictionary:
	if not bauwerke_angreifbar(s) or not belagerung.heil(name) or not an_bauwerk(s, s.feld, name): return {}
	var ab: int = belagerung.schaden(name, s.anzahl * ZERMALMEN_BAUWERK_JE_KREATUR)
	var zerstoert: bool = belagerung.zerstoert(name)
	if zerstoert and atb != null:
		var kaempfer = atb.get_combatant("TURM_" + name)
		if kaempfer != null: kaempfer.alive = false
	return {"ziel": name, "schaden": ab, "zerstoert": zerstoert}


# ============================================================ Kampfende
## Welche Seiten haben noch eine kampffähige **Einheit**? Kriegsmaschinen und
## Türme zählen nicht — sonst wäre keine Belagerung zu gewinnen, solange noch ein
## Turm steht (§11, `00_stolpersteine.md` §10.3).
func seiten_lebendig() -> Dictionary:
	var out := {}
	for o in stapel:
		# K-991: Beschworene (Elementare, Phönix, Bienenstock, Gerufene) und Phantome halten ihre Seite nicht am Leben
		# [Exe: CCombatArmy::vslot59_o32 0x00c528a0 -- Kreatur nicht tot, Beschworen-Kennzeichen +0xd8 aus, kein
		# SPELL_PHANTOM; Logbuch R124; bestätigt: Emulation (r124_kampfende, vslot59 820 Fälle, R-993)]
		if o.lebt and o.anzahl > 0 and not o.ist_maschine and not o.gerufen and not o.ist_phantom: out[o.seite] = true
	for seite in dreier:                    # K-230: im Duell 3x3 lebt eine Seite, solange eine Armee wartet
		if not dreier_frei(seite).is_empty(): out[seite] = true
	return out


## K-886: Stehen noch zwei Seiten im Kampf? Wie `combat.gd _check_end` (K-992): die Seiten aus `atb.sides_alive`, die
## auch `seiten_lebendig` führt -- eine Seite nur mit Gerufenen oder Phantomen ist geschlagen [Exe: CCombatArmy::vslot59_o32
## 0x00c528a0, R124; bestätigt: Emulation r124_kampfende]. Vorher prüfte `ausspielen` nur `sides_alive` und lief weiter.
## Anders als `seiten_lebendig` zählt ein lebender Stapel mit Anzahl 0 noch mit: einen ungebuchten Tod bucht die Schleife
## nach und zählt ihn (`tote_nachgebucht`, K-450) -- im regulären Ablauf ist jeder Tod gebucht, dann gilt dasselbe.
func beide_seiten_im_feld() -> bool:
	var im_feld := {}
	for o in stapel:
		if o.lebt and not o.ist_maschine and not o.gerufen and not o.ist_phantom: im_feld[o.seite] = true
	for seite in dreier:                    # K-230: im Duell 3x3 lebt eine Seite, solange eine Armee wartet
		if not dreier_frei(seite).is_empty(): im_feld[seite] = true
	var n := 0
	for seite in atb.sides_alive():
		if im_feld.has(seite): n += 1
	return n >= 2


## −1 = läuft noch, sonst die siegreiche Seite.
func sieger() -> int:
	if skript_sieger >= 0: return skript_sieger          # R-490: Finish(seite) des Kampfskripts
	var s := seiten_lebendig()
	if s.size() == 1: return int(s.keys()[0])
	if s.is_empty(): return -1
	return -1

# ============================================================ Duell 3x3 (K-230)
## Duell 3x3 [Daten: UI/MPDMCreate/TTTripleHeroes.txt „Duell für zwei Spieler, in dem jeder Spieler drei Armeen
## hat und im Kampf zwischen ihnen wechseln kann.“]: Je Seite drei Helden mit Armee, einer kämpft, zwei warten.
## Gewechselt wird im eigenen Zug [Daten: UI/MPDMWait/TripleHeroesView/FLEE_START_NOT_YOUR_JOG_DIAL.txt „Kann
## Duellheld nicht wechseln - nicht Euer Zug oder Start/Flucht-Einstellung aktiv“] über den Knopf Start/Flucht
## [Exe: Kampfsteuerrad, Befehle triple_rotate_left/right und triple_start_flee; unbestätigt]. Geschlagen ist eine
## Seite erst, wenn alle drei Armeen geschlagen sind (`seiten_lebendig`).
##
## `dreier[seite]`: Plätze {held, armee (Aufbau, solange der Held nicht angetreten ist), stapel (seine Stapel danach,
## auch Tote und Kriegsmaschinen), angetreten}; `dreier_aktiv[seite]`: der kämpfende Platz. Ohne Plätze – jeder
## andere Kampf – ändert sich nichts.
var dreier := {0: [], 1: []}
var dreier_aktiv := {0: 0, 1: 0}
## Stapel, die das Feld verlassen haben (ausgewechselt oder verschwunden): Ihre Kennungen bleiben vergeben
## (`naechste_nummer`, `maschinen_aufstellen`).
var _ausgeschieden: Array = []


## Plätze einer Seite einrichten, wenn die Armee von Platz 0 steht: Was jetzt auf der Seite steht (Armee und
## Kriegsmaschinen des ersten Helden), gehört Platz 0. `plaetze`: [{held, armee: [{key, count}]}, …].
func dreier_setzen(seite: int, plaetze: Array) -> void:
	var liste: Array = []
	for i in plaetze.size():
		var p: Dictionary = plaetze[i]
		liste.append({"held": p.get("held"), "armee": Array(p.get("armee", [])).duplicate(true), "stapel": [],
			"angetreten": i == 0})
	if not liste.is_empty():
		for s in stapel:
			if s.seite == seite: liste[0].stapel.append(s)
	dreier[seite] = liste
	dreier_aktiv[seite] = 0


func ist_dreier(seite: int) -> bool:
	return Array(dreier.get(seite, [])).size() > 1


## Hat Platz `i` noch eine kampffähige Armee? Vor dem ersten Auftritt zählt die Aufstellung; Kriegsmaschinen
## zählen nicht mit (wie in `seiten_lebendig`).
func platz_lebt(seite: int, i: int) -> bool:
	var p: Dictionary = dreier[seite][i]
	if not bool(p.angetreten):
		for e in p.armee:
			if Rules_Armeestapel.von(e).count > 0: return true
		return false
	for s in p.stapel:
		if s.lebt and s.anzahl > 0 and not s.ist_maschine: return true
	return false


## Plätze, die für die Seite antreten können: nicht der kämpfende, mit lebender Armee.
func dreier_frei(seite: int) -> Array:
	var out: Array = []
	for i in Array(dreier.get(seite, [])).size():
		if i != int(dreier_aktiv[seite]) and platz_lebt(seite, i): out.append(i)
	return out


## Gehört `s` einer Armee der Seite, die gerade nicht kämpft – etwa als Leiche einer ausgewechselten oder
## geschlagenen Armee? Ihre Gefallenen bleiben liegen, zurückholen kann sie aber nur ihr eigener Held: Schutzengel
## (R-100) und Handlungen an eigenen Toten (`eigener_toter`) greifen nur auf die kämpfende Armee [Annahme]. Sonst
## stünde ein Stapel für einen fremden Helden auf dem Feld und hielte zugleich seinen Platz am Leben.
func andere_armee(s: Stapel) -> bool:
	if s == null or not ist_dreier(s.seite): return false
	var plaetze: Array = dreier[s.seite]
	for i in plaetze.size():
		if i != int(dreier_aktiv[s.seite]) and Array(plaetze[i].stapel).has(s): return true
	return false


## Für die KI (I-350): die Plätze, zu denen die Seite jetzt wechseln könnte, mit ihrer Kampfkraft –
## [{platz, kraft}], leer ohne Duell 3x3. Nur Tatsachen; ob gewechselt wird, entscheidet `Rules_KI_Kampf`.
func dreier_lage(seite: int) -> Array:
	var out: Array = []
	for i in dreier_frei(seite):
		out.append({"platz": i, "kraft": dreier_kraft(seite, i)})
	return out


## Kampfkraft eines Platzes in der Währung der KI (Power): Restwert der lebenden Kreaturen wie
## `Rules_KI_Kampf.stapel_restwert`; vor dem ersten Auftritt Power × Anzahl der Aufstellung.
func dreier_kraft(seite: int, i: int) -> float:
	var p: Dictionary = dreier[seite][i]
	var k := 0.0
	if not bool(p.angetreten):
		for e in p.armee:
			var d: Dictionary = kreaturen.get(Rules_Armeestapel.von(e).key, {})
			k += float(int(d.get("Power", 0)) * Rules_Armeestapel.von(e).count)
		return k
	for s in p.stapel:
		if not s.lebt or s.anzahl <= 0 or s.ist_maschine: continue
		k += float((s.anzahl - 1) * s.tp_je + s.tp_spitze) * Rules_KI_Wert.wert_je_tp(int(s.daten.get("Power", 0)), s.tp_je)
	return k


## Darf `seite` jetzt zu Platz `i` wechseln? Nur im eigenen Zug – `am_zug` ist die Seite dessen, der gerade
## handelt (Kreatur oder Held) – und nur zu einer wartenden Armee, die noch lebt.
func wechsel_erlaubt(seite: int, am_zug: int, i: int) -> bool:
	return ist_dreier(seite) and seite == am_zug and dreier_frei(seite).has(i)


## Wechseln: Die kämpfende Armee der Seite verlässt das Feld, die von Platz `i` tritt an, ihr Held wird der Held
## der Seite (`helden`, `held_eff`).
## * Die Gehenden behalten Anzahl, Trefferpunkte, Munition und verbrauchte Einsätze; ihre Zauberwirkungen enden,
##   ihre Kämpfer ruhen in der Initiativleiste (`alive = false`) [Annahme: wie beim Verlassen eines Kampfes]. Tote
##   bleiben als Leichen liegen, zurückholen kann sie nur ihr eigener Held (`andere_armee`). Beschworene, Phantome
##   und Herbeigerufene gehören keinem Platz und verschwinden [Annahme].
## * Die Kommenden: beim ersten Auftritt stellt `neu_aufstellen` (Callable(armee: Array, seite: int) -> Array[Stapel])
##   Kriegsmaschinen und Armee auf – die Szene mit Figuren, ohne Callable der Kern –; danach stehen ihre Stapel mit
##   ihrem Stand wieder auf den Aufstellungsfeldern, die Kriegsmaschinen auf ihren alten Feldern. Ihre Kämpfer
##   beginnen wie zu Kampfbeginn (ATB 0 bis 0,25) [Annahme].
## Liefert {raus: [Stapel], rein: [Stapel], weg: [Stapel], held}.
func wechseln(seite: int, i: int, creatures: Dictionary, neu_aufstellen := Callable()) -> Dictionary:
	var alt: Dictionary = dreier[seite][int(dreier_aktiv[seite])]
	var neu: Dictionary = dreier[seite][i]
	var raus: Array = []
	var weg: Array = []
	for s in stapel.duplicate():
		if s.seite != seite or not s.lebt: continue
		freigeben(s)
		stapel.erase(s)
		nach_id.erase(s.id)
		_ausgeschieden.append(s)
		if s.comb != null: s.comb.alive = false
		if Array(alt.stapel).has(s):
			s.effekte.clear()
			raus.append(s)
		else:
			weg.append(s)
	dreier_aktiv[seite] = i
	helden[seite] = neu.held
	held_eff[seite] = Rules_Modifiers.hero_effective(neu.held) if neu.held != null else {}
	var rein: Array = []
	if not bool(neu.angetreten):
		neu.angetreten = true
		if neu_aufstellen.is_valid():
			rein = Array(neu_aufstellen.call(Array(neu.armee), seite))
		else:
			var vorher := stapel.size()
			maschinen_aufstellen(neu.held, seite, held_eff[seite])
			armee_moral(aufstellen(Array(neu.armee), seite, creatures), seite)   # K-890
			rein = stapel.slice(vorher)
		neu.stapel = rein.duplicate()
	else:
		rein = _dreier_zurueck(neu, seite, creatures)
	for s in rein:
		if s.comb == null: continue
		s.comb.alive = true
		s.comb.defending = false
		s.comb.waited_this_cycle = false
		s.comb.atb = atb.rng.randf_range(0.0, Rules_ATB.START_RANDOM_MAX) if atb != null else 0.0
	return {"raus": raus, "rein": rein, "weg": weg, "held": neu.held}


## Die lebenden Stapel eines Platzes zurück aufs Feld: Kreaturen auf die Aufstellungsfelder der Seite, Kriegsmaschinen
## auf ihr altes Feld (oder ein freies der Seite). Wer keinen Platz findet, wartet weiter.
func _dreier_zurueck(platz: Dictionary, seite: int, creatures: Dictionary) -> Array:
	var rein: Array = []
	var kreaturen_z: Array = []
	var eintraege: Array = []
	for s in platz.stapel:
		if not s.lebt or s.anzahl <= 0: continue
		if s.ist_maschine:
			var feld = s.feld if not versperrt(s.feld, s.groesse, null) else freies_feld(seite, s.groesse, s.feld.y)
			if feld == null: continue
			s.feld = feld
			s.start_feld = feld
			stapel.append(s)
			nach_id[s.id] = s
			_ausgeschieden.erase(s)
			belegen(s)
			rein.append(s)
		else:
			kreaturen_z.append(s)
			eintraege.append({"key": s.key, "count": s.anzahl})
	var felder := aufstellungs_felder(eintraege, seite, creatures)
	for k in kreaturen_z.size():
		if k >= felder.size() or felder[k] == null: continue
		var s = kreaturen_z[k]
		s.feld = felder[k]
		s.start_feld = s.feld
		s.bewegt = false
		stapel.append(s)
		nach_id[s.id] = s
		_ausgeschieden.erase(s)
		belegen(s)
		rein.append(s)
	return rein


## Ist die kämpfende Armee der Seite geschlagen und wartet noch eine, tritt die nächste an – in der Reihenfolge der
## Plätze [Annahme: das Original lässt vermutlich wählen (Start in TripleHeroesView), der Port nimmt die nächste].
## Liefert das Ergebnis von `wechseln`, oder {}, wenn nichts zu tun ist.
func einspringen(seite: int, creatures: Dictionary, neu_aufstellen := Callable()) -> Dictionary:
	if not ist_dreier(seite): return {}
	for o in stapel:
		if o.seite == seite and o.lebt and o.anzahl > 0 and not o.ist_maschine: return {}
	var frei := dreier_frei(seite)
	if frei.is_empty(): return {}
	return wechseln(seite, int(frei[0]), creatures, neu_aufstellen)

# ============================================================ Kopflos ausspielen
## Ein ganzer Kampf ohne Szene: zwei Armeen hinein, Ergebnis heraus.
##
## Das ist der Satz, an dem K-010 gemessen wird. Die **Entscheidung** wird
## hineingereicht (`entscheider`), nicht hier getroffen — der Kern führt die
## Regeln aus, wer wen angreift, bestimmt die KI (`Rules_KI_Kampf.wahl`) oder ein
## Test. Damit bleibt der Kern frei von Spielstärke und die KI frei von Regeln.
##
## `entscheider`: Callable(lage: Dictionary) -> Dictionary mit
##   {art: "schuss"|"nahkampf"|"annaehern"|"warten"|"verteidigen", ziel: id, feld: Vector2i}
## Dynamischer Kampf (K-180, Spieloption GameCombatTurnSpeed: 0 Aus, 1 Langsam, 2 Normal, 3 Schnell): Zeit je Zug =
## DynamicBattle_HeroTimeToCommand 20 s × DynamicBattle_SpeedCoeffs 2 / 1,5 / 1 [Daten: DefaultStats.xdb, combat]; dass
## der Beiwert die Grundzeit multipliziert, ist [Annahme] (der Leser im Dekompilat ist nicht gefunden, NWorld::CCombat
## ::vslot11 legt nur die Stufe ab). Die Taktikphase hat 60 s, der Beiwert gilt dort nicht [Daten:
## DynamicBattle_TacticsTime 60, SpeedCoefAffectsTactics false]. 0 = ohne Zeitlimit.
const ZUGZEIT_GRUND := 20.0
const ZUGZEIT_BEIWERTE := [2.0, 1.5, 1.0]
const TAKTIKZEIT := 60.0

static func zugzeit(stufe: int) -> float:
	if stufe <= 0 or stufe > ZUGZEIT_BEIWERTE.size(): return 0.0
	return ZUGZEIT_GRUND * float(ZUGZEIT_BEIWERTE[stufe - 1])

static func taktikzeit(stufe: int) -> float:
	return TAKTIKZEIT if stufe > 0 else 0.0

## Was geschieht, wenn die Zeit abläuft: der Zug gilt als Verteidigen -- für Stapel und Held [Annahme: das Original
## lässt den Zug verstreichen; Verteidigen ist die Handlung, die nichts wählt]. Die Szene misst die Zeit (INV-2).
static func zeitablauf_handlung() -> Dictionary:
	return {"art": "verteidigen"}

## `held_entscheider` (K-110): Callable(lage: Dictionary) -> Dictionary mit
##   {art: "zauber"|"angriff"|"warten"|"verteidigen", ziel: id, zauber: id, feld: Vector2i}
##   -- das Format von `Rules_KI_Kampf.held_wahl`; `lage` kommt aus `held_lage`. Helden stehen
##   nur in der Leiste, wenn `helden_aufstellen` gerufen wurde; ohne Entscheider verteidigen sie.

var atb: Rules_ATB


## Ankerfelder einer Armee: Angreifer in Spalte 0, Verteidiger in der letzten,
## gleichmäßig über die Zeilen (§1.2). Was schon belegt ist (Kriegsmaschinen,
## Türme, ein früherer Stapel), wird zeilenweise umgangen — erst abwärts, dann
## aufwärts, notfalls eine Spalte weiter innen.
##
## Das ist **die** Aufstellung, für den kopflosen Kampf und den Kampfbildschirm
## gleichermaßen; vorher stand die Verteilung zweimal da. Liefert je Eintrag der
## Armee ein Feld oder `null` (leerer Stapel, kein Platz). Unbekannte Kreaturen
## bekommen ein Feld der Größe 1 -- ob sie antreten, entscheidet der Aufrufer.
##
## K-790/K-820: Die Seite **ohne Helden** (Neutrale, führerlose Garnisonen auf dem freien Feld) stellt das Original
## mit seiner Autoaufstellung auf (`_aufstellung_ohne_held`): Nahkämpfer eine Spalte vor dem Rand, Schützen am Rand,
## große Stapel mit dem Anker am Rand; die Zeilen aus den Hindernissen vor der Zone. `mit_held` = -1 liest
## `helden[seite]` (die Szene setzt sie vor
## der Aufstellung), 0/1 sagt es ausdrücklich (Schnellkampf: `Rules_KI_Schnellkampf.stellen`). Mit Helden, bei
## Belagerung und im Duell 3×3 bleibt die gleichmäßige Verteilung an der Randspalte.
func aufstellungs_felder(armee: Array, seite: int, creatures: Dictionary, _mit_held: int = -1) -> Array:
	var liste: Array = armee.slice(0, 7)
	var out := []
	if liste.is_empty(): return out
	# K-840: auch die Seite mit Held stellt das Original mit der Autoaufstellung auf [Messung K-790, eigene Seite]
	if belagerung == null and not ist_dreier(seite):
		return _aufstellung_ohne_held(liste, seite, creatures)
	var groessen := []
	var summe := 0
	for e in liste:
		var d: Dictionary = creatures.get(Rules_Armeestapel.von(e).key, {})
		var g: int = maxi(1, int(d.get("CombatSize", 1)))
		groessen.append(g)
		summe += g
	var luecke := float(zeilen - summe) / float(liste.size() + 1)
	var reihe := luecke
	var vergeben := {}
	for i in range(liste.size()):
		var g: int = groessen[i]
		if Rules_Armeestapel.von(liste[i]).count <= 0:
			out.append(null)
		else:
			var y: int = clampi(int(round(reihe)), 0, zeilen - g)
			var f = freies_feld(seite, g, y, vergeben)
			if f != null:
				for dx in range(g):
					for dy in range(g): vergeben[f + Vector2i(dx, dy)] = true
			out.append(f)
		reihe += g + luecke
	return out


## K-820: Die Autoaufstellung des Originals für die Seite ohne Helden [Exe: FUN_00c58f20 0x00c58f20, Durchgang
## FUN_00c58880 0x00c58880; unbestätigt -- auf dem freien Feld bestätigt: ein Stapel Zeile 8, zwei 8 und 4, Messung
## K-790]. Beim Kampfanfang ruft der Befehl CAutoPlaceCreatures (FUN_00653110 → 0x00b73b70 → CCombatArmy::vslot17)
## sie für jede Armee ohne Helden mit `force` = 1; die Konsolenvariable combat_new_autoplacing steht auf 1, also der
## kluge Weg. Kein Würfel. Ablauf (Zone 2 Spalten breit, lokale Spalte 0 = Rand, 1 = davor; Zeilen ungespiegelt):
##  1. Profil P1 je Zeile (FUN_00c5a240): freie Felder vor der Zone Richtung Gegner bis zum ersten Hindernis (Stapel
##     zählen nicht); P2[i] = min(P1[i], P1[i-1]) für zwei Zeilen hohe Stapel.
##  2. Große Stapel ohne Schuss: Zeilen nach P2 absteigend, lokale Spalte 1, sonst 0 (passt bei Zone 2 nur 0..1).
##  3. Schützen: das zyklische Fenster aus so vielen Zeilen, wie es Schützen gibt, mit der kleinsten P-Summe (erstes
##     echtes Minimum; P2, wenn die großen Kreaturen des Gegners über 55 % seiner Kraft stellen) -- dort, wo der Gang
##     vor der Zone am kürzesten ist (FUN_00c55dc0); Rand.
##  4. Nahkämpfer der Größe 1: Zeilen nach P1 absteigend, lokale Spalte 1 (FUN_00c56110).
##  5. Wer nicht passt: freies Feld der Zone wie die Seite mit Helden.
## Sortiert wird mit der Mischsortierung des Spiels (FUN_007046e0 / FUN_00c599a0), die nicht stabil ist: Auf dem
## freien Feld heißen die Zeilen 8, 4, 6, 10, 2, 7, 3, 5, 9, 1 (Original 1–10). Die Stapel je Gruppe ordnet
## FUN_00c5a3b0: Große und Nahkämpfer erst Nichtflieger, dann nach Tempo, wenn einer von zweien 8 oder mehr hat, sonst
## nach dem Wert; Schützen nach dem Wert. Den Wert (KI-Wert FUN_00d716f0) nimmt der Port als Lebenspunkte mit den
## Gleichstandsregeln aus K-790 [Annahme: gemessen ordnet es so]. Nicht nachgebaut [Exe, offen]: der Zweig
## „Schützenvorteil“ (FUN_00c585d0: eigene Schützen über 20 % und 1,3-mal stärker als die des Gegners), das
## gleichmäßige Verteilen gegen Flächenangriffe (über 35 %, FUN_00c58270), Goblins und Schildträger.
const AUTO_ZONE := 2                          ## Breite der Aufstellungszone [Exe: CCombatArmy::vslot44 0x00c4fb90]
const AUTO_TEMPO_GRENZE := 8                  ## W − Zone − 6 mit W = 16 [Exe: FUN_00c59600]
const AUTO_GROSSE_ANTEIL := 0.55              ## [Daten: DefaultStats Autoplacement EnemyLargeCreaturesMinRelativePower]
const AUTO_SCHUETZEN_ANTEIL := 0.2            ## [Daten: DefaultStats Autoplacement OurShootersMinRelativePower]
const AUTO_SCHUETZEN_VORTEIL := 1.3           ## [Daten: DefaultStats Autoplacement OurShootersMinRelativeAdvantage]


## Die Mischsortierung des Spiels [Exe: FUN_007046e0 0x007046e0 / FUN_00c599a0]: von unten mit Schrittweite, das
## Element des ersten Laufs nur, wenn es echt größer ist. Nicht stabil -- eine stabile Sortierung gäbe andere Zeilen.
static func spiel_sortieren(liste: Array, groesser: Callable) -> Array:
	var n := liste.size()
	if n <= 1: return liste.duplicate()
	var quelle: Array = liste.duplicate()
	var ziel: Array = []
	ziel.resize(n)
	var p := 0x40000000
	while n <= p: p >>= 1
	while p > 0:
		var schritt := 2 * p
		if schritt > n:
			for k in range(n - p, n): ziel[k] = quelle[k]
		for j in range(mini(p, n - p)):
			var i1 := j
			var i2 := j + p
			var aus := j
			while true:
				if groesser.call(quelle[i1], quelle[i2]):
					ziel[aus] = quelle[i1]; aus += p; i1 += schritt
					if i1 >= n:
						while i2 < n:
							ziel[aus] = quelle[i2]; aus += p; i2 += schritt
						break
				else:
					ziel[aus] = quelle[i2]; aus += p; i2 += schritt
					if i2 >= n:
						while i1 < n:
							ziel[aus] = quelle[i1]; aus += p; i1 += schritt
						break
		var t := quelle
		quelle = ziel
		ziel = t
		p >>= 1
	return quelle


## Zeilen nach einem Profil absteigend, mit der Sortierung des Spiels.
static func zeilen_nach_profil(profil: Array) -> Array:
	var paare: Array = []
	for i in range(profil.size()): paare.append([int(profil[i]), i])
	return spiel_sortieren(paare, func(x, y): return x[0] > y[0]).map(func(x): return x[1])


## Das Fenster aus `k` Zeilen (zyklisch) mit der kleinsten Profilsumme, erstes echtes Minimum [Exe: FUN_00c55dc0];
## liefert die Zeilen, Fensterzeilen zuerst (FUN_00c56110 sortiert die Marken).
static func zeilen_im_fenster(profil: Array, k: int) -> Array:
	var n := profil.size()
	var marke: Array = []
	marke.resize(n)
	marke.fill(0)
	if n == 0: return []
	k = clampi(k, 1, n)
	var summe := 0
	for i in range(k): summe += int(profil[i])
	var beste := 0
	var jetzt := summe
	for c in range(n):
		jetzt += int(profil[(c + k) % n]) - int(profil[c])
		if jetzt < summe:
			summe = jetzt
			beste = c + 1
	for i in range(k): marke[(beste + i) % n] = 1
	return zeilen_nach_profil(marke)


## P1 [Exe: FUN_00c5a240]: je Zeile die freien Felder vor der Zone Richtung Gegner bis zum ersten Hindernis.
func zeilenprofil(seite: int) -> Array:
	var aus: Array = []
	for y in range(zeilen):
		var n := 0
		for i in range(spalten - AUTO_ZONE):
			var x: int = AUTO_ZONE + i if seite == 0 else spalten - 1 - AUTO_ZONE - i
			if hindernisse.has(Vector2i(x, y)): break
			n += 1
		aus.append(n)
	return aus


## Die Armee der Gegenseite: ihre Stapel auf dem Feld, sonst `armeen_vorab` (K-840).
func _gegner_liste(seite: int) -> Array:
	var aus: Array = []
	for st in stapel:
		if st.seite != seite and st.lebt and st.anzahl > 0 and not st.ist_maschine:
			aus.append({"key": st.key, "count": st.anzahl})
	if aus.is_empty(): aus = Array(armeen_vorab.get(1 - seite, []))
	return aus


## Kraft eines Eintrags für die Merker: Anzahl × mittlerer Schaden, abgeschnitten wie katapult_kraft [Exe: FUN_00d71f30 --
## dort noch mal ein Faktor aus Angriff gegen Verteidigung, FUN_00d72f60; der Port lässt ihn weg: Annahme].
static func _auto_kraft(e: Dictionary, creatures: Dictionary) -> float:
	var d: Dictionary = creatures.get(Rules_Armeestapel.von(e).key, {})
	return float(katapult_kraft(Rules_Armeestapel.von(e).count, float(int(d.get("MinDamage", 0))), float(int(d.get("MaxDamage", 0)))))


## R164: der Schadensterm der Lagebewertung -- v = trunc(f32(f32(f32(min + max) · f32(n)) · 0,5)), dann
## v = trunc(f32(Faktor · f32(v))) mit dem Faktor aus FUN_00d72f60 (im Port 1 oder 0), alles float32 zur Null. Der
## Zusatzfaktor über [Bewerter+0x90] fehlt (Bedeutung offen). [Exe: FUN_00d71f30 0x00d71f30; bestätigt: Emulation
## (r164_katapult_ki, 4615 Fälle, R-993)]
static func katapult_kraft(anzahl: int, min_schaden: float, max_schaden: float, faktor: float = 1.0) -> int:
	var v := F.trunc_i(F.mul(F.mul(F.add(F.naechst(min_schaden), F.naechst(max_schaden)), F.r(float(anzahl))), 0.5))
	if faktor == 1.0: return v
	return F.trunc_i(F.mul(F.naechst(faktor), F.r(float(v))))


## Merker +0xde [Exe: Konst::f_00d75050 0x00d75050]: Die großen Nahkämpfer des Gegners stellen mehr als 55 % der Kraft
## seiner Nahkämpfer.
func _gegner_gross(seite: int, creatures: Dictionary) -> bool:
	var alle := 0.0
	var gross := 0.0
	for e in _gegner_liste(seite):
		var d: Dictionary = creatures.get(Rules_Armeestapel.von(e).key, {})
		if int(d.get("Shots", 0)) > 0: continue
		var w := _auto_kraft(e, creatures)
		alle += w
		if int(d.get("CombatSize", 1)) > 1: gross += w
	return alle > 0.0 and gross / alle > AUTO_GROSSE_ANTEIL


## Merker +0xd0 „Ranged advantage“ [Exe: Konst::f_00d75050, FUN_00d77250]: nur Schützen, oder die Schützen stellen mehr
## als 20 % der eigenen Kraft und sind 1,3-mal so stark wie die des Gegners (hat er keine: 100) -- und der Gegner
## besteht nicht nur aus Schützen. Das Original rechnet die Merker nur, wenn ein Mensch mitkämpft (FUN_00d76710); der
## Kern kennt keine Menschen und rechnet sie immer [Annahme].
func _schuetzenvorteil(liste: Array, seite: int, creatures: Dictionary) -> bool:
	var eigen := _auto_kraefte(liste, creatures)
	var gegner_liste := _gegner_liste(seite)
	var feind := _auto_kraefte(gegner_liste, creatures)
	var anteil: float = float(eigen.schuss) / maxf(float(eigen.gesamt), 0.000001)
	var verh: float = 100.0 if float(feind.schuss) <= 0.0 else float(eigen.schuss) / float(feind.schuss)
	var a: bool = bool(eigen.nur_schuetzen) or (anteil > AUTO_SCHUETZEN_ANTEIL and verh > AUTO_SCHUETZEN_VORTEIL)
	return a and not (bool(feind.nur_schuetzen) and not gegner_liste.is_empty())


static func _auto_kraefte(liste: Array, creatures: Dictionary) -> Dictionary:
	var aus := {"gesamt": 0.0, "schuss": 0.0, "nur_schuetzen": true}
	for e in liste:
		if Rules_Armeestapel.von(e).count <= 0: continue
		var w := _auto_kraft(e, creatures)
		aus.gesamt = float(aus.gesamt) + w
		if int(creatures.get(Rules_Armeestapel.von(e).key, {}).get("Shots", 0)) > 0: aus.schuss = float(aus.schuss) + w
		else: aus.nur_schuetzen = false
	return aus


## K-840: Freie Felder der Zone neben belegten (Hindernis, Stapel, schon vergeben), in lokalen Zonenkoordinaten
## (Spalte 0 = Rand) [Exe: FUN_00c585d0, Richtungen DAT_010910e8: oben, unten, zurück, vor, dann die Diagonalen].
func _nachbarn_belegter(seite: int, vergeben: Dictionary) -> Array:
	var richtungen := [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0),
		Vector2i(1, -1), Vector2i(1, 1), Vector2i(-1, -1), Vector2i(-1, 1)]
	var aus: Array = []
	var gesehen := {}
	for lc in range(AUTO_ZONE):
		for row in range(zeilen):
			var z := _auto_feld(seite, lc, row, 1)
			if not (hindernisse.has(z) or besetzt.has(z) or vergeben.has(z)): continue
			for d in richtungen:
				var n := Vector2i(lc + d.x, row + d.y)
				if n.x < 0 or n.x >= AUTO_ZONE or n.y < 0 or n.y >= zeilen or gesehen.has(n): continue
				var nz := _auto_feld(seite, n.x, n.y, 1)
				if hindernisse.has(nz) or besetzt.has(nz) or vergeben.has(nz): continue
				gesehen[n] = true
				aus.append(n)
	return aus


## Portanker eines Stapels der Größe `g` in lokaler Spalte `c` (0 = Rand) und Zeile `y` (unterste belegte).
func _auto_feld(seite: int, c: int, y: int, g: int) -> Vector2i:
	return Vector2i(c, y) if seite == 0 else Vector2i(spalten - c - g, y)


func _auto_frei(f: Vector2i, g: int, vergeben: Dictionary) -> bool:
	if f.y < 0 or f.y > zeilen - g or f.x < 0 or f.x > spalten - g: return false
	if versperrt(f, g, null): return false
	for dx in range(g):
		for dy in range(g):
			if vergeben.has(f + Vector2i(dx, dy)): return false
	return true


## K-820: Aufstellung der Seite ohne Helden wie die Autoaufstellung des Originals (siehe oben).
func _aufstellung_ohne_held(liste: Array, seite: int, creatures: Dictionary) -> Array:
	var out := []
	for _e in liste: out.append(null)
	var gruppen := {"gross": [], "schuetze": [], "nah": []}
	for i in range(liste.size()):
		var e := Rules_Armeestapel.von(liste[i])
		if e.count <= 0: continue
		var d: Dictionary = creatures.get(e.key, {})
		var g: int = maxi(1, int(d.get("CombatSize", 1)))
		var je: int = maxi(1, int(d.get("Health", 1)))
		var art: String = "schuetze" if int(d.get("Shots", 0)) > 0 else ("gross" if g > 1 else "nah")
		gruppen[art].append({"i": i, "g": g, "leben": e.count * je, "je": je,
			"flieger": 1 if bool(d.get("Flying", false)) else 0, "tempo": int(d.get("Speed", 0))})
	var p1 := zeilenprofil(seite)
	var p2: Array = [p1[0] if not p1.is_empty() else 0]
	for i in range(1, p1.size()): p2.append(mini(int(p1[i]), int(p1[i - 1])))
	var vergeben := {}
	var setzen := func(s: Dictionary, f: Vector2i) -> void:
		for dx in range(int(s.g)):
			for dy in range(int(s.g)): vergeben[f + Vector2i(dx, dy)] = true
		out[s.i] = f
	var schuetzen: Array = spiel_sortieren(gruppen.schuetze, _auto_vor_f0)
	# Die Merker rechnet das Original nur für die Armee eines Menschen (FUN_00d76710); der Port nimmt die Seite mit Held
	# [Annahme; gemessen: Neutrale ohne Schützenvorteil, K-790 Fall 8 -- Skelette 12/10, Bauern 12/4 fern der Schützen
	# 13/6 und 13/8 --, die eigene Seite mit: Bogenschützen 2/2, Fußsoldaten 3/2].
	var merker: bool = helden.get(seite) != null
	var fenster: Array = zeilen_im_fenster(p2 if merker and _gegner_gross(seite, creatures) else p1, maxi(1, schuetzen.size()))
	# K-840 Zweig „Schützenvorteil“ [Exe: FUN_00c585d0 0x00c585d0, danach läuft FUN_00c58880 für den Rest]: Schützen
	# ins Fenster am Rand, dann große und kleine Nahkämpfer (nach dem Wert) auf freie Nachbarfelder belegter Felder,
	# Fensterzeilen zuerst (Gewicht 2), ihre Nachbarzeilen danach (1). Die Kandidaten entstehen je Gruppe einmal.
	if merker and not schuetzen.is_empty() and _schuetzenvorteil(liste, seite, creatures):
		_schuetzen_setzen(schuetzen, fenster, seite, vergeben, setzen)
		var gewicht := {}
		for r in fenster.slice(0, schuetzen.size()): gewicht[int(r)] = 2
		for r in fenster.slice(0, schuetzen.size()):
			for n in [int(r) - 1, int(r) + 1]:
				if n >= 0 and n < zeilen and not gewicht.has(n): gewicht[n] = 1
		for art in ["gross", "nah"]:
			var kand := spiel_sortieren(_nachbarn_belegter(seite, vergeben),
				func(a, b): return int(gewicht.get(a.y, 0)) > int(gewicht.get(b.y, 0)))
			for s in spiel_sortieren(gruppen[art], _auto_vor_f0):
				for c in kand:
					var f = null
					for cc in ([c.x] if s.g == 1 else [c.x, c.x - 1]):
						if cc < 0 or cc + s.g > AUTO_ZONE: continue
						for y in ([c.y] if s.g == 1 else [c.y - 1, c.y]):
							var kf := _auto_feld(seite, cc, y, s.g)
							if f == null and _auto_frei(kf, s.g, vergeben): f = kf
					if f != null:
						setzen.call(s, f)
						break
	# 2. große Stapel ohne Schuss: Zeilen nach P2, Zeile r belegt r-1..r, sonst r..r+1; Spalte 1, sonst 0
	for s in spiel_sortieren(gruppen.gross, _auto_vor_f1):
		if out[s.i] != null: continue
		for r in zeilen_nach_profil(p2):
			var f = null
			for c in [AUTO_ZONE - 1, AUTO_ZONE - 2]:
				if c < 0 or c + s.g > AUTO_ZONE: continue
				for y in [int(r) - 1, int(r)]:
					var kand := _auto_feld(seite, c, y, s.g)
					if f == null and _auto_frei(kand, s.g, vergeben): f = kand
			if f != null:
				setzen.call(s, f)
				break
	# 3. Schützen: Fenster mit der kleinsten Summe am Rand (große Schützen belegen zwei Zeilen wie oben)
	_schuetzen_setzen(schuetzen.filter(func(x): return out[x.i] == null), fenster, seite, vergeben, setzen)
	# 4. Nahkämpfer: Zeilen nach P1, eine Spalte vor dem Rand
	for s in spiel_sortieren(gruppen.nah, _auto_vor_f1):
		if out[s.i] != null: continue
		for r in zeilen_nach_profil(p1):
			var kand := _auto_feld(seite, AUTO_ZONE - 1, int(r), 1)
			if _auto_frei(kand, 1, vergeben):
				setzen.call(s, kand)
				break
	# 5. was nicht passte: ein freies Feld der Zone
	for art in ["gross", "schuetze", "nah"]:
		for s in gruppen[art]:
			if out[s.i] != null: continue
			var f = freies_feld(seite, s.g, zeilen >> 1, vergeben)
			if f != null: setzen.call(s, f)
	return out


## Schützen in die Zeilen des Fensters am Rand, wer schon steht, bleibt.
func _schuetzen_setzen(schuetzen: Array, reihen: Array, seite: int, vergeben: Dictionary, setzen: Callable) -> void:
	for s in schuetzen:
		for r in reihen:
			var f = null
			for y in ([int(r)] if s.g == 1 else [int(r) - 1, int(r)]):
				var kand := _auto_feld(seite, 0, y, s.g)
				if f == null and _auto_frei(kand, s.g, vergeben): f = kand
			if f != null:
				setzen.call(s, f)
				break


## Reihenfolge des Werts (K-790): meiste Lebenspunkte zuerst, dann mehr Leben je Kreatur, dann Heeresplatz.
func _staerker_ohne_held(a: Dictionary, b: Dictionary) -> bool:
	if a.leben != b.leben: return a.leben > b.leben
	if a.je != b.je: return a.je > b.je
	return a.i < b.i


## Große und Nahkämpfer [Exe: FUN_00c59600]: Nichtflieger zuerst, dann schneller, wenn einer 8 oder mehr hat, sonst
## der Wert.
func _auto_vor_f1(a: Dictionary, b: Dictionary) -> bool:
	if a.flieger != b.flieger: return a.flieger < b.flieger
	if maxi(a.tempo, b.tempo) >= AUTO_TEMPO_GRENZE and a.tempo != b.tempo: return a.tempo > b.tempo
	return _staerker_ohne_held(a, b)


## Schützen: nach dem Wert.
func _auto_vor_f0(a: Dictionary, b: Dictionary) -> bool:
	return _staerker_ohne_held(a, b)


## Freies Ankerfeld für einen Stapel der Größe `g` möglichst in Zeile `y`, in der
## Randspalte der Seite — oder eine Spalte weiter innen. `vergeben` sind Felder,
## die in dieser Aufstellung schon vergeben, aber noch nicht belegt sind.
## `null`, wenn nichts frei ist.
func freies_feld(seite: int, g: int, y: int, vergeben: Dictionary = {}):
	for schritt in range(2):
		var x: int = schritt if seite == 0 else spalten - g - schritt
		for dy in range(zeilen):
			for yy in ([y + dy, y - dy] if dy > 0 else [y]):
				if yy < 0 or yy > zeilen - g: continue
				var f := Vector2i(x, yy)
				if versperrt(f, g, null): continue
				var frei := true
				for dx in range(g):
					for ddy in range(g):
						if vergeben.has(f + Vector2i(dx, ddy)): frei = false
				if frei: return f
	return null


## Armee aufstellen — Felder aus `aufstellungs_felder`, je Stapel ein `Stapel`
## samt Kämpfer in der Initiativleiste (wenn `atb` gesetzt ist).
##
## Eine zweite Armee derselben Seite (K-080: Garnison neben dem Besucherhelden)
## wird mit eigener `herkunft` und eigenem `anfuehrer` (oder `ohne_anfuehrer`)
## nachgestellt; die Kennungen laufen je Seite weiter, die Felder weichen der
## ersten Armee aus.
## `mit_held` (K-790): -1 = aus `helden[seite]`, 0/1 ausdrücklich -- siehe `aufstellungs_felder`.
func aufstellen(armee: Array, seite: int, creatures: Dictionary,
		moral: int = 0, herkunft: String = "", anfuehrer = null,
		anfuehrer_eff: Dictionary = {}, ohne_anfuehrer: bool = false, mit_held: int = -1) -> Array:
	if kreaturen.is_empty(): kreaturen = creatures   # R-010: Beschwörungen brauchen das Verzeichnis
	var liste: Array = armee.slice(0, 7)
	var felder := aufstellungs_felder(liste, seite, creatures, mit_held)
	var nummer := naechste_nummer(seite)
	var neu: Array = []
	for i in range(liste.size()):
		if felder[i] == null or not creatures.has(Rules_Armeestapel.von(liste[i]).key): continue
		neu.append(stapel_neu(liste[i], seite, felder[i], "%s%d" % ["A" if seite == 0 else "V", nummer], creatures,
			moral, herkunft, anfuehrer, anfuehrer_eff, ohne_anfuehrer))
		nummer += 1
	return neu   # K-890: die neuen Stapel, für `armee_moral`


## K-920: Einen Stapel bauen und aufnehmen -- für `aufstellen` und für die Szene (`combat.gd _spawn_stack`: Wachposten,
## Skriptstapel), damit Werte, Kampfwoche, Mini-Artefakt und Zuschläge des Helden nur hier entstehen (Stolperstein 113).
## `eintrag` ist ein Armee-Eintrag {key, count, miniartefakt?}. null, wenn die Kreatur unbekannt ist.
func stapel_neu(eintrag: Dictionary, seite: int, feld: Vector2i, id: String, creatures: Dictionary = {},
		moral: int = 0, herkunft: String = "", anfuehrer = null, anfuehrer_eff: Dictionary = {},
		ohne_anfuehrer: bool = false):
	if creatures.is_empty(): creatures = kreaturen
	var d: Dictionary = creatures.get(Rules_Armeestapel.von(eintrag).key, {})
	if d.is_empty(): return null
	var s := Stapel.new()
	s.id = id
	s.herkunft = herkunft
	s.anfuehrer = anfuehrer
	s.anfuehrer_eff = anfuehrer_eff
	s.ohne_anfuehrer = ohne_anfuehrer
	s.key = Rules_Armeestapel.von(eintrag).key
	var fraktion := str(d.get("_faction", "Neutrals"))
	# K-920: Kampfwoche (Runde 18, Originalbeschreibungen) -- Woche der Stärke +20 % Trefferpunkte, Wochen der
	# Schwachheit/Gebrechen −20 % Verteidigung, nach der Fraktion der Kreatur. Bis K-920 rechnete das nur die Szene
	# (`_spawn_stack`); die Initiative der Woche steht in `initiative_von`.
	var w_def := Rules_Weeks.verteidigung_mult(woche, fraktion) if woche != "" else 1.0
	if w_def != 1.0:
		d = d.duplicate()
		d["DefenceSkill"] = int(round(float(d.get("DefenceSkill", 0)) * w_def))
	s.daten = d
	s.name_de = str(d.get("_name", s.key))
	s.fraktion = fraktion
	s.seite = seite
	s.anzahl = Rules_Armeestapel.von(eintrag).anzahl_oder(1)
	s.start_anzahl = s.anzahl
	s.tp_je = maxi(1, int(round(float(d.get("Health", 1)) * (Rules_Weeks.hp_mult(woche, fraktion) if woche != "" else 1.0))))
	s.tp_spitze = s.tp_je
	zuschlaege_setzen(s)   # R-130/R-100: TP und Schnelligkeit aus Spezialisierung und Befähigungen
	s.groesse = maxi(1, int(d.get("CombatSize", 1)))
	s.feld = feld
	s.start_feld = feld
	s.schuss = int(d.get("Shots", 0))
	# K-610: eine eigene Liste -- Elfenzorn und Blutrausch hängen an und nehmen weg, das darf die Kreaturdaten
	# (GameData.creatures) nicht erreichen.
	s.faehigkeiten = (d.get("Abilities") as Array).duplicate() if d.get("Abilities") is Array else []
	s.basis_moral = moral
	# K-240: das angelegte Mini-Artefakt des Armee-Eintrags aufloesen. `held_von(s)` gilt
	# hier schon, weil `anfuehrer`/`ohne_anfuehrer` oben gesetzt sind. Die Lebenspunkte
	# steigen sofort, wie bei den Rage-Boni.
	s.miniartefakt = eintrag.get("miniartefakt", null)                  # K-998
	s.mini_bonus = Rules_Spezialgebaeude.mini_bonus(eintrag.get("miniartefakt", null), held_von(s))
	var mini_tp: int = int(s.mini_bonus.get("tp", 0))
	if mini_tp > 0:
		s.tp_je += mini_tp
		s.tp_spitze = s.tp_je
	if atb != null:
		s.comb = atb.add_combatant(s.id, float(d.get("Initiative", 10)), seite, moral,
			false, Rules_Hero.MORALE_IMMUNE_ABILITIES.any(func(a): return s.faehigkeiten.has(a)))
	aufnehmen(s)
	return s


## K-890: Die Grundmoral einer Armee, wie sie bis K-890 nur die Szene setzte (`combat.gd._place_army_with_morale`):
## Zusammensetzung und Anführer (Rules_Hero.stack_morale: Heldenmoral mit Führungskraft und Artefakten, Fraktion des
## Helden; ohne Helden nur die Zusammensetzung), Eigenart der Stadt und Taverne (`seiten_bonus`; die Szene las nur die
## Stadt, die Taverne der Belagerung, K-130, wirkte nirgends), Moral-Artefakte des Gegners (`enemy_morale`, nicht bei
## Moralimmunen), Kampfwoche; die Woche der Waage setzt 0. Bis K-890 stellten Schnellkampf und Lernumgebung jeden Stapel
## mit Grundmoral 0 auf -- ein kopfloses Nachspiel würfelte deshalb andere Moral als die Szene.
func armee_moral(neu: Array, seite: int) -> void:
	var truppe: Array = neu.filter(func(o): return not o.ist_maschine)
	var fraktionen: Array = truppe.map(func(o): return o.fraktion)
	for o in truppe:
		var h = held_von(o)
		var mh = null if h == null else {"class": Rules_Held.von(h).klasse_oder("Knight"), "morale": int(eff_von(o).get("morale", 0)),
			"name": Rules_Held.von(h).name}
		var m := Rules_Hero.stack_morale(mh, fraktionen, o.fraktion, o.faehigkeiten)
		m += int(Dictionary(seiten_bonus.get(seite, {})).get("morale", 0))
		if not Rules_Hero.MORALE_IMMUNE_ABILITIES.any(func(a): return o.faehigkeiten.has(a)):
			m += int(Dictionary(held_eff.get(1 - seite, {})).get("enemy_morale", 0))
		if woche != "":
			m += Rules_Weeks.moral_delta(woche, o.fraktion)
			if Rules_Weeks.moral_aus(woche): m = 0
		o.basis_moral = m
		if o.comb != null: o.comb.morale = m


## R-490: SummonCreature/AddCreature des Kampfskripts -- ein Stapel wie bei der Aufstellung, auf `feld`, wenn es frei
## ist, sonst auf dem nächsten freien Feld der Seite. Liefert den Stapel oder null (kein Platz, unbekannte Kreatur).
func skript_stapel(key: String, anzahl: int, seite: int, feld: Vector2i):
	var vorher := stapel.size()
	aufstellen([{"key": key, "count": anzahl}], seite, kreaturen)
	if stapel.size() == vorher: return null
	var s: Stapel = stapel[-1]
	if feld != s.feld and not versperrt(feld, s.groesse, s) and im_feld(feld):
		freigeben(s)
		s.feld = feld
		s.start_feld = feld
		belegen(s)
	return s


## R-490: removeUnit/RemoveCombatUnit -- der Stapel verlässt den Kampf ohne Tod (keine Wut, kein UnitDeath).
func skript_entfernen(s: Stapel) -> void:
	if s == null or not s.lebt: return
	s.lebt = false
	s.anzahl = 0
	if s.comb != null: s.comb.alive = false
	freigeben(s)


## Nächste freie laufende Nummer für Truppenstapel dieser Seite (A0, A1 … / V0, V1 …).
func naechste_nummer(seite: int) -> int:
	var n := 0
	for o in stapel:
		if o.seite == seite and not o.ist_maschine: n += 1
	for o in _ausgeschieden:            # K-230: ausgewechselte Stapel behalten ihre Kennung
		if o.seite == seite and not o.ist_maschine: n += 1
	return n


# ============================================================ Taktikphase (K-050)
## Spalten, in denen eine Seite vor dem ersten Zug umstellen darf (10_kampf §1.2).
## Ohne Fertigkeit **zwei** Spalten -- zweimal gemessen **[Fan-Messung: docs/ui/abgleich/README.md
## Nr. 26 (Ritter Stufe 1 mit Ausbildung + Kriegsgerät, ohne Taktik) und notizen/orginal_Sceenshots/
## 50_kampf/20_taktikmodus_raster.jpg]**; die eine Spalte von K-050 war eine Annahme aus dem
## Handbuchtext (K-100). Mit *Taktik* eine mehr, hat der Gegner Taktik eine weniger -- die
## **Differenz** entscheidet **[Annahme: belegt ist nur der Fall ohne Fertigkeit; das Handbuch
## (S. 22-23) beziffert die Erweiterung durch Taktik nicht]**. Null gibt es damit nur noch
## theoretisch (Gegner mit Taktik gegen eine Seite ohne: eine Spalte, die Reihenfolge).
## R-130: `eigene_gesperrt`/`gegner_gesperrt` -- der Auserwählte des Chaos (Nebiros) nimmt dem Gegner
## die Taktik [Fan-Messung]: die Befähigung der gesperrten Seite zählt nicht (`taktik_sperrt`).
static func taktik_spalten(eigene_taktik: bool, gegner_taktik: bool, eigene_gesperrt: bool = false, gegner_gesperrt: bool = false) -> int:
	var e := eigene_taktik and not eigene_gesperrt
	var g := gegner_taktik and not gegner_gesperrt
	return clampi(2 + (1 if e else 0) - (1 if g else 0), 0, 3)


## Hat dieser Held die Befähigung Taktik? (R-100: die Kennung gehört in den Kern, der Darsteller fragt hier.)
static func taktik_hat(held) -> bool:
	return Rules_Skills.has_perk(held, "HERO_SKILL_TACTICS")


## Sperrt dieser Held der Gegenseite die Taktik? (Auserwählter des Chaos)
static func taktik_sperrt(held) -> bool:
	return held != null and Rules_Held.von(held).specialization == "ChosenofChaos"


## Die Ankerspalten, die ein Stapel der Größe `g` auf dieser Seite in der Taktikphase
## einnehmen darf: Angreifer von links, Verteidiger von rechts.
func taktik_ankerspalten(seite: int, spalten_frei: int, g: int) -> Array:
	var out: Array = []
	for i in range(spalten_frei):
		if seite == 0: out.append(i)
		else: out.append(spalten - g - i)
	return out


## Darf `s` in der Taktikphase auf `ziel`? Innerhalb der erlaubten Spalten, im Feld und frei.
func taktik_erlaubt(s: Stapel, ziel: Vector2i, spalten_frei: int) -> bool:
	if s.ist_maschine: return false
	if not taktik_ankerspalten(s.seite, spalten_frei, s.groesse).has(ziel.x): return false
	if ziel.y < 0 or ziel.y + s.groesse > zeilen: return false
	return not versperrt(ziel, s.groesse, s)


## Alle Felder, die `s` in der Taktikphase einnehmen darf.
func taktik_felder(s: Stapel, spalten_frei: int) -> Array:
	var out: Array = []
	for x in taktik_ankerspalten(s.seite, spalten_frei, s.groesse):
		for y in range(zeilen):
			var f := Vector2i(x, y)
			if taktik_erlaubt(s, f, spalten_frei): out.append(f)
	return out


## K-942: Höchstzahl der Kampfstapel einer Armee nach dem Teilen -- „Eure Armee kann aus bis zu sieben Abteilungen
## bestehen“, jede Abteilung mindestens eine Kreatur [Daten: texts/UI/SplitStack/TTSplitStackHeader.txt].
const TAKTIK_STAPEL_MAX := 7


## K-942: Die Stapel derselben Armee wie `s` (Seite und Herkunft -- Garnison und Besucherheld zählen getrennt, K-080).
func armee_stapel(s: Stapel) -> Array:
	return stapel.filter(func(o): return o.seite == s.seite and o.lebt and not o.ist_maschine and not o.ist_phantom \
		and not o.gerufen and o.herkunft == s.herkunft)


## K-942: Darf `s` in der Taktikphase `n` Kreaturen auf `ziel` abteilen? Das Original teilt in der Taktikphase
## [Daten: texts/UI/CombatScreen-Heavy/SplitStackHeader.txt „Abteilung teilen“, Fenster UI/SplitStack, Exe-Klasse
## NUI::CCombatSplitStackController; docs/ui/recherche/20_kampfbildschirm_recherche.md:317]. Bedingungen: lebender
## eigener Stapel ohne Maschine, 0 < n < Anzahl, die Armee hat noch einen freien Platz, `ziel` ist ein erlaubtes Feld der
## Taktikphase und überdeckt den Stapel selbst nicht [Annahme: Ziel wie beim Umstellen; die Tastenlogik von
## CSplitStackCmd ist nicht ausgewertet, 40_regelfunde.md].
func taktik_teilen_erlaubt(s: Stapel, ziel: Vector2i, n: int, spalten_frei: int) -> bool:
	if s == null or not s.lebt or s.ist_maschine or s.ist_phantom: return false
	if n < 1 or n >= s.anzahl: return false
	if armee_stapel(s).size() >= TAKTIK_STAPEL_MAX: return false
	if not taktik_erlaubt(s, ziel, spalten_frei): return false
	return not versperrt(ziel, s.groesse, null)


## K-942: `n` Kreaturen von `s` als neuen Stapel auf `ziel` stellen. Gleiche Kreatur, Moral, Herkunft und Anführer; das
## Mini-Artefakt bleibt beim alten Stapel (das Original fragt nach: SplitStackQuestion.txt „Abteilung mit
## Mikro-Artefakten teilen“). Die Leiste läuft in der Taktikphase schon (`atb.start`): der neue Stapel übernimmt den
## Startwert des alten [Annahme], so verbraucht das Teilen keinen Wurf und das Nachspiel bleibt gleich. Liefert den
## neuen Stapel oder null.
func taktik_teilen(s: Stapel, ziel: Vector2i, n: int, spalten_frei: int, id: String = ""):
	if not taktik_teilen_erlaubt(s, ziel, n, spalten_frei): return null
	if id == "": id = "%s%d" % ["A" if s.seite == 0 else "V", naechste_nummer(s.seite)]
	s.anzahl -= n
	s.start_anzahl -= n
	armee_power[s.seite] = int(armee_power.get(s.seite, 0)) - s.wert("Power") * n
	var neu = stapel_neu({"key": s.key, "count": n}, s.seite, ziel, id, kreaturen, s.basis_moral, s.herkunft,
		s.anfuehrer, s.anfuehrer_eff, s.ohne_anfuehrer)
	if neu == null:                                          # unbekannte Kreatur: zurücknehmen
		s.anzahl += n
		s.start_anzahl += n
		armee_power[s.seite] = int(armee_power.get(s.seite, 0)) + s.wert("Power") * n
		return null
	neu.bewegt = false
	if neu.comb != null and s.comb != null: neu.comb.atb = s.comb.atb
	return neu


# ============================================================ Kriegsmaschinen (K-040)
## Die Kriegsmaschinen eines Helden aufstellen. Sie stehen am eigenen Rand hinter
## der Armee: Balliste oben, Munitionswagen in der Mitte, Zelt unten — Angreifer
## in Spalte 0, Verteidiger in der letzten **[Annahme: das Original stellt sie an
## denselben Rand; die genauen Zeilen sind nirgends belegt]**. **Vor** der Armee
## rufen — die weicht ihnen aus (`aufstellungs_felder`). Wofür kein Platz ist,
## bleibt draußen. `eff` ist `Rules_Modifiers.hero_effective(hero)` (für M der
## Balliste). Liefert die aufgestellten Stapel.
## K-964: Plätze der Kriegsmaschinen wie im Original [Exe: FUN_00d53d10 0x00d53d10, Aufrufer FUN_00d53810 (Held
## aufstellen); Tabelle 0x00fdced0 nach Größenklasse 0x00fdceac und Typ 0x00fdcebc; unbestätigt; R157]: außerhalb des
## begehbaren Rasters -- das innere Raster der Exe ist zwei Spalten und eine Reihe größer, Spalte 1 und W−2 sind
## gesperrt --, beim Angreifer in den Port-Spalten −2…−1 (Wagen −1), beim Verteidiger spalten…spalten+1 (Wagen
## spalten); die Reihe hängt nur von der Größenklasse ab, für beide Seiten gleich. Gegenprobe [Fan-Messung:
## 50_kampf/08_kampf_kamera_herausgezoomt.jpg: Zelt, Balliste, Held hinter der Kante, Abstände 2 und ~3,7 Felder].
## Erste belegte Reihe je Klasse: 4 = 12×10 (frei, Duell), 3 = 14×14 (Belagerung), 2 = 12×14 (wie 3), 1 = 7×7.
const MASCHINEN_REIHE := {
	4: {"ballista": 4, "first_aid_tent": 2, "ammo_cart": 1},
	3: {"ballista": 3, "first_aid_tent": 9, "ammo_cart": 1},
	2: {"ballista": 3, "first_aid_tent": 9, "ammo_cart": 1},
	1: {"ballista": 1, "first_aid_tent": 3, "ammo_cart": 0},
}

func groessenklasse() -> int:
	if belagerung != null or (spalten == SPALTEN_BELAGERUNG and zeilen == ZEILEN_BELAGERUNG): return 3
	if spalten == 7 and zeilen == 7: return 1
	if zeilen > ZEILEN_FREI: return 2
	return 4

## Ankerfeld (kleinste Ecke) der Maschine `id` der Größe `g` auf ihrer Seite, null wenn es belegt ist oder die Klasse
## die Maschine nicht kennt.
func maschinen_feld(id: String, seite: int, g: int):
	var reihen: Dictionary = MASCHINEN_REIHE.get(groessenklasse(), MASCHINEN_REIHE[4])
	if not reihen.has(id): return null
	var x := (-g) if seite == 0 else spalten
	var anker := Vector2i(x, int(reihen[id]))
	for dx in range(g):
		for dy in range(g):
			if besetzt.has(anker + Vector2i(dx, dy)): return null
	return anker

func maschinen_aufstellen(hero, seite: int, eff: Dictionary = {}) -> Array:
	var out := []
	if hero == null: return out
	var st := Rules_Kriegsmaschinen.stufe(hero)
	var n := 0
	for o in stapel + _ausgeschieden:   # K-230: der zweite Held eines Duells 3x3 bringt eigene Maschinen mit
		if o.seite == seite and o.ist_maschine: n += 1
	for id in Rules_Held.von(hero).kriegsmaschinen_lesen():
		if not Rules_Kriegsmaschinen.WERTE.has(id): continue
		var d := Rules_Kriegsmaschinen.daten(str(id), hero, eff)
		var g: int = int(d.CombatSize)
		# K-964: fester Platz hinter der Armee, außerhalb des begehbaren Rasters (maschinen_feld); ist er belegt (zweiter Held
		# eines Duells 3x3), wie bisher das erste freie Rasterfeld der Seite.
		var feld = maschinen_feld(str(id), seite, g)
		if feld == null:
			var y := 0
			match str(id):
				Rules_Kriegsmaschinen.WAGEN: y = zeilen / 2
				Rules_Kriegsmaschinen.ZELT: y = zeilen - g
			feld = freies_feld(seite, g, y)
		if feld == null: continue
		var s := Stapel.new()
		s.id = "%sM%d" % ["A" if seite == 0 else "V", n]
		n += 1
		s.key = "Kriegsmaschine/" + str(id)
		s.daten = d
		s.name_de = str(d._name)
		s.fraktion = "Neutrals"
		s.seite = seite
		s.anzahl = 1
		s.start_anzahl = 1
		s.tp_je = int(d.Health)
		s.tp_spitze = s.tp_je
		s.groesse = g
		s.feld = feld
		s.start_feld = feld
		s.schuss = int(d.Shots)
		s.faehigkeiten = Array(d.Abilities).duplicate()   # K-610: Array() kopiert nicht
		s.ist_maschine = true
		s.maschine = str(id)
		s.stufe = st
		s.steuerbar = Rules_Kriegsmaschinen.steuerbar(str(id), hero)
		if s.maschine == Rules_Kriegsmaschinen.ZELT:
			s.einsaetze = int(Rules_Kriegsmaschinen.WERTE[id].einsaetze)
		if s.maschine == Rules_Kriegsmaschinen.BALLISTE:
			s.schuesse = Rules_Kriegsmaschinen.schuesse(hero)
		if atb != null:
			s.comb = atb.add_combatant(s.id, float(d.Initiative), seite, 0, false, true, true)
		aufnehmen(s)
		out.append(s)
	return out


## Der stehende Munitionswagen einer Seite, sonst `null`.
func wagen(seite: int):
	for o in stapel:
		if o.lebt and o.anzahl > 0 and o.seite == seite and o.maschine == Rules_Kriegsmaschinen.WAGEN:
			return o
	return null


## Angriffsbonus des Wagens für die Schützen seiner Seite (0 ohne Wagen).
func wagen_bonus(seite: int) -> int:
	var w = wagen(seite)
	return Rules_Kriegsmaschinen.schuetzen_bonus(w.stufe) if w != null else 0


## Kann der Stapel jetzt schießen? Mit eigener Munition — oder, solange der
## Munitionswagen seiner Seite steht, ohne (§9). Ob ein Feind angrenzt, prüft
## der Aufrufer; Verwirrung sperrt den Schuss ganz.
func kann_schiessen(s: Stapel) -> bool:
	# K-994: der Goblinwerfer schießt, solange ein eigener Goblinstapel angrenzt -- der Munitionswagen hilft ihm nicht
	if Rules_Faehigkeiten.AKTIV and s.hat("ABILITY_GOBLIN_THROWER"):
		return Rules_Effects.mod(s.effekte, "forget_pct") < 1.0 and goblin_munition(s) > 0
	if not s.ist_schuetze() or Rules_Effects.mod(s.effekte, "forget_pct") >= 1.0: return false
	return s.schuss > 0 or wagen(s.seite) != null


## K-994: Goblins werfen -- die Munition des Werfers ist die Zahl der Goblins in den angrenzenden, lebenden eigenen
## Stapeln mit Grundkreatur Goblin (Goblins, Fallensteller, Schänder) [Exe: Konst::f_00b6ad80 (Summe bestätigt: Emulation, r121_gluecksrad, 209 Fälle, R-993), Kampf::f_00b89390;
## Daten: BaseCreature]. `goblin_stapel` nennt sie in Feldordnung; geworfen wird aus dem ersten (f_00b8aac0).
func goblin_stapel(s: Stapel) -> Array:
	var aus: Array = []
	for o in stapel:
		if o == s or o.seite != s.seite or not o.lebt or o.anzahl <= 0 or o.ist_maschine: continue
		if not _ist_goblin(o) or not angrenzend(s, o): continue
		aus.append(o)
	return aus


func goblin_munition(s: Stapel) -> int:
	var n := 0
	for o in goblin_stapel(s): n += o.anzahl
	return n


func _ist_goblin(o: Stapel) -> bool:
	return str(o.daten.get("BaseCreature", "")) == "CREATURE_GOBLIN" or _ist_kreatur(o, "GOBLIN")


## Ziel der Balliste ohne Spielerwahl: der nächste feindliche **Truppen**stapel;
## erst wenn keiner mehr steht, die nächste feindliche Maschine **[Annahme —
## "ein vom Spiel gewähltes Ziel", 10_kampf §9]**. `null` ohne Gegner.
func balliste_ziel(s: Stapel):
	var bester = null
	var beste := 1 << 30
	for truppe in [true, false]:
		for o in gegner(s):
			if o.ist_maschine == truppe: continue
			var d := abstand(s, o)
			if d < beste:
				beste = d
				bester = o
		if bester != null: return bester
	return null


## Ziel des Zeltes ohne Spielerwahl: der eigene Truppenstapel mit dem größten
## Verlust an der obersten Kreatur; ist niemand verwundet, einer mit einem Fluch,
## den das Zelt entfernen kann. `null`, wenn nichts zu tun ist oder die Einsätze
## verbraucht sind.
## Wen das Erste-Hilfe-Zelt behandeln darf (R46, K-330): es lehnt **Mechanische** und
## **Elementare** ab -- und **heilt Untote**, auf die es gar nicht prueft. Der Port heilte bisher
## auch Golems und Gargoylen (3 mechanische und 10 elementare Kreaturen in den Daten).
## Das Seuchenzelt hat eine andere Zielregel und lehnt zusaetzlich Untote ab (R46) -- hier steht nur die
## Heilseite, die Pestseite prueft `zelt_ziel` (K-907: mit dem Perk heilt das Zelt Eigene weiter).
## [Exe: Kampf::f_00b817f0, Zweig SPELL_EFFECT_FIRST_AID_TENT_HEAL (189); bestaetigt: Original 07.10.2026, R-280; bestaetigt: Emulation (r45_zielpruefung, 576 Zeltfaelle, R-993)]
func _zelt_heilbar(o: Stapel) -> bool:
	if not Rules_Faehigkeiten.AKTIV: return true
	return not o.hat("ABILITY_MECHANICAL") and not o.hat("ABILITY_ELEMENTAL")


## R42 (a): Lenkt der Mensch diese Maschine selbst (die Szene wartet dann auf den Klick)? Das Zelt nur, wenn es etwas
## zu tun hat -- Port-Gegenstueck zu Kampf::f_00b7c800(189) ist `zelt_ziel` (es schliesst die Fluchentfernung und das
## Seuchenzelt mit ein). K-907: das Zelt hat genau einen Zauber, SPELL_EFFECT_FIRST_AID_TENT_HEAL (189) -- die Pest
## (0x160) ist kein zweiter Listeneintrag, sondern derselbe Befehl gegen ein feindliches Ziel (zelt_einsatz); Zauberzahl 1
## [Daten: RefTables/WarMachines.xdb WAR_MACHINE_FIRST_AID_TENT spellIDs, Grundspiel und a1 gleich; Exe:
## NWorld::CCastCombatSpellCmd::vslot7 0x00b72790 wandelt 0xbd gegen Feinde in 0x160; Liste = spellIDs: Annahme].
## [Exe: FUN_00dc9af0; bestätigt: Emulation (r42_kriegsmaschinen_ziel, R-993)]
func maschine_von_hand(s: Stapel) -> bool:
	if not s.steuerbar: return false
	return Rules_Kriegsmaschinen.von_hand(true, s.maschine, 1, s.maschine == Rules_Kriegsmaschinen.ZELT and zelt_ziel(s) != null)


func zelt_ziel(s: Stapel):
	if s.einsaetze <= 0: return null
	# K-140: Traegt der Held *Seuchenzelt*, schadet das Zelt Feinden, statt Eigene zu heilen
	# [Daten: skills.json]. Es lehnt dabei **alle drei** Arten ab -- Mechanische, Elementare
	# **und Untote** (R46, 10_kampf.md Zeile 433), anders als die Heilseite, die Untote heilt.
	# K-907: der Zielfilter fragt den Perk im Verbuendetenzweig nicht -- mit Seuchenzelt bleiben verwundete Eigene
	# gueltige Ziele und werden geheilt [Exe: Kampf::f_00b817f0 Zweig 189; bestätigt: Emulation (r45_zielpruefung,
	# R-993)]. Dass die Zielwahl ohne Spieler erst Feinde nimmt, ist Port-Lesart [Annahme].
	if Rules_Kriegsmaschinen.seuchenzelt(held_von(s)):
		var bestes = null
		var meiste_tp := 0
		for o in stapel:
			if not o.lebt or o.anzahl <= 0 or o.seite == s.seite or o.ist_maschine: continue
			if not _zelt_heilbar(o) or o.hat("ABILITY_UNDEAD"): continue
			if o.gesamt_tp() > meiste_tp:
				meiste_tp = o.gesamt_tp()
				bestes = o
		if bestes != null: return bestes
	var bester = null
	var meiste := 0
	for o in stapel:
		if not o.lebt or o.anzahl <= 0 or o.seite != s.seite or o.ist_maschine: continue
		if not _zelt_heilbar(o): continue
		var fehlt: int = o.tp_je - o.tp_spitze
		if fehlt > meiste:
			meiste = fehlt
			bester = o
	if bester != null: return bester
	var kreis := Rules_Kriegsmaschinen.reinigung(s.stufe)
	if kreis <= 0: return null
	for o in stapel:
		if not o.lebt or o.anzahl <= 0 or o.seite != s.seite or o.ist_maschine: continue
		if not _zelt_heilbar(o): continue
		for e in o.effekte:
			if not bool(e.positive) and str(e.id) != "Berserk" and int(e.get("level", 1)) <= kreis:
				return o
	return null


## Ein Zelteinsatz: heilt die oberste Kreatur um den Stufenwert (ohne Erwecken)
## und entfernt Flüche bis zum Reinigungskreis. Liefert {geheilt, entfernt}.
func zelt_einsatz(s: Stapel, z: Stapel) -> Dictionary:
	# K-140: das Seuchenzelt schadet, statt zu heilen. Die Hoehe ist dieselbe wie die Heilung --
	# hergeleitet aus der Spezialisierung *Balsamierer* ("Zelt +5 TP je Stufe; Seuchenzelt-Schaden
	# ebenso"), die nur dann auf beides gleich wirken kann **[Annahme, siehe Rules_Kriegsmaschinen]**.
	# K-907: ob Pest oder Heilung, entscheidet das Ziel -- 0xbd und 0x160 teilen einen Zweig, ein verbuendetes Ziel
	# (Kampf::f_00bd1c30) wird geheilt, sonst wirkt die Pest; der Befehl 0xbd wird gegen Feinde zu 0x160
	# [Exe: Regeln::Kampf_Aktionen 0x00b77250 Fall 0xbd/0x160; NWorld::CCastCombatSpellCmd::vslot7 0x00b72790; unbestätigt].
	if Rules_Kriegsmaschinen.seuchenzelt(held_von(s)) and z.seite != s.seite:
		var dmg := Rules_Kriegsmaschinen.zelt_schaden(s.stufe, held_von(s))
		var tot := schaden_anwenden(z, dmg)
		tote_buchen(z, tot, s.seite)                                     # T-960
		s.einsaetze -= 1
		return {"geheilt": 0, "entfernt": [], "schaden": dmg, "getoetet": tot, "seuche": true}
	var vorher := z.gesamt_tp()
	# K-140: Mit *Erste Hilfe* erweckt das Zelt zusaetzlich -- der Deckel ist dann der
	# Anfangsbestand des Kampfes statt der lebenden Anzahl. Dass Heilen, Fluchentfernung und
	# Auferstehung im Original **getrennt geschaltete** Wirkungen sind, belegen die vier
	# Anzeigetexte COMBAT_FAT_HEAL / _REMOVE_CURSE / _RESURRECT / _RESURRECT_REMOVE_CURSE
	# (10_kampf.md Zeile 433) [Daten: Texte; Exe: Kampf::f_00b817f0, unbestaetigt].
	var deckel: int = z.start_anzahl if Rules_Kriegsmaschinen.zelt_erweckt(held_von(s)) else z.anzahl
	var r := Rules_Magic.heal(z.anzahl, z.tp_spitze, z.tp_je, deckel,
		Rules_Kriegsmaschinen.heilung(s.stufe, held_von(s)))
	z.anzahl = int(r.count)
	z.tp_spitze = int(r.top_hp)
	var entfernt: Array = []
	var kreis := Rules_Kriegsmaschinen.reinigung(s.stufe)
	if kreis > 0: entfernt = Rules_Effects.dispel(z.effekte, "negative", kreis)
	s.einsaetze -= 1
	return {"geheilt": z.gesamt_tp() - vorher, "entfernt": entfernt}


## Zug einer Kriegsmaschine: Die Balliste schießt so oft, wie ihr Schüsse zustehen, das Zelt heilt, der Wagen handelt nie
## (Initiative 0). Liefert die Aktionsart fürs ATB ("normal" oder "defend", wenn nichts zu tun war).
## K-890: für Szene und Kern derselbe Zug. `wahl` ist die Wahl des Menschen ({art: "balliste"|"zelt", ziel}); ohne sie wählt
## der Kern (`balliste_ziel`, `zelt_ziel`). Die Balliste bleibt beim Ziel, bis es fällt, und schießt über `schiessen`
## (Verspotten, Echsenbiss wie jeder Schütze) -- so schoss bisher die Szene; der Kern schlug nur. Mit Eiserner Jungfrau
## ein Feuerball, den bisher nur der Kern kannte. Die Schritte stehen in `ablauf` (K-870).
func maschinen_zug(s: Stapel, rng: RandomNumberGenerator, wahl: Dictionary = {}) -> String:
	var gewaehlt = nach_id.get(str(wahl.get("ziel", "")))
	match s.maschine:
		Rules_Kriegsmaschinen.BALLISTE:
			var z = gewaehlt
			var geschossen := 0
			for i in range(s.schuesse):
				if z == null or not z.lebt or z.anzahl <= 0: z = balliste_ziel(s)
				if z == null or s.schuss <= 0: break
				if Rules_Kriegsmaschinen.feuerball_balliste(held_von(s)):
					s.schuss -= 1
					_feuerball_schuss(s, z)
				else:
					schiessen(s, z, rng)
				# K-998: Verzauberte Balliste -- der Pfeilzauber des Helden fliegt mit [Exe: Kampf::f_00bbd1d0]
				if Rules_Skills.wirkt(helden.get(s.seite), "HERO_SKILL_IMBUE_BALLISTA"):
					var pz := _pfeil_wirken(s.seite, z, rng)
					if not pz.is_empty(): _schritt({"art": "pfeilzauber", "stapel": z, "seite": s.seite, "zauber": pz})
				geschossen += 1
			return "normal" if geschossen > 0 else "defend"
		Rules_Kriegsmaschinen.ZELT:
			var z = gewaehlt if gewaehlt != null and s.einsaetze > 0 else zelt_ziel(s)
			if z == null: return "defend"
			var r := zelt_einsatz(s, z)
			var tod := {}
			if z.anzahl <= 0 and z.lebt: tod[z] = gefallen(z)       # Seuchenzelt
			_schritt({"art": "zelt", "stapel": s, "ziel": z, "ergebnis": r, "tod": tod, "nachher": _stand_von([z])})
			return "normal"
	return "defend"


## Eiserne Jungfrau (Deleb, R-130): der Ballistenschuss ist ein Feuerball mit Zauberkraft
## max(1, −1 + floor(L/5)) [Daten: Bombardier_*] und der Zerstörungsmeisterschaft des Helden
## [Annahme], auf die Felder im Umkreis 1 um das Ziel; Schutz wie beim Zauber, kein
## Widerstandswurf (es ist ein Schuss) [Annahme]. Liefert die Treffer.
func _feuerball_schuss(s: Stapel, z: Stapel) -> Array:
	var h = held_von(s)
	var p := Rules_Modifiers.eiserne_jungfrau_zauberkraft(Rules_Held.von(h).level)
	var m := Rules_Magic.mastery(h, "DESTRUCTIVE")
	var treffer: Array = []
	var tod := {}
	var opfer: Array = []
	for o in lebende():
		if o.seite == s.seite: continue
		var nah := false
		for c in o.felder():
			if abstand_felder(c, z.feld) <= 1: nah = true
		if not nah: continue
		var raw := Rules_Magic.damage("Fireball", m, p)
		var dmg := Rules_Magic.reduce_damage("Fireball", raw,
			Rules_Magic.combine_protection(Rules_Magic.protection(o.faehigkeiten, "FIRE"), heldenmagieschutz(o)))   # K-947
		var tot := schaden_anwenden(o, dmg)
		tote_buchen(o, tot, s.seite)                                     # T-960
		treffer.append({"stapel": o, "schaden": dmg, "getoetet": tot})
		opfer.append(o)
		if o.anzahl <= 0 and o.lebt: tod[o] = gefallen(o)
	_schritt({"art": "feuerball", "stapel": s, "ziel": z, "treffer": treffer, "tod": tod, "nachher": _stand_von(opfer)})   # K-890
	return treffer


## Die Lage eines Stapels, wie ein Entscheider sie braucht: erreichbare Felder,
## Angriffsstellungen je Gegner, beschießbare Ziele — alles vom Kern gerechnet.
func lage(s: Stapel) -> Dictionary:
	var feinde := gegner(s)
	var erreichbare := erreichbar(s)
	var schuss_ziele := {}
	if kann_schiessen(s) and not gegner_angrenzend(s):
		for g in feinde:
			schuss_ziele[g.id] = {"mult": _voller_faktor(s, g, true)}
	var ziele := {}
	for g in feinde:
		var f = angriffsfeld(s, g, erreichbare)
		if f == null: continue
		ziele[g.id] = {"feld": f,
			"kosten": 0.0 if f == s.feld else float(erreichbare[f].kosten),
			"mult": _voller_faktor(s, g, false), "vergeltung": vergilt(s, g)}
	var felder := {}
	for k in erreichbare: felder[k] = float(erreichbare[k].kosten)
	var alle := []
	for o in lebende():
		if not o.abwesend() or o == s: alle.append(ki_stapel(o))      # K-963: der Greif in der Luft ist kein Ziel
	return {"handelnder": ki_stapel(s), "stapel": alle, "schuss": schuss_ziele,
		"ziele": ziele, "felder": felder, "modus": "",
		"unbedroht": _unbedrohte_felder(s, erreichbare),   # K-800: nur im ersten Zug der Seite ohne Helden
		"handlungen": einsetzbare(s),
		"kreaturzauber": kreaturzauber(s),   # K-640
		"gating": gating_lage(s),         # K-560: {} oder {feld, spanne}
		"bauwerke": bauwerk_lage(s),      # K-600: [{ziel, feld, kosten, turm}] -- nur der Zyklop in der Belagerung
		"dreier": dreier_lage(s.seite),   # I-350: im Duell 3x3 die wartenden Armeen
		"rueckzug": rueckzug_lage(s.seite),   # I-925: die Rückzugsfrage auch im Zug eines Stapels (57_nutzerkaempfe Kampf 7)
		# Helden-Stufe 2: für die Beobachtung Fassung 3 (Rules_KI_Beobachtung) -- Verweise, nichts wird kopiert
		"helden": helden, "held_eff": held_eff, "held_zeit": {0: _held_zeit(0), 1: _held_zeit(1)}}


## Helden-Stufe 2: Zeit bis zum nächsten Zug des Helden einer Seite, wie `zeit_bis_zug` für Stapel.
func _held_zeit(seite: int) -> float:
	var c = held_comb.get(seite)
	if c == null or float(c.initiative) <= 0.0: return ZEIT_UNBEKANNT
	return maxf(0.0, 1.0 - float(c.atb)) * Rules_ATB.BASE_INITIATIVE / float(c.initiative)


## K-800: Der erste Zug der Seite ohne Helden [Messung am Original 24.09.2026, `aufstellung_k800_*` und K-790]:
## Kann der Stapel nichts angreifen, zieht er auf das nächste Feld, das kein Gegner im nächsten Zug angreifen kann
## und von dem er den Gegner im nächsten Zug selbst erreicht (Rules_KI_Kampf.wahl). Hier die Felder, die kein Gegner
## angreifen kann: je Gegner seine Wegsuche (`erreichbar`: gerade 1, diagonal 1,41, Hindernisse, Flieger), dann die
## Nachbarn seines Fußabdrucks. {} wenn die Regel nicht gilt -- Held auf der Seite, Belagerung, Stapel schon gezogen.
func _unbedrohte_felder(s: Stapel, erreichbare: Dictionary) -> Dictionary:
	if helden.get(s.seite) != null or belagerung != null or s.ist_maschine or s.feld != s.start_feld: return {}
	var angreifbar := {}
	for e in gegner(s):
		if e.ist_maschine or not e.lebt or e.anzahl <= 0: continue
		var anker: Array = erreichbar(e).keys()
		anker.append(e.feld)
		for a in anker:
			for dx in range(-1, e.groesse + 1):
				for dy in range(-1, e.groesse + 1):
					angreifbar[Vector2i(a.x + dx, a.y + dy)] = true
	var aus := {}
	var kandidaten: Array = erreichbare.keys()
	kandidaten.append(s.feld)
	for f in kandidaten:
		var frei := true
		for dx in range(s.groesse):
			for dy in range(s.groesse):
				if angreifbar.has(Vector2i(f.x + dx, f.y + dy)): frei = false
		if frei: aus[f] = true
	return aus


## Die Herbeirufung in der Lage der KI (K-560): {} wenn `s` nicht rufen kann, sonst das Feld nach `gating_feld_ki` und
## die angekündigte Spanne.
func gating_lage(s: Stapel) -> Dictionary:
	if not gating_moeglich(s): return {}
	var f = gating_feld_ki(s)
	if f == null: return {}
	return {"feld": f, "spanne": gating_spanne(s)}


## Ein Stapel als reines Dictionary, wie `Rules_KI_Kampf` es liest.
##
## Die **einzige** Übersetzung Kern → KI. Vorher gab es sie zweimal: einmal in
## `combat.gd._ki_stapel` (seit K-890 weg), einmal in `ki_schnellkampf`. Wichtig ist, dass die
## Werte hier aus `angriffswert`/`verteidigungswert`/`schadensspanne` kommen —
## die KI schätzt damit zwangsläufig mit denselben Zahlen, mit denen der Kern
## später wirklich rechnet (KOL-001, "Folge für I-040").
func ki_stapel(s: Stapel) -> Dictionary:
	var spanne := schadensspanne(s)
	return {"id": s.id, "seite": s.seite, "anzahl": s.anzahl,
		"key": s.key,                                  # K-450: Kreaturenart für `ziel_kreatur` der Handlungen
		"gerufen": s.gerufen, "phantom": s.ist_phantom,   # K-390: Bannen der Kampf-KI
		"tp_je": s.tp_je, "tp_spitze": s.tp_spitze,
		"power": int(s.daten.get("Power", 0)),
		"tier": maxi(1, int(s.daten.get("CreatureTier", 1))),
		"angriff": angriffswert(s), "verteidigung": verteidigungswert(s, false),
		"min_schaden": spanne[0], "max_schaden": spanne[1],
		"tempo": s.eff_tempo(), "initiative": s.eff_initiative(),
		"schuetze": s.ist_schuetze(), "schuss_bereit": kann_schiessen(s),
		"maschine": s.maschine,
		"flieger": bool(s.daten.get("Flying", false)),
		"groesse": s.groesse, "feld": s.feld,
		"verteidigt": s.comb != null and s.comb.defending,
		"gewartet": s.comb != null and s.comb.waited_this_cycle,
		"zeit_bis_zug": zeit_bis_zug(s),                 # L-240: Stand auf der Zugleiste
		"abilities": s.faehigkeiten,
		"mana": s.mana,                                  # K-590/K-640
		# Seit I-060 fuer den Helden der KI: was der Stapel schon an Effekten traegt, wie viele
		# Kreaturen ihm fehlen (Heilung) und was ein Zelt je Zug heilt (Bedrohung).
		"start_anzahl": s.start_anzahl,
		"effekte": s.effekte.map(func(e): return str(e.id)),
		"effekt_liste": s.effekte,                       # Helden-Stufe 2: Dauer und Stärke für die Fassung 3 (Verweis)
		"segen": s.effekte.filter(func(e): return bool(e.positive)).size(),
		"flueche": s.effekte.filter(func(e): return not bool(e.positive)).size(),
		"heilung": Rules_Kriegsmaschinen.heilung(s.stufe, held_von(s)) if s.maschine == Rules_Kriegsmaschinen.ZELT and s.einsaetze > 0 else 0}


## L-240: Zeit bis zum nächsten Zug dieses Stapels auf der Zugleiste, in Zügen einer Initiative-10-Kreatur
## (`Rules_ATB`: atb wächst mit Initiative/10 je Zeiteinheit, bei 1 ist er dran) -- 0 für den, der gerade handelt.
## Eingefroren, ohne Initiative oder ohne Platz auf der Leiste: ZEIT_UNBEKANNT (die Beobachtung kappt ohnehin).
const ZEIT_UNBEKANNT := 99.0
func zeit_bis_zug(s: Stapel) -> float:
	var c = s.comb
	if c == null or not bool(c.alive) or bool(c.frozen) or float(c.initiative) <= 0.0: return ZEIT_UNBEKANNT
	return maxf(0.0, 1.0 - float(c.atb)) * Rules_ATB.BASE_INITIATIVE / float(c.initiative)


## Multiplikator und Prozente in einer Zahl — so erwartet es die KI.
func _voller_faktor(att: Stapel, def: Stapel, ranged: bool) -> float:
	var m := schadens_mult(att, def, ranged, abstand(att, def) if ranged else 0)
	var p := schadens_prozent(att, def, ranged)
	return float(m.mult) * maxf(0.0, 1.0 + float(p.pct) / 100.0)


## Ein Schlag mit Glück und Buchführung. Liefert die Zahl der Gefallenen.
## K-860: EIN Schlag für Szene und Kern -- Schaden, Glückswurf, Körperlosigkeit, Blutrage, Fähigkeiten nach dem Treffer
## (nach_treffer), Höllenfeuer. `tod_buchen` = false lässt den Tod für die Szene liegen: Sie bucht ihn nach der
## Sterbeanimation (`combat.gd _die`, §13.1), `ausspielen` sofort. Was geschah, steht in `letzter_schlag`.
func schlagen(att: Stapel, def: Stapel, ranged: bool, rng: RandomNumberGenerator,
		vergeltung: bool = false, koeff: float = 1.0, tod_buchen: bool = true) -> int:
	var r := schaden(att, def, ranged, abstand(att, def) if ranged else 0, rng, vergeltung, koeff)
	# R2 (K-340): der vollstaendige Glueckswurf -- mit absolutem Glueck, absolutem Schutz,
	# Elfenglueck und dem zweiten Wurf des Gluecksstreichs.
	var gl := Rules_Damage.roll_luck_ex(schlag_glueck(att) + int(Rules_Effects.mod(att.effekte, "luck")),
		rng, glueck_opts(att, def))
	var dmg: int = Rules_Damage.apply_luck_factor(int(r.rolled), float(gl.faktor))
	var leer := geht_ins_leere(def, rng)
	if leer: dmg = 0
	# K-860: die Blutrage fängt einen Teil ab (K-060) -- bisher nur in der Szene (combat.gd _apply_damage) und beim Turm.
	var ab: Dictionary = rage_absorbieren(def, dmg)
	var abgefangen := int(ab.get("absorbiert", 0))
	if abgefangen > 0: dmg = int(ab.get("schaden", dmg))
	var tp_vorher := def.gesamt_tp()
	var tot := schaden_anwenden(def, dmg)
	if tot > 0 and not def.gerufen and not def.ist_phantom: att.frags += tot * maxi(1, def.wert("CreatureTier"))   # R-010
	# K-978: ein Fehlschlag gegen Körperlose hat keine Trefferfolgen (Schlag_Nachbereiten endet früh) -- nur die Blutrage des
	# Angriffs wird gebucht [Exe: R134; Annahme: Blutrage wie beim Treffer]
	if leer:
		letzte_ereignisse = []
		rage_zufuehren(att.seite, "fernkampf" if ranged else "nahkampf", Rules_Effects.has(att.effekte, "Berserk"))
	else:
		letzte_ereignisse = nach_treffer(att, def, dmg, tot, ranged, vergeltung, rng, tp_vorher)
	if dmg > 0: _hoellenfeuer(att, def, vergeltung, rng)   # R-100
	if dmg > 0: _kaelte_des_stahls(att, def, mini(dmg, tp_vorher), rng)   # K-997
	if dmg > 0: _lauffeuer(att, def, rng)                  # K-997
	_verluste_aus_schlag(att, def, tot, letzte_ereignisse)   # T-960
	var tod: Dictionary = {}                                 # K-870: je gefallenem Stapel die Ereignisse von `gefallen`
	var beteiligt: Array = [att, def]
	for ev in letzte_ereignisse:
		if str(ev.get("art", "")) != "flaeche": continue
		for t in ev.treffer:
			if not beteiligt.has(t.stapel): beteiligt.append(t.stapel)
	if tod_buchen:
		# Ziel, Angreifer (Feuerschild, Ätzendes Blut), Opfer einer Flächenwirkung (K-540: Feuerwoge, Sturmstreich)
		for o in beteiligt:
			if o.anzahl <= 0 and o.lebt: tod[o] = gefallen(o)
	letzter_schlag = {"angreifer": att, "ziel": def, "schaden": dmg, "getoetet": tot, "glueck": int(gl.get("ergebnis", 0)),
		"faktor": float(r.get("factor", 1.0)), "notizen": Array(r.get("notizen", [])).duplicate(), "ins_leere": leer,
		"abgefangen": abgefangen, "tp_vorher": tp_vorher, "fernkampf": ranged, "vergeltung": vergeltung, "tod": tod}
	if ablauf_an:
		_schritt({"art": "schlag", "rolle": _rolle, "schlag": letzter_schlag, "ereignisse": letzte_ereignisse,
			"nachher": _stand_von(beteiligt)})
	_verdammten_mal(att, rng)                                # K-999
	return tot


## K-870: einen Schritt des Ablaufs festhalten (nur mit `ablauf_an`).
func _schritt(d: Dictionary) -> void:
	if ablauf_an: ablauf.append(d)


## K-870: der Stand einiger Stapel für die Anzeige eines Schritts.
func _stand_von(liste: Array) -> Dictionary:
	var aus := {}
	for s in liste:
		if s != null: aus[s] = {"anzahl": s.anzahl, "top": s.tp_spitze, "lebt": s.lebt, "schuss": s.schuss}
	return aus


## K-860: Das Glück eines Schlags, dieselben Zutaten für Szene und Kern: der Held (nur für Stapel mit Anführer), das
## Mini-Artefakt (K-240), das Feindglück des gegnerischen Helden (R-100: Pech-Artefakte, Fluch des toten Mannes), die Woche
## nach der Fraktion (Rules_Weeks.glueck_delta) und die Eigenart der Stadt (S-090, `seiten_bonus`). Die Woche der Waage
## setzt es auf 0; die Zauberwirkungen (Effekt „luck“) kommen beim Wurf dazu. Bis K-860 kannte der Kern Woche und Stadt
## nicht, die Szene Mini-Artefakt und Feindglück gegen Neutrale nicht.
func schlag_glueck(att: Stapel) -> int:
	if woche != "" and Rules_Weeks.moral_aus(woche): return 0
	var g := int(eff_von(att).get("luck", 0)) if held_von(att) != null else 0
	g += int(att.mini_bonus.get("glueck", 0))
	g += int(Dictionary(held_eff.get(1 - att.seite, {})).get("enemy_luck", 0))
	if woche != "": g += int(Rules_Weeks.glueck_delta(woche, att.fraktion))
	g += int(Dictionary(seiten_bonus.get(att.seite, {})).get("luck", 0))
	return g


## Höllenfeuer (R-100): 30 % je Schlag, 10 + 10·Zauberkraft Feuerschaden für 5 Mana des Helden
## [Daten: DemonicFire/BaseDamage, DamagePerSpellPower, ManaCost; 30 % Daten-Text]; Sengendes Feuer ×1,5,
## Höllenzorn auch bei der Gegenwehr [Daten-Text]; der Feuerschutz des Ziels zählt. Ohne Zufallsquelle nichts.
func _hoellenfeuer(att: Stapel, def: Stapel, vergeltung: bool, rng: RandomNumberGenerator) -> void:
	var h = held_von(att)
	if h == null or att.ist_maschine or rng == null or not Rules_Skills.wirkt(h, "HERO_SKILL_DEMONIC_FIRE"): return
	if vergeltung and not Rules_Skills.wirkt(h, "HERO_SKILL_DEMONIC_RETALIATION"): return
	var mana := int(Rules_Skills.zahl("HERO_SKILL_DEMONIC_FIRE", "mana"))
	if Rules_Held.von(h).mana < mana or rng.randf() >= Rules_Skills.zahl("HERO_SKILL_DEMONIC_FIRE", "chance"): return
	var roh := Rules_Skills.zahl("HERO_SKILL_DEMONIC_FIRE", "basis") + Rules_Skills.zahl("HERO_SKILL_DEMONIC_FIRE", "je_zauberkraft") * float(Rules_Magic.spellpower(h))
	if Rules_Skills.wirkt(h, "HERO_SKILL_DEMONIC_FLAME"): roh *= Rules_Skills.zahl("HERO_SKILL_DEMONIC_FLAME", "faktor", 1.0)
	var dmg := feuermal_port(def, int(round(roh * (1.0 - Rules_Magic.protection(def.faehigkeiten, "FIRE")))))   # K-884 Nr. 8
	if dmg <= 0: return
	Rules_Held.von(h).mana = Rules_Held.von(h).mana - mana
	var tot := schaden_anwenden(def, dmg)
	letzte_ereignisse.append({"art": "hoellenfeuer", "stapel": def, "schaden": dmg, "getoetet": tot})
	# den Tod bucht `schlagen` (oder die Szene nach der Animation, K-860)


## K-997: Ewiges Licht -- trägt das Ziel einen gezeichneten Gegenzauber (Segen↔Schwäche, Eile↔Verlangsamung,
## Blutdurst↔Verderben), widersteht es mit mindestens 50 % [Exe: FUN_00c78a90 aus Regeln::WiderstandChance, FUN_00c79f30].
## Aufgerufen, wenn der gewöhnliche Wurf nicht widerstand: der zweite Wurf mit 50 % [Annahme: gleichwertig bei 0 %
## Grundwiderstand].
const EWIGES_LICHT_GEGEN := {"Curse": "Bless", "Slow": "Haste", "Weakness": "Bloodlust"}
func _ewiges_licht_haelt(s: Stapel, base: String, rng: RandomNumberGenerator) -> bool:
	var gegen := str(EWIGES_LICHT_GEGEN.get(base, ""))
	if gegen == "" or rng == null: return false
	for e in s.effekte:
		if e is Dictionary and str(e.get("id", "")) == gegen and bool(e.get("ewiges_licht", false)): return rng.randf() < 0.5
	return false


## K-997: Nebenschaden eines Schlags mit Widerstand wie ein Zauber: immun (Immunität gegen `zauber`) → 0, sonst
## anteilig um den Magiewiderstand gekürzt [Exe: Regeln::WiderstandWurf in Kampf::f_00b7dc10; Annahme: der Anteil ist
## Rules_Magic.resistance, der Magieschutz des Elements kommt dazu].
func _nebenschaden(ziel: Stapel, roh: float, zauber: String) -> int:
	if ziel == null or not ziel.lebt or roh <= 0.0: return 0
	if Rules_Magic.immunity_reason(zauber, ziel.faehigkeiten) != "": return 0
	var element := str(Rules_Magic.spell(zauber).get("element", "NONE"))
	var r := Rules_Magic.resistance(ziel.faehigkeiten)
	var schutz := Rules_Magic.combine_protection(Rules_Magic.protection(ziel.faehigkeiten, element), heldenmagieschutz(ziel))   # K-947
	return int(round(roh * (1.0 - r) * (1.0 - schutz)))


## K-997: Kälte des Stahls -- jeder Treffer eines Stapels, dessen Held sie hat (Nah, Fern, Vergeltung), macht dazu
## 10 % des angekommenen Schadens (höchstens die Rest-TP des Ziels) als Kälteschaden, widerstanden wie der Eisblitz
## [Exe: Kampf::f_00bc3280 aus Regeln::Schlag_Schaden 0x00bc0d81, Literal 0,1 bei 0xf493c0].
const KAELTE_STAHL_ANTEIL := 0.1
func _kaelte_des_stahls(att: Stapel, def: Stapel, e: int, _rng: RandomNumberGenerator) -> void:
	if att.ist_maschine or not def.lebt or def.anzahl <= 0: return
	if not Rules_Skills.wirkt(held_von(att), "HERO_SKILL_CHILLING_STEEL"): return
	var kalt := _nebenschaden(def, KAELTE_STAHL_ANTEIL * float(e), "Ice_Bolt")
	if kalt <= 0: return
	var tot := schaden_anwenden(def, kalt)
	letzte_ereignisse.append({"art": "nebenschaden", "stapel": def, "schaden": kalt, "getoetet": tot, "name": "Kälte des Stahls"})


## K-997: Brennende Pfeile -- jeder Ballistentreffer macht dazu glatt 50 Feuerschaden, widerstanden wie der Feuerball
## [Exe: Konst::f_00bc33c0 aus Schlag_Schaden 0x00bc0d6d, 50,0 bei 0xf65388].
const LAUFFEUER_SCHADEN := 50.0
func _lauffeuer(att: Stapel, def: Stapel, _rng: RandomNumberGenerator) -> void:
	if not att.ist_maschine or att.maschine != Rules_Kriegsmaschinen.BALLISTE or not def.lebt or def.anzahl <= 0: return
	if not Rules_Skills.wirkt(held_von(att), "HERO_SKILL_WILDFIRE"): return
	var feuer := _nebenschaden(def, LAUFFEUER_SCHADEN, "Fireball")
	if feuer <= 0: return
	var tot := schaden_anwenden(def, feuer)
	letzte_ereignisse.append({"art": "nebenschaden", "stapel": def, "schaden": feuer, "getoetet": tot, "name": "Brennende Pfeile"})


## Bereitschaft (R-100): ein verteidigender Stapel vergilt **vor** dem Schlag, auch gegen „Keine Gegenwehr"
## [Daten: Preparation_RetaliateToNER true]; danach ist die Vergeltung verbraucht.
func _bereitschaft(att: Stapel, def: Stapel) -> bool:
	var h = held_von(def)
	if h == null or def.comb == null or not def.comb.defending or def.vergeltungen <= 0: return false
	if not Rules_Skills.wirkt(h, "HERO_SKILL_PREPARATION"): return false
	return vergilt(att, def, _angriffsart) or (bool(Rules_Skills.PERK_DATEN.HERO_SKILL_PREPARATION.auch_ohne_gegenwehr) and att.hat("ABILITY_NO_ENEMY_RETALIATION"))


## Letztes Aufgebot (R-100): die letzte Kreatur überlebt den vernichtenden Schlag, einmal je Stapel
## [Daten-Text; Annahme: mit 1 TP, einmal]. Phantome und Maschinen nicht.
func _letztes_aufgebot(def: Stapel) -> bool:
	if def.letztes_aufgebot or def.ist_phantom or def.ist_maschine: return false
	return Rules_Skills.wirkt(held_von(def), "HERO_SKILL_LAST_STAND")


## Körperlos (§8.3, K-030): die Hälfte der Angriffe geht ins Leere. Würfelt nur, wenn die Fähigkeit da ist.
## K-986: ein Zähler je Kampf für alle körperlosen Stapel beider Seiten -- höchstens zwei gleiche Ergebnisse in Folge, das
## dritte wird umgekehrt: ab +2 (zwei Fehlschläge) ein erzwungener Treffer (Zähler −1), ab −2 ein erzwungener Fehlschlag
## (Zähler +1); sonst Wurf, Fehlschlag setzt max(z,0)+1, Treffer min(z,0)−1 [Exe: NWorld::CCombat::vslot87 0x00bb1440,
## CCombat+0xd0; Logbuch R127; bestätigt: Emulation (r127_koerperlos, 8212 Fälle, R-993); Wurf 0..99 aus Slot 4 r % 100; Startwert 0 Annahme].
var _koerperlos_serie := 0
func geht_ins_leere(def: Stapel, rng: RandomNumberGenerator) -> bool:
	if not Rules_Faehigkeiten.AKTIV or not def.hat("ABILITY_INCORPOREAL"): return false
	if _koerperlos_serie >= 2:
		_koerperlos_serie = -1
		return false
	if _koerperlos_serie <= -2:
		_koerperlos_serie = 1
		return true
	var leer := rng.randi_range(0, 99) < int(round(Rules_Faehigkeiten.KOERPERLOS_CHANCE * 100.0))
	_koerperlos_serie = (maxi(_koerperlos_serie, 0) + 1) if leer else (mini(_koerperlos_serie, 0) - 1)
	return leer


## Nahkampf mit Vergeltung (§5).
func nahkampf(att: Stapel, def: Stapel, rng: RandomNumberGenerator) -> void:
	_nahkampf_ablauf(att, def, rng)
	var fl := feigheit_fluchten(rng)               # K-620: erst nach dem ganzen Schlagabtausch
	if not fl.is_empty(): _schritt({"art": "feigheit", "fluchten": fl})
	_rolle = "angriff"


func _nahkampf_ablauf(att: Stapel, def: Stapel, rng: RandomNumberGenerator) -> void:
	var hl := heulen(att, rng)                     # K-540: Heulen beim ersten Angriff, vor dem Schlag
	if not hl.is_empty(): _schritt({"art": "heulen", "stapel": att, "neu": hl.stapel, "anzahl": int(hl.anzahl)})
	# K-540: Verspotten -- ein Kriegshetzer neben dem Ziel kann den Angriff auf sich lenken.
	var spott = verspotten(att, def, false, rng)
	if spott != null:
		_schritt({"art": "verspotten", "stapel": att, "von": def, "zu": spott})
		def = spott
	var bereit := _bereitschaft(att, def)          # R-100: Bereitschaft vergilt zuerst
	if bereit:
		def.vergeltungen -= 1
		def.vergeltungen_folge += 1
		_rolle = "bereitschaft"
		schlagen(def, att, false, rng, true)
		if att.anzahl <= 0: return
	var tp_ziel := def.gesamt_tp()
	_rolle = "angriff"
	var einaeschern := _angriffsart == "ABILITY_INCINERATE"          # K-993
	var tot := schlagen(att, def, false, rng, false, Rules_Faehigkeiten.EINAESCHERN_KOEFF if einaeschern else 1.0)
	_marken_nach_angriff(att, def, rng)            # K-999
	var verwundet := def.gesamt_tp() < tp_ziel      # K-540: Manövrieren verlangt Schaden
	var betaeubt := letzte_ereignisse.any(func(ev): return str(ev.art) == "bash")
	# K-200: wurde das Ziel weggestossen und steht nicht mehr angrenzend, vergilt es nicht
	# (Pfotenhieb, §5). `vergilt()` prueft die Stellung nicht -- sie aendert sich erst
	# waehrend des Schlags, deshalb steht die Pruefung hier.
	var weggestossen := letzte_ereignisse.any(func(ev): return str(ev.art) == "versetzt") \
			and not angrenzend(att, def)
	if not einaeschern: _muster_treffen(att, def, false, rng)      # K-993: Einäschern trifft nur das Ziel (kein Atem)
	_mitangriffe(att, def, rng)                    # K-540: Rudel und Echsenbiss
	if def.anzahl > 0 and att.anzahl > 0:
		_vergeltung_und_zusatz(att, def, rng, tot, bereit or betaeubt or weggestossen, verwundet)
	# K-870: Schlagen und Zurückkehren (Hexen-Linie) -- zurück auf das Startfeld [Daten: Text], erst nach der **ganzen**
	# Schlagfolge (R47 Punkt 4, R-993; vorher gleich nach dem ersten Schlag, vor Vergeltung und Zusatzschlaegen).
	if rueckkehr_moeglich(att):
		setzen(att, att.start_feld)
		_schritt({"art": "rueckkehr", "stapel": att, "nach": att.feld})


## Vergeltung und weitere Schlaege nach dem ersten Schlag (aus `_nahkampf_ablauf`). `keine_vergeltung` = Bereitschaft
## hat schon vergolten, Betaeubung oder Wegstossen (K-200).
func _vergeltung_und_zusatz(att: Stapel, def: Stapel, rng: RandomNumberGenerator, tot: int, keine_vergeltung: bool,
		verwundet: bool) -> void:
	if not keine_vergeltung and vergilt(att, def, _angriffsart):
		def.vergeltungen -= 1
		def.vergeltungen_folge += 1
		# K-540: Manövrieren -- der verwundete Zentaur weicht aus und schießt, statt zuzuschlagen.
		var feld = manoever_feld(def, att) if verwundet else null
		if feld != null and manoevrieren(def, att, feld, rng): return      # das Ziel steht nicht mehr daneben
		_rolle = "vergeltung"
		schlagen(def, att, false, rng, true)
	# R47 Punkt 3: Bricht die Schlagfolge ab, gibt es keinen Zusatzschlag und **keinen Wurf** (Brutalitaet/Spalten werden
	# erst nach der Abbruchpruefung ausgewertet); zwischen den Zusatzschlaegen wird erneut geprueft.
	if not schlagfolge_weiter(att, def, false, _angriffsart): return
	for i in range(zusatzschlaege(att, def, false, tot, rng)):
		if not schlagfolge_weiter(att, def, false, _angriffsart): return
		_rolle = "zusatz"
		schlagen(att, def, false, rng)


## R47 Punkt 3: Laeuft die Schlagfolge nach einem Schlag weiter? Abbruch, wenn eine Seite gefallen ist (Abbruchbyte /
## FUN_0082f480 des Ziels), Angreifer oder Ziel blind ist (Steckplatz 0x5c, R47: blind) oder -- im Nahkampf mit
## gewoehnlicher Angriffsart -- das Ziel nicht mehr angrenzt (Kampf::f_00b895e0).
## [Exe: Regeln::Angriff_Befehl 0x00bbbe40 (0x00bbc348..0x00bbc653); bestätigt: Emulation (r47_zweite_schlaege, R-993)]
func schlagfolge_weiter(att: Stapel, def: Stapel, ranged: bool, angriffsart: String = "") -> bool:
	if att.anzahl <= 0 or def.anzahl <= 0: return false
	if Rules_Effects.flag(att.effekte, "blind") or Rules_Effects.flag(def.effekte, "blind"): return false
	return ranged or angriffsart != "" or angrenzend(att, def)


## R47 Punkt 4: Kehrt ein Stapel mit Schlagen und Zurueckkehren nach der Schlagfolge auf sein Startfeld zurueck? Nur
## lebend, bewegt (Laufweg), nicht blind (Steckplatz 0x5c) und nicht verwurzelt (172); das freie Startfeld ist eine
## Port-Pruefung. Argument 10 des Originals (param_10 != 0 sperrt) kennt der Port nicht.
## [Exe: Regeln::Angriff_Befehl 0x00bbbe40, Angriff_Aktion 0x00bb8880 nach der Schleife; bestätigt: Emulation
## (r47_zweite_schlaege, R-993) -- die zweite Stelle 0x00bbc208 ist nicht emuliert]
func rueckkehr_moeglich(att: Stapel) -> bool:
	return att.anzahl > 0 and att.lebt and att.hat("ABILITY_STRIKE_AND_RETURN") and att.feld != att.start_feld \
			and not Rules_Effects.flag(att.effekte, "blind") \
			and not Rules_Effects.has(att.effekte, Rules_Faehigkeiten.WURZELN_EFFEKT) \
			and not versperrt(att.start_feld, att.groesse, att)


## Fernangriff mit allen Fähigkeiten (K-030): Schuss, Muster, Doppelschuss, Fernvergeltung.
func schiessen(att: Stapel, def: Stapel, rng: RandomNumberGenerator) -> void:
	# R9 (K-310): Munition wird **je Schlag** abgezogen, nicht je Aktion. Ein Doppelschuss
	# (ABILITY_ELVES_DOUBLE_SHOT fuellt die Trefferliste auf zwei Eintraege) kostet damit **zwei**
	# Schuss; der Munitionswagen der eigenen Seite haelt den Zaehler bei 0.
	# [Exe: Kampf::f_00b6ac80 (CCombatCreature Slot 133, 0x00b70c6b); unbestaetigt]
	# K-540: Verspotten -- auch ein Schuss kann auf den Kriegshetzer umgelenkt werden [Annahme].
	var spott = verspotten(att, def, true, rng)
	if spott != null:
		_schritt({"art": "verspotten", "stapel": att, "von": def, "zu": spott})
		def = spott
	# K-994: der Werfer nimmt den ersten angrenzenden Goblinstapel -- nach dem Schuss fehlt dort ein Goblin
	var werfer := Rules_Faehigkeiten.AKTIV and att.hat("ABILITY_GOBLIN_THROWER")
	var goblins: Array = goblin_stapel(att) if werfer else []
	if not werfer: att.schuss = maxi(0, att.schuss - 1)      # mit Munitionswagen auch bei 0 erlaubt
	_rolle = "schuss"
	var tot := schlagen(att, def, true, rng)
	if not goblins.is_empty(): _goblin_verbrauchen(att, goblins[0])
	_marken_nach_angriff(att, def, rng)            # K-999
	_muster_treffen(att, def, true, rng)
	_mitangriffe(att, def, rng)                    # K-540: Echsenbiss
	for i in range(zusatzschlaege(att, def, true, tot, rng)):
		if att.anzahl > 0 and def.anzahl > 0:
			att.schuss = maxi(0, att.schuss - 1)   # je Zusatzschlag ein weiterer Schuss (R9)
			_rolle = "zusatz_schuss"
			schlagen(att, def, true, rng)
	if def.anzahl > 0 and att.anzahl > 0 and vergilt_fern(att, def, _angriffsart):
		def.vergeltungen -= 1
		def.schuss = maxi(0, def.schuss - 1)
		_rolle = "vergeltung_schuss"
		schlagen(def, att, true, rng, true)
	_rolle = "angriff"


## K-994: ein geworfener Goblin verlässt seinen Stapel; war es der letzte, fällt der Stapel [Exe: Kampf_Aktion_C,
## CCombatCreature::vslot25_o160 mit n = 1].
func _goblin_verbrauchen(werfer: Stapel, g: Stapel) -> void:
	if not g.lebt or g.anzahl <= 0: return
	g.anzahl -= 1
	var tod = null
	if g.anzahl <= 0:
		g.tp_spitze = 0
		tod = gefallen(g)
	_schritt({"art": "goblinwurf", "stapel": werfer, "goblin": g, "tod": {g: tod} if tod != null else {},
		"nachher": _stand_von([g])})


## Nebenziele eines Angriffsmusters treffen (kopflos).
func _muster_treffen(att: Stapel, def: Stapel, ranged: bool, rng: RandomNumberGenerator) -> void:
	for z in angriffsziele(att, def, ranged).slice(1):
		if att.anzahl > 0 and z.stapel.lebt and z.stapel.anzahl > 0:
			_rolle = "muster:" + str(z.get("name", ""))
			schlagen(att, z.stapel, ranged, rng, false, float(z.koeff))


# ---------------------------------------------- Mitangriffe, Umlenken, Ausweichen, Vorbeireiten, Heulen (K-540)
## Rudeljäger: die anderen Wolfsstapel derselben Kreatur und Seite, die handeln können. Ob einer das Ziel erreicht, sagt
## `rudel_feld` -- erst unmittelbar vor seinem Schlag, weil die Wölfe vor ihm Felder belegen.
func rudel(att: Stapel, def: Stapel) -> Array:
	var aus: Array = []
	if not Rules_Faehigkeiten.AKTIV or not att.hat("ABILITY_PACK_HUNTER") or not def.lebt or def.anzahl <= 0: return aus
	for o in stapel:
		if o == att or o.key != att.key or o.seite != att.seite or not o.hat("ABILITY_PACK_HUNTER"): continue
		if o.lebt and o.anzahl > 0 and not Rules_Effects.flag(o.effekte, "blind"): aus.append(o)
	return aus


## Das Feld, von dem aus ein Rudelwolf `def` jetzt angreift -- sein eigenes, wenn er schon angrenzt, sonst das billigste
## erreichbare; null = er erreicht es nicht.
func rudel_feld(o: Stapel, def: Stapel):
	if not o.lebt or o.anzahl <= 0 or not def.lebt or def.anzahl <= 0: return null
	return angriffsfeld(o, def, erreichbar(o))


## Echsenzüchter (`HERO_SPEC_RIDERS`, R-370): der Echsenbiss der eigenen Seite ×(1,2 + 0,01·Stufe) statt ×1
## [Exe: Regeln::Schaden_AngriffVerteidigung 0x00bc99f0 -- ×0,5 bzw. ×0,5·(1,2 + 0,01·vslot 0x23c); unbestätigt, R88].
## Skillwheel nennt 1,10 + 0,005·L [Fan-Messung: Skillwheel 3.0]; der Port folgt dem Code.
func echsenzuechter_faktor(seite: int) -> float:
	var h = helden.get(seite)
	if h == null or Rules_Held.von(h).specialization != "LizardBreeder": return 1.0
	return 1.2 + 0.01 * float(maxi(1, Rules_Held.von(h).level))


## Echsenbiss: die eigenen Stapel mit Echsenbiss, die an `def` grenzen -- ohne den Angreifer selbst.
func echsenbiss(att: Stapel, def: Stapel) -> Array:
	var aus: Array = []
	if not Rules_Faehigkeiten.AKTIV: return aus
	for o in stapel:
		if o == att or o.seite != att.seite or not o.hat("ABILITY_LIZARD_BITE"): continue
		if _kann_mitgreifen(o, def): aus.append(o)
	return aus


## Kann `o` jetzt, ohne zu ziehen, auf `def` einschlagen? Lebend, keine Maschine, angrenzend, nicht blind oder im Schlaf.
func _kann_mitgreifen(o: Stapel, def: Stapel) -> bool:
	if not o.lebt or o.anzahl <= 0 or o.ist_maschine or not def.lebt or def.anzahl <= 0: return false
	return angrenzend(o, def) and not Rules_Effects.flag(o.effekte, "blind")


## Mitangriffe nach einem Angriff: erst das Rudel mit vollem, dann der Echsenbiss mit halbem Schaden. Keiner wird
## vergolten, keiner löst weitere Mitangriffe aus [Annahme].
func _mitangriffe(att: Stapel, def: Stapel, rng: RandomNumberGenerator) -> void:
	for o in rudel(att, def):
		var f = rudel_feld(o, def)
		if f == null: continue
		if f != o.feld:
			var weg_o: Array = pfad(erreichbar(o), f)
			if ablauf_an: _schritt({"art": "bewegen", "stapel": o, "weg": weg_o})   # K-870
			o.gelaufene_felder = laufweite(o.feld, weg_o)                          # K-890
			setzen(o, f)
			brennende_erde(o)   # R-100, wie jeder andere Zug
			feld_betreten(o)    # R-010
			if o.anzahl <= 0:
				if o.lebt: gefallen(o)
				continue
		if def.anzahl > 0:
			_rolle = "rudel"
			schlagen(o, def, false, rng)
	for o in echsenbiss(att, def):
		if def.anzahl > 0 and o.anzahl > 0:
			_rolle = "echsenbiss"
			schlagen(o, def, false, rng, false, Rules_Faehigkeiten.ECHSENBISS_KOEFF * echsenzuechter_faktor(o.seite))


## Verspotten: lenkt ein Kriegshetzer neben `def` den Angriff von `att` auf sich? Er muss an `def` grenzen, im Nahkampf
## auch an `att`; gewürfelt wird je Kriegshetzer nach §8.1 mit seinem ProcFactor. Liefert ihn oder null. Ohne Kandidat
## wird nicht gewürfelt -- Kämpfe ohne Kriegshetzer behalten ihre Zufallsfolge.
func verspotten(att: Stapel, def: Stapel, ranged: bool, rng: RandomNumberGenerator):
	if not Rules_Faehigkeiten.AKTIV or rng == null: return null
	for o in stapel:
		if o == def or o.seite != def.seite or not o.hat("ABILITY_TAUNT") or not o.lebt or o.anzahl <= 0: continue
		if not angrenzend(o, def) or (not ranged and not angrenzend(o, att)): continue
		if Rules_Effects.flag(o.effekte, "blind"): continue
		# R-993 (NZ4): Chance in ganzen Prozent, Faktor ×2 mit Glücksstreich des Kriegshetzer-Helden, ein Wurf (die
		# Wurfstelle übergibt keine Einheit) [Exe: Regeln::Trefferchance_Setzen 0x00bc3ae0 -> Regeln::FaehigkeitWurf
		# 0x00bb9ed0; bestätigt: Emulation (nz4_faehigkeitswurf_gluecksstreich, R-993)]
		var pct := Rules_Faehigkeiten.ausloesechance_pct(o.gesamt_tp(), att.gesamt_tp(),
			Rules_Faehigkeiten.proc_factor_wurf("ABILITY_TAUNT", gluecksstreich(o)))
		if Rules_Faehigkeiten.faehigkeit_trifft("ABILITY_TAUNT", pct, rng, gluecksstreich(o)): return o
	return null


## Manövrieren: das Feld, auf das ein verwundeter Zentaur ausweicht -- das billigste erreichbare, das nicht an `att`
## grenzt. Ohne Munition und ohne Munitionswagen keins; null = er vergilt wie sonst.
func manoever_feld(def: Stapel, att: Stapel):
	if not Rules_Faehigkeiten.AKTIV or not def.hat("ABILITY_MANEURE") or not def.lebt or def.anzahl <= 0: return null
	if def.schuss <= 0 and wagen(def.seite) == null: return null
	var erreichbare := erreichbar(def)
	var bestes = null
	var beste_kosten := INF
	for k in erreichbare:
		if anker_angrenzend(def, k, att): continue
		if float(erreichbare[k].kosten) < beste_kosten:
			beste_kosten = float(erreichbare[k].kosten)
			bestes = k
	return bestes


## Manövrieren ausführen: versetzen, einen Schuss verbrauchen und mit halbem Schaden auf den Angreifer schießen -- als
## Vergeltung, die der Aufrufer schon abgebucht hat. false, wenn das Versetzen nicht ging.
func manoevrieren(z: Stapel, att: Stapel, feld: Vector2i, rng: RandomNumberGenerator) -> bool:
	if versetzen(z, feld, "ABILITY_MANEURE").is_empty(): return false
	_schritt({"art": "manoever", "stapel": z, "nach": z.feld})      # K-870
	z.schuss = maxi(0, z.schuss - 1)
	_rolle = "manoever"
	# K-884 Nr. 2 [Annahme: Port-Strategie]: im Port mit vollem Schussschaden
	schlagen(z, att, true, rng, true, Rules_Faehigkeiten.PORT_MANOEVER_KOEFF if port() else Rules_Faehigkeiten.MANOEVER_KOEFF)
	return true


## Husarenangriff: die Feinde am Weg -- an einem Wegpunkt angrenzend, ohne die letzten HUSAR_LETZTE_OHNE Punkte, ohne das
## Hauptziel, jeder einmal, in der Reihenfolge des Wegs. `weg` wie `pfad`: ohne Start, mit Ziel.
func vorbeiritt(att: Stapel, weg: Array, hauptziel: Stapel) -> Array:
	var aus: Array = []
	if not Rules_Faehigkeiten.AKTIV or not att.hat("ABILITY_RIDE_BY_ATTACK"): return aus
	for i in range(weg.size() - Rules_Faehigkeiten.HUSAR_LETZTE_OHNE):
		var anker: Vector2i = weg[i]
		for o in stapel:
			if o == hauptziel or o == att or aus.has(o) or o.seite == att.seite or not o.lebt or o.anzahl <= 0: continue
			if anker_angrenzend(att, anker, o): aus.append(o)
	return aus


## Husarenangriff ausführen: je ein Schlag mit 25 % gegen die Feinde am Weg, ohne Gegenwehr.
func husarenangriff(att: Stapel, weg: Array, hauptziel: Stapel, rng: RandomNumberGenerator) -> void:
	for o in vorbeiritt(att, weg, hauptziel):
		if att.anzahl > 0 and o.lebt and o.anzahl > 0:
			_rolle = "husar"
			schlagen(att, o, false, rng, false, Rules_Faehigkeiten.HUSAR_KOEFF)
	_rolle = "angriff"


## Heulen: einmal je Kampf ein gerufener Wolfsstapel derselben Anzahl am nächsten freien Feld (Ring um Ring wie beim
## Portal), seine Leiste zufällig bis HEULEN_ATB_MAX. Gerufene heulen nicht. Liefert {stapel, anzahl} oder {}.
func heulen(s: Stapel, rng: RandomNumberGenerator) -> Dictionary:
	if not Rules_Faehigkeiten.AKTIV or not s.hat("ABILITY_HOWL") or s.gerufen or not s.lebt or s.anzahl <= 0: return {}
	if int(s.ab_einsaetze.get("ABILITY_HOWL", 0)) > 0: return {}
	s.ab_einsaetze["ABILITY_HOWL"] = 1
	var feld = null
	for r in range(1, 4):
		for dx in range(-r, r + 1):
			for dy in range(-r, r + 1):
				var c: Vector2i = s.feld + Vector2i(dx, dy)
				if feld == null and not versperrt(c, s.groesse, null): feld = c
	if feld == null: return {}
	var neu := _gerufener_stapel(s, s.key, s.daten, s.anzahl, feld)
	if neu.comb != null and atb != null:
		atb.set_atb(neu.comb, rng.randf() * Rules_Faehigkeiten.HEULEN_ATB_MAX if rng != null else 0.0)
	return {"stapel": neu, "anzahl": neu.anzahl}


# ============================================================ Protokoll (K-150)
## Aufzeichnung und Wiedergabe. `protokoll` (Rules_KampfProtokoll) bekommt jede Entscheidung, die in den Kampf
## kommt; steht `wiedergabe`, kommt die Entscheidung von dort und kein Entscheider wird gefragt. Beides sind reine
## Datenobjekte (KOL-001: kein Szenenzustand im Protokoll).
var protokoll = null
var wiedergabe = null


## Die eine Stelle, an der eine Entscheidung in den kopflosen Kampf kommt -- Stapel (`akteur` = Stapelkennung) wie
## Held (`held:<seite>`). Der Generatorzustand wird **vor** der Entscheidung gelesen: Saat und Entscheidungen legen
## jeden Wurf fest, der Zustand je Eintrag zeigt bei der Wiedergabe, wo ein Lauf abweicht.
func _entscheidung(akteur: String, rng: RandomNumberGenerator, quelle: Callable) -> Dictionary:
	var rng_zustand: int = rng.state
	var w: Dictionary = {}
	if wiedergabe != null: w = wiedergabe.naechste(akteur, rng_zustand)
	elif quelle.is_valid(): w = quelle.call()
	if protokoll != null: protokoll.aufzeichnen(akteur, w, rng_zustand)
	return w


## Der Kampfzustand als reine Daten -- Stapel für Stapel, Feld für Feld, dazu Helden, Blutrage, Feldwirkungen und
## die Zeitleiste. Zwei Läufe desselben Protokolls müssen hier übereinstimmen (Rules_KampfProtokoll.vergleich).
func zustand() -> Dictionary:
	var st := {}
	for s in stapel:
		var eff: Array = []
		for e in s.effekte:
			if e is Dictionary: eff.append("%s/%s" % [str(e.get("id", "")), str(e.get("remaining", ""))])
		eff.sort()
		st[str(s.id)] = {"key": s.key, "seite": s.seite, "anzahl": s.anzahl, "tp_spitze": s.tp_spitze,
			"feld": s.feld, "lebt": s.lebt, "schuss": s.schuss, "effekte": eff,
			"atb": (float(s.comb.atb) if s.comb != null else -1.0)}
	var held := {}
	for seite in [0, 1]:
		var h = helden.get(seite)
		var hc = held_comb.get(seite)
		held[seite] = {"mana": (Rules_Held.von(h).mana if h is Dictionary else -1),
			"atb": (float(hc.atb) if hc != null else -1.0)}
	var felder := {}
	for f in feldwirkungen.keys():
		felder[f] = str(feldwirkungen[f].get("art", "")) if feldwirkungen[f] is Dictionary else ""
	var z := {"stapel": st, "held": held, "rage": rage.duplicate(), "feldwirkungen": felder,
		"zeit": (float(atb.time) if atb != null else 0.0)}
	if ist_dreier(0) or ist_dreier(1):      # K-230: die wartenden Armeen gehören zum Zustand
		var weg := {}
		for s in _ausgeschieden:
			weg[str(s.id)] = {"key": s.key, "seite": s.seite, "anzahl": s.anzahl, "tp_spitze": s.tp_spitze,
				"lebt": s.lebt, "schuss": s.schuss}
		z["dreier"] = {"aktiv": dreier_aktiv.duplicate(), "ausgeschieden": weg}
	return z


## Der ganze Kampf. `max_aktionen` ist die Reißleine gegen Pattsituationen.
func ausspielen(entscheider: Callable, rng: RandomNumberGenerator,
		max_aktionen: int = 600, held_entscheider: Callable = Callable()) -> Dictionary:
	if atb == null: atb = Rules_ATB.new(rng)
	rueckzug = {}
	if not taktik_nachspielen(rng): atb.start(true)     # K-890: die Taktikphase der Szene würfelt die Leiste vorher
	startaufstellung_spezialisierung()     # R-130
	kampf_beginn(rng)                      # R-130: bis dahin riefen nur die Tests den Kampfbeginn
	return ausspielen_ab(entscheider, rng, max_aktionen, held_entscheider, 0, null)


## Zustand sichern (Kampfserver "sichern"/"laden"): die Zahl der Aktionen der laufenden Schleife von `ausspielen_ab` --
## sie gehört zum Kampfzustand, sobald ein Kampf mitten in einer Entscheidung kopiert und fortgesetzt wird.
var aktionen_bisher := 0


## Die Schleife von `ausspielen` ab `aktionen` (ohne Kampfbeginn). `fortsetzen` (ein Stapel oder null): der Kampf wurde
## mitten in der Entscheidung dieses Stapels gesichert (lernen/zustand_kopie.gd) -- dann beginnt die Schleife mit dessen
## Wahl und dem Rest seines Zuges. Bis dorthin hat der Zug nichts gewürfelt und nichts verändert (`_stapel_wahl` fragt
## zuerst den Entscheider), deshalb ist die Fortsetzung derselbe Kampf wie ohne Unterbrechung.
func ausspielen_ab(entscheider: Callable, rng: RandomNumberGenerator, max_aktionen: int,
		held_entscheider: Callable, aktionen: int, fortsetzen) -> Dictionary:
	aktionen_bisher = aktionen
	if fortsetzen != null:
		_stapel_zug_rest(fortsetzen, entscheider, rng)
	while aktionen < max_aktionen and (fortsetzen == null or rueckzug.is_empty()):   # Rückzug: wie das `break` am Zugende
		for seite in [0, 1]: einspringen(seite, kreaturen)     # K-230: im Duell 3x3 tritt die nächste Armee an
		if skript_sieger >= 0: break                          # R-490: Finish(seite)
		if atb.sides_alive().size() < 2:
			# R-490: ohne Auto-Ende wartet der Kampf auf Finish des Skripts (Skriptzeit, gedeckelt)
			if not skript_ende_offen(): break
			var gewartet := 0.0
			while skript_ende_offen() and gewartet < SKRIPT_WARTEN_MAX:
				skript.warten(1.0)
				gewartet += 1.0
			break
		if not beide_seiten_im_feld(): break    # K-886: wie combat.gd _check_end -- nur Gerufene halten keine Seite
		werte_auffrischen()                    # K-880: vor jeder Zugwahl, wie die Szene
		var c = atb.next_actor()
		schlechte_moral(atb.last_skipped)          # R-745
		if c == null: break
		spur_zug(str(c.id), rng)               # K-890
		aktionen += 1
		aktionen_bisher = aktionen
		if c.is_hero:
			if held_zug_skript(int(c.side)):                  # R-490: AttackerHeroMove/DefenderHeroMove
				atb.end_action(c, "normal")
				continue
			_held_zug(int(c.side), c, held_entscheider, rng)
			if not rueckzug.is_empty(): break       # K-890: Flucht oder Kapitulation beendet den Kampf
			continue
		if belagerungs_kaempfer.has(str(c.id)):
			# K-480: Türme und Katapult handeln von selbst -- dieselben Regeln wie in der Szene (_belagerungs_zug).
			var bau := str(belagerungs_kaempfer[str(c.id)])
			if bau == "KATAPULT":
				# K-938: mit der Fähigkeit *Katapult* steht das Ziel des Menschen im Protokoll (combat.gd._katapult_von_hand)
				var wahl := ""
				if wiedergabe != null and wiedergabe.naechster_akteur() == str(c.id):
					wahl = str(wiedergabe.naechste(str(c.id), rng.state).get("ziel", ""))
				katapult_zug(rng, wahl)            # K-946: ein Ziel, alle Schüsse des Zuges darauf (R162)
			else:
				turm_schuss(bau)
			atb.end_action(c, "normal")
			continue
		var s = nach_id.get(str(c.id))
		# K-450: ein Akteur ohne lebenden Stapel darf nicht vorn stehen bleiben -- `next_actor()` lieferte ihn sonst
		# immer wieder, und die Reißleine lief leer (578 von 600 Zügen im Befund). Nachbuchen und zählen.
		if s == null:
			c.alive = false
			continue
		if s.im_portal:                        # K-560: der Gerufene tritt mit seinem ersten Zug heraus
			portal_oeffnen(s)
			if not s.lebt:                     # kein Platz auf dem ganzen Feld
				c.alive = false
				continue
		if s.anzahl <= 0:
			if s.lebt:
				gefallen(s)
				tote_nachgebucht += 1
			if s.lebt and s.anzahl > 0:
				atb.end_action(c, "normal")        # Wiedergeburt: der Stapel bleibt, der Zug ist vertan
			else:
				c.alive = false
			continue
		effekte_fortschreiben()                # K-880: dieselbe Stelle wie in der Szene
		# Zugbeginn (K-030): Verfall, Regeneration, Sengende Aura, Blindheit -- wie im Darsteller.
		var zb := zugbeginn(s, rng)
		if s.anzahl <= 0:
			if s.lebt: gefallen(s)
			atb.end_action(c, "normal")
			continue
		if bool(zb.aussetzen):
			atb.end_action(c, "defend")
			continue
		s.vergeltungen = 1                     # erneuert sich mit dem eigenen Zug
		s.vergeltungen_folge = 0
		s.gelaufene_felder = 0
		s.sprung_felder = 0                 # K-630
		s.start_feld = s.feld
		# K-888: Gegner in der Luft (Sturzangriff, K-963) leben und zählen weiter -- sind alle oben, findet der Stapel nur
		# kein Ziel; der Kampf endet nicht [Exe: CCombatArmy::vslot59_o32 0x00c528a0, R124].
		if not stapel.any(func(o): return o.lebt and o.seite != s.seite): break
		# K-150: jede Entscheidung geht durch `_entscheidung` -- aufgezeichnet oder aus dem Protokoll gelesen. K-890: dieselbe
		# Wahl wie in der Szene, samt Maschinen, Stock, Raserei, „auto“, Rune und Rückzug (`_stapel_wahl`).
		_stapel_zug_rest(s, entscheider, rng)
		if not rueckzug.is_empty(): break
	var erg := ergebnis(aktionen, aktionen >= max_aktionen)
	if not rueckzug.is_empty():                           # K-890: wer sich zurückzieht, hat verloren
		erg["rueckzug"] = rueckzug.duplicate()
		erg["sieger"] = 1 - int(rueckzug.seite)
	if protokoll != null: protokoll.abschliessen(erg)   # K-150
	return erg


## Der Zug eines Stapels ab seiner Wahl (aus `ausspielen_ab`): wählen, ausführen; ein Rückzug steht danach in `rueckzug`.
func _stapel_zug_rest(s: Stapel, entscheider: Callable, rng: RandomNumberGenerator) -> void:
	var w := _stapel_wahl(s, entscheider, rng)
	var art := str(w.get("art", "verteidigen"))
	if art == "rueckzug":
		rueckzug = {"seite": s.seite, "weise": str(w.get("weise", Rules_Flucht.FLUCHT))}
		return
	# K-910: ausführen tut `stapel_ausfuehren` -- dieselbe Funktion wie in der Szene (`combat.gd _wahl_ausfuehren`).
	var r := stapel_ausfuehren(s, w, rng)
	while bool(r.get("offen", false)):
		# K-560: die Herbeirufung misslang. In der Szene wählt ein Mensch neu (dann steht seine nächste Wahl im
		# Protokoll), sonst verteidigt der Stapel.
		if wiedergabe != null and wiedergabe.naechster_akteur() == str(s.id):
			w = _stapel_wahl(s, entscheider, rng)
			if str(w.get("art", "")) == "rueckzug":
				rueckzug = {"seite": s.seite, "weise": str(w.get("weise", Rules_Flucht.FLUCHT))}
				return
			r = stapel_ausfuehren(s, w, rng)
		else:
			r = stapel_ausfuehren(s, {"art": "verteidigen"}, rng)


## T-960: Das Verlustbuch -- wer wen tötete, je Seite des Verursachers: {seite: {key: anzahl}}, dazu die Erfahrung daraus
## (Rules_Experience.kill_xp; Phantome und Herbeigerufene geben keine, R5/K-340). Bis T-960 führte es nur die Szene
## (`combat.gd _kills_buchen`, an 15 Stellen); jetzt bucht der Kern an den Schadensstellen, die Szene zeigt es, und das Netz
## baut daraus das Ergebnis des Nachspiels (`szene_ergebnis`).
var getoetet := {0: {}, 1: {}}
var getoetet_xp := {0: 0, 1: 0}


## T-960: Was ein Kampf am Helden ändert -- Mana, die gemerkte Taktikaufstellung (10_kampf §1.2), Schutzengel (einmal je
## Kampf) und Stehvermögen. Nur diese Felder übernimmt das Netz aus dem Nachspiel.
const HELD_FELDER_KAMPF := ["mana", "aufstellung", "schutzengel_benutzt", "stehvermoegen_offen", "spells"]   # K-997: Adlerauge


## T-960: Der Ausgang aus Sicht des Angreifers nach `ausspielen`, wie `combat.gd _ende` ihn setzt: Rückzug der Seite 0 ist
## ihr Ausgang (Flucht, Kapitulation), Rückzug der Seite 1 ein Sieg (`gegner_ausgang`), sonst der Sieger. {} ohne Ausgang.
func szene_ausgang(erg: Dictionary) -> Dictionary:
	if not rueckzug.is_empty():
		if int(rueckzug.seite) == 0: return {"ausgang": str(rueckzug.weise), "gegner_ausgang": ""}
		return {"ausgang": Rules_Flucht.SIEG, "gegner_ausgang": str(rueckzug.weise)}
	match int(erg.get("sieger", -1)):
		0: return {"ausgang": Rules_Flucht.SIEG, "gegner_ausgang": ""}
		1: return {"ausgang": Rules_Flucht.NIEDERLAGE, "gegner_ausgang": ""}
	return {}


## K-997: die mit Adlerauge gelernten Zauber ins Buch der Helden (einmal; danach ist die Liste leer).
func adlerauge_buchen() -> Dictionary:
	var aus := {0: Array(adlerauge[0]).duplicate(), 1: Array(adlerauge[1]).duplicate()}
	for s in [0, 1]:
		var h = helden.get(s)
		if h == null: continue
		var buch := Rules_Held.von(h).spells             # legt das Zauberbuch an
		for id in adlerauge[s]:
			if not buch.has(id): buch.append(id)
		adlerauge[s] = []
	return aus


## K-998: ein Überlebender als Armee-Eintrag für die Karte -- Schlüssel, Zahl, auf Wunsch die Herkunft, und das
## Mini-Artefakt, das im Original am Stapel bleibt (bis K-998 fiel es beim Rückschreiben weg).
static func ueberlebender(e: Dictionary, mit_herkunft: bool = false) -> Dictionary:
	var ein := Rules_Armeestapel.von(e)
	var aus := Rules_Armeestapel.neu(ein.key, ein.count)
	if mit_herkunft: aus.herkunft = ein.herkunft
	if not ein.miniartefakt().is_empty(): aus.miniartefakt_setzen(ein.miniartefakt())
	return aus.daten


## T-960: Was die Runen gekostet haben ({Rohstoff: Menge}), beide Seiten zusammen -- Anzeige des Ergebnisses und
## Abgleich des Nachspiels. Abgebucht wird je Seite (`runen_kosten_seite`, U-917).
var runen_kosten := {}

## U-917: Was die Runen jede Seite gekostet haben ({seite: {Rohstoff: Menge}}). Die Karte bucht das Konto der Seite 0
## nach dem Kampf vom Königreich ab (`map_view._kampfergebnis_anwenden`); bis U-917 las es dort niemand.
var runen_kosten_seite := {}

## U-917: Was jede Seite für Runen noch hat ({seite: {Rohstoff: Menge}}) -- die Szene setzt es aus dem Königreich des
## Menschen. Fehlt der Eintrag einer Seite (Probe, Duell, Gegenseite im Hotseat), gilt: genug. Jede gewirkte Rune zieht
## ihre Kosten hier ab, so erkennt die Runenleiste „Nicht möglich“ (`rune_zustand`). Das Nachspiel setzt es nicht: es
## gibt nur Wahlen wieder, die am Absender gingen.
var runen_vorrat := {}


## T-960: Das Ergebnis eines Kampfes, wie es die Karte bucht (`map_view._kampfergebnis_anwenden`) -- für die Szene
## (`combat.gd _ende`) und das Nachspiel im Netz aus demselben Kern: Ausgang, Überlebende je Seite (ohne Phantome,
## Maschinen, Wachposten und Herbeigerufene, mit Herkunft), Erfahrung aus dem Verlustbuch (`xp_mult` wie
## `setup.xp_mult`), Nekromantie (`umfeld` wie `setup.nekromantie`, R-310), Maschinen, Lösegeld, Runenkosten, Verluste,
## Mana des verteidigenden Helden. Was nur die Anzeige zählt (Heldenangriffe, Moral, Glück, Aktionen), bleibt der Szene.
func szene_ergebnis(ausgang: String, xp_mult: float = 1.0, umfeld: Dictionary = {}) -> Dictionary:
	var sieg := ausgang == Rules_Flucht.SIEG
	adlerauge_buchen()                             # K-997
	var ueberlebende := {0: [], 1: []}
	for s in stapel:
		if not s.lebt or s.ist_phantom or s.ist_maschine or s.herkunft == "wachposten" or s.gerufen: continue
		var ue := {"key": s.key, "count": s.anzahl, "herkunft": s.herkunft}
		if s.miniartefakt != null: ue["miniartefakt"] = s.miniartefakt     # K-998: bleibt am Stapel
		ueberlebende[s.seite].append(ue)
	var kennung_tp := func(cid: String, feld: String) -> float:
		var key := _kreatur_schluessel(cid, kreaturen)
		return float(kreaturen.get(key, {}).get(feld, 0)) if key != "" else 0.0
	var tp_von := func(cid: String) -> float: return kennung_tp.call(cid, "Health")
	var power_von := func(cid: String) -> float: return kennung_tp.call(cid, "Power")   # K-250: Dunkle Energie
	var erweckt: Dictionary = nekromantie_beute(0, tp_von, int(umfeld.get("verstaerker", 0)), bool(umfeld.get("gral", false)),
		power_von, float(umfeld.get("energie", -1.0))) if sieg else {}
	var aus := {"victory": sieg, "ausgang": ausgang,
		"loesegeld": Rules_Flucht.loesegeld(ueberlebende[0], kreaturen, helden.get(0)) if ausgang == Rules_Flucht.KAPITULATION else 0,
		"nekromantie": erweckt, "runen_kosten": runen_kosten.duplicate(), "runen_kosten_seite": runen_kosten_seite.duplicate(true),
		"xp": int(floor(Rules_Experience.combat_xp(int(getoetet_xp[0])) * xp_mult)),
		"survivors": ueberlebende[0], "survivors_verteidiger": ueberlebende[1],
		"kills": getoetet.duplicate(true), "maschinen": maschinen_stand(),
		"xp_verteidiger": int(floor(Rules_Experience.combat_xp(int(getoetet_xp[1]))))}
	# K-470: das Mana des verteidigenden Helden -- dessen Datensatz baut die Karte nach dem Szenenwechsel neu auf (INV-8).
	if helden.get(1) is Dictionary: aus["mana_verteidiger"] = Rules_Held.von(helden[1]).mana
	return aus


func tote_buchen(ziel: Stapel, n: int, seite: int) -> void:
	if n <= 0 or ziel == null or seite < 0 or seite > 1: return
	# K-957: Trifft eine Seite ihre eigenen Kreaturen (Streufeuer des Bogenschützen auf den Nachbarn, Feuerball, Nebel),
	# zählen die Toten nicht als ihre vernichteten Feinde -- sie gehören in die Buchführung der Gegenseite, so wie
	# `_verluste_aus_schlag` es für Flächenwirkungen schon tat (U-959: 8 Bauern unter „Vernichtete Einheiten“ und in
	# der Erfahrung des Angreifers) [Annahme: Erfahrung gibt es für gefallene Feinde, gleich woran sie fielen].
	if int(ziel.seite) == seite: seite = 1 - seite
	var d: Dictionary = getoetet[seite]
	d[ziel.key] = int(d.get(ziel.key, 0)) + n
	getoetet_xp[seite] = int(getoetet_xp[seite]) + Rules_Experience.kill_xp(n, ziel.wert("Exp"), ziel.ist_phantom or ziel.gerufen)


## T-960: Die Verluste eines Schlags, wie sie die Szene bis dahin in `_schlag_melden` buchte: das Ziel für die Seite des
## Angreifers (auch Todesstoß, Vorpalschwert, Höllenfeuer), der Angreifer für die Seite des Ziels (Feuerschild), die Opfer
## einer Flächenwirkung für ihre Gegenseite (DamageAll kann die eigene der Quelle treffen).
func _verluste_aus_schlag(att: Stapel, def: Stapel, tot: int, ereignisse: Array) -> void:
	tote_buchen(def, tot, att.seite)
	for ev in ereignisse:
		match str(ev.get("art", "")):
			"toedlich", "extra_tote", "hoellenfeuer", "nebenschaden": tote_buchen(def, int(ev.get("getoetet", 0)), att.seite)
			"feuerschild", "rueckschaden": tote_buchen(att, int(ev.get("getoetet", 0)), def.seite)
			"flaeche":
				for t in ev.treffer: tote_buchen(t.stapel, int(t.get("getoetet", 0)), 1 - int(t.stapel.seite))


## K-910: Die Entscheidung eines Stapels ausführen -- eine Funktion für `ausspielen` und die Szene
## (`combat.gd _wahl_ausfuehren`); bis K-910 stand die Verteilung zweimal da und lief auseinander (misslungene
## Herbeirufung, Verteidigen ohne Blutrage, Kreaturzauber ohne Wirkung). „auto“, „rune“ und „rueckzug“ behandeln die
## Aufrufer. Mit `ablauf_an` legt sie die Schritte ab, die die Szene zeigt: "weg" (der eigene Weg), die Schläge (K-870),
## "faehigkeit", "kreaturzauber", "gating", "bauwerk", "wechsel", Maschinen und Stock (K-890) und zuletzt "zugende".
## `neu_aufstellen` stellt im Duell 3x3 die neue Armee (die Szene gibt ihre Figuren mit). Liefert {art, offen}: `offen`
## heißt, der Zug geht weiter (eine misslungene Herbeirufung).
func stapel_ausfuehren(s: Stapel, w: Dictionary, rng: RandomNumberGenerator, neu_aufstellen := Callable()) -> Dictionary:
	var art := str(w.get("art", "verteidigen"))
	var z = nach_id.get(str(w.get("ziel", "")))
	# K-890: ein Ziel, das es nicht gibt, heißt Verteidigen
	if art in ["schuss", "nahkampf", "balliste", "zelt"] and z == null: art = "verteidigen"
	var aus := {"art": art, "offen": false}
	match art:
		"maschine":
			_zugende(s, maschinen_zug(s, rng), rng)              # Kriegsmaschinen handeln von selbst (§9)
		"balliste", "zelt":
			_zugende(s, maschinen_zug(s, rng, w), rng)           # K-890: die Wahl des Menschen
		"stock":
			_zugende(s, stock_zug(s, rng), rng)                  # R-010, K-890
		"schuss":
			schiessen(s, z, rng)
			_zugende(s, "normal", rng, true)                     # K-880: mit dem Jäger-Satz (R10)
		"nahkampf":
			var ziel_feld: Vector2i = w.get("feld", s.feld)
			if ziel_feld != s.feld:
				var weg := gehen(s, ziel_feld, rng)
				# K-540: Husarenangriff -- die Feinde am Weg, vor dem Hauptangriff
				if s.anzahl > 0 and s.lebt and s.hat("ABILITY_RIDE_BY_ATTACK"): husarenangriff(s, weg, z, rng)
			if s.lebt and angrenzend(s, z): nahkampf(s, z, rng)       # K-995: eine Falle kann ihn vorher anhalten
			_zugende(s, "normal", rng)
		"bauwerk":
			# K-600: Zermalmender Schlag gegen ein Bauwerk -- hinziehen wie beim Nahkampf, dann zuschlagen
			var ziel_feld4: Vector2i = w.get("feld", s.feld)
			if ziel_feld4 != s.feld: gehen(s, ziel_feld4, rng)
			if s.anzahl > 0 and s.lebt:
				var rb := bauwerk_schlagen(s, str(w.get("ziel", "")))
				_schritt({"art": "bauwerk", "stapel": s, "name": str(w.get("ziel", "")), "ergebnis": rb})
			_zugende(s, "normal", rng)
		"annaehern":
			gehen(s, w.get("feld", s.feld), rng)
			_zugende(s, "normal", rng)
		"faehigkeit":
			# K-190: eine aktivierte Fähigkeit kostet die Aktion wie ein Angriff; nur eine, die der Stapel jetzt einsetzen
			# kann (`einsetzbare`, wie der Spezialknopf der Szene). Beschwörungen bekommen die Kreaturdaten.
			var eintrag: Dictionary = {}
			for e in einsetzbare(s):
				if str(e.id) == str(w.get("id", "")): eintrag = e
			# K-987: Magie verderben auf den feindlichen Helden (Ziel „held“)
			if not eintrag.is_empty() and str(w.get("ziel", "")) == "held":
				var erg_h := magie_verderben_held(s)
				_schritt({"art": "faehigkeit", "stapel": s, "eintrag": eintrag, "ziel": null, "ergebnis": erg_h})
				_zugende(s, "normal" if not erg_h.is_empty() else "defend", rng)
				return aus
			if not eintrag.is_empty():
				var gerufen := str(Dictionary(eintrag.get("wirkung", {})).get("kreatur", ""))
				var erg := faehigkeit_einsetzen(s, str(w.get("id", "")), z, w.get("feld", s.feld), rng,
					kreaturen.get(gerufen, {}) if gerufen != "" else {})
				_schritt({"art": "faehigkeit", "stapel": s, "eintrag": eintrag, "ziel": z, "ergebnis": erg})
				# K-996: die Berserkerwut greift als dieselbe Aktion sofort an -- sonst verteidigt der Stapel
				if str(w.get("id", "")) == "ABILITY_BERSERKER_RAGE" and not erg.is_empty():
					_zugende(s, "normal" if _berserker_angriff(s, rng) else "defend", rng)
					return aus
				# K-884 Nr. 1, 3, 10, 13 [Annahme: Port-Strategie]: Einsatz ohne vollen Zugverlust -- halbe Zeitleiste
				if port() and not erg.is_empty() and Rules_Faehigkeiten.PORT_OHNE_ZUGVERLUST.has(str(w.get("id", ""))):
					_zugende(s, "normal", rng)
					if s.lebt and s.comb != null and atb != null:
						atb.set_atb(s.comb, maxf(float(s.comb.atb), Rules_Faehigkeiten.PORT_HALBE_LEISTE))
					return aus
			_zugende(s, "normal", rng)
		"kreaturzauber":
			# K-640: ein Kreaturzauber kostet die Aktion wie ein Angriff [Annahme]; ging er nicht, verteidigt der Stapel.
			var kz := kreaturzauber_wirken(s, str(w.get("zauber", "")), z, w.get("feld", s.feld), rng)
			_schritt({"art": "kreaturzauber", "stapel": s, "zauber": str(w.get("zauber", "")), "ziel": z, "ergebnis": kz})
			if kz.is_empty():
				_zugende(s, "defend", rng)
			else:
				zauber_toten_buchen(kz)
				if s.lebt and s.anzahl <= 0: gefallen(s)        # Manastoß
				if s.lebt: _zugende(s, "normal", rng)
				else:
					# K-943: Auch der Gefallene beendet seinen Zug mit einem Schritt -- nur aus ihm ruft die Szene den
					# nächsten Zug (combat.gd._zugende_zeigen); ohne ihn stand der Kampf. Kein `aktion_beenden`: ein Toter
					# bekommt weder Graben noch Moral noch Leiste.
					_schritt({"art": "zugende", "stapel": s, "aktion": "normal", "ergebnis": _nach_aktion(s)})   # R-010
		"warten":
			stapel_wartet(s)                                     # K-700: Blutrage
			_zugende(s, "wait", rng)
		"gating":
			# K-560: Herbeirufung aufs gewählte Feld. Sie setzt die ATB des Rufers selbst (CallerStartATB) -- der Zug endet
			# ohne Zugende; misslingt sie, ist er offen.
			var g := gating(s, rng, w.get("feld", Vector2i(-1, -1)))
			_schritt({"art": "gating", "stapel": s, "ergebnis": g})
			if g.is_empty(): aus.offen = true
		"wechsel":
			# I-350: Duell 3x3 -- die Armee räumt das Feld; wer am Zug war, ist mit ihr gegangen (Zug vertan, K-230).
			var platz := int(w.get("platz", -1))
			if wechsel_erlaubt(s.seite, s.seite, platz):
				_schritt({"art": "wechsel", "seite": s.seite, "ergebnis": wechseln(s.seite, platz, kreaturen, neu_aufstellen)})
			else:
				aus.art = "verteidigen"
				stapel_verteidigt(s)
				_zugende(s, "defend", rng)
		_:
			aus.art = "verteidigen"
			stapel_verteidigt(s)                                 # K-700: Blutrage
			_zugende(s, "defend", rng)
	return aus


## K-910: Den eigenen Weg zu `ziel_feld` gehen -- Weg (`pfad`), gelaufene Felder (`laufweite`), Feld, Brennende Erde,
## Feld betreten (Feuerwall, Feuerfalle); den Tod unterwegs bucht der Kern. Mit `ablauf_an` der Schritt "weg" für die
## Figur. Liefert den Weg (der Husar braucht ihn).
func gehen(s: Stapel, ziel_feld: Vector2i, rng: RandomNumberGenerator = null) -> Array:
	var weg: Array = pfad(erreichbar(s), ziel_feld)
	# K-995: Fallenstellen -- eine feindliche Falle auf dem Weg hält den Stapel an oder kürzt ihn
	if not s.fliegt(belagerung != null):
		var fa := _falle_auf_weg(s, weg, rng if rng != null else _falle_rng)
		if not fa.is_empty():
			var ende := int(fa.index)
			match int(fa.ausgang):
				2: ende = maxi(int(fa.index), weg.size() - 1 - 2)
				3: ende = maxi(int(fa.index), weg.size() - 1 - 1)
				4: ende = weg.size() - 1
			weg = weg.slice(0, ende + 1)
			if not weg.is_empty(): ziel_feld = weg[weg.size() - 1]
			_schritt({"art": "falle", "stapel": s, "feld": fa.feld, "ausgang": int(fa.ausgang)})
	s.gelaufene_felder = laufweite(s.feld, weg)                  # K-890
	setzen(s, ziel_feld)
	var brand := brennende_erde(s)                               # R-100
	var feld_ev: Array = feld_betreten(s)                        # R-010
	_schritt({"art": "weg", "stapel": s, "weg": weg, "brand": brand, "feld_ev": feld_ev, "nachher": _stand_von([s])})
	return weg


## K-910: Das Zugende eines Stapels (`aktion_beenden`, K-880) als Schritt "zugende" für die Szene.
func _zugende(s: Stapel, art: String, rng: RandomNumberGenerator, schuss: bool = false) -> Dictionary:
	var e := aktion_beenden(s, art, rng, schuss)
	_schritt({"art": "zugende", "stapel": s, "aktion": art, "ergebnis": e})
	return e


## K-995: Würfel der Fallen, wenn der Aufrufer keinen mitgibt (Szene und Kern gehen durch `gehen`).
var _falle_rng := _feste_saat(995)
static func _feste_saat(n: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = n
	return r

## K-890: Rückzug einer Seite in `ausspielen` ({seite, weise: Rules_Flucht.FLUCHT | KAPITULATION}), {} = keiner. Ihn
## entscheidet ein Mensch in der Szene (der Kern spielt ihn aus deren Protokoll nach) oder seit I-925 die Kampf-KI einer
## Seite aus `ki_rueckzug` (Rules_KI_Kampf.rueckzug_wahl).
var rueckzug := {}

## I-925: Die Seiten, deren Rückzug die Kampf-KI entscheidet, je Seite {taverne: bool (R-955: eine eigene Stadt mit
## Taverne), gold: int (für das Lösegeld)}. Leer = keine Seite: Tests, Lernumgebung, Proben und der Held eines Menschen
## -- der wählt selbst, auch im Schnellkampf. Setzen: die Szene für Seiten ohne Menschen (`combat.gd`), der Schnellkampf
## über `opts.ki_rueckzug`.
var ki_rueckzug := {}


## I-925: Was die Kampf-KI für die Rückzugsfrage dieser Seite braucht -- {} ohne Eintrag in `ki_rueckzug`, ohne Helden
## oder im Duell 3x3 (dort heißt Fliehen Wechseln). Sonst {flucht, kapitulation: Grund ("" = erlaubt; Rules_Flucht mit
## der Taverne aus R-955, den Fesseln, Kapitulation nur vor einem Helden und nur mit Gold fürs Lösegeld), loesegeld,
## gold, helden (wie viele die KI führt), schwierigkeit, eigen, feind: Kampfkraft der Kreaturen beider Seiten
## (Rules_KI_Kampf.kampfkraft, ohne Kriegsmaschinen), eigene_lp: Lebenspunkte der eigenen Kreaturen, feind_schaden:
## was die Feinde in einer Runde anrichten (Mittelschaden × Angriff/Verteidigung, R159 Schritt 7), xp und artefaktwert
## des Helden (Billig-Sperre, Schritt 6), sofort: die Sofortflucht vor einer unbezwingbaren Mauer (Schritt 5)}.
func rueckzug_lage(seite: int) -> Dictionary:
	var rz = ki_rueckzug.get(seite)
	if not (rz is Dictionary) or helden.get(seite) == null or ist_dreier(seite): return {}
	var taverne := bool((rz as Dictionary).get("taverne", true))
	var armee: Array = []
	var alle: Array = []
	for o in lebende():
		if o.ist_maschine: continue
		alle.append(ki_stapel(o))
		if o.seite == seite and not o.ist_phantom and not o.gerufen and o.herkunft != "wachposten":
			armee.append({"key": o.key, "count": o.anzahl})
	var preis := Rules_Flucht.loesegeld(armee, kreaturen, helden[seite])
	var gold := int((rz as Dictionary).get("gold", 0))
	var grund_k := Rules_Flucht.kapitulation_grund(helden[seite], helden.get(1 - seite), taverne)
	var grund_sperre := grund_k   # die Sperre selbst (Seite+0xf0(0,1)), ohne die Goldfrage -- Rules_KI_Kampf.rueckzug_wahl Schritt 6 (R159, R-998)
	if grund_k == "" and gold < preis: grund_k = "Nicht genug Gold (%d nötig)" % preis
	# R159 Schritt 7: eigene Lebenspunkte gegen den Schaden der Feindrunde
	var eigene_lp := 0
	var verteidigung := 0.0
	var gewicht := 0.0
	var fliegt_oder_schiesst := false
	for d in alle:
		if int(d.seite) != seite: continue
		eigene_lp += Rules_KI_Kampf.gesamt_tp(d)
		var w := float(Rules_KI_Kampf.gesamt_tp(d))
		verteidigung += float(d.verteidigung) * w
		gewicht += w
		if bool(d.flieger) or bool(d.schuetze): fliegt_oder_schiesst = true
	verteidigung = verteidigung / gewicht if gewicht > 0.0 else 0.0
	var feind_schaden := 0.0
	for d in alle:
		if int(d.seite) == seite: continue
		var diff := float(d.angriff) - verteidigung
		# Faktor wie Konst::f_00bb8800/FUN_00d73bd0: 1 + DamageIncrease*d bzw. 1/(1 - DamageDecrease*d), ohne Kappung
		# [Exe: Konst::f_00bb8800, FUN_00d73bd0; bestaetigt: Emulation (r159_rueckzug Teil B, 1848 Faelle, R-998)]
		var faktor := 1.0 + Rules_Damage.ATTACK_BONUS_PER_POINT * diff if diff >= 0.0 else 1.0 / (1.0 - Rules_Damage.DEFENCE_REDUCTION_PER_POINT * diff)
		feind_schaden += float(d.anzahl) * (float(d.min_schaden) + float(d.max_schaden)) / 2.0 * faktor
	# R159 Schritt 6: Wert der Artefakte (Klassenwerte ValueOfMinor/Major/Relic) und Erfahrung des Helden
	var hs := Rules_Held.von(helden[seite])
	var artwert := 0.0
	for id in hs.artefakte_lesen().values():
		if id != null and str(id) != "": artwert += Rules_KI_Wert.artefakt_wert(str(id))
	for id in hs.rucksack_lesen():
		artwert += Rules_KI_Wert.artefakt_wert(str(id))
	# R159 Schritt 5: Sofortflucht -- Belagerung ohne Bresche, und der Angreifer hat weder Katapult noch Flieger,
	# Schützen oder Schadenszauberer [Exe: Kampf::f_00bb7eb0; Deutung der Bresche: ein Mauerabschnitt oder das Tor zerstört]
	var sofort := false
	if belagerung != null and seite == 0 and not fliegt_oder_schiesst and katapult_held == null:
		var bresche := false
		for n in belagerung.tp.keys():
			if (str(n).begins_with("WALL_") or str(n) == "GATE") and belagerung.zerstoert(str(n)): bresche = true
		var zauberer := false
		for sp in hs.spells:
			if str(Rules_Magic.spell(str(sp)).get("kind", "")) == "damage": zauberer = true
		sofort = not bresche and not zauberer
	return {"flucht": Rules_Flucht.flucht_grund(helden[seite], helden.get(1 - seite), taverne), "kapitulation": grund_k, "kapitulation_sperre": grund_sperre,
		"loesegeld": preis, "gold": gold, "helden": int((rz as Dictionary).get("helden", 1)),
		"schwierigkeit": str((rz as Dictionary).get("schwierigkeit", "normal")), "angreifer": seite == 0,
		"eigen": Rules_KI_Kampf.kampfkraft(alle, seite), "feind": Rules_KI_Kampf.kampfkraft(alle, 1 - seite),
		"eigene_lp": eigene_lp, "feind_schaden": feind_schaden, "xp": hs.xp, "artefaktwert": artwert, "sofort": sofort}


## K-890: Spur zum Abgleich von Szene und Kern. Ist sie ein Array, legt jeder Zug {akteur, rng, zeit} ab, sobald die Leiste
## ihn gewählt hat -- in `ausspielen` und in `combat.gd._next_turn` an derselben Stelle. Weicht ein Nachspiel ab, zeigt der
## erste ungleiche Eintrag den Zug, in dem es geschah (Rules_KI_Schnellkampf.wiedergeben nimmt eine Spur mit).
var spur = null


func spur_zug(akteur: String, rng: RandomNumberGenerator) -> void:
	if not (spur is Array): return
	var stand: Array = stapel.map(func(o): return "%s:%d/%d@%d,%d" % [o.id, o.anzahl, o.tp_spitze, o.feld.x, o.feld.y])
	(spur as Array).append({"akteur": akteur, "rng": rng.state, "zeit": atb.time if atb != null else 0.0, "stand": ";".join(stand)})


## K-890: Die Wahl eines Stapels in `ausspielen`, wie die Szene sie trifft. Maschinen und der Insektenstock handeln selbst
## ({art: "maschine" | "stock"}); lenkt ein Mensch die Maschine, steht seine Wahl im Protokoll der Szene (balliste, zelt,
## auch warten, verteidigen, rueckzug). Ein Rasender greift die nächste Einheit an (`raserei_wahl`), sonst fragt der
## Entscheider. „auto“ (der Knopf „Automatischer Kampf“ mitten im Zug) und eine Rune lassen den Zug offen: Es folgt die
## nächste Wahl desselben Stapels -- nach „auto“ die der KI, bei einer Maschine die des Kerns.
func _stapel_wahl(s: Stapel, entscheider: Callable, rng: RandomNumberGenerator) -> Dictionary:
	if s.ist_stock: return {"art": "stock"}
	var rasend: bool = Rules_Effects.has(s.effekte, "Berserk")
	var quelle := func() -> Dictionary: return raserei_wahl(s) if rasend else entscheider.call(lage(s))
	if s.ist_maschine:
		if wiedergabe == null or wiedergabe.naechster_akteur() != str(s.id): return {"art": "maschine"}
		quelle = func() -> Dictionary: return {"art": "maschine"}
	var w: Dictionary = _entscheidung(str(s.id), rng, quelle)
	while str(w.get("art", "")) in ["auto", "rune"]:
		if str(w.art) == "rune":
			# U-917: seit der Runenleiste trägt die Wahl die Rune; Protokolle davor haben keine und nehmen die erste freie
			if str(w.get("rune", "")) != "": rune_einsetzen_wahl(s, str(w.rune), rng)
			else: rune_einsetzen(s, rng)
		elif s.ist_maschine: return {"art": "maschine"}
		w = _entscheidung(str(s.id), rng, quelle)
	return w


## K-890: Die Aufstellung der Taktikphase aus dem Protokoll der Szene („taktik:<seite>“, {felder: {Kennung: Feld}}). Wie in
## der Szene (`_taktik_starten`, `_wiedergabe_taktik`) wird die Leiste vorher gewürfelt. Liefert, ob sie schon läuft.
func taktik_nachspielen(rng: RandomNumberGenerator) -> bool:
	if wiedergabe == null: return false
	var gestartet := false
	for seite in [0, 1]:
		if wiedergabe.naechster_akteur() != "taktik:%d" % seite: continue
		if not gestartet:
			atb.start(true)
			gestartet = true
		var e := Dictionary(_entscheidung("taktik:%d" % seite, rng, Callable()))
		for t in Array(e.get("teilungen", [])):        # K-942: erst teilen, dann stellen
			taktik_teilen_nachspielen(seite, Dictionary(t))
		taktik_aufstellen(seite, Dictionary(e.get("felder", {})))
	return gestartet


## K-942: Spalten, die `seite` in der Taktikphase umstellen darf -- wie `combat.gd _taktik_spalten_fuer`.
func taktik_spalten_seite(seite: int) -> int:
	var h = helden.get(seite)
	var g = helden.get(1 - seite)
	return taktik_spalten(Rules_Kampf.taktik_hat(h), Rules_Kampf.taktik_hat(g), Rules_Kampf.taktik_sperrt(g),
		Rules_Kampf.taktik_sperrt(h))


## K-942: Eine Teilung aus dem Protokoll ({von, neu, anzahl, feld}) nachstellen. Liefert den neuen Stapel oder null.
func taktik_teilen_nachspielen(seite: int, t: Dictionary):
	var q = nach_id.get(str(t.get("von", "")))
	if q == null or q.seite != seite: return null
	var f = t.get("feld", Vector2i(-1, -1))
	var ziel: Vector2i = f if f is Vector2i else Vector2i(int(f[0]), int(f[1]))
	return taktik_teilen(q, ziel, int(t.get("anzahl", 0)), taktik_spalten_seite(seite), str(t.get("neu", "")))


## K-890: Die Truppen einer Seite auf die Felder der Taktikphase stellen ({Kennung: Feld}); wer fehlt, bleibt stehen.
func taktik_aufstellen(seite: int, felder: Dictionary, merken := true) -> void:
	var eigene: Array = stapel.filter(func(o): return o.seite == seite and o.lebt and not o.ist_maschine)
	for o in eigene: freigeben(o)
	for o in eigene:
		if felder.has(str(o.id)):
			o.feld = felder[str(o.id)]
			o.start_feld = o.feld
	for o in eigene: belegen(o)
	# T-960: der Held merkt sich die Aufstellung für den nächsten Kampf (10_kampf §1.2) -- wie `combat.gd _taktik_beenden`
	# (`merken` aus: die KI-Aufstellung des Zusatzes `koeder` bleibt dem Helden nicht im Gedächtnis, K-954)
	if merken and helden.get(seite) is Dictionary: Rules_Held.von(helden[seite]).aufstellung = eigene.map(func(o): return [int(o.feld.x), int(o.feld.y)])


## K-954, Port-Zusatz `koeder`: Die KI stellt ihre 1er-Splitter in der Taktikphase in die vordere erlaubte Spalte, die
## Schützen und der Rest bleiben hinten. Die Spalten gibt `taktik_spalten` (ohne Taktik: zwei; mit dem Gegner-Taktik eine
## -- dann bleibt alles stehen). Je Splitter das freie Feld der vorderen Spalte, das der Mitte der Schützen am nächsten
## liegt. Über `taktik_aufstellen` (ohne Gedächtnis des Helden). Liefert die Zahl der umgestellten Splitter.
func ki_koeder_aufstellen(seite: int) -> int:
	var h = helden.get(seite)
	var gegner = helden.get(1 - seite)
	var frei_sp := taktik_spalten(Rules_Kampf.taktik_hat(h), Rules_Kampf.taktik_hat(gegner),
		Rules_Kampf.taktik_sperrt(h), Rules_Kampf.taktik_sperrt(gegner))
	if frei_sp < 2: return 0
	var eigene: Array = stapel.filter(func(o): return o.seite == seite and o.lebt and not o.ist_maschine)
	var schuetzen: Array = eigene.filter(func(o): return o.ist_schuetze())
	if schuetzen.is_empty(): return 0
	var mitte := 0.0
	for o in schuetzen: mitte += float(o.feld.y)
	mitte /= float(schuetzen.size())
	var felder := {}
	var belegt := {}
	for o in eigene:
		if o.anzahl == 1 and not o.ist_schuetze() and o.groesse == 1:
			var ziele: Array = taktik_ankerspalten(seite, frei_sp, 1)
			var x: int = int(ziele[1])
			var beste := Vector2i(-1, -1)
			var abst := INF
			for y in range(zeilen):
				var f := Vector2i(x, y)
				if belegt.has(f) or not taktik_erlaubt(o, f, frei_sp): continue
				var a := absf(float(y) - mitte)
				if a < abst:
					abst = a
					beste = f
			if beste.x >= 0:
				felder[str(o.id)] = beste
				belegt[beste] = true
	if felder.is_empty(): return 0
	taktik_aufstellen(seite, felder, false)
	return felder.size()


## K-890: Eine Rune wirken (Festung): die erste freigeschaltete, die noch geht. Seit U-917 wählt der Mensch die Rune auf der
## Runenleiste (`rune_einsetzen_wahl`); diese Fassung bleibt für Protokolle davor (Wahl `{"art": "rune"}` ohne Kennung) und
## für Proben. Liefert das Ergebnis von `rune_wirken` oder {}.
func rune_einsetzen(s: Stapel, rng: RandomNumberGenerator) -> Dictionary:
	for rid in Rules_Rassen.runen(helden.get(s.seite)):
		var w := rune_einsetzen_wahl(s, str(rid), rng)
		if not w.is_empty(): return w
	return {}


## U-917: Genau diese Rune wirken -- der Klick auf der Runenleiste. Wirkt `rune_wirken` und bucht die Kosten (T-960:
## `runen_kosten` im Ergebnis, `runen_kosten_seite` für die Karte, `runen_vorrat` für die nächste Rune). Liefert das
## Ergebnis von `rune_wirken` mit den gebuchten `kosten`, oder {}, wenn die Rune nicht frei oder nicht bezahlbar ist.
func rune_einsetzen_wahl(s: Stapel, rune_id: String, rng: RandomNumberGenerator = null) -> Dictionary:
	if rune_gesperrt(s, rune_id) or not rune_bezahlbar(s, rune_id): return {}
	var kosten: Dictionary = rune_einsatz_kosten(s, rune_id)       # vor dem Wirken: der Zähler der Einsätze steigt darin
	var zweiter: bool = s.runen_benutzt.count(rune_id) > 0
	# K-912: Feine Rune -- mit der Chance von `rune_gratis_chance` wird der Einsatz billiger: der erste kostet nichts, der zweite
	# (Große Rune) zwei statt drei Einheiten je Rohstoff. Gewürfelt wird mit dem Zufallsgeber des Kampfes (nur mit der Fähigkeit:
	# ohne sie bleibt die Reihe der Würfe wie vor K-912).
	var fein := false
	if rng != null and not kosten.is_empty():
		var chance := Rules_Rassen.rune_gratis_chance(helden.get(s.seite))
		if chance > 0.0: fein = rng.randf() < chance
	if fein: kosten = Rules_Rassen.rune_kosten_fein(helden.get(s.seite), rune_id, zweiter)
	var w := rune_wirken(s, rune_id, rng)
	if w.is_empty(): return {}
	s.rune_im_zug = true                                           # K-912: eine Rune je Zug und Stapel
	w["fein"] = fein
	for res in kosten:
		var n := int(kosten[res])
		runen_kosten[res] = int(runen_kosten.get(res, 0)) + n
		var je: Dictionary = runen_kosten_seite.get(s.seite, {})
		je[res] = int(je.get(res, 0)) + n
		runen_kosten_seite[s.seite] = je
		var vorrat = runen_vorrat.get(s.seite)
		if vorrat is Dictionary: (vorrat as Dictionary)[res] = maxi(0, int((vorrat as Dictionary).get(res, 0)) - n)
	w["kosten"] = kosten
	return w


## R10 (K-320): der Jaeger-Satz hebt den ATB des Schuetzen nach dem Schuss. Der Prozentwert
## steht in den Spieldaten (`archers_dream`, zwei Teile: `shooter_atb_loss_pct` -30)
## `[Daten: data/artifacts.json]` -- dieselbe 30, die der Befund in der EXE liest.
## Gelesen wird er **direkt** am Helden: `Rules_Modifiers.hero_effective` fuehrt diesen
## Schluessel nicht weiter (dort steht eine feste Liste, siehe den R-110-Hinweis in
## `rules/artifacts.gd`), und `rules/modifiers.gd` gehoert R-260.
func _schuetzen_atb_opts(s: Stapel) -> Dictionary:
	var h = held_von(s)
	if h == null: return {}
	var pct := -float(Rules_Artifacts.modifiers(h).get("shooter_atb_loss_pct", 0))
	if pct <= 0.0: return {}
	return {"schuss": true, "schuetzen_atb_verlust_pct": pct}


## R31 (R-260): Meister der Stuerme kuerzt den Zeitleistenfortschritt des Ziels **relativ**
## um 30 % (`neu = alt - alt*0,3`), Meister des Eises nimmt denselben Anteil -- die Einheit
## der 0,3 sagt der Code beim Eis nicht, das ist die `[Annahme]` des Befunds. Beide gelten
## nur fuer Schadenszauber (siehe `Rules_Magic.MEISTER_ELEMENT`), und `frozen` bleibt
## ungesetzt, weil nichts es aufhebt.
func _meister_wirkung(s: Stapel, sp: Dictionary, h, t: Dictionary) -> void:
	if h == null or atb == null or s.comb == null: return
	if str(sp.get("kind", "")) != "damage": return
	var art := str(Rules_Magic.MEISTER_ELEMENT.get(str(sp.get("element", "NONE")), ""))
	if art == "": return
	var perk := Rules_Magic.MEISTER_STUERME_PERK if art == "stuerme" else Rules_Magic.MEISTER_EIS_PERK
	var anteil := Rules_Magic.MEISTER_STUERME_ATB if art == "stuerme" else Rules_Magic.MEISTER_EIS_ATB
	if not Rules_Skills.has_perk(h, perk): return
	var alt: float = s.comb.atb
	atb.set_atb(s.comb, alt - alt * anteil)
	t["meister"] = art
	t["meister_atb"] = alt - float(s.comb.atb)
	# K-780: Eingefroren ist im Original eine sichtbare negative Wirkung -- die Tafel des Harpunierers wechselt mit dem
	# Einschlag des Eisblitzes von grün auf violett (Jhora mit Meister des Eises, Serie serie_090747, 5,18 s) und bleibt
	# es bis zum Ende der Aufnahme (8,0 s) [Messung am Original]. Ein Merker ohne Werte, damit die Tafel die Lage zeigt;
	# Dauer bis etwa zum nächsten eigenen Zug [Annahme]. Der Sturm hinterlässt nichts: nach dem Blitzstrahl blieb die
	# Tafel grün (serie_081930).
	if art == "eis":
		Rules_Effects.add(s.effekte, Rules_Effects.make("MasterOfIce", "Eingefroren", 1.0, false, {}, 1, Rules_Held.von(h).level))
		t["eingefroren"] = true


## Tschebyschow-Abstand zweier Felder.
func abstand_felder(a: Vector2i, b: Vector2i) -> int:
	return maxi(absi(a.x - b.x), absi(a.y - b.y))


## Ergebnis eines ausgespielten Kampfes.
func ergebnis(aktionen: int, abgebrochen: bool = false) -> Dictionary:
	var ueberlebende := {0: [], 1: []}
	var verluste := {0: [], 1: []}
	var wert := {0: 0.0, 1: 0.0}
	for s in stapel:
		if s.ist_maschine: continue        # keine Truppe -- steht in `maschinen`
		# K-840: wie die Kampfszene (combat.gd, Ergebnis) -- Phantome, Herbeigerufene (K-060) und Wachposten (K-130)
		# kehren nicht in die Armee zurück. Vorher bekam die KI nach einem Schnellkampf mit Herbeirufung einen achten
		# Armeeplatz (probe_partie, Tag 54).
		if s.ist_phantom or s.gerufen or s.herkunft == "wachposten": continue
		if s.anzahl > 0:
			var ue := {"key": s.key, "count": s.anzahl, "herkunft": s.herkunft}
			if s.miniartefakt != null: ue["miniartefakt"] = s.miniartefakt    # K-998
			ueberlebende[s.seite].append(ue)
			wert[s.seite] += float(s.daten.get("Power", 0)) * s.anzahl
		var gefallene: int = s.start_anzahl - s.anzahl
		if gefallene > 0: verluste[s.seite].append({"key": s.key, "count": gefallene})
	return {"sieger": sieger(), "aktionen": aktionen, "abgebrochen": abgebrochen,
		"ueberlebende": ueberlebende, "verluste": verluste, "wert": wert,
		"maschinen": maschinen_stand()}


## Stand der Kriegsmaschinen je Seite: {seite: {kennung: steht noch}}. Daraus
## macht Rules_Kriegsmaschinen.nach_kampf den Besitz des Helden.
func maschinen_stand() -> Dictionary:
	var out := {0: {}, 1: {}}
	for s in stapel:
		if s.ist_maschine: out[s.seite][s.maschine] = s.lebt and s.anzahl > 0
	return out


# ============================================================ Zauber (K-110)
## Zauber gehören in den Kern wie Schlag und Vergeltung: Zielwahl, Manakosten, Widerstand und
## Wirkung je Wirkungsart stehen hier und sind kopflos prüfbar. Der Darsteller (combat.gd) ruft
## **zwei** Schritte, weil seine Inszenierung dazwischen liegt: `zauber_beginnen` bucht das Mana
## und bestimmt die Ziele (die er für Drehung und Projektil braucht), `zauber_anwenden` würfelt
## Widerstand und wendet die Wirkung an. Ohne Inszenierung nimmt man `zauber_wirken`.
##
## Der Kern rechnet Trefferpunkte, Effekte und ATB, bucht aber keinen Tod (§13.1 der
## Stolpersteine): der Darsteller ruft `gefallen` nach der Sterbeanimation, der kopflose Lauf
## `zauber_toten_buchen`. Die Reihenfolge der Zufallszahlen ist die des Darstellers vor dem
## Umbau: Manakosten (Chaotische Zauber), dann je Ziel der Widerstandswurf; die Inszenierung
## würfelt nicht.

## Wochenfaktor auf Zauberschaden (Kampfwochen); WATER zählt in Rules_Weeks als ice.
func zauberschaden_mult(sp: Dictionary) -> float:
	if woche == "": return 1.0
	var el := str(sp.get("element", "NONE")).to_lower()
	if el == "water": el = "ice"
	return Rules_Weeks.zauberschaden_mult(woche, el)


## Arkane Aufladung (HERO_SKILL_EMPOWERED_SPELLS, R-998): die aufgeladene Fassung eines Zerstörungszaubers macht das
## 1,5-fache -- das Original kürzt den Rohwert, multipliziert mit 1,5f und kürzt erneut
## [Exe: Konst::f_00b7ce70 0x00b7ce70 (Konstante 0xf533e4 = 1,5f); bestätigt: Emulation (r17_zauberschaden, 912 Fälle, R-998)].
## Wann das Spiel die aufgeladene Fassung wählt (Kennzeichen aus FUN_00ad44b0), ist nicht belegt; der Port wirkt mit der
## Befähigung jeden Zerstörungszauber aufgeladen, so wie Rules_Magic.mana_cost_for die doppelten Kosten immer bucht.
const AUFLADUNG_SCHADEN_MULT := 1.5


## Rohschaden eines Schadenszaubers wie Konst::f_00b7ce70: Magic.damage (gekürzt), aufgeladen × 1,5 und erneut gekürzt.
## Die weiteren Faktoren (Woche, Elementarverstärker, …) folgen beim Aufrufer.
static func zauber_rohschaden(base: String, m: int, p: int, aufgeladen: bool) -> int:
	var roh := Rules_Magic.damage(base, m, p)
	if aufgeladen: roh = int(float(roh) * AUFLADUNG_SCHADEN_MULT)
	return roh


## Wirkt der Held diesen Zauber aufgeladen? Befähigung Arkane Aufladung und ein Zerstörungszauber mit aufgeladener Fassung
## (K-905: ohne Feuerwand) -- dieselbe Bedingung wie die doppelten Kosten in Rules_Magic.mana_cost_for.
static func zauber_aufgeladen(h, sp: Dictionary) -> bool:
	if h == null or not Rules_Magic.hat_aufgeladene_fassung(str(sp.get("id", ""))): return false
	return Rules_Held.von(h).talente_lesen().has(Rules_Magic.PERK_ARKANE_AUFLADUNG)


## Zielstapel eines Zaubers: Einzelziel, Fläche um `feld`, „alle" (area=all) oder Massenzauber
## (alle eigenen bzw. feindlichen Stapel); Flächen treffen auch eigene Stapel. Kettenblitz trifft
## bis zu vier -- die dem Hauptziel nächsten, auch eigene (30_magie §2).
func zauber_ziele(seite: int, id: String, ziel, feld: Vector2i) -> Array:
	var sp := Rules_Magic.spell(id)
	var out := []
	if bool(sp.get("mass", false)) or Rules_Magic.hits_all(id):
		for s in stapel:
			if s.lebt and not s.abwesend() and Rules_Magic.valid_target(id, seite, s.seite): out.append(s)   # K-963
	elif Rules_Magic.is_area(id):
		for c in Rules_Magic.area_cells(id, feld):
			var o = besetzt.get(c)
			if o != null and o.lebt and not out.has(o): out.append(o)
	elif ziel != null:
		out.append(ziel)
		if str(sp.get("base", id)) == "Chain_Lightning_Hit":
			var andere: Array = stapel.filter(func(o): return o.lebt and o != ziel and not o.abwesend())   # K-963
			andere.sort_custom(func(a, b): return abstand(ziel, a) < abstand(ziel, b))
			for o in andere.slice(0, 3): out.append(o)
	return out


## K-540: Steht ein Erzmagier (Energiekanal) lebend in der Armee dieser Seite, kosten die Zauber ihres Helden weniger.
func energiekanal(seite: int) -> bool:
	if not Rules_Faehigkeiten.AKTIV: return false
	for s in stapel:
		if s.lebt and s.seite == seite and not s.gerufen and not s.ist_phantom and s.hat("ABILITY_ENERGY_CHANNEL"): return true
	return false


## K-540: Mehrschaden einer Verwundbarkeitsaura -- der Gargoyle selbst oder ein angrenzender Stapel (beider Seiten) mit
## der Aura dieses Elements: ×1,5 [Daten]. Mehrere Gargoyles verstärken nicht weiter [Annahme].
func verwundbarkeitsaura_mult(s: Stapel, element: String) -> float:
	if not Rules_Faehigkeiten.AKTIV: return 1.0
	for ab in Rules_Faehigkeiten.VERWUNDBARKEITSAUREN:
		if str(Rules_Faehigkeiten.VERWUNDBARKEITSAUREN[ab]) != element: continue
		if s.hat(ab): return Rules_Faehigkeiten.VERWUNDBARKEITSAURA_MULT
		for o in stapel:
			if o != s and o.lebt and o.hat(ab) and angrenzend(s, o): return Rules_Faehigkeiten.VERWUNDBARKEITSAURA_MULT
	return 1.0


## Schritt 1: Mana abbuchen und Ziele bestimmen. `ziel` ist ein Stapel oder null, `feld` das
## Zielfeld für Flächenzauber. Liefert den Zauberstand, den `zauber_anwenden` fortführt.
func zauber_beginnen(seite: int, id: String, ziel, feld: Vector2i, rng: RandomNumberGenerator, nachwirken: bool = false) -> Dictionary:
	var h = helden[seite]
	var sp := Rules_Magic.spell(id)
	var gegner = helden[1 - seite]
	var schule := str(sp.get("school", ""))
	# K-970: ein Belagerungszauber ohne Belagerung wird nicht angenommen -- kein Mana, keine Wirkung, keine Ziele.
	var abgelehnt := zauber_ort_grund(id)
	if abgelehnt != "":
		return {"id": id, "seite": seite, "basis": str(sp.get("base", id)), "kosten": 0, "mana": Rules_Held.von(h).mana,
			"abgelehnt": true, "grund": abgelehnt, "meisterschaft": Rules_Magic.wirk_meisterschaft(h, schule, gegner),
			"zauberkraft": Rules_Magic.spellpower(h, id, gegner, [], held_zusatzkraft(seite)), "ziele": [], "feld": feld, "atb_art": Rules_Magic.atb_kind(id),
			"zauberei": Rules_Magic.sorcery(h), "treffer": [], "getroffen": false}
	var kosten := Rules_Magic.mana_cost_for(h, id, woche, rng, gegner, energiekanal(seite))   # R-100, K-540
	Rules_Held.von(h).mana = Rules_Held.von(h).mana - kosten
	# R-815: Wirbelndes Nichts -- der gegnerische Träger bekommt die Hälfte des verbrauchten Manas [Exe: Kampf::f_00b75eb0; R132]
	if gegner is Dictionary and Rules_Artifacts.traegt(gegner, "TWISTING_NEITHER") and kosten > 1:
		Rules_Held.von(gegner).mana = Rules_Held.von(gegner).mana + kosten / 2
	# K-999: Gegenzauber des Gegners -- der Zauber verpufft, der Zug des Helden ist vorbei (nicht beim Nachwirken des Mals)
	if not nachwirken and _gegenzauber(seite, kosten):
		return {"id": id, "seite": seite, "basis": str(sp.get("base", id)), "kosten": kosten, "mana": Rules_Held.von(h).mana,
			"gekontert": true, "grund": "", "meisterschaft": Rules_Magic.wirk_meisterschaft(h, schule, gegner),
			"zauberkraft": Rules_Magic.spellpower(h, id, gegner, [], held_zusatzkraft(seite)), "ziele": [], "feld": feld, "atb_art": Rules_Magic.atb_kind(id),
			"zauberei": Rules_Magic.sorcery(h), "treffer": [], "getroffen": false}
	var d := {"id": id, "seite": seite, "basis": str(sp.get("base", id)), "kosten": kosten,
		"mana": Rules_Held.von(h).mana, "meisterschaft": Rules_Magic.wirk_meisterschaft(h, schule, gegner),   # R-100: Verderben
		"verzoegerung": Rules_Skills.verderben_verzoegerung(gegner, schule),                      # R-100: Verzögern, Ablenken
		"zauberkraft": Rules_Magic.spellpower(h, id, helden[1 - seite], [], held_zusatzkraft(seite)),   # K-994, S-670
		"ziele": zauber_ziele(seite, id, ziel, feld),
		"feld": feld,                                                                              # R-010: Zielfeld für Feldzauber
		"atb_art": Rules_Magic.atb_kind(id), "zauberei": Rules_Magic.sorcery(h),
		"treffer": [], "getroffen": false,
		# R-560: die gerufene Kreatur einmal hier gezogen -- die Szene zeigt ihren Erscheinungseffekt vor der Wirkung
		"beschwoerung": beschwoerung_kreatur(id, gelaende, h, rng)}
	if not nachwirken: _held_verderben_anwenden(seite, id, d, rng)          # K-987
	return d


## K-987: Magie verderben am Helden -- sein Zauber würfelt 10/40/40/10 wie der einer Kreatur; Zielstärke = Heldenstufe +
## Zauberstufe [Exe: FUN_00d62c90 Heldenzweig 0xd62d61, CCombatHero slot 0x23c, FUN_00ad4b70; R125; bestätigt: Emulation (r120_todesberuehrung, 2000 Fälle, Portfunktion im Test gerufen, R-993) für N_Ziel = Heldenstufe + FUN_00ad4b70; dass das die Zauberstufe ist (Spell +0x84), bleibt Deutung]. Danach ist
## das Mal gelöst. Verpufft: wie ein Gegenzauber (`gekontert`), mit `verdorben` = 1.
func _held_verderben_anwenden(seite: int, id: String, d: Dictionary, rng: RandomNumberGenerator) -> void:
	var liste: Array = Array(held_verdorben.get(seite, [])).filter(func(i): return nach_id.get(i) != null and nach_id[i].lebt)
	if liste.is_empty() or helden[seite] == null: return
	var h = helden[seite]
	var n_g := 0
	for i in liste: n_g += wochen(nach_id[i])
	var n_z := Rules_Held.von(h).level + int(Rules_Magic.spell(id).get("level", 1))
	var verd := goblin_wurf(VERDERBEN_TABELLE, n_z, n_g, rng)
	held_verdorben[seite] = []
	d["verdorben"] = verd
	match verd:
		1:
			d["gekontert"] = true
			d.ziele = []
		2: d.zauberkraft = int(float(d.zauberkraft) * 0.5)
		3:
			Rules_Held.von(h).mana = maxi(0, Rules_Held.von(h).mana - int(d.kosten))
			d.mana = Rules_Held.von(h).mana
		4:
			var einzel := str(Rules_Magic.spell(id).get("target", "")) == "HOSTILE" and Array(d.ziele).size() == 1 and not bool(Rules_Magic.spell(id).get("mass", false)) and not Rules_Magic.is_area(id) and not Rules_Magic.hits_all(id)
			for i in liste:
				var g = nach_id[i]
				if g.comb != null and atb != null: atb.set_atb(g.comb, 0.0)
				if einzel and not Array(d.ziele).has(g): d.ziele.append(g)


## K-987: Magie verderben auf den feindlichen Helden -- nicht gegen einen Helden mit Blutrage (HERO_SKILL_DEMONIC_RAGE)
## [Exe: Kampf::f_00b817f0 Fall 0x146, „COMBAT_CANT_CAST_SPELL_IMMUNITY“; R125; bestätigt: Emulation (r125_magie_verderben, 5150 Fälle, R-993) nur die Blutrage-Ablehnung des Helden; die Seitenbedingung (1 - s.seite) prüft Fall 0x146 nicht, unbestätigt]. Liefert das Ergebnis wie
## `faehigkeit_einsetzen` oder {}.
func magie_verderben_held(s: Stapel) -> Dictionary:
	if s == null or not s.lebt or not s.hat("ABILITY_DEFILE_MAGIC"): return {}
	var seite := 1 - s.seite
	var h = helden.get(seite)
	if h == null or Rules_Skills.mastery(h, "HERO_SKILL_DEMONIC_RAGE") > 0: return {}
	if not Array(held_verdorben[seite]).has(s.id): held_verdorben[seite].append(s.id)
	return {"art": "faehigkeit", "id": "ABILITY_DEFILE_MAGIC", "name": Rules_Faehigkeiten.aktiviert_name("ABILITY_DEFILE_MAGIC"),
		"aktion": "normal", "ereignisse": [{"art": "magie_verderben_held", "seite": seite, "name": "ABILITY_DEFILE_MAGIC"}]}


## K-987: Kann dieser Stapel den feindlichen Helden verderben?
func held_verderbbar(s: Stapel) -> bool:
	if s == null or not s.hat("ABILITY_DEFILE_MAGIC"): return false
	var h = helden.get(1 - s.seite)
	return h != null and Rules_Skills.mastery(h, "HERO_SKILL_DEMONIC_RAGE") <= 0


## Schritt 2: je Ziel Immunität, Widerstand (nur Feinde), Wirkung nach Wirkungsart. Jeder Eintrag
## in `treffer` trägt `stapel` und `art`: immun (grund) · widerstanden · schaden (schaden, getoetet,
## schutz, atb_verschiebung) · effekt (effekt, ergebnis) · heilung (geheilt, erweckt) · phantom
## (phantom, grund) · reinigung (chance, gelungen, entfernt). `getroffen` sagt, ob irgendein Ziel
## die Wirkung bekam.
func zauber_anwenden(z: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	if bool(z.get("abgelehnt", false)): return z                 # K-970: nicht angenommen, nichts geschieht
	if bool(z.get("gekontert", false)): return z                 # K-999: Gegenzauber
	var seite := int(z.seite)
	# K-640: wirkt eine Kreatur (`z.zaubernder`), zaehlt kein Held -- weder Spezialisierung noch Befaehigungen noch
	# Zwingende Magie [Annahme: keine Quelle sagt, dass sie auf Kreaturzauber wirken; ausser Veredeltes Mana und
	# Manastoss, die ausdruecklich Kreaturzauber nennen und in `kreaturzauber_kosten`/`kreaturzauber_anwenden` stehen].
	var h = helden[seite] if z.get("zaubernder") == null else null
	var stufe_wirker := Rules_Held.von(h).level if h != null else int(z.get("stufe_wirker", 1))
	var id := str(z.id)
	var sp := Rules_Magic.spell(id)
	var base := str(z.basis)
	var m := int(z.meisterschaft)
	var p := int(z.zauberkraft)
	var spez := Rules_Held.von(h).specialization if h != null else ""     # R-130
	var stufe_h := Rules_Held.von(h).level if h != null else 1
	# R-010: Zauber ohne Ziel-Stapel -- Feldzauber, Beschwörungen (außer Phantom) und Erdbeben.
	if str(sp.get("kind", "")) == "summon" and base != "Phantom":
		_feldzauber(z, seite, base, m, p, h, rng)
		return z
	if base == "Earthquake":
		_erdbeben(z, m, p, rng)
		return z
	var ziele: Array = _magischer_spiegel(seite, sp, z.ziele, rng, z)   # R-100 (R22)
	for s in ziele:
		var t := {"stapel": s, "art": ""}
		# Magische Immunität (R-010): immun gegen alle Zauber bis zum Kreis des Effekts [Daten: 30_magie §1.6].
		if Rules_Effects.mod(s.effekte, "antimagic_level") >= float(int(sp.get("level", 1))) and base != "AntiMagic":
			t.art = "immun"; t.grund = "Magische Immunität"
			z.treffer.append(t); continue
		var fae_z: Array = s.faehigkeiten
		# R-815: Schal des großen Lichs -- die Feinde des Trägers verlieren die Immunität gegen Gedankenkontrolle (auch die der
		# Untoten, Maschinen, Elementare) [Exe: Kampf::f_00b6e300; R132]
		if base in ["Berserk", "Hypnotize"] and h != null and s.seite != seite and Rules_Artifacts.traegt(h, "SHAWL_OF_GREAT_LICH"):
			fae_z = fae_z.filter(func(a): return not (a in ["ABILITY_IMMUNITY_TO_MIND_CONTROL", "ABILITY_UNDEAD", "ABILITY_MECHANICAL", "ABILITY_ELEMENTAL"]))
		var why := Rules_Magic.immunity_reason(id, fae_z)
		# K-985: Hypnose auf Stufe 7 nur mit Meisterschaft Experte [Exe: Regeln::WiderstandChance 0x00b86fd0 Fall 0x14; R128; bestätigt: Emulation für Immunitäten 0x11/0x13/0x99/0xab und Stufe/Meisterschaft (r128_hypnose_teleport, 216 Fälle, R-993); Nichtlebenden-Sperre nicht im Widerstand, Ort unbestätigt]
		if why == "" and base == "Hypnotize" and m < 3 and int(s.wert("CreatureTier")) >= 7: why = "Stufe 7 nur mit Experte"
		if why == "" and base == "Hypnotize" and Rules_Effects.has(s.effekte, VERFUEHRT): why = "verführt"      # K-976 (R128)
		if why != "":
			# Unwiderstehliche Magie (Dungeon, K-060): gegen magiegeschützte Ziele kommt ein
			# Anteil des Schadens trotzdem an (20/40/50/75 %); bei anderen Wirkungen bleibt es
			# bei der Immunität [Daten-Text §4.4; Exe: Regeln::WiderstandWurf 0x00b7d870; bestätigt: Emulation R-993 NZ2 für immune Ziele -- gelungener Wurf und Teilschutz weichen ab, siehe NZ2].
			# K-907: der Zauberschaden läuft über Kampf::f_00b7d030 (abschneiden, kein +0,5): trunc((1 − r/100) · roh) mit
			# r = trunc((1 − T/100) · 100) [Exe: Kampf::f_00b7d030 0x00b7d030; bestätigt: Emulation (k907_zauberschaden, K-907)].
			var durch: float = Rules_Rassen.magieschutz_anteil(h) if s.seite != seite and h != null else 0.0
			if durch > 0.0 and str(sp.get("kind", "")) == "damage":
				var roh := int(round(zauber_rohschaden(base, m, p, zauber_aufgeladen(h, sp)) * zauberschaden_mult(sp)))   # R-998: Aufladung (R17)
				t.art = "schaden"; t.schutz = 0; t.durchdrungen = true
				t.schaden = Rules_Magic.schaden_nach_schutz(roh, widerstand_prozent(1.0, durch))
				t.getoetet = schaden_anwenden(s, int(t.schaden))
				tote_buchen(s, int(t.getoetet), seite)                      # T-960
				z.getroffen = true
				z.treffer.append(t); continue
			t.art = "immun"; t.grund = why
			z.treffer.append(t); continue
		if s.seite != seite and not _unwiderstehlich(spez, sp) and (Rules_Magic.resisted(id, s.faehigkeiten, rng, 0.0, held_von(s), wurfmodus) \
				or _ewiges_licht_haelt(s, base, rng)):
			# NZ2 (R-993): Unwiderstehliche Magie wirkt auch nach gelungenem Widerstandswurf -- der widerstandene Anteil
			# A = 1 sinkt auf 1 · (1 − T/100), r = trunc(A · 100), es kommt trunc((1 − r/100) · roh) an (20/40/50/75 %),
			# wie im Immunitätszweig nur bei Schadenszaubern [Exe: Regeln::WiderstandWurf 0x00b7d870; bestätigt: Emulation
			# (nz2_invocation_widerstand, R-993)]. K-907: Zauber runden über Kampf::f_00b7d030 ab (kein +0,5; das +0,5 von
			# Kampf::f_00b7dc10 gilt nur dem Schlagzusatz) [Exe: Kampf::f_00b7d030 0x00b7d030; bestätigt: Emulation
			# (k907_zauberschaden, K-907)]. Auswahl kind == "damage" statt f_00bd0e80 (Störstrahl mit HERO_SPEC_DISRUPTER
			# fehlt) ist Port-Lesart.
			var durch_w: float = Rules_Rassen.magieschutz_anteil(h) if h != null else 0.0
			if durch_w > 0.0 and str(sp.get("kind", "")) == "damage":
				var roh_w := int(round(zauber_rohschaden(base, m, p, zauber_aufgeladen(h, sp)) * zauberschaden_mult(sp)))
				t.art = "schaden"; t.schutz = 0; t.durchdrungen = true
				t.schaden = Rules_Magic.schaden_nach_schutz(roh_w, widerstand_prozent(1.0, durch_w))
				t.getoetet = schaden_anwenden(s, int(t.schaden))
				tote_buchen(s, int(t.getoetet), seite)                      # T-960
				z.getroffen = true
				z.treffer.append(t); continue
			t.art = "widerstanden"
			z.treffer.append(t); continue
		# K-979: die Zornesfaust (als einziger Zauber) kann gegen Körperlose ins Leere gehen [Exe: Konst::f_00b7ea00; R134]
		if base == "MagicFist" and geht_ins_leere(s, rng):
			t.art = "leer"
			z.treffer.append(t); continue
		z.getroffen = true
		match str(sp.get("kind", "")):
			"damage":
				# R-998: Arkane Aufladung ×1,5 auf den gekürzten Rohwert, vor allen weiteren Faktoren [Exe: Konst::f_00b7ce70] (R17)
				var raw := int(round(zauber_rohschaden(base, m, p, zauber_aufgeladen(h, sp)) * zauberschaden_mult(sp)))
				# R-815: Elementarverstärker des wirkenden Helden ×1,5 (nur Heldenzauber) [Exe: Konst::f_00b85e40]
				if h != null and Rules_Artifacts.traegt(h, str(Rules_Artifacts.ELEMENT_VERSTAERKER.get(str(sp.get("element", "")), "~"))):
					raw = int(float(raw) * Rules_Artifacts.VERSTAERKER_MULT)
				# Göttliche Vergeltung (R-010): (P+10)·1/3/4/6 [Daten] × √Frags, Frags = getötete Kreaturen × Stufe
				# des Ziels, Beschworene zählen nicht [Fan-Messung: AoH, 30_magie §3/§11].
				if base == "DivineVengeance": raw = int(round(float(raw) * sqrt(float(s.frags))))
				# Schwarmkönigin (Dirael, R-130): Wespenschwarm +5 %·L Schaden
				# [Daten: CallOfTheWasp_DamageBonusPerLevel 0,05].
				if base == "Wasp_Swarm" and spez == "SwarmQueen":
					raw = int(round(float(raw) * (1.0 + Rules_Modifiers.je_stufe("SwarmQueen", "schaden_je_stufe", stufe_h))))
				if base == "Chain_Lightning_Hit": raw = int(raw / (1 << ziele.find(s)))   # jedes weitere Ziel ½
				var prot := Rules_Magic.protection(s.faehigkeiten, str(sp.get("element", "NONE")))
				# K-240: Mini-Artefakt Magieschutz senkt den erlittenen **Zauber**schaden. Er
				# kombiniert sich mit dem natuerlichen Schutz nach `N + (1 - N) * P`.
				var mini_schutz := float(s.mini_bonus.get("magieschutz", 0.0))
				if mini_schutz > 0.0: prot = Rules_Magic.combine_protection(prot, mini_schutz)
				# K-947: Magieschutz des Heldenstands (Befähigung Schutz u. a.)
				var held_schutz := heldenmagieschutz(s)
				if held_schutz > 0.0: prot = Rules_Magic.combine_protection(prot, held_schutz)
				# R-815: Ring gegen Blitze / Starrer Mantel am Helden der Zielseite: ×0,5 [Exe: Konst::f_00b869b0]
				if Rules_Artifacts.traegt(held_von(s), str(Rules_Artifacts.ELEMENT_SCHUTZ.get(str(sp.get("element", "")), "~"))):
					prot = Rules_Magic.combine_protection(prot, Rules_Artifacts.SCHUTZ_ANTEIL)
				# NZ2 (R-993): Unwiderstehliche Magie senkt den Teilschutz gegnerischer Ziele auf prot · (1 − T/100) in
				# float32 zur Null, auf ganze Prozent abgeschnitten [Exe: Regeln::WiderstandWurf 0x00b7d870; bestätigt:
				# Emulation (nz2_invocation_widerstand, R-993)]. K-907: reduce_damage rechnet wie Kampf::f_00b7d030 mit ganzen
				# Prozent und schneidet ab (k907_zauberschaden).
				if s.seite != seite and h != null: prot = teilschutz_mit_invocation(prot, Rules_Rassen.magieschutz_anteil(h))
				t.art = "schaden"; t.schutz = prot
				t.schaden = Rules_Magic.reduce_damage(id, raw, prot)
				# Feuermal (K-030): Feuerschaden ×2, solange die Marke liegt.
				var mal := Rules_Effects.mod(s.effekte, "fire_taken_mult")
				if mal > 0.0 and str(sp.get("element", "NONE")) == "FIRE": t.schaden = int(round(float(t.schaden) * mal))
				# R17 (R-260): dieselbe Multiplikatorenstufe kennt einen zweiten Faktor, der hier
				# fehlte -- die **Verwundbarkeit** (im Port der Zauber `Disrupting_Ray`) mal 1,5,
				# unabhaengig vom Element. [Exe: Konst::f_00b861a0; unbestaetigt]
				if Rules_Effects.has(s.effekte, Rules_Magic.VERWUNDBARKEIT_EFFEKT):
					t.schaden = int(round(float(t.schaden) * Rules_Magic.VERWUNDBARKEIT_MULT))
				# K-540: Verwundbarkeitsauren des Elementargargoyles (Feuer, Eis, Blitz) ×1,5.
				var aura_m := verwundbarkeitsaura_mult(s, str(sp.get("element", "NONE")))
				if aura_m != 1.0: t.schaden = int(round(float(t.schaden) * aura_m))
				# R31 (R-260): Meister der Stuerme und des Eises, nach dem Element des Zaubers.
				_meister_wirkung(s, sp, h, t)
				if h != null: _perk_zauberschaden(seite, s, sp, base, raw, t, rng)   # R-100; K-640: nicht bei Kreaturzaubern
				# K-540: Verzauberte Rüstung -- magischer Schaden heilt die Hälfte, mit Auferstehung; physische Zauber treffen.
				if Rules_Faehigkeiten.AKTIV and s.hat("ABILITY_ENCHANTED_OBSIDIAN") and not Rules_Magic.PHYSICAL.has(base):
					var vorher_n: int = s.anzahl
					t.art = "heilung"
					t.geheilt = heilen(s, int(floor(float(t.schaden) * Rules_Faehigkeiten.OBSIDIAN_HEILANTEIL)), true)
					t.erweckt = s.anzahl - vorher_n
					t.schaden = 0
					t.grund = "Verzauberte Rüstung"
					z.treffer.append(t)
					continue
				# K-540: Destruktiv-Magnet -- ein eigener Magnetgolem im selben Flächenzauber zieht einen Teil ab.
				_magnetismus(s, z, sp, base, t)
				t.getoetet = schaden_anwenden(s, int(t.schaden))
				if base == "Wasp_Swarm":
					var drop := Rules_Magic.value(base, m, p, "duration")
					# Schwarmkönigin: Zeitleistenabzug +0,02 je drei Heldenstufen [Daten:
					# CallOfTheWasp_ATBReducePerLevel3 0,02; Annahme: additiv -- 50_offene §9 liest multiplikativ].
					if spez == "SwarmQueen":
						drop += float(Rules_Modifiers.SPEZ_DATEN.SwarmQueen.atb_je_drei_stufen) * floor(float(stufe_h) / 3.0)
					if drop > 0.0:
						t.atb_verschiebung = -drop
						if atb != null and s.comb != null: atb.shift_atb(s.comb, -drop)
			"buff", "debuff":
				var e := Rules_Magic.effect_for(id, m, p, stufe_h, spez)   # R-130: Windreiter, Seelentrinker
				if base == "AntiMagic": s.effekte.clear()               # R-010: entfernt vorher alle Effekte [Daten]
				if base == "Berserk":                                   # R-010: zählt Aktionen, nicht Zeit (1/1/1/2 [Daten])
					e["remaining"] = INF
					e["aktionen"] = maxi(1, int(Rules_Magic.value(base, m, p, "duration")))
				# K-997: Ewiges Licht -- positive Lichtzauber eines Helden mit der Befähigung tragen das Zeichen
				# [Exe: FUN_00c77d60, Byte +0x53]
				if h != null and not z.has("zaubernder") and str(sp.get("school", "")) == "LIGHT" and bool(e.get("positive", false)) \
						and Rules_Skills.wirkt(h, "HERO_SKILL_ETERNAL_LIGHT"):
					e["ewiges_licht"] = true
				t.art = "effekt"; t.effekt = e
				t.ergebnis = Rules_Effects.add(s.effekte, e)
				if base == "Hypnotize" and str(t.ergebnis) != "cancelled": _hypnose_beginn(s, seite)   # R-010
				_spez_nach_effekt(seite, s, sp, base, p, spez, stufe_h, t, rng)
			"heal":
				var menge := Rules_Magic.damage(base, m, p)
				s.res_uses[base] = int(s.res_uses.get(base, 0)) + 1
				var vorher: int = s.anzahl
				# K-952: ein ganz gefallener eigener Stapel (CanSelectDead [Daten]) steht auf seinem Feld wieder auf
				var wieder := false
				if leiche_aufweckbar(s) and Rules_Magic.waehlt_tote(base):
					_wiederbeleben(s)                          # K-998: Feld belegen, in die Zeitleiste zurück
					wieder = true
				t.art = "heilung"; t.geheilt = heilen(s, menge, true); t.erweckt = s.anzahl - vorher
				t.wiederbelebt = wieder
				if wieder and s.anzahl <= 0:
					s.lebt = false                              # nichts kam zurück: wieder tot
					freigeben(s)
					if s.comb != null: s.comb.alive = false
			"summon":
				if base == "Phantom":
					var ph := phantom_erzeugen(seite, s, int(Rules_Magic.value(base, m, p)), stufe_wirker)
					t.art = "phantom"; t.phantom = ph.stapel; t.grund = ph.grund
			"other":
				if base == "Dispel":
					var modus := "negative" if s.seite == seite else "positive"
					var chance := Rules_Effects.dispel_chance(m, stufe_wirker, 1)
					t.art = "reinigung"; t.chance = chance
					t.gelungen = rng.randf() < chance
					t.entfernt = Rules_Effects.dispel(s.effekte, modus) if t.gelungen else []
					# K-997: Ewiges Licht halbiert die Reinigungschance je Effekt [Exe: FUN_00d60320] -- der zweite Wurf
					# lässt die Hälfte der gezeichneten Effekte stehen.
					for e_l in Array(t.entfernt).duplicate():
						if bool(e_l.get("ewiges_licht", false)) and rng.randf() >= 0.5:
							s.effekte.append(e_l); t.entfernt.erase(e_l)
				elif base == "Teleport":
					# Teleportation (R-010): der eigene Stapel springt auf das freie Zielfeld [Daten: 30_magie §3].
					var ziel_feld: Vector2i = z.get("feld", Vector2i(-1, -1))
					t.art = "teleport"; t.feld = ziel_feld
					# K-985: nicht aus Wurzelfesseln; ein Belagerer kommt unter Experte nicht über die Mauer
					# [Exe: Kampf::f_00b7b4c0 Fall 0x20, f_00b897d0, COMBAT_CANT_TELEPORT_TO_CASTLE; R128; f_00b897d0 bestätigt: Emulation für die Innenreihen bei gerader Mauer (r128_hypnose_teleport, 672 Fälle, R-993); offen: Randreihen 0/13 im Original frei, Mauerlinie je Reihe, Ausgangsfeld ungeprüft]
					if Rules_Effects.has(s.effekte, Rules_Faehigkeiten.WURZELN_EFFEKT):
						t.grund = "von Wurzeln gehalten"
					elif belagerung != null and s.seite == 0 and m < 3 and ziel_feld.x >= Rules_Belagerung.MAUER_SPALTE \
							and s.feld.x < Rules_Belagerung.MAUER_SPALTE:
						t.grund = "über die Stadtmauer nur mit Experte"
					elif ziel_feld.x < 0 or versperrt(ziel_feld, s.groesse, s):
						t.grund = "Zielfeld belegt oder außerhalb"
					else:
						setzen(s, ziel_feld)
						t.gelungen = true
						# K-997: Teleportangriff -- +0,5 Zeitleiste (Deckel 1,25), außer der Stapel ist gelähmt
						# [Exe: Konst::f_00b7ea00 case 0x20, 0x00b7f556; FUN_00c79b30]
						if Rules_Skills.wirkt(held_von(s), "HERO_SKILL_TELEPORT_ASSAULT") and s.comb != null and atb != null \
								and not TELEPORT_LAEHMT.any(func(f): return Rules_Effects.flag(s.effekte, f) or Rules_Effects.has(s.effekte, f)):
							atb.set_atb(s.comb, clampf(float(s.comb.atb) + TELEPORTANGRIFF_ATB, 0.0, 1.25))
							t.atb_plus = TELEPORTANGRIFF_ATB
		if str(t.get("art", "")) == "schaden": tote_buchen(s, int(t.get("getoetet", 0)), seite)   # T-960
		z.treffer.append(t)
	if base == "Firewall": z.felder = feuerwall_legen(seite, z.get("feld", Vector2i(-1, -1)), Rules_Magic.damage(base, m, p))   # R-010
	_kind_des_lichts(z, sp, base, m, p, stufe_h, spez)       # K-540
	_magnet_heilen(z)                                        # K-540
	# Erneuerung des Dunkels (R-450): kein Mana zurück, sondern die Zeitleiste des Helden steht nach dem Zauber auf
	# 0,2 + 0,1·Zauberei (0,2/0,3/0,4/0,5) statt auf dem gewöhnlichen Wert [Exe: Kampf::f_00b75eb0, Zweig
	# HERO_SKILL_PAYBACK (0x93) mit Protokoll „Payback!“ – vslot 0x18c(0,1·Stufe + 0,2) statt des Aktionsendes vslot
	# 0x224; unbestätigt, Logbuch R89] – so auch Skillwheel 3.0; nicht bei Massenzaubern [Fan-Messung: Skillwheel 3.0].
	# Auslöser wie der Spieltext: ein Ziel widersteht einem Dunkelzauber [Annahme; die Bedingung im Code ist ein nicht
	# benanntes Kennzeichen]. Der Spieltext „Mana zurück“ ist damit widerlegt.
	if h != null and str(sp.get("school", "")) == "DARK" and Rules_Skills.wirkt(h, "HERO_SKILL_PAYBACK") \
			and str(z.get("atb_art", "")) == "hero_spell" and z.treffer.any(func(tr): return str(tr.art) == "widerstanden"):
		z["payback_atb"] = ERNEUERUNG_ATB_BASIS + ERNEUERUNG_ATB_JE_STUFE * float(clampi(int(z.get("zauberei", 0)), 0, 3))
	# R-480 (R88): beides hängt in derselben Funktion des Originals (Kampf::f_00b75eb0) an der Heldenhandlung.
	if h != null:
		_bannzerstoerer(z, seite, sp, stufe_h, rng)
		# Herrin des Hexensabbats: nur bei genau einem feindlichen Ziel -- dem „gegenwärtigen Ziel des Helden“ [Annahme].
		var feinde: Array = z.treffer.filter(func(tr): return tr.stapel.seite != seite)
		if feinde.size() == 1 and z.treffer.size() == 1:
			z["salve"] = _hexensalve(seite, feinde[0].stapel, rng)
		# R-992: Elraths Gefaess (Freyda): „Jedesmal, wenn der Held einen Zauber der Lichtmagie wirkt, wird der Zauber
		# 'Goettliche Vergeltung' auf eine willkuerliche Feindeinheit gewirkt, welche die Bedingungen dafuer erfuellt (…die Einheit
		# muss im Kampf bereits eine Kreatur getoetet haben)“ [Daten-Text: 01_extracted/_archives/texts.zip
		# Text/Game/Heroes/Specializations/Haven/VesselOfElrath/Description.txt] -- Feind mit frags > 0. Kostenlos, mit
		# Zauberkraft und Lichtmeisterschaft des Helden [Annahme]; nicht auf die Vergeltung selbst und nicht auf eine ausgeloeste.
		if spez == "VesselOfElrath" and str(sp.get("school", "")) == "LIGHT" and base != "DivineVengeance" \
				and rng != null and not z.has("vergeltung_von"):
			var berechtigt: Array = lebende().filter(func(o): return o.seite != seite and not o.ist_maschine and o.frags > 0)
			if not berechtigt.is_empty():
				var opfer = berechtigt[rng.randi_range(0, berechtigt.size() - 1)]
				var gegner = helden[1 - seite]
				var zv := {"id": "DivineVengeance", "seite": seite, "basis": "DivineVengeance", "kosten": 0,
					"mana": Rules_Held.von(h).mana, "meisterschaft": Rules_Magic.wirk_meisterschaft(h, "LIGHT", gegner),
					"zauberkraft": Rules_Magic.spellpower(h, "DivineVengeance", gegner, [], held_zusatzkraft(seite)),
					"ziele": [opfer], "feld": Vector2i(-1, -1), "atb_art": "hero_spell", "zauberei": Rules_Magic.sorcery(h),
					"treffer": [], "getroffen": false, "vergeltung_von": id}
				z["vergeltung"] = zauber_anwenden(zv, rng)
	return z


## K-540: Destruktiv-Magnet. Trifft ein Flächenzauber der Zerstörung (nicht Armageddon) einen eigenen Stapel, während ein
## Magnetgolem derselben Seite ebenfalls im Wirkungsbereich steht, lenkt der Golem 5 % je Wochenwachstum in seinem Stapel
## (höchstens alles) dieses Schadens auf sich [Daten]. Gesammelt wird in `z.magnet`, geheilt wird am Ende
## (`_magnet_heilen`): die Hälfte des Aufgefangenen [Daten: Text]. Den aufgefangenen Schaden selbst nimmt der Golem nicht
## [Annahme: „absorbiert“ -- er verschwindet in der Heilung].
func _magnetismus(s: Stapel, z: Dictionary, sp: Dictionary, base: String, t: Dictionary) -> void:
	if not Rules_Faehigkeiten.AKTIV or base == "Armageddon" or str(sp.get("school", "")) != "DESTRUCTIVE": return
	if not Rules_Magic.is_area(str(z.id)) and not Rules_Magic.hits_all(str(z.id)): return
	if s.hat("ABILITY_DESTRUCTION_MAGIC_MAGNETISM"): return
	for g in z.ziele:
		if g == s or not g.lebt or g.seite != s.seite or not g.hat("ABILITY_DESTRUCTION_MAGIC_MAGNETISM"): continue
		var wachstum := maxi(1, int(g.wert("WeeklyGrowth")))
		var anteil := minf(1.0, Rules_Faehigkeiten.MAGNETISMUS_PCT_JE_WACHSTUM / 100.0 * float(g.anzahl) / float(wachstum))
		var weg := int(floor(float(t.schaden) * anteil))
		if weg <= 0: return
		t.schaden = int(t.schaden) - weg
		t.magnet = weg
		var m_all: Dictionary = z.get("magnet", {})
		m_all[g] = int(m_all.get(g, 0)) + weg
		z["magnet"] = m_all
		return


func _magnet_heilen(z: Dictionary) -> void:
	var m_all: Dictionary = z.get("magnet", {})
	for g in m_all:
		if g.lebt and g.anzahl > 0:
			var geheilt := heilen(g, int(floor(float(m_all[g]) * Rules_Faehigkeiten.OBSIDIAN_HEILANTEIL)), true)
			z.treffer.append({"stapel": g, "art": "heilung", "geheilt": geheilt, "erweckt": 0, "grund": "Destruktiv-Magnet"})


## K-540: Kind des Lichts. Jeder Lichtzauber ohne Schaden -- gleich, wer ihn wirkt -- wirkt auch auf jedes Lichteinhorn,
## mindestens auf Meisterlich [Daten]. Nur Wirkungen, die an einem Stapel haften (Stärkungen, Schwächungen, Heilung);
## war das Einhorn schon Ziel, bleibt es bei einmal.
func _kind_des_lichts(z: Dictionary, sp: Dictionary, base: String, m: int, p: int, stufe_h: int, spez: String) -> void:
	if not Rules_Faehigkeiten.AKTIV or str(sp.get("school", "")) != "LIGHT": return
	var art := str(sp.get("kind", ""))
	if not ["buff", "debuff", "heal"].has(art): return
	var mm := maxi(m, Rules_Faehigkeiten.KIND_DES_LICHTS_MEISTERSCHAFT)
	for s in stapel:
		if not s.lebt or not s.hat("ABILITY_BOND_OF_LIGHT") or z.ziele.has(s): continue
		if Rules_Magic.immunity_reason(str(z.id), s.faehigkeiten) != "": continue
		var t := {"stapel": s, "art": "", "grund": "Kind des Lichts"}
		if art == "heal":
			var vorher: int = s.anzahl
			t.art = "heilung"; t.geheilt = heilen(s, Rules_Magic.damage(base, mm, p), true); t.erweckt = s.anzahl - vorher
		else:
			var e := Rules_Magic.effect_for(str(z.id), mm, p, stufe_h, spez)
			t.art = "effekt"; t.effekt = e; t.ergebnis = Rules_Effects.add(s.effekte, e)
		z.treffer.append(t)


## Magischer Spiegel (R-100, R22): ein feindlicher Zerstörungs- oder Dunkelzauber wird mit dem allgemeinen
## Fähigkeitswurf (R11) auf ein zufälliges anderes Ziel gelenkt -- auch auf eines des Wirkenden. Der Stufenwert
## des Spiegels ist 2·Heldenstufe [Daten: MagicMirrorLevelMultiplier 2]; gegen die Stufe des Wirkenden im
## R11-Verhältnis [Annahme]. Ohne Zufallsquelle (Vorschau) spiegelt nichts.
func _magischer_spiegel(seite: int, sp: Dictionary, ziele: Array, rng: RandomNumberGenerator, z: Dictionary) -> Array:
	if rng == null or not ["DESTRUCTIVE", "DARK"].has(str(sp.get("school", ""))): return ziele
	var h = helden[seite]
	var aus: Array = []
	for s in ziele:
		var hs = held_von(s)
		if s.seite != seite and hs != null and Rules_Skills.wirkt(hs, "HERO_SKILL_MAGIC_MIRROR"):
			var stufe_spiegel := int(Rules_Skills.zahl("HERO_SKILL_MAGIC_MIRROR", "stufenfaktor", 2.0)) * maxi(1, Rules_Held.von(hs).level)
			var stufe_wirker := maxi(1, Rules_Held.von(h).level) if h != null else 1
			var chance := float(Rules_Faehigkeiten.basischance_pct(stufe_spiegel, stufe_wirker)) / 100.0
			if rng.randf() < chance:
				# R-992: Bannreflektor (Cyrus, Galib, HERO_SPEC_RADIANT 39): mit 40 % + 2 %·L trifft der abgelenkte Zauber einen
				# Feind des Spiegelnden statt eines beliebigen Stapels [Daten: Radiant_MirrorProb 0,4, _MirrorProbPerLevel 0,02;
				# Daten-Text: h5-texts Specializations/Academy/Radiant „…eine Feindeinheit treffen, anstatt willkuerlich abgeleitet
				# zu werden“; Exe: Nebenfund R22 -- vslot 0x294 sammelt und siebt Ziele; unbestaetigt]. Ohne Feind wie bisher.
				var auf_feind: bool = Rules_Held.von(hs).specialization == "SpellTwister" \
						and rng.randf() < Rules_Modifiers.chance("SpellTwister", maxi(1, Rules_Held.von(hs).level))
				var andere: Array = []
				for o in lebende():
					if o != s and not o.ist_maschine and (not auf_feind or o.seite != s.seite): andere.append(o)
				if andere.is_empty() and auf_feind:
					auf_feind = false
					for o in lebende():
						if o != s and not o.ist_maschine: andere.append(o)
				if not andere.is_empty():
					var neu = andere[rng.randi_range(0, andere.size() - 1)]
					z.gespiegelt = Array(z.get("gespiegelt", [])) + [{"von": s, "auf": neu, "bannreflektor": auf_feind}]
					aus.append(neu)
					continue
		aus.append(s)
	return aus


## R-100: Befähigungen am Zauberschaden -- des Getroffenen: Magie anzapfen (−20 %), Knochenwart (Untote −20 %
## gegen Zerstörung), Feuerschutz (Feuer ×0,5); des Wirkenden: Exorzismus (×2 gegen Beschworene), Glück des
## Hexenmeisters (Glückswurf auf Zerstörungszauber), Eisiger Tod (mindestens die oberste Kreatur), Entflammen
## (33 % je Runde, 3 Runden [Daten: SetAfire_*]), Meister des Feuers (−50 % Verteidigung [Daten-Text; Annahme:
## vom Grundwert, 3 Runden]; Feuerschutz macht immun).
func _perk_zauberschaden(seite: int, s: Stapel, sp: Dictionary, base: String, raw: int, t: Dictionary, rng: RandomNumberGenerator) -> void:
	var h = helden[seite]
	var schule := str(sp.get("school", ""))
	var element := str(sp.get("element", "NONE"))
	var dmg := int(t.schaden)
	var L := Rules_Held.von(h).level if h != null else 1
	if held_von(s) != null and s.seite != seite:
		var ed: Dictionary = eff_von(s)
		var pct := int(ed.get("spell_taken_pct", 0))
		if schule == "DESTRUCTIVE" and s.hat("ABILITY_UNDEAD"): pct += int(ed.get("undead_destructive_taken_pct", 0))
		if pct != 0: dmg = int(round(float(dmg) * (1.0 + float(pct) / 100.0)))
		if element == "FIRE": dmg = int(round(float(dmg) * float(ed.get("fire_spell_taken_mult", 1.0))))
	# K-997: Elementarkette auf Zauber -- Element des Zaubers gegen die Marke des Ziels, trunc(D·f − D) dazu
	# [Exe: Kampf::f_00b75c10, FUN_00ad4e90]
	if h != null and s.seite != seite and Rules_Rassen.kette_greift(Rules_Rassen.element_nr(element), s.element) and _altar_frei(seite):
		var ekz: int = Rules_Rassen.elementarkette_pct(h, _urchaos(seite))
		if ekz > 0:
			var bonus := int(float(dmg) * float(ekz) / 100.0)
			dmg += bonus
			t.kette = ekz
			t.kette_schaden = bonus     # K-926: der Zuschlag für den Flugtext „+N <Element> Schaden“ (FLYING_SIGN_ELEMENTAL_DAMAGE)
	if h != null and s.seite != seite:
		var ea: Dictionary = held_eff.get(seite, {})
		if schule == "DESTRUCTIVE" and (s.gerufen or s.ist_phantom): dmg = int(round(float(dmg) * float(ea.get("summon_spell_mult", 1.0))))
		if schule == "DESTRUCTIVE" and Rules_Skills.wirkt(h, "HERO_SKILL_LUCKY_SPELLS") and rng != null:
			var gl := Rules_Damage.roll_luck_ex(held_glueck(seite), rng, {"wuerfelt": true, "wurfmodus": wurfmodus})
			dmg = Rules_Damage.apply_luck_factor(dmg, float(gl.faktor))
			t.glueck = int(gl.ergebnis)
		if EIS_ZAUBER.has(base) and Rules_Skills.wirkt(h, "HERO_SKILL_DEADLY_COLD"): dmg = maxi(dmg, s.tp_spitze)
		var feuer_frei := Rules_Magic.protection(s.faehigkeiten, "FIRE") < 1.0
		if element == "FIRE" and feuer_frei and Rules_Skills.wirkt(h, "HERO_SKILL_SET_AFIRE"):
			var je := int(round(float(raw) * Rules_Skills.zahl("HERO_SKILL_SET_AFIRE", "faktor")))
			if je > 0:
				Rules_Effects.add(s.effekte, Rules_Effects.make("SetAfire", "Entflammt", Rules_Skills.zahl("HERO_SKILL_SET_AFIRE", "runden"), false, {"dot": float(je)}, 1, L))
				t.entflammt = je
		var feuerschutz := held_von(s) != null and float(eff_von(s).get("fire_spell_taken_mult", 1.0)) < 1.0
		if FEUER_ZERSETZUNG.has(base) and feuer_frei and not feuerschutz and Rules_Skills.wirkt(h, "HERO_SKILL_MASTER_OF_FIRE"):
			var abzug := int(round(float(s.wert("DefenceSkill")) * absf(Rules_Skills.zahl("HERO_SKILL_MASTER_OF_FIRE", "verteidigung_pct")) / 100.0))
			if abzug > 0:
				Rules_Effects.add(s.effekte, Rules_Effects.make("MasterOfFire", "Rüstung zersetzt", Rules_Skills.zahl("HERO_SKILL_SET_AFIRE", "runden"), false, {"defence": -float(abzug)}, 1, L))
				t.zersetzt = abzug
	t.schaden = dmg


## Blitzrufer (Svea, R-130): Blitzzauber -- Schadenszauber des Elements AIR -- lassen keinen Widerstandswurf zu;
## Immunität und Magieschutz bleiben. [Exe: Regeln::WiderstandChance 0x00b86fd0; unbestätigt -- R-380, R3]: Die
## Funktion prüft erst die Immunitäten (Immunität gegen Magie, gegen das Element des Zaubers → 100), springt dann beim
## Zauberer mit HERO_SPEC_STORMCALLER (68) und Zauberelement 1 (Luft, Immunität 0x14 = ABILITY_IMMUNITY_TO_AIR) ans
## Ende -- alle Resistenzquellen danach (Fähigkeit des Ziels, Fertigkeiten und Befähigungen seines Helden, Glück)
## fallen weg. Der Magieschutz (Schadensminderung) steht nicht in dieser Funktion und wirkt weiter. Der deutsche
## Spieltext sagt „Immunität und Magieresistenz bleiben aber bestehen“ -- das widerspricht dem Code; gemeint ist
## vermutlich der Magieschutz („magic proof“) [Annahme]. Die Auswahl „Schadenszauber“ ist [Annahme]: im Original
## tragen nur die Schadenszauber ein Element.
func _unwiderstehlich(spez: String, sp: Dictionary) -> bool:
	return spez == "Stormcaller" and str(sp.get("kind", "")) == "damage" and str(sp.get("element", "")) == "AIR"


## NZ2: der widerstandene Anteil in ganzen Prozent, wie WiderstandWurf ihn zurückgibt. `anteil` = A (1 = voller
## Widerstand, sonst der Teilschutz), `durch` = Rules_Rassen.magieschutz_anteil des Zauberers (T/100, 0 ohne
## Unwiderstehliche Magie): A · (1 − T/100) in float32 zur Null, r = clamp(trunc(A · 100), 0, 100).
## [Exe: Regeln::WiderstandWurf 0x00b7d870 (0x00b7da6a..0x00b7daed, Tabelle 0x01090ecc); bestätigt: Emulation
## (nz2_invocation_widerstand, R-993)]
static func widerstand_prozent(anteil: float, durch: float) -> int:
	var a := F.naechst(anteil)
	if durch > 0.0:
		var t := float(int(round(durch * 100.0)))
		a = F.mul(a, F.sub(1.0, F.div(t, 100.0)))
	return clampi(F.trunc_i(F.mul(a, 100.0)), 0, 100)


## NZ2: Schaden des Schlagzusatzes nach dem Widerstandswurf: trunc((1 − r/100) · Schaden + 0,5) in float32 zur Null.
## K-907: das ist Kampf::f_00b7dc10, gerufen nur von Regeln::Schlag_Schaden, Kampf::f_00bc3280 und Konst::f_00bc33c0
## (Schlagzusatz, Angriffsvorhersage, Kettenschuss) -- Zauber rechnen über Kampf::f_00b7d030 ohne +0,5
## (Rules_Magic.schaden_nach_schutz). [Exe: Kampf::f_00b7dc10 0x00b7dc10 (Rundungszuschlag 0xf4a0b0 = 0,5); bestätigt:
## Emulation (nz2_invocation_widerstand, R-993; k907_zauberschaden, 667 Fälle, K-907)]
static func zauberschaden_nach_widerstand(roh: int, r: int) -> int:
	return F.trunc_i(F.add(F.mul(F.sub(1.0, F.div(float(r), 100.0)), F.r(float(roh))), 0.5))


## NZ2: Teilschutz `prot` (0..1) mit Unwiderstehlicher Magie des Zauberers (`durch` > 0): A · (1 − T/100) in float32
## zur Null; ohne `durch` oder ohne Schutz unverändert. K-907: der float32-Anteil selbst, nicht r/100 -- r/100 in
## float32 verliert bei der Hälfte aller r beim erneuten Abschneiden 1 (Rules_Magic.schutz_prozent).
## [Exe: Regeln::WiderstandWurf 0x00b7d870; bestätigt: Emulation (nz2_invocation_widerstand, R-993; k907_zauberschaden, K-907)]
static func teilschutz_mit_invocation(prot: float, durch: float) -> float:
	if durch <= 0.0 or prot <= 0.0: return prot
	var t := float(int(round(durch * 100.0)))
	return F.mul(F.naechst(prot), F.sub(1.0, F.div(t, 100.0)))


## R-130: Spezialisierungen, die an einem gewirkten Effektzauber hängen -- Heiliger Hammer,
## Störer, Verstandesräuber. Schreibt in den Treffereintrag `t`.
func _spez_nach_effekt(seite: int, s: Stapel, sp: Dictionary, base: String, p: int,
		spez: String, stufe_h: int, t: Dictionary, rng: RandomNumberGenerator) -> void:
	if spez == "": return
	var h = helden[seite]
	match spez:
		"SacredHammer":
			# Heiliger Hammer (Helmar): ein Lichtzauber auf Eigene wirkt mit 20 %+3 %·L gratis Rechtschaffene
			# Stärke mit [Daten: SacredHammer_ChanceToCastBase 0,2, …PerLevel 0,03, _SpellToCast SPELL_BLOODLUST].
			var zauber := str(Rules_Modifiers.SPEZ_DATEN.SacredHammer.zauber)
			if s.seite == seite and str(sp.get("school", "")) == "LIGHT" and base != zauber and rng != null \
					and rng.randf() < Rules_Modifiers.chance("SacredHammer", stufe_h):
				var gratis := Rules_Magic.effect_for(zauber, Rules_Magic.mastery(h, "LIGHT"), p, stufe_h)
				t.gratis = zauber
				t.gratis_ergebnis = Rules_Effects.add(s.effekte, gratis)
		"Disrupter":
			# Störer (Faiz): Verwundbarkeit richtet zusätzlich 10 + 10·floor(L/3) Schaden an
			# [Daten: Disrupter_Damage 10, _DamageLevelDivisor 3, _DamagePerLevel 10]; ungeschützt [Annahme].
			if base == "Disrupting_Ray" and s.seite != seite:
				t.schaden = int(Rules_Modifiers.stufen("Disrupter", "schaden", stufe_h))
				t.getoetet = schaden_anwenden(s, int(t.schaden))
		"Mindreaver":
			# Verstandesräuber (Alastor, Guarg): Verwirrung entzieht dem feindlichen Helden 1·L Mana
			# [Daten: Hypnotist_ManaDrainPerLevel 1]; nur wenn der Held selbst wirkt -- das ist dieser Weg.
			if base == "Forgetfulness" and s.seite != seite and helden.get(1 - seite) != null:
				var gh = helden[1 - seite]
				var weg := mini(Rules_Held.von(gh).mana, int(Rules_Modifiers.je_stufe("Mindreaver", "mana_je_stufe", stufe_h)))
				if weg > 0:
					Rules_Held.von(gh).mana -= weg
					t.mana_entzug = weg


## K-970: Grund, warum ein Heldenzauber in diesem Kampf nicht angenommen wird (leer = wirkt): das Erdbeben ohne
## Belagerung (Rules_Magic.ort_grund). Buch, KI und `held_ausfuehren` fragen dasselbe.
func zauber_ort_grund(id: String) -> String:
	return Rules_Magic.ort_grund(id, belagerung != null)


## Ohne Inszenierung: beide Schritte, danach den Tod der Getroffenen buchen.
func zauber_wirken(seite: int, id: String, ziel, feld: Vector2i, rng: RandomNumberGenerator) -> Dictionary:
	var z := zauber_anwenden(zauber_beginnen(seite, id, ziel, feld, rng), rng)
	if not bool(z.get("abgelehnt", false)): _adlerauge_sieht(seite, id, true)      # K-997
	zauber_toten_buchen(z)
	var z2 := _bindung_nachwirken(seite, z, rng)          # K-999: Mal des Zauberers
	if not z2.is_empty():
		z["bindung"] = z2
		z["mana"] = int(z2.get("mana", z.get("mana", 0)))
	return z


## Getroffene ohne Trefferpunkte abmelden (kopfloser Lauf; der Darsteller tut das nach der Animation).
func zauber_toten_buchen(z: Dictionary) -> void:
	var tod: Dictionary = z.get("tod", {})
	for t in z.treffer:
		var s = t.stapel
		if s.lebt and s.anzahl <= 0: tod[s] = gefallen(s)
	z["tod"] = tod                                               # K-910: die Ereignisse für die Szene


## Trefferpunkte heilen; `erwecken` holt Gefallene bis zur Anfangszahl zurück (Rules_Magic.heal, die
## Spitze bleibt unter dem durch Auferstehungen gesenkten Maximum). Liefert die geheilten TP.
func heilen(s: Stapel, menge: int, erwecken: bool = true) -> int:
	if menge <= 0 or not s.lebt: return 0
	var vorher := s.gesamt_tp()
	var deckel := s.start_anzahl if erwecken else s.anzahl
	var r := Rules_Magic.heal(s.anzahl, s.tp_spitze, s.tp_je, deckel, menge)
	s.anzahl = int(r.count); s.tp_spitze = mini(int(r.top_hp), s.eff_max_tp())
	return s.gesamt_tp() - vorher


## Phantomarmee (30_magie §5, 50_offene §7): Kopie des Stapels (höchstens Kreaturenstufe
## `max_stufe`) auf dem ersten freien Feld im Umkreis von drei Feldern, Start-ATB 0,4 + 0,02·L,
## verschwindet beim ersten Schaden, zählt nicht als Verlust und gibt keine Erfahrung
## (`start_anzahl` 0). Liefert {stapel, grund}; `stapel` ist null, wenn es nicht ging.
func phantom_erzeugen(seite: int, quelle: Stapel, max_stufe: int, held_stufe: int) -> Dictionary:
	if quelle.wert("CreatureTier") > max_stufe:
		return {"stapel": null, "grund": "%s ist zu hoch (Stufe %d > %d)." % [quelle.name_de, quelle.wert("CreatureTier"), max_stufe]}
	var platz = null
	for r in range(1, 4):
		for dx in range(-r, r + 1):
			for dy in range(-r, r + 1):
				var c := quelle.feld + Vector2i(dx, dy)
				if platz == null and not versperrt(c, quelle.groesse, null): platz = c
	if platz == null:
		return {"stapel": null, "grund": "Kein Platz für das Phantom."}
	phantome += 1
	var ph := Stapel.new()
	ph.id = "P%d" % phantome
	ph.key = quelle.key; ph.daten = quelle.daten; ph.name_de = quelle.name_de; ph.fraktion = quelle.fraktion
	ph.seite = seite
	ph.anzahl = quelle.anzahl; ph.start_anzahl = 0
	ph.tp_je = quelle.tp_je; ph.tp_spitze = quelle.tp_je
	ph.groesse = quelle.groesse
	ph.feld = platz; ph.start_feld = platz
	ph.schuss = quelle.schuss
	ph.faehigkeiten = quelle.faehigkeiten.duplicate()   # K-610: das Phantom teilt die Liste der Vorlage nicht
	ph.ist_phantom = true
	ph.basis_moral = quelle.basis_moral
	ph.herkunft = quelle.herkunft; ph.anfuehrer = quelle.anfuehrer
	ph.anfuehrer_eff = quelle.anfuehrer_eff; ph.ohne_anfuehrer = quelle.ohne_anfuehrer
	if atb != null:
		var ini := float(quelle.daten.get("Initiative", 10))
		if woche != "": ini *= Rules_Weeks.initiative_mult(woche, quelle.fraktion)
		ph.comb = atb.add_combatant(ph.id, ini, seite, quelle.basis_moral, false,
			quelle.comb != null and quelle.comb.morale_immune)
		atb.set_atb(ph.comb, Rules_Magic.phantom_start_atb(held_stufe))
	aufnehmen(ph)
	return {"stapel": ph, "grund": ""}


# ============================================================ Held im Kampf (K-110)
## Glück des Helden einer Seite für den Heldenangriff: eigenes Glück, Pech-Zauber des Gegners
## (enemy_luck), Stadt-Eigenart der Seite (S-090); in der Woche der Waage 0.
func held_glueck(seite: int) -> int:
	if woche != "" and Rules_Weeks.moral_aus(woche): return 0
	if helden[seite] == null: return 0
	return int(held_eff[seite].get("luck", 0)) + int(held_eff[1 - seite].get("enemy_luck", 0)) \
		+ int(seiten_bonus[seite].get("luck", 0))


## Heldenangriff (00_kompendium §2.5): Schaden = trunc(TP × K(Stufe, Kreaturenstufe) − 0,01),
## ignoriert Angriff/Verteidigung und Großen Schild [Annahme §3.2], Glück gilt, keine Vergeltung.
## `glueck` kommt vom Aufrufer (Darsteller: `_hero_luck`, kopflos: `held_glueck`). Liefert
## {schaden, getoetet, glueck}; den Tod bucht der Aufrufer (§13.1). `handlung` ist die Handlung eines Heldenschlags
## (`_heldenschlag`), leer beim gewöhnlichen Angriff; sie wählt die Faktoren in `_held_grundschaden` (R-998: statt des
## früheren gemeinsamen Gleitkommafaktors `faktor`, R111).
func held_angriff(seite: int, def: Stapel, rng: RandomNumberGenerator, glueck: int, buchen: bool = true,
		stufe_plus: int = 0, krit_plus: float = 0.0, handlung: String = "", normal: bool = true) -> Dictionary:
	var h = helden[seite]
	var grund := _held_grundschaden(seite, def, stufe_plus, handlung, normal)
	var dmg: int = grund.schaden
	# R2 (K-340): auch der Heldenangriff wuerfelt nach dem vollen Befund.
	var gl := Rules_Damage.roll_luck_ex(glueck, rng, glueck_opts(null, def))
	var wurf: int = int(gl.ergebnis)
	dmg = Rules_Damage.apply_luck_factor(dmg, float(gl.faktor))
	# R-100: Unerträglicher Angriff (30 % doppelt [Daten: CriticalStrike_ChanceToWork]), Betäubender Schlag
	# (Ziel −0,1 Zeitleiste [Daten: StunningBlow_ATBDrop]), Schwächender Streich (Leiden aufs Ziel [Daten-Text]).
	# K-999: die Chance ist die Summe aus Unerträglichem Angriff (30 %) und Gewaltigem Hieb (+10 %), gekappt 0–100 %
	# [Exe: Konst::f_00bcbe70 0x00bcbe70; bestätigt: Emulation (nz3_word_of_the_chief, R-993: Chance 30 / 10 / 40 an FaehigkeitWurf, Kappung ungeprüft)].
	var kritisch := false
	var krit_chance := krit_plus
	if Rules_Skills.wirkt(h, "HERO_SKILL_CRITICAL_STRIKE"): krit_chance += Rules_Skills.zahl("HERO_SKILL_CRITICAL_STRIKE", "chance")
	# NZ3 (R-993): Beinemachen (Art 0x124) übergibt FaehigkeitWurf die Chance 0 -- kein Unerträglicher Angriff
	# [Exe: Konst::f_00bcbe70 0x00bcbfe9..0x00bcc0a8; bestätigt: Emulation (nz3_word_of_the_chief, R-993)]
	if handlung == Rules_Kampfschreie.BEINEMACHEN: krit_chance = 0.0
	if krit_chance > 0.0 and rng != null and rng.randf() < clampf(krit_chance, 0.0, 1.0):
		dmg = int(float(dmg) * Rules_Skills.zahl("HERO_SKILL_CRITICAL_STRIKE", "faktor", 2.0))
		kritisch = true
	# K-999: die Erzfeind-Verdopplung des Unfehlbaren Schusses steht seit R-998 in `heldenschlag_kette` -- im Original liegt
	# sie in CCombatHero::vslot2_o160, also vor Glück und Unerträglichem Angriff (R111).
	# K-979: auch der Heldenangriff kann gegen Körperlose ins Leere gehen (derselbe Serienzähler) [Exe: Konst::f_00bcbe70 ->
	# Kampf::f_00bb9d90; R134; bestätigt: Emulation (r134_ins_leere, R-993)] -- kein Schaden, keine Folgen des Treffers
	if rng != null and geht_ins_leere(def, rng):
		return {"schaden": 0, "getoetet": 0, "glueck": wurf, "kritisch": false, "leer": true, "salve": []}
	var aus := {"schaden": dmg, "getoetet": schaden_anwenden(def, dmg), "glueck": wurf, "kritisch": kritisch}
	if buchen: tote_buchen(def, int(aus.getoetet), seite)          # T-960
	# NZ3 (R-993): bei Beinemachen (Art 0x124) bleibt der Merker des Betäubenden Schlags 0 -- kein ATB-Abzug
	# [Exe: Konst::f_00bcbe70 0x00bcbf07..0x00bcbf42; bestätigt: Emulation (nz3_word_of_the_chief, R-993)]
	if Rules_Skills.wirkt(h, "HERO_SKILL_STUNNING_BLOW") and def.comb != null and atb != null \
			and handlung != Rules_Kampfschreie.BEINEMACHEN:
		atb.shift_atb(def.comb, -Rules_Skills.zahl("HERO_SKILL_STUNNING_BLOW", "atb"))
		aus["betaeubt"] = true
	if Rules_Skills.wirkt(h, "HERO_SKILL_WEAKENING_STRIKE") and def.anzahl > 0 and Rules_Magic.immunity_reason("Weakness", def.faehigkeiten) == "":
		var leiden := Rules_Magic.effect_for("Weakness", Rules_Magic.mastery(h, "DARK"), Rules_Magic.spellpower(h, "Weakness"), Rules_Held.von(h).level)
		aus["leiden"] = Rules_Effects.add(def.effekte, leiden)
	aus["salve"] = _hexensalve(seite, def, rng) if normal else []     # R-480: Herrin des Hexensabbats
	# R-745: Löwensatz (2 Teile) beim Ritter -- das Ziel des Heldenangriffs verliert für den Kampf 2 Moral, einmal
	# [Exe: Konst::f_00bcbe70 0x00bcc4ab, SPELL_ARTFSET_LIONS_DEMORALIZED 297; Daten: Lions_2_HeroAttack_DeMorale 2]
	if Rules_Held.von(h).klasse == "Knight" and Rules_Artifacts.satz(h, "lion") >= 2 and def.lebt \
			and not Rules_Effects.has(def.effekte, "LionsDemoralized"):
		Rules_Effects.add(def.effekte, Rules_Effects.make("LionsDemoralized", "Entmutigt", INF, false, {"morale": -2.0}))
	return aus


## Grundschaden des Heldenangriffs vor Glück und Unerträglichem Angriff -- gemeinsam für `held_angriff` und die
## Vorschau (K-962), damit beide dieselbe Formel rechnen. Die Tabelle (Damage.hero_damage, R84) mit Stufe L bzw. L + 3,
## danach die Faktoren in `heldenschlag_kette` (R-998, R111).
func _held_grundschaden(seite: int, def: Stapel, stufe_plus: int, handlung: String, normal: bool) -> Dictionary:
	var h = helden[seite]
	var L: int = Rules_Held.von(h).level
	var stufe := maxi(1, def.wert("CreatureTier"))
	# K-999: Unfehlbarer Schuss -- der gewöhnliche Heldenangriff rechnet immer mit Stufe + 3 [Exe: CCombatHero::vslot2_o160; bestätigt: Emulation (r111_heldenschlag, R-998)]
	# NZ3 (R-993): Beinemachen (Art 0x124) rechnet mit Stufe L und fragt keine Erzfeindliste; der Stampfer bleibt
	# [Exe: CCombatHero::vslot2_o160 0x00daedb0; bestätigt: Emulation (nz3_word_of_the_chief, R-993)]
	var erzfeind_schuss := normal and handlung != Rules_Kampfschreie.BEINEMACHEN and Rules_Skills.wirkt(h, "HERO_SKILL_SNIPE_DEAD")
	if erzfeind_schuss: stufe_plus = HELDENSCHLAG_STUFEN
	var dmg := Rules_Damage.hero_damage(L + stufe_plus, stufe, def.tp_je)
	# Racheengel ×3 [Exe: 0x00daf055], nur zur Gerechten Strafe (heldenschlag_kette prüft die Handlung)
	var rache: float = Rules_Skills.zahl("HERO_SKILL_ABSOLUTE_CHARGE", "faktor", 3.0) if Rules_Skills.wirkt(h, "HERO_SKILL_ABSOLUTE_CHARGE") else 0.0
	var top: int = def.tp_spitze if erzfeind_schuss and Rules_Rassen.ist_erzfeind(h, def.key, def.daten) else -1
	# Stampfer (Kragh, R-130): `hero_attack_pct` (= 5·L) ist nur der Schalter; gerechnet wird wie im Original mit L und
	# der Konstante in float32, nicht mit der gerundeten Prozentzahl (R-998).
	var stampfer: int = L if int(held_eff[seite].get("hero_attack_pct", 0)) != 0 else 0
	dmg = heldenschlag_kette(dmg, handlung, int(held_eff[seite].get("holy_charge_pct", 0)), rache, top, stampfer)
	return {"schaden": dmg, "erzfeind_schuss": erzfeind_schuss}


## R-998 (R111): die Faktorenkette des Heldenschlags auf die Tabellenzahl `d`, Schritt für Schritt wie
## CCombatHero::vslot2_o160 0x00daedb0, jede Gleitkommaoperation in float32 mit Rundung zur Null (rules/f32.gd):
##   Gerechte Strafe mit Turnierkämpfer: d = trunc(f32((f32(k)·L + 1)·d)), k = GERECHTE_STRAFE_JE_STUFE -- geklemmt
##     wird die Konstante auf 0..100, nicht L (`turnier_pct` = holy_charge_pct = L, 0 = aus);
##   danach Racheengel d·3 als Ganzzahl (`racheengel` = Faktor, 0 = aus), nicht als gemeinsamer Gleitkommafaktor;
##   Unfehlbarer Schuss gegen einen Erzfeind: d = max(2·d, TP der obersten) (`erzfeind_top`, -1 = kein Erzfeindschuss);
##   Stampfer als letzter Faktor: d = trunc(f32((f32(L)·f32(0,05) + 1)·d)) (`stampfer_stufe` = L, 0 = aus);
##   Ergebnis mindestens 1 (Tabellenzahl 0 -> 1).
## [Exe: CCombatHero::vslot2_o160 0x00daedb0; bestätigt: Emulation (r111_heldenschlag, 11011 Fälle, R-998)]
## Glück und Unerträglicher Angriff liegen außerhalb dieser Funktion (Aufrufer Konst::f_00bcbe70, nicht emuliert) und
## folgen in `held_angriff` [Exe: Konst::f_00bcbe70; Unerträglicher Angriff und Betäubender Schlag bestätigt: Emulation (nz3_word_of_the_chief, R-993), Glück unbestätigt]. Nicht im Port: FUN_00c76600 (d + d/2 bei Kennung
## 0x49/0x4b aus Helden-Slot 0x8 -> 0x3c, Bedeutung ungeklärt). Beinemachen (0x124, Handlung
## SPELL_WARCRY_WORD_OF_THE_CHIEF) entscheidet `_held_grundschaden` (Stufe L, kein Erzfeind) vor dieser Kette (NZ3, R-993).
static func heldenschlag_kette(d: int, handlung: String, turnier_pct: int, racheengel: float, erzfeind_top: int,
		stampfer_stufe: int) -> int:
	if handlung == "HERO_SKILL_HOLY_CHARGE":
		if turnier_pct != 0:
			var k := F.naechst(clampf(GERECHTE_STRAFE_JE_STUFE, 0.0, 100.0))
			d = F.trunc_i(F.mul(F.add(F.mul(k, F.r(float(turnier_pct))), 1.0), F.r(float(d))))
		if racheengel != 0.0: d = int(float(d) * racheengel)
	if erzfeind_top >= 0: d = maxi(2 * d, erzfeind_top)
	if stampfer_stufe != 0:
		# [Daten: Offender_HeroAttackDamageBonusPerLevel 0,05; Exe: Konst+0x964 direkt nach der Abfrage Spezialisierung 0x4a,
		# Zuordnung des Offsets Annahme (R111); bestätigt: Emulation (r111_heldenschlag, R-998)]
		var k_st := F.naechst(float(Rules_Modifiers.SPEZ_DATEN.get("Pounder", {}).get("heldenangriff_je_stufe", 0.0)))
		d = F.trunc_i(F.mul(F.add(F.mul(F.r(float(stampfer_stufe)), k_st), 1.0), F.r(float(d))))
	return maxi(1, d)


## K-962: Vorschau des Heldenangriffs beim Überfahren eines Feindstapels -- dieselbe Formel wie `held_angriff` ohne
## Wurf: kein Glück, kein Unerträglicher Angriff, kein Gang ins Leere; Unfehlbarer Schuss gegen den Erzfeind gilt (er
## würfelt nicht). Das Original zeigt am Zeiger „Tötet: N“ [Daten: texts/UI/CombatScreen-Heavy/kills-cursor-prediction-1.txt].
## Ändert nichts. Liefert {schaden, getoetet}.
func held_angriff_vorschau(seite: int, def: Stapel) -> Dictionary:
	if helden.get(seite) == null or def == null or not def.lebt or def.anzahl <= 0:
		return {"schaden": 0, "getoetet": 0}
	var dmg: int = _held_grundschaden(seite, def, 0, "", true).schaden     # samt Erzfeind-Verdopplung (R-998)
	return {"schaden": dmg, "getoetet": tote_bei(def, dmg)}


## K-962: Gefallene bei `dmg` Schaden, ohne den Stapel zu ändern -- dieselbe Rechnung wie `schaden_anwenden`
## (Arkane Rüstung, Phantom, Restsumme); Letztes Aufgebot bleibt außen vor (die Vorschau zeigt die volle Wirkung).
func tote_bei(def: Stapel, dmg: int) -> int:
	if dmg <= 0 or def.anzahl <= 0: return 0
	if Rules_Effects.has(def.effekte, "Celestial_Shield"):
		for e in def.effekte:
			if str(e.get("id", "")) != "Celestial_Shield": continue
			var mods: Dictionary = e.get("modifiers", {})
			dmg -= mini(int(floor(float(dmg) * float(mods.get("schild_anteil", 0.0)))), int(mods.get("schild_tp", 0)))
			break
	if dmg <= 0: return 0
	if def.ist_phantom: return def.anzahl
	var rest := def.gesamt_tp() - dmg
	if rest <= 0: return def.anzahl
	return def.anzahl - int(ceil(float(rest) / float(def.tp_je)))


## K-958: Vorschau eines Kreaturenangriffs beim Überfahren eines Ziels -- dieselbe Schadensformel wie `schlagen`
## (`schaden`: Mindest- und Höchstwert, ohne Wurf, ohne Glück), die Gefallenen je Ende über `tote_bei`, die Gegenwehr aus
## `vergilt`/`vergilt_fern`. Das Original zeigt am Ziel „Tötet: a-b“ und „Gegenwehr: Ja/Nein“ und im Logstreifen „Angriff.
## Schaden: x-y (Gefallen: a-b). Keine Gegenwehr nach Beschuss / Leistet Gegenwehr“ [Daten: texts/UI/CombatScreen-Heavy/
## kills-cursor-prediction-1.txt, retaliation-cursor-prediction.txt; Original: I-400 07.10.2026, Aufnahmen h_0066, h_0074].
## `weg` ist der Weg zum Angriffsfeld (`pfad`): die gelaufenen Felder zählen für Lanzen, Schildwall und Beweglichkeit wie
## im Zug. Doppelschuss/-schlag („immer“-Zusatzschläge) verdoppelt Spanne und Gefallene [Annahme: ohne den Rückgang des
## Ziels zwischen den Schlägen]; Muster-Nebenziele, Glück, Verspotten, Bereitschaft und Angriffssprung rechnet die
## Vorschau nicht -- dieselbe Auslassung wie beim Heldenangriff (K-962). Ändert nichts.
## Liefert {min, max, tote_min, tote_max, gegenwehr}; ohne lebendes Ziel alles 0/false.
func angriff_vorschau(att: Stapel, def: Stapel, ranged: bool, weg: Array = []) -> Dictionary:
	var aus := {"min": 0, "max": 0, "tote_min": 0, "tote_max": 0, "gegenwehr": false}
	if att == null or def == null or not def.lebt or def.anzahl <= 0 or att.seite == def.seite: return aus
	var gelaufen := att.gelaufene_felder
	if not ranged and not weg.is_empty(): att.gelaufene_felder = laufweite(att.feld, weg)
	var r := schaden(att, def, ranged, abstand(att, def) if ranged else 0)
	att.gelaufene_felder = gelaufen
	var schlaege := 1
	if Rules_Faehigkeiten.AKTIV:
		for ab in Rules_Faehigkeiten.ZUSATZ:
			if not att.hat(ab): continue
			var z: Dictionary = Rules_Faehigkeiten.ZUSATZ[ab]
			if bool(z.fern) != ranged or str(z.bedingung) != "immer": continue
			if bool(z.get("nicht_blind", false)) and Rules_Effects.flag(att.effekte, "blind"): continue
			schlaege += 1
	aus.min = int(r.min) * schlaege
	aus.max = int(r.max) * schlaege
	aus.tote_min = tote_bei(def, aus.min)
	aus.tote_max = tote_bei(def, aus.max)
	# Fällt der ganze Stapel schon beim Mindestschaden, kommt keine Gegenwehr; sonst gilt die Regel des Kerns.
	if aus.tote_min < def.anzahl:
		aus.gegenwehr = vergilt_fern(att, def) if ranged else vergilt(att, def)
	return aus


## K-958: die Feinde, auf die der Stapel am Zug jetzt schießen kann -- im Schützenzug markiert das Original sie alle blau.
## Leer, wenn er nicht schießt (Nahkampf, angrenzender Feind, ohne Munition). Die Balliste schießt immer.
func schuss_ziele(s: Stapel) -> Array:
	if s == null or not s.lebt: return []
	if s.maschine != Rules_Kriegsmaschinen.BALLISTE and (not kann_schiessen(s) or gegner_angrenzend(s)): return []
	return gegner(s)

# ---------------------------------------------------------------- R-480: Spezialisierungen aus R88
## Stapel, die für die Herrin des Hexensabbats mitschießen: `CREATURE_MATRON` (0x51) und `CREATURE_MATRIARCH` (0x52)
## [Exe: Kampf::f_00b81120 0x00b81120; unbestätigt, Logbuch R88]. Der deutsche Text nennt auch die
## Schattengebieterin (Dungeon/3rd/ShadowMistress); der Code prüft sie nicht -- der Port folgt dem Code.
const HEXENSALVE_KREATUREN := ["Dungeon/Matron", "Dungeon/Matriarch"]

## Chance je Stapel: 10 % + 2 %·Stufe [Fan-Messung: Skillwheel 3.0] -- der Code würfelt über die Heldenstufe
## (`vslot 0x23c`), die Formel liegt im nicht dekompilierten FPU-Teil.
static func hexensalve_chance(stufe: int) -> float:
	return clampf(0.10 + 0.02 * float(stufe), 0.0, 1.0)

## Herrin des Hexensabbats (`HERO_SPEC_MATRON_SALVO`): nach einer Heldenhandlung mit Ziel würfelt jeder eigene Stapel
## Schattenhexen/-matriarchinnen einmal; wer trifft, schießt auf das Ziel des Helden, außer der Reihe
## [Exe: Kampf::f_00b81120, Angriffsart SPELL_SKILL_MATRON_SALVO; Daten-Text: Matron_Salvo/Description.txt]. Kostenlos:
## keine Zeitleiste, keine Munition, keine Vergeltung [Annahme: „außer der Reihe“/„kostenlos“ im Text; die Salve läuft
## als eigene Angriffsart, die die Vergeltungsprüfung ausnimmt (R-Befund 0x5e/0x5f in Angriff_Schlag)]. Liefert
## [{stapel, ziel, getoetet}].
func _hexensalve(seite: int, ziel: Stapel, rng: RandomNumberGenerator) -> Array:
	var aus: Array = []
	var h = helden.get(seite)
	if h == null or Rules_Held.von(h).specialization != "CovenMistress" or rng == null: return aus
	if ziel == null or not ziel.lebt or ziel.anzahl <= 0 or ziel.seite == seite: return aus
	var chance := hexensalve_chance(Rules_Held.von(h).level)
	for s in stapel.duplicate():
		if s.seite != seite or not s.lebt or s.anzahl <= 0 or not HEXENSALVE_KREATUREN.has(s.key): continue
		if not s.ist_schuetze() or Rules_Effects.flag(s.effekte, "blind") or Rules_Effects.mod(s.effekte, "forget_pct") >= 1.0: continue
		if not ziel.lebt or ziel.anzahl <= 0: break
		if rng.randf() >= chance: continue
		aus.append({"stapel": s, "ziel": ziel, "getoetet": schlagen(s, ziel, true, rng)})
	return aus


## Erneuerung des Dunkels: Zeitleiste des Helden nach dem Zauber = 0,2 + 0,1·Zauberei-Stufe [Exe: R89].
const ERNEUERUNG_ATB_BASIS := 0.2
const ERNEUERUNG_ATB_JE_STUFE := 0.1

## Chance, einen Zauber zu sperren: 100/(Kreis+1) % plus die Stufendifferenz (eigene − wirkende) in Prozentpunkten,
## auf 0…100 begrenzt [Fan-Messung: Skillwheel 3.0]. Der Code nimmt Kreis + 1 und die Werte beider Helden
## (Kampf::f_00b75eb0), die Formel selbst liegt im FPU-Teil [Exe: unbestätigt, R88].
static func bannzerstoerer_chance(kreis: int, stufe_eigen: int, stufe_wirker: int) -> float:
	return clampf((100.0 / float(maxi(1, kreis) + 1) + float(stufe_eigen - stufe_wirker)) / 100.0, 0.0, 1.0)

## Bannzerstörer (`HERO_SPEC_MIND_CLEANER`): wirkt der gegnerische Held einen Zauber, kann dieser für den Rest des
## Kampfs in dessen Zauberbuch gesperrt werden [Daten-Text: Mind_Cleaner/Description.txt; Exe: Kampf::f_00b75eb0,
## Protokoll „chance of mind cleaner specialization is“]. Die Sperre steht am Helden (`kampf_gesperrt`, von
## `Rules_Magic.can_cast` gelesen, zu Kampfbeginn geleert).
func _bannzerstoerer(z: Dictionary, seite: int, sp: Dictionary, stufe_wirker: int, rng: RandomNumberGenerator) -> void:
	var gegner = helden.get(1 - seite)
	var wirker = helden.get(seite)
	if gegner == null or wirker == null or rng == null or Rules_Held.von(gegner).specialization != "Spellwringer": return
	var chance := bannzerstoerer_chance(int(sp.get("level", 1)), Rules_Held.von(gegner).level, stufe_wirker)
	z["bann_chance"] = chance
	if rng.randf() >= chance: return
	var gesperrt: Array = Rules_Held.von(wirker).kampf_gesperrt     # legt die Liste an
	if not gesperrt.has(str(z.id)): gesperrt.append(str(z.id))
	z["gesperrt"] = true


## Helden in die Initiativleiste (Initiative 10, moralimmun) -- für den kopflosen Lauf; der
## Darsteller führt seine Kämpfer selbst. Nur Seiten mit Held, nur einmal.
func helden_aufstellen() -> void:
	if atb == null: return
	for seite in [0, 1]:
		if helden[seite] != null and held_comb[seite] == null:
			held_comb[seite] = atb.add_combatant("H%d" % seite, Rules_ATB.HERO_INITIATIVE, seite, 0, true)


## Lage für den Heldenentscheider: Held, Feinde und Eigene als KI-Dictionaries (wie `lage`).
func held_lage(seite: int) -> Dictionary:
	var feinde := []
	var eigene := []
	for o in lebende():
		if o.abwesend(): continue                  # K-963: in der Luft weder Ziel noch Schützling
		if o.seite == seite: eigene.append(ki_stapel(o))
		else: feinde.append(ki_stapel(o))
	# K-952: die ganz gefallenen eigenen Stapel -- Ziele für Auferstehung und Tote erwecken (CanSelectDead [Daten])
	var tote := []
	for o in stapel:
		if o.seite == seite and leiche_aufweckbar(o): tote.append(ki_stapel(o))
	return {"held": helden[seite], "seite": seite, "feinde": feinde, "eigene": eigene, "tote": tote,
		"rufe": rufe_einsetzbar(seite),   # K-360: die Kriegsrufe als Handlungen des Helden
		"handlungen": heldenhandlungen(seite),   # K-390: Segnung, Göttliche Führung, Heulen der Todesfee, Bannen
		"belagerung": belagerung != null,   # K-970: ohne sie kein Erdbeben
		"dreier": dreier_lage(seite),   # I-350: im Duell 3x3 die wartenden Armeen
		"rueckzug": rueckzug_lage(seite)}   # I-925: darf die KI-Seite fliehen oder kapitulieren?


## Mystiker (Maahir, Nur; R-130): +1+floor(L/3) Mana vor jeder eigenen Handlung des Helden, bis zum
## Höchstwert [Daten: Inexhaustible_ManaRestorePerTurn 1/3/1]. 20_helden liest „je Zug", 50_offene
## „je Aktion" -- im Port ist beides der Heldenzug. Der Darsteller ruft es in `_hero_turn`.
## Liefert die gutgeschriebene Menge.
func mystiker_mana(seite: int) -> int:
	var h = helden.get(seite)
	if h == null or Rules_Held.von(h).specialization != "Mystic": return 0
	var n := int(Rules_Modifiers.stufen("Mystic", "mana", Rules_Held.von(h).level))
	var plus := clampi(Rules_Magic.max_mana(h) - Rules_Held.von(h).mana, 0, n)
	if plus > 0: Rules_Held.von(h).mana = Rules_Held.von(h).mana + plus
	return plus


## Heldenzug im kopflosen Lauf: Zauber, Angriff, Warten -- sonst Verteidigen (ATB wie nach dem Angriff,
## so hält es der Darsteller). Ohne Entscheider verteidigt der Held.
func _held_zug(seite: int, c, held_entscheider: Callable, rng: RandomNumberGenerator) -> void:
	mystiker_mana(seite)
	var quelle := func() -> Dictionary: return held_entscheider.call(held_lage(seite)) if held_entscheider.is_valid() else {}
	var akteur := "held:%d" % seite
	var w: Dictionary = _entscheidung(akteur, rng, quelle)   # K-150
	# K-890: „auto“ mitten im Heldenzug -- es folgt die Wahl der KI, ohne zweiten Zugbeginn (Mystiker).
	while str(w.get("art", "")) == "auto": w = _entscheidung(akteur, rng, quelle)
	if str(w.get("art", "")) == "rueckzug":
		rueckzug = {"seite": seite, "weise": str(w.get("weise", Rules_Flucht.FLUCHT))}   # K-890
		return
	# K-910: ausführen tut `held_ausfuehren` -- dieselbe Funktion wie in der Szene (`combat.gd _held_wahl_ausfuehren`).
	var r := held_ausfuehren(seite, w, rng)
	while bool(r.get("offen", false)):
		# Die Handlung ging nicht (Grund). In der Szene wählt ein Mensch neu (seine nächste Wahl steht im Protokoll), sonst
		# lässt der Held den Zug aus.
		if wiedergabe != null and wiedergabe.naechster_akteur() == akteur:
			w = _entscheidung(akteur, rng, quelle)
			while str(w.get("art", "")) == "auto": w = _entscheidung(akteur, rng, quelle)
			if str(w.get("art", "")) == "rueckzug":
				rueckzug = {"seite": seite, "weise": str(w.get("weise", Rules_Flucht.FLUCHT))}
				return
			r = held_ausfuehren(seite, w, rng)
		else:
			r = held_ausfuehren(seite, {"art": "verteidigen"}, rng)


## K-910: Die Entscheidung eines Helden ausführen -- eine Funktion für `ausspielen` (`_held_zug`) und die Szene
## (`combat.gd _held_wahl_ausfuehren`): Zauber, Heldenhandlung, Kriegsruf, Angriff, Warten, Wechsel (Duell 3x3), sonst
## lässt der Held den Zug aus -- jeweils samt seinem Zugende in der Leiste. Bis K-910 stand das zweimal da und wich ab:
## der Angriff ohne gültiges Ziel traf in der Szene den ersten Feind, ein misslungener Ruf beendete im Kern den Zug, ein
## Zauber ohne Feld zielte in der Szene auf das Feld des Ziels. Mit `ablauf_an` der Schritt "held" {seite, wahl, ziel,
## feld, ergebnis} für die Anzeige. Liefert {art, offen}: `offen` heißt, die Handlung ging nicht und der Zug läuft noch.
func held_ausfuehren(seite: int, w: Dictionary, rng: RandomNumberGenerator, neu_aufstellen := Callable()) -> Dictionary:
	var c = held_comb.get(seite)
	var art := str(w.get("art", "verteidigen"))
	var ziel = nach_id.get(str(w.get("ziel", "")))
	var aus := {"art": art, "offen": false}
	var schritt := {"art": "held", "seite": seite, "ziel": ziel, "ergebnis": {}}
	match art:
		"zauber":
			# Ohne Feld zielt der Zauber auf das Feld seines Ziels (wie bisher die Szene).
			var feld: Vector2i = w.get("feld", Vector2i(-1, -1))
			if feld == Vector2i(-1, -1) and ziel != null: feld = ziel.feld
			schritt["feld"] = feld
			var z := zauber_wirken(seite, str(w.get("zauber", "")), ziel, feld, rng)
			schritt.ergebnis = z
			# K-970: nicht angenommen (Erdbeben ohne Belagerung) -- wie im Original bleibt der Held am Zug.
			if bool(z.get("abgelehnt", false)): aus.offen = true
			elif c != null:
				# ATB nach Zauber: 0 / 0,1 / 0,2 / 0,3 je Zauberei, Massenzauber 0,5 (Rules_ATB, 10_kampf §2)
				atb.end_action(c, str(z.atb_art), {"sorcery": int(z.zauberei), "payback_atb": z.get("payback_atb", -1.0)})
				leiste_nach_heldenzauber(atb, c, seite, float(z.get("verzoegerung", 0.0)))
		"handlung":
			# K-390: eine Befähigungs-Handlung kostet die Aktion wie der Heldenangriff [Annahme].
			var atb_vor := float(c.atb) if c != null else 0.0
			var hz := heldenhandlung_wirken(seite, str(w.get("handlung", "")), ziel, rng, str(w.get("zauber", "")))
			schritt.ergebnis = hz
			if str(hz.get("grund", "")) != "": aus.offen = true
			elif c != null:
				atb.end_action(c, "hero_attack")
				# K-999: SetATB je Handlung [Exe: Regeln::Kampf_Aktionen]
				var e_atb = HELDENHANDLUNGEN.get(str(w.get("handlung", "")), {}).get("atb", null)
				if e_atb != null: atb.set_atb(c, float(e_atb))
				var e_minus = HELDENHANDLUNGEN.get(str(w.get("handlung", "")), {}).get("atb_minus", null)
				if e_minus != null: atb.set_atb(c, maxf(0.0, atb_vor - float(e_minus)))     # K-998
		"kriegsruf":
			# K-360: der Ruf kostet die Aktion wie ein Zauber; der Zeitstrahl folgt der Kriegsruf-Fertigkeit.
			var rz := kriegsruf_wirken(seite, str(w.get("ruf", "")), ziel, rng)
			schritt.ergebnis = rz
			if str(rz.get("grund", "")) != "": aus.offen = true
			elif c != null:
				atb.end_action(c, "hero_spell", {"sorcery": 0})
				atb.set_atb(c, float(rz.get("atb_wert", 0.0)))
		"angriff":
			if ziel != null and ziel.lebt:
				var ha := held_angriff(seite, ziel, rng, held_glueck(seite))
				if ziel.anzahl <= 0 and ziel.lebt: ha["tod"] = gefallen(ziel)
				ha["pfeil"] = _pfeil_wirken(seite, ziel, rng)          # K-998: Verzauberter Pfeil
				schritt.ergebnis = ha
			if c != null: atb.end_action(c, "hero_attack")
		"warten":
			if c != null: atb.end_action(c, "wait")
		"wechsel":
			# I-350: Duell 3x3 -- der Held gibt seinen Zug für den Wechsel.
			var platz := int(w.get("platz", -1))
			if wechsel_erlaubt(seite, seite, platz):
				schritt.ergebnis = wechseln(seite, platz, kreaturen, neu_aufstellen)
				if c != null: atb.end_action(c, "normal")
			else:
				aus.art = "verteidigen"
				if c != null: atb.end_action(c, "hero_attack")
		_:
			aus.art = "verteidigen"
			if c != null: atb.end_action(c, "hero_attack")
	schritt["wahl"] = aus.art
	_schritt(schritt)
	return aus


## Was nach dem Zugende eines Heldenzaubers noch an der Leiste rückt. Eigene Funktion seit K-898: die Zugvorschau
## (rules/zugvorschau.gd) ruft sie mit einer Kopie der Leiste.
func leiste_nach_heldenzauber(leiste: Rules_ATB, c, seite: int, verzoegerung: float) -> void:
	# R-745: Sar-Issus (4 Teile, beim Zauberer 2) -- 10 % der Restwartezeit entfallen: f + 0,1·(1 − f)
	# [Exe: CCombatHero::vslot137_o284 0x00daea34; Daten: Magis_4_2Wizard_AfterCastATBLessPercents 10]
	var h = helden.get(seite)
	var sar_pct := absf(float(Rules_Artifacts.modifiers(h).get("spell_atb_loss_pct", 0)))
	if sar_pct == 0.0 and Rules_Artifacts.satz(h, "sar_issus") >= 2 and h != null and str(h.get("class", "")) == "Wizard":
		sar_pct = 10.0                          # der Zauberer schon mit zwei Teilen (Magis_4_2Wizard)
	if sar_pct > 0.0: leiste.set_atb(c, float(c.atb) + sar_pct / 100.0 * (1.0 - float(c.atb)))
	if verzoegerung > 0.0: leiste.shift_atb(c, -verzoegerung)   # R-100


# ============================================================ Kriegsrufe (K-360)
## Die Rufe, die der Held dieser Seite jetzt einsetzen kann -- dieselbe Form wie `einsetzbare` (K-190):
## {id, name, ziel, kosten, grund, wirkung}. `grund` leer heißt wirkbar (Rules_Kampfschreie.wirkbar:
## bekannt, Heldenstufe, Mana). Nur ein Held mit der Rassenfertigkeit Blutrage ruft.
func rufe_einsetzbar(seite: int) -> Array:
	var out: Array = []
	var h = helden.get(seite)
	if h == null: return out
	for id in Rules_Kampfschreie.bekannte(h):
		var w: Dictionary = Rules_Kampfschreie.wirkung(h, id, {"armee_kreaturen": armee_kreaturen(seite)})
		out.append({"id": id, "name": Rules_Kampfschreie.name_de(id), "ziel": str(w.get("ziel", "")),
			# R24: die Mondwoche geht mit (K div 2 bzw. 2K vor den Nachlässen) [Exe: Konst::f_00ad4bb0 -> FUN_00c76690]
			"kosten": Rules_Kampfschreie.manakosten(h, id, woche), "grund": Rules_Kampfschreie.wirkbar(h, id, -1, woche),
			"rage": Rules_Kampfschreie.rage_punkte(h, id), "wirkung": w})
	return out


## Kreaturen der Armee einer Seite (Wut der Horde): alle lebenden Stapel ohne Maschinen und Phantome.
func armee_kreaturen(seite: int) -> int:
	var n := 0
	for o in stapel:
		if o.lebt and o.seite == seite and not o.ist_maschine and not o.ist_phantom: n += o.anzahl
	return n


## Ein Kriegsruf als Handlung des Helden (K-360), aufgebaut wie `zauber_wirken`: Wirkbarkeit, Mana
## (Rules_Kampfschreie.manakosten, R24), Ziel nach `wirkung().ziel`, Wirkung nach `wirkung()`, Blutrage
## nach `rage_punkte` (R23) in den Vorrat der Seite (`rage_an`: im Port ein Vorrat je Seite),
## Zeitstrahl des Helden nach `held_atb_nach_ruf`. Liefert {id, kosten, atb_wert, treffer, ereignisse,
## rage, grund}; `grund` gesetzt heißt: nichts passiert.
##   Sammelruf: Moral +1+⌊L/8⌋ für 3 Züge auf die Armee [Daten]. Ruf des Blutes: Blutrage 10·L [Daten].
##   Beinemachen: der Held greift die eigene Einheit an (normaler Heldenangriff), sie rückt
##   +0,1+0,02·L vor und bringt 30 Blutrage [Daten; Daten-Text: 30_magie §8.1]. Fürchte die Rache:
##   Furcht mit 50 % + 5 %·(L − Zielstufe) [Fan-Messung: AoH], nicht gegen Gedankenkontroll-Immune;
##   die Flucht führt vom nächsten eigenen Stapel weg [Annahme]. Schlachtruf: Tempo +1, Angriff
##   +1+⌊L/2⌋ für einen Zug [Daten]. Wut der Horde: Schaden = Kreaturen der Armee [Daten].
func kriegsruf_wirken(seite: int, id: String, ziel, rng: RandomNumberGenerator) -> Dictionary:
	var h = helden.get(seite)
	var aus := {"id": id, "kosten": 0, "atb_wert": 0.0, "treffer": [], "ereignisse": [], "rage": 0.0, "grund": ""}
	if h == null: aus.grund = "kein Held"; return aus
	var grund := Rules_Kampfschreie.wirkbar(h, id, -1, woche)                 # R24: mit der Mondwoche
	if grund != "": aus.grund = grund; return aus
	var w: Dictionary = Rules_Kampfschreie.wirkung(h, id, {"armee_kreaturen": armee_kreaturen(seite),
		"ziel_stufe": (ziel.wert("CreatureTier") if ziel != null else 0)})
	var zielart := str(w.get("ziel", ""))
	if zielart == "eigener_stapel" and (ziel == null or ziel.seite != seite or not ziel.lebt): aus.grund = "Ziel muss ein eigener Stapel sein"; return aus
	if zielart == "feindlicher_stapel" and (ziel == null or ziel.seite == seite or not ziel.lebt): aus.grund = "Ziel muss ein Feindstapel sein"; return aus
	aus.kosten = Rules_Kampfschreie.manakosten(h, id, woche)                  # R24: Mondwoche vor den Nachlässen
	Rules_Held.von(h).mana = Rules_Held.von(h).mana - int(aus.kosten)
	var L := Rules_Kampfschreie.rufer_stufe(h)
	match id:
		Rules_Kampfschreie.SAMMELRUF:
			for s in _armee(seite):
				Rules_Effects.add(s.effekte, Rules_Effects.make(id, Rules_Kampfschreie.name_de(id), float(w.get("zuege", 3)), true, {"morale": float(w.get("moral", 1))}, 1, L))
				aus.treffer.append({"stapel": s, "art": "effekt"})
		Rules_Kampfschreie.SCHLACHTRUF:
			for s in _armee(seite):
				Rules_Effects.add(s.effekte, Rules_Effects.make(id, Rules_Kampfschreie.name_de(id), float(w.get("zuege", 1)), true, {"speed": float(w.get("tempo", 1)), "attack": float(w.get("angriff", 1))}, 1, L))
				aus.treffer.append({"stapel": s, "art": "effekt"})
		Rules_Kampfschreie.RUF_DES_BLUTES:
			aus.treffer.append({"stapel": ziel, "art": "blutrage"})
		Rules_Kampfschreie.BEINEMACHEN:
			var t := {"stapel": ziel, "art": "beinemachen"}
			if bool(w.get("held_schlaegt", false)):
				# T-960: die eigene Einheit, keine Verluste. NZ3 (R-993): eigene Handlung (Art 0x124) -- Stufe L, kein Erzfeind,
				# kein Unerträglicher Angriff, keine Betäubung; der Stampfer bleibt [Exe: Konst::f_00bcbe70 ->
				# CCombatHero::vslot2_o160; bestätigt: Emulation (nz3_word_of_the_chief, R-993)]
				var r := held_angriff(seite, ziel, rng, held_glueck(seite), false, 0, 0.0, Rules_Kampfschreie.BEINEMACHEN)
				t.schaden = int(r.schaden); t.getoetet = int(r.getoetet)
				if ziel.anzahl <= 0 and ziel.lebt: gefallen(ziel)
			if ziel.lebt and ziel.comb != null and atb != null:
				atb.shift_atb(ziel.comb, float(w.get("atb_plus", 0.0)))
				t.atb_plus = float(w.get("atb_plus", 0.0))
			aus.rage += float(w.get("rage_ziel", 0.0))
			aus.treffer.append(t)
		Rules_Kampfschreie.FUERCHTE_DIE_RACHE:
			var t2 := {"stapel": ziel, "art": "furcht", "chance": float(w.get("furcht_chance", 0.0)), "gelungen": false}
			if not ziel.hat("ABILITY_IMMUNITY_TO_MIND_CONTROL") and rng != null and rng.randf() < float(t2.chance):
				t2.gelungen = true
				var weg_von = _naechster_eigener(seite, ziel)
				if weg_von != null:
					aus.ereignisse.append(_faehigkeit_wirken(id, {"art": "furcht"}, weg_von, ziel, rng))
				elif ziel.comb != null and atb != null:
					atb.set_atb(ziel.comb, 0.0)
			aus.treffer.append(t2)
		Rules_Kampfschreie.WUT_DER_HORDE:
			var dmg := int(w.get("schaden", 0))
			var tot := schaden_anwenden(ziel, dmg)
			tote_buchen(ziel, tot, seite)                                  # T-960 (buchte die Szene nicht)
			aus.treffer.append({"stapel": ziel, "art": "schaden", "schaden": dmg, "getoetet": tot})
			if ziel.anzahl <= 0 and ziel.lebt: gefallen(ziel)
	aus.rage += Rules_Kampfschreie.rage_punkte(h, id)
	rage_hinzufuegen(seite, float(aus.rage))
	aus.atb_wert = Rules_Kampfschreie.held_atb_nach_ruf(h)
	return aus


## K-390: die Befähigungs-Handlungen des Helden in der Form der Rufe -- {id, name, ziel, kosten 0, grund,
## wirkung}. Segnung und Heulen der Todesfee einmal je Kampf [Annahme: 20_helden §3 nennt sie als
## „besondere Kampffähigkeit" ohne Zahl]; Göttliche Führung und Bannen je Zug. Die Regeln stehen in
## `segnung`, `goettliche_fuehrung`, `todesfee_heulen`, `bannen` (R-100).
const HELDENHANDLUNGEN := {
	"HERO_SKILL_PRAYER": {"name": "Segnung", "ziel": "eigene_armee", "einmal": true},
	"HERO_SKILL_ENCOURAGE": {"name": "Göttliche Führung", "ziel": "eigener_stapel", "einmal": false},
	"HERO_SKILL_DEATH_SCREAM": {"name": "Heulen der Todesfee", "ziel": "feindliche_armee", "einmal": true},
	"HERO_SKILL_UNSUMMON": {"name": "Bannen", "ziel": "feindliche_armee", "einmal": false},
	# K-999: die übrigen Befähigungs-Handlungen [Exe: Regeln::Kampf_Aktionen 0x00b77250, Zuteilung aus
	# CCastCombatSpellCmd::vslot7 0x00b72790 -- Schule SPECIAL, kein Mana, keine Zauberei-Stufe; unbestätigt].
	# `atb` = Zeitleistenwert des Helden danach (SetATB); fehlt er, gilt der Heldenangriff (0). Keine ist auf einmal je
	# Kampf begrenzt; ein Mal (`mal`) hängt je Held an höchstens einem Stapel, neu gesetzt wandert es [Exe: Kampf::f_00b56d50].
	"HERO_SKILL_HOLY_CHARGE": {"name": "Gerechte Strafe", "ziel": "eigener_stapel", "einmal": false, "atb": 0.5, "mal": true},
	"HERO_SKILL_DEMONIC_STRIKE": {"name": "Mal der Verdammten", "ziel": "feindstapel", "einmal": false, "atb": 0.5, "mal": true},
	"HERO_SKILL_SPIRIT_LINK": {"name": "Zeichen des Nekromanten", "ziel": "stapel", "einmal": false, "atb": 0.5, "mal": true},
	"HERO_SKILL_MAGIC_BOND": {"name": "Mal des Zauberers", "ziel": "stapel", "einmal": false, "atb": 0.5, "mal": true},
	"HERO_SKILL_POWERFULL_BLOW": {"name": "Gewaltiger Hieb", "ziel": "eigener_stapel", "einmal": false, "atb": 0.5, "mal": true},
	"HERO_SKILL_CONSUME_CORPSE": {"name": "Seelentrinker", "ziel": "leiche", "einmal": false, "atb": 0.0},
	"HERO_SKILL_COUNTERSPELL": {"name": "Gegenzauber", "ziel": "keins", "einmal": false, "atb": 0.0},
	"HERO_SKILL_MULTISHOT": {"name": "Pfeilregen", "ziel": "keins", "einmal": false, "atb": 0.0},
	"HERO_SKILL_REFRESH_RUNE": {"name": "Rune erneuern", "ziel": "eigener_stapel", "einmal": false, "atb": 0.0},
	# K-998: Zeitleiste 1 − ImbueArrow_ATBDropOnCast (0) = 1,0 -- der Held ist gleich wieder am Zug [Exe: Kampf_Aktionen]
	"HERO_SKILL_IMBUE_ARROW": {"name": "Verzauberter Pfeil", "ziel": "zauber", "einmal": false, "atb": 1.0},
	# K-998: Zeitleiste − MeltArtifact_ATBUsage 0,25 vom Stand vor der Handlung [Exe: 0xb79050–0xb79078]
	"HERO_SKILL_MELT_ARTIFACT": {"name": "Artefakt verzehren", "ziel": "artefakt", "einmal": false, "atb_minus": 0.25},
	# R-992: Avatar des Todes (Arantir) -- Heldenhandlung aus der Spezialisierung [Daten: Spell/Hero_Abilities/Necromancer/
	# AvatarOfDeath.xdb, MAGIC_SCHOOL_SPECIAL, TARGET_HOSTILE ohne Ziel (IsAimed false)], Mana 2·L
	# [Daten: AvatarOfDeath_ManaCostPerLevel]; Spieltext: „Der Held kann eine mysterioese Kreatur auf das Schlachtfeld
	# beschwoeren, die fuer ihn kaempft … Sollte die Kreatur sterben, verliert der Held sein gesamtes Mana“ [Daten-Text:
	# texts.zip Specializations/Necropolis/AvatarOfDeath]; einmal je Kampf und Zeitleiste wie der Heldenangriff [Annahme].
	"SPEC_AVATAR_OF_DEATH": {"name": "Avatar des Todes", "ziel": "keins", "einmal": true},
}
## R-992: Kennung der Avatar-Handlung (kein Befaehigungsschluessel: die Spezialisierung schaltet sie frei).
const AVATAR_HANDLUNG := "SPEC_AVATAR_OF_DEATH"
## K-997: Teleportangriff (+0,5 [Exe: 0xf4a0b0]); gelähmt heißt blind, gefroren, sabotiert, im Schlaf [Exe: FUN_00c79b30].
const TELEPORTANGRIFF_ATB := 0.5
const TELEPORT_LAEHMT := ["blind", "Blind", "frozen", "Sabotage", "Sleep"]
## K-997: Adlerauge -- was jeder Held in diesem Kampf gelernt hat (geht bei `szene_ergebnis` ins Buch).
var adlerauge := {0: [], 1: []}
## K-998: der Zauber des Verzauberten Pfeils je Seite ("" = keiner).
var pfeilzauber := {0: "", 1: ""}
var _handlungen_benutzt := {0: [], 1: []}
## K-999: die Male je Seite {handlung: Stapel}, der Vorrat an Tausendstel-Mana des Zeichens des Nekromanten, der
## scharfe Gegenzauber und die Reihenfolge der Tode (oberste Leiche).
var marken := {0: {}, 1: {}}
var geist_milli := {0: 0, 1: 0}
var gegenzauber_bereit := {0: false, 1: false}
var _tod_zaehler := 0
## Stufenzuschlag der Heldenschläge aus Handlungen (Gerechte Strafe, Mal der Verdammten, Gewaltiger Hieb, Pfeilregen)
## und des Unfehlbaren Schusses: Heldenstufe + 3 in der Schadenstabelle [Exe: CCombatHero::vslot2_o160 0x00daedb0; bestätigt: Emulation (r111_heldenschlag, 11011 Fälle, R-998)].
const HELDENSCHLAG_STUFEN := 3
## Gerechte Strafe mit Turnierkämpfer: +1 % je Heldenstufe [Daten: DefaultStats.xdb CavalryCommander_HolyChargeBonus 0,01;
## Exe: CCombatHero::vslot2_o160 liest Konst+0x810 und klemmt die Konstante (nicht L) auf 0..100 ueber Kampf::f_00b807e0;
## bestätigt: Emulation (r111_heldenschlag, R-998)].
const GERECHTE_STRAFE_JE_STUFE := 0.01
func heldenhandlungen(seite: int) -> Array:
	var out: Array = []
	var h = helden.get(seite)
	if h == null: return out
	for id in HELDENHANDLUNGEN:
		if id == AVATAR_HANDLUNG:
			if Rules_Held.von(h).specialization != "AvatarOfDeath": continue       # R-992
		elif not Rules_Skills.wirkt(h, id): continue
		var e: Dictionary = HELDENHANDLUNGEN[id]
		var kosten := Rules_Modifiers.avatar_mana(Rules_Held.von(h).level) if id == AVATAR_HANDLUNG else 0
		var grund := ""
		if bool(e.einmal) and Array(_handlungen_benutzt[seite]).has(id): grund = "schon eingesetzt"
		elif kosten > 0 and Rules_Held.von(h).mana < kosten: grund = "zu wenig Mana"
		elif id == "HERO_SKILL_UNSUMMON" and not stapel.any(func(o): return o.lebt and o.seite != seite and (o.gerufen or o.ist_phantom)): grund = "kein Beschworener"
		elif id == "HERO_SKILL_MULTISHOT" and multischuss_ziele(seite).is_empty(): grund = "kein Erzfeind auf dem Feld"
		elif id == "HERO_SKILL_COUNTERSPELL" and bool(gegenzauber_bereit[seite]): grund = "schon bereit"
		elif id == "HERO_SKILL_CONSUME_CORPSE" and leichen().is_empty(): grund = "keine Leiche"
		elif id == "HERO_SKILL_REFRESH_RUNE" and not stapel.any(func(o): return o.lebt and o.seite == seite and not o.runen_benutzt.is_empty()): grund = "keine gewirkte Rune"
		elif id == "HERO_SKILL_IMBUE_ARROW" and pfeilzauber_liste(seite).is_empty(): grund = "kein Zauber für den Pfeil"
		elif id == "HERO_SKILL_MELT_ARTIFACT" and artefakt_ziele(seite).is_empty(): grund = "kein Stapel mit Mini-Artefakt zu heilen"
		out.append({"id": id, "name": str(e.name), "ziel": str(e.ziel), "kosten": kosten, "grund": grund, "wirkung": {}})
	return out


## K-390: eine Befähigungs-Handlung ausführen. Liefert {id, grund, treffer|betroffene}.
func heldenhandlung_wirken(seite: int, id: String, ziel, _rng: RandomNumberGenerator, zauber: String = "") -> Dictionary:
	var aus := {"id": id, "grund": "", "betroffene": []}
	var eintrag := {}
	for e in heldenhandlungen(seite):
		if str(e.id) == id: eintrag = e
	if eintrag.is_empty(): aus.grund = "keine Handlung des Helden"; return aus
	if str(eintrag.grund) != "": aus.grund = str(eintrag.grund); return aus
	match id:
		"HERO_SKILL_PRAYER": aus.betroffene = segnung(seite)
		"HERO_SKILL_ENCOURAGE":
			if ziel == null or ziel.seite != seite or not ziel.lebt: aus.grund = "Ziel muss ein eigener Stapel sein"; return aus
			# R45 (1): die Zielpruefung lehnt Untote, Mechanische und gelaehmte Ziele ab (Blind, Frozen, Sabotage, Schlafstreich
			# wie FUN_00c79b30 = TELEPORT_LAEHMT, dazu eine Verfuehrung) -- COMBAT_CANT_CAST_SPELL_IMMUNITY. Vorbedingung: 0x34
			# ist die Zaubernummer dieser Heldenhandlung [Annahme]; die Verfuehrungsliste FUN_00c79b80 war gestummelt.
			# [Exe: Kampf::f_00b817f0 Fall 0x34; bestätigt: Emulation (r45_zielpruefung, R-993)]
			if ziel.hat("ABILITY_UNDEAD") or ziel.hat("ABILITY_MECHANICAL") or Rules_Effects.has(ziel.effekte, VERFUEHRT) \
					or TELEPORT_LAEHMT.any(func(f): return Rules_Effects.flag(ziel.effekte, f) or Rules_Effects.has(ziel.effekte, f)):
				aus.grund = "Ziel ist immun"; return aus
			aus.atb_plus = goettliche_fuehrung(ziel)
			aus.betroffene = [ziel]
		"HERO_SKILL_DEATH_SCREAM": aus.betroffene = todesfee_heulen(seite)
		"HERO_SKILL_UNSUMMON": aus.betroffene = bannen(seite)
		_:
			var g := _handlung_k999(seite, id, ziel, _rng, aus, zauber)
			if g != "": aus.grund = g; return aus
	if bool(HELDENHANDLUNGEN[id].einmal): _handlungen_benutzt[seite].append(id)
	return aus


## K-999: die Handlungen aus Kampf_Aktionen. Liefert einen Grund, wenn es nicht geht (dann ändert sich nichts).
func _handlung_k999(seite: int, id: String, ziel, rng: RandomNumberGenerator, aus: Dictionary, zauber: String = "") -> String:
	var e: Dictionary = HELDENHANDLUNGEN[id]
	var zielart := str(e.get("ziel", ""))
	if zielart in ["eigener_stapel", "feindstapel", "stapel"]:
		if ziel == null or not ziel.lebt: return "Ziel muss ein lebender Stapel sein"
		# Kriegsmaschinen nimmt keine Handlung an [Exe: Kampf::f_00b817f0, COMBAT_CANT_CAST_SPELL_ON_WAR_MACHINE]
		if ziel.ist_maschine: return "nicht auf Kriegsmaschinen"
		if zielart == "eigener_stapel" and ziel.seite != seite: return "Ziel muss ein eigener Stapel sein"
		if zielart == "feindstapel" and ziel.seite == seite: return "Ziel muss ein Feindstapel sein"
	if bool(e.get("mal", false)):
		marken[seite][id] = ziel
		aus.betroffene = [ziel]
		aus["mal"] = true
		return ""
	match id:
		"HERO_SKILL_CONSUME_CORPSE":
			if ziel == null or ziel.lebt or ziel.leiche_weg or ziel.ist_maschine: return "Ziel muss eine Leiche sein"
			if leiche_auf(ziel.feld) != ziel: return "nur die oberste Leiche"
			var mana := seelentrinker_mana(seite, ziel)
			var h = helden[seite]
			Rules_Held.von(h).mana = Rules_Held.von(h).mana + mana
			ziel.leiche_weg = true
			aus.betroffene = [ziel]
			aus["mana"] = mana
			aus["leiche"] = ziel
			if Rules_Skills.wirkt(h, "HERO_SKILL_EXPLODING_CORPSES"): aus["seelenfeuer"] = _seelenfeuer(seite, ziel, rng)
		"HERO_SKILL_MELT_ARTIFACT":
			if ziel == null or not artefakt_ziele(seite).has(ziel): return "Ziel muss ein eigener Stapel mit Mini-Artefakt sein"
			if not ziel.lebt and versperrt(ziel.feld, ziel.groesse, null): return "das Feld der Leiche ist besetzt"
			var heil := artefakt_heilung(seite, ziel)
			# Erst die Heilung, dann ist das Artefakt weg samt Boni; überzählige TP der Spitze gehen verloren [Exe: 0xb78e67]
			var mtp := int(ziel.mini_bonus.get("tp", 0))
			ziel.miniartefakt = null
			ziel.mini_bonus = {}
			if mtp > 0:
				ziel.tp_je = maxi(1, ziel.tp_je - mtp)
				ziel.tp_spitze = mini(ziel.tp_spitze, ziel.tp_je)
			var vorher: int = ziel.anzahl
			var belebt: bool = not ziel.lebt
			if belebt: _wiederbeleben(ziel)
			aus["geheilt"] = heilen(ziel, heil, true)
			aus["erweckt"] = ziel.anzahl - vorher
			aus["belebt"] = belebt
			aus["heilung"] = heil
			aus.betroffene = [ziel]
		"HERO_SKILL_COUNTERSPELL":
			gegenzauber_bereit[seite] = true
		"HERO_SKILL_MULTISHOT":
			var ziele := multischuss_ziele(seite)
			var schlaege: Array = []
			for z in ziele:
				var hs := _heldenschlag(seite, z, id, rng)
				schlaege.append(hs)
			aus.betroffene = ziele
			aus["schlaege"] = schlaege
		"HERO_SKILL_REFRESH_RUNE":
			if ziel == null or not ziel.lebt or ziel.seite != seite: return "Ziel muss ein eigener Stapel sein"
			if ziel.runen_benutzt.is_empty(): return "keine gewirkte Rune"
			# Eine der gewirkten Runen, zufällig, wird wieder frei [Exe: FUN_00c63d40, FUN_00d52570; die Starke Rune
			# (0x99) hat dort einen eigenen Zweig, der Port gibt die Rune wie ohne sie frei].
			var i := rng.randi_range(0, ziel.runen_benutzt.size() - 1) if rng != null else 0
			var rid := str(ziel.runen_benutzt[i])
			ziel.runen_benutzt.remove_at(i)
			aus.betroffene = [ziel]
			aus["rune"] = rid
		"HERO_SKILL_IMBUE_ARROW":
			if not pfeilzauber_liste(seite).has(zauber): return "dieser Zauber passt nicht auf den Pfeil"
			pfeilzauber[seite] = zauber
			aus["zauber"] = zauber
		"SPEC_AVATAR_OF_DEATH":
			# R-992: der Avatar erscheint als gerufener Stapel neben dem ersten eigenen Stapel (Werte Rules_Modifiers.avatar_des_todes,
			# Prototyp Schattendrache aus `kreaturen`); das Mana geht erst, wenn er Platz fand.
			var hv = helden[seite]
			var L := maxi(1, Rules_Held.von(hv).level)
			var eff: Dictionary = Rules_Modifiers.hero_effective(hv)
			var d := Rules_Modifiers.avatar_des_todes(L, int(eff.spellpower), int(eff.knowledge),
				Dictionary(kreaturen.get(Rules_Modifiers.AVATAR_PROTOTYP, {})))
			var neu = _beschwoeren(seite, Rules_Modifiers.AVATAR_PROTOTYP, d, 1, Vector2i(-1, -1), "AvatarOfDeath")
			if neu == null: return "kein Platz fuer den Avatar"
			Rules_Held.von(hv).mana = Rules_Held.von(hv).mana - Rules_Modifiers.avatar_mana(L)
			aus.betroffene = [neu]
			aus["avatar"] = neu
			aus["mana"] = Rules_Modifiers.avatar_mana(L)
		_: return "keine Handlung des Helden"
	return ""


## K-998: was der Verzauberte Pfeil tragen kann [Exe: FUN_00ad4950, dieselbe Prüfung im Buch]: jeder bekannte gezielte
## Zauber einer gewöhnlichen Schule, der nicht auf Freunde zielt -- auch Flächenzauber (um das Ziel), außer Landmine,
## Arkaner Kristall, Insektenstock und Klingenbarriere. Der Text nennt nur Destruktiv und Dunkel; der Code prüft die
## Schule nicht. Massenzauber lässt der Port weg [Annahme: das Feld IsAimed fehlt in data/spells.json].
const PFEIL_OHNE := ["Land_Mine", "Arcane_Crystal", "Summon_Hive", "Blade_Barrier"]
func pfeilzauber_liste(seite: int) -> Array:
	var h = helden.get(seite)
	if h == null: return []
	var aus: Array = []
	for id in Rules_Held.von(h).zauber_lesen():
		var sp := Rules_Magic.spell(str(id))
		if sp.is_empty() or str(sp.get("school", "")) in ["", "SPECIAL", "NONE"]: continue
		if PFEIL_OHNE.has(str(id)) or PFEIL_OHNE.has(str(sp.get("base", id))): continue
		if bool(sp.get("mass", false)) or Rules_Magic.hits_all(str(id)): continue
		if str(sp.get("target", "")) == "FRIEND": continue
		if not Rules_Magic.valid_target(str(id), seite, 1 - seite) and not Rules_Magic.is_area(str(id)): continue
		aus.append(str(id))
	return aus


## K-998: der gespeicherte Pfeilzauber auf `ziel` nach dem Schaden des Schusses, zum vollen Preis aus dem Mana des
## Helden; reicht es nicht, fliegt der Schuss ohne Zauber, der Zauber bleibt gespeichert [Exe: Kampf::f_00b7b320, 0xdae6c0].
## Liefert den Zauberstand, {"zu_wenig": true} oder {}.
func _pfeil_wirken(seite: int, ziel, rng: RandomNumberGenerator) -> Dictionary:
	var id := str(pfeilzauber.get(seite, ""))
	var h = helden.get(seite)
	if id == "" or h == null or ziel == null or not ziel.lebt or ziel.anzahl <= 0: return {}
	var kosten := Rules_Magic.mana_cost_for(h, id, woche, null, helden[1 - seite], energiekanal(seite))
	if Rules_Held.von(h).mana < kosten:
		return {"zu_wenig": true, "id": id}
	var z := zauber_anwenden(zauber_beginnen(seite, id, ziel, ziel.feld, rng, true), rng)
	zauber_toten_buchen(z)
	z["pfeil"] = true
	return z


## K-999: Mana aus einer Leiche: Trefferpunkte des Stapels / 30, mindestens 1, höchstens bis zum Höchstwert
## [Exe: Konst::f_00b7fd70 0x00b7fd70; Daten: DemonLord/ConsumeCorpseHPForOneMana 30; Annahme: die Trefferpunkte sind die
## Anfangsstärke des Stapels (Anfangszahl × TP), der Code liest ein Stapelfeld 0xc].
func seelentrinker_mana(seite: int, leiche: Stapel) -> int:
	var h = helden[seite]
	if h == null: return 0
	var je := clampf(Rules_Skills.zahl("HERO_SKILL_CONSUME_CORPSE", "tp_je_mana", 30.0), 0.1, 1000.0)
	var tp := maxi(1, leiche.start_anzahl) * maxi(1, leiche.tp_je)
	var mana := maxi(1, int(floor(float(tp) / je)))
	return clampi(mana, 0, maxi(0, Rules_Magic.max_mana(h) - Rules_Held.von(h).mana))


## K-998: Artefakt verzehren -- eigene Stapel mit Mini-Artefakt, lebend oder als oberste Leiche, denen etwas fehlt
## (Spitze unter den TP oder weniger als die Anfangszahl) [Exe: Kampf::f_00b866d0, vslot 0x1fc, Kampf::f_00b86640].
func artefakt_ziele(seite: int) -> Array:
	var aus: Array = []
	for s in stapel:
		if s.seite != seite or s.miniartefakt == null or s.ist_maschine or s.ist_phantom or s.gerufen: continue
		if not s.lebt and (s.leiche_weg or leiche_auf(s.feld) != s): continue
		if s.lebt and s.anzahl >= s.start_anzahl and s.tp_spitze >= s.tp_je: continue
		aus.append(s)
	return aus


## K-998: Heilung = Heldenstufe × 10 × (Wirkungen des Mini-Artefakts + 1) [Exe: Konst::f_00b7dc60; Daten:
## MeltArtifact_HealPerArtifactEffectPerHeroLevel 10].
func artefakt_heilung(seite: int, s: Stapel) -> int:
	var h = helden.get(seite)
	if h == null or s.miniartefakt == null: return 0
	var wirkungen := Array((s.miniartefakt as Dictionary).get("wirkungen", [])).size() if s.miniartefakt is Dictionary else 0
	return Rules_Held.von(h).level * int(Rules_Skills.zahl("HERO_SKILL_MELT_ARTIFACT", "heilung_je_stufe", 10.0)) * (wirkungen + 1)


## K-952: Darf diese Leiche für Auferstehung / Tote erwecken (CanSelectDead [Daten: Spell.json]) zurückkommen? Ein ganz
## gefallener Stapel ohne Phantom, Herbeigerufene, Maschinen und fremde Armee im Duell; die Leiche liegt noch (nicht
## verzehrt, `leiche_weg`) und ihr Feld ist frei (wie bei Artefakt schmelzen, K-998).
func leiche_aufweckbar(s: Stapel) -> bool:
	if s == null or s.lebt or s.ist_phantom or s.gerufen or s.ist_maschine or s.start_anzahl <= 0 or s.leiche_weg: return false
	if andere_armee(s) or s.abwesend() or leiche_auf(s.feld) != s: return false      # nur die oberste Leiche
	return not versperrt(s.feld, s.groesse, null)


## K-998: eine Leiche steht wieder auf (ohne Kreaturen -- die bringt die Heilung): Feld belegen, in die Zeitleiste zurück.
func _wiederbeleben(s: Stapel) -> void:
	s.lebt = true
	s.anzahl = 0
	s.tp_spitze = 0
	if s.comb != null: s.comb.alive = true
	belegen(s)


## K-998: Seelenfeuer -- die verzehrte Leiche explodiert als Feuerball (0x11f wird zu SPELL_FIREBALL) um ihr Feld, 3 × 3,
## trifft beide Seiten; Meisterschaft der Destruktivmagie des Helden, die Zauberkraft ist die der Leiche nach der
## Kreaturformel [Exe: Konst::f_00b7fd70 0xb80188, FUN_00d608c0 0xd6098c, FUN_00abb950] -- für einen toten Stapel
## 1 [Annahme: Zahl im letzten Zustand 0]. Widerstand und Feuerimmunität wie bei jedem Zauber.
const SEELENFEUER_KRAFT := 1
func _seelenfeuer(seite: int, leiche: Stapel, rng: RandomNumberGenerator) -> Dictionary:
	var h = helden[seite]
	var gegner = helden[1 - seite]
	var ziele: Array = []
	for c in Rules_Magic.area_cells("Fireball", leiche.feld):
		var o = besetzt.get(c)
		if o != null and o.lebt and not ziele.has(o): ziele.append(o)
	var z := {"id": "Fireball", "seite": seite, "basis": "Fireball", "kosten": 0, "mana": Rules_Held.von(h).mana,
		"meisterschaft": Rules_Magic.wirk_meisterschaft(h, "DESTRUCTIVE", gegner), "zauberkraft": SEELENFEUER_KRAFT,
		"ziele": ziele, "feld": leiche.feld, "atb_art": "hero_spell", "zauberei": 0, "treffer": [], "getroffen": false,
		"seelenfeuer": true}
	z = zauber_anwenden(z, rng)
	zauber_toten_buchen(z)
	return z


## K-999: die Leichen auf dem Feld (gefallen, nicht verzehrt, keine Maschinen, keine Phantome).
func leichen() -> Array:
	return stapel.filter(func(o): return not o.lebt and not o.leiche_weg and not o.ist_maschine and not o.ist_phantom)


## K-999: die oberste Leiche auf einem Feld -- die zuletzt gefallene [Exe: Kampf::f_00b7e300].
func leiche_auf(feld: Vector2i):
	var beste = null
	for o in leichen():
		if not o.felder().has(feld): continue
		if beste == null or o.tod_folge > beste.tod_folge: beste = o
	return beste


## K-999: Pfeilregen trifft jeden Feindstapel, dessen Kreatur auf der Erzfeindliste des Helden steht
## [Exe: Kampf::f_00b81320].
func multischuss_ziele(seite: int) -> Array:
	var h = helden.get(seite)
	if h == null: return []
	return stapel.filter(func(o): return o.lebt and o.anzahl > 0 and o.seite != seite and not o.ist_maschine \
		and Rules_Rassen.ist_erzfeind(h, o.key, o.daten))


## K-997: Adlerauge -- jeder Zauber im Kampf (Held oder Kreatur) wird jedem Helden gezeigt, der ihn nicht selbst wirkt:
## mit der Befähigung, ohne ihn zu kennen und wenn er ihn lernen dürfte (Schulstufe), merkt er ihn sich -- ohne Wurf,
## ohne weitere Grenze [Exe: Kampf::f_00bd2070 aus Kampf::f_00bd0b20, CHero vslot 0xdc/0xe4]. Ins Buch kommt er nach dem
## Kampf (`szene_ergebnis`) [Annahme: den Leser der Liste hat der Befund nicht gefunden]. Kriegsrufe laufen nicht hier.
func _adlerauge_sieht(seite_wirkend: int, id: String, held_wirkt: bool) -> void:
	var sp := Rules_Magic.spell(id)
	if sp.is_empty() or str(sp.get("school", "")) in ["", "SPECIAL", "NONE"]: return
	var basis := str(sp.get("base", id))
	for s in [0, 1]:
		if held_wirkt and s == seite_wirkend: continue
		var h = helden.get(s)
		if h == null or not Rules_Skills.wirkt(h, "HERO_SKILL_EAGLE_EYE"): continue
		if Rules_Held.von(h).zauber_lesen().has(basis) or Array(adlerauge[s]).has(basis): continue
		if not Rules_Magic.can_learn(h, basis): continue
		adlerauge[s].append(basis)


## K-999: das Mal einer Handlung der Seite, solange sein Stapel lebt und der Held im Kampf ist
## [Exe: Kampf::f_00b56cd0].
func mal_von(seite: int, id: String):
	if helden.get(seite) == null: return null
	var s = marken[seite].get(id)
	if s == null or not s.lebt or s.anzahl <= 0: return null
	return s


## K-999: ein Heldenschlag aus einer Handlung -- der Heldenangriff mit Stufe + 3, Gerechte Strafe mit Turnierkämpfer
## (× (1 + 1 %·L) in float32, abgeschnitten, [Exe: Konst+0x810 CavalryCommander_HolyChargeBonus]) und Racheengel (× 3 auf
## die abgeschnittene Zahl, [Exe: 0x00daf055]) -- beides rechnet `heldenschlag_kette` über `handlung` (R-998, R111) --,
## Gewaltiger Hieb mit +10 % Chance auf den doppelten Schlag [Exe: Konst::f_00bcbe70; Daten: PowerfullBlow_ChanceToCritical].
## Bucht den Tod und legt den Schritt "heldenschlag" ab.
func _heldenschlag(seite: int, ziel: Stapel, handlung: String, rng: RandomNumberGenerator) -> Dictionary:
	var h = helden.get(seite)
	if h == null or ziel == null or not ziel.lebt or ziel.anzahl <= 0: return {}
	var krit := 0.0
	if handlung == "HERO_SKILL_POWERFULL_BLOW": krit = Rules_Skills.zahl("HERO_SKILL_POWERFULL_BLOW", "kritisch", 0.1)
	var ha := held_angriff(seite, ziel, rng, held_glueck(seite), true, HELDENSCHLAG_STUFEN, krit, handlung, false)
	if ziel.anzahl <= 0 and ziel.lebt: ha["tod"] = gefallen(ziel)
	if handlung == "HERO_SKILL_MULTISHOT": ha["pfeil"] = _pfeil_wirken(seite, ziel, rng)     # K-998
	ha["stapel"] = ziel
	ha["handlung"] = handlung
	ha["seite"] = seite
	_schritt({"art": "heldenschlag", "stapel": ziel, "seite": seite, "handlung": handlung, "schaden": int(ha.schaden),
		"getoetet": int(ha.getoetet), "kritisch": bool(ha.get("kritisch", false)), "tod": ha.get("tod"),
		"pfeil": ha.get("pfeil", {})})
	return ha


## K-999: nach dem Angriffsbefehl eines Stapels [Exe: Regeln::Angriff_Befehl -> Kampf::f_00bcb960]: der Held mit dem
## Gewaltigen Hieb auf dem Angreifer schlägt dasselbe Ziel, der Held mit der Gerechten Strafe auf dem Ziel schlägt den
## Angreifer. Einmal je Befehl, auch beim Schuss [Annahme: die Nahkampfbedingung des Codes ist nicht aufgelöst].
func _marken_nach_angriff(att: Stapel, def: Stapel, rng: RandomNumberGenerator) -> void:
	if att == null or def == null: return
	var hieb = mal_von(att.seite, "HERO_SKILL_POWERFULL_BLOW")
	if hieb == att and def.seite != att.seite and def.lebt: _heldenschlag(att.seite, def, "HERO_SKILL_POWERFULL_BLOW", rng)
	var schutz = mal_von(def.seite, "HERO_SKILL_HOLY_CHARGE")
	if schutz == def and att.seite != def.seite and att.lebt: _heldenschlag(def.seite, att, "HERO_SKILL_HOLY_CHARGE", rng)


## K-999: Mal der Verdammten -- greift der gezeichnete Stapel an, vergilt oder wirkt er, schlägt der zeichnende Held ihn
## [Exe: Kampf::f_00bbcf30, Regeln::Schlag_Schaden, Kampf::f_00b75eb0].
func _verdammten_mal(s: Stapel, rng: RandomNumberGenerator) -> void:
	if s == null or not s.lebt: return
	var andere := 1 - s.seite
	if mal_von(andere, "HERO_SKILL_DEMONIC_STRIKE") == s: _heldenschlag(andere, s, "HERO_SKILL_DEMONIC_STRIKE", rng)


## K-999: Zeichen des Nekromanten -- erleidet der gezeichnete Stapel Schaden und überlebt, zieht der Held 1 Mana je 75 TP;
## Bruchteile bleiben als Tausendstel stehen, über den Höchstwert hinaus nichts [Exe: Konst::f_00b6b890, AddManaMilli
## 0x00daebf0; Daten: Necromancer/SpiritLink_HPForOneMana 75].
func _geistbindung(def: Stapel, dmg: int) -> void:
	for seite in [0, 1]:
		if mal_von(seite, "HERO_SKILL_SPIRIT_LINK") != def: continue
		var h = helden[seite]
		var je := maxf(1.0, Rules_Skills.zahl("HERO_SKILL_SPIRIT_LINK", "tp_je_mana", 75.0))
		geist_milli[seite] = int(geist_milli[seite]) + int(floor(float(dmg) * 1000.0 / je))
		var ganz := int(geist_milli[seite] / 1000)
		if ganz <= 0: continue
		geist_milli[seite] = int(geist_milli[seite]) - ganz * 1000
		var hoch := Rules_Magic.max_mana(h)
		if Rules_Held.von(h).mana < hoch: Rules_Held.von(h).mana = mini(hoch, Rules_Held.von(h).mana + ganz)


## K-999: Gegenzauber -- wirkt der Gegner einen Zauber und hat der bereite Held mindestens das Doppelte der Kosten,
## zahlt er es, und der Zauber verpufft [Exe: Kampf::f_00b87e00, Konst::f_00b75840]. Mit zu wenig Mana bleibt er
## bereit [Annahme]. Der Wirkende hat sein Mana schon bezahlt [Annahme].
func _gegenzauber(seite_wirkend: int, kosten: int) -> bool:
	var andere := 1 - seite_wirkend
	var h = helden.get(andere)
	if h == null or not bool(gegenzauber_bereit[andere]): return false
	var preis := 2 * maxi(0, kosten)
	if Rules_Held.von(h).mana < preis: return false
	Rules_Held.von(h).mana = Rules_Held.von(h).mana - preis
	gegenzauber_bereit[andere] = false
	return true


## K-999: Mal des Zauberers -- nach jedem Zauber des Helden wird er auf den gezeichneten Stapel noch einmal gewirkt, mit
## neuem Mana; war der Gezeichnete das Ziel, trifft ihn der Zauber zweimal. Nicht für Massenzauber, Flächen, Teleport
## und Hypnose [Exe: Kampf::f_00b75eb0]. Liefert den zweiten Zauberstand oder {}.
const BINDUNG_OHNE := ["Teleport", "Hypnotize"]
func _bindung_nachwirken(seite: int, z: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var gebunden = mal_von(seite, "HERO_SKILL_MAGIC_BOND")
	if gebunden == null or bool(z.get("abgelehnt", false)) or bool(z.get("gekontert", false)): return {}
	var id := str(z.get("id", ""))
	var sp := Rules_Magic.spell(id)
	if bool(sp.get("mass", false)) or Rules_Magic.is_area(id) or Rules_Magic.hits_all(id): return {}
	if BINDUNG_OHNE.has(id) or BINDUNG_OHNE.has(str(sp.get("base", id))): return {}
	if not Rules_Magic.valid_target(id, seite, gebunden.seite): return {}
	var h = helden[seite]
	var kosten := Rules_Magic.mana_cost_for(h, id, woche, null, helden[1 - seite], energiekanal(seite))
	if Rules_Held.von(h).mana < kosten: return {}
	var z2 := zauber_anwenden(zauber_beginnen(seite, id, gebunden, gebunden.feld, rng, true), rng)
	zauber_toten_buchen(z2)
	z2["bindung"] = true
	return z2


## Lebende Truppen einer Seite (keine Maschinen).
func _armee(seite: int) -> Array:
	var out: Array = []
	for o in stapel:
		if o.lebt and o.seite == seite and not o.ist_maschine: out.append(o)
	return out


## Nächster lebender eigener Stapel zu `s` -- wovor der Gefürchtete flieht.
func _naechster_eigener(seite: int, s: Stapel):
	var bester = null
	var beste := 999
	for o in stapel:
		if not o.lebt or o.seite != seite or o.ist_maschine or o == s: continue
		var d := abstand(s, o)
		if d < beste: beste = d; bester = o
	return bester


## Blutrage-Punkte in den Vorrat der Seite (K-360): Blutfeuer ×1,5 wie bei jedem Gewinn [Annahme],
## dann die Stufen nachziehen. Ohne Blutrage-Fertigkeit nichts.
func rage_hinzufuegen(seite: int, rp: float) -> float:
	if rp == 0.0 or Rules_Rassen.fertigkeit(helden[seite]) != "HERO_SKILL_DEMONIC_RAGE": return float(rage[seite])
	if Rules_Skills.wirkt(helden[seite], "HERO_SKILL_POWER_OF_BLOOD"): rp *= Rules_Skills.zahl("HERO_SKILL_POWER_OF_BLOOD", "faktor", 1.0)
	rage[seite] = maxf(0.0, float(rage[seite]) + rp)
	rage_pruefen(seite)
	return float(rage[seite])


# ============================================================ Feigheit (K-620)
## „Wenn diese Kreatur Schaden durch einen Nahkampfangriff erleidet, versucht sie zum naechsten unbesetzten Feld
## innerhalb ihrer Bewegungsreichweite zu fliehen.“ [Daten: Text]. Das Fluchtfeld waehlt das Original mit einer
## Bewertung je erreichbarem Feld, der **kleinste** Wert gewinnt, bei Gleichstand der Zufall
## [Exe: FUN_00d842c0; bestaetigt: Emulation (r87_feigheit, 4584 Faelle, R-998); Auswahl FUN_00d84030 unbestaetigt]:
##   Grundwert   (Reichweite - Weglaenge) + 1       -- weiter weg ist besser
##   ausgeschlossen: das eigene Feld und jedes Feld neben dem Angreifer
##   + 2 x Reichweite, wenn das Feld neben einem anderen Feind liegt
##   + Reichweite, wenn das Feld nicht zur eigenen Feldseite fuehrt (Angreifer links, Verteidiger rechts)
##   R-998: die Aufschlaege sind 2R und R (einmal, nicht je Feind), nicht 2d und d -- das Dekompilat liest d
##   (Ghidra-Fehler: bei 0x00d8445e haelt ebp R, d ist ueberschrieben). Die Felder ordnen sich damit erst
##   nachbarfrei, dann eigene Seite, dann moeglichst weit.
## Im Original floh jeder Goblinstapel so an den rechten Feldrand oder in die Ecke (I-430, kampf_008). Die Reichweite
## ist die des Ports (`erreichbar`, Tempo in Feldern) statt der doppelten Weglaengeneinheiten des Originals [Annahme].
const FEIGHEIT_NACHBAR_AUFSCHLAG := 2.0
const FEIGHEIT_SEITE_AUFSCHLAG := 1.0


## Bewertung eines Fluchtfeldes (INF = ausgeschlossen).
func feigheit_bewertung(s: Stapel, angreifer: Stapel, feld: Vector2i, weg: float, reichweite: float) -> float:
	if feld == s.feld: return INF
	var alt := s.feld
	s.feld = feld
	var am_angreifer := angreifer != null and angreifer.lebt and angrenzend(s, angreifer)
	var an_feinden := false
	for o in stapel:
		if o == angreifer or not o.lebt or o.seite == s.seite or o.ist_maschine: continue
		if angrenzend(s, o): an_feinden = true
	s.feld = alt
	if am_angreifer: return INF
	var wert := (reichweite - weg) + 1.0
	if an_feinden: wert += FEIGHEIT_NACHBAR_AUFSCHLAG * reichweite      # R-998: 2R, nicht 2d (R87)
	var zur_eigenen_seite := feld.x < s.feld.x if s.seite == 0 else feld.x > s.feld.x
	if not zur_eigenen_seite: wert += FEIGHEIT_SEITE_AUFSCHLAG * reichweite      # R-998: R, nicht d (R87)
	return wert


## Das Fluchtfeld: der kleinste Wert unter den erreichbaren Feldern, Gleichstand per Zufall (ohne `rng` das erste).
## null, wenn keines taugt.
func feigheit_fluchtfeld(s: Stapel, angreifer: Stapel, rng: RandomNumberGenerator = null):
	var erreichbare := erreichbar(s)
	var reichweite := float(s.eff_tempo())
	var bester := INF
	var kandidaten: Array = []
	for feld in erreichbare:
		var w := feigheit_bewertung(s, angreifer, feld, float(erreichbare[feld].kosten), reichweite)
		if w == INF: continue
		if w < bester - 1e-9:
			bester = w
			kandidaten = [feld]
		elif absf(w - bester) <= 1e-9:
			kandidaten.append(feld)
	if kandidaten.is_empty(): return null
	kandidaten.sort()
	return kandidaten[rng.randi_range(0, kandidaten.size() - 1)] if rng != null else kandidaten[0]


## Alle Stapel, deren Feigheit ausgeloest wurde, fliehen jetzt. Liefert [{stapel, von, nach}] -- `nach` ist null,
## wenn kein Feld taugte. Jede Flucht bringt der eigenen Seite Blutrage (`UseCowardiceRP`) [Annahme: Ausloeser ist die
## Flucht; das Dekompilat knuepft den Zuwachs an das Ergebnis des Fluchtaufrufs].
func feigheit_fluchten(rng: RandomNumberGenerator = null) -> Array:
	var aus: Array = []
	for s in stapel:
		if s.feige_vor == null: continue
		var vor = s.feige_vor
		s.feige_vor = null
		if not s.lebt or s.anzahl <= 0 or not s.hat("ABILITY_COWARDICE"): continue
		var von: Vector2i = s.feld
		var nach = feigheit_fluchtfeld(s, vor, rng)
		if nach != null:
			var weg := pfad(erreichbar(s), nach)
			setzen(s, nach)
			brennende_erde(s)
			feld_betreten(s)
			rage_zufuehren(s.seite, "feigheit")
			aus.append({"stapel": s, "von": von, "nach": nach, "weg": weg})
		else:
			aus.append({"stapel": s, "von": von, "nach": null, "weg": []})
	return aus


# ============================================================ Kreaturzauber (K-640)
## Zauberkreaturen wirken die echten Zauber aus `KnownSpells` (die `SPELL_ABILITY_*` laufen als aktivierte Faehigkeiten,
## K-190). Der Zauberweg ist der des Helden (`zauber_anwenden`), mit der Kreatur als Zaubernder:
##   Meisterschaft  `Mastery` des Eintrags, None/Basic/Advanced/Expert = Spalte 0..3 [Daten: creatures.json]
##   Zauberkraft    trunc(21 * log10(10 + (10 * N div Wochenzuwachs)) - 22 + 0,01) in float32, mindestens 1
##                  [Fan-Messung: Fan-Handbuch 3.0 S. 312, 50_offene_fragen_geklaert §8; Exe: FUN_00abb950;
##                  bestätigt: Emulation (r121_gluecksrad, R-993)]
##   Manakosten     der Grundpreis des Zaubers (`spells.json cost`) aus dem Kreaturenmana (K-590) [Annahme: Grundpreis];
##                  *Veredeltes Mana* des eigenen Helden halbiert ihn [Daten: Text „kosten nur die Hälfte des üblichen
##                  Manas“; abgerundet, mindestens 1: Annahme]
##   Zugende        der Zauber kostet die Aktion wie ein Angriff [Annahme]
## *Manastoss* eines feindlichen Helden trifft den Zaubernden danach mit 10 x Heldenstufe [Daten: Text „Jedesmal, wenn
## eine feindliche Kreatur einen Zauber wirkt, erleidet sie Schaden in Höhe des Zehnfachen der Heldenstufe“;
## Ranger/SunFireDamagePerHeroLevel 10].
const KREATURZAUBER_MEISTERSCHAFT := {"MASTERY_NONE": 0, "MASTERY_BASIC": 1, "MASTERY_ADVANCED": 2, "MASTERY_EXPERT": 3}
## `SPELL_*` -> Kennung in spells.json, gelesen aus `RefTables/UndividedSpells.xdb` (Dateiname des Zaubers) [Daten].
const KREATURZAUBER_IDS := {
	"SPELL_ANIMATE_DEAD": "Animate_Dead", "SPELL_BLESS": "Bless", "SPELL_BLOODLUST": "Bloodlust",
	"SPELL_CHAIN_LIGHTNING": "Chain_Lightning_Hit", "SPELL_CURSE": "Curse", "SPELL_DEFLECT_ARROWS": "Deflect_Arrows",
	"SPELL_DISPEL": "Dispel", "SPELL_DISRUPTING_RAY": "Disrupting_Ray", "SPELL_DIVINE_VENGEANCE": "DivineVengeance",
	"SPELL_FIREBALL": "Fireball", "SPELL_FIREWALL": "Firewall", "SPELL_FORGETFULNESS": "Forgetfulness",
	"SPELL_FROST_RING": "Frost_Ring", "SPELL_HASTE": "Haste", "SPELL_ICE_BOLT": "Ice_Bolt",
	"SPELL_LIGHTNING_BOLT": "Lightning_Bolt", "SPELL_MAGIC_FIST": "MagicFist", "SPELL_METEOR_SHOWER": "Meteor_Shower",
	"SPELL_PLAGUE": "Plague", "SPELL_SLOW": "Slow", "SPELL_STONESKIN": "StoneSkin", "SPELL_STONE_SPIKES": "StoneSpikes",
	"SPELL_WASP_SWARM": "Wasp_Swarm", "SPELL_WEAKNESS": "Weakness",
}
const VEREDELTES_MANA := "HERO_SKILL_ELITE_CASTERS"
const MANASTOSS := "HERO_SKILL_SUN_FIRE"


## Zauberkraft einer Kreatur: waechst mit dem Stapel im Verhaeltnis zum Wochenzuwachs (Formel oben), in der Befehlsfolge
## des Originals: k = 10·N div G (idiv), l = f32(log10(k + 10)), Ergebnis max(1, trunc(f32(f32(l·21) − 22) + 0,01f)).
## Das + 0,01f (0x00f4d080) hebt Werte knapp unter der Ganzzahlgrenze -- ohne es lag der Port in 91 von 7847 Faellen um 1
## darunter (N=154/G=1: 45, nicht 44). [Exe: FUN_00abb950 0x00abb950; bestätigt: Emulation (r121_gluecksrad, R-993)]
static func kreaturzauberkraft(anzahl: int, wochenzuwachs: int) -> int:
	var k := int(10 * maxi(0, anzahl) / maxi(1, wochenzuwachs))
	var l := F.r(log(float(k + 10)) / log(10.0))
	return maxi(1, F.trunc_i(F.add(F.sub(F.mul(l, 21.0), 22.0), F.naechst(0.01))))


## Manakosten eines Kreaturzaubers fuer diesen Stapel.
func kreaturzauber_kosten(s: Stapel, id: String) -> int:
	var k := Rules_Magic.mana_cost(id)
	var h = held_von(s)
	if h != null and Rules_Skills.wirkt(h, VEREDELTES_MANA):
		k = maxi(1, int(floor(float(k) * Rules_Skills.zahl(VEREDELTES_MANA, "mana_faktor", 0.5))))
	return k


## Die Zauber, die der Stapel jetzt wirken kann: [{id, spell, name, meisterschaft, zauberkraft, kosten, ohne_ziel, ziele}]. Leer, wenn
## er keine kennt, keine Faehigkeiten wirken (Rules_Faehigkeiten.AKTIV) oder das Mana fuer keinen reicht.
func kreaturzauber(s: Stapel) -> Array:
	var out := []
	if not Rules_Faehigkeiten.AKTIV or s == null or not s.lebt or s.anzahl <= 0: return out
	var bekannt = s.daten.get("KnownSpells", [])
	if not (bekannt is Array): return out
	var p := kreaturzauberkraft(s.anzahl, int(s.daten.get("WeeklyGrowth", 1)))
	for e in bekannt:
		var key := str(e.get("Spell", ""))
		var id := str(KREATURZAUBER_IDS.get(key, ""))
		if id == "" or Rules_Magic.spell(id).is_empty(): continue
		var kosten := kreaturzauber_kosten(s, id)
		if kosten > s.mana: continue
		# I-520 (Fassung 2 der Nummerierung): die Ziele, die der Kern für diesen Zauber gelten lässt -- Seite nach
		# Rules_Magic.valid_target, keine Immunen (ausser als Mittelpunkt eines Flächenzaubers, I-875) -- und ob er ohne Ziel auf alle wirkt. Die Maske von Rules_KI_Aktionen
		# liest genau diese Liste, nie eine Kopie der Regel.
		var sp: Dictionary = Rules_Magic.spell(id)
		var ohne_ziel: bool = Rules_Magic.hits_all(id) or bool(sp.get("mass", false))
		var ziele: Array = []
		# I-875: Bei Flächenzaubern ist das Ziel nur der Mittelpunkt -- `zauber_ziele` trifft nach den Feldern, die
		# Immunität greift erst je getroffenem Stapel. Ein immuner Stapel bleibt deshalb ein gültiger Mittelpunkt (so
		# zentriert auch Rules_KI_Kampf.zauber_wert); vorher fehlte er hier, und der Lehrer nannte Nummern ausserhalb der Maske.
		var flaeche := Rules_Magic.is_area(id)
		if not ohne_ziel:
			for o in lebende():
				if o.anzahl <= 0 or not Rules_Magic.valid_target(id, s.seite, o.seite): continue
				if not flaeche and Rules_Magic.immunity_reason(id, o.faehigkeiten) != "": continue
				ziele.append(o.id)
		out.append({"id": id, "spell": key, "name": Rules_Magic.name_de(id),
			"meisterschaft": int(KREATURZAUBER_MEISTERSCHAFT.get(str(e.get("Mastery", "")), 0)),
			"zauberkraft": p, "kosten": kosten, "ohne_ziel": ohne_ziel, "ziele": ziele})
	return out


## Schritt 1 wie `zauber_beginnen`, mit der Kreatur als Zaubernder: Kreaturenmana abbuchen, Ziele bestimmen. {} wenn
## der Stapel den Zauber nicht (mehr) wirken kann.
func kreaturzauber_beginnen(s: Stapel, id: String, ziel, feld: Vector2i, rng: RandomNumberGenerator) -> Dictionary:
	var eintrag := {}
	for k in kreaturzauber(s):
		if str(k.id) == id: eintrag = k
	if eintrag.is_empty(): return {}
	s.mana -= int(eintrag.kosten)
	var sp := Rules_Magic.spell(id)
	return {"id": id, "seite": s.seite, "basis": str(sp.get("base", id)), "kosten": int(eintrag.kosten),
		"mana": s.mana, "meisterschaft": int(eintrag.meisterschaft), "verzoegerung": 0,
		"zauberkraft": int(eintrag.zauberkraft), "ziele": zauber_ziele(s.seite, id, ziel, feld), "feld": feld,
		"atb_art": "normal", "zauberei": 0, "treffer": [], "getroffen": false,
		"zaubernder": s, "stufe_wirker": maxi(1, int(s.daten.get("CreatureTier", 1)))}


## Schritt 2 und die Folge: `zauber_anwenden`, danach *Manastoss* des feindlichen Helden gegen den Zaubernden.
## Traegt `manastoss` {schaden, getoetet} in den Zauberstand, wenn er traf. Bucht keinen Tod (wie `zauber_anwenden`).
func kreaturzauber_anwenden(z: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	zauber_anwenden(z, rng)
	var s: Stapel = z.zaubernder
	var gegner = helden[1 - s.seite]
	if gegner != null and s.lebt and s.anzahl > 0 and Rules_Skills.wirkt(gegner, MANASTOSS):
		var dmg := int(Rules_Skills.zahl(MANASTOSS, "je_stufe", 10.0)) * maxi(1, Rules_Held.von(gegner).level)
		z.manastoss = {"schaden": dmg, "getoetet": schaden_anwenden(s, dmg)}
		tote_buchen(s, int(z.manastoss.getoetet), 1 - s.seite)          # T-960
	return z


## Beides in einem, ohne Inszenierung (kopfloser Lauf, Tests). {} wenn der Zauber nicht ging.
func kreaturzauber_wirken(s: Stapel, id: String, ziel, feld: Vector2i, rng: RandomNumberGenerator) -> Dictionary:
	var z := kreaturzauber_beginnen(s, id, ziel, feld, rng)
	if z.is_empty(): return z
	# K-995: Magie verderben -- der Zauber des verdorbenen Stapels würfelt 10/40/40/10
	var verd := _magie_verderben_wurf(s, rng)
	match verd:
		1:
			z.ziele = []; z["verpufft"] = true
			_verderben_loesen(s)
			_verdammten_mal(s, rng)
			return z
		2: z.zauberkraft = int(float(z.zauberkraft) * 0.5)
		3: s.mana = maxi(0, s.mana - int(z.kosten))
		4:
			# K-989: Rückschlag -- die Schänder verlieren ihre Zeitleiste, und ein feindlicher Einzelzauber trifft sie
			# zusätzlich [Exe: Kampf::f_00b85310, FUN_00d62be0; R120; unbestätigt]
			var einzel_feindlich := str(Rules_Magic.spell(id).get("target", "")) == "HOSTILE" and Array(z.ziele).size() == 1 and not bool(Rules_Magic.spell(id).get("mass", false)) and not Rules_Magic.is_area(id) and not Rules_Magic.hits_all(id)
			for sid in _verderber(s):
				var g = nach_id.get(sid)
				if g != null and g.lebt and g.comb != null and atb != null: atb.set_atb(g.comb, 0.0)
				if einzel_feindlich and g != null and g.lebt and not Array(z.ziele).has(g): z.ziele.append(g)
	if verd > 0:
		z["verdorben"] = verd
		_verderben_loesen(s)
	var erg := kreaturzauber_anwenden(z, rng)
	_adlerauge_sieht(s.seite, id, false)           # K-997
	_verdammten_mal(s, rng)                        # K-999
	return erg


# ============================================================ Fähigkeiten (K-030)
## Die Fähigkeiten stehen als Daten in Rules_Faehigkeiten; hier sind die Haken, an denen der
## Kern sie auswertet: nach einem Treffer (`nach_treffer`), für die Nebenziele eines Angriffs
## (`angriffsziele`), für Zusatzschläge (`zusatzschlaege`), zu Zugbeginn (`zugbeginn`) und in
## Moral und Initiative (`moral_von`, `initiative_von`). Ereignisse kommen als Dictionaries
## {art, stapel, …} zurück -- der Darsteller macht Protokoll und Animation daraus.

## Nach einem Treffer: Lebensraub/Vampirismus, Fähigkeiten des Angreifers (Tabelle TREFFER),
## Blindheit endet, Fähigkeiten des Verteidigers (Tabelle GETROFFEN). `tp_vorher` sind die
## Trefferpunkte des Ziels vor dem Treffer (Formel §8.1 für Bash/Warding/Paw). Bucht keinen Tod.
## Nach jedem Treffer -- Szene (`combat._strike`) und Schnellkampf (`schlagen`) rufen dies. K-700: hier bucht der Kern
## auch die Blutrage des Schlags (MeleeAtackRP/RangedAttackRP) und eines vernichteten Stapels (EnemyStackKilledRP für
## den Angreifer, FriendlyStackKilledRP für dessen Seite); bis dahin tat das nur die Szene, und der Schnellkampf eines
## Barbaren kannte keine Wut (Stolperstein 89.1).
func nach_treffer(att: Stapel, def: Stapel, dmg: int, getoetet: int, ranged: bool,
		vergeltung: bool, rng: RandomNumberGenerator, tp_vorher: int = -1) -> Array:
	var ev := _nach_treffer_ablauf(att, def, dmg, getoetet, ranged, vergeltung, rng, tp_vorher)
	rage_letzter_gewinn = 0.0
	rage_zufuehren(att.seite, "fernkampf" if ranged else "nahkampf", Rules_Effects.has(att.effekte, "Berserk"))   # K-985: ×2 unter Berserk (R128)
	# K-913: Ereignis „Blutrage +N am Angreifer“ [Fan-Messung rg1: +100 am Orkkrieger beim Nahkampfschlag, MeleeAtackRP 100]
	if rage_letzter_gewinn > 0.0: ev.append({"art": "blutrage", "stapel": att, "menge": int(round(rage_letzter_gewinn))})
	if def.anzahl <= 0 or not def.lebt:
		rage_zufuehren(att.seite, "gegner_getoetet")
		rage_zufuehren(def.seite, "eigener_getoetet")
	return ev


## K-700: Warten und Verteidigen bringen Blutrage (WaitRP, DefendRP) -- die Szene (`_do_wait`, `_do_defend`) und der
## Schnellkampf rufen dies, damit beide gleich buchen.
func stapel_wartet(s: Stapel) -> void:
	rage_zufuehren(s.seite, "warten")


func stapel_verteidigt(s: Stapel) -> void:
	rage_zufuehren(s.seite, "verteidigen")


func _nach_treffer_ablauf(att: Stapel, def: Stapel, dmg: int, getoetet: int, ranged: bool,
		vergeltung: bool, rng: RandomNumberGenerator, tp_vorher: int = -1) -> Array:
	var ev: Array = []
	if tp_vorher < 0: tp_vorher = def.gesamt_tp()
	# Vampirismus (Zauber) und Lebensraub (Fähigkeit): der größere Anteil des Schadens heilt den Angreifer.
	var anteil := Rules_Effects.mod(att.effekte, "lifesteal_pct") / 100.0
	var raub := Rules_Faehigkeiten.AKTIV and att.hat("ABILITY_LIFE_DRAIN") and Rules_Faehigkeiten.lebend(def)
	if raub: anteil = maxf(anteil, float(Rules_Faehigkeiten.TREFFER["ABILITY_LIFE_DRAIN"].wirkung.anteil))
	if anteil > 0.0 and att.lebt and dmg > 0:
		var geheilt := heilen(att, int(floor(float(dmg) * anteil)), true)
		if geheilt > 0: ev.append({"art": "lebensraub", "stapel": att, "geheilt": geheilt,
			"name": "Lebensraub" if raub else "Vampirismus"})
	if not Rules_Faehigkeiten.AKTIV or dmg <= 0: return ev
	# K-620: Feigheit -- Nahkampfschaden (auch ohne Tote, auch in der Vergeltung) laesst den Stapel fliehen, sobald der
	# Schlagabtausch vorbei ist (`feigheit_fluchten`) [Daten: Text Cowardice; Exe: Regeln::Schlag_Nachbereiten
	# 0x00bc2050 ruft die Flucht nur ohne Fernkampf]. Hier, weil Kern (`schlagen`) und Szene (`_strike`) beide durchgehen.
	if not ranged and def.hat("ABILITY_COWARDICE") and def.anzahl > 0: def.feige_vor = att
	var entzug := mana_entzug(att, def)
	if not entzug.is_empty(): ev.append(entzug)
	# Blindheit und Schlaf enden mit dem Treffer (§8.3 Blinding Attack; Schlaf [Annahme]).
	for id in ["Blind", "Sleep"]:
		if Rules_Effects.has(def.effekte, id):
			Rules_Effects.dispel_id(def.effekte, id)
			ev.append({"art": "erwacht", "stapel": def, "name": id})
	if not vergeltung or true:
		for ab in Rules_Faehigkeiten.TREFFER:
			if not att.hat(ab) or def.anzahl <= 0: continue
			if ab == "ABILITY_LIFE_DRAIN": continue
			var eintrag: Dictionary = Rules_Faehigkeiten.TREFFER[ab]
			if not Rules_Faehigkeiten.erlaubt(eintrag, def, ranged): continue
			var tp := tp_vorher if bool(eintrag.get("vor_treffer", false)) else def.gesamt_tp()
			if not Rules_Faehigkeiten.ausgeloest(eintrag, att, tp, rng, ab, gluecksstreich(att)): continue   # NZ4 (R-993)
			var e := _faehigkeit_wirken(ab, eintrag.wirkung, att, def, rng, getoetet, dmg)
			if not e.is_empty(): ev.append(e)
		# R-992: Rune des Donnerschlags -- „der naechste Angriff der Einheit mit Donnerschlag-Wirkung (das Ziel verliert seine
		# Initiative)“ [Daten-Text: runen_texte.json RuneOfStunning]: wie der Betaeubende Schlag (ATB 0), Chance wie
		# ABILITY_BASH [Annahme: der Text nennt nur „eine gewisse Wahrscheinlichkeit“; die Höhe ist am Original nicht gemessen].
		# K-912: Die Rune bleibt auf der Einheit, bis sie **auslöst** (Protokollzeile „Betäuben!“), nicht nur bis zum nächsten
		# Angriff: am Original standen nach drei und vier Angriffen ohne „Betäuben!“ noch „Nicht möglich“ am Knopf, nach dem
		# ersten Betäuben war er wieder frei [Messung am Original 27.10.2026: sechs Stapel, Aufzeichnung k912_nacht_20261027/dn*].
		# Tolghars Stapel tragen sie dauerhaft (Rules_Rassen.donnerschlag_dauerhaft).
		var donner := att.donnerschlag or Rules_Rassen.donnerschlag_dauerhaft(held_von(att))
		if donner and def.anzahl > 0 and not att.hat("ABILITY_BASH"):
			var bash: Dictionary = Rules_Faehigkeiten.TREFFER["ABILITY_BASH"]
			if Rules_Faehigkeiten.erlaubt(bash, def, ranged) \
					and Rules_Faehigkeiten.ausgeloest(bash, att, tp_vorher, rng, "ABILITY_BASH", gluecksstreich(att)):
				var eb := _faehigkeit_wirken("ABILITY_BASH", bash.wirkung, att, def, rng, getoetet, dmg)
				if not eb.is_empty():
					eb["name"] = "Rune des Donnerschlags"
					ev.append(eb)
					att.donnerschlag = false
	if not ranged:
		for ab in Rules_Faehigkeiten.GETROFFEN:
			if not def.hat(ab) or att.anzahl <= 0: continue
			var eintrag: Dictionary = Rules_Faehigkeiten.GETROFFEN[ab]
			var w: Dictionary = eintrag.wirkung
			if str(w.art) == "feuerschild":
				var prot := Rules_Magic.protection(att.faehigkeiten, "FIRE")
				var zurueck := feuermal_port(att, int(floor(float(dmg) * float(w.anteil) * (1.0 - prot))))   # K-884 Nr. 8
				if att.hat("ABILITY_IMMUNITY_TO_FIRE"): zurueck = 0
				if zurueck > 0:
					var tot := schaden_anwenden(att, zurueck)
					ev.append({"art": "feuerschild", "stapel": att, "schaden": zurueck, "getoetet": tot, "name": ab})
			elif str(w.art) == "saeureblut" and def.anzahl > 0:
				var sb := _saeureblut(def, att, float(w.koeff), rng, ab)
				if not sb.is_empty(): ev.append(sb)
		# K-997: Eisige Knochen -- ein untoter Stapel, dessen Held sie hat, schlägt jedem Nahkämpfer 5 % des erlittenen
		# Schadens als Kälte zurück, erst ab einem halben Punkt [Exe: Regeln::Schlag_Schaden 0x00bc17a0, 20,0 bei 0xf4b568].
		if def.hat("ABILITY_UNDEAD") and att.lebt and att.anzahl > 0 and Rules_Skills.wirkt(held_von(def), "HERO_SKILL_CHILLING_BONES"):
			var x := float(mini(dmg, tp_vorher)) / 20.0
			if x >= 0.5:
				var kalt := _nebenschaden(att, x, "Ice_Bolt")
				if kalt > 0:
					var tot_k := schaden_anwenden(att, kalt)
					ev.append({"art": "rueckschaden", "stapel": att, "schaden": kalt, "getoetet": tot_k, "name": "Eisige Knochen"})
	return ev


## Eine ausgelöste Fähigkeit anwenden. Liefert das Ereignis oder {}. `schlag_schaden` = der Schaden des auslösenden
## Schlags (Sturmstreich, K-540).
func _faehigkeit_wirken(ab: String, w: Dictionary, att: Stapel, def: Stapel,
		rng: RandomNumberGenerator, schon_getoetet: int = 0, schlag_schaden: int = 0) -> Dictionary:
	match str(w.art):
		"bash":
			if def.comb != null and atb != null: atb.set_atb(def.comb, 0.0)
			return {"art": "bash", "stapel": def, "name": ab}
		"rueckstoss":
			# K-540: Kraftpfeil -- ein Feld weg vom Schützen, dazu betäubt (ATB := 0); klappt der Schritt nicht, bleibt die
			# Betäubung.
			if def.comb != null and atb != null: atb.set_atb(def.comb, 0.0)
			var weg_richtung := Vector2i(signi(def.feld.x - att.feld.x), signi(def.feld.y - att.feld.y))
			var ev_r := versetzen(def, def.feld + weg_richtung * int(w.get("felder", 1)), ab)
			if not ev_r.is_empty(): return ev_r
			return {"art": "initiative_null", "stapel": def, "name": ab}
		"initiative_null":
			# K-530: Zermalmender Schlag -- ATB := 0 wie Bash, aber ohne dessen Folge für die Vergeltung.
			if def.comb != null and atb != null: atb.set_atb(def.comb, 0.0)
			return {"art": "initiative_null", "stapel": def, "name": ab}
		"feuerwoge":
			return _feuerwoge(att, def, int(w.get("laenge", Rules_Faehigkeiten.FEUERWOGE_LAENGE)), rng, ab)
		"sturmstreich":
			return _sturmstreich(att, def, schlag_schaden, ab)
		"furcht":
			# K-200: das Ziel flieht zum Arenarand -- vorher blieb es stehen [Annahme aus K-030].
			if def.comb != null and atb != null: atb.set_atb(def.comb, 0.0)
			var weg := versetzen(def, flucht_ziel(def, att), ab)
			if not weg.is_empty(): return weg
			return {"art": "furcht", "stapel": def, "name": ab}
		"atb":
			if def.comb != null and atb != null: atb.shift_atb(def.comb, float(w.delta))
			return {"art": "atb", "stapel": def, "delta": float(w.delta), "name": ab}
		"zauber":
			return _zauber_effekt_geben(str(w.id), int(w.meisterschaft), int(w.kraft), att, def, ab)
		"zufallszauber":
			var ids: Array = w.ids
			return _zauber_effekt_geben(str(ids[rng.randi_range(0, ids.size() - 1)]), int(w.meisterschaft), int(w.kraft), att, def, ab)
		"eigen":
			var e := Rules_Effects.make(str(w.id), str(w.name), float(w.dauer), bool(w.positiv), w.mods)
			if ab == "ABILITY_MARK_OF_FIRE" and port(): e = feuermal_effekt()       # K-884 Nr. 8
			var erg := Rules_Effects.add(def.effekte, e)
			return {"art": "effekt", "stapel": def, "effekt": e, "ergebnis": erg, "name": ab}
		"gift":
			var je: int = Rules_Faehigkeiten.gift_je_zug(att) if w.je is String else int(w.je) * att.anzahl
			# R48: Ein vorhandenes staerkeres Gift bleibt -- ist die neue Kraft kleiner als Feld +0x28 des alten Effekts
			# (signed, `jl`), entsteht kein neues und nichts wird erneuert; bei Gleichstand oder mehr wird neu angelegt.
			# Kraft (Angreifer-Steckplatz 145) = `dot` des Ports [Annahme: Zuordnung]. Kein Ereignis: die Szene zeigte
			# sonst jedes "effekt"-Ergebnis ausser "cancelled" als angelegt.
			# [Exe: Konst::f_00bbd7c0 0x00bbd7c0 (0x00bbd86d-0x00bbd885); bestätigt: Emulation (r48_gift, R-993)]
			for alt in def.effekte:
				if str(alt.id) == "Poison" and float(je) < float(Dictionary(alt.get("modifiers", {})).get("dot", 0.0)):
					return {}
			var e := Rules_Effects.make("Poison", "Gift", Rules_Faehigkeiten.VERGIFTUNG_ZUEGE, false, {"dot": float(je)})
			var erg := Rules_Effects.add(def.effekte, e)
			return {"art": "effekt", "stapel": def, "effekt": e, "ergebnis": erg, "name": ab}
		"halbieren":
			# R12 (K-310): floor(n/2), **ersetzend** statt zusaetzlich -- und nur, wenn der normale
			# Schaden weniger toetet. Die Anzahl `n` ist die **vor** dem Treffer, deshalb wird
			# `schon_getoetet` wieder aufgeschlagen. Kristallschuppen (ABILITY_CRYSTAL_SCALES)
			# blocken die Faehigkeit; im Port traegt sie derzeit keine Kreatur.
			# [Exe: Regeln::Schlag_Schaden 0x00bc00f0; bestaetigt: Original 07.10.2026, R-280; bestaetigt: Emulation (r12_deadly_strike, 3 776 Faelle, R-998)]
			if def.hat("ABILITY_CRYSTAL_SCALES"): return {}
			var n_vorher := def.anzahl + maxi(0, schon_getoetet)
			var haelfte := n_vorher / 2                       # Ganzzahl, rundet ab
			if haelfte <= schon_getoetet: return {}           # der normale Schaden war toedlicher
			var noch := haelfte - schon_getoetet              # nur die Differenz nachtragen
			var dmg := (noch - 1) * def.tp_je + def.tp_spitze if noch > 0 else 0
			var tot := schaden_anwenden(def, dmg)
			return {"art": "toedlich", "stapel": def, "getoetet": tot,
				"ersetzt": schon_getoetet, "name": ab}
		"extra_tote":
			var n := int(w.anzahl)
			var dmg := (n - 1) * def.tp_je + def.tp_spitze
			var tot := schaden_anwenden(def, dmg)
			return {"art": "extra_tote", "stapel": def, "getoetet": tot, "name": ab}
		"reinigen":
			var weg := Rules_Effects.dispel(def.effekte, "positive", 5)
			if weg.is_empty(): return {}
			# nur einen Effekt entfernen: die übrigen wieder anhängen
			for i in range(1, weg.size()): def.effekte.append(weg[i])
			return {"art": "reinigung", "stapel": def, "entfernt": [weg[0]], "name": ab}
		"pfotenhieb":
			# K-200: ein Feld zur Seite, dazu ATB := 0. Seitlich heisst: senkrecht zur Richtung
			# des Angriffs; klappt das nicht, bleibt es beim ATB-Rueckwurf.
			if def.comb != null and atb != null: atb.set_atb(def.comb, 0.0)
			var richtung := Vector2i(signi(def.feld.x - att.feld.x), signi(def.feld.y - att.feld.y))
			var quer := Vector2i(-richtung.y, richtung.x)
			for seitwaerts in [quer, -quer]:
				var ev := versetzen(def, def.feld + seitwaerts * int(w.get("felder", 1)), ab)
				if not ev.is_empty(): return ev
			return {"art": "bash", "stapel": def, "name": ab}
		"heranziehen":
			# K-200: die Harpune zieht das Ziel ein Feld auf den Schuetzen zu.
			var hin := Vector2i(signi(att.feld.x - def.feld.x), signi(att.feld.y - def.feld.y))
			var ev2 := versetzen(def, def.feld + hin * int(w.get("felder", 1)), ab)
			if not ev2.is_empty(): return ev2
			return {}
	return {}


## Zaubereffekt einer Kreatur auf das Ziel (Fluch beim Schlag). Immunität wie beim Zauber.
func _zauber_effekt_geben(id: String, m: int, kraft: int, att: Stapel, def: Stapel, ab: String) -> Dictionary:
	if Rules_Magic.immunity_reason(id, def.faehigkeiten) != "": return {}
	var e := Rules_Magic.effect_for(id, m, kraft, 1)
	if e.is_empty(): return {}
	var erg := Rules_Effects.add(def.effekte, e)
	return {"art": "effekt", "stapel": def, "effekt": e, "ergebnis": erg, "name": ab}


# ------------------------------------------------------------- Flächenwirkungen (K-540)
## Das Ereignis aller drei: {"art": "flaeche", "name", "quelle", "treffer": [{stapel, schaden, getoetet}]}.
## Jedes Opfer bekommt den Schaden des Kerns (`schaden` mit `koeff`) oder, mit `fest` >= 0, genau diesen Betrag -- ohne
## Glückswurf und ohne Trefferfähigkeiten, die Wirkung ist kein Schlag [Annahme]. `immun` = eine Fähigkeit, die den Schaden
## ganz abhält. Vernichtete werden nicht hier abgemeldet: im Kern tut es `schlagen`, in der Szene `_die` nach der Animation.
func _flaechenschaden(q: Stapel, opfer: Array, koeff: float, rng: RandomNumberGenerator, fest: int = -1,
		immun: String = "") -> Array:
	var treffer: Array = []
	for o in opfer:
		if not o.lebt or o.anzahl <= 0: continue
		var betrag := fest
		if betrag < 0: betrag = int(schaden(q, o, false, 0, rng, false, koeff).rolled)
		if immun != "" and o.hat(immun): betrag = 0
		var tot := schaden_anwenden(o, betrag) if betrag > 0 else 0
		if tot > 0 and not o.gerufen and not o.ist_phantom: q.frags += tot * maxi(1, o.wert("CreatureTier"))
		treffer.append({"stapel": o, "schaden": betrag, "getoetet": tot})
	return treffer


## Die lebenden Stapel auf `zellen`, jeder einmal, ohne `q` und ohne `ausser`; `eigene` = auch die Seite von `q` (DamageAll).
func _stapel_auf(zellen: Array, q: Stapel, eigene: bool, ausser: Array = []) -> Array:
	var aus: Array = []
	for c in zellen:
		var o = besetzt.get(c)
		if o == null or o == q or aus.has(o) or ausser.has(o) or not o.lebt or o.anzahl <= 0: continue
		if o.seite == q.seite and not eigene: continue
		aus.append(o)
	return aus


## Feuerwoge (Flammenfürst): ein Kegel über `laenge` Reihen in Angriffsrichtung, gezählt vom Feld des Angreifers aus --
## Reihe 1 ist das Hauptziel, Reihe n ist 2n−1 Felder breit; jeder Feind bekommt in seiner vordersten Reihe n den Schaden
## mit 1/n (Rules_Faehigkeiten.FEUERWOGE_LAENGE). Quer zur Richtung liegt bei geraden Richtungen die Nachbarspalte bzw.
## -zeile, bei schrägen die Gegendiagonale [Annahme].
func _feuerwoge(att: Stapel, def: Stapel, laenge: int, rng: RandomNumberGenerator, ab: String) -> Dictionary:
	var paar := _naechste_felder(att, def)
	var fa: Vector2i = paar[0]
	var fb: Vector2i = paar[1]
	var d := Vector2i(signi(fb.x - fa.x), signi(fb.y - fa.y))
	if d == Vector2i.ZERO: return {}
	var quer := Vector2i(-d.y, d.x) if d.x == 0 or d.y == 0 else Vector2i(d.x, -d.y)
	var treffer: Array = []
	var schon: Array = [def]
	for n in range(2, laenge + 1):
		var zellen: Array = []
		for k in range(-(n - 1), n):
			zellen.append(fa + d * n + quer * k)
		for o in _stapel_auf(zellen, att, false, schon):
			schon.append(o)
			treffer.append_array(_flaechenschaden(att, [o], 1.0 / float(n), rng))
	if treffer.is_empty(): return {}
	return {"art": "flaeche", "name": ab, "quelle": att, "treffer": treffer}


## Sturmstreich (Thane, Donnerthane): Blitzschaden = `betrag` (der Schaden des Schlags) auf das Ziel, dann Glied um Glied
## auf einen noch nicht getroffenen, angrenzenden Feind, bis keiner mehr angrenzt [Daten: Text]. Unter mehreren Nachbarn
## nimmt der Port den ersten in der Aufstellung [Annahme]; Luftimmune bekommen nichts, die Kette läuft durch sie hindurch
## [Annahme].
func _sturmstreich(att: Stapel, def: Stapel, betrag: int, ab: String) -> Dictionary:
	if betrag <= 0: return {}
	return {"art": "flaeche", "name": ab, "quelle": att,
		# K-988: keine Immunitätsprüfung auf diesem Weg -- auch Luftimmune nehmen den (physischen) Schaden [Exe: R125]
		"treffer": _flaechenschaden(att, _sturmkette(att, def), 1.0, null, betrag)}


## Die Blitzkette: das Ziel, dann je Glied der erste angrenzende Feind, der noch nicht darin steht (K-540; die Wahl des
## Originals, f_00bc4b90, ist ungelesen -- R122).
func _sturmkette(att: Stapel, def: Stapel) -> Array:
	var kette: Array = [def]
	var glied: Stapel = def
	while true:
		var naechstes: Stapel = null
		for o in stapel:
			if o.lebt and o.anzahl > 0 and o.seite != att.seite and not kette.has(o) and angrenzend(glied, o):
				naechstes = o
				break
		if naechstes == null: break
		kette.append(naechstes)
		glied = naechstes
	return kette


## Ätzendes Blut (Säurehydra): das Muster AcidBlood.xdb zum Angreifer hin -- die Variante, deren Winkel dem Winkel von
## der Hydra zum Angreifer am nächsten liegt (Wahl wie K-530) --, 25 % des normalen Schadens der Hydra auf jeden Stapel der
## vier Felder, auch den Angreifer selbst und, mit DamageAll, eigene [Daten].
func _saeureblut(hydra: Stapel, angreifer: Stapel, koeff: float, rng: RandomNumberGenerator, ab: String) -> Dictionary:
	var fm := Rules_Faehigkeiten.faehigkeits_muster(ab)
	if fm.is_empty(): return {}
	var zellen := Rules_Faehigkeiten.muster_zellen_gross(fm, hydra.feld, hydra.groesse, angreifer.felder())
	var opfer := _stapel_auf(zellen, hydra, bool(fm.get("trifft_eigene", true)))
	if opfer.is_empty(): return {}
	return {"art": "flaeche", "name": ab, "quelle": hydra, "treffer": _flaechenschaden(hydra, opfer, koeff, rng)}


## Nebenziele eines Angriffs nach dem Muster des Angreifers (§3.4). Das Hauptziel steht immer
## zuerst mit Koeffizient 1; Nebenziele mit ihrem Anteil. Ohne Muster nur das Hauptziel.
func angriffsziele(att: Stapel, def: Stapel, ranged: bool) -> Array:
	var out := [{"stapel": def, "koeff": 1.0}]
	if not Rules_Faehigkeiten.AKTIV: return out
	var muster := {}
	var ab_name := ""
	for ab in Rules_Faehigkeiten.MUSTER:
		if att.hat(ab) and bool(Rules_Faehigkeiten.MUSTER[ab].fern) == ranged:
			muster = Rules_Faehigkeiten.MUSTER[ab]; ab_name = ab; break
	# K-530: Ein Datenmuster ohne Faehigkeit in MUSTER -- der Blutaugenstrahl des Blutaeugigen Zyklopen: sein Text
	# nennt ihn als den Angriff selbst („durchdringt zwei Felder“), die Zellen beginnen am Angreifer wie beim Atem.
	# Er gilt deshalb im Nahkampf, mit Trifft-Eigene aus den Daten [Annahme: Nahkampf; Daten: BloodEyeBeam].
	if muster.is_empty() and not ranged and not Rules_Faehigkeiten.muster_daten(att.key).is_empty():
		muster = {"art": "daten", "eigene": false, "koeff": 1.0, "fern": false}
		ab_name = "Muster"
	if muster.is_empty(): return out
	var paar := _naechste_felder(att, def)
	var fa: Vector2i = paar[0]
	var fb: Vector2i = paar[1]
	var d := Vector2i(signi(fb.x - fa.x), signi(fb.y - fa.y))
	var zellen: Array = []
	# K-520: das Muster der Kreatur aus den Spieldaten geht vor -- DamageAll und der Nebenziel-Koeffizient
	# je Kreatur, beim Nahkampf eines 1-Feld-Angreifers auch die Zellen (Kegel des Hoellenhunds).
	var md := Rules_Faehigkeiten.muster_daten(att.key)
	var aus_daten: Array = []
	if not md.is_empty():
		muster = muster.duplicate()
		muster.eigene = bool(md.get("trifft_eigene", muster.eigene))
		muster.koeff = float(md.get("neben", muster.koeff))
		if not ranged and att.groesse == 1:
			aus_daten = Rules_Faehigkeiten.muster_zellen(md, fa, d)
		elif not ranged:
			# K-530: 2x2-Angreifer -- Bezugspunkt und Variantenwahl in Rules_Faehigkeiten.muster_zellen_gross.
			aus_daten = Rules_Faehigkeiten.muster_zellen_gross(md, att.feld, att.groesse, def.felder())
	match str(muster.art) if aus_daten.is_empty() else "daten":
		"daten":
			zellen = aus_daten
		"lanze":
			# K-540: Lange Lanze -- erst nach mehr als zwei gelaufenen Feldern. Zellen aus ChampionCharge.xdb
			# (RotateToMainTarget: die Variante durch das Hauptziel, ihr zweites Feld liegt dahinter), Anteil und
			# Trifft-Eigene ebenfalls aus den Daten.
			if att.gelaufene_felder > Rules_Faehigkeiten.LANGE_LANZE_MINDESTWEG:
				var fm := Rules_Faehigkeiten.faehigkeits_muster(ab_name)
				if not fm.is_empty():
					muster = muster.duplicate()
					muster.eigene = bool(fm.get("trifft_eigene", muster.eigene))
					muster.koeff = float(fm.get("neben", muster.koeff))
					zellen = Rules_Faehigkeiten.muster_zellen_gross(fm, att.feld, att.groesse, def.felder())
		"atem":
			# K-490: ohne Richtung gibt es kein Feld "dahinter" -- und die Schleife käme nie vom Ziel weg. Richtung
			# null heißt, beide Stapel teilen sich ein Feld; das darf nicht sein (Belegung), hängen darf es erst recht nicht.
			if d != Vector2i.ZERO:
				var c := fb + d
				while im_feld(c) and besetzt.get(c) == def: c += d
				zellen = [c]
		"front3":
			if d.x != 0 and d.y != 0: zellen = [fa + d, fa + Vector2i(d.x, 0), fa + Vector2i(0, d.y)]
			else: zellen = [fa + d, fa + d + Vector2i(-d.y, d.x), fa + d - Vector2i(-d.y, d.x)]
		"umkreis":
			for c in att.felder():
				for dx in range(-1, 2):
					for dy in range(-1, 2):
						var n: Vector2i = c + Vector2i(dx, dy)
						if not att.felder().has(n) and not zellen.has(n): zellen.append(n)
		"kreuz":
			zellen = [fb + Vector2i(1, 0), fb + Vector2i(-1, 0), fb + Vector2i(0, 1), fb + Vector2i(0, -1)]
		"3x3":
			for dx in range(-1, 2):
				for dy in range(-1, 2):
					if dx != 0 or dy != 0: zellen.append(fb + Vector2i(dx, dy))
		"linie":
			var c := fb + d
			while im_feld(c) and d != Vector2i.ZERO:
				zellen.append(c); c += d
		"kette":
			var andere: Array = gegner(att).filter(func(o): return o != def and o.anzahl > 0)
			for ab in muster.get("nicht_gegen", []):
				andere = andere.filter(func(o): return not o.hat(str(ab)))
			andere.sort_custom(func(a, b): return abstand(def, a) < abstand(def, b))
			for o in andere.slice(0, 3): out.append({"stapel": o, "koeff": float(muster.koeff), "name": ab_name})
			return out
	var getroffen := [def]
	for c in zellen:
		var o = besetzt.get(c)
		if o == null or o == att or getroffen.has(o) or not o.lebt: continue
		if o.seite == att.seite and not bool(muster.eigene): continue
		# R34 (K-330): **zweistufig** sieben. Freund/Feind steht schon darueber (`eigene`; im
		# Original Kampf::f_00b57200: Zustand der Kreatur vslot +0x4c -- 1 nie, 2 nur gleicher Besitzer, sonst drin,
		# auch eigene Stapel; `eigene: false` weicht davon ab, offen bis zur Pruefung der Aufrufer, R34),
		# hier folgen die **einzelnen** Ausnahmen. Die
		# Todeswolke laesst damit nur Untote heraus -- Mechanische und Elementare werden
		# getroffen; Untote bleiben nur auf dem Zielfeld. [Exe: Kampf::f_00b7be30 0x00b7be30; bestätigt: Emulation (r34_zielliste, 983 Fälle, R-993) -- nur das Untoten-Sieb, nicht der Freund-Feind-Teil]
		var verboten := false
		for ab2 in muster.get("nicht_gegen", []):
			if o.hat(str(ab2)):
				verboten = true
				break
		if verboten: continue
		if bool(muster.get("nur_lebende", false)) and not Rules_Faehigkeiten.lebend(o): continue
		getroffen.append(o)
		out.append({"stapel": o, "koeff": float(muster.koeff), "name": ab_name})
	return out


## Die einander nächsten Felder zweier Stapel (Tschebyschow).
func _naechste_felder(a: Stapel, b: Stapel) -> Array:
	var best := [a.feld, b.feld]
	var d := 1 << 30
	for ca in a.felder():
		for cb in b.felder():
			var dd := abstand_felder(ca, cb)
			if dd < d: d = dd; best = [ca, cb]
	return best


## Zahl der Zusatzschläge nach einem Angriff (§3.3): Doppelangriff, Doppelschuss, Spalten
## (wenn eine Kreatur fiel), Brutalität (Formel §8.1 [Annahme]).
## Zahl der Schlaege **einer** Aktion (R8, K-320): Nahkampf 1, mit Doppelangriff 2, mit der
## Rune des Berserkers einer mehr; Fernkampf 1, mit Doppelschuss 2 -- die Rune zaehlt beim
## Schiessen nicht. Zweite Schlaege aus **anderem** Grund (Spalten, Brutalitaet, Schlag und
## Rueckkehr) gehoeren nicht hierher: im Original sind das zwei verschiedene Zaehler, dieser
## und der aus R47. Beide lesen dieselbe Tabelle, damit sie nicht auseinanderlaufen.
## [Exe: Regeln::Angriffszahl 0x00b6dce0 (Slot 112); bestaetigt: Emulation (r8_angriffszahl, 1600 Faelle, R-998) fuer Faehigkeit 7/8 und Effekt 250, schlagzahl und zusatzschlaege; ABILITY_ELVES_DOUBLE_SHOT (44) fragt Angriffszahl nicht -- der Port zaehlt ihn hier mit, Spielergebnis fuer Elfen unbestaetigt]
func schlagzahl(att: Stapel, ranged: bool) -> int:
	var n := 1
	if not Rules_Faehigkeiten.AKTIV: return n
	for ab in Rules_Faehigkeiten.ZUSATZ:
		var zz: Dictionary = Rules_Faehigkeiten.ZUSATZ[ab]
		if not bool(zz.get("r8", false)): continue
		if bool(zz.fern) != ranged or not att.hat(ab): continue
		n += 1
	for id in Rules_Faehigkeiten.SCHLAG_EFFEKTE:
		var ee: Dictionary = Rules_Faehigkeiten.SCHLAG_EFFEKTE[id]
		if bool(ee.fern) == ranged and Rules_Effects.has(att.effekte, str(id)): n += 1
	return n


func zusatzschlaege(att: Stapel, def: Stapel, ranged: bool, getoetet: int, rng: RandomNumberGenerator) -> int:
	if not Rules_Faehigkeiten.AKTIV: return 0
	var n := 0
	for ab in Rules_Faehigkeiten.ZUSATZ:
		if not att.hat(ab): continue
		var z: Dictionary = Rules_Faehigkeiten.ZUSATZ[ab]
		if bool(z.fern) != ranged: continue
		# R47 (K-330): Sperren am Angreifer. Schlag und Rueckkehr faellt aus, wenn er blind ist
		# oder unter der Verwurzelung steht -- der Code prueft beides vor der zweiten Aktion.
		if bool(z.get("nicht_blind", false)) and Rules_Effects.flag(att.effekte, "blind"): continue
		var gehemmt := false
		for eff_id in z.get("nicht_bei_effekt", []):
			if Rules_Effects.has(att.effekte, str(eff_id)):
				gehemmt = true
				break
		if gehemmt: continue
		match str(z.bedingung):
			"immer": n += 1
			"getoetet": if getoetet > 0: n += 1
			# Brutalitaet wuerfelt mit dem allgemeinen Faehigkeitswurf und ihrem eigenen Faktor
			# (Stronghold/Brutality_ProcFactor = 1, also die Grundchance) -- R47/R67, K-330. Mit Gluecksstreich des
			# Helden doppelter Faktor und zweiter Wurf nach Fehlwurf; Wurfmodus/Schalter (param_9) nicht gebaut.
			# [Exe: Regeln::Angriff_Zusatzeffekt 0x00bc3ae0 -> Regeln::FaehigkeitWurf 0x00bb9ed0; bestätigt: Emulation
			# (r47_zweite_schlaege, nz4_faehigkeitswurf_gluecksstreich, R-993)]
			"formel":
				var streich := gluecksstreich(att)
				var pct_z := Rules_Faehigkeiten.ausloesechance_pct(att.gesamt_tp(), def.gesamt_tp(),
					Rules_Faehigkeiten.proc_factor_wurf(ab, streich))
				if Rules_Faehigkeiten.faehigkeit_trifft(ab, pct_z, rng, streich): n += 1
	# R8 (K-320): die Rune des Berserkers liegt als **Effekt** an, nicht als Faehigkeit --
	# deshalb eine zweite Schleife ueber SCHLAG_EFFEKTE. Sie laeuft hier mit, damit auch der
	# gespielte Kampf den Schlag bekommt (scripts/combat.gd ruft diese Funktion).
	for id in Rules_Faehigkeiten.SCHLAG_EFFEKTE:
		var re: Dictionary = Rules_Faehigkeiten.SCHLAG_EFFEKTE[id]
		if bool(re.fern) == ranged and Rules_Effects.has(att.effekte, str(id)): n += 1
	return n


## Zugbeginn eines Stapels: Verfall (Schaden je Aktion), Sengende Aura angrenzender Feinde,
## Regeneration (Zauber: % Max-TP; Fähigkeit: feste TP), Blindheit/Schlaf (Zug entfällt).
## Liefert {schaden, getoetet, geheilt, regeneriert, aussetzen, notizen}; bucht keinen Tod.
func zugbeginn(s: Stapel, rng: RandomNumberGenerator) -> Dictionary:
	var out := {"schaden": 0, "getoetet": 0, "geheilt": 0, "regeneriert": 0, "aussetzen": false, "notizen": []}
	s.rune_im_zug = false                  # K-912: eine neue Rune ist erst im nächsten Zug des Stapels wieder möglich
	# R-490: UnitMove(name) des Kampfskripts; liefert es etwas, hat das Skript den Zug übernommen [Annahme: der Stapel
	# setzt aus wie bei Blindheit -- das Original gibt ihm dann keinen Befehl].
	if skript != null and bool(skript.zug(s, s.seite)):
		out.aussetzen = true
		out["skript"] = true
		out.notizen.append("Kampfskript")
		return out
	var dot := int(Rules_Effects.mod(s.effekte, "dot"))
	var sengend := 0
	if Rules_Faehigkeiten.AKTIV and not s.hat("ABILITY_IMMUNITY_TO_FIRE"):
		for o in stapel:
			if o.lebt and o.seite != s.seite and o.hat("ABILITY_SEARING_AURA") and angrenzend(o, s):
				sengend += Rules_Faehigkeiten.SENGENDE_AURA_JE * o.anzahl
		if sengend > 0:
			sengend = feuermal_port(s, int(floor(float(sengend) * (1.0 - Rules_Magic.protection(s.faehigkeiten, "FIRE")))))   # K-884 Nr. 8
	var schaden := dot + sengend
	if schaden > 0:
		out.schaden = schaden
		out.getoetet = schaden_anwenden(s, schaden)
		tote_buchen(s, int(out.getoetet), 1 - s.seite)                # T-960: Verfall, Sengende Aura
		if dot > 0: out.notizen.append("Verfall %d" % dot)
		if sengend > 0: out.notizen.append("Sengende Aura %d" % sengend)
		if s.anzahl <= 0: return out
	var regen := Rules_Effects.mod(s.effekte, "regen_pct")
	if regen > 0.0 and s.tp_spitze < s.tp_je:
		out.geheilt = heilen(s, int(floor(float(s.eff_max_tp()) * regen / 100.0)), false)
	if Rules_Faehigkeiten.AKTIV and s.hat("ABILITY_REGENERATION") and s.tp_spitze < s.tp_je:
		out.regeneriert = heilen(s, Rules_Faehigkeiten.REGENERATION_TP, false)
	# K-200: Mana-Faehigkeiten zu Beginn des eigenen Zuges. Der Manavernichter wirkt nur im
	# **ersten** Zug (`has_acted`), der Manaraub in jedem.
	var erster: bool = s.comb == null or not s.comb.has_acted
	for ab in Rules_Faehigkeiten.MANA:
		if not s.hat(ab): continue
		var eintrag: Dictionary = Rules_Faehigkeiten.MANA[ab]
		var wann := str(eintrag.wann)
		if wann == "zugbeginn" or (wann == "erster_zug" and erster):
			var weg := _mana_nehmen(s, float(eintrag.je), bool(eintrag.stiehlt), bool(eintrag.get("aufrunden", false)))
			if weg > 0: out.notizen.append("%s: %d Mana" % [ab, weg])
	# K-190: Sturzangriff/Sturzflug schlagen zu Beginn des **nächsten** eigenen Zuges ein.
	# Deshalb heißt der Zufallsgeber hier nicht mehr `_rng`: er wird jetzt benutzt.
	var sturz: Dictionary = {}
	if not s.tauchgang.is_empty():
		sturz = _tauchgang_landen(s, rng)
		if str(sturz.get("notiz", "")) != "": out.notizen.append(str(sturz.notiz))
		out["sturz"] = sturz                         # K-963: Landung und Einschlag für die Szene
	out.aussetzen = Rules_Effects.flag(s.effekte, "blind")
	if not s.tauchgang.is_empty(): out.aussetzen = true      # K-490: kein Landeplatz -- er setzt aus und versucht es wieder
	# K-963: Nach dem Einschlag des Sturzangriffs ist der Zug verbraucht -- der Angriffsbefehl setzt die Zeitleiste auf 0,
	# danach der gemeinsame Schluss mit Moralwurf [Exe: Angriff_Befehl 0x00bbbe40, Kampf_Aktionen 0xb7a51b].
	if bool(sturz.get("zug_verbraucht", false)): out.aussetzen = true
	return out


## K-590: Mana-Entzug des Schreckgespensts [Daten: Text Mana_Drain/Long_Description „Beim Angriff auf einen Gegner,
## der Mana besitzt, stiehlt die Einheit 1 Manapunkt pro Kreatur in der Gruppe. Fuer jeden gestohlenen Manapunkt
## wird eine gefallene Kreatur wiedererweckt.“]: gekappt am Mana des Ziels; das Wiedererwecken als Heilung um
## `tp_je` je Mana **mit** Auferstehung bis zur Anfangszahl -- eine verwundete Spitze heilt dabei zuerst (§8.6).
## Ohne Mana am Ziel geschieht nichts. Liefert das Ereignis oder {}.
func mana_entzug(att: Stapel, def: Stapel) -> Dictionary:
	if not att.hat("ABILITY_MANA_DRAIN") or not att.lebt or def.mana <= 0 or att.anzahl <= 0: return {}
	var menge := mini(att.anzahl * int(Rules_Faehigkeiten.MANA_ENTZUG_JE_KREATUR), def.mana)
	def.mana -= menge
	var geheilt := heilen(att, menge * att.tp_je, true)
	return {"art": "mana_entzug", "stapel": att, "ziel": def, "menge": menge, "geheilt": geheilt,
		"name": "Mana-Entzug"}


## Mana vom gegnerischen Helden nehmen (K-200). `je` ist der Betrag je Kreatur des Stapels,
## das Ergebnis je Stapel abgerundet oder mit `aufrunden` aufgerundet (K-948). `stiehlt` legt es dem eigenen Helden zu,
## gedeckelt bei `Rules_Magic.max_mana`; sonst ist es nur zerstoert. Liefert die genommene Menge.
func _mana_nehmen(s: Stapel, je: float, stiehlt: bool, aufrunden: bool = false) -> int:
	var gegner_held = helden[1 - s.seite]
	if gegner_held == null or je <= 0.0: return 0
	var menge := mana_menge(s, je, aufrunden)
	menge = mini(menge, Rules_Held.von(gegner_held).mana)
	if menge <= 0: return 0
	Rules_Held.von(gegner_held).mana = Rules_Held.von(gegner_held).mana - menge
	var eigen = helden[s.seite]
	if stiehlt and eigen != null:
		Rules_Held.von(eigen).mana = mini(Rules_Held.von(eigen).mana + menge, Rules_Magic.max_mana(eigen))
	return menge


## K-948: Die Manamenge eines Stapels mit `je` Mana je Kreatur -- je Stapel aufgerundet (Unhold 77 -> 20, Scheusal 3 -> 1
## [Fan-Messung K-948]) oder abgerundet.
static func mana_menge(s: Stapel, je: float, aufrunden: bool) -> int:
	var roh := je * float(s.anzahl)
	return int(ceil(roh - 0.000001)) if aufrunden else int(floor(roh + 0.000001))


## K-948: Die eigene Zauberkreatur, die das abgesaugte Mana bekommt: der erste lebende eigene Stapel mit Kreaturenmana
## (`mana_max` > 0) außer dem Scheusal selbst [Annahme: welche das Original bei mehreren wählt, ist nicht gemessen].
## null ohne eine.
func manaraub_empfaenger(s: Stapel):
	for o in stapel:
		if o != s and o.lebt and o.seite == s.seite and o.anzahl > 0 and o.mana_max > 0:
			return o
	return null


## K-948: Wie viel Mana Absaugen jetzt nähme -- aufgerundet, am Mana des Feindhelden gekappt; 0 ohne Feindhelden, ohne
## Mana dort oder ohne eigene Zauberkreatur.
func manaraub_menge(s: Stapel, je: float) -> int:
	var gegner_held = helden.get(1 - s.seite)
	if gegner_held == null or manaraub_empfaenger(s) == null: return 0
	return mini(mana_menge(s, je, true), maxi(0, Rules_Held.von(gegner_held).mana))


## Was zu **Kampfbeginn** geschieht (K-200): bisher nur der Manadiebstahl des Imps. Der Kern
## hatte dafuer keinen Haken -- `aufstellen` ist Aufbau, `zugbeginn` ist je Stapel und Zug.
## Liefert die Ereignisse; der Aufrufer ruft die Funktion einmal, nachdem beide Armeen
## stehen.
## R-815: Maske des Doppelgängers -- je Stufe, die der Gegner höher steht, ein Attributwurf des Trägers (Klassengewichte),
## nur für diesen Kampf [Exe: Konst::f_00d55cc0; R132]: Angriff/Verteidigung über `held_eff`, Zauberkraft über
## `held_zusatzkraft`, Wissen als Mana (+10 je Punkt). Ohne gegnerischen Helden nichts.
func _doppelgaenger(rng: RandomNumberGenerator) -> void:
	for sd in [0, 1]:
		var h = helden.get(sd)
		var g = helden.get(1 - sd)
		if not (h is Dictionary) or not (g is Dictionary) or not Rules_Artifacts.traegt(h, "MASK_OF_DOPPELGANGER"): continue
		var d := maxi(0, Rules_Held.von(g).level - Rules_Held.von(h).level)
		if d <= 0: continue
		# Ein Wegwerfheld derselben Klasse würfelt die fehlenden Stufen (Wissen 99, damit Rules_Hero.level_up_stat nie
		# Zauberkraft in Wissen tauscht).
		var tmp := Rules_Held.von({"class": Rules_Held.von(h).klasse_oder("Knight"), "attack": 0, "defence": 0, "spellpower": 0,
			"knowledge": 99})
		var w := rng if rng != null else RandomNumberGenerator.new()
		for i in d: Rules_Hero.level_up_stat(tmp.daten, w)
		var eff: Dictionary = held_eff.get(sd, {})
		eff["attack"] = int(eff.get("attack", 0)) + tmp.attack
		eff["defence"] = int(eff.get("defence", 0)) + tmp.defence
		held_eff[sd] = eff
		var sb: Dictionary = seiten_bonus.get(sd, {})
		sb["held_zauberkraft"] = int(sb.get("held_zauberkraft", 0)) + tmp.spellpower
		seiten_bonus[sd] = sb
		Rules_Held.von(h).mana = Rules_Held.von(h).mana + (tmp.knowledge - 99) * 10


func kampf_beginn(rng: RandomNumberGenerator = null) -> Array:
	var ev: Array = []
	# R-130: einmal je Kampf -- `ausspielen` ruft ihn jetzt selbst, der Darsteller in
	# `_kampf_beginnen`; bis dahin riefen ihn nur die Tests, und Fernsteuerung (K-140) wie
	# Kampfbeginn-Mana (K-200) blieben im echten Kampf stumm.
	if _kampf_begonnen: return ev
	_kampf_begonnen = true
	_doppelgaenger(rng)                     # R-815
	if skript != null:                       # R-490: combatStarted() liefert ab jetzt 1
		skript_gestartet = true
		skript.beginn()
	# R-480: Sperren des Bannzerstörers gelten nur für einen Kampf.
	for sd in [0, 1]:
		if helden[sd] is Dictionary: Rules_Held.von(helden[sd]).kampf_gesperrt_vergessen()
	ev.append_array(_spez_kampfbeginn(rng))
	ev.append_array(_perk_kampfbeginn(rng))   # R-100
	ev.append_array(_satz_kampfbeginn())      # R-745
	# S-660: Schädelhaufen -- je Stadt des Spielers mit dem Gebäude +50 Wut zu Beginn jedes Kampfes [Exe: Kampf::f_00b64e80;
	# Daten: PileOfOurFoes_StartRPBonus 50; Annahme: der Port führt die Wut je Seite, nicht je Stapel]
	for sd2 in [0, 1]:
		var n_haufen := int(Dictionary(sonderbauten.get(sd2, {})).get("schaedelhaufen", 0))
		if n_haufen > 0 and helden.get(sd2) != null and Rules_Rassen.fertigkeit(helden[sd2]) == "HERO_SKILL_DEMONIC_RAGE":
			rage[sd2] = float(rage[sd2]) + SCHAEDELHAUFEN_WUT * float(n_haufen)
			rage_pruefen(sd2)
			ev.append({"art": "schaedelhaufen", "seite": sd2, "wut": SCHAEDELHAUFEN_WUT * n_haufen})
	if not Rules_Faehigkeiten.AKTIV: return ev
	# K-140: *Fernsteuerung* -- "Zu Beginn des Kampfes uebernimmt der Held die Kontrolle ueber
	# eine feindliche Kriegsmaschine" [Daten: skills.json]. **Welche**, sagt keine Quelle; der
	# Port nimmt die erste **[Annahme]**. Die Maschine wechselt die Seite, ihr Feld bleibt.
	for seite in [0, 1]:
		if not Rules_Kriegsmaschinen.fernsteuerung(helden.get(seite)): continue
		for o in stapel:
			if not o.lebt or not o.ist_maschine or o.seite == seite: continue
			o.seite = seite
			if o.comb != null: o.comb.side = seite
			ev.append({"art": "fernsteuerung", "stapel": o, "seite": seite})
			break

	for s in stapel:
		if not s.lebt: continue
		for ab in Rules_Faehigkeiten.MANA:
			if not s.hat(ab): continue
			var eintrag: Dictionary = Rules_Faehigkeiten.MANA[ab]
			if str(eintrag.wann) != "kampfbeginn": continue
			var weg := _mana_nehmen(s, float(eintrag.je), bool(eintrag.stiehlt), bool(eintrag.get("aufrunden", false)))
			if weg > 0: ev.append({"art": "mana", "stapel": s, "menge": weg, "name": ab})
	return ev


## „Bis Kampfende" als Effektdauer (Drachensegen) [Annahme: kein Kampf dauert so lange].
const DAUER_KAMPF := 9999.0
var _kampf_begonnen := false

## R-490: Kampfskript des Originals (StartCombat(…, skript) einer Kampagnenkarte). Der Kern kennt nur einen Beobachter
## mit vier Methoden, nicht die Lua-Maschine (INV-2): `beginn()`, `zug(stapel, seite) -> bool` (true = das Skript hat
## den Zug übernommen; `stapel` null = Held), `tod(stapel)`, `warten(sekunden)`. Szene und Schnellkampf treffen ihn an
## denselben Stellen: Kampfbeginn, Zugbeginn, Heldenzug, Tod. `skript_sieger` setzt Finish(seite), `auto_ende` =
## EnableAutoFinish -- aus, endet der Kampf nicht von selbst, wenn eine Seite fällt, sondern erst mit Finish.
var skript = null
var skript_gestartet := false
var skript_sieger := -1
var auto_ende := true
## So lange ein Skript nach dem Fall einer Seite höchstens auf Finish wartet (Sekunden Skriptzeit) [Annahme].
const SKRIPT_WARTEN_MAX := 120.0


## Heldenzug (R-490): Szene (`_hero_turn`) und Schnellkampf fragen das Kampfskript. true = Zug übernommen.
func held_zug_skript(seite: int) -> bool:
	return skript != null and bool(skript.zug(null, seite))


## Ist der Kampf vorbei? Mit Kampfskript: Finish entscheidet; ohne Auto-Ende wartet der Kampf auf Finish.
func skript_ende_offen() -> bool:
	return skript != null and not auto_ende and skript_sieger < 0


## R-130: Spezialisierungen, die zu Kampfbeginn wirken -- Elfenzorn, Drachensegen, Giftmischer,
## Pfeilregen. Liefert Ereignisse für den Darsteller.
func _spez_kampfbeginn(rng: RandomNumberGenerator) -> Array:
	var ev: Array = []
	for seite in [0, 1]:
		var h = helden.get(seite)
		if h == null: continue
		var spez := Rules_Held.von(h).specialization
		var L := maxi(1, Rules_Held.von(h).level)
		match spez:
			"ElvenFury":
				# Elfenzorn (Alaron, Talanar): Klingentänzer, Jäger und Druiden samt Aufwertungen sind
				# erzürnt [Fan-Messung] -- die Fähigkeit wird angehängt, der Rest läuft wie bei jedem Erzürnten.
				var ef_keys: Array = Rules_Modifiers.SPECIALIZATIONS.ElvenFury.creatures
				for s in stapel:
					if s.lebt and s.seite == seite and ef_keys.has(s.key) and not s.hat("ABILITY_ENRAGED"):
						s.faehigkeiten.append("ABILITY_ENRAGED")
						ev.append({"art": "elfenzorn", "stapel": s})
			"Dragonblessed":
				# Von den Drachen Gesegnet (Isabel): Göttliche Kraft auf Meisterstufe auf die ganze
				# Armee, den ganzen Kampf [Fan-Messung].
				for s in stapel:
					if s.lebt and s.seite == seite and not s.ist_maschine:
						var segen := Rules_Magic.effect_for("Bless", 3, Rules_Magic.spellpower(h, "Bless"), L)
						segen["remaining"] = DAUER_KAMPF
						Rules_Effects.add(s.effekte, segen)
						ev.append({"art": "drachensegen", "stapel": s})
			"PoisonMaster":
				# Giftmischer (Lethos): jeder Feindstapel wird mit 10 %+2 %·L vergiftet, ohne Mana
				# [Daten: Poisoner_PlagueProb 0,1, …PerLevel 0,02]; Meisterschaft und Zauberkraft wie
				# beim Wirken [Annahme]. Ohne Zufallsquelle (Vorschau) passiert nichts.
				if rng != null:
					var chance := Rules_Modifiers.chance("PoisonMaster", L)
					for s in stapel:
						if not s.lebt or s.seite == seite or s.ist_maschine: continue
						if Rules_Magic.immunity_reason("Plague", s.faehigkeiten) != "": continue
						if rng.randf() < chance:
							var gift := Rules_Magic.effect_for("Plague", Rules_Magic.mastery(h, "DARK"), Rules_Magic.spellpower(h, "Plague"), L)
							Rules_Effects.add(s.effekte, gift)
							ev.append({"art": "gift", "stapel": s})
			"StormofArrows":
				# Pfeilregen (Findan): Jäger und Druiden schießen zu Kampfbeginn 20 %+2 %·L ihres Schadens
				# auf den schwächsten Feindstapel [Fan-Messung]; „schwächster" = wenigste Trefferpunkte
				# gesamt, ohne Munitionsverbrauch [Annahme].
				var pr_keys: Array = Rules_Modifiers.SPECIALIZATIONS.StormofArrows.creatures
				var pr = Rules_Modifiers.SPEZ_FAN.StormofArrows
				var koeff := float(pr.schaden_basis) + float(pr.schaden_je_stufe) * float(L)
				for s in stapel:
					if not s.lebt or s.seite != seite or not pr_keys.has(s.key) or s.schuss <= 0: continue
					var ziel = _schwaechster_feind(seite)
					if ziel == null: break
					var dmg := schlagen(s, ziel, true, rng, false, koeff)
					ev.append({"art": "pfeilregen", "stapel": s, "ziel": ziel, "schaden": dmg})
	return ev


## R-100: Befähigungen zu Kampfbeginn -- Blutgedächtnis (50–100 Wut [Daten-Text]), Absolute Rage (+500
## [Daten-Text]), Stehvermögen (+10 % TP im nächsten Kampf nach dem Erlernen [Daten: Bodybuilding_HPBonusPercent]),
## Künstlicher Ruhm (Maschinen und Golems bekommen die Moral aus `moral_von`).
## R-745: Zwergenkönige (4 Teile) -- jeder eigene Stapel bekommt zu Kampfbeginn Steinhaut und Geschosse abwehren für
## 10 Züge [Exe: Konst::f_00db0550 aus CCombatHero::vslot13_o160; Daten: Dwarven_4_Creature_SpellsBuffsTurns 10;
## Annahme: Wirkung wie der Zauber ohne Meisterschaft mit der Zauberkraft des Helden].
const SCHAEDELHAUFEN_WUT := 50
const ZWERGENSATZ_ZAUBER := ["StoneSkin", "Deflect_Arrows"]
const ZWERGENSATZ_ZUEGE := 10.0
func _satz_kampfbeginn() -> Array:
	var ev: Array = []
	for seite in [0, 1]:
		var h = helden.get(seite)
		if h == null or int(Rules_Artifacts.modifiers(h).get("start_stoneskin_deflect", 0)) <= 0: continue
		var L := maxi(1, Rules_Held.von(h).level)
		for s in stapel:
			if not s.lebt or s.seite != seite or s.ist_maschine: continue
			for id in ZWERGENSATZ_ZAUBER:
				var e := Rules_Magic.effect_for(id, 0, Rules_Magic.spellpower(h, id), L)
				if e.is_empty(): continue
				e["remaining"] = ZWERGENSATZ_ZUEGE
				Rules_Effects.add(s.effekte, e)
			ev.append({"art": "zwergensatz", "stapel": s})
	return ev


## R-745: Todesumarmung (4 Teile) beim Gegner -- trifft einen Stapel schlechte Moral, sinken Angriff und Verteidigung um
## 20 % bis zu seinem nächsten Zug [Exe: Kampf::f_00b6cc20, SPELL_ARTFSET_NECROMANCERS_DEBUFF 206; Konst::f_00b6d390,
## f_00b66530; Annahme: ein Zug]. `ids` = die von der Zeitleiste übersprungenen (Rules_ATB.last_skipped).
func schlechte_moral(ids: Array) -> void:
	for id in ids:
		var s = nach_id.get(str(id))
		if s == null or not s.lebt: continue
		var h = helden.get(1 - s.seite)
		if Rules_Artifacts.satz(h, "death_embrace") < 4: continue
		var anteil := absf(float(Rules_Artifacts.modifiers(h).get("enemy_morale_fail_ad_pct", -20))) / 100.0
		Rules_Effects.add(s.effekte, Rules_Effects.make("NecroSetDebuff", "Todesumarmung", 1.0, false,
			{"attack": -float(int(anteil * float(s.wert("AttackSkill")))), "defence": -float(int(anteil * float(s.wert("DefenceSkill"))))}))


func _perk_kampfbeginn(rng: RandomNumberGenerator) -> Array:
	var ev: Array = []
	for seite in [0, 1]:
		var h = helden.get(seite)
		if h == null: continue
		if Rules_Rassen.fertigkeit(h) == "HERO_SKILL_DEMONIC_RAGE":
			var wut := 0.0
			if Rules_Skills.wirkt(h, "HERO_SKILL_MEMORY_OF_OUR_BLOOD"):
				var lo := int(Rules_Skills.zahl("HERO_SKILL_MEMORY_OF_OUR_BLOOD", "wut_min"))
				var hi := int(Rules_Skills.zahl("HERO_SKILL_MEMORY_OF_OUR_BLOOD", "wut_max"))
				wut += float(rng.randi_range(lo, hi)) if rng != null else float(lo + hi) / 2.0
			if Rules_Skills.wirkt(h, "HERO_SKILL_ABSOLUTE_RAGE"): wut += Rules_Skills.zahl("HERO_SKILL_ABSOLUTE_RAGE", "wut")
			if wut > 0.0:
				rage[seite] = float(rage[seite]) + wut
				rage_pruefen(seite)
				ev.append({"art": "wut_start", "seite": seite, "wut": wut})
		if Rules_Held.von(h).stehvermoegen_offen:
			var pct := Rules_Skills.zahl("HERO_SKILL_BODYBUILDING", "tp_pct") / 100.0
			for s in stapel:
				if s.lebt and s.seite == seite and not s.ist_maschine:
					var plus := int(round(float(s.tp_je) * pct))
					s.tp_je += plus
					s.tp_spitze += plus
			Rules_Held.von(h).stehvermoegen_offen = false
			ev.append({"art": "stehvermoegen", "seite": seite})
		if Rules_Skills.wirkt(h, "HERO_SKILL_ARTIFICIAL_GLORY"):
			for s in stapel:
				if s.lebt and s.seite == seite and (s.ist_maschine or s.hat("ABILITY_MECHANICAL")) and s.comb != null:
					s.comb.morale_immune = false
					s.comb.morale = moral_von(s)
	return ev


## R-100: gute Moral eines eigenen Stapels -- Hochgefühl des Kampfes (+50 Wut [Daten-Text]) und Empathie
## (Held +0,1 Zeitleiste [Daten: Empathy_ATBAffectionOnMorale]). `ausspielen` ruft es nach der Aktion; der
## Darsteller dort, wo er die gute Moral meldet.
func gute_moral(s: Stapel) -> void:
	var h = held_von(s)
	if h == null: return
	if Rules_Skills.wirkt(h, "HERO_SKILL_BATTLE_ELATION") and Rules_Rassen.fertigkeit(h) == "HERO_SKILL_DEMONIC_RAGE":
		rage[s.seite] = float(rage[s.seite]) + Rules_Skills.zahl("HERO_SKILL_BATTLE_ELATION", "wut")
		rage_pruefen(s.seite)
	# R-745: Löwensatz (3 Teile) wirkt wie Empathie [Exe: CCombatHero::vslot11_o160 0x00dafbf0]
	if (Rules_Skills.wirkt(h, "HERO_SKILL_EMPATHY") or float(Rules_Artifacts.modifiers(h).get("hero_atb_per_morale_pct", 0)) > 0.0) and atb != null and held_comb[s.seite] != null:
		atb.shift_atb(held_comb[s.seite], Rules_Skills.zahl("HERO_SKILL_EMPATHY", "atb", 0.1))


## Brennende Erde (R-100): ein feindlicher Nahkämpfer nimmt bei jeder Bewegung 3·L Schaden
## [Daten: SoilBurnDamagePerHeroLevel 3]; „im Nahkampf angreifende Kreaturen" = keine Schützen [Annahme].
## `ausspielen` ruft es nach jeder Bewegung; der Darsteller nach seiner.
func brennende_erde(s: Stapel) -> int:
	if not s.lebt or s.ist_maschine or s.ist_schuetze() or s.gelaufene_felder <= 0: return 0
	var gh = helden.get(1 - s.seite)
	if gh == null or not Rules_Skills.wirkt(gh, "HERO_SKILL_SOIL_BURN"): return 0
	var dmg := int(Rules_Skills.zahl("HERO_SKILL_SOIL_BURN", "je_stufe") * float(maxi(1, Rules_Held.von(gh).level)))
	schaden_anwenden(s, dmg)
	if s.anzahl <= 0 and s.lebt: gefallen(s)
	return dmg


## R-100: Regeln der Heldenhandlungen des Ritters, Nekromanten und Zauberers -- die **Auslösung** (Menü,
## Zeitleiste) gehört zur Naht der Heldenhandlungen (K-360); hier steht, was sie tun.
## Segnung (R28): +1 Verteidigung [Daten: Prayer_DefenceBonus], +10 % Initiative [Daten: Prayer_InitiativeBonus];
## Angriff und Moral +1 [Daten-Text; Annahme: wie die Verteidigung]. Der Vorbildliche Ritter verdoppelt den
## Bonus [Daten: WhiteKnight_PrayerMultiplier 2; Exe R28: auf den Bonus, nicht den Faktor; bestätigt: Emulation (r28_ritterblock, 181 Fälle, R-998)]. Nicht auf Untote und
## Mechanische [Daten-Text]. Dauer 2 + 0,25·L Züge (`heldenhandlung_dauer`, R-400).
## R-400: Dauer der Heldenhandlungen Segnung und Heulen der Todesfee: 2 + 0,25 x Heldenstufe Zuege. Der Stufenanteil
## ist `PrayerLevelMultiplier` bzw. `DeathScreamLevelMultiplier` 0,25 [Daten: DefaultStats HeroSkills]; der Grundwert 2
## steht in keiner Spieldatei (`Prayer.xdb` hat `<duration/>` leer) und ist gemessen [Messung Original, I-430: Heulen auf
## Stufe 1 „2.25 Züge“, Segnung auf Stufe 2 „2.50 Züge“ in der Buchvorschau]. Vorher rechnete der Port 1 + floor(0,25 L).
const HELDENHANDLUNG_DAUER_BASIS := 2.0
const HELDENHANDLUNG_DAUER_JE_STUFE := 0.25


static func heldenhandlung_dauer(stufe: int) -> float:
	return HELDENHANDLUNG_DAUER_BASIS + HELDENHANDLUNG_DAUER_JE_STUFE * float(maxi(1, stufe))


func segnung(seite: int) -> Array:
	var h = helden.get(seite)
	var aus: Array = []
	if h == null or not Rules_Skills.wirkt(h, "HERO_SKILL_PRAYER"): return aus
	var f := 1.0
	if Rules_Held.von(h).specialization == "ParagonKnight": f = Rules_Skills.zahl("HERO_SKILL_PRAYER", "ritter_faktor", 2.0)
	var L := maxi(1, Rules_Held.von(h).level)
	var dauer: float = heldenhandlung_dauer(L)
	var v := Rules_Skills.zahl("HERO_SKILL_PRAYER", "verteidigung") * f
	var ini := Rules_Skills.zahl("HERO_SKILL_PRAYER", "initiative") * 100.0 * f
	for s in stapel:
		if not s.lebt or s.seite != seite or s.ist_maschine or s.hat("ABILITY_UNDEAD") or s.hat("ABILITY_MECHANICAL"): continue
		Rules_Effects.add(s.effekte, Rules_Effects.make("Prayer", "Segnung", dauer, true, {"attack": v, "defence": v, "morale": v, "initiative_pct": ini}, 1, L))
		aus.append(s)
	return aus


## Göttliche Führung (R28): +0,33 Zeitleiste, bei 1,0 gekappt [Daten: Encourage_ATBIncrease; Exe: R28].
func goettliche_fuehrung(s: Stapel) -> float:
	var h = held_von(s)
	if h == null or s.comb == null or atb == null or not Rules_Skills.wirkt(h, "HERO_SKILL_ENCOURAGE"): return 0.0
	var vorher := float(s.comb.atb)
	atb.set_atb(s.comb, minf(1.0, vorher + Rules_Skills.zahl("HERO_SKILL_ENCOURAGE", "atb")))
	return float(s.comb.atb) - vorher


## Heulen der Todesfee: Moral −1, Glück −1, Initiative −10 % für alle lebenden Feinde [Daten:
## DeathScream_MoralePenalty, _InitiativePenalty; Glück Daten-Text]; Heulen des Grauens −6 Moral dazu
## [Daten-Text]. „Lebendig" = weder untot, mechanisch noch elementar [Annahme]. Dauer wie die Segnung
## (`heldenhandlung_dauer`). R-400: Die Spezialisierung Todesfee (Deirdre) verdoppelt Moral und Glueck
## [Daten: DarkEissary_DeathScreamMultiplier 2], **nicht** die Initiative [Messung Original, I-430 kampf_010: Spaeher
## Moral 1 / Glueck 0 / Initiative 10 -> -1 / -2 / 9]. Ein Wachstum mit der Stufe zeigen weder Daten noch Messung --
## mit der Stufe waechst die Dauer; ob der Spieltext („steigert sich mit jeder neuen Heldenstufe“) mehr meint, ist offen.
func todesfee_heulen(seite: int) -> Array:
	var h = helden.get(seite)
	var aus: Array = []
	if h == null or not Rules_Skills.wirkt(h, "HERO_SKILL_DEATH_SCREAM"): return aus
	var L := maxi(1, Rules_Held.von(h).level)
	var moral := -Rules_Skills.zahl("HERO_SKILL_DEATH_SCREAM", "moral")
	var glueck := -Rules_Skills.zahl("HERO_SKILL_DEATH_SCREAM", "glueck")
	if Rules_Held.von(h).specialization == "Banshee":
		var faktor := Rules_Rassen.zahl("nekro_sonstiges", "DarkEissary_DeathScreamMultiplier", 2.0)
		moral *= faktor
		glueck *= faktor
	if Rules_Skills.wirkt(h, "HERO_SKILL_ABSOLUTE_FEAR"): moral -= Rules_Skills.zahl("HERO_SKILL_DEATH_SCREAM", "grauen_moral")
	# R-745: Todesumarmung (2 Teile) beim Nekromanten -- Moral und Glück je −1 mehr, Initiativeverlust ×2
	# [Exe: Konst::f_00d53050 0x00d531c2, f_00d53591, f_00c78b20 0x00c78cb1; Daten: BansheeWhail_DeMorale/DeLuck 1, ×2]
	var ini_mult := 1.0
	if Rules_Artifacts.satz(h, "death_embrace") >= 2 and Rules_Held.von(h).klasse == "Necromancer":
		moral -= 1.0; glueck -= 1.0; ini_mult = 2.0
	for s in stapel:
		if not s.lebt or s.seite == seite or s.ist_maschine: continue
		if s.hat("ABILITY_UNDEAD") or s.hat("ABILITY_MECHANICAL") or s.hat("ABILITY_ELEMENTAL"): continue
		Rules_Effects.add(s.effekte, Rules_Effects.make("DeathScream", "Heulen der Todesfee", heldenhandlung_dauer(L), false,
			{"morale": moral, "luck": glueck, "initiative_pct": -Rules_Skills.zahl("HERO_SKILL_DEATH_SCREAM", "initiative_pct") * ini_mult}, 1, L))
		aus.append(s)
	return aus


## Bannen: 10·Stufe + 10·Meisterschaft der Beschwörenden Magie Schaden an jeden beschworenen oder
## herbeigerufenen Feind [Daten: Unsummon_DamagePerHeroLevel, _DamagePerSkillMastery].
func bannen(seite: int) -> Array:
	var h = helden.get(seite)
	var aus: Array = []
	if h == null or not Rules_Skills.wirkt(h, "HERO_SKILL_UNSUMMON"): return aus
	var dmg := int(Rules_Skills.zahl("HERO_SKILL_UNSUMMON", "je_stufe") * float(maxi(1, Rules_Held.von(h).level)) + Rules_Skills.zahl("HERO_SKILL_UNSUMMON", "je_meisterschaft") * float(Rules_Magic.mastery(h, "SUMMONING")))
	for s in stapel:
		if not s.lebt or s.seite == seite or not (s.gerufen or s.ist_phantom): continue
		var tot := schaden_anwenden(s, dmg)
		aus.append({"stapel": s, "schaden": dmg, "getoetet": tot})
		if s.anzahl <= 0 and s.lebt: gefallen(s)
	return aus


## Lebender Feindstapel (keine Maschine) mit den wenigsten Trefferpunkten gesamt; null, wenn keiner.
func _schwaechster_feind(seite: int):
	var bester = null
	for o in stapel:
		if not o.lebt or o.anzahl <= 0 or o.seite == seite or o.ist_maschine: continue
		if bester == null or o.gesamt_tp() < bester.gesamt_tp(): bester = o
	return bester


## R-130: Start-ATB der Spezialisierungen -- Rasches Zuschlagen (Tieru, Wyngaal: ganze Armee
## +0,01·L) und Zentaurkommandant (Haggash: Zentauren +0,01·L) [Daten: Waylayer_ATBShiftPerLevel,
## CentaurMistress_StartATBBonusPerHeroLevel]. Nach `atb.start()`; ein zweiter Aufruf tut nichts.
var _start_atb_vergeben := false
func startaufstellung_spezialisierung() -> Array:
	var ev: Array = []
	if atb == null or _start_atb_vergeben: return ev
	_start_atb_vergeben = true
	for s in stapel:
		if not s.lebt or s.comb == null or s.ist_maschine or held_von(s) == null: continue
		var e: Dictionary = eff_von(s)
		var v := float(e.get("atb_start", 0.0)) + float(Dictionary(e.get("creature_bonus", {})).get(s.key, {}).get("atb_start", 0.0))
		if v > 0.0:
			atb.shift_atb(s.comb, v)
			ev.append({"art": "start_atb", "stapel": s, "wert": v})
	return ev


## Effektdauern fortschreiben (kopfloser Lauf; der Darsteller tut es in `_tick_effects`).
var _letzte_zeit := 0.0
func _effekte_fortschreiben() -> void:
	effekte_fortschreiben()


## K-880: Zauber- und Feldwirkungen nach der vergangenen Zeit fortschreiben -- vor dem Zug eines Stapels, in Szene und Kern
## an derselben Stelle (nach dem Portal, vor dem Zugbeginn). Liefert, was ablief, für die Anzeige:
## {effekte: [{stapel, name}], hypnose: [Stapel], felder: [Feld]}.
func effekte_fortschreiben() -> Dictionary:
	var aus := {"effekte": [], "hypnose": [], "felder": []}
	if atb == null: return aus
	var dt := atb.time - _letzte_zeit
	_letzte_zeit = atb.time
	if dt <= 0.0: return aus
	for s in stapel:
		if s.lebt and not s.effekte.is_empty():
			for e in Rules_Effects.tick(s.effekte, dt):
				aus.effekte.append({"stapel": s, "name": str(e.get("name", e.get("id", "")))})
		if s.hypnose_seite >= 0 and not Rules_Effects.has(s.effekte, "Hypnotize") and not _verfuehrung_haelt(s):   # R-010, K-976
			_hypnose_ende(s)
			aus.hypnose.append(s)
	# R-010: Feldwirkungen mit Ablauf (Feuerwall 3 Züge, Klingenwall P Züge) verschwinden.
	for c in feldwirkungen.keys():
		var fw: Dictionary = feldwirkungen[c]
		if fw.has("bis") and float(fw.bis) <= atb.time:
			feldwirkungen.erase(c)
			if bool(fw.get("hindernis", false)): hindernisse.erase(c)
			aus.felder.append(c)
	return aus


## K-880: Initiative und Moral aller Stapel nach dem Stand jetzt -- vor jeder Zugwahl (`atb.next_actor`), in Szene und
## Kern. Die Leiste rückt mit der aktuellen Initiative vor (10_kampf §2: atb += dt·ini/10); Eile, Verlangsamung und Auren
## wirken also sofort. Bis K-880 frischte der Kern nur am eigenen Zugbeginn auf, die Szene bei jeder Anzeige.
func werte_auffrischen() -> void:
	for s in stapel:
		if s.lebt and s.comb != null:
			s.comb.initiative = initiative_von(s)
			s.comb.morale = moral_von(s)


## K-880: Den Zug eines Stapels beenden -- dieselbe Folge in Szene und Kern:
## - Graben: Schaden am Ende jedes Zugs, in dem der Stapel im Graben steht (10_kampf §10, „bleibt stehen“) [Annahme:
##   auch nach Warten, Verteidigen und Schuss wie bisher in der Szene; der Kern rechnete ihn nur nach einer Bewegung];
## - ATB nach der Aktion, nach einem Schuss mit dem Jäger-Satz (R10, bisher nur im Kern), gute Moral;
## - nach einer normalen Aktion `_nach_aktion` (Feuerwall am Zugende, Raserei, Hypnose, Feigheit; bisher nur im Kern).
## `tod_buchen` wie bei `schlagen`. Liefert {gute_moral, graben, graben_tote, feuer, feuer_tote}.
func aktion_beenden(s: Stapel, art: String, rng: RandomNumberGenerator, schuss: bool = false,
		tod_buchen: bool = true) -> Dictionary:
	var aus := {"gute_moral": false, "graben": 0, "graben_tote": 0, "feuer": 0, "feuer_tote": 0}
	var dmg := graben_schaden(s) if s.lebt and s.anzahl > 0 else 0
	var ab: Dictionary = rage_absorbieren(s, dmg)      # die Blutrage fängt auch den Graben ab (wie bisher die Szene)
	if int(ab.get("absorbiert", 0)) > 0: dmg = int(ab.get("schaden", dmg))
	if dmg > 0:
		aus.graben = dmg
		aus.graben_tote = schaden_anwenden(s, dmg)
		tote_buchen(s, int(aus.graben_tote), 1 - s.seite)   # T-960
		if tod_buchen and s.anzahl <= 0 and s.lebt: aus["tod"] = gefallen(s)   # K-910: die Ereignisse für die Szene
	# K-890: die Moral nach dem Stand am Zugende -- die Szene frischte sie nach dem Schlag auf (`_refresh_stack`), der Kern
	# würfelte mit dem Wert vor der Zugwahl (werte_auffrischen); stand der Stapel danach an einer Aura, lief der Würfel anders.
	if s.comb != null and s.lebt: s.comb.morale = moral_von(s)
	if s.comb != null and atb != null and atb.end_action(s.comb, art, _schuetzen_atb_opts(s) if schuss else {}) \
			and s.lebt and s.anzahl > 0:
		gute_moral(s)   # R-100
		aus.gute_moral = true
	if art == "normal":
		aus.merge(_nach_aktion(s, tod_buchen), true)   # R-010
		tote_buchen(s, int(aus.get("feuer_tote", 0)), 1 - s.seite)   # T-960
	return aus


# ============================================================ R-010: Feldzauber, Beschwörungen, Kontrolle
## Feldzauber und Beschwörungen ohne Ziel-Stapel. `z.feld` ist das Zielfeld.
## Feuerfalle: 2/4/6/8 Minen à 50+10P auf freien Feldern im 5×5 [Daten]; Arkaner Kristall: ein Hindernisfeld
## (Explosion 40+8P… [Daten] wartet auf angreifbare Feldobjekte); Klingenwall: drei Hindernisfelder (R33) für
## P Züge [Daten: Dauer]; Elementare: PerPower·P Stück [Daten], Element nach Gelände (Feuerkrieger: Feuer, ×1,4);
## Phönix: einer je Seite mit den Werten aus ConjuredPhoenix.xdb, P-Faktor 1/Divisor [Daten: damage 4/3/2/1];
## Insektenstock: Stapel mit STOCK_TP/STOCK_INI, Verteidigung = Heldenstufe, der selbst zaubert.
func _feldzauber(z: Dictionary, seite: int, base: String, m: int, p: int, h, rng: RandomNumberGenerator) -> void:
	var feld: Vector2i = z.get("feld", Vector2i(-1, -1))
	z.feldzauber = true
	z.felder = []
	match base:
		"Land_Mine":
			var n := maxi(0, int(Rules_Magic.value(base, m, p, "duration")))
			var frei: Array = []
			for c in Rules_Magic.area_cells(base, feld):
				if im_feld(c) and not versperrt(c, 1, null) and not feldwirkungen.has(c): frei.append(c)
			while n > 0 and not frei.is_empty():
				var i := rng.randi_range(0, frei.size() - 1) if rng != null else 0
				var c: Vector2i = frei[i]; frei.remove_at(i)
				feldwirkungen[c] = {"art": "mine", "schaden": int(Rules_Magic.damage(base, m, p)), "seite": seite}
				z.felder.append(c); n -= 1
			z.getroffen = not z.felder.is_empty()
		"ArcaneCrystal":
			if im_feld(feld) and not versperrt(feld, 1, null) and not feldwirkungen.has(feld):
				feldwirkungen[feld] = {"art": "kristall", "explosion": int(Rules_Magic.damage(base, m, p)), "seite": seite, "hindernis": true}
				hindernisse[feld] = true
				z.felder.append(feld); z.getroffen = true
		"BladeBarrier":
			var bis := (atb.time if atb != null else 0.0) + float(maxi(1, p))
			for c in Rules_Magic.area_cells(base, feld):
				if im_feld(c) and not versperrt(c, 1, null) and not feldwirkungen.has(c):
					feldwirkungen[c] = {"art": "klingenwall", "tp": int(Rules_Magic.damage(base, m, p)), "bis": bis, "seite": seite, "hindernis": true}
					hindernisse[c] = true
					z.felder.append(c)
			z.getroffen = not z.felder.is_empty()
		"Summon_Elementals":
			var key := str(z.get("beschwoerung", "")) if str(z.get("beschwoerung", "")) != "" else beschwoerung_kreatur(base, gelaende, h, rng)
			# K-985: mindestens einer; Feuerkrieger: immer Feuer, trunc(f32(n) · 1,4f); danach halbiert der Ring des Bannens
			# des Gegenhelden (vslot 0x318 = Ring-Zähler > 0, K-982) -- alles in `elementar_zahl` [Exe: FUN_00d5c4f0;
			# bestätigt: Emulation (r128_hypnose_teleport, r131_ring_des_bannens, R-993)]
			var n := elementar_zahl(Rules_Magic.value(base, m, p),
				h != null and Rules_Skills.wirkt(h, "HERO_SKILL_FIRE_AFFINITY"), ring_bannen_gegen(seite))
			var n_vor_woche := n
			if woche != "" and woche == str(ELEMENTAR_WOCHE.get(key, "~")):      # R-560: Woche des Elements
				n = elementar_woche(n, woche)
			var d: Dictionary = kreaturen.get(key, {})
			if n <= 0 or d.is_empty(): z.grund = "keine Elementare (%d, %s)" % [n, key]; return
			# K-983: das Original stellt selbst auf -- kein gewähltes Feld
			var platz_e = elementar_platz(seite, maxi(1, int(d.get("CombatSize", 1))), rng)
			if platz_e == null: z.grund = "kein Platz"; return
			z["ersetzt"] = _gerufenen_ersetzen(seite, "elementare")          # K-982: Neuwirken ersetzt
			var neu = _beschwoeren(seite, key, d, n, platz_e, base)       # K-905: Herkunft Zauber
			if neu != null: zauber_gerufen[seite]["elementare"] = neu
			if neu == null: z.grund = "kein Platz"; return
			z.beschworen = neu; z.getroffen = true
			z["gleichgewicht"] = _gleichgewicht(seite, key, n_vor_woche)      # K-997
		"ConjurePhoenix":
			var d: Dictionary = kreaturen.get(PHOENIX_KEY, {}).duplicate(true)
			if d.is_empty(): z.grund = "Phönix fehlt in creatures.json"; return
			# K-981/R131: float32 zur Null, Deckel 10000 auf TP und Schaden, abgeschnitten statt round() (`phoenix_wert`);
			# Teiler = int(Tabellenwert bei Kraft 0) [Exe: FUN_00abcc40, Konst::f_00d5eac0; bestätigt: Emulation
			# (r131_ring_des_bannens, R-993)]
			var teiler_ph := int(Rules_Magic.value(base, m, 0))
			var L := Rules_Held.von(h).level if h != null else 1
			d["Health"] = phoenix_wert(p, teiler_ph, 300.0, 30.0)
			d["MinDamage"] = phoenix_wert(p, teiler_ph, 0.0, 10.0); d["MaxDamage"] = phoenix_wert(p, teiler_ph, 0.0, 15.0)
			d["AttackSkill"] = 10 + 2 * L; d["DefenceSkill"] = 10 + 2 * L; d["Initiative"] = 15
			# K-982: Ring des Bannens -- int(TP) div 2 ohne Mindestwert [Exe: FUN_00abcc40 (cdq; sub; sar; cmove über +0x30);
			# bestätigt: Emulation (r131_ring_des_bannens, R-993)]
			if ring_bannen_gegen(seite): d["Health"] = int(d.Health) / 2
			# K-982: selbst aufgestellt wie die Elementare; ein neuer Phönix ersetzt den vorigen [Exe: FUN_00d5c7d0, FUN_00d5e940]
			var platz_p = elementar_platz(seite, maxi(1, int(d.get("CombatSize", 1))), rng)
			if platz_p == null: z.grund = "kein Platz"; return
			z["ersetzt"] = _gerufenen_ersetzen(seite, "phoenix")
			var neu = _beschwoeren(seite, PHOENIX_KEY, d, 1, platz_p, base)
			if neu == null: z.grund = "kein Platz"; return
			zauber_gerufen[seite]["phoenix"] = neu
			phoenix_gerufen[seite] = true
			z.beschworen = neu; z.getroffen = true
		"SummonHive":
			var L2 := Rules_Held.von(h).level if h != null else 1
			var d := {"_name": "Insektenstock", "_faction": "Neutrals", "Health": int(STOCK_TP[clampi(m, 0, 3)]),
				"Initiative": float(STOCK_INI[clampi(m, 0, 3)]) + 0.25 * float(p), "Speed": 0, "AttackSkill": 0,
				"DefenceSkill": L2, "MinDamage": 0, "MaxDamage": 0, "Shots": 0, "Power": 10000, "CreatureTier": 8,
				"CombatSize": 1, "Abilities": ["ABILITY_ELEMENTAL"]}
			d["Health"] = ring_halbiert(int(d.Health), ring_bannen_gegen(seite))     # K-982/K-905: Ring des Bannens, ohne Mindestwert 1
			var neu = _beschwoeren(seite, "Neutrals/Hive", d, 1, feld, base)
			if neu == null: z.grund = "kein Platz"; return
			neu.ist_stock = true; neu.stock_p = p
			# K-981: Anfangszeitleiste zufällig 0,5–1,0 [Exe: Konst::f_00c81b10; R131]
			if neu.comb != null and atb != null: atb.set_atb(neu.comb, rng.randf_range(0.5, 1.0) if rng != null else 0.75)
			z.beschworen = neu; z.getroffen = true
		_:
			z.grund = "unbekannter Feldzauber %s" % base


## Beschworenen Stapel der Seite anlegen -- am Zielfeld, sonst im Umkreis; der erste eigene Stapel gibt
## Herkunft und Anführer (wie beim Herbeirufen, K-190).
## K-983: Aufstellung beschworener Elementare [Exe: FUN_00d5e2c0; R128; unbestätigt]: Spalten ab der dritten vom eigenen
## Rand (Index 2) nach innen, Zeilen 1 bis Höhe−2; in der ersten Spalte mit freiem Feld ein zufälliges davon. null = kein Platz
## (dann entsteht nichts). [Annahme: „Spalte 2“ = Index 2 vom Rand]
func elementar_platz(seite: int, groesse: int, rng: RandomNumberGenerator):
	for i in range(2, spalten):
		var x: int = i if seite == 0 else spalten - 1 - i
		var frei: Array = []
		for y in range(1, zeilen - 1):
			var c := Vector2i(x, y)
			if im_feld(c) and not versperrt(c, groesse, null): frei.append(c)
		if not frei.is_empty():
			return frei[rng.randi_range(0, frei.size() - 1)] if rng != null else frei[0]
	return null


func _beschwoeren(seite: int, key: String, d: Dictionary, anzahl: int, feld: Vector2i, herkunft: String = ""):
	var rufer = null
	for o in stapel:
		if o.lebt and o.seite == seite and not o.ist_maschine: rufer = o; break
	if rufer == null: return null
	var groesse := maxi(1, int(d.get("CombatSize", 1)))
	var platz = feld if (im_feld(feld) and not versperrt(feld, groesse, null)) else _freier_platz_um(feld if im_feld(feld) else rufer.feld, groesse)
	if platz == null: return null
	var neu: Stapel = _gerufener_stapel(rufer, key, d, anzahl, platz)
	neu.herkunft_zauber = herkunft          # R121/K-905: Zaubernummer der Herkunft (Original: Slot 0x90 -> Slot 8)
	return neu


## K-997: Elementares Gleichgewicht -- ruft der Gegner Elementare, bekommt der Held mit der Befähigung ebenso viele
## des Gegenelements (vor dem Wochenbonus des Rufers, dann der eigene Wochenbonus), mindestens 1; mit Feueraffinität
## des Rufers immer Wasser [Exe: FUN_00d5c4f0 ab 0x00d5c68c, Paartabelle 0x00d5e280, FUN_00d5ede0]. Auf den Phönix
## antwortet es mit der halben Zahl (`count >> 1`) -- der Phönix des Ports ist ein Einzelner, das ergibt 0.
const GEGENELEMENT := {"Neutrals/Fire_Elemental": "Neutrals/Water_Elemental", "Neutrals/Water_Elemental": "Neutrals/Fire_Elemental",
	"Neutrals/Air_Elemental": "Neutrals/Earth_Elemental", "Neutrals/Earth_Elemental": "Neutrals/Air_Elemental"}
func _gleichgewicht(seite: int, key: String, n: int):
	var andere := 1 - seite
	var hg = helden.get(andere)
	if hg == null or not Rules_Skills.wirkt(hg, "HERO_SKILL_ELEMENTAL_BALANCE"): return null
	var gegen := str(GEGENELEMENT.get(key, ""))
	var d: Dictionary = kreaturen.get(gegen, {})
	if gegen == "" or d.is_empty(): return null
	var m := maxi(1, n)
	if woche != "" and woche == str(ELEMENTAR_WOCHE.get(gegen, "~")):
		m = maxi(1, int(floor(float(m) * float(Rules_Weeks.week(woche).get("summon_mult", 1.0)))))
	var rufer = null
	for o in stapel:
		if o.lebt and o.seite == andere and not o.ist_maschine: rufer = o; break
	if rufer == null: return null
	return _beschwoeren(andere, gegen, d, m, rufer.feld)


## Erdbeben (R-010): jede Struktur des Belagerungszustands verliert ein Vielfaches von 50 zwischen
## Untergrenze und Obergrenze [Daten: damage 100/200/300/400 = Obergrenze, duration 0/0/50/100 = Untergrenze;
## 30_magie §5, AoH]. Ohne Belagerung nichts. Ohne Zufallsquelle die Obergrenze.
func _erdbeben(z: Dictionary, m: int, p: int, rng: RandomNumberGenerator) -> void:
	z.erdbeben = {}
	if belagerung == null: z.grund = Rules_Magic.GRUND_NUR_BELAGERUNG; return     # K-970: zauber_beginnen lehnt vorher ab
	var oben := int(Rules_Magic.value("Earthquake", m, p))
	var unten := int(Rules_Magic.value("Earthquake", m, p, "duration"))
	for name in belagerung.tp.keys():
		if int(belagerung.tp[name]) <= 0: continue
		var stufen := int((oben - unten) / 50)
		var dmg := oben if rng == null else unten + 50 * rng.randi_range(0, maxi(0, stufen))
		var ab: int = belagerung.schaden(str(name), dmg)
		if ab > 0: z.erdbeben[str(name)] = ab
	z.getroffen = not z.erdbeben.is_empty()
	# R-735: Erschütterungen -- nach dem Mauerschaden trifft das Beben alle Kreaturen beider Seiten auf oder hinter der
	# Mauerlinie (Reihen 1..Höhe−2): trunc(5·Zauberkraft + 10) Schaden und −0,1 Zeitleiste [Exe: Konst::f_00b7ea00 nach
	# Fall 0x29, 0xb7f1ea–0xb7f335; Kampf::f_00b897d0; Daten: ShakeGround*].
	var h_e = helden.get(int(z.get("seite", 0)))
	if h_e != null and Rules_Skills.wirkt(h_e, "HERO_SKILL_SHAKE_GROUND"):
		var sd := int(float(p) * Rules_Skills.zahl("HERO_SKILL_SHAKE_GROUND", "je_zauberkraft", 5.0) + Rules_Skills.zahl("HERO_SKILL_SHAKE_GROUND", "schaden", 10.0))
		var erschuettert: Array = []
		for s in stapel.duplicate():
			if not s.lebt or s.ist_maschine or s.anzahl <= 0: continue
			if s.feld.x < Rules_Belagerung.MAUER_SPALTE or s.feld.y < 1 or s.feld.y > zeilen - 2: continue
			var tot := schaden_anwenden(s, sd)
			if s.comb != null and atb != null: atb.set_atb(s.comb, float(s.comb.atb) - Rules_Skills.zahl("HERO_SKILL_SHAKE_GROUND", "atb", 0.1))
			z.treffer.append({"stapel": s, "art": "schaden", "schaden": sd, "getoetet": tot, "grund": "Erschütterungen"})
			erschuettert.append(s)
		if not erschuettert.is_empty(): z.getroffen = true


## Feldwirkungen beim Betreten (R-010): Feuerwall schadet (Feuerschutz zählt), eine Mine zündet einmal.
## `ausspielen` ruft es nach jeder Bewegung, der Darsteller in `_move_along`. Liefert die Ereignisse.
func feld_betreten(s: Stapel) -> Array:
	var ev: Array = []
	if not s.lebt or s.ist_maschine: return ev
	for c in s.felder():
		var fw = feldwirkungen.get(c)
		if fw == null: continue
		match str(fw.art):
			"feuerwall":
				var dmg := feuermal_port(s, int(round(float(fw.schaden) * (1.0 - Rules_Magic.protection(s.faehigkeiten, "FIRE")))))   # K-884 Nr. 8
				if dmg > 0:
					var tot := schaden_anwenden(s, dmg)
					ev.append({"art": "feuerwall", "stapel": s, "schaden": dmg, "getoetet": tot})
			"mine":
				var tot2 := schaden_anwenden(s, int(fw.schaden))
				feldwirkungen.erase(c)
				ev.append({"art": "mine", "stapel": s, "schaden": int(fw.schaden), "getoetet": tot2})
		if s.anzahl <= 0 and s.lebt:
			gefallen(s)
			break
	return ev


## Zugende im Feuerwall (R-010): wer nach seiner Aktion im Feuer steht, brennt noch einmal [Kompendium].
func feld_zugende(s: Stapel, tod_buchen: bool = true) -> int:
	if not s.lebt or s.ist_maschine: return 0
	var summe := 0
	for c in s.felder():
		var fw = feldwirkungen.get(c)
		if fw != null and str(fw.art) == "feuerwall":
			var dmg := feuermal_port(s, int(round(float(fw.schaden) * (1.0 - Rules_Magic.protection(s.faehigkeiten, "FIRE")))))   # K-884 Nr. 8
			if dmg > 0:
				schaden_anwenden(s, dmg); summe += dmg
	if tod_buchen and s.anzahl <= 0 and s.lebt: gefallen(s)
	return summe


## Feuerwall legen (R-010): drei Felder (R33) brennen 3 Züge [Daten: Dauer] mit dem Schaden des Zaubers.
func feuerwall_legen(seite: int, feld: Vector2i, schaden: int) -> Array:
	var bis := (atb.time if atb != null else 0.0) + Rules_Magic.value("Firewall", 0, 0, "duration")
	var aus: Array = []
	for c in Rules_Magic.area_cells("Firewall", feld):
		if not im_feld(c): continue
		feldwirkungen[c] = {"art": "feuerwall", "schaden": schaden, "bis": bis, "seite": seite}
		aus.append(c)
	return aus


## Nach jeder Aktion eines Stapels (R-010): Feuerwall am Zugende, Raserei zählt herunter, der Puppenspieler
## endet mit dem eigenen Angriff [Daten: 30_magie §4].
func _nach_aktion(s: Stapel, tod_buchen: bool = true) -> Dictionary:
	feigheit_fluchten()                    # K-620: Feigheit aus Schlaegen ausserhalb von `nahkampf` (Husar, Rudel)
	if not s.lebt: return {}
	var vorher := s.anzahl
	var feuer := feld_zugende(s, false)
	var aus := {"feuer": feuer, "feuer_tote": vorher - maxi(s.anzahl, 0)}
	if tod_buchen and s.anzahl <= 0 and s.lebt: aus["tod"] = gefallen(s)   # K-910: die Ereignisse für die Szene
	for e in s.effekte.duplicate():
		if str(e.get("id", "")) == "Berserk":
			e["aktionen"] = int(e.get("aktionen", 1)) - 1
			if int(e.aktionen) <= 0: s.effekte.erase(e)
	# K-985: die Hypnose endet nicht mit dem eigenen Angriff, nur mit ihrer Dauer (R128) -- vorher: nach der ersten Aktion
	return aus


## Raserei (R-010): die nächste lebende Einheit -- egal welcher Seite -- wird angegriffen; Schaden +1 %·P … [Daten].
## K-984: Zielfolge nach der EXE -- ein Schütze schießt auf die nächste Einheit beider Seiten; sonst die nächste erreichbare
## Einheit im Nahkampf, dann eine erreichbare Kriegsmaschine, sonst Verteidigen [Exe: FUN_00d4c690 -> FUN_00d4d170 ->
## FUN_00d4de00/FUN_00d4d010, f_00bcf5c0; R128; unbestätigt]. Gleichstand: der erste in der Liste (das Original würfelt;
## hier fest, damit Szene und Kern dieselbe Wahl treffen, K-890).
func raserei_wahl(s: Stapel) -> Dictionary:
	if kann_schiessen(s) and not gegner_angrenzend(s):
		var ziel_s = null
		for o in stapel:
			if o == s or not o.lebt or o.anzahl <= 0 or o.ist_maschine: continue
			if ziel_s == null or abstand(s, o) < abstand(s, ziel_s): ziel_s = o
		if ziel_s != null: return {"art": "schuss", "ziel": ziel_s.id}
	var erreichbare := erreichbar(s)
	for maschinen in [false, true]:
		var bester = null
		var bestes_feld = null
		var beste_dist := 999
		for o in stapel:
			if o == s or not o.lebt or o.anzahl <= 0 or o.ist_maschine != maschinen: continue
			var f = angriffsfeld(s, o, erreichbare)
			if f == null: continue
			var dist := abstand(s, o)
			if dist < beste_dist:
				beste_dist = dist; bester = o; bestes_feld = f
		if bester != null: return {"art": "nahkampf", "ziel": bester.id, "feld": bestes_feld}
	return {"art": "verteidigen"}


## Puppenspieler (R-010): Seitenwechsel für die Dauer des Effekts; kein Rückschlag beim Übernehmen.
func _hypnose_beginn(s: Stapel, neue_seite: int) -> void:
	# K-985: je Zaubernder (Seite) nur ein hypnotisierter Stapel -- die neue Hypnose löst die alte [Exe: Konst::f_00d5fc90; R128]
	for o in stapel:
		if o != s and o.hypnose_seite >= 0 and o.seite == neue_seite: _hypnose_ende(o)
	if s.hypnose_seite < 0: s.hypnose_seite = s.seite
	s.seite = neue_seite
	if s.comb != null: s.comb.side = neue_seite


func _hypnose_ende(s: Stapel) -> void:
	if s.hypnose_seite < 0: return
	s.seite = s.hypnose_seite
	s.hypnose_seite = -1
	if s.comb != null: s.comb.side = s.seite
	for e in s.effekte.duplicate():
		if str(e.get("id", "")) in ["Hypnotize", VERFUEHRT]:
			if str(e.get("id", "")) == VERFUEHRT:           # K-976: die Verführerin kommt wieder in Gang
				var v = nach_id.get(str(e.get("verfuehrer", "")))
				if v != null:
					for ev in v.effekte.duplicate():
						if str(ev.get("id", "")) == VERFUEHRERIN: v.effekte.erase(ev)
			s.effekte.erase(e)


## K-976: Verführung (Sukkubus-Verführerin) [Exe: Regeln::Kampf_Aktionen Fall 0x148, Dauer Kampf::f_00b80600, Prüfung
## Kampf::f_00b817f0, Seite Kampf::f_00b67730, Stillstand FUN_00c79b30; R136; Dauer und Seite bestätigt: Emulation (r136_verfuehrung, 42 649 Dauerfälle, R-993; Port in double, Original float32 zur Null: Port in ~0,01 % der ungeklemmten Fälle 1 Tausendstel höher), Prüfung unbestätigt]: Macht = max(1, Power) · Zahl;
## Dauer = clamp(log2(Macht_eigen / Macht_Ziel) + 1,5; 0; 4) Züge (auf Tausendstel abgeschnitten). Das Ziel kämpft so lange für
## die Verführerin, sie selbst steht still; ihr Tod beendet es. Nicht gegen Maschinen, Gedankenkontrollimmune, Sukkuben
## und Hypnotisierte; Dauer 0 = nicht möglich.
const VERFUEHRT := "Seduce"
const VERFUEHRERIN := "SeduceCasted"
func verfuehrung_dauer(s: Stapel, ziel: Stapel) -> float:
	var p_s := float(maxi(1, int(s.daten.get("Power", 1))) * s.anzahl)
	var p_z := float(maxi(1, int(ziel.daten.get("Power", 1))) * ziel.anzahl)
	var d := clampf(log(p_s / p_z) / log(2.0) + 1.5, 0.0, 4.0)
	return float(int(d * 1000.0)) / 1000.0


func _verfuehrung(s: Stapel, ziel: Stapel, ab: String) -> Array:
	if ziel == null or not ziel.lebt or ziel.seite == s.seite or ziel.ist_maschine: return []
	# Gedankenkontrollimmune -- auch Untote, Maschinen, Elementare (wie beim Puppenspieler, Rules_Magic.immunity_reason)
	if Rules_Magic.immunity_reason("Hypnotize", ziel.faehigkeiten) != "" or ziel.hypnose_seite >= 0: return []
	if _ist_kreatur(ziel, "SUCCUBUS"): return []
	var d := verfuehrung_dauer(s, ziel)
	if d <= 0.0: return []
	var e := Rules_Effects.make(VERFUEHRT, "Verführt", d, false, {})
	e["verfuehrer"] = s.id
	Rules_Effects.add(ziel.effekte, e)
	Rules_Effects.add(s.effekte, Rules_Effects.make(VERFUEHRERIN, "Verführt gerade", d, true, {"blind": true}))
	ziel.hypnose_seite = ziel.seite
	ziel.seite = s.seite
	if ziel.comb != null: ziel.comb.side = s.seite
	return [{"art": "effekt", "stapel": ziel, "effekt": e, "ergebnis": "added", "name": ab, "dauer": d}]


## K-976: hält die Verführung noch? -- Effekt da und die Verführerin lebt.
func _verfuehrung_haelt(s: Stapel) -> bool:
	for e in s.effekte:
		if str(e.get("id", "")) != VERFUEHRT: continue
		var v = nach_id.get(str(e.get("verfuehrer", "")))
		return v != null and v.lebt and v.anzahl > 0
	return false


## Zug des Insektenstocks (R-010): Meister-Wespenschwarm auf den nächsten Feind mit der Zauberkraft des
## Beschwörers und dem Mana seines Helden zum vollen Preis [Daten: 30_magie §5]; ohne Mana verteidigt er.
## K-890: auch in der Szene (bisher zog der Stock dort wie ein Stapel); der Schritt steht in `ablauf`.
func stock_zug(s: Stapel, rng: RandomNumberGenerator) -> String:
	var h = held_von(s)
	var kosten := Rules_Magic.mana_cost("Wasp_Swarm")
	if h == null or Rules_Held.von(h).mana < kosten: return "defend"
	var ziel = null
	var beste := 999
	for o in stapel:
		if not o.lebt or o.anzahl <= 0 or o.seite == s.seite or o.ist_maschine: continue
		if Rules_Magic.immunity_reason("Wasp_Swarm", o.faehigkeiten) != "": continue
		var d := abstand(s, o)
		if d < beste: beste = d; ziel = o
	if ziel == null: return "defend"
	Rules_Held.von(h).mana = Rules_Held.von(h).mana - kosten
	var dmg := Rules_Magic.reduce_damage("Wasp_Swarm", Rules_Magic.damage("Wasp_Swarm", 3, s.stock_p), Rules_Magic.protection(ziel.faehigkeiten, "NONE"))
	tote_buchen(ziel, schaden_anwenden(ziel, dmg), s.seite)           # T-960
	var drop := Rules_Magic.value("Wasp_Swarm", 3, s.stock_p, "duration")
	if drop > 0.0 and atb != null and ziel.comb != null: atb.shift_atb(ziel.comb, -drop)
	letzte_ereignisse = [{"art": "stock", "stapel": ziel, "schaden": dmg}]
	var tod := {}
	if ziel.anzahl <= 0 and ziel.lebt: tod[ziel] = gefallen(ziel)
	_schritt({"art": "stock", "stapel": s, "ziel": ziel, "schaden": dmg, "tod": tod, "nachher": _stand_von([ziel])})   # K-890
	return "normal"


## Auren auf Angriff und Verteidigung: Schwächungsaura eines Nachbarn (beide Seiten) −2, Untote immun.
func _aura_angriff_verteidigung(s: Stapel) -> float:
	if not Rules_Faehigkeiten.AKTIV or s.hat("ABILITY_UNDEAD"): return 0.0
	return -float(Rules_Faehigkeiten.SCHWAECHUNGSAURA) if _nachbar_mit(s, "ABILITY_WEAKENING_AURA", false) else 0.0


## Moralzuschlag aus Auren (§4): Tapferkeitsaura (+1, mindestens +1), Schreckensaura angrenzender
## Feinde (−3), Grauen des Todes (alle Feinde −1), Schwächungsaura (−1). Immune bleiben bei 0.
func aura_moral(s: Stapel) -> int:
	if not Rules_Faehigkeiten.AKTIV or s.ist_maschine: return 0
	if s.comb != null and s.comb.morale_immune: return 0
	var m := 0
	if _nachbar_mit(s, "ABILITY_AURA_OF_BRAVERY", true): m += Rules_Faehigkeiten.TAPFERKEITSAURA_MORAL
	if _nachbar_mit(s, "ABILITY_FRIGHT_AURA", false) and _nachbar_feind_mit(s, "ABILITY_FRIGHT_AURA"): m += Rules_Faehigkeiten.SCHRECKENSAURA_MORAL
	for o in stapel:
		if o.lebt and o.seite != s.seite and o.hat("ABILITY_HORROR_OF_THE_DEATH"):
			m += Rules_Faehigkeiten.GRAUEN_MORAL; break
	if not s.hat("ABILITY_UNDEAD") and _nachbar_mit(s, "ABILITY_WEAKENING_AURA", false): m -= 1
	return m


func _nachbar_feind_mit(s: Stapel, ab: String) -> bool:
	for o in stapel:
		if o != s and o.lebt and o.seite != s.seite and o.hat(ab) and angrenzend(s, o): return true
	return false


## Moral eines Stapels für die Leiste: Grundmoral, Zaubereffekte, Auren; Woche der Waage 0.
## K-690: Lage der Zauberwirkungen eines Stapels für die Zahlentafel: "keine", "positiv", "negativ" oder "gemischt".
## Das Original führt dafür vier Tafeltexturen (Normal, Positive, Negative, Mixed) [Daten: data.pak
## Textures/Interface/CombatArena/StackInfo]; die Seite des Stapels spielt keine Rolle. Statisch, damit Darsteller und
## Regeltests ohne Kampf auskommen; gezählt wird nur `positive` der Wirkungen (Rules_Effects).
static func tafel_lage(effekte: Array) -> String:
	var pos := false
	var neg := false
	for e in effekte:
		if bool(e.get("positive", false)): pos = true
		else: neg = true
	if pos and neg: return "gemischt"
	if pos: return "positiv"
	if neg: return "negativ"
	return "keine"


func moral_von(s: Stapel) -> int:
	if woche != "" and Rules_Weeks.moral_aus(woche): return 0
	var m := s.basis_moral + int(Rules_Effects.mod(s.effekte, "morale")) + int(s.mini_bonus.get("moral", 0))   # Tapferkeit (K-240)
	var aura := aura_moral(s)
	m += aura
	if Rules_Faehigkeiten.AKTIV and (s.comb == null or not s.comb.morale_immune) and _nachbar_mit(s, "ABILITY_AURA_OF_BRAVERY", true): m = maxi(m, 1)
	# Künstlicher Ruhm (R-100): Maschinen und Golems haben Moral, aber nie negative [Daten-Text];
	# Grundlage ist die Moral des Helden [Annahme].
	if (s.ist_maschine or s.hat("ABILITY_MECHANICAL")) and held_von(s) != null and bool(eff_von(s).get("machine_morale", false)):
		return maxi(0, int(eff_von(s).get("morale", 0)) + aura)
	return m


## Initiative eines Stapels für die Leiste: Effekte, Gegenwart des Kommandanten (+1, angrenzend,
## eigene), der eigene Held (Ring der Eile u. ä., R-110: `initiative_pct` -- vorher in
## hero_effective() vorhanden, aber nirgends verrechnet) und der gegnerische Held (Stab der
## Quälereien u. ä.: `enemy_initiative_pct` des GEGNERS wirkt auf diesen Stapel, nicht sein eigener).
func initiative_von(s: Stapel) -> float:
	var ini := s.eff_initiative() + float(s.rage_bonus.get("initiative", 0))    # Blutrage (K-060)
	# K-920: Wochen des Müßiggangs/der Gelassenheit −20 % Initiative nach der Fraktion. Die Szene rechnete sie nur beim
	# Anlegen ein; `werte_auffrischen` (K-880) überschrieb sie vor der ersten Zugwahl, der Kern kannte sie nicht.
	if woche != "" and not s.ist_maschine:
		var w_ini := Rules_Weeks.initiative_mult(woche, s.fraktion)
		if w_ini != 1.0: ini = Rules_Effects.initiative(s.effekte, float(s.daten.get("Initiative", 10)) * w_ini) \
			+ float(s.rage_bonus.get("initiative", 0))
	# A-720: ganze Initiativpunkte des Helden (Schrein aller Götter) vor den Prozentfaktoren, auch für Kriegsmaschinen --
	# max(1, Grund + Bonus) × (100 + %)/100 [Exe: Konst::f_00ab9f10 0x00aba03e, Maschinen f_00abbe50/f_00abc1f0; unbestätigt]
	var eigen_plus := float(Dictionary(held_eff.get(s.seite, {})).get("initiative_plus", 0))
	if eigen_plus != 0.0: ini = maxf(1.0, ini + eigen_plus)
	if Rules_Faehigkeiten.AKTIV and (_nachbar_mit(s, "ABILITY_PRESENCE_OF_COMMANDER", true) or _kommandant_im_heer(s)):
		ini += Rules_Faehigkeiten.KOMMANDANT_INITIATIVE
	# K-240: Blitz gibt Initiative + min(Wissen, 50) Prozent -- ein Faktor wie die
	# Heldenzuschlaege darunter.
	var mini_pct := float(s.mini_bonus.get("initiative_pct", 0))
	if mini_pct != 0.0: ini *= 1.0 + mini_pct / 100.0
	var eigen_pct := float(Dictionary(held_eff.get(s.seite, {})).get("initiative_pct", 0))
	if eigen_pct != 0.0: ini *= 1.0 + eigen_pct / 100.0
	var gegner_eff: Dictionary = held_eff.get(1 - s.seite, {})
	var gegner_pct := float(gegner_eff.get("enemy_initiative_pct", 0))
	if gegner_pct != 0.0: ini *= 1.0 + gegner_pct / 100.0
	# R-100: Marsch der Golems (+2 additiv, Kreaturenbonus), Nebelschleier und Sturmwind des Gegners
	# (Schützen −10 %, Flieger −20 %) [Daten: FogVeil_InitiativePenalty 0,1; a2p1 StormWind_InitiativePenalty 0,2].
	if held_von(s) != null and not s.ist_maschine:
		ini += float(Dictionary(eff_von(s).get("creature_bonus", {})).get(s.key, {}).get("initiative", 0))
	if s.ist_schuetze():
		var nv := float(gegner_eff.get("enemy_shooter_initiative_pct", 0))
		if nv != 0.0: ini *= 1.0 + nv / 100.0
	if s.fliegt(false):
		var sw := float(gegner_eff.get("enemy_flyer_initiative_pct", 0))
		if sw != 0.0: ini *= 1.0 + sw / 100.0
	return ini


# ============================================================ Rassenfertigkeiten (K-060)
## Blutrage: Punkte gutschreiben und die Stufen der eigenen Stapel nachziehen.
## `art` ist ein Schlüssel aus `Rules_Rassen.RAGE_EREIGNIS`; `berserk` verdoppelt.
func rage_zufuehren(seite: int, art: String, berserk := false) -> float:
	if Rules_Rassen.fertigkeit(helden[seite]) != "HERO_SKILL_DEMONIC_RAGE": return 0.0
	var rp := rage_gewinn(seite, art, berserk)
	if rp == 0.0: return float(rage[seite])
	var vorher_rage := float(rage[seite])
	rage[seite] = maxf(0.0, float(rage[seite]) + rp)
	rage_letzter_gewinn = float(rage[seite]) - vorher_rage     # K-913: die Szene zeigt „+N“ am verdienenden Stapel
	rage_pruefen(seite)
	return float(rage[seite])


## Die Punkte, die ein Ereignis dieser Seite bringt, ohne sie zu buchen (K-898: auch für die Zugvorschau).
func rage_gewinn(seite: int, art: String, berserk := false) -> float:
	if Rules_Rassen.fertigkeit(helden[seite]) != "HERO_SKILL_DEMONIC_RAGE": return 0.0
	var rp: float = Rules_Rassen.rage_punkte(art, berserk)
	# Dämonenjäger (Kujin, R-130): +10+2·L je Wutgewinn, solange Dämonen beim Gegner stehen
	# [Fan-Messung; Annahme: je Gewinn, nicht einmalig].
	if rp > 0.0 and Rules_Held.von(helden[seite]).specialization == "DemonHunter" and _daemonen_im_kampf(1 - seite):
		var dj = Rules_Modifiers.SPEZ_FAN.DemonHunter
		rp += float(dj.wut_basis) + float(dj.wut_je_stufe) * float(maxi(1, Rules_Held.von(helden[seite]).level))
	# Blutfeuer (R-100): Gewinn und Verlust ×1,5 [Daten-Text].
	if Rules_Skills.wirkt(helden[seite], "HERO_SKILL_POWER_OF_BLOOD"): rp *= Rules_Skills.zahl("HERO_SKILL_POWER_OF_BLOOD", "faktor", 1.0)
	return rp


## K-913: Wutpunkte, die der letzte `rage_zufuehren`-Aufruf wirklich gebucht hat (0 ohne Blutrage-Fertigkeit).
var rage_letzter_gewinn := 0.0


## Stehen lebende Dämonen (Fraktion Inferno [Daten: _faction]) auf dieser Seite?
func _daemonen_im_kampf(seite: int) -> bool:
	for o in stapel:
		if o.lebt and o.seite == seite and o.fraktion == "Inferno": return true
	return false


## Stufeneffekte einer Seite an den Punktestand angleichen -- ereignisgebunden (K-350, R51): nur
## wenn der Punktestand eine Schwelle über- oder unterschreitet, kommen die Effekte der
## überschrittenen Stufen an jeden Stapel mit Blutrage bzw. gehen wieder. Liefert die Stapel,
## deren Stufe sich geändert hat (der Darsteller meldet sie).
##
## **[Annahme]** Wer die Effekte im Original setzt und löscht, steht in R51 nicht; belegt ist nur
## das Lesen (die höchste anliegende Stufe gewinnt). Setzen beim Überschreiten der Schwellen
## `RPForLevel1..3` [Daten] und Löschen beim Unterschreiten behält das Verhalten von K-060 für den
## Punktestand. Neu ist, dass ein einzeln entfernter Effekt (`rage_effekt_entfernen`) die Stufe
## senkt, obwohl die Punkte reichen würden -- genau der Unterschied, den R51 benennt. Ein Stapel,
## der erst nach dem Überschreiten dazukommt, bekommt den Effekt erst beim nächsten **[Annahme]**.
func rage_pruefen(seite: int) -> Array:
	var h = helden[seite]
	if Rules_Rassen.fertigkeit(h) != "HERO_SKILL_DEMONIC_RAGE": return []
	var neu: int = Rules_Rassen.rage_stufe(h, float(rage[seite]))
	var alt: int = int(rage_schwelle.get(seite, 0))
	if neu == alt: return []
	rage_schwelle[seite] = neu
	var geaendert: Array = []
	for s in stapel:
		if s.seite != seite or not s.lebt or s.ist_maschine: continue
		if not Rules_Rassen.hat_rage(s.faehigkeiten, s.key): continue
		for st in range(mini(alt, neu) + 1, maxi(alt, neu) + 1):
			if neu > alt:
				if not s.rage_effekte.has(st): s.rage_effekte.append(st)
			else:
				s.rage_effekte.erase(st)
		if _rage_angleichen(s): geaendert.append(s)
	return geaendert


## Einen Stufeneffekt von einem Stapel nehmen (K-350) -- für alles, was Effekte entfernt. Die
## Stufe fällt auf den höchsten verbleibenden Effekt, nicht auf die Punkte zurück (R51).
## Liefert true, wenn sich die Stufe geändert hat.
func rage_effekt_entfernen(s: Stapel, stufe_effekt: int) -> bool:
	if not s.rage_effekte.has(stufe_effekt): return false
	s.rage_effekte.erase(stufe_effekt)
	return _rage_angleichen(s)


## `rage_stufe` und die Zuschläge eines Stapels aus seinen Stufeneffekten nachziehen: es gilt der
## höchste anliegende Effekt [Exe: FUN_00d5a280 0x00d5a280; unbestätigt, Befund R51].
func _rage_angleichen(s: Stapel) -> bool:
	var neu := 0
	for st in s.rage_effekte: neu = maxi(neu, int(st))
	if s.rage_stufe == neu: return false
	var vorher: int = s.rage_stufe
	s.rage_stufe = neu
	s.rage_bonus = Rules_Rassen.rage_boni(s.key, neu)
	# Die Fähigkeiten der Rage sind eine eigene Schicht: erst die der alten Stufe zurücknehmen,
	# dann die der neuen anlegen. So kehrt beim Absinken zurück, was eine höhere Stufe
	# abgeschaltet hatte (K-060 zog die Fähigkeiten nur beim Aufsteigen nach).
	for ab in s.rage_hinzu: s.faehigkeiten.erase(ab)
	for ab in s.rage_weg:
		if not s.faehigkeiten.has(ab): s.faehigkeiten.append(ab)
	s.rage_hinzu = []
	s.rage_weg = []
	for ab in (s.rage_bonus.get("faehigkeit", []) as Array):
		if not s.faehigkeiten.has(ab):
			s.faehigkeiten.append(ab)
			s.rage_hinzu.append(ab)
	for ab in (s.rage_bonus.get("aus", []) as Array):
		if s.faehigkeiten.has(ab):
			s.faehigkeiten.erase(ab)
			s.rage_weg.append(ab)
	# Trefferpunkte je Kreatur folgen der Stufe (die volle Kreatur wird nicht geheilt).
	var tp_plus: int = int(s.rage_bonus.get("tp", 0))
	s.tp_je = maxi(1, s.wert("Health") + tp_plus + s.spez_tp)   # R-130: Spezialisierungs-TP bleiben
	s.tp_spitze = mini(s.tp_spitze + maxi(0, tp_plus - int(Rules_Rassen.rage_boni(s.key, vorher).get("tp", 0))), s.tp_je)
	return true

## Schaden, den die Blutrage von einem Stapel fernhält, und die Punkte, die das kostet.
## Liefert {schaden, absorbiert, rp} -- der Aufrufer wendet nur `schaden` an.
func rage_absorbieren(def: Stapel, dmg: int) -> Dictionary:
	if def.rage_stufe <= 0 or dmg <= 0: return {"schaden": dmg, "absorbiert": 0, "rp": 0.0}
	# K-370: der Anteil haengt an der **Meisterschaft** des Helden, nicht an der Ragestufe des
	# Stapels (Beleg in `Rules_Rassen`). Die Stufe des Stapels bleibt die **Bedingung**:
	# ohne anliegende Rage absorbiert nichts `[Annahme]` -- der Code prueft dort ein
	# Kennzeichen, dessen Bedeutung nicht gelesen ist.
	var anteil: float = Rules_Rassen.rage_absorption_stufe(Rules_Rassen.stufe(held_von(def)))
	if anteil <= 0.0: return {"schaden": dmg, "absorbiert": 0, "rp": 0.0}
	var weg := int(round(float(dmg) * anteil))
	var kosten: float = Rules_Rassen.rage_verlust(float(weg), float(def.tp_je * maxi(def.anzahl, 1)))
	rage[def.seite] = maxf(0.0, float(rage[def.seite]) - kosten)
	rage_pruefen(def.seite)
	return {"schaden": dmg - weg, "absorbiert": weg, "rp": kosten}


## Herbeirufung (Inferno, K-060, K-560): Verstärkung für `s`.
##
## Wie im Original [Aufnahme hand_hotseat_erbschaft_20260921_153716, kampf_003.jsonl]: Der Spieler wählt das
## Portalfeld frei auf dem ganzen Schlachtfeld, auch direkt neben Gegnern. Ohne Feld (KI, Wiederholung alter
## Protokolle) wählt `gating_feld_ki`. Der gerufene Stapel steht danach **noch nicht** im Feld: Er wartet hinter dem
## Portal (`portale`), hat aber schon seinen eigenen Platz in der Zugleiste, mit GatedStartATB 0 ganz hinten [Daten].
## Erst mit seinem ersten Zug tritt er heraus (`portal_oeffnen`). Der Rufer behält CallerStartATB 0,5 [Daten].
## Liefert {} oder {stapel, anzahl, kritisch, anteil, feld}.
func gating(s: Stapel, rng: RandomNumberGenerator = null, feld := Vector2i(-1, -1)) -> Dictionary:
	if not gating_moeglich(s): return {}
	var h = helden[s.seite]
	if feld.x < 0:
		var vorschlag = gating_feld_ki(s)
		if vorschlag == null: return {}
		feld = vorschlag
	elif not gating_feld_frei(s, feld):
		return {}
	var glueck: int = held_glueck(s.seite)
	# R85 (R-993): Portalschwemme über FaehigkeitWurf -- Chance in ganzen Prozent (Rules_Rassen.gating_kritisch_chance),
	# ab 100 immer (vor der Sperre), sonst Rand(0,100) < Chance; ohne rng (Schalter != 0) nur ab 100. Gewürfelt wird nur,
	# wenn der Wurf etwas entscheidet. Der Wurfmodus des Kampfes (Slot 0x158) ist hier nicht gebaut.
	# [Exe: Konst::f_00d5d1c0 0x00d5d1c0 -> Regeln::FaehigkeitWurf 0x00bb9ed0; bestätigt: Emulation (r85_chaosportale, R-993)]
	var chance_krit: int = Rules_Rassen.gating_kritisch_chance(h, glueck)
	var wurf_krit := rng.randi_range(0, 100) if rng != null and chance_krit > 0 and chance_krit < 100 else 100
	var kritisch := gating_kritisch_wurf(chance_krit, rng == null, wurf_krit)
	var anteil: float = Rules_Rassen.gating_anteil(h, glueck, webstuehle_der_seite(s.seite), kritisch)
	if anteil <= 0.0: return {}
	var anzahl := gating_anzahl(s, anteil, rng)
	if anzahl <= 0: return {}
	var neu := Stapel.new()
	neu.id = s.id + "_portal"
	neu.key = s.key
	neu.seite = s.seite
	neu.daten = s.daten
	neu.name_de = s.name_de
	neu.fraktion = s.fraktion
	neu.anzahl = anzahl
	neu.start_anzahl = anzahl
	neu.tp_je = s.tp_je
	neu.tp_spitze = s.tp_je
	neu.groesse = s.groesse
	neu.feld = feld
	neu.start_feld = feld
	neu.schuss = s.schuss
	neu.faehigkeiten = s.faehigkeiten.duplicate()
	neu.gerufen = true
	neu.gating_benutzt = true
	neu.im_portal = true
	neu.herkunft = s.herkunft
	neu.anfuehrer = s.anfuehrer
	neu.anfuehrer_eff = s.anfuehrer_eff
	neu.basis_moral = s.basis_moral
	if atb != null:
		var ini := float(neu.daten.get("Initiative", 10))
		if woche != "": ini *= Rules_Weeks.initiative_mult(woche, neu.fraktion)
		neu.comb = atb.add_combatant(neu.id, ini, neu.seite, neu.basis_moral, false,
			s.comb != null and s.comb.morale_immune)
		atb.set_atb(neu.comb, Rules_Rassen.gating_gerufen_atb(h))
	# Hinter dem Portal: bekannt unter seiner Kennung (die Zugschleife findet ihn), aber nicht in `stapel` und nicht in
	# `besetzt` -- kein Ziel, kein Nachbar, keine Flächenwirkung, bis er heraustritt. Sein Feld hält `versperrt` frei.
	nach_id[neu.id] = neu
	portale.append(neu)
	s.gating_benutzt = true
	if s.comb != null and atb != null: atb.set_atb(s.comb, Rules_Rassen.gating_rufer_atb(h))
	return {"stapel": neu, "anzahl": anzahl, "kritisch": kritisch, "anteil": anteil, "feld": feld}


## Darf `s` jetzt rufen? Einmal je Kampf, nicht aus einer Maschine und nicht als Gerufener; Stufe und Teufel nach der
## Meisterschaft des Helden (Rules_Rassen.gating_erlaubt).
func gating_moeglich(s: Stapel) -> bool:
	if s == null or s.gating_benutzt or not s.lebt or s.ist_maschine or s.gerufen or s.im_portal: return false
	var h = helden[s.seite]
	var ist_teufel := str(s.daten.get("_id", "")).to_lower().contains("devil")
	return Rules_Rassen.gating_erlaubt(h, int(s.wert("CreatureTier")), ist_teufel) \
		and Rules_Rassen.gating_anteil(h, held_glueck(s.seite), webstuehle_der_seite(s.seite), false) > 0.0


## K-650: die Chaosportale des Spielers dieser Seite (0 ohne Angabe).
func webstuehle_der_seite(seite: int) -> int:
	if seite < 0 or seite >= webstuehle.size(): return 0
	return int(webstuehle[seite])


## Taugt `feld` als Portal? Frei auf dem ganzen Schlachtfeld -- auch neben Gegnern [Aufnahme kampf_003.jsonl: das Portal
## der Dämonen stand bei 7,4 vor den Gargoyles]. Kein Feld eines Stapels, eines Hindernisses, eines anderen Portals.
func gating_feld_frei(s: Stapel, feld: Vector2i) -> bool:
	return s != null and im_feld(feld) and not versperrt(feld, s.groesse, null)


## Wie viele kommen? `start_anzahl × Anteil` in float32 zur Null, abgerundet; mit Zufall kommt einer mehr, wenn der
## Bruchteil über RandFloat(0, 1) liegt (gezogen wird nur mit rng, im Original nur bei Schalter EDX = 0). Ohne Zufall
## die untere Zahl (0,35 · 20 = 6,9999… → 6, nicht 7). [Exe: Konst::f_00d5d1c0 0x00d5d1c0; bestätigt: Emulation
## (r85_chaosportale, 15251 Fälle, R-993)] -- passt zur Ankündigung „Ruft 11 - 12 Kreaturen“ bei 36 Quälgeistern und
## 31 % (11,16) [Aufnahme kampf_003.jsonl].
func gating_anzahl(s: Stapel, anteil: float, rng: RandomNumberGenerator = null) -> int:
	return gating_anzahl_wurf(s.start_anzahl, anteil, rng.randf() if rng != null else -1.0)


## Reine Form von `gating_anzahl` mit vorgegebenem RandFloat `wurf` in [0, 1] (< 0 = ohne Zufall, untere Zahl).
## [Exe: Konst::f_00d5d1c0 0x00d5d1c0; bestätigt: Emulation (r85_chaosportale, R-993)]
static func gating_anzahl_wurf(start_anzahl: int, anteil: float, wurf: float = -1.0) -> int:
	var x := F.mul(F.r(float(start_anzahl)), anteil)
	var n := int(floor(x))
	if wurf >= 0.0 and F.sub(x, float(n)) > F.naechst(wurf): n += 1
	return n


## Löst die Portalschwemme aus? FaehigkeitWurf mit Sperre: Chance >= 100 immer (auch gesperrt), <= 0 nie, gesperrt
## (Schalter != 0: Vorschau, ohne Zufall) nie, sonst `wurf` aus Rand(0,100) < Chance. Wurfmodus nicht gebaut.
## [Exe: Regeln::FaehigkeitWurf 0x00bb9ed0; bestätigt: Emulation (r85_chaosportale, R-993)]
static func gating_kritisch_wurf(chance: int, gesperrt: bool, wurf: int) -> bool:
	if chance >= 100: return true
	if chance <= 0 or gesperrt: return false
	return wurf < chance


## Die Vorschau „Ruft x - y Kreaturen“: [untere, obere] Zahl ([] wenn `s` nicht rufen kann). Die Vorschau ruft wie das
## Original ohne Zufall (Schalter != 0): die Portalschwemme zählt nur, wenn ihre Chance 100 erreicht (Glück ab 19), dann
## mit verdoppeltem Grundanteil; die untere Zahl in float32 zur Null, die obere eins mehr bei Bruchteil > 0.
## [Exe: Konst::f_00d5d1c0 0x00d5d1c0 -> Regeln::FaehigkeitWurf 0x00bb9ed0; bestätigt: Emulation (r85_chaosportale,
## R-993); die obere Zahl der Anzeige ist unbestätigt]
func gating_spanne(s: Stapel) -> Array:
	if not gating_moeglich(s): return []
	var h = helden[s.seite]
	var glueck: int = held_glueck(s.seite)
	var krit := gating_kritisch_wurf(Rules_Rassen.gating_kritisch_chance(h, glueck), true, 100)
	var anteil: float = Rules_Rassen.gating_anteil(h, glueck, webstuehle_der_seite(s.seite), krit)
	# Obere Zahl der Vorschau: immer untere + 1 -- Kampf::f_00bd3950 Fall 0x9f schreibt gating_max = gating_min + 1 ohne
	# Bedingung (dasselbe Muster bei shoots_min/shoots_max) [Exe: Kampf::f_00bd3950 0x00bd3950; aus dem Dekompilat gelesen,
	# unbestaetigt am Original (K-906); vorher +1 nur bei Bruchteil > 0 (R-993 A3)].
	var unten: int = gating_anzahl_wurf(s.start_anzahl, anteil)
	return [unten, unten + 1]


## Portalfeld der KI [Annahme]: ein freies Feld neben dem nächsten Gegner, das dem Rufer am nächsten liegt -- der
## Gerufene soll zuschlagen können, sobald er heraustritt. Gibt es keins, das erste freie Feld im Umkreis 3 des Rufers
## (die Regel bis K-560). null, wenn nirgends Platz ist.
func gating_feld_ki(s: Stapel):
	var feinde: Array = gegner(s)
	feinde.sort_custom(func(a, b): return abstand(s, a) < abstand(s, b))
	for g in feinde:
		var bestes = null
		var best_d := 1 << 30
		for c in g.felder():
			for n in _ring_um(c):
				if not gating_feld_frei(s, n): continue
				var d := abstand_felder(s.feld, n)
				if d < best_d: best_d = d; bestes = n
		if bestes != null: return bestes
	return _freier_platz_um(s.feld, s.groesse)


## Ein gerufener Stapel tritt aus seinem Portal (K-560) -- zu Beginn seines ersten Zuges. Steht wider Erwarten etwas
## auf dem Portalfeld, nimmt er das nächste freie daneben [Annahme]. Liefert {} (kein Portal) oder {art, stapel, feld}.
func portal_oeffnen(s: Stapel) -> Dictionary:
	if s == null or not s.im_portal: return {}
	portale.erase(s)
	s.im_portal = false
	var ziel = s.feld
	if versperrt(ziel, s.groesse, s): ziel = _freier_platz_um(s.feld, s.groesse)
	if ziel == null: ziel = _freier_platz_um(s.feld, s.groesse, maxi(spalten, zeilen))
	if ziel == null:
		s.lebt = false                     # kein Platz auf dem ganzen Feld: das Portal schließt sich leer
		if s.comb != null: s.comb.alive = false
		return {"art": "portal_leer", "stapel": s, "feld": s.feld}
	s.feld = ziel
	s.start_feld = ziel
	aufnehmen(s)
	return {"art": "portal", "stapel": s, "feld": ziel}


## Das Portal auf `c`, falls dort ein Gerufener wartet (K-560), sonst null.
func portal_auf(c: Vector2i):
	for p in portale:
		if (p.felder() as Array).has(c): return p
	return null


## U-934: Ist die Rune `rune_id` für den Stapel frei (freigeschaltet, noch nicht verbraucht)? Die Prüfung von
## `rune_wirken`, ohne zu wirken.
func rune_frei(s: Stapel, rune_id: String) -> bool:
	var h = helden.get(s.seite)
	if not s.lebt or not Rules_Rassen.runen(h).has(rune_id): return false
	var grenze: int = 2 if Rules_Rassen.rune_zweiter_einsatz_faktor(h) > 0.0 else 1
	return s.runen_benutzt.count(rune_id) < grenze


## U-934, U-917: Kann der Stapel jetzt irgendeine Rune wirken (`rune_einsetzen` fände eine, frei und bezahlbar)? Seit U-917
## nicht mehr für den Knopf der Spezialfähigkeit, sondern für die Frage, ob die Runenleiste etwas anzubieten hat.
func rune_moeglich(s: Stapel) -> bool:
	for rid in Rules_Rassen.runen(helden.get(s.seite)):
		if rune_frei(s, str(rid)) and rune_bezahlbar(s, str(rid)) and not rune_gesperrt(s, str(rid)): return true
	return false


## K-912: Geht die Rune gerade nicht, obwohl der Vorrat reicht? Das Original zeigt es als „Nicht möglich“ [Messung am Original
## 27.10.2026, Svea, Runenmagier der Festung, Runenkunde Meisterlich, alle zehn Runen]: (1) **eine Rune je Zug und Stapel** -- nach
## dem Wirken einer Rune standen im selben Zug alle zehn Knöpfe auf „Nicht möglich“ (mindestens 20 s lang unverändert, ein Klick
## darauf wirkte nichts und kostete nichts), im nächsten Zug des Stapels waren sie wieder da; (2) **Berserkerwut und Auferstehung
## verlangen eine gefallene Kreatur des Stapels** (unversehrt: „Nicht möglich“, nach Verlusten „Normal“; der Text der Berserkerwut
## nennt es); (3) **der Donnerschlag nicht, solange der vorige noch auf der Einheit liegt** (er bleibt, bis er betäubt hat);
## (4) **der Exorzismus nur mit einem negativen Zauber auf der Einheit** (in neun Zügen auf vier Stapeln ohne Fluch „Nicht möglich“, am
## verfluchten Wüterich — Schaden 2–3 mit rot gefärbtem Höchstwert — „Normal“, nach dem Einsatz wieder alles grau) [Messung am Original
## 27.10.2026 23:42–23:46, vier Todesritter als Gegner, Aufzeichnung k912_nacht_20261027/steam/ex*]. Weitere Voraussetzungen sind
## nicht gemessen [Annahme: keine].
func rune_gesperrt(s: Stapel, rune_id: String) -> bool:
	if s.rune_im_zug: return true
	if (rune_id == "RUNE_BERSERKER" or rune_id == "RUNE_RESURRECTION") and s.anzahl >= s.start_anzahl: return true
	if rune_id == "RUNE_EXORCISM" and Rules_Effects.dispel(s.effekte.duplicate(), "negative").is_empty(): return true
	if rune_id == "RUNE_THUNDERCLAP" and s.donnerschlag: return true      # liegt noch auf der Einheit, bis sie betäubt hat
	return false


## U-917: Die Rohstoffe, die der nächste Einsatz der Rune `rune_id` durch diesen Stapel kostet. Der erste kostet die
## Grundkosten (`Rules_Rassen.rune_kosten`: Perfekt erlässt Holz und Erz), der zweite mit der Großen Rune das Dreifache
## (`Rules_Rassen.RUNE_ZWEITER_EINSATZ_KOSTEN`); Lodernder Amboss: Runen der Verteidiger kosten nichts [Exe: Konst::f_00c63b70;
## R129, S-670]. Bis U-917 buchte auch der zweite Einsatz nur die Grundkosten.
func rune_einsatz_kosten(s: Stapel, rune_id: String) -> Dictionary:
	if bool(Dictionary(seiten_bonus.get(s.seite, {})).get("runen_frei", false)): return {}
	var kosten: Dictionary = Rules_Rassen.rune_kosten(helden.get(s.seite), rune_id)
	if s.runen_benutzt.count(rune_id) > 0:
		for res in kosten: kosten[res] = int(kosten[res]) * Rules_Rassen.RUNE_ZWEITER_EINSATZ_KOSTEN
	return kosten


## U-917: Reicht der Vorrat der Seite für den nächsten Einsatz der Rune? Ohne Vorrat (`runen_vorrat`, kein Eintrag) immer.
func rune_bezahlbar(s: Stapel, rune_id: String) -> bool:
	var vorrat = runen_vorrat.get(s.seite)
	if not (vorrat is Dictionary): return true
	var kosten: Dictionary = rune_einsatz_kosten(s, rune_id)
	for res in kosten:
		if int((vorrat as Dictionary).get(res, 0)) < int(kosten[res]): return false
	return true


## U-917: Der Zustand einer Rune auf der Runenleiste -- die vier Zustände des Originals (RunesBar, `SpellsStatus*`):
##   "normal"          frei, noch nicht gewirkt
##   "dreifach"        schon einmal gewirkt, die Große Rune erlaubt den zweiten Einsatz für das Dreifache der Kosten
##   "benutzt"         gewirkt, kein weiterer Einsatz möglich
##   "nicht_moeglich"  nicht gelernt, der Stapel gefallen oder die Rohstoffe fehlen
## [Annahme: welche Lage im Original welchen Zustand trägt -- die Texte sind belegt, die Zuordnung noch nicht am Spiel
## gemessen; K-912]
func rune_zustand(s: Stapel, rune_id: String) -> String:
	var h = helden.get(s.seite)
	if not s.lebt or not Rules_Rassen.runen(h).has(rune_id): return "nicht_moeglich"
	if not rune_frei(s, rune_id): return "benutzt"
	if not rune_bezahlbar(s, rune_id): return "benutzt"        # K-912: reicht der Vorrat nicht, steht dort „Benutzt“ (Bruchstein)
	if rune_gesperrt(s, rune_id): return "nicht_moeglich"
	return "dreifach" if s.runen_benutzt.count(rune_id) > 0 else "normal"


## Rune wirken (Festung). Prüft Freischaltung und Verbrauch (`rune_frei`); die Rohstoffe zieht der Aufrufer ab
## (`Rules_Rassen.rune_kosten`). Liefert {rune, wirkung, …} oder {} .
func rune_wirken(s: Stapel, rune_id: String, rng: RandomNumberGenerator = null) -> Dictionary:
	var h = helden[s.seite]
	if not rune_frei(s, rune_id): return {}
	var schon: int = s.runen_benutzt.count(rune_id)
	var r: Dictionary = Rules_Rassen.RUNEN[rune_id]
	var aus := {"rune": rune_id, "stapel": s, "wirkung": str(r.get("wirkung", "")), "zweiter": schon > 0}
	s.runen_benutzt.append(rune_id)
	# R-100: Runen Anzapfen (Mana = 0,5·Wissen je Rune [Daten: TapRunes_ManaRestorePerKnowledge]) und Runischer
	# Einklang (+2 Moral für einen Zug [Daten: RunicAttunement_MoraleBonus, _EffectDurationInRounds]).
	if Rules_Skills.wirkt(h, "HERO_SKILL_TAP_RUNES"):
		var mana := int(floor(Rules_Skills.zahl("HERO_SKILL_TAP_RUNES", "mana_je_wissen") * float(int(Rules_Modifiers.hero_effective(h).knowledge))))
		if mana > 0:
			Rules_Held.von(h).mana = mini(Rules_Magic.max_mana(h), Rules_Held.von(h).mana + mana)
			aus["mana"] = mana
	if Rules_Skills.wirkt(h, "HERO_SKILL_RUNIC_ATTUNEMENT"):
		Rules_Effects.add(s.effekte, Rules_Effects.make("RunicAttunement", "Runischer Einklang", Rules_Skills.zahl("HERO_SKILL_RUNIC_ATTUNEMENT", "runden"), true,
			{"morale": Rules_Skills.zahl("HERO_SKILL_RUNIC_ATTUNEMENT", "moral")}, 1, Rules_Held.von(h).level))
		aus["einklang"] = true
	match str(r.get("wirkung", "")):
		"effekt":
			# U-917: ein vollständiger Effekt (Name, Dauer `remaining`, Vorzeichen). Bis U-917 lag hier `{"id", "rounds"}`: die
			# Anzeige (`_refresh_stack`: e.name) und der Zeitlauf (`Rules_Effects.tick`: e.remaining) brachen an der ersten Rune
			# mit Wirkung ab -- erreichbar war sie nur über die erste freie Rune, jetzt wählt der Mensch jede.
			var e: Dictionary = Rules_Effects.make(str(r.get("effekt", rune_id)), Rules_Rassen.rune_name(rune_id),
				float(r.get("runden", 1)), true, {})
			Rules_Effects.add(s.effekte, e)
			aus["effekt"] = e
		"reinigung":
			# K-912: wie jede Reinigung des Kerns (`Rules_Effects.dispel`): die negativen Zauber, die sich reinigen lassen. Die Fassung davor
			# suchte ein Feld `debuff`, das kein Effekt trägt -- der Exorzismus nahm nie etwas weg.
			var weg: Array = []
			for e in Rules_Effects.dispel(s.effekte, "negative"): weg.append(str(e.get("id", "")))
			aus["gereinigt"] = weg
		"beleben":
			var menge: int = int(round(float(s.start_anzahl) * float(r.get("anteil", 0.4))))
			aus["belebt"] = heilen(s, menge * s.tp_je, true)
		"sofort_ziehen":
			if s.comb != null and atb != null: atb.set_atb(s.comb, 1.0)
			aus["atb"] = 1.0
		"betaeuben":
			s.donnerschlag = true          # R-992: wirkt beim naechsten Angriff (_nach_treffer_ablauf)
			aus["betaeubt"] = []
		"drachengestalt":
			aus["anteil"] = float(r.get("anteil", 0.5))
	return aus


## Nekromantie: was nach dem Kampf erweckt wird. `seite` ist die Seite des Nekromanten;
## gezählt werden die Verluste der **anderen** Seite. `tp_von` liefert zu einer CREATURE_-Kennung
## K-250: `power_von` und `energie` reichen die Dunkle Energie durch. Ohne sie rechnet die
## Erweckung wie bisher nach der Quote -- `scripts/combat.gd` gehört einer anderen Aufgabe
## und bleibt dadurch unverändert lauffähig.
## die Trefferpunkte des Untoten.
func nekromantie_beute(seite: int, tp_von: Callable, verstaerker: int = 0, gral: bool = false,
		power_von: Callable = Callable(), energie: float = -1.0) -> Dictionary:
	var gefallene: Array = []
	for s in stapel + _ausgeschieden:       # K-230: auch die Verluste ausgewechselter Armeen
		if s.seite == seite or s.ist_maschine or s.gerufen: continue
		var tot: int = s.start_anzahl - s.anzahl
		if tot <= 0: continue
		gefallene.append({"key": s.key, "id": str(s.daten.get("_id", s.key.get_file())),
			"anzahl": tot, "tp_je": int(s.daten.get("Health", s.tp_je)),        # R-725: Grundwert der Kreatur [Exe: +0x64]
			"untot": s.hat("ABILITY_UNDEAD"), "mechanisch": s.hat("ABILITY_MECHANICAL"),
			"elementar": s.hat("ABILITY_ELEMENTAL"), "goettlich": s.hat("ABILITY_DIVINE")})
	return Rules_Rassen.erweckung(helden[seite], gefallene, tp_von, verstaerker, gral, power_von, energie)

# ================================================ Aktivierte Handlungen (§8.4, K-190)
## Die Naht, die sich K-190 und K-360 teilen (KOL-012). **Wer** handelt, ist ein Parameter;
## **was es kostet** und **worauf es zielt**, steht in einer Tabelle, nicht im Code. K-360
## hängt die Kriegsrufe des Helden daneben, ohne diese Funktionen zu ändern: dort ist der
## Handelnde der Held, die Kosten sind Mana statt Einsätze, und der Abschluss ist
## `held_atb_nach_ruf` statt `atb.end_action(c, "normal")`.
##
## Der Kern setzt den Zeitstrahl **nicht** selbst -- wie `maschinen_zug` gibt er die
## Aktionsart zurück und überlässt sie dem Aufrufer.

## Was dieser Stapel jetzt einsetzen kann.
## Je Eintrag `{id, name, ziel, flaeche, rest}`; `rest` −1 heißt unbegrenzt.
func einsetzbare(s: Stapel) -> Array:
	var out := []
	if not Rules_Faehigkeiten.AKTIV or s == null or not s.lebt or s.anzahl <= 0: return out
	for ab in Rules_Faehigkeiten.aktivierte(s.faehigkeiten):
		var e: Dictionary = Rules_Faehigkeiten.AKTIVIERT[ab]
		var grenze := int(e.get("einsaetze", 0))
		var rest := -1
		if grenze > 0:
			rest = grenze - int(s.ab_einsaetze.get(ab, 0))
			if rest <= 0: continue
		var wirkung: Dictionary = wirkung_fuer(ab, e).duplicate()    # K-884: im Port die geänderten Zahlen
		if str(wirkung.get("art", "")) == "manaraub":
			# K-948: nur mit Mana beim Feindhelden und einer eigenen Zauberkreatur -- die Menge fuer die KI mit
			var geraubt := manaraub_menge(s, float(wirkung.get("je", 0.0)))
			if geraubt <= 0: continue
			wirkung["mana"] = geraubt
		elif str(wirkung.get("art", "")) == "manazufuhr":
			# K-640: nur anbieten, wenn Mana fliessen kann -- und die Menge fuer die KI mitgeben.
			var hm = held_von(s)
			var fliesst := 0
			if hm != null: fliesst = mini(s.mana, maxi(0, Rules_Magic.max_mana(hm) - Rules_Held.von(hm).mana))
			if fliesst <= 0: continue
			wirkung["mana"] = fliesst
		elif str(wirkung.get("art", "")) == "kraftzufuhr":
			# K-994: nur mit Held, nur wenn auf der Seite keine Übertragung wirkt, und nicht fremdgesteuert
			# [Exe: Konst::f_00b7e880; bestätigt: Emulation (r121_gluecksrad, R-993)]
			if held_von(s) == null or kraftzufuhr_wert(s.seite) > 0 or s.hypnose_seite >= 0: continue
			wirkung["zauberkraft"] = kraftzufuhr_menge(s)
		elif str(wirkung.get("art", "")) == "sturmblitz":
			# R122: ohne Sturmstreich kein Angebot -- f_00bbafb0 liefert 0 ohne HasAbility(91); der Wirkzweig bricht
			# ohnehin ab [Exe: Kampf::f_00bbafb0; bestätigt: Emulation (r122_einaeschern, R-993)]
			if not s.hat("ABILITY_STORMSTRIKE"): continue
		elif str(wirkung.get("art", "")) == "sprung":
			# K-630: die Ziele mit Landefeld und Weite -- die KI waehlt nur unter ihnen.
			var sprungziele := {}
			for o in stapel:
				if not o.lebt or o.seite == s.seite or o.anzahl <= 0: continue
				var lf = sprung_landefeld(s, o)
				if lf != null: sprungziele[o.id] = {"feld": lf, "felder": abstand_felder(s.feld, lf)}
			if sprungziele.is_empty(): continue
			wirkung["ziele"] = sprungziele
		# I-941: Ziele „eigener_toter“ (Auferstehung, Foltermeister, Aasfresser) -- die ganz gefallenen eigenen Stapel, die
		# `ziel_erlaubt` annimmt. Die Lage der KI führt nur Lebende; ohne diese Liste wählte sie einen lebenden Stapel, der
		# Kern lehnte ab, der Zug war vertan und die Fähigkeit blieb angeboten (Auferstehung bis 183 Mal je Kampf, K-893).
		var tote: Array = []
		if str(e.ziel) == "eigener_toter":
			for o in stapel:
				if (not o.lebt or port()) and ziel_erlaubt(s, ab, o): tote.append(_toter_fuer_ki(o))   # K-884 Nr. 14
		out.append({"id": ab, "name": str(e.name), "ziel": str(e.ziel),
			"flaeche": str(e.get("flaeche", "")), "rest": rest,
			"ziel_kreatur": str(e.get("ziel_kreatur", "")),      # K-450: nur diese Kreaturenart als Ziel
			"tote": tote,                                        # I-941
			# Die Wirkung geht mit: sonst müsste die KI selbst in `Rules_Faehigkeiten`
			# greifen, und ihr Grundsatz ist, dass der Aufrufer fertig hereinreicht.
			"wirkung": wirkung})
	return out


## I-941: Ein ganz gefallener Stapel für die Bewertung der KI (`Rules_KI_Kampf._toten_nutzen`) -- nur was sie dafür liest.
func _toter_fuer_ki(o: Stapel) -> Dictionary:
	return {"id": o.id, "key": o.key, "seite": o.seite, "anzahl": o.anzahl if o.lebt else 0, "start_anzahl": o.start_anzahl,
		"tp_je": o.tp_je, "tp_spitze": o.tp_spitze if o.lebt else 0, "power": int(o.daten.get("Power", 0)), "feld": o.feld, "groesse": o.groesse,
		"abilities": o.faehigkeiten}


## R45: Kreaturarten, die die Zielpruefung des Originals je aktivierter Faehigkeit zusaetzlich ablehnt.
const ZIEL_ABGELEHNT := {"ABILITY_RESURRECT_ALLIES": ["ABILITY_UNDEAD", "ABILITY_MECHANICAL", "ABILITY_ELEMENTAL"],
	"ABILITY_SCAVENGER": ["ABILITY_MECHANICAL", "ABILITY_ELEMENTAL"]}


## Taugt `ziel` als Ziel dieser Handlung? Die Zielart steht in der Tabelle und stammt dort
## aus `Target`/`CanSelectDead` der Spieldaten **[Daten: Spell.json]**.
func ziel_erlaubt(s: Stapel, ab: String, ziel: Stapel) -> bool:
	var e: Dictionary = Rules_Faehigkeiten.AKTIVIERT.get(ab, {})
	var passt := false
	match str(e.get("ziel", "feind")):
		"selbst", "feld": return true
		"feind":
			passt = ziel != null and ziel.lebt and ziel.seite != s.seite
			# K-630: den Angriffssprung traegt nur ein Ziel mit Landefeld in Sprungweite.
			if passt and str((e.get("wirkung", {}) as Dictionary).get("art", "")) == "sprung":
				passt = sprung_landefeld(s, ziel) != null
			# K-993: Einäschern nur gegen ein angrenzendes Ziel [Exe: Kampf::f_00b817f0 Fall 0x142, Kampf::f_00b8b8a0; bestätigt: Emulation (r122_einaeschern, 306 Fälle, R-993; Anker größte Ecke angenommen, gestützt durch 10_kampf.md §352 und K-710)]
			if passt and str((e.get("wirkung", {}) as Dictionary).get("art", "")) == "einaeschern":
				passt = angrenzend(s, ziel)
			# R122: Flammenschlag und Sturmblitz nicht gegen Kriegsmaschinen (CCombatWarMachine Slot 28/36 -> 0,
			# COMBAT_CANT_CAST_SPELL_IMMUNITY) [Exe: Kampf::f_00bbb480, Kampf::f_00bbafb0; bestätigt: Emulation
			# (r122_einaeschern, R-993)]
			if passt and str((e.get("wirkung", {}) as Dictionary).get("art", "")) in ["flammenschlag", "sturmblitz"]:
				passt = not ziel.ist_maschine
		"eigener": passt = ziel != null and ziel.lebt and ziel.seite == s.seite and ziel != s
		"eigener_toter":
			passt = ziel != null and not ziel.lebt and ziel.seite == s.seite and not andere_armee(ziel)
			# K-884 Nr. 14 [Annahme: Port-Strategie]: Auferstehung auch auf einen lebenden eigenen Stapel, der mindestens die
			# Hälfte seiner Anfangs-TP verloren hat (nicht gerufen, kein Phantom, nicht der Wirkende selbst).
			if not passt and ab == "ABILITY_RESURRECT_ALLIES" and port() and ziel != null and ziel.lebt and ziel != s \
					and ziel.seite == s.seite and ziel.anzahl > 0 and not ziel.gerufen and not ziel.ist_phantom \
					and not andere_armee(ziel):
				passt = float(ziel.gesamt_tp()) <= float(ziel.start_anzahl * ziel.tp_je) * Rules_Faehigkeiten.PORT_AUFERSTEHUNG_SCHWELLE
		"beliebig": passt = ziel != null and ziel.lebt
	if not passt: return false
	# R45 (3)/(4): Verbuendete wiederbeleben lehnt Untote, Mechanische und Elementare ab, der Aasfresser Mechanische und
	# Elementare (Untote nicht) [Exe: Kampf::f_00b817f0 Faelle 0x9d/0x13e; bestätigt: Emulation (r45_zielpruefung, R-993)]
	for art_ab in ZIEL_ABGELEHNT.get(ab, []):
		if ziel.hat(str(art_ab)): return false
	# K-450: manche Handlungen gelten nur einer Kreaturenart (Goblins opfern/verschlingen) [Daten-Text].
	var art := str(e.get("ziel_kreatur", ""))
	return art == "" or _ist_kreatur(ziel, art)


## Gehört der Stapel zu dieser Kreaturenart? Teilwort der Kennung oder des Schlüssels, wie bei der Symbiose (TREANT).
func _ist_kreatur(z: Stapel, art: String) -> bool:
	var gesucht := art.to_upper()
	return str(z.daten.get("_id", "")).to_upper().contains(gesucht) or str(z.key).to_upper().contains(gesucht)


## K-450: Stapel abmelden, denen eine Handlung die letzte Kreatur genommen hat. Die Wirkzweige der aktivierten
## Fähigkeiten senken `anzahl` teils direkt (Goblins opfern/verschlingen) oder über `schaden_anwenden`
## (Häuptlingsorder, Explosion) -- ohne diese Buchung bleibt ein Stapel mit 0 Kreaturen lebend in der Zeitleiste,
## und `ausspielen` dreht bis zur Reißleine leer. Der Darsteller inszeniert den Tod danach nur noch (`_die` bucht
## nicht ein zweites Mal). Liefert je Abmeldung `{art: "gefallen", stapel}` und die Ereignisse aus `gefallen`.
func _tote_buchen() -> Array:
	var out: Array = []
	for o in stapel:
		if o.anzahl <= 0 and o.lebt:
			var folgen := gefallen(o)
			out.append({"art": "gefallen", "stapel": o})
			out.append_array(folgen)
	return out


## K-630: Landefeld eines Angriffssprungs auf `ziel` -- ein freies Feld am Ziel, 3 bis 8 Felder vom Springer entfernt
## [Daten: Leap_JumpDistanceMin/Max]; das naechste gewinnt, bei Gleichstand das erste in Zeilenfolge [Annahme]. null,
## wenn keines taugt.
func sprung_landefeld(s: Stapel, ziel: Stapel):
	if s == null or ziel == null or not ziel.lebt: return null
	var bestes = null
	var beste_weite := 1 << 20
	for dy in range(-s.groesse, ziel.groesse + 1):
		for dx in range(-s.groesse, ziel.groesse + 1):
			var c: Vector2i = ziel.feld + Vector2i(dx, dy)
			if versperrt(c, s.groesse, s): continue
			var probe_feld := s.feld
			s.feld = c
			var passt := angrenzend(s, ziel)
			s.feld = probe_feld
			if not passt: continue
			var weite := abstand_felder(s.feld, c)
			if weite < Rules_Faehigkeiten.SPRUNG_WEITE_MIN or weite > Rules_Faehigkeiten.SPRUNG_WEITE_MAX: continue
			if weite < beste_weite:
				beste_weite = weite
				bestes = c
	return bestes


## K-630: Der Sprung ist gelandet (die Szene hat das Feld schon gesetzt): Weite merken -- sie gilt fuer den folgenden
## Schlag und die Vergeltung darauf, `sprung_ende` loescht sie.
func sprung_markieren(s: Stapel, felder: int) -> void:
	s.sprung_felder = maxi(1, felder)
	s.gelaufene_felder = felder              # gesprungen ist auch bewegt (Schildwall, Beweglichkeit) [Annahme]


func sprung_ende(s: Stapel) -> void:
	s.sprung_felder = 0


## Eine aktivierte Handlung ausführen. Liefert `{}`, wenn sie nicht ging, sonst
## `{art, id, name, aktion, ereignisse}`.
##
## `kreatur_daten` ist der einzige Weg, auf dem Kreaturendaten in den Kern kommen: er hat
## selbst keine (INV-2), `aufstellen` bekommt sie ebenfalls als Parameter. Nur die
## Beschwörung einer **anderen** Kreatur braucht sie -- fehlt sie, unterbleibt sie.
func faehigkeit_einsetzen(s: Stapel, ab: String, ziel: Stapel, feld: Vector2i,
		rng: RandomNumberGenerator, kreatur_daten: Dictionary = {}) -> Dictionary:
	if not Rules_Faehigkeiten.AKTIV or s == null or not s.lebt: return {}
	if not Rules_Faehigkeiten.AKTIVIERT.has(ab) or not s.hat(ab): return {}
	var e: Dictionary = Rules_Faehigkeiten.AKTIVIERT[ab]
	if str(e.wirkung.get("art", "")) == "offen": return {}
	var grenze := int(e.get("einsaetze", 0))
	if grenze > 0 and int(s.ab_einsaetze.get(ab, 0)) >= grenze: return {}
	if not ziel_erlaubt(s, ab, ziel): return {}
	var ereignisse: Array = _aktiviert_wirken(s, ab, e, ziel, feld, rng, kreatur_daten)
	if ereignisse.is_empty(): return {}
	ereignisse.append_array(_tote_buchen())          # K-450
	if grenze > 0: s.ab_einsaetze[ab] = int(s.ab_einsaetze.get(ab, 0)) + 1
	return {"art": "faehigkeit", "id": ab, "name": str(e.name), "aktion": "normal",
		"ereignisse": ereignisse}


## K-884 [Annahme: Port-Strategie]: die Wirkung eines Tabelleneintrags in der Art der Partie. Im Original die Tabelle
## selbst; im Port eine Kopie mit den Zahlen aus Rules_Faehigkeiten.PORT_* -- dieselbe Kopie geht über `einsetzbare` an
## die KI, damit sie mit den Zahlen schätzt, mit denen der Kern rechnet.
func wirkung_fuer(ab: String, e: Dictionary) -> Dictionary:
	var w: Dictionary = e.get("wirkung", {})
	if not port(): return w
	w = w.duplicate()
	w["port"] = true
	match ab:
		"ABILITY_CALL_STORM": w["je_kreatur"] = Rules_Faehigkeiten.PORT_STURM_JE_KREATUR          # Nr. 9
		"ABILITY_SABOTAGE":                                                                        # Nr. 7
			w["koeff"] = Rules_Faehigkeiten.PORT_SABOTAGE_KOEFF
			w["dauer"] = Rules_Faehigkeiten.PORT_SABOTAGE_ZUEGE
		"ABILITY_TREEANT_UNION": w["ziele"] = Rules_Faehigkeiten.PORT_SYMBIOSE_ZIELE                # Nr. 13
		"ABILITY_RESURRECT_ALLIES": w["lebend_schwelle"] = Rules_Faehigkeiten.PORT_AUFERSTEHUNG_SCHWELLE   # Nr. 14
	return w


## Der Verteiler der Wirkungen: die Tabelle sagt **was**, diese Funktion **wie**.
func _aktiviert_wirken(s: Stapel, ab: String, e: Dictionary, ziel: Stapel, feld: Vector2i,
		rng: RandomNumberGenerator, kreatur_daten: Dictionary) -> Array:
	var w: Dictionary = wirkung_fuer(ab, e)
	match str(w.art):
		"heilen_voll":
			# Handauflegen: die oberste Kreatur ganz heilen und alle Flüche nehmen -- **ohne**
			# Auferstehung (§8.6 nennt Lay Hands ausdrücklich unter "heilen nur").
			var geheilt := heilen(ziel, ziel.tp_je - ziel.tp_spitze, bool(w.get("erwecken", false)))
			var weg: Array = Rules_Effects.dispel(ziel.effekte, "negative", 5)
			if geheilt <= 0 and weg.is_empty(): return []
			return [{"art": "heilung", "stapel": ziel, "tp": geheilt, "entfernt": weg, "name": ab}]
		"streuschuss":
			# Streufeuer: Zielfeld **plus** Achterring [Exe: R33], Nebenziele anteilig.
			var anteil := float(w.get("anteil", 0.5))
			var getroffen: Array = [ziel]
			schlagen(s, ziel, true, rng)
			for c in _ring_um(ziel.feld):
				var o = besetzt.get(c)
				if o == null or not o.lebt or o == s or getroffen.has(o): continue
				schlagen(s, o, true, rng, false, anteil)
				getroffen.append(o)
			return [{"art": "streuschuss", "stapel": ziel, "ziele": getroffen, "name": ab}]
		"flaechenschaden":
			if w.has("konst"): return _todesklage(s, w, ab)          # K-977: die Todesklage hat eine eigene Formel
			# Explosion: **nur** der Achterring, das eigene Feld bleibt frei [Exe: R33].
			var dmg := int(floor(float(w.get("basis", 0.0))
				+ float(w.get("je_kraft", 0.0)) * float(_zauberkraft(s))))
			if dmg <= 0: return []
			var el := str(w.get("element", "NONE"))
			var opfer: Array = []
			for c in _ring_um(s.feld):
				var o = besetzt.get(c)
				if o == null or not o.lebt or o == s: continue
				if opfer.any(func(x): return x.stapel == o): continue
				if port() and o.seite == s.seite: continue          # K-884 Nr. 6 [Annahme: Port-Strategie]: eigene ausgenommen
				var durch := int(floor(float(dmg) * (1.0 - Rules_Magic.protection(o.faehigkeiten, el))))
				if el == "FIRE": durch = feuermal_port(o, durch)    # K-884 Nr. 8
				opfer.append({"stapel": o, "schaden": durch, "getoetet": schaden_anwenden(o, durch)})
			if opfer.is_empty(): return []
			return [{"art": "flaechenschaden", "opfer": opfer, "name": ab}]
		"sturzangriff":
			# Der Greif verschwindet und schlägt im nächsten eigenen Zug ein; sein Feld wird
			# frei -- das ist der Sinn der Fähigkeit, nicht ein Nebeneffekt.
			if int(w.get("mindestzahl", 0)) > s.anzahl: return []
			if not im_feld(feld): return []
			freigeben(s)
			s.tauchgang = {"feld": feld, "mult": float(w.get("mult", 1.0)), "name": ab}
			return [{"art": "tauchgang_start", "stapel": s, "feld": feld, "name": ab}]
		"beschwoeren":
			# Foltermeister: aus einem **gefallenen** eigenen Stapel, je Rufer bis zu n Stück,
			# sofern der Tote genug Trefferpunkte hatte.
			if kreatur_daten.is_empty(): return []
			var je_tp := maxi(1, int(w.get("tp_je_stueck", 1)))
			var vorrat: int = ziel.start_anzahl * ziel.tp_je
			var anzahl: int = mini(int(w.get("je_rufer", 1)) * s.anzahl, int(vorrat / je_tp))
			if anzahl <= 0: return []
			var platz = _freier_platz_um(s.feld, maxi(1, int(kreatur_daten.get("CombatSize", 1))))
			if platz == null: return []
			var neu := _gerufener_stapel(s, str(w.get("kreatur", "")), kreatur_daten, anzahl, platz)
			return [{"art": "beschworen", "stapel": neu, "rufer": s, "anzahl": anzahl, "name": ab}]
		"heilen_je":
			# Reparieren: feste TP je Kreatur des Wirkenden, **mit** Auferstehung (§8.6).
			if bool(w.get("nur_mechanisch", false)) and not _ist_mechanisch(ziel): return []
			var menge := int(w.get("je_kreatur", 0)) * s.anzahl
			var tp := heilen(ziel, menge, bool(w.get("erwecken", true)))
			if tp <= 0: return []
			return [{"art": "heilung", "stapel": ziel, "tp": tp, "entfernt": [], "name": ab}]
		"heilen_anteil":
			# Aasfresser: frisst einen **gefallenen** Stapel und heilt sich selbst um einen
			# Anteil von dessen Trefferpunkten, mit Auferstehung (§8.6).
			var gesamt: int = ziel.start_anzahl * ziel.tp_je
			var tp2 := heilen(s, int(floor(float(gesamt) * float(w.get("anteil", 0.0)))),
				bool(w.get("erwecken", true)))
			if tp2 <= 0: return []
			return [{"art": "heilung", "stapel": s, "tp": tp2, "quelle": ziel, "name": ab}]
		"erwecken_stapel":
			# Verbündete Wiederbeleben: ein ganz gefallener eigener Stapel kommt zurück, wenn
			# sein Feld frei ist. Die **Menge** ist [Annahme] -- siehe Quelle am Tabelleneintrag.
			var je := maxi(1, int(w.get("tp_je_kreatur", 1)))
			var tp_gesamt := je * s.anzahl
			if ziel.lebt:
				# K-884 Nr. 14 [Annahme: Port-Strategie]: ein stark geschwächter lebender Stapel (`ziel_erlaubt`) bekommt
				# dieselbe Menge als Heilung mit Auferstehung, höchstens bis zur Anfangszahl.
				var geheilt_a := heilen(ziel, tp_gesamt, true)
				if geheilt_a <= 0: return []
				return [{"art": "heilung", "stapel": ziel, "tp": geheilt_a, "entfernt": [], "name": ab}]
			var zahl: int = mini(ziel.start_anzahl, int(tp_gesamt / maxi(1, ziel.tp_je)))
			if zahl <= 0: return []
			var platz2 = _freier_platz_um(s.feld, ziel.groesse)
			if platz2 == null: return []
			ziel.lebt = true
			ziel.anzahl = zahl
			ziel.tp_spitze = ziel.tp_je
			ziel.feld = platz2
			ziel.start_feld = platz2
			belegen(ziel)
			if ziel.comb != null: ziel.comb.alive = true
			return [{"art": "erweckt", "stapel": ziel, "anzahl": zahl, "name": ab}]
		"direktschaden":
			# Blitze Herbeirufen: je Kreatur ein fester Betrag, **ignoriert den Magieschutz**.
			var dmg2 := int(floor(float(w.get("je_kraft", 0.0)) * float(s.anzahl)))
			if dmg2 <= 0: return []
			if not bool(w.get("ignoriert_magieschutz", false)):
				dmg2 = int(floor(float(dmg2) * (1.0 - Rules_Magic.protection(ziel.faehigkeiten,
					str(w.get("element", "NONE"))))))
			var tot2 := schaden_anwenden(ziel, dmg2)
			return [{"art": "direktschaden", "stapel": ziel, "schaden": dmg2, "getoetet": tot2, "name": ab}]
		"wolke":
			# Sturm Herbeirufen: 3x3 um das Zielfeld, Schaden je Zug über die Dauer.
			# **Benannte Lücke:** der Schussmalus hängt im Original an der Wolke, nicht am
			# getroffenen Stapel; der Port führt kein Feldobjekt und lässt ihn deshalb aus.
			var je_zug := float(w.get("je_kreatur", 0.0)) * float(s.anzahl)
			var getroffen2: Array = []
			for c in _drei_mal_drei(feld):
				var o2 = besetzt.get(c)
				if o2 == null or not o2.lebt or getroffen2.any(func(x): return x == o2): continue
				var e2 := Rules_Effects.make("Call_Storm", "Sturm", float(w.get("runden", 3.0)),
					false, {"dot": je_zug})
				Rules_Effects.add(o2.effekte, e2)
				getroffen2.append(o2)
			if getroffen2.is_empty(): return []
			return [{"art": "wolke", "ziele": getroffen2, "je_zug": je_zug, "name": ab}]
		"todesberuehrung":
			if ziel == null or not ziel.lebt or ziel.hat("ABILITY_CRYSTAL_SCALES") or ziel.hat("ABILITY_MECHANICAL"): return []
			var f_t = angriffsfeld(s, ziel, erreichbar(s))
			if f_t == null: return []
			if f_t != s.feld: gehen(s, f_t, rng)
			if not s.lebt or s.anzahl <= 0 or not angrenzend(s, ziel): return []
			schlagen(s, ziel, false, rng)                     # ohne Vergeltung
			var weg_t: Array = Rules_Effects.dispel(ziel.effekte, "positive") if ziel.lebt else []
			var extra_t := schaden_anwenden(ziel, ziel.tp_je) if ziel.lebt and ziel.anzahl > 0 else 0
			return [{"art": "todesberuehrung", "stapel": ziel, "entfernt": weg_t, "extra_getoetet": extra_t, "name": ab}]
		"magie_verderben":
			# K-988: ein Kreaturziel braucht ABILITY_CASTER, Mana allein genügt nicht [Exe: Kampf::f_00b817f0 Fall 0x146; R125; bestätigt: Emulation (r125_magie_verderben, 5150 Fälle, R-993) nur ABILITY_CASTER; ziel.seite == s.seite ist nicht gedeckt, unbestätigt]
			if ziel == null or not ziel.lebt or ziel.seite == s.seite or not ziel.hat("ABILITY_CASTER"): return []
			var vorhanden = null
			for e_v in ziel.effekte:
				if e_v is Dictionary and str(e_v.get("id", "")) == MAGIE_VERDORBEN: vorhanden = e_v
			if vorhanden == null:
				vorhanden = Rules_Effects.make(MAGIE_VERDORBEN, "Magie verdorben", INF, false, {})
				vorhanden["schaender"] = []
				Rules_Effects.add(ziel.effekte, vorhanden)
			if not Array(vorhanden.schaender).has(s.id): vorhanden.schaender.append(s.id)
			return [{"art": "effekt", "stapel": ziel, "effekt": vorhanden, "ergebnis": "added", "name": ab}]
		"falle":
			if not im_feld(feld) or feldwirkungen.has(feld) or besetzt.get(feld) != null: return []
			for c in feldwirkungen.keys():
				if str(feldwirkungen[c].get("art", "")) == "falle" and str(feldwirkungen[c].get("steller", "")) == s.id:
					feldwirkungen.erase(c)
			feldwirkungen[feld] = {"art": "falle", "seite": s.seite, "steller": s.id, "staerke": wochen(s)}
			return [{"art": "falle_gestellt", "stapel": s, "feld": feld, "name": ab}]
		"berserkerwut":
			var e_b := Rules_Effects.make(Rules_Faehigkeiten.BERSERKERWUT_EFFEKT, "Berserkerwut", INF, true, {}, 2)
			var erg_b := Rules_Effects.add(s.effekte, e_b)
			return [{"art": "effekt", "stapel": s, "effekt": e_b, "ergebnis": erg_b, "name": ab}]
		"eigen":
			# Unsichtbarkeit, Wirbelwind: ein Effekt auf den Wirkenden selbst.
			var e3 := Rules_Effects.make(str(w.id), str(w.get("name_de", w.id)),
				float(w.get("dauer", 1.0)), bool(w.get("positiv", true)), w.get("mods", {}))
			var erg := Rules_Effects.add(s.effekte, e3)
			return [{"art": "effekt", "stapel": s, "effekt": e3, "ergebnis": erg, "name": ab}]
		"zauber":
			var ev := _zauber_effekt_geben(str(w.id), int(w.meisterschaft), int(w.get("kraft", 0)), s, ziel, ab)
			return [ev] if not ev.is_empty() else []
		"zufallszauber":
			# K-976: gleichverteilt unter den Zaubern, die dieses Ziel annimmt (Seite, Immunität), mit der Zauberkraft der
			# Kreatur (kraft −1) [Exe: Kampf::f_00b87b90 (Liste bestätigt: Emulation, r136_verfuehrung, R-993), Kampf::f_00bd0820; R136; Auswahl unbestätigt] -- mit Kraft 0 hielten die Effekte ewig
			if ziel == null: return []
			var gueltig: Array = Array(w.ids).filter(func(i): return Rules_Magic.valid_target(str(i), s.seite, ziel.seite) \
				and Rules_Magic.immunity_reason(str(i), ziel.faehigkeiten) == "")
			if gueltig.is_empty(): return []
			var gewaehlt := _zauber_nach_lage(s, ziel, gueltig) if port() else ""    # K-884 Nr. 12
			if gewaehlt == "": gewaehlt = str(gueltig[rng.randi_range(0, gueltig.size() - 1)])
			var kraft_z := int(w.get("kraft", 0))
			if kraft_z < 0: kraft_z = kreaturzauberkraft(s.anzahl, int(s.daten.get("WeeklyGrowth", 1)))
			if gewaehlt == "Dispel":
				var weg: Array = Rules_Effects.dispel(ziel.effekte, "negative" if ziel.seite == s.seite else "positive")
				return [{"art": "heilung", "stapel": ziel, "tp": 0, "entfernt": weg, "name": ab}]
			var ev2 := _zauber_effekt_geben(gewaehlt, int(w.meisterschaft), kraft_z, s, ziel, ab)
			return [ev2] if not ev2.is_empty() else []
		"verfuehrung":
			return _verfuehrung(s, ziel, ab)
		"baerengebruell":
			# Furcht auf das Ziel; gelingt sie, bekommt der Reiter Moral und Trefferpunkte.
			# Kleine Kreaturen: Faktor 2 **[Daten: RPGStats.json]**, im Original auf die Fehlchance (K-907, unten).
			# R-993 (NZ4): mit dem ProcFactor des Bärengebrülls (0,9 [Daten: RPGStats.json], Kennzeichen 1), Faktor ×2
			# und zweiter Wurf mit Glücksstreich, ganze Prozent [Exe: Regeln::Trefferchance_Setzen 0x00bc3ae0 ->
			# Regeln::FaehigkeitWurf 0x00bb9ed0; bestätigt: Emulation (nz4_faehigkeitswurf_gluecksstreich, R-993); der
			# K-907: für kleine Ziele halbiert das Original die Fehlchance statt die Chance zu verdoppeln:
			# c' = trunc(100 − (100 − c) / k) in float32 zur Null, k = [Konstanten + 0x354 + 0x3c] = 0x390 =
			# BearRoar_SmallCreaturesChanceMult (2 [Daten: a2p1 DefaultStats.xdb]); Bedingung Slot 0x44 des Ziels == 1, im Port
			# die Kampfgröße 1 [Annahme] [Exe: 0x00bbe4c9–0x00bbe4f6 und 0x00bc2ce3–0x00bc2d10 (Befehlsliste; Blockbasis
			# Konstanten_Holen + 0x354 bei 0x00bbe267); unbestätigt, nicht emuliert].
			var streich_b := gluecksstreich(s)
			var pct_b := Rules_Faehigkeiten.ausloesechance_pct(s.gesamt_tp(), ziel.gesamt_tp(),
				Rules_Faehigkeiten.proc_factor_wurf("ABILITY_BEAR_ROAR", streich_b))
			if ziel.groesse == 1:
				pct_b = F.trunc_i(F.sub(100.0, F.div(F.r(float(100 - pct_b)), F.naechst(float(w.get("klein_mult", 1.0))))))
			if not Rules_Faehigkeiten.faehigkeit_trifft("ABILITY_BEAR_ROAR", pct_b, rng, streich_b):
				return [{"art": "gebruell_daneben", "stapel": ziel, "name": ab}]
			if ziel.comb != null and atb != null: atb.set_atb(ziel.comb, 0.0)
			var e4 := Rules_Effects.make("Bear_Roar", "Bärengebrüll", float(w.get("runden", 2.0)),
				true, {"morale": int(w.get("moral", 0))})
			Rules_Effects.add(s.effekte, e4)
			var zusatz := int(floor(float(s.tp_je) * float(w.get("tp_anteil", 0.0))))
			if zusatz > 0: heilen(s, zusatz * s.anzahl, false)
			return [{"art": "gebruell", "stapel": ziel, "wirkender": s, "name": ab}]
		"manaraub":
			# K-948: Mana Absaugen -- vom Feindhelden zur eigenen Zauberkreatur, ohne Deckel an deren Höchstmana
			var zk = manaraub_empfaenger(s)
			var menge_r := manaraub_menge(s, float(w.get("je", 0.0)))
			if zk == null or menge_r <= 0: return []
			var gh = helden.get(1 - s.seite)
			Rules_Held.von(gh).mana = Rules_Held.von(gh).mana - menge_r
			zk.mana += menge_r
			return [{"art": "manaraub", "stapel": zk, "mana": menge_r, "wirkender": s, "name": ab}]
		"manazufuhr":
			# K-590: Mana-Leitung -- der Druidenaeltester leitet „ihre Mana-Reserven an den eigenen Helden“ weiter [Daten:
			# Text Mana_feed_desc; Spell.json Mana_Feed IsAimed false], also alles; gedeckelt beim Hoechstmana des Helden,
			# der Rest bleibt beim Stapel [Annahme].
			var hf = held_von(s)
			if hf == null or s.mana <= 0: return []
			var platz := maxi(0, Rules_Magic.max_mana(hf) - Rules_Held.von(hf).mana)
			var menge_f := mini(s.mana, platz)
			if menge_f <= 0: return []
			s.mana -= menge_f
			Rules_Held.von(hf).mana += menge_f
			return [{"art": "manazufuhr", "stapel": s, "mana": menge_f, "wirkender": s, "name": ab}]
		"einaeschern":
			# K-993: ein Nahkampf ohne Bewegung mit Angriffsart Einäschern
			if not angrenzend(s, ziel): return []
			_angriffsart = "ABILITY_INCINERATE"
			nahkampf(s, ziel, rng)
			_angriffsart = ""
			return [{"art": "einaeschern", "stapel": ziel, "wirkender": s, "name": ab}]
		"flammenschlag":
			# K-993: Grundschaden ×1,2 gegen die Verteidigung des Ziels, ohne Glück, ohne Vergeltung; dann das Feuermal
			var dmg_f := int(schaden(s, ziel, false, 0, rng, false, float(w.get("koeff", 1.0))).rolled)
			var tot_f := schaden_anwenden(ziel, dmg_f)
			if tot_f > 0 and not ziel.gerufen and not ziel.ist_phantom: s.frags += tot_f * maxi(1, ziel.wert("CreatureTier"))
			var ev_f: Array = [{"art": "direktschaden", "stapel": ziel, "schaden": dmg_f, "getoetet": tot_f, "name": ab}]
			if ziel.anzahl > 0:
				var mal := feuermal_effekt()                      # K-884 Nr. 8: im Port ×2,5
				ev_f.append({"art": "effekt", "stapel": ziel, "effekt": mal, "ergebnis": Rules_Effects.add(ziel.effekte, mal), "name": ab})
			return ev_f
		"sturmblitz":
			# K-993: die Kette des Sturmstreichs, ein Grundwurf für alle Glieder (derselbe Würfelstand je Glied)
			if not s.hat("ABILITY_STORMSTRIKE"): return []
			var saat := rng.randi()
			var opfer_b: Array = []
			for o in _sturmkette(s, ziel):
				var wr := RandomNumberGenerator.new(); wr.seed = saat
				var dmg_b := int(schaden(s, o, false, 0, wr).rolled)
				var tot_b := schaden_anwenden(o, dmg_b)
				if tot_b > 0 and not o.gerufen and not o.ist_phantom: s.frags += tot_b * maxi(1, o.wert("CreatureTier"))
				opfer_b.append({"stapel": o, "schaden": dmg_b, "getoetet": tot_b})
			return [{"art": "flaechenschaden", "opfer": opfer_b, "name": ab}]
		"gluecksrad":
			# K-994: Wurf 1..3; Dauer = Zauberkraft des Wesirs in Runden (R121). Ein Plus nur, wenn das Ziel nicht
			# fremdgesteuert ist (Lenker = Eigner, hypnose_seite < 0 -- Hypnose und Verführung), nicht aus dem Arkanen Kristall
			# stammt und die lenkende Seite des Wesirs die Eignerseite des Ziels ist; sonst negativ. Vorher verglich der Port
			# nur die lenkenden Seiten (36 von 96 Fällen anders: fremdgesteuerte Ziele, Arkankristall, hypnotisierter Wesir).
			# [Exe: Kampf::f_00bd1c30 mit Kampf::f_00babae0; bestätigt: Emulation (r121_gluecksrad, R-993); Lenker = Slot 0x18,
			# Eigner = Slot 0xc angenommen]
			var v_g := rng.randi_range(int(w.get("min", 1)), int(w.get("max", 3)))
			var eigner_g := ziel.hypnose_seite if ziel.hypnose_seite >= 0 else ziel.seite
			var plus_g := ziel.hypnose_seite < 0 and ziel.herkunft_zauber != "ArcaneCrystal" and s.seite == eigner_g
			if not plus_g: v_g = -v_g
			var dauer_g := float(kreaturzauberkraft(s.anzahl, int(s.daten.get("WeeklyGrowth", 1))))
			var e_g := Rules_Effects.make(GLUECKSRAD_EFFEKT, "Glücksrad", dauer_g, v_g > 0, {"luck": float(v_g)})
			var erg_g := Rules_Effects.add(ziel.effekte, e_g)
			return [{"art": "effekt", "stapel": ziel, "effekt": e_g, "ergebnis": erg_g, "glueck": v_g, "name": ab}]
		"kraftzufuhr":
			# K-994: Kraftübertragung an den Helden bis Kampfende (R121); ein fremdgesteuerter Druide (Hypnose, Verführung)
			# überträgt nicht [Exe: Konst::f_00b7e880 (Lenker != Eigner -> „Kein Held“); bestätigt: Emulation
			# (r121_gluecksrad, R-993)]. Den Schalter PowerFeedOnlyRanger (Konstante +0x2dc, in den Daten aus) baut der Port
			# bewusst nicht nach (nur für Mods).
			if held_von(s) == null or kraftzufuhr_wert(s.seite) > 0 or s.hypnose_seite >= 0: return []
			var kz := kraftzufuhr_menge(s)
			if kz <= 0: return []
			kraftzufuhr[s.seite] = {"wert": kz, "stapel": s}
			return [{"art": "kraftzufuhr", "stapel": s, "zauberkraft": kz, "wirkender": s, "name": ab}]
		"sprung":
			# K-630: auf ein Feld am Ziel springen (3 bis 8 Felder), dann der gewoehnliche Nahkampf mit Sprungfaktor;
			# die Vergeltung darauf zaehlt dreifach. Die Szene geht denselben Weg in Schritten (combat.gd).
			var lf = sprung_landefeld(s, ziel)
			if lf == null: return []
			var weite := abstand_felder(s.feld, lf)
			setzen(s, lf)
			var brand := brennende_erde(s)
			var feld_ev: Array = feld_betreten(s)
			_schritt({"art": "weg", "stapel": s, "weg": [lf], "brand": brand, "feld_ev": feld_ev, "sprung": weite,
				"nachher": _stand_von([s])})                     # K-910: die Figur springt
			sprung_markieren(s, weite)
			if s.lebt and s.anzahl > 0 and ziel.lebt: nahkampf(s, ziel, rng)
			sprung_ende(s)
			return [{"art": "sprung", "stapel": s, "ziel": ziel, "feld": lf, "felder": weite, "name": ab}]
		"goblin_opfern":
			# Der Schamane opfert einen Goblin aus einem Nachbarstapel: Mana für den Helden,
			# dazu A/V/Moral +1 je Opfer, in der Summe höchstens fünf **[Daten: RPGStats.json]**.
			if abstand(s, ziel) > int(w.get("reichweite", 1)) or ziel.anzahl <= 0: return []
			var gewonnen := int(floor(float(ziel.tp_je) * float(w.get("mana_je_tp", 0.0))))
			ziel.anzahl -= 1
			if ziel.anzahl <= 0: ziel.tp_spitze = 0
			# K-590: das Mana geht an die **Schamanin selbst** [Daten: Text Erdtochter „Goblins opfern, um sowohl ihre
			# Blutrage als auch ihr Mana zu erhoehen“; `ManaRestorePerHP` = auffuellen], hoechstens bis zum Anfangsmana
			# [Annahme]. Vorher (K-190) bekam es der Held -- der Port kannte kein Kreaturenmana.
			gewonnen = mini(gewonnen, maxi(0, s.mana_max - s.mana))
			s.mana += gewonnen
			var schon := int(s.ab_einsaetze.get(ab + "_bonus", 0))
			if schon < int(w.get("max", 5)):
				s.ab_einsaetze[ab + "_bonus"] = schon + 1
				var e5 := Rules_Effects.make("Sacrifice_%d" % (schon + 1), "Opfergabe", INF, true,
					{"attack": 1.0, "defence": 1.0, "morale": 1.0})
				Rules_Effects.add(s.effekte, e5)
			return [{"art": "geopfert", "stapel": ziel, "mana": gewonnen, "wirkender": s, "name": ab}]
		"haeuptlingsorder":
			# Das eigene Ziel erleidet Schaden in Höhe der Stapelgröße des Häuptlings und
			# bekommt dafür Zeitstrahl -- gedeckelt **[Daten: RPGStats.json InitiativeMax 60]**.
			var dmg3 := int(floor(float(s.anzahl) * float(w.get("schaden_koeff", 1.0))))
			var tot3 := schaden_anwenden(ziel, dmg3)
			var plus := minf(float(s.anzahl) * float(w.get("ini_koeff", 1.0)),
				float(w.get("ini_max", 60.0))) / 100.0
			if ziel.comb != null and atb != null: atb.shift_atb(ziel.comb, plus)
			return [{"art": "order", "stapel": ziel, "schaden": dmg3, "getoetet": tot3,
				"atb": plus, "name": ab}]
		"verschlingen":
			# Der Zyklop frisst einen Goblin aus einem Nachbarstapel und ist dafür voll
			# geheilt -- **ohne** Auferstehung (§8.6).
			if abstand(s, ziel) > int(w.get("reichweite", 1)) or ziel.anzahl <= 0: return []
			ziel.anzahl -= 1
			if ziel.anzahl <= 0: ziel.tp_spitze = 0
			var tp3 := heilen(s, s.tp_je - s.tp_spitze, bool(w.get("erwecken", false)))
			return [{"art": "verschlungen", "stapel": ziel, "wirkender": s, "tp": tp3, "name": ab}]
		"symbiose":
			# Dryade und Treant stärken sich gegenseitig; das Ziel muss ein Treant sein
			# **[Daten: RPGStats.json TreeanUnionTargetBaseCreature]**.
			if not _symbiose_ziel(ziel, w): return []          # K-884 Nr. 13: im Port auch Einhörner
			var an_ziel := int(w.get("tp_je_quelle", 0)) * s.anzahl
			var an_uns: int = int(w.get("tp_je_ziel", 0)) * ziel.anzahl
			var a := heilen(ziel, an_ziel, true)
			var b := heilen(s, an_uns, false)
			return [{"art": "symbiose", "stapel": ziel, "wirkender": s, "tp_ziel": a,
				"tp_selbst": b, "name": ab}]
		"munition_stehlen":
			# Dem Schützen einen Schuss nehmen. Der Abstand zählt **durch Hindernisse
			# hindurch** [Daten: RPGStats.json AmmoSteal_CalcDistanceIgnoreObstacles].
			if ziel.schuss <= 0: return []
			ziel.schuss = maxi(0, ziel.schuss - 1)
			var bekommt := _munition_empfaenger(s)              # K-884 Nr. 4: im Port an den eigenen Schützen
			bekommt.schuss += 1
			return [{"art": "munition", "stapel": ziel, "wirkender": s, "name": ab}]
		"aussetzen":
			# Sabotage: ein mechanisches Ziel setzt einen Zug aus, wenn seine Trefferpunkte
			# unter dem Vielfachen der eigenen liegen [Daten: a2p1 DefaultStats SabotageCoef 10].
			if bool(w.get("nur_mechanisch", false)) and not _ist_mechanisch(ziel): return []
			# R45 (5): angenommen nur, wenn int(f32(A) - f32(B) * f32(K)) < 0 (cvttss2si zur Null), also A - B*K <= -1 --
			# Gleichstand und Bruchteile lehnen ab. A/B = Steckplatz 0x1dc(Argument aus Kampf-Steckplatz 0x40), im Port als
			# Gesamt-TP angenommen [Annahme]. K-907: Steckplatz 0x7c ist der Kriegsmaschinen-Datensatz, +0x1c sein Typ (1 Balliste,
			# 2 Katapult, 3 Zelt, 4 Munitionswagen -- wie in FUN_00dc9af0 und NWorld::CCastCombatSpellCmd::vslot7 0x00b72790);
			# der zweite Weg nimmt also den Munitionswagen auch ohne Mechanik-Fähigkeit -- im Port deckt ihn `_ist_mechanisch`
			# (ist_maschine). Der erste Weg verlangt Mechanik (Fähigkeit 9) oder Steckplatz 0x84 != 0 und zusätzlich
			# Steckplatz 0xf4; beide bleiben ungedeutet, der Port verlangt nur Mechanik/Maschine [Annahme].
			# [Exe: Kampf::f_00b817f0 Fall 0x14a; bestätigt: Emulation (r45_zielpruefung, R-993) fuer die Schwelle]
			var sab_d := F.sub(F.r(float(ziel.gesamt_tp())), F.mul(F.r(float(s.gesamt_tp())), F.naechst(float(w.get("koeff", 1.0)))))
			if F.trunc_i(sab_d) >= 0: return []
			var e6 := Rules_Effects.make("Sabotage", "Sabotage", float(w.get("dauer", 1.0)), false, {"blind": true})   # K-884 Nr. 7
			Rules_Effects.add(ziel.effekte, e6)
			return [{"art": "sabotiert", "stapel": ziel, "name": ab}]
	return []


## K-977: Todesklage der Todesfee [Exe: Regeln::Kampf_Aktionen Fall 0x13c -> Konst::f_00d61830, Felder Kampf::f_00b7be30,
## Stapel Kampf::f_00b88980; R135; Zielwahl unbestätigt]: jeder lebende Stapel beider Seiten im Abstand 1..Reichweite
## (Chebyshev der Felder), außer Untoten und Maschinen; Schaden ⌊(Konst − Moral_Ziel[±5]) · Koeff · Zahl⌋ (float32 zur Null)
## / Teiler^(Abstand − 1), abgeschnitten [Schadensformel bestätigt: Emulation (r135_todesklage, R-993)].
## Ohne Einsatzgrenze, kein Mana. Ob Magieschutz/Immunität den Betrag senkt, ist offen.
func _todesklage(s: Stapel, w: Dictionary, ab: String) -> Array:
	var opfer: Array = []
	for o in stapel:
		if o == s or not o.lebt or o.anzahl <= 0 or o.ist_maschine: continue
		if o.hat("ABILITY_UNDEAD") or o.hat("ABILITY_MECHANICAL"): continue
		var d := abstand(s, o)
		if d < 1 or d > int(w.get("radius", 3)): continue
		var mor := clampi(moral_von(o), -5, 5)
		# R135: roh = trunc(f32(f32(N) · f32((Konst − M) · Koeff))) -- float32 zur Null; vorher double, ab
		# (10 − M)·2·N >= 2^24 lag der Port 1-2 höher. Die Teilung bleibt double (divsd, cvttsd2si): zur Null
		# abgeschnitten ist sie gleich, weil Argument^(d−1) = 2^k für d >= 1 exakt teilt (d = 0 schließt die Zielwahl aus).
		# [Exe: Konst::f_00d61830; bestätigt: Emulation (r135_todesklage, R-993)]
		var roh := F.trunc_i(F.mul(F.r(float(s.anzahl)),
			F.mul(float(w.get("konst", 10.0)) - float(mor), F.naechst(float(w.get("koeff", 1.0))))))
		var dmg := int(float(roh) / pow(Rules_Faehigkeiten.TODESKLAGE_TEILER, float(d - 1)))
		if dmg <= 0: continue
		opfer.append({"stapel": o, "schaden": dmg, "getoetet": schaden_anwenden(o, dmg)})
	if opfer.is_empty(): return []
	return [{"art": "flaechenschaden", "opfer": opfer, "name": ab}]


## Der Achterring um ein Feld -- acht Nachbarn, das Feld selbst bleibt frei.
## [Exe: R33, Kampf::f_00b7be30, Versatztabelle bei 0x010910e8; bestaetigt: Emulation (r33_flaechenzauber_felder, 3336 Faelle, R-993)]
func _ring_um(mitte: Vector2i) -> Array:
	var out := []
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			if dx == 0 and dy == 0: continue
			var c := mitte + Vector2i(dx, dy)
			if im_feld(c): out.append(c)
	return out


## Das erste freie Feld im Umkreis. Dieselbe Suche steht wortgleich in `phantom_erzeugen`
## und in `gating` -- die beiden bleiben unberührt (fremder Auftrag), hier steht sie einmal.
func _freier_platz_um(mitte: Vector2i, groesse: int, radius: int = 3):
	for r in range(1, radius + 1):
		for dx in range(-r, r + 1):
			for dy in range(-r, r + 1):
				var c: Vector2i = mitte + Vector2i(dx, dy)
				if not versperrt(c, groesse, null): return c
	return null


const GLUECKSRAD_EFFEKT := "LuckGambler"


## K-994: Kraftübertragung -- min(Zauberkraft des Stapels, Wissen des Helden) [Exe: Kampf_Aktionen 0x14d, Konst::f_00b7e880; Minimum bestätigt: Emulation (r121_gluecksrad, 507 Fälle, R-993)]
func kraftzufuhr_menge(s: Stapel) -> int:
	var h = held_von(s)
	if h == null: return 0
	var wissen := int(Rules_Modifiers.hero_effective(h).get("knowledge", 0))
	return mini(kreaturzauberkraft(s.anzahl, int(s.daten.get("WeeklyGrowth", 1))), wissen)


## K-994: die Zauberkraft, die der Held gerade übertragen bekommt -- 0, sobald der Druide gefallen ist [Exe: f_00b578a0].
## S-670 + K-994: was die Zauberkraft des Helden im Kampf dazubekommt -- Kraftübertragung und der Gral der Stadt.
func held_zusatzkraft(seite: int) -> int:
	return kraftzufuhr_wert(seite) + int(Dictionary(seiten_bonus.get(seite, {})).get("held_zauberkraft", 0))


func kraftzufuhr_wert(seite: int) -> int:
	var k: Dictionary = kraftzufuhr.get(seite, {})
	if k.is_empty(): return 0
	var q = k.get("stapel")
	if q == null or not q.lebt or q.anzahl <= 0: return 0
	return int(k.get("wert", 0))


## Zauberkraft, mit der eine Kreatur ihre Fähigkeit wirkt: die des eigenen Helden.
## Ohne Helden bleibt 0 -- dann wirkt nur der Grundwert der Fähigkeit.
func _zauberkraft(s: Stapel) -> int:
	var h = held_von(s)
	return Rules_Held.von(h).spellpower if h != null else 0


## Einen Sturzangriff landen lassen. Liefert {notiz, gelandet, feld, opfer, schaden, getoetet, zug_verbraucht, kein_platz,
## name} für die Szene (K-963).
## Königsgreif (ABILITY_BATTLE_DIVE, K-963) wie im Original [Exe: Kampf_Aktionen Fall 0x9b ab 0xb783b9; unbestätigt]:
## getroffen wird der Stapel, der beim Einschlag das Zielfeld deckt -- beider Seiten, ohne Seitenprüfung [Exe:
## Kampf::f_00b88890]; ×2 fest im Code [Exe: Schaden_AngriffVerteidigung 0x00bc99f0], keine Vergeltung [Exe:
## VergeltungPruefen 0x00bca9b0, R4; bestätigt: Emulation (r4_vergeltung, R-993)]. Gelandet wird **zufällig** nahe dem Zielfeld (`_sturz_landeplatz`), danach ist der
## Zug verbraucht. Ohne Landeplatz bleibt er oben, Zeitleiste 0,5 [Exe: 0xb783c8 ff., SetATB(0,5)].
## Der Sturzflug des Schlachtgreifs (Pack Dive) bleibt beim bisherigen Weg (Zielfeld oder daneben, danach handelt er).
func _tauchgang_landen(s: Stapel, rng: RandomNumberGenerator) -> Dictionary:
	var t: Dictionary = s.tauchgang
	if str(t.get("name", "")) == "ABILITY_BATTLE_DIVE": return _sturzangriff_landen(s, t, rng)
	s.tauchgang = {}
	var feld: Vector2i = t.get("feld", s.feld)
	var opfer = besetzt.get(feld)
	# K-490: geprüft wird der ganze Fußabdruck, nicht nur das Ankerfeld -- ein großer Greif belegte sonst Zellen eines
	# anderen Stapels mit, und sein nächstes `freigeben` löschte sie: zwei Stapel auf einem Feld. Auch das alte Feld
	# ist kein sicherer Rückfall; es wurde beim Abflug frei und kann längst besetzt sein.
	var platz = feld if not versperrt(feld, s.groesse, s) else _freier_platz_um(feld, s.groesse)
	if platz == null and not versperrt(s.feld, s.groesse, s): platz = s.feld
	if platz == null: platz = _freier_platz_um(s.feld, s.groesse, maxi(spalten, zeilen))
	if platz == null:
		s.tauchgang = t                           # kein Landeplatz auf dem ganzen Feld: er bleibt einen Zug länger oben
		return {"notiz": "%s findet keinen Landeplatz" % s.name_de, "gelandet": false, "kein_platz": true, "name": str(t.get("name", ""))}
	s.feld = platz
	s.start_feld = platz
	belegen(s)
	if opfer == null or not opfer.lebt or opfer == s:
		return {"notiz": "%s landet ohne Ziel" % s.name_de, "gelandet": true, "feld": platz, "name": str(t.get("name", ""))}
	var tot := schlagen(s, opfer, false, rng, false, float(t.get("mult", 1.0)))
	return {"notiz": "%s schlägt aus dem Sturzflug ein" % s.name_de, "gelandet": true, "feld": platz, "opfer": opfer,
		"schaden": int(letzter_schlag.get("schaden", 0)), "getoetet": tot, "name": str(t.get("name", ""))}


## K-963: Sturzangriff des Königsgreifs -- Einschlag und Landung wie im Original (siehe `_tauchgang_landen`).
func _sturzangriff_landen(s: Stapel, t: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var ziel: Vector2i = t.get("feld", s.feld)
	var opfer = besetzt.get(ziel)                 # wer das Zielfeld beim Einschlag deckt, egal welcher Seite
	var platz = _sturz_landeplatz(s, ziel, rng)
	if platz == null:
		return {"notiz": "%s findet keinen Landeplatz und bleibt in der Luft" % s.name_de, "gelandet": false,
			"kein_platz": true, "zug_verbraucht": true, "name": "ABILITY_BATTLE_DIVE"}
	s.tauchgang = {}
	s.feld = platz
	s.start_feld = platz
	belegen(s)
	var aus := {"gelandet": true, "feld": platz, "ziel": ziel, "zug_verbraucht": true, "name": "ABILITY_BATTLE_DIVE"}
	if opfer == null or not opfer.lebt or opfer == s:
		aus["notiz"] = "%s stürzt ins Leere und landet" % s.name_de
		return aus
	var tot := schlagen(s, opfer, false, rng, false, float(t.get("mult", 2.0)))
	aus["opfer"] = opfer
	aus["schaden"] = int(letzter_schlag.get("schaden", 0))
	aus["getoetet"] = tot
	aus["notiz"] = "%s schlägt aus dem Sturzangriff ein" % s.name_de
	return aus


## K-963: Landeplatz nach dem Sturzangriff [Exe: Kampf::f_00b80370, aufgerufen aus Fall 0x9b bei 0xb78466; unbestätigt]:
## Radius r beginnt bei der aktuellen Geschwindigkeit des Greifen (Konst::f_00b6cdb0 -- 0 bei Wurzeln, mit Wirkungen) und
## wächst um 1, bis es Kandidaten gibt (höchstens max(Spalten, Zeilen)²). Kandidat ist jedes Ankerfeld, auf dem der
## ganze Greif Platz hat (Hindernisse und beide Armeen, der Greif selbst belegt in der Luft nichts -- sein altes Feld ist
## frei) und dessen quadrierter Abstand zum Zielfeld ≤ r² ist; gezogen wird einer gleichverteilt (Rand(0, n−1)), hier über
## den Kampfzufall, damit Wiederholungen gleich laufen. Das Original zählt die Zellen x außen, y innen ab -- dieselbe Folge.
## null, wenn das ganze Feld voll ist.
func _sturz_landeplatz(s: Stapel, ziel: Vector2i, rng: RandomNumberGenerator):
	var grenze := maxi(spalten, zeilen)
	grenze *= grenze
	var r := maxi(s.eff_tempo(), 0)
	while r < grenze:
		var kandidaten: Array = []
		for x in range(spalten):
			for y in range(zeilen):
				var c := Vector2i(x, y)
				var d := c - ziel
				if d.x * d.x + d.y * d.y > r * r: continue
				if versperrt(c, s.groesse, s): continue
				kandidaten.append(c)
		if not kandidaten.is_empty():
			return kandidaten[rng.randi_range(0, kandidaten.size() - 1)] if rng != null else kandidaten[0]
		r += 1
	return null


## Ein gerufener Stapel neben dem Rufer -- wie die Herbeirufung (K-060): er zählt nicht für
## den Sieg und verschwindet nach dem Kampf.
func _gerufener_stapel(rufer: Stapel, key: String, d: Dictionary, anzahl: int, feld: Vector2i) -> Stapel:
	var neu := Stapel.new()
	neu.id = "%s_ruf%d" % [rufer.id, stapel.size()]
	neu.key = key
	neu.daten = d
	neu.name_de = str(d.get("_name", key))
	neu.fraktion = str(d.get("_faction", rufer.fraktion))
	neu.seite = rufer.seite
	neu.anzahl = anzahl
	neu.start_anzahl = anzahl
	neu.tp_je = maxi(1, int(d.get("Health", 1)))
	neu.tp_spitze = neu.tp_je
	neu.groesse = maxi(1, int(d.get("CombatSize", 1)))
	neu.feld = feld
	neu.start_feld = feld
	neu.schuss = int(d.get("Shots", 0))
	neu.faehigkeiten = (d.get("Abilities") as Array).duplicate() if d.get("Abilities") is Array else []   # K-610
	neu.gerufen = true
	neu.herkunft = rufer.herkunft
	neu.anfuehrer = rufer.anfuehrer
	neu.anfuehrer_eff = rufer.anfuehrer_eff
	neu.ohne_anfuehrer = rufer.ohne_anfuehrer
	neu.basis_moral = rufer.basis_moral
	if atb != null:
		var ini := float(d.get("Initiative", 10))
		if woche != "": ini *= Rules_Weeks.initiative_mult(woche, neu.fraktion)
		neu.comb = atb.add_combatant(neu.id, ini, neu.seite, neu.basis_moral, false,
			rufer.comb != null and rufer.comb.morale_immune)
	aufnehmen(neu)
	return neu


## Gilt dieser Stapel als mechanisch? Golems, Gargoylen und Kriegsmaschinen -- Reparieren und
## Sabotage fragen danach (§8.4).
func _ist_mechanisch(o: Stapel) -> bool:
	return o.ist_maschine or o.hat("ABILITY_MECHANICAL")


## Die neun Felder um ein Zielfeld -- Zielfeld **plus** Achterring [Exe: R33].
func _drei_mal_drei(mitte: Vector2i) -> Array:
	var out := [mitte] if im_feld(mitte) else []
	out.append_array(_ring_um(mitte))
	return out


## --- K-120/K-770: Kampfhindernisse nach der Würfelregel des Originals -------------------------------------------------
## Normale Hindernisgruppen tragen `FixedObstacles: false` [Daten: ArenaObstaclesGroup]; dann würfelt das Original
## [Exe: FUN_00dcc830 0x00dcc830, unbestätigt]: FUN_00dcd640 setzt die Parameter, danach bis zu 10 Durchläufe aus
## FUN_00dcdce0 (würfeln) und FUN_00dcd2b0 (Wegprüfung), bis ein Satz besteht; nach 10 Fehlschlägen bleibt das Feld frei.
## Größenklasse des Kampfs: CCombat +0xa4 (vslot16); vslot17 liefert daraus das Feld [Exe: 0x00baf040, Sprungtabelle
## 0xbaf0bc]: 1 = 7×7, 2 = 12×14, 3 = 14×14, 4 = 12×10 -- das normale Feld ist Klasse 4. Das Hindernisgitter hat in
## Kampfrichtung zwei, quer dazu eine Randlinie je Seite (Breite + 4, Höhe + 2).
const HINDERNIS_VERSUCHE := 10                 # [Exe: FUN_00dcc830, Schleife „10 < i“]
const HINDERNIS_NORMALFELD := 4
## Klasse 4 nimmt die Konstanten aus DefaultStats [Daten: RPGStats/combat/Obstacles; Exe: Konst::f_00dcd9a0 liest
## +0x7e0..+0x7fc, Namen über xdb_offsets]: Art rand(3) -- klein (Vorlagen unter 3 Feldern) 0..6, groß (ab 3 Feldern)
## 1..2, gemischt (alle) 1..4 -- und FreeLines 2. ObstaclesMaxArea (21) liest kein Code [Exe: kein Leser von +0x7f8].
const HINDERNIS_ARTEN := {"klein": [0, 6], "gross": [1, 2], "gemischt": [1, 4]}
const HINDERNIS_FREIE_LINIEN := 2
## Anker in Kampfrichtung x 4..B-5 des Gitters = Spalten 2 .. Spalten-3 des Felds; die zwei Aufstellspalten je Seite
## bleiben frei [Exe: FUN_00dcdce0, FUN_00dcd2b0].
const HINDERNIS_RAND := 2


## Flächengrenze: Summe der blockierten Felder aller Hindernisse, (B-4)*(H-2)/4 des Gitters = ein Viertel des Felds
## [Exe: FUN_00dcd640] -- 30 beim Normalfeld.
static func hindernis_flaeche(spalten: int, reihen: int) -> int:
	return int((spalten * reihen) / 4)


## Plan eines Durchlaufs: {anzahl, art, freie_reihen}. Klasse 4 [Exe: Konst::f_00dcd9a0]: Art und Anzahl aus den
## Konstanten, eine Gasse aus FreeLines benachbarten Reihen an zufälliger Stelle (Gitterlinie rand(1, H-n-1)).
## Klassen 1..3 [Exe: FUN_00dcd640/00dcd850]: Anzahl rand(1,3) bzw. 2*rand(1,3)+1 aus allen Vorlagen, frei sind die
## zwei Randreihen je Seite.
static func hindernis_plan(rng: RandomNumberGenerator, reihen: int, klasse: int = HINDERNIS_NORMALFELD) -> Dictionary:
	if klasse == HINDERNIS_NORMALFELD:
		var art: String = ["klein", "gross", "gemischt"][rng.randi_range(0, 2)]
		var mm: Array = HINDERNIS_ARTEN[art]
		var n := clampi(mini(HINDERNIS_FREIE_LINIEN, reihen - 2), 0, reihen)
		var frei := []
		if n > 0:
			var start := rng.randi_range(1, reihen + 2 - n - 1) - 1          # Gitterlinie -> Feldreihe
			for k in range(n): frei.append(start + k)
		return {"anzahl": rng.randi_range(int(mm[0]), int(mm[1])), "art": art, "freie_reihen": frei}
	var anzahl := rng.randi_range(1, 3) if klasse == 1 else 2 * rng.randi_range(1, 3) + 1
	return {"anzahl": anzahl, "art": "gemischt", "freie_reihen": [0, 1, reihen - 2, reihen - 1]}


## Die Vorlagen einer Art: klein = unter 3 blockierten Feldern, groß = ab 3, gemischt = alle [Exe: Konst::f_00dcd9a0].
## Hat die Gruppe keine passende, nimmt das Original alle [Exe; die Anzahl dafür ist nicht gelesen -- Annahme: bleibt].
static func hindernis_vorlagen(vorlagen: Array, art: String) -> Array:
	var out := []
	for i in range(vorlagen.size()):
		var n := (vorlagen[i].get("blocked", []) as Array).size()
		if art == "gemischt" or (art == "klein" and n < 3) or (art == "gross" and n > 2): out.append(i)
	if out.is_empty(): out = range(vorlagen.size())
	return out


## Felder eines Hindernisses: Vorlagenfelder (`blocked`, Versatz zum Anker) um `drehung` Viertel gedreht. Eine
## Vierteldrehung bildet (dx, dy) auf (-dy, dx) ab -- im Darsteller +90° um die Hochachse (Spalten = +x, Reihen = -z).
static func hindernis_felder(vorlage: Dictionary, anker: Vector2i, drehung: int) -> Array:
	var out := []
	for b in vorlage.get("blocked", []):
		var d := Vector2i(int(b[0]), int(b[1]))
		for i in range(posmod(drehung, 4)): d = Vector2i(-d.y, d.x)
		var c := anker + d
		if not out.has(c): out.append(c)      # Duplikate in den Daten
	return out


## Ein Satz Hindernisse: [{vorlage: Index, anker, drehung (Viertel), felder}], [] wenn nach HINDERNIS_VERSUCHE
## Durchläufen keiner besteht. Je Hindernis [Exe: FUN_00dcdce0]: Vorlage zufällig aus den übrigen der Art; passt ihre
## Fläche nicht mehr unter die Grenze, fällt sie für dieses Hindernis heraus und es wird neu gezogen. Drehung
## rand(0,4) Viertel (0 und 4 fallen zusammen, 0° also doppelt so oft). Anker gleichverteilt im Ankerbereich.
## Ein Satz besteht, wenn alle Felder im Feld und außerhalb der Aufstellspalten liegen, keine freie Reihe treffen,
## sich nicht überschneiden und der Weg frei bleibt (hindernis_weg_frei).
static func hindernisse_wuerfeln(vorlagen: Array, rng: RandomNumberGenerator, spalten: int, reihen: int,
		klasse: int = HINDERNIS_NORMALFELD) -> Array:
	if vorlagen.is_empty(): return []
	var grenze := hindernis_flaeche(spalten, reihen)
	for versuch in range(HINDERNIS_VERSUCHE):
		var plan := hindernis_plan(rng, reihen, klasse)
		var art_vorlagen := hindernis_vorlagen(vorlagen, str(plan.art))
		var flaeche := 0
		var satz := []
		var belegt := {}
		var gut := true
		for n in range(int(plan.anzahl)):
			var uebrig := art_vorlagen.duplicate()
			var wahl := -1
			while not uebrig.is_empty():
				var i: int = uebrig[rng.randi_range(0, uebrig.size() - 1)] if uebrig.size() > 1 else uebrig[0]
				if flaeche + (vorlagen[i].get("blocked", []) as Array).size() <= grenze:
					wahl = i
					break
				uebrig.erase(i)
			if wahl < 0: break                      # keine Vorlage passt mehr unter die Grenze
			var drehung := rng.randi_range(0, 4) % 4
			var anker := Vector2i(rng.randi_range(HINDERNIS_RAND, spalten - 1 - HINDERNIS_RAND), rng.randi_range(0, reihen - 1))
			var felder := hindernis_felder(vorlagen[wahl], anker, drehung)
			for c in felder:
				if c.x < HINDERNIS_RAND or c.x > spalten - 1 - HINDERNIS_RAND or c.y < 0 or c.y >= reihen \
						or belegt.has(c) or (plan.freie_reihen as Array).has(c.y):
					gut = false
			if not gut: break
			for c in felder: belegt[c] = true
			flaeche += (vorlagen[wahl].get("blocked", []) as Array).size()
			satz.append({"vorlage": wahl, "anker": anker, "drehung": drehung, "felder": felder})
		if gut and hindernis_weg_frei(belegt, spalten, reihen): return satz
	return []


## Wegprüfung [Exe: FUN_00dcd2b0 über die Wegsuche des Kampfs, unbestätigt]: Im Ankerbereich darf kein Feld frei und
## zugleich unerreichbar sein. Der Port prüft: Jedes freie Feld ist von der linken Aufstellspalte aus erreichbar
## (Achternachbarschaft wie die Bewegung) -- kein eingeschlossenes Feld, keine Sperre quer über das Feld [Annahme].
static func hindernis_weg_frei(belegt: Dictionary, spalten: int, reihen: int) -> bool:
	var frei := 0
	for x in range(spalten):
		for y in range(reihen):
			if not belegt.has(Vector2i(x, y)): frei += 1
	var offen := []
	var gesehen := {}
	for y in range(reihen):
		var c := Vector2i(0, y)
		if not belegt.has(c):
			offen.append(c); gesehen[c] = true
	while not offen.is_empty():
		var c: Vector2i = offen.pop_back()
		for dx in [-1, 0, 1]:
			for dy in [-1, 0, 1]:
				var n := c + Vector2i(dx, dy)
				if n.x < 0 or n.y < 0 or n.x >= spalten or n.y >= reihen or gesehen.has(n) or belegt.has(n): continue
				gesehen[n] = true
				offen.append(n)
	return gesehen.size() == frei
