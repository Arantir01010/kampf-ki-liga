## Rules_Flucht – Flucht, Kapitulation und was der Sieger davon hat (A-060).
##
## Ein Kampf endet nicht nur durch Vernichtung. Der Angreifer kann **fliehen**
## (kostenlos, Armee verloren, Held in die Taverne) oder **kapitulieren** (nur
## gegen einen Spielerhelden: Lösegeld an den Gegner, die Restarmee bleibt beim
## Helden, der ebenfalls in die Taverne geht). Die Beute des Siegers richtet sich
## nach dem Ausgang: Artefakte und die 500 Erfahrung für einen geschlagenen Helden
## gibt es nur bei einer echten Niederlage.
##
## Quellen: `docs/mechanik/10_kampf.md` §11 [offiziell], `00_kompendium.md` §2.5/§2.10
## (S. 22–23), Fan-Handbuch S. 297 (Erfahrung). Das Lösegeld ist im Original
## nicht belegt — hier wie in Heroes III die Anwerbekosten der verbleibenden
## Kreaturen **[Annahme]**.
class_name Rules_Flucht
extends RefCounted

## Die vier Ausgänge eines Kampfes aus Sicht des Angreifers.
const SIEG := "sieg"
const NIEDERLAGE := "niederlage"
const FLUCHT := "flucht"
const KAPITULATION := "kapitulation"
## R-985: Entlassen im Heldenfenster -- kein Kampfausgang, aber derselbe Weg wie die Niederlage: der Held scheidet aus
## und geht in den Pool der Partie (Rules_Heldenpool) [Fan-Messung 12.10.2026: Laszlo nach dem Entlassen in keiner
## eigenen Taverne; Exe: CRemoveObjectCmd::vslot7 0x00b29400 -> CPlayer::vslot82 (Niederlage-Weg); Deutung].
const ENTLASSEN := "entlassen"
const AUSGAENGE := [SIEG, NIEDERLAGE, FLUCHT, KAPITULATION]

## "Fesseln des letzten Mannes": hindert Träger **und** Gegner am Rückzug
## [Daten: artifacts.json, Fan-Handbuch].
const FESSELN := "SHACKLES_OF_WAR"
## Diplomatie senkt das Lösegeld — die Hälfte, wie der H3-Rabatt in 10_kampf §11
## angenommen wird **[Annahme]**.
const DIPLOMATIE := "HERO_SKILL_DIPLOMACY"
const DIPLOMATIE_RABATT := 0.5


static func gefesselt(hero) -> bool:
	return hero != null and Rules_Artifacts.equipped(hero).has(FESSELN)


## R-955: Ohne eigene Stadt mit Taverne kann ein Held weder fliehen noch kapitulieren -- er hätte keinen Ort, an dem er
## wieder angeworben würde. Im Original beobachtet, nachdem die einzige Stadt verloren war (I-400, 08.10.2026)
## [Fan-Messung: Erbschaft 08.10.2026]; Wortlaut [Daten: texts/UI/CombatScreen-Heavy/CANT_RETREAT_NO_TOWNS.txt
## „Rückzug nicht möglich. Keine Stadt mit Taverne.“]. Dass die Sperre vor den Fesseln geprüft wird und auch für
## KI-Helden gilt, ist **[Annahme]** (I-925).
const KEINE_TAVERNE := "Keine Stadt mit Taverne"
const MELDUNG_KEINE_TAVERNE := "Rückzug nicht möglich. Keine Stadt mit Taverne."


## Darf dieser Held vor diesem Gegner fliehen? "" = ja, sonst der Grund. `hat_taverne` = besitzt sein Spieler eine
## Stadt mit Taverne (R-955); ohne Angabe (Duell, Probe) gilt ja.
static func flucht_grund(hero, gegner_hero, hat_taverne: bool = true) -> String:
	if not hat_taverne: return KEINE_TAVERNE
	if gefesselt(hero) or gefesselt(gegner_hero): return "Die Fesseln des letzten Mannes lassen keinen Rückzug zu"
	return ""


## Darf er kapitulieren? Nur gegen einen Spielerhelden — nicht gegen Neutrale
## oder Gebäudewächter (10_kampf §11).
static func kapitulation_grund(hero, gegner_hero, hat_taverne: bool = true) -> String:
	if gegner_hero == null: return "Kapitulation nur gegen einen Helden"
	return flucht_grund(hero, gegner_hero, hat_taverne)


## R-955: Besitzt einer dieser Stadtzustände (Rules_Town) eine Taverne? Völker ohne Tavernengebäude zählen wie mit
## (Rules_Town.has_tavern).
static func taverne_in(staedte: Array) -> bool:
	for t in staedte:
		if t != null and t.has_tavern(): return true
	return false


