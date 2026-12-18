## Rules_Statistik – Missionsstatistik eines Spielers für die Ergebnistafel am Spielende (U-280), reine Logik (INV-2).
##
## Das Original zeigt am Ende einer Partie das Fenster `MissionResults`: Sieg- oder Niederlagenbild, Beschreibung,
## Helden und Städte des Spielers und eine Liste von Statistiken – **keine Punktzahl** (die gehört zur Ehrentafel
## `HallOfFame`). Welche Zeilen es gibt, sagen die Texte des Fensters **[Daten: Text/UI/MissionResults/*.txt]**:
## Missionszeit (Monate, Wochen, Tage), Kämpfe (Anzahl, gewonnen, verloren), Helden (getötet, verloren), Städte
## (erobert, verloren), Kreaturen, feindliche Kreaturen, Artefakte und Rohstoffe (je „am Ende“ und „gesamt“).
##
## Gezählt wird je Spieler in einem Wörterbuch, das in `Rules_Spieler.statistik` liegt und mit ihm gesichert wird
## (INV-8). „Gesamt“ sind Zähler, die das Spiel fortschreibt; „am Ende“ rechnet der Aufrufer aus dem Bestand beim
## Spielende (`scripts/partie.gd`, `statistik_am_ende`). Was das Original je Zeile zählt, steht im Protokollierer der
## Mission **[Exe: NWorld::CMissionResultsLogger 0xc91d10, R100]**, bestätigt am Original (U-690: Sieg und Niederlage
## auf „Die Kunst der Strategie“, 25.09.2026):
##   kreaturen_gesamt   Bestand beim Kartenstart (`start`) plus jeder Zugang: Anwerben, Beitritt, Armee eines neuen
##                      Helden (bestätigt: 23 = die Startarmee ohne Zugang, 37 im zweiten Lauf)
##   feindliche Kreaturen  keine eigene Zählung: „gesamt“ und „am Ende“ sind die Werte der gegnerischen Spieler
##                      (Neutrale und Getötete zählen nicht; bestätigt: 32 nach fünf erschlagenen Bauern)
##   artefakte_gesamt   Bestand beim Start plus jedes aufgenommene Artefakt (bestätigt: 1 = das Startartefakt)
##   rohstoffe_gesamt   Startkasse plus jeder reine Zugang; ein Wechsel mit Abgang zählt gar nicht, Ausgaben mindern
##                      nichts (bestätigt: 30 000 Start, 500 ausgegeben → „gesamt“ 30 000, „am Ende“ 29 500)
##   helden_verloren    im Kampf geschlagene Helden (Flucht und Kapitulation zählen nicht, Entlassen nicht) [Annahme]
class_name Rules_Statistik
extends RefCounted

const F := preload("res://rules/f32.gd")   ## float32 wie das Original, Rundung zur Null (R-998)
const ZAEHLER := ["kaempfe", "kaempfe_gewonnen", "kaempfe_verloren", "helden_getoetet", "helden_verloren",
	"staedte_erobert", "staedte_verloren", "kreaturen_gesamt", "artefakte_gesamt"]
const ROHSTOFFE := ["wood", "ore", "mercury", "crystal", "sulfur", "gem", "gold"]
const TAGE_JE_WOCHE := 7
const WOCHEN_JE_MONAT := 4

## Titel und Beschreibung der Tafel **[Daten: UI/AdventureScreen-heavy/MissionEndWin.txt, MissionEndLoose.txt;
## texts.pak Text/Interface/WinLoose/DefaultVictoryMessage, DefaultDefeatMessage]**. Die Beschreibung ist die
## Sieg- bzw. Niederlagennachricht der Karte, ohne eine solche der Standardtext **[Exe: R100]**, bestätigt (U-690).
const TITEL_SIEG := "Mission erfüllt"
const TITEL_NIEDERLAGE := "Mission gescheitert"
const TEXT_SIEG := "Glückwunsch! <br> Ihr habt Eure Mission erfüllt!"
const TEXT_NIEDERLAGE := "Schade! <br> Eure Mission ist gescheitert!"