## Lösegeld für die verbleibende Armee: die **Hälfte** der Anwerbekosten in Gold je Kreatur, abgerundet
## [Fan-Messung R-985, 12.10.2026: „Freies Geleit für Eure Truppen kostet 75 Goldstücke“ bei 10 Bauern (15 Gold),
## 680 bei 16 Fußsoldaten (85 Gold)]; mit Diplomatie noch einmal die Hälfte **[Annahme]**. `armee` = [{key, count}].
static func loesegeld(armee: Array, creatures: Dictionary, hero = null) -> int:
	var summe := 0
	for s in armee:
		var kosten: Dictionary = creatures.get(Rules_Armeestapel.von(s).key, {}).get("Cost", {})
		summe += int(kosten.get("Gold", 0)) * maxi(0, Rules_Armeestapel.von(s).count)
	summe = int(summe / 2)
	if hero != null and Rules_Skills.has_perk(hero, DIPLOMATIE):
		summe = int(floor(float(summe) * (1.0 - DIPLOMATIE_RABATT)))
	return summe


## Was der Sieger vom Geschlagenen bekommt: alle Artefakte — aber nur bei einer
## echten Niederlage (10_kampf §11: "nicht bei Flucht/Kapitulation").
static func beute(ausgang: String, geschlagener) -> Array:
	if ausgang != NIEDERLAGE: return []
	return Rules_Artifacts.beute(geschlagener)


## Zusatz-Erfahrung des Siegers für einen geschlagenen Helden [Fan-Handbuch S. 297]:
## 500, nicht bei Flucht oder Kapitulation.
static func helden_erfahrung(ausgang: String) -> int:
	return Rules_Experience.XP_DEFEATED_HERO if ausgang == NIEDERLAGE else 0


## Dem Geschlagenen alles abnehmen, was der Sieger erbeutet hat: Angelegtes und
## Rucksack leeren. Liefert die Kennungen. Nach Flucht und Kapitulation behält er
## sie — dann ist hier nichts zu tun.
static func entkleiden(hero) -> Array:
	if hero == null: return []
	var weg := Rules_Artifacts.beute(hero)
	Rules_Held.von(hero).artifacts = {}
	Rules_Held.von(hero).backpack = []
	return weg


## Was der geflohene oder kapitulierende Held mit in die Taverne nimmt.
## Kapitulation: die Überlebenden. Niederlage: nichts. Flucht: **eine Kreatur der Stufe 1 seiner Fraktion** – im Original
## stand Dougal (Ritter) nach der Flucht noch am selben Tag in der Taverne, mit 1 Bauer [Fan-Messung: Hotseat Erbschaft
## 21.09.2026, I-430] (S-400). Die Fraktion kommt aus der Heldenklasse (Rules_Hero.faction_of), die Kreatur ist ihre
## Grundform der Stufe 1 [Daten: creatures.json]; ohne Held bleibt es bei nichts.
const FLUCHT_RUECKKEHR := {"Haven": "Haven/Peasant", "Preserve": "Preserve/Pixie", "Academy": "Academy/Gremlin",
	"Dungeon": "Dungeon/Scout", "Necropolis": "Necropolis/Skeleton", "Inferno": "Inferno/Familiar",
	"Dwarf": "Dwarf/Defender", "Orcs": "Orcs/Goblin1"}

static func armee_danach(ausgang: String, ueberlebende: Array, held = null) -> Array:
	if ausgang == KAPITULATION: return ueberlebende.duplicate(true)
	if ausgang == FLUCHT and held is Dictionary: return rueckkehr_armee(Rules_Hero.faction_of(held))
	return []


## R-985: Eine Kreatur der Stufe 1 dieser Fraktion -- die Armee eines Geflohenen in der Taverne und eines Helden, der
## an einem gewöhnlichen Tag in ein leeres Tavernenangebot nachrückt [Fan-Messung 12.10.2026: Ellaine nach der Flucht
## 1 Bauer, Deirdre als Nachrückerin am Tag 2 mit einem Skelett; der Wochenwurf dagegen bringt die Startarmee].
## Unbekannte Fraktion: nichts.
static func rueckkehr_armee(fraktion: String) -> Array:
	var key := str(FLUCHT_RUECKKEHR.get(fraktion, ""))
	return [{"key": key, "count": 1}] if key != "" else []


static func name_de(ausgang: String) -> String:
	match ausgang:
		SIEG: return "Sieg"
		NIEDERLAGE: return "Niederlage"
		FLUCHT: return "Flucht"
		KAPITULATION: return "Kapitulation"
		ENTLASSEN: return "Entlassen"
	return ausgang