## Zeilentexte des Originals [Daten: Text/UI/MissionResults/<id>.txt], in der Reihenfolge dieser Liste (bestätigt am
## Original, U-690: die Rohstoffe stehen gleich hinter der Missionszeit). `<value=count>` füllt `zeilen()`.
const TEXTE := {
	"mission_time": "[Text]",
	"battles_take_part": "<body>Anzahl der Kämpfe: <value_value><value=count>",
	"battles_win": "<body>Gewonnene Kämpfe: <value_value><value=count>",
	"battles_loose": "<body>Verlorene Kämpfe: <value_value><value=count>",
	"heroes_kill": "<body>Getötete Helden: <value_value><value=count>",
	"heroes_lost": "<body>Verlorene Helden: <value_value><value=count>",
	"towns_occupy": "<body>Eroberte Städte: <value_value><value=count>",
	"towns_lost": "<body>Verlorene Städte: <value_value><value=count>",
	"creatures_at_end": "<body>Gesammelte Kreaturen - am Ende: <value_value><value=count>",
	"creatures_during": "<body>Gesammelte Kreaturen - gesamt: <value_value><value=count>",
	"enemy_creatures_at_end": "<body>Feindliche Kreaturen - am Ende: <value_value><value=count>",
	"enemy_creatures_during": "<body>Feindliche Kreaturen - gesamt: <value_value><value=count>",
	"artefacts_at_end": "<body> Gesammelte Artefakte - am Ende: <value_value><value=count>",
	"artefacts_during": "<body> Gesammelte Artefakte - gesamt: <value_value><value=count>",
	"resurces_at_end": "<body>Gesammelte Rohstoffe - am Ende",
	"resources_during": "<body>Gesammelte Rohstoffe - gesamt",
}
const REIHENFOLGE := ["mission_time", "resurces_at_end", "resources_during", "battles_take_part", "battles_win",
	"battles_loose", "heroes_kill", "heroes_lost", "towns_occupy", "towns_lost", "creatures_at_end", "creatures_during",
	"enemy_creatures_at_end", "enemy_creatures_during", "artefacts_at_end", "artefacts_during"]
## Welcher Zähler bzw. Endwert hinter welcher Zeile steht. Die feindlichen Kreaturen liefert der Aufrufer aus den
## Statistiken der Gegner (`ende.feind_kreaturen`, `ende.feind_kreaturen_gesamt`).
const QUELLE := {"battles_take_part": "kaempfe", "battles_win": "kaempfe_gewonnen", "battles_loose": "kaempfe_verloren",
	"heroes_kill": "helden_getoetet", "heroes_lost": "helden_verloren", "towns_occupy": "staedte_erobert",
	"towns_lost": "staedte_verloren", "creatures_during": "kreaturen_gesamt",
	"enemy_creatures_during": "ende:feind_kreaturen_gesamt", "artefacts_during": "artefakte_gesamt",
	"creatures_at_end": "ende:kreaturen", "enemy_creatures_at_end": "ende:feind_kreaturen",
	"artefacts_at_end": "ende:artefakte"}


## Leere Statistik: alle Zähler 0, Rohstoffzugänge je Sorte 0.
static func neu() -> Dictionary:
	var s := {}
	for z in ZAEHLER: s[z] = 0
	var r := {}
	for k in ROHSTOFFE: r[k] = 0
	s["rohstoffe_gesamt"] = r
	return s


## Eine geladene oder fremde Statistik auf den vollen Satz bringen (ältere Spielstände kennen sie nicht).
static func ergaenzt(s) -> Dictionary:
	var aus := neu()
	if s is Dictionary:
		for z in ZAEHLER: aus[z] = int((s as Dictionary).get(z, 0))
		var r = (s as Dictionary).get("rohstoffe_gesamt", {})
		if r is Dictionary:
			for k in ROHSTOFFE: aus["rohstoffe_gesamt"][k] = int((r as Dictionary).get(k, 0))
	return aus


static func zaehle(s: Dictionary, schluessel: String, n: int = 1) -> void:
	if n <= 0 or not ZAEHLER.has(schluessel): return
	s[schluessel] = int(s.get(schluessel, 0)) + n


## Ein Kampf ist entschieden: zählt den Kampf und Sieg oder Niederlage. `gefallen` (die Verluste der Gegenseite) nimmt
## die Zeile „Feindliche Kreaturen“ nicht auf – sie zeigt den Bestand der Gegner, nicht die Getöteten (U-690, R100);
## der Parameter bleibt für die Aufrufer.
static func kampf(s: Dictionary, sieg: bool, _gefallen = 0) -> void:
	zaehle(s, "kaempfe")
	zaehle(s, "kaempfe_gewonnen" if sieg else "kaempfe_verloren")


## Rohstoffzugang: zählt nur, wenn keine Sorte abnimmt – ein Wechsel (Holz gegen Gold) zählt gar nicht, Ausgaben
## nicht [Exe: R100, Logger-Platz 15].
static func rohstoffe(s: Dictionary, gewinn: Dictionary) -> void:
	for k in gewinn:
		if int(gewinn[k]) < 0: return
	var r: Dictionary = s.get("rohstoffe_gesamt", {})
	for k in gewinn:
		if int(gewinn[k]) > 0 and ROHSTOFFE.has(str(k)): r[str(k)] = int(r.get(str(k), 0)) + int(gewinn[k])
	s["rohstoffe_gesamt"] = r


## Bestand beim Kartenstart: Startkasse, Kreaturen und Artefakte zählen bei „gesamt“ mit [Exe: R100, Logger-Plätze 2
## und 16], bestätigt (U-690). Einmal je Spieler, wenn die Partie steht (Partie.starten).
static func start(s: Dictionary, kasse: Dictionary, kreaturen: int, artefakte: int) -> void:
	rohstoffe(s, kasse)
	zaehle(s, "kreaturen_gesamt", kreaturen)
	zaehle(s, "artefakte_gesamt", artefakte)


## Kreaturen einer Armee ([{key, count}], auch mit leeren Plätzen).
static func summe(armee) -> int:
	var n := 0
	if armee is Array:
		for st in armee:
			if st is Dictionary: n += maxi(0, Rules_Armeestapel.von((st as Dictionary)).count)
	return n


## Zugang zu einer Armee zählen: Bestand vorher gegen nachher (Anwerben, Beitritt, Erwecken).
static func zugang(s: Dictionary, vorher: int, armee) -> void:
	zaehle(s, "kreaturen_gesamt", summe(armee) - vorher)


## Missionszeit aus dem Tag der Partie (Tag 1 = Beginn): das Kalenderdatum, nicht die verstrichene Zeit – Monat, Woche
## im Monat, Tag der Woche, alle ab 1 [Exe: R100, CMissionResultsLogger 0xc91d10], bestätigt (U-690: Tag 1 zeigt
## 1/1/1, Tag 2 zeigt 1/1/2).
static func missionszeit(tag: int) -> Dictionary:
	var t := maxi(0, tag - 1)
	var je_monat := TAGE_JE_WOCHE * WOCHEN_JE_MONAT
	return {"monate": t / je_monat + 1, "wochen": (t % je_monat) / TAGE_JE_WOCHE + 1, "tage": t % TAGE_JE_WOCHE + 1}


## Die Zeilen der Tafel: [{id, text, werte, rohstoffe?}] – `text` ist der Rohtext des Originals, `werte` füllt seine
## <value=…>-Marken, `rohstoffe` (nur bei den beiden Rohstoffzeilen) nennt die Mengen je Sorte.
## `ende`: {kreaturen, feind_kreaturen, artefakte, rohstoffe: {…}} vom Aufrufer.
static func zeilen(s: Dictionary, ende: Dictionary, tag: int) -> Array:
	var aus: Array = []
	var zeit := missionszeit(tag)
	for id in REIHENFOLGE:
		var z := {"id": id, "text": str(TEXTE[id]), "werte": {}}
		if id == "mission_time":
			z.werte = {"months_count": int(zeit.monate), "weeks_count": int(zeit.wochen), "days_count": int(zeit.tage)}
		elif id == "resurces_at_end":
			z["rohstoffe"] = _rohstoffe_von(ende.get("rohstoffe", {}))
		elif id == "resources_during":
			z["rohstoffe"] = _rohstoffe_von(s.get("rohstoffe_gesamt", {}))
		else:
			var q := str(QUELLE.get(id, ""))
			z.werte = {"count": int(ende.get(q.substr(5), 0)) if q.begins_with("ende:") else int(s.get(q, 0))}
		aus.append(z)
	return aus


static func _rohstoffe_von(d) -> Dictionary:
	var aus := {}
	for k in ROHSTOFFE: aus[k] = int((d as Dictionary).get(k, 0)) if d is Dictionary else 0
	return aus


## Titel und Beschreibung der Tafel: die Sieg- bzw. Niederlagennachricht der Karte, ohne eine solche der Standardtext
## (R100, bestätigt U-690).
static func tafel_texte(sieg: bool, nachricht: String = "") -> Dictionary:
	return {"titel": TITEL_SIEG if sieg else TITEL_NIEDERLAGE,
		"text": nachricht if nachricht != "" else (TEXT_SIEG if sieg else TEXT_NIEDERLAGE)}


# ---------------------------------------------------------------- Ruhmeshalle
## Punkte eines Siegs in der Ruhmeshalle `HallOfFame` [Exe: R100, FUN_007cc3d0 0x007cc3d0; bestätigt: Emulation (r100_punkte,
## 5075 Fälle, R-998)]: Kartenfaktor · 50 ·
## Schwierigkeitsfaktor / log10(Tage / 500 + 1), abgeschnitten. `tage` ist der nullbasierte Tageszähler der Welt (Tag 1
## der Partie = 0; ein Sieg am ersten Tag bringt 0 Punkte). Faktoren [Daten: UIGameRoot `<HallOfFame>` MapSizes,
## uiDifficulties]. Bestätigt an der Werksliste im Original (U-690): Zu den Punkten der Einzelszenario-Tabelle (2410,
## 2300, 2170, 2090, 1570, 1530, 1490) zeigt die Ruhmeshalle auf der großen Karte die Tage 96, 101, 108, 113, 155, 160,
## 165 – je der letzte Tag, an dem die Formel die Punkte noch erreicht. Rang, Werkslisten und Eintrag: U-993 (unten).
## Gerechnet wird wie im Original in einfacher Genauigkeit, jeder Schritt zur Null gerundet (rules/f32.gd; cvtdq2ps,
## divss 500, addss 1, log10 in double, cvtsd2ss, mulss 50, mulss Schwierigkeit, divss, cvttss2si). In double lag der
## Kern in 146 von 5075 Fällen 1–7 Punkte darunter, fast nur an Tag 1–7 (R-998). Die Faktoren der Tabelle gehen als
## float32 zur Nächsten ein, wie die Probe sie schreibt [Annahme: der Lader des Originals rundet ebenso].
const RUHM_KARTE := [1.0, 1.9, 2.8, 3.7, 4.6, 5.5, 6.3]        # Tiny, Small, Medium, Large, XL, Huge, Impossible
const RUHM_KARTE_KANTE := [72, 96, 136, 176, 216, 256, 320]    # [Exe: R100, FUN_005c28f0; bestätigt: Emulation (r100_punkte, 625 Fälle, R-998; Sortierung FUN_005c4430 gestubbt, Daten aufsteigend)] größte Kante je Klasse
const RUHM_SCHWIERIGKEIT := {"easy": 0.8, "normal": 1.0, "hard": 1.2, "heroic": 1.4}


## Größenklasse der Karte: die erste, deren Fläche Breite × Höhe fasst (R100).
static func kartenklasse(breite: int, hoehe: int) -> int:
	for i in range(RUHM_KARTE_KANTE.size()):
		if breite * hoehe <= int(RUHM_KARTE_KANTE[i]) * int(RUHM_KARTE_KANTE[i]): return i
	return RUHM_KARTE_KANTE.size() - 1


static func ruhm_punkte(tage: int, klasse: int, schwierigkeit: String) -> int:
	if tage < 1: return 0
	var x := F.add(F.div(F.r(float(tage)), 500.0), 1.0)          # cvtdq2ps, divss 500, addss 1
	var l := F.r(log(x) / log(10.0))                              # log10 in double (CRT), cvtsd2ss
	if l < F.naechst(1e-12): return 0                             # 1e-12f aus .rdata 0xf4b51c
	var k := F.naechst(float(RUHM_KARTE[clampi(klasse, 0, RUHM_KARTE.size() - 1)]))
	var s := F.naechst(float(RUHM_SCHWIERIGKEIT.get(schwierigkeit, 1.0)))
	return F.trunc_i(F.div(F.mul(F.mul(k, 50.0), s), l))          # mulss 50, mulss Stufe, divss, cvttss2si


## U-993: Die Tage eines Werkseintrags auf einer Karte: die Punkteformel umgekehrt, abgeschnitten, mindestens 1, ohne
## Schwierigkeit -- max(1, int((10^(Kartenfaktor · 50 / Punkte) − 1) · 500)) [Exe: FUN_007cd220]. Das ist nicht immer der
## letzte Tag, an dem `ruhm_punkte` die Punkte erreicht: „Ashas Wille“, 2600 Punkte auf 136er-Karten ergibt 65,9996 → 65.
## Bestätigt an allen Listen des Originals (Profiles/HallOfFame.sav, nur gelesen) [Messung am Original, U-993]. Der
## Exponent ist gedeckelt (sehr wenige Punkte).
static func ruhm_tage(punkte: int, klasse: int) -> int:
	var q := float(RUHM_KARTE[clampi(klasse, 0, RUHM_KARTE.size() - 1)]) * 50.0 / float(maxi(punkte, 1))
	return maxi(1, int((pow(10.0, minf(q, 6.0)) - 1.0) * 500.0))


## U-993: Werksliste einer Ruhmeshalle aus den Werkseinträgen (`data/ruhmeshalle.json` `einzel`, `kampagne` oder die
## eigenen einer Kampagne `kampagne_eigen`: [{name, punkte}]) und den Größenklassen ihrer Karten -- eine für ein
## Einzelszenario, eine je Mission für eine Kampagne [Exe: FUN_007cd220, FUN_007ccb00, FUN_007ccfa0]: Punkte =
## Werkspunkte · Zahl der Karten, Tage = Summe der `ruhm_tage` je Karte. Bestätigt an allen Listen des Originals, z. B.
## „Ashas Wille“ 14000 Punkte in 40 + 61 + 61 + 61 + 82 = 305 Tagen [Messung am Original: Profiles/HallOfFame.sav, U-993].
## Liefert [{name, punkte, tage}] in der Reihenfolge der Daten.
static func ruhm_werksliste(werk: Array, klassen: Array) -> Array:
	var aus: Array = []
	var n: int = maxi(klassen.size(), 1)
	for w in werk:
		var tage := 0
		for k in klassen: tage += ruhm_tage(int(w.get("punkte", 0)), int(k))
		aus.append({"name": str(w.get("name", "")), "punkte": int(w.get("punkte", 0)) * n, "tage": tage})
	return aus


## U-993: Rang zu Punkten: der Eintrag aus `<Ranks>` mit der größten Schwelle ≤ Punkte [Exe: R100, FUN_007cc4e0].
## `raenge` wie `data/ruhmeshalle.json` [{kreatur, einzel, kampagne}]; `kampagne` wählt CampaignMinPointCount statt
## SingleMinPointCount. Bei gleicher Schwelle gilt der spätere Eintrag der Daten [Annahme]. Liefert den Eintrag oder {}.
static func ruhm_rang(punkte: int, raenge: Array, kampagne: bool = false) -> Dictionary:
	var feld := "kampagne" if kampagne else "einzel"
	var bester := {}
	for r in raenge:
		var schwelle := int(r.get(feld, 0))
		if schwelle <= punkte and (bester.is_empty() or schwelle >= int(bester.get(feld, 0))): bester = r
	return bester


const RUHM_PLAETZE := 10          # [Exe: R100, FUN_007cc2f0] die Liste wird auf zehn gekürzt


## U-993: Ein Ergebnis in eine Liste der Ruhmeshalle eintragen [Exe: R100, FUN_007ce290, FUN_007cc030, FUN_007cc2f0]:
## einfügen, nach Punkten absteigend, auf zehn kürzen. Bei gleichen Punkten steht der ältere Eintrag vorn [Annahme].
## Ändert `liste`; liefert den Platz (0 = oben) oder -1, wenn das Ergebnis nicht unter die ersten zehn kommt.
static func ruhm_eintragen(liste: Array, eintrag: Dictionary) -> int:
	var i := 0
	while i < liste.size() and int(liste[i].get("punkte", 0)) >= int(eintrag.get("punkte", 0)): i += 1
	liste.insert(i, eintrag)
	if liste.size() > RUHM_PLAETZE: liste.resize(RUHM_PLAETZE)
	return i if i < RUHM_PLAETZE else -1


## Welche Ergebnistafel ein Ereignis der Partie auslöst (U-280). `spieler`: [{id, ist_mensch, ausgeschieden}];
## `ausgeschieden_id`: wer gerade ausschied ("" = die Partie ist entschieden); `letzter_mensch_id`: der zuletzt
## ausgeschiedene Mensch. Liefert {zeigen, sieg, spieler_id, weiter}:
##   Partie entschieden, Sieger ein Mensch → Sieg für ihn · Sieger die KI → Niederlage für den zuletzt
##   ausgeschiedenen Menschen · ein Mensch scheidet aus und die Partie läuft → Niederlage mit „Weiter“ (Hot-Seat:
##   die übrigen spielen weiter) · ein KI-Spieler scheidet aus → keine Tafel.
static func tafel_entscheidung(beendet: bool, sieger_id: String, spieler: Array, ausgeschieden_id: String, letzter_mensch_id: String) -> Dictionary:
	var nach_id := {}
	for sp in spieler: nach_id[str(sp.get("id", ""))] = sp
	if beendet:
		var sg: Dictionary = nach_id.get(sieger_id, {})
		if not sg.is_empty() and bool(sg.get("ist_mensch", false)):
			return {"zeigen": true, "sieg": true, "spieler_id": sieger_id, "weiter": false}
		var verlierer := letzter_mensch_id
		if verlierer == "":
			for sp in spieler:
				if bool(sp.get("ist_mensch", false)):
					verlierer = str(sp.get("id", ""))
					break
		return {"zeigen": verlierer != "", "sieg": false, "spieler_id": verlierer, "weiter": false}
	var a: Dictionary = nach_id.get(ausgeschieden_id, {})
	if a.is_empty() or not bool(a.get("ist_mensch", false)):
		return {"zeigen": false, "sieg": false, "spieler_id": ausgeschieden_id, "weiter": true}
	return {"zeigen": true, "sieg": false, "spieler_id": ausgeschieden_id, "weiter": true}
