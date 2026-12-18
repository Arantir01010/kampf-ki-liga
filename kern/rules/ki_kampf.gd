## Rules_KI_Kampf – die Zugwahl der Kampf-KI.
##
## Ersetzt die bisherige Greedy-Wahl in `scripts/combat.gd` (`_ai_act`): dort wurde
## auf den Feind mit den wenigsten Trefferpunkten geschossen und sonst der
## billigste erreichbare Nahkampf genommen. Diese Datei bewertet stattdessen
## **jede mögliche Aktion** und wählt die beste.
##
## Bewertet wird in der Währung von `Rules_KI_Wert` (Power der Kreaturen):
##
##     Wert = G_angriff · (Schaden am Feind + verhinderte Bedrohung)
##          − G_verlust · (Vergeltung + Gefahr auf dem Zielfeld)
##
## Die Gewichte `G_angriff`/`G_verlust` kommen aus den drei Kampfmodi der
## Original-KI **[Daten: RPGStats.json `DefaultStats.xdb/AI/Combat`]**; alles
## andere an der Formel ist **[Annahme]** und unten je Stelle gekennzeichnet.
##
## **Engine-frei (INV-2):** Diese Datei kennt keine Szene und keine Geometrie mit
## Hindernissen. Wer sie aufruft, reicht fertig ausgerechnete Erreichbarkeiten
## herein (`ziele`, `felder`) und bekommt eine Entscheidung zurück. Deshalb ist sie
## kopflos prüfbar (INV-10) – und deshalb kann sie nicht schummeln: Sie sieht nur,
## was ihr gegeben wird.
##
## ## Der Stapel als reines Dictionary
##
##     {id, seite, anzahl, tp_je, tp_spitze, power, tier, angriff, verteidigung,
##      min_schaden, max_schaden, tempo, initiative, schuetze, groesse, feld,
##      vergeltung_offen, verteidigt, gewartet}
##
## `angriff`/`verteidigung`/`min_schaden`/`max_schaden` sind **effektive** Werte –
## der Aufrufer rechnet Held, Artefakte und Statuseffekte schon hinein.
class_name Rules_KI_Kampf
extends RefCounted

# ------------------------------------------------------- Modi [Daten]
## Die drei Kampfmodi der Original-KI mit ihren Koeffizienten.
## ED/MD = Gewicht des Schadens am Feind bzw. am eigenen Bestand,
## ET/MT = Gewicht der Trefferpunkte auf Feind- bzw. eigener Seite.
const MODI := {
	"normal":       {"ed": 1000.0, "md": 1000.0, "et": 400.0, "mt": 100.0},
	"power_saving": {"ed": 1000.0, "md":  500.0, "et": 100.0, "mt": 200.0},
	"kamikaze":     {"ed": 1000.0, "md": 1000.0, "et": 400.0, "mt": 100.0}}

## Anteil des Stapelrestwerts, mit dem eine Effekt-Handlung bewertet wird (K-190) **[Annahme]**.
const WERT_HANDLUNG_EFFEKT := 0.1
## K-640: Wert eines Manapunkts, den eine Kreatur dem Helden zufuehrt, in Trefferpunkten [Annahme: Zornesfaust
## 5 Mana fuer rund 25 Schaden auf niedriger Stufe -> 5 TP je Mana].
const WERT_MANA_TP := 5.0
const SCHWELLE_POWER_SAVING := 1.8   ## PowerSavingTreshold: ab 1,8-facher Überlegenheit Truppen schonen
const SCHWELLE_KAMIKAZE := 0.2       ## KamikazeModeTreshold: unter 20 % Reststärke

## Zauberstufe, die die KI im Kampf höchstens wirkt (MaxSpellLevelToCast). Die Zahl
## je Spielstärke liegt in Rules_KI_Stufen; hier nur der Zugriff.
static func max_zauberstufe(staerke: String) -> int:
	return int(Rules_KI_Stufen.wert(staerke, "max_zauberstufe"))

## **Befund an den Originaldaten:** `KamikazeMode` und `NormalMode` tragen in 3.1
## *identische* Koeffizienten. Der Kamikaze-Modus ist damit folgenlos – die KI
## verhält sich unter 20 % Reststärke genau wie sonst. Wir bilden ihn trotzdem ab:
## Der Befund gehört dokumentiert, und der Modus ist der natürliche Ort, wenn wir
## später einen eigenen Regler wollen. Rechnerisch unterscheidet sich nur
## `power_saving`: dort zählen eigene Verluste genauso schwer wie feindliche
## (Verhältnis 1 : 1 statt 4 : 1).
##
## **Und nachgemessen trägt auch der nichts.** 1200 gepaarte Kämpfe über
## Übermachtsverhältnisse von 1,0 bis 3,0 (`tests/probe_ki_vergleich.gd`, Aufruf
## `-- wert ohne_schonung 2.5`) ergeben einen Unterschied von unter einem halben
## Prozent überlebender Armee. Der Modus skaliert nur die beiden Terme
## gegeneinander; die Rangfolge der Handlungen kippt dadurch fast nie. MMH5.5 ist
## zum selben Schluss gekommen und hat `PowerSavingMode` auf die Normal-Werte
## gesetzt, den Modus also stillgelegt — siehe
## `07_gameKI/20_fremde_ki_parameter.md` §2.1.
##
## Er bleibt trotzdem: originalgetreu, dokumentiert, kostenlos. Aber er ist
## **kein Hebel für Spielstärke**. Sobald die Kampf-KI mehr Handlungsarten kennt
## (Unterstützungszauber, Aufstellung, Rückzug), ist er neu zu messen.

# ------------------------------------------------------- Stellschrauben [Annahme]
## Wie stark eine Bedrohung zählt, die wir dem Feind für *künftige* Züge nehmen,
## wenn wir seinen Stapel dezimieren. 1,0 = ein voller verhinderter Gegenzug.
const GEWICHT_BEDROHUNG := 1.0
## Wie stark die Gefahr am Zielfeld zählt. Kleiner als 1, weil nicht sicher ist,
## dass der Feind ausgerechnet uns angreift. **Gemessen (I-060, `probe_ki_vergleich.gd
## -- wert gierig`, 300 gepaarte Kämpfe je Wert, eigene Restarmee über fünf Aufstellungen):**
## 0,7 → 392 477 · 0,5 → 395 213 (reiner Nahkampf −7 % gegen die gierige Regel: die Gefahr am
## Anmarschfeld schreckte vom Angriff ab) · 0,4 → 398 277 · 0,3 → 401 939 · 0,2 → 404 090
## (reiner Nahkampf +1 %) · 0,1 → 400 747 · 0,0 → 403 912. Das Maximum liegt bei 0,2; ganz ohne
## Gefahrenterm verliert die Regel bei Schützen und Fliegern wieder. **[Fan-Messung]**
const GEWICHT_GEFAHR := 0.2
## Ein Flieger erreicht faktisch das ganze Feld; für die Gefahrenschätzung wird
## seine Reichweite so behandelt, als käme er überall hin.
const REICHWEITE_FLIEGER := 99

# ------------------------------------------------------- Stellschrauben als Parameter (L-090)
## Dieselben Annahmen, als Dictionary: `wahl(lage, p)` rechnet mit ihnen, ohne p mit der Vorgabe.
## `verlust`, `vergeltung` und `schuss` sind Faktoren auf Terme, die vorher fest 1 waren; `gefahr`,
## `bedrohung` und `handlung_effekt` sind die Konstanten oben. Eine Suche am Kern
## (`tests/probe_ki_suche.gd`) findet bessere Werte und legt sie als Regel "gesucht" in
## `data/ki_gesucht.json` ab -- die Koeffizienten der Original-KI (`MODI`, [Daten]) bleiben unberührt.
const PARAMETER_VORGABE := {"gefahr": GEWICHT_GEFAHR, "bedrohung": GEWICHT_BEDROHUNG, "verlust": 1.0,
	"vergeltung": 1.0, "schuss": 1.0, "handlung_effekt": WERT_HANDLUNG_EFFEKT,
	"schuetzen_halten": 1.0,   # K-969: 0 = Nahkämpfer rücken trotz eigener Schützen heran (Vergleichsmaßstab)
	"bedrohung_armee": 1.0}    # K-953: 1 = Bedrohung des Ziels gegen die ganze eigene Armee, 0 = nur gegen den Handelnden
const GESUCHT_DATEI := "res://data/ki_gesucht.json"
static var _gesucht = null
static var _gesucht_gemeldet := false


## Vorgabe, überschrieben durch die bekannten Schlüssel aus `p`; Unbekanntes wird übergangen.
static func parameter(p: Dictionary) -> Dictionary:
	var out: Dictionary = PARAMETER_VORGABE.duplicate()
	for k in p:
		if out.has(k): out[k] = float(p[k])
	return out


## Die gesuchten Stellschrauben aus `data/ki_gesucht.json` ({} ohne Datei -- dann spielt "gesucht" wie "wert").
static func gesucht() -> Dictionary:
	if _gesucht is Dictionary: return _gesucht
	_gesucht = {}
	if FileAccess.file_exists(GESUCHT_DATEI):
		var d = JSON.parse_string(FileAccess.get_file_as_string(GESUCHT_DATEI))
		if d is Dictionary and d.get("parameter") is Dictionary:
			_gesucht = parameter(Dictionary(d.parameter))
	elif not _gesucht_gemeldet:
		_gesucht_gemeldet = true
		print("[Text] %s" % GESUCHT_DATEI)
	return _gesucht


# ------------------------------------------------------------------- I-865: Stapel teilen vor dem Kampf
## I-865: Vor einem Kampf teilt die KI ihre Stapel über die freien Plätze der Armee -- die Schützen immer, die
## Nahkämpfer nur gegen eine Übermacht feindlicher Schützen. **[Exe: FUN_00cbaf20 0x00cbaf20 (Wahl der Stapel),
## FUN_00cbb470 0x00cbb470 (das Teilen), gerufen aus den Kampfladern (FUN_00cfd2c0 …) für jede Seite, deren Held
## einem Nicht-Menschen gehört (CPlayer::vslot99 0x00c05980); R158, bestätigt am Original: 44 Gremlinsaboteure
## gegen 1 Bauer -> 9/9/9/9/8 (I-400)]**
##   1. Gleiche Kreaturen zusammenlegen (FUN_00b43c20).
##   2. Der wertvollste Feindstapel (Anzahl × Power -- FUN_00cb2c80 ohne Zuschläge): seine Trefferpunkte T und seine
##      Verteidigung V, je mit Held.
##   3. Je eigener Schütze: erwartete Salve E = ⌊f(A − V) · n · (min + max) / 2⌋, mindestens 1, mit dem rohen
##      Angriffsfaktor f (DamageIncrease/DamageDecrease 0,05, ohne Kappung, Konst::f_00bb8800); Teile =
##      min(⌊E / T⌋, frei + 1, n); unter zwei Teilen nichts. Sonst wandern nacheinander ⌊Rest / Teile⌋ Kreaturen in
##      einen freien Platz, dann Teile − 1 -- so entstehen 8, 9, 9, 9 und der Rest 9 aus 44 in fünf Plätzen.
##   4. Ist der Schützenwert des Feinds größer als der eigene: zusätzliche Nahkampfstapel
##      z = (⌊s_F − s_F · w_eigen / w_feind⌋ + 1) / 2 − (eigene Nahkampfstapel), höchstens die freien Plätze; die
##      Nahkämpfer teilen mit derselben Rechnung (Teile höchstens z + 1).
##   Nicht nachgebaut: der Goblin-Zweig (Goblinstapel als Munition der Werfer, FUN_00c55d70) [offen].
## `armee`: Einträge {key, count, miniartefakt?}; zurück kommt eine neue Liste mit höchstens 7 Einträgen, die neuen
## Stapel hinten [Annahme: die Exe füllt die ersten freien Plätze; die Aufstellung sortiert ohnehin nach Wert].
## `held_eff`/`feind_eff` wie `Rules_Modifiers.hero_effective`: `attack`, `defence`, `damage`, `hp` [Annahme: der
## Heldenanteil der Exe-Werte f_00ab9920/f_00ab9a40/f_00aba230 -- dort stecken auch Fertigkeiten und Artefakte].
static func armee_teilen(armee: Array, held_eff: Dictionary, feind: Array, feind_eff: Dictionary,
		kreaturen: Dictionary) -> Array:
	var liste := _stapel_zusammenlegen(armee, kreaturen)
	var frei := 7 - liste.size()
	if frei <= 0 or feind.is_empty(): return liste
	var bester: Dictionary = {}
	var bester_wert := -1.0
	var feind_schuetzen := 0
	var feind_schuetzen_wert := 0.0
	for e in feind:
		if not (e is Dictionary): continue
		var st := Rules_Armeestapel.von(e)
		var d: Dictionary = kreaturen.get(st.key, {})
		if d.is_empty() or st.anzahl_oder(0) <= 0: continue
		var w := float(st.anzahl_oder(0)) * maxf(1.0, float(d.get("Power", 0)))
		if int(d.get("Shots", 0)) > 0:
			feind_schuetzen += 1
			feind_schuetzen_wert += w
		if w > bester_wert:
			bester_wert = w
			bester = e
	if bester.is_empty(): return liste
	var bst := Rules_Armeestapel.von(bester)
	var bd: Dictionary = kreaturen.get(bst.key, {})
	var tp := maxi(1, bst.anzahl_oder(1) * maxi(1, int(bd.get("Health", 1)) + int(feind_eff.get("hp", 0))))
	var vert := float(bd.get("DefenceSkill", 0)) + float(feind_eff.get("defence", 0))
	var i := 0
	while i < liste.size():
		var d: Dictionary = kreaturen.get(Rules_Armeestapel.von(liste[i]).key, {})
		if int(d.get("Shots", 0)) > 0:
			frei -= _stapel_aufteilen(liste, i, tp, vert, frei, held_eff, kreaturen)
			if frei <= 0: return liste
		i += 1
	# 4. Nahkampfsplitter gegen die Schützenübermacht des Feinds
	var eigen_schuetzen_wert := 0.0
	var eigene_nahkampf := 0
	for e in liste:
		var st := Rules_Armeestapel.von(e)
		var d: Dictionary = kreaturen.get(st.key, {})
		if int(d.get("Shots", 0)) > 0:
			eigen_schuetzen_wert += float(st.anzahl_oder(0)) * maxf(1.0, float(d.get("Power", 0)))
		else:
			eigene_nahkampf += 1
	if feind_schuetzen > 0 and eigen_schuetzen_wert < feind_schuetzen_wert:
		var z := (int(float(feind_schuetzen) - float(feind_schuetzen) * eigen_schuetzen_wert / feind_schuetzen_wert) + 1) / 2 \
			- eigene_nahkampf
		z = mini(z, frei)
		i = 0
		while z > 0 and i < liste.size():
			var d: Dictionary = kreaturen.get(Rules_Armeestapel.von(liste[i]).key, {})
			if int(d.get("Shots", 0)) <= 0:
				z -= _stapel_aufteilen(liste, i, tp, vert, z, held_eff, kreaturen)
			i += 1
	return liste


## K-954, Port-Zusatz `koeder` (Vorgabe: `Rules_KI.ZUSAETZE`; Grundsatz I-974: Port-Strategie als Zusatz): Gegen Flieger oder
## große Einzelkreaturen legt die KI einige 1er-Splitter vom billigsten Nahkampfstapel ab -- sie fangen die Schläge ab,
## während die Schützen ungestört schießen (Nutzermuster Drachenutopia, K-955: Feen 50+1+1+1, b350–b372; der Schnellkampf
## des Originals verlor dabei 5–6 Stapel, b346). **[Annahme: Nutzermuster, kein Befund der Exe; die Original-Regel ist
## `armee_teilen` (I-865), dies ist eine zweite Regel an derselben Stelle.]**
##   - Nur mit mindestens einem eigenen Schützen und freien Plätzen (der Splitter belegt keinen Platz, den das
##     Anwerben braucht: nach dem Kampf legt die Armee Gleiches wieder zusammen).
##   - Der wertvollste Feindstapel (Anzahl × Power wie I-865) fliegt oder ist eine große Kreatur (CombatSize ≥ 2) und
##     besteht aus höchstens `KOEDER_FEIND_MAX` Kreaturen.
##   - Quelle ist der Nahkampfstapel mit der billigsten Kreatur (Power), der mehr als einen Splitter hergibt; höchstens
##     `KOEDER_MAX` Splitter, nie mehr als frei sind.
const KOEDER_MAX := 3
const KOEDER_FEIND_MAX := 12
static func armee_koeder(armee: Array, feind: Array, kreaturen: Dictionary) -> Array:
	var liste: Array = []
	for e in armee:
		if e is Dictionary: liste.append((e as Dictionary).duplicate(true))
	var frei := 7 - liste.size()
	if frei <= 0 or feind.is_empty(): return liste
	var schuetze := false
	for e in liste:
		var st := Rules_Armeestapel.von(e)
		if st.anzahl_oder(0) > 0 and int(kreaturen.get(st.key, {}).get("Shots", 0)) > 0: schuetze = true
	if not schuetze: return liste
	var bester_wert := -1.0
	var bd: Dictionary = {}
	var bn := 0
	for e in feind:
		if not (e is Dictionary): continue
		var st := Rules_Armeestapel.von(e)
		var d: Dictionary = kreaturen.get(st.key, {})
		if d.is_empty() or st.anzahl_oder(0) <= 0: continue
		var w := float(st.anzahl_oder(0)) * maxf(1.0, float(d.get("Power", 0)))
		if w > bester_wert:
			bester_wert = w
			bd = d
			bn = st.anzahl_oder(0)
	if bd.is_empty() or bn > KOEDER_FEIND_MAX: return liste
	if not (bool(bd.get("Flying", false)) or int(bd.get("CombatSize", 1)) >= 2): return liste
	var quelle := -1
	var guenstig := INF
	for i in liste.size():
		var st := Rules_Armeestapel.von(liste[i])
		var d: Dictionary = kreaturen.get(st.key, {})
		if d.is_empty() or int(d.get("Shots", 0)) > 0 or st.anzahl_oder(0) < 2: continue
		var p := float(d.get("Power", 0))
		if p < guenstig:
			guenstig = p
			quelle = i
	if quelle < 0: return liste
	var q := Rules_Armeestapel.von(liste[quelle])
	var n := mini(mini(KOEDER_MAX, frei), q.anzahl_oder(0) - 1)
	if n <= 0: return liste
	liste[quelle]["count"] = q.anzahl_oder(0) - n
	for k in n:
		liste.append({"key": q.key, "count": 1})
	return liste


## Schritt 1 von `armee_teilen`: Kopie der Armee, gleiche Kreaturen zusammengelegt (ohne Mini-Artefakt [Annahme]),
## Leeres und Unbekanntes weggelassen, höchstens 7 Einträge.
static func _stapel_zusammenlegen(armee: Array, kreaturen: Dictionary) -> Array:
	var aus: Array = []
	for e in armee.slice(0, 7):
		if not (e is Dictionary): continue
		var st := Rules_Armeestapel.von(e)
		if st.anzahl_oder(0) <= 0 or not kreaturen.has(st.key): continue
		var kopie: Dictionary = (e as Dictionary).duplicate()
		var zusammen := false
		if st.miniartefakt().is_empty():
			for a in aus:
				var ast := Rules_Armeestapel.von(a)
				if ast.key == st.key and ast.miniartefakt().is_empty():
					ast.count = ast.count + st.anzahl_oder(0)
					zusammen = true
					break
		if not zusammen: aus.append(kopie)
	return aus


## Schritt 3 von `armee_teilen` (FUN_00cbb470): den Stapel `i` in Teile über die freien Plätze, zurück die Zahl der
## neuen Stapel. `frei` begrenzt sie (Teile höchstens frei + 1).
static func _stapel_aufteilen(liste: Array, i: int, tp_feind: int, vert_feind: float, frei: int,
		held_eff: Dictionary, kreaturen: Dictionary) -> int:
	if frei <= 0: return 0
	var st := Rules_Armeestapel.von(liste[i])
	var d: Dictionary = kreaturen.get(st.key, {})
	var anzahl := st.anzahl_oder(0)
	if d.is_empty() or anzahl < 2: return 0
	var angriff := float(d.get("AttackSkill", 0)) + float(held_eff.get("attack", 0))
	var mitte := (float(d.get("MinDamage", 0)) + float(d.get("MaxDamage", 0))) * 0.5 + float(held_eff.get("damage", 0))
	var erwartet := maxi(1, int(schaetzfaktor_roh(angriff - vert_feind) * float(anzahl) * mitte))
	var teile := mini(erwartet / maxi(1, tp_feind), frei + 1)
	teile = mini(teile, anzahl)
	if teile < 2: return 0
	var rest := anzahl
	var neu := 0
	while teile >= 2 and liste.size() < 7:
		var n := rest / teile
		liste.append({"key": st.key, "count": n})
		rest -= n
		teile -= 1
		neu += 1
	st.count = rest
	return neu


## Der rohe Angriffsfaktor der KI-Schätzung (Konst::f_00bb8800 0x00bb8800): 1 + 0,05·Δ für Δ > 0, sonst
## 1 / (1 − 0,05·Δ) -- ohne die Kappungen der Schadensrechnung [Daten: DefaultStats combat/DamageIncrease,
## DamageDecrease je 0,05].
const SCHAETZ_JE_PUNKT := 0.05
static func schaetzfaktor_roh(diff: float) -> float:
	if diff > 0.0: return 1.0 + SCHAETZ_JE_PUNKT * diff
	return 1.0 / (1.0 - SCHAETZ_JE_PUNKT * diff)


# ------------------------------------------------------------------- Duell 3x3 (I-350)
## Wann die KI im Duell 3x3 die Armee wechselt: Die kämpfende Armee räumt das Feld, wenn sie so gut wie verloren ist
## – ihr Restwert unter dem `SCHWELLE_WECHSEL_UNTERLEGEN`-fachen des feindlichen – und eine wartende mindestens das
## `SCHWELLE_WECHSEL_BESSER`-fache ihres Restwerts ins Feld bringt; gewählt wird die stärkste. Bei Gleichstand bleibt
## die Armee. **[Fan-Messung: `tests/probe_dreier_ki.gd`, 07_gameKI/README.md §12]** Der Wechsel kostet den Zug, und
## nach einem Fall rückt die nächste Armee ohnehin kostenlos nach (K-230): Früher zu wechseln (0,5 / 2) verlor gepaart
## gemessen Kämpfe, und keine Schwelle gewann welche. 0,1 / 6 ist auf 240 frischen gepaarten Kämpfen neutral
## (121 : 120 Siege) – die KI nutzt die Mechanik des Modus, ohne dadurch schwächer zu spielen.
const SCHWELLE_WECHSEL_UNTERLEGEN := 0.1
const SCHWELLE_WECHSEL_BESSER := 6.0


## Wechselt die Seite? `eigen`/`feind`: Restwert der kämpfenden Armeen (`kampfkraft`), `wartende`: [{platz, kraft}]
## aus `Rules_Kampf.dreier_lage`; `unterlegen`/`besser` überstimmen die Schwellen (Messplatz `tests/probe_dreier_ki.gd`).
## Liefert den Platz oder −1.
static func dreier_wechsel(eigen: float, feind: float, wartende: Array,
		unterlegen: float = SCHWELLE_WECHSEL_UNTERLEGEN, besser: float = SCHWELLE_WECHSEL_BESSER) -> int:
	if wartende.is_empty() or feind <= 0.0: return -1
	if eigen >= unterlegen * feind: return -1
	var bester := -1
	var beste_kraft := 0.0
	for w in wartende:
		var k := float(w.get("kraft", 0.0))
		if k >= besser * eigen and k > beste_kraft:
			bester = int(w.get("platz", -1))
			beste_kraft = k
	return bester


## Kampfkraft einer Seite: Restwert ihrer lebenden Kreaturen, ohne Kriegsmaschinen.
static func kampfkraft(stapel: Array, seite: int) -> float:
	var k := 0.0
	for s in stapel:
		if int(s.get("seite", -1)) != seite or int(s.get("anzahl", 0)) <= 0: continue
		if str(s.get("maschine", "")) != "": continue
		k += stapel_restwert(s)
	return k


## Die Wechselentscheidung aus einer Lage (`lage.dreier`, gesetzt nur im Duell 3x3) -- {} heißt: nicht wechseln.
static func _dreier_wahl(lage: Dictionary, seite: int, stapel: Array) -> Dictionary:
	var wartende: Array = lage.get("dreier", [])
	if wartende.is_empty(): return {}
	var platz := dreier_wechsel(kampfkraft(stapel, seite), kampfkraft(stapel, 1 - seite), wartende)
	if platz < 0: return {}
	return {"art": "wechsel", "platz": platz, "ziel": "", "zauber": "", "feld": Vector2i(-1, -1), "wert": 0.0}


## I-925: Rückzug der Kampf-KI nach dem Befund R159 [Exe: Kampf::f_00bb6db0 mit f_00bb7b20, f_00bb7eb0, f_00bb7cd0;
## 40_regelfunde.md R159; Schritte 1–4, 6, die Kapitulationssperre und das nie gesetzte Kapitulationsflag bestätigt:
## Emulation (r159_rueckzug, 5298 Fälle, R-998); Schritt 5 unbestätigt (f_00bb7b20 in der Emulation ein Stummel)].
## Das Original fragt in jedem Zug einer Einheit der KI-Seite, im Schnellkampf für jede handelnde Einheit -- nicht im
## Scheinkampf zweier Computerspieler. In der Reihenfolge des Originals (bis R-998 standen 3 und 4 vertauscht, und die
## Kapitulationssperre vor 6 fehlte):
##   1. Die Sperren wie beim Menschen (`lage.rueckzug.flucht`: kein Held, Fesseln, keine Stadt mit Taverne R-955 …;
##      im Original Seite+0xf0(0,0), ganz vorn).
##   2. Nur auf Schwer und Heroisch [Exe: FUN_00ca7d50 je Index 0:0, 1:0, 2:1, 3:1; Index nach R102: `combat+0x94`
##      0 Normal, 1 Leicht, 2 Schwer, 3 Heroisch].
##   3. Sofortflucht vor einer Belagerung ohne Bresche, wenn der Angreifer weder Katapult noch Flieger, Schützen oder
##      Schadenszauberer hat (`lage.rueckzug.sofort`; f_00bb7eb0, Abfrage 0x00bb7010) -- vor der Billig-Sperre, auch
##      ein Held ohne Wert flieht hier.
##   4. Billig-Sperre (0x00bb703f): Wert der Artefakte unter RUECKZUG_ARTEFAKT_MIN und Erfahrung unter RUECKZUG_XP_MIN --
##      ein Held ohne Wert flieht nicht.
##   5. Stärkeprobe: die eigenen Lebenspunkte gegen den Schaden der Feindrunde -- erst mit k = 2, dann mit k =
##      `combat_ai_retreat_value` (1,0). Die Vorausrechnung bis zum nächsten eigenen Zug (`FUN_00d1cab0`) hat der Port
##      nicht [Annahme: die Probe auf den jetzigen Stand].
##   6. Zweiter Zweig: zuerst die Kapitulationssperre Seite+0xf0(0,1) (`lage.rueckzug.kapitulation_sperre`) -- ist die
##      Kapitulation gesperrt, flieht die KI hier nicht --, dann Gold für Lösegeld + (Heldenzahl + 4) · 500 und
##      Kampfkraft eigen / (eigen + 1,1 · feind) unter der Schwelle T (`rueckzug_schwelle`).
## Beide Zweige setzen das **Fluchtflag**: Das Kapitulationsflag bleibt im Code immer 0, die KI **kapituliert nie**,
## sie flieht [Exe: Kampf::f_00bb6db0 0x00bb6dc8, einziger Schreibzugriff auf das Kapitulationsbyte; bestätigt:
## Emulation (r159_rueckzug, 5298 Fälle, R-998)] -- im laufenden Spiel weiter zu prüfen.
const RUECKZUG_RETREAT_VALUE := 1.0      ## `combat_ai_retreat_value` [Exe: 0x01090f68, Standardwert 1,0; R49]
const RUECKZUG_VORPROBE := 2.0           ## erste Probe der Stärkeprobe [Exe: f_00bb7b20; R159]
## Billig-Sperre [Exe: Kampf::f_00bb6db0 0x00bb703f, Grenzen 1000/2000 bestätigt: Emulation (r159_rueckzug, R-998);
## f_00bb7cd0 als Artefaktwert: Deutung]
const RUECKZUG_ARTEFAKT_MIN := 1000.0
const RUECKZUG_XP_MIN := 2000
## Schwelle T des zweiten Zweigs [Exe: Kampf::f_00bb6db0 0x00bb70e3 = 0x3e23d70a, Kappung 0xfbead0; bestätigt: Emulation
## (r159_rueckzug, R-998)]
const RUECKZUG_SCHWELLE_BASIS := 0.16
const RUECKZUG_SCHWELLE_MAX := 0.16
## Zuschlag statt der Basis nach dem Artefaktwert [Exe: Kampf::f_00bb6db0 0x00bb70f3 = 0x3e6147ae (> 10 000),
## 0x00bb711e = 0x3e570a3d (> 5000), 0x00bb712c = 0x3e4ccccc (> 0); bestätigt: Emulation (r159_rueckzug, R-998)]. Der
## letzte ist im Code 0,19999998, nicht 0x3e4ccccd = 0,2 -- das wirkt nur auf genaue Gleichstände.
const RUECKZUG_ZUSCHLAG_ARTEFAKT := [[10000.0, 0.22], [5000.0, 0.21], [0.0, 0.20]]
## Abzug nach der Schwierigkeit [Exe: FUN_00ca7d60 je Index 0–3: 0,45 / 0,45 / 0,40 / 0,35, ab 4: 0; bestätigt: Emulation
## (r159_rueckzug, 5298 Fälle, R-998); Index nach R102]. Bis R-998 um einen Index verschoben (Leicht 0,40, Schwer 0,35,
## Heroisch 0) -- die Port-KI floh auf Schwer und Heroisch zu oft.
const RUECKZUG_SCHWIERIGKEIT := {"normal": 0.45, "easy": 0.45, "hard": 0.40, "heroic": 0.35}
## Erfahrungszuschlag min(0,3; EP / 200 000) [Exe: 0xf4dd5c = 0x3e99999a, 0xfbead4 = 0x48435000; bestätigt: Emulation
## (r159_rueckzug, R-998)]
const RUECKZUG_ERFAHRUNG_TEILER := 200000.0
const RUECKZUG_ERFAHRUNG_MAX := 0.3
## Abzug, wenn die eigene Seite angreift (Kampf+0x84(1)) [Exe: 0xfad378 = 0x3d75c28f; bestätigt: Emulation (r159_rueckzug,
## R-998)]
const RUECKZUG_ANGREIFER_ABZUG := 0.06
## Gewicht der Feindkraft im Kräftevergleich A / (A + 1,1 · B) [Exe: 0xfbb738 = 0x3f8ccccd; bestätigt: Emulation
## (r159_rueckzug, R-998)]
const RUECKZUG_FEINDGEWICHT := 1.1
## Goldreserve neben dem Lösegeld: (Heldenzahl + 4) · 500 [Exe: FUN_00c1c210; bestätigt: Emulation (r159_rueckzug, R-998)]
const RUECKZUG_LOESEGELD_JE_HELD := 500


static func rueckzug_schwelle(rz: Dictionary) -> float:
	var t := RUECKZUG_SCHWELLE_BASIS
	var art := float(rz.get("artefaktwert", 0.0))
	if art > 0.0:
		for e in RUECKZUG_ZUSCHLAG_ARTEFAKT:
			if art > float(e[0]) or float(e[0]) == 0.0:
				t = float(e[1]); break
	t -= float(RUECKZUG_SCHWIERIGKEIT.get(str(rz.get("schwierigkeit", "normal")), 0.45))
	t += minf(RUECKZUG_ERFAHRUNG_MAX, float(rz.get("xp", 0)) / RUECKZUG_ERFAHRUNG_TEILER)
	if bool(rz.get("angreifer", false)): t -= RUECKZUG_ANGREIFER_ABZUG
	return minf(RUECKZUG_SCHWELLE_MAX, t)


static func rueckzug_wahl(lage: Dictionary) -> Dictionary:
	var rz: Dictionary = lage.get("rueckzug", {})
	if rz.is_empty() or str(rz.get("flucht", "")) != "":
		return {}
	var schwer := str(rz.get("schwierigkeit", "normal")) in ["hard", "heroic"]
	if not schwer:
		return {}
	var weg := {"art": "rueckzug", "weise": "flucht", "ziel": "", "zauber": "", "feld": Vector2i(-1, -1), "wert": 0.0}
	if bool(rz.get("sofort", false)):
		return weg                       # Schritt 3 vor 4: Sofortflucht vor der Billig-Sperre (0x00bb7010 vor 0x00bb703f)
	if float(rz.get("artefaktwert", 0.0)) < RUECKZUG_ARTEFAKT_MIN and int(rz.get("xp", 0)) < RUECKZUG_XP_MIN:
		return {}
	var lp := float(rz.get("eigene_lp", 0))
	var schaden := float(rz.get("feind_schaden", 0.0))
	if lp > 0.0 and lp < schaden * RUECKZUG_VORPROBE and lp < schaden * RUECKZUG_RETREAT_VALUE:
		return weg
	# Schritt 6: die Kapitulationssperre Seite+0xf0(0,1) vor dem Kräftevergleich. `kapitulation_sperre` ist ihr Grund
	# ("" = erlaubt). Fehlt der Schlüssel, gilt `kapitulation` aus Rules_Kampf.rueckzug_lage: Dort steht neben der Sperre
	# auch „Nicht genug Gold“ -- keine Sperre, aber gleichwertig, denn der Zweig verlangt Lösegeld + Reserve ≥ Lösegeld.
	if str(rz.get("kapitulation_sperre", rz.get("kapitulation", ""))) != "":
		return {}
	# zweiter Zweig: Lösegeld bezahlbar und die Kräfte stehen sehr schlecht
	var eigen := float(rz.get("eigen", 0.0))
	var feind := float(rz.get("feind", 0.0))
	var gold := float(rz.get("gold", 0))
	var noetig := float(rz.get("loesegeld", 0)) + (float(rz.get("helden", 1)) + 4.0) * RUECKZUG_LOESEGELD_JE_HELD
	var nenner := eigen + RUECKZUG_FEINDGEWICHT * feind
	if gold >= noetig and nenner > 0.0 and eigen / nenner < rueckzug_schwelle(rz):
		return weg
	return {}


## Die Zugwahl nach dem Namen der Regel -- der eine Ort, an dem Schnellkampf und Kampfbildschirm
## die Regel je Seite auflösen: "wert" (Spielverhalten), "gierig" (die alte Regel, Vergleichsmaßstab),
## "ohne_schonung" (Modus normal festgenagelt), "gesucht" (wert mit den Stellschrauben aus der Suche),
## "ohne_schuetzenhalt" (wert ohne K-969: Nahkämpfer rücken auch neben schießenden Schützen heran -- der Maßstab
## für die gepaarte Messung der Regel, `probe_ki_vergleich -- wert ohne_schuetzenhalt`).
static func wahl_nach_regel(regel: String, lage: Dictionary) -> Dictionary:
	var rz := rueckzug_wahl(lage)          # I-925: vor jeder Regel -- die KI flieht auch im Zug eines Stapels
	if not rz.is_empty(): return rz
	match regel:
		"gierig":
			return wahl_gierig(lage)
		"ohne_schonung":
			lage["modus"] = "normal"
			return wahl(lage)
		"ohne_schuetzenhalt":
			return wahl(lage, {"schuetzen_halten": 0.0})
		"feuer_einzeln":
			return wahl(lage, {"bedrohung_armee": 0.0})                 # K-953: Vergleichsmaßstab, Bedrohung nur gegen sich
		"gesucht":
			return wahl(lage, gesucht())
		"gelernt":
			# L-160: das gelernte Netz aus data/kampfnetz.json. Gibt es keines (oder passt seine Fassung nicht zum
			# Kern), spielt die Regel wie "wert" -- Rules_KI_Netz meldet das einmal.
			var netz = load("res://rules/ki_netz.gd").vorgabe()
			if netz != null: return netz.wahl(lage)
	return wahl(lage)


# ----------------------------------------------------------------- Grundrechnen
static func gesamt_tp(s: Dictionary) -> int:
	return (int(s.get("anzahl", 0)) - 1) * int(s.get("tp_je", 1)) + int(s.get("tp_spitze", 0))


## Wert je Trefferpunkt dieses Stapels (Power / Höchst-TP je Kreatur).
static func wert_je_tp(s: Dictionary) -> float:
	return Rules_KI_Wert.wert_je_tp(int(s.get("power", 0)), int(s.get("tp_je", 1)))


## Wert des ganzen Stapels: verbleibende Trefferpunkte × Wert je Trefferpunkt.
## Ein angeschlagener Stapel ist also weniger wert als ein voller – anders als
## `Rules_KI_Wert.stapel_wert`, das mit ganzen Kreaturen rechnet.
static func stapel_restwert(s: Dictionary) -> float:
	return float(gesamt_tp(s)) * wert_je_tp(s)


## Abstand zweier Stapel in Feldern (Tschebyschow, mit Größe der Kreaturen).
static func feld_abstand(a: Dictionary, b: Dictionary) -> int:
	var fa: Vector2i = a.get("feld", Vector2i.ZERO)
	var fb: Vector2i = b.get("feld", Vector2i.ZERO)
	var ga := maxi(1, int(a.get("groesse", 1))) - 1
	var gb := maxi(1, int(b.get("groesse", 1))) - 1
	var dx := maxi(0, maxi(fa.x - (fb.x + gb), fb.x - (fa.x + ga)))
	var dy := maxi(0, maxi(fa.y - (fb.y + gb), fb.y - (fa.y + ga)))
	return maxi(dx, dy)


## Abstand eines Ankerfeldes zu einem Stapel.
static func abstand_feld(feld: Vector2i, groesse: int, b: Dictionary) -> int:
	return feld_abstand({"feld": feld, "groesse": groesse}, b)


# ------------------------------------------------------------------- Modus
## Kampfmodus aus dem Kräfteverhältnis (eigener Restwert / feindlicher Restwert).
static func modus(eigen: float, feind: float) -> String:
	var v := Rules_KI_Wert.relative_staerke(eigen, feind)
	if v <= SCHWELLE_KAMIKAZE: return "kamikaze"
	if v >= SCHWELLE_POWER_SAVING: return "power_saving"
	return "normal"


## Die zwei Gewichte, auf die sich die vier Koeffizienten des Modus reduzieren:
## `angriff` = ED·ET, `verlust` = MD·MT, beide durch 100 000 geteilt, damit die
## Zahlen lesbar bleiben. Normal/Kamikaze ergeben 4 : 1, PowerSaving 1 : 1. **[Annahme]**
static func gewichte(m: String) -> Dictionary:
	var k: Dictionary = MODI.get(m, MODI["normal"])
	return {"angriff": float(k.ed) * float(k.et) / 100000.0,
		"verlust": float(k.md) * float(k.mt) / 100000.0}


# ---------------------------------------------------------------- Schaden
## Erwarteter Schaden eines Angriffs – Mittel aus Mindest- und Höchstschaden,
## ohne Zufall. Glück und Moral bleiben außen vor: Sie sind Zufall und heben sich
## über viele Aktionen auf. **[Annahme]**
static func erwarteter_schaden(att: Dictionary, def: Dictionary, mult: float = 1.0) -> float:
	if int(att.get("anzahl", 0)) <= 0: return 0.0
	var v := float(def.get("verteidigung", 0.0))
	if bool(def.get("verteidigt", false)):
		# R21 (K-310): derselbe additive Posten wie im Regelkern -- sonst schaetzt die KI
		# systematisch falsch. Wurzeln/Standhalten kennt die KI-Sicht nicht, also der Grundzweig.
		v += float(Rules_Damage.defend_bonus(v))
	var r := Rules_Damage.creature_damage(
		{"AttackSkill": float(att.get("angriff", 0.0)),
			"MinDamage": float(att.get("min_schaden", 0.0)),
			"MaxDamage": float(att.get("max_schaden", 0.0))},
		{"DefenceSkill": v}, int(att.get("anzahl", 0)), 0.0, 0.0, null, mult)
	return (float(r.min) + float(r.max)) * 0.5


## Wie ein Stapel nach `schaden` Trefferpunkten dasteht. Dasselbe TP-Modell wie
## `_apply_damage` im Kampfbildschirm: Restsumme, daraus Anzahl und Spitzen-TP.
static func nach_schaden(s: Dictionary, schaden: float) -> Dictionary:
	var tp_je := maxi(1, int(s.get("tp_je", 1)))
	var rest := float(gesamt_tp(s)) - schaden
	if rest <= 0.0:
		return {"anzahl": 0, "tp_spitze": 0, "tote": int(s.get("anzahl", 0)), "tp_weg": float(gesamt_tp(s))}
	var anzahl := int(ceil(rest / float(tp_je)))
	return {"anzahl": anzahl, "tp_spitze": int(rest) - (anzahl - 1) * tp_je,
		"tote": int(s.get("anzahl", 0)) - anzahl, "tp_weg": schaden}


## Was dieser Stapel pro Zug anrichten kann, in Wert – der schlimmste Fall über
## alle Gegner. **[Annahme]:** Die KI unterstellt, dass der Feind sein bestes Ziel
## findet. Das ist die Grundlage dafür, gefährliche Stapel (vor allem Schützen)
## vorzuziehen, statt immer den schwächsten zu schlagen.
static func bedrohung(s: Dictionary, gegner: Array) -> float:
	var best := 0.0
	# Ein Erste-Hilfe-Zelt richtet keinen Schaden an, macht aber je Zug Schaden rückgängig:
	# so viel Wert, wie dieselben Trefferpunkte beim wertvollsten Gegner kosten würden (I-060,
	# Anlass: MMH5.5 setzt Kriegsmaschinen „wie Truppen", 07_gameKI §2.2) **[Annahme]**.
	var heilung := float(s.get("heilung", 0))
	for g in gegner:
		if int(g.get("anzahl", 0)) <= 0: continue
		if heilung > 0.0:
			best = maxf(best, minf(heilung, float(gesamt_tp(g))) * wert_je_tp(g))
			continue
		var mult := 1.0
		if bool(s.get("schuetze", false)) and not bool(s.get("schuss_bereit", true)):
			mult = Rules_Damage.RANGED_MELEE_PENALTY
		var d := erwarteter_schaden(s, g, mult)
		best = maxf(best, minf(d, float(gesamt_tp(g))) * wert_je_tp(g))
	return best


## Gefahr, die auf einem Feld lauert: Summe dessen, was feindliche Stapel dort im
## nächsten Zug anrichten könnten. Ohne Hindernisse gerechnet – die Regelschicht
## kennt das Schlachtfeld nicht. **[Annahme]:** erreichbar, wenn der Abstand
## höchstens Tempo + 1 beträgt; Schützen und Flieger erreichen alles.
static func gefahr(feld: Vector2i, s: Dictionary, feinde: Array) -> float:
	var g := 0.0
	var groesse := int(s.get("groesse", 1))
	var wjt := wert_je_tp(s)
	for f in feinde:
		if int(f.get("anzahl", 0)) <= 0: continue
		var reich: int
		if bool(f.get("schuetze", false)) and bool(f.get("schuss_bereit", true)):
			reich = REICHWEITE_FLIEGER
		elif bool(f.get("flieger", false)):
			reich = REICHWEITE_FLIEGER
		else:
			reich = int(f.get("tempo", 0)) + 1
		if abstand_feld(feld, groesse, f) <= reich:
			g += minf(erwarteter_schaden(f, s), float(gesamt_tp(s))) * wjt
	return g


# ------------------------------------------------------------------- Wahl
## Die Entscheidung für einen Kreaturenstapel.
##
## `lage`:
##   handelnder : Stapel-Dictionary des Stapels am Zug
##   stapel     : alle lebenden Stapel beider Seiten (inkl. des handelnden)
##   ziele      : ziel_id -> {feld: Vector2i, kosten: float, mult: float, vergeltung: bool}
##                – erreichbare Nahkampfstellungen, vom Aufrufer ausgerechnet
##   schuss     : ziel_id -> {mult: float} – beschießbare Ziele ({} wenn nicht schießbar)
##   felder     : Vector2i -> kosten – erreichbare Ankerfelder (nur für die Annäherung)
##   modus      : "" = aus dem Kräfteverhältnis bestimmen, sonst erzwungen
##
## Ergebnis: {art, ziel, feld, wert, modus} mit art aus
## "schuss" | "nahkampf" | "annaehern" | "warten" | "verteidigen".
## `p`: Stellschrauben (PARAMETER_VORGABE), leer = die Vorgabe; siehe L-090.
static func wahl(lage: Dictionary, p: Dictionary = {}) -> Dictionary:
	var rz := rueckzug_wahl(lage)          # I-925 (auch für Aufrufer mit eigenen Stellschrauben, L-090)
	if not rz.is_empty(): return rz
	var ich: Dictionary = lage.get("handelnder", {})
	var alle: Array = lage.get("stapel", [])
	var feinde: Array = []
	var eigene: Array = []
	var eigen_wert := 0.0
	var feind_wert := 0.0
	for s in alle:
		if int(s.get("anzahl", 0)) <= 0: continue
		if int(s.get("seite", 0)) == int(ich.get("seite", 0)):
			eigene.append(s)
			eigen_wert += stapel_restwert(s)
		else:
			feinde.append(s)
			feind_wert += stapel_restwert(s)

	var m := str(lage.get("modus", ""))
	if m == "": m = modus(eigen_wert, feind_wert)
	var P := parameter(p)
	var g := gewichte(m)
	g["verlust"] = float(g.verlust) * float(P.verlust)
	var ergebnis := {"art": "verteidigen", "ziel": "", "feld": ich.get("feld", Vector2i.ZERO),
		"wert": -INF, "modus": m}
	if feinde.is_empty():
		return ergebnis
	var w3 := _dreier_wahl(lage, int(ich.get("seite", 0)), alle)      # I-350: im Duell 3x3 zuerst das Feld räumen?
	if not w3.is_empty():
		w3["modus"] = m
		return w3
	var wg := gating_wahl(lage, m)                                    # K-560: wer rufen kann, ruft
	if not wg.is_empty(): return wg
	# K-953: Wen das Ziel bedroht -- die ganze eigene Armee (Feuer bündeln) oder nur den Handelnden (Fassung vor K-953).
	var bedroht: Array = eigene if float(P.bedrohung_armee) > 0.0 and not eigene.is_empty() else [ich]

	var nach_id := {}
	for f in feinde: nach_id[str(f.get("id", ""))] = f

	# --- Schüsse: kein Rückschlag, keine Bewegung, also nur Nutzen.
	for zid in lage.get("schuss", {}):
		var ziel = nach_id.get(str(zid), null)
		if ziel == null: continue
		var opt: Dictionary = lage["schuss"][zid]
		var wert := float(P.schuss) * _nutzen(ich, ziel, float(opt.get("mult", 1.0)), feinde, g, float(P.bedrohung), bedroht)
		wert -= float(g.verlust) * float(P.gefahr) * gefahr(ich.get("feld", Vector2i.ZERO), ich, feinde)
		if wert > float(ergebnis.wert):
			ergebnis = {"art": "schuss", "ziel": str(zid), "feld": ich.get("feld", Vector2i.ZERO),
				"wert": wert, "modus": m}

	# --- Nahkampf: Nutzen minus Vergeltung minus Gefahr auf dem Anmarschfeld.
	for zid in lage.get("ziele", {}):
		var ziel = nach_id.get(str(zid), null)
		if ziel == null: continue
		var opt: Dictionary = lage["ziele"][zid]
		var feld: Vector2i = opt.get("feld", ich.get("feld", Vector2i.ZERO))
		var mult := float(opt.get("mult", 1.0))
		var wert := _nutzen(ich, ziel, mult, feinde, g, float(P.bedrohung), bedroht)
		# Vergeltung: das Ziel schlägt mit dem zurück, was von ihm übrig ist.
		if bool(opt.get("vergeltung", true)):
			var schaden := erwarteter_schaden(ich, ziel, mult)
			var rest := nach_schaden(ziel, schaden)
			if int(rest.anzahl) > 0:
				var zurueck: Dictionary = (ziel as Dictionary).duplicate()
				zurueck["anzahl"] = rest.anzahl
				zurueck["tp_spitze"] = rest.tp_spitze
				var rm := Rules_Damage.RANGED_MELEE_PENALTY if bool(ziel.get("schuetze", false)) else 1.0
				var rueck := minf(erwarteter_schaden(zurueck, ich, rm), float(gesamt_tp(ich)))
				wert -= float(g.verlust) * float(P.vergeltung) * rueck * wert_je_tp(ich)
		wert -= float(g.verlust) * float(P.gefahr) * gefahr(feld, ich, feinde)
		if wert > float(ergebnis.wert):
			ergebnis = {"art": "nahkampf", "ziel": str(zid), "feld": feld, "wert": wert, "modus": m}

	# --- Aktivierte Handlungen (§8.4, K-190): jede gegen ihr bestes Ziel bewerten.
	# K-360 hängt die Kriegsrufe in dieselbe Liste -- deshalb steht hier **ein** Zweig.
	for h in lage.get("handlungen", []):
		# K-957: das Streufeuer schießt mit demselben Entfernungsfaktor wie der gewöhnliche Schuss (`schlagen` fern) --
		# die Bewertung bekommt die Faktoren je Ziel aus `lage.schuss` mit; bis dahin zählte es voll und schlug den
		# halbierten Fernschuss auch dann, wenn es nur eigene Stapel mittraf.
		if str(Dictionary(h.get("wirkung", {})).get("art", "")) == "streuschuss":
			h = (h as Dictionary).duplicate(true)
			(h["wirkung"] as Dictionary)["schuss_mult"] = lage.get("schuss", {})
		var wahl_h := _handlungs_wahl(ich, h, feinde, alle, g, float(P.handlung_effekt))
		if float(wahl_h.get("wert", -INF)) > float(ergebnis.wert):
			ergebnis = wahl_h

	# --- Kreaturzauber (K-640): bewertet wie Heldenzauber (`zauber_wert`) mit Meisterschaft und Zauberkraft der
	# Kreatur, gewichtet wie ein eigener Angriff. Das Mana hat ausser dem Zaubern keinen Nutzen -- die Kosten ziehen
	# nichts ab [Annahme].
	if not (lage.get("kreaturzauber", []) as Array).is_empty():
		var eigene_kz: Array = alle.filter(func(o): return int(o.get("seite", 0)) == int(ich.get("seite", 0)) and int(o.get("anzahl", 0)) > 0)
		for kz in lage.get("kreaturzauber", []):
			var kand := zauber_wert(str(kz.id), int(kz.meisterschaft), int(kz.zauberkraft), 1, feinde, eigene_kz)
			var wert_kz := float(g.angriff) * float(kand.wert)
			if wert_kz > float(ergebnis.wert):
				ergebnis = {"art": "kreaturzauber", "zauber": str(kz.id), "ziel": str(kand.ziel), "feld": kand.feld,
					"wert": wert_kz, "modus": m}

	if float(ergebnis.wert) > 0.0:
		return ergebnis

	# --- K-600: Lohnt kein Angriff -- in der Belagerung meist, weil die Mauer den Weg sperrt --, bricht der Zyklop das
	# Bauwerk auf, das er am schnellsten erreicht: Mauer und Tor vor den Türmen (Rules_Kampf.bauwerk_lage) [Annahme].
	var bw: Array = lage.get("bauwerke", [])
	if not bw.is_empty():
		return {"art": "bauwerk", "ziel": str(bw[0].ziel), "feld": bw[0].feld, "wert": 0.0, "modus": m}

	# --- K-969: Solange eigene Schützen schießen und kein feindlicher Schütze zurückschießt, rücken die Nahkämpfer nicht
	# heran -- sie bleiben stehen und lassen den Gegner kommen (warten, dann verteidigen). **[Messung am Original
	# 10.10.2026, `aufzeichnungen/k969_*`: 15 Fußsoldaten neben 20 Bogenschützen standen acht Runden auf ihrem Feld,
	# während die Schützen schossen (auch 30 neben 30, auch Blutfurien neben Assassinen, bis deren Munition aus war);
	# ohne Schützen liefen dieselben Fußsoldaten im ersten Zug mit voller Strecke heran (K-800); standen auf unserer
	# Seite Bogenschützen, rückten die Fußsoldaten trotz eigener Schützen sofort vor.]** Ein Schütze zählt, wenn er
	# Munition hat und kein Gegner an ihm steht; Kriegsmaschinen zählen nicht [Annahme]. Geht vor dem Warteband K-800.
	if float(P.schuetzen_halten) > 0.0 and schuetzen_schiessen(ich, alle, feinde) 			and not schuetzen_schiessen({"seite": 1 - int(ich.get("seite", 0)), "id": ""}, alle,
				alle.filter(func(o): return int(o.get("seite", 0)) == int(ich.get("seite", 0)))):
		if not bool(ich.get("gewartet", false)):
			return {"art": "warten", "ziel": "", "feld": ich.get("feld", Vector2i.ZERO), "wert": 0.0, "modus": m}
		return {"art": "verteidigen", "ziel": "", "feld": ich.get("feld", Vector2i.ZERO), "wert": 0.0, "modus": m}

	# --- Nichts lohnt sich: annähern. Ziel ist der wertvollste Gegner; unter
	# gleich weiten Feldern gewinnt das ungefährlichere. **[Annahme]**
	var lohnendster = null
	var bester_wert := -INF
	for f in feinde:
		var w := stapel_restwert(f) + float(P.bedrohung) * bedrohung(f, [ich])
		if w > bester_wert: bester_wert = w; lohnendster = f
	var felder: Dictionary = lage.get("felder", {})
	# --- K-800: Im ersten Zug der Seite ohne Helden wartet der Stapel knapp außerhalb der Reichweite des Gegners, wenn
	# er ihn von dort im nächsten Zug erreicht (Rules_Kampf._unbedrohte_felder, `warteband`).
	var unbedroht: Dictionary = lage.get("unbedroht", {})
	if lohnendster != null and not unbedroht.is_empty():
		var band = warteband(ich, lohnendster, unbedroht, felder)
		if band != null:
			if band == ich.get("feld", Vector2i.ZERO):
				return {"art": "warten" if not bool(ich.get("gewartet", false)) else "verteidigen", "ziel": "",
					"feld": band, "wert": 0.0, "modus": m}
			return {"art": "annaehern", "ziel": str(lohnendster.get("id", "")), "feld": band, "wert": 0.0, "modus": m}
	if lohnendster != null and not felder.is_empty():
		var groesse := int(ich.get("groesse", 1))
		var start := abstand_feld(ich.get("feld", Vector2i.ZERO), groesse, lohnendster)
		var ziel_feld = null
		var ziel_d := start
		var ziel_gefahr := INF
		for feld in felder:
			var d := abstand_feld(feld, groesse, lohnendster)
			if d > ziel_d: continue
			var gf := gefahr(feld, ich, feinde)
			if d < ziel_d or gf < ziel_gefahr:
				ziel_d = d; ziel_gefahr = gf; ziel_feld = feld
		if ziel_feld != null and ziel_d < start:
			return {"art": "annaehern", "ziel": str(lohnendster.get("id", "")), "feld": ziel_feld,
				"wert": 0.0, "modus": m}

	# --- Auch das nicht: warten (einmal je Runde), sonst verteidigen.
	if not bool(ich.get("gewartet", false)):
		return {"art": "warten", "ziel": "", "feld": ich.get("feld", Vector2i.ZERO), "wert": 0.0, "modus": m}
	return {"art": "verteidigen", "ziel": "", "feld": ich.get("feld", Vector2i.ZERO), "wert": 0.0, "modus": m}


## K-800: Das Warteband [Messung am Original 24.09.2026, 10 Bewegungsfälle `aufstellung_k800_*`, dazu K-790]: Der
## Stapel geht den Weg zur nächsten Angriffsstellung am Ziel -- erst gerade, dann schräg -- und hält auf dem letzten
## Feld vor dem ersten, das ein Gegner im nächsten Zug angreifen kann (`unbedroht` fehlt), wenn er das Ziel von dort
## im nächsten Zug erreicht. Gemessen: Wölfe gegen Tempo 4 in Spalte 9, gegen Tempo 5 in 10; Pixies gegen Gargoyles
## (6) in 11; große Stapel mit der Vorderkante ebenso; Wölfe gegen Bogenschützen 2/2 und Fußsoldaten 3/2 in 7/7 (Ziel
## die Schützen, Weg vier gerade, dann schräg); Wolf gegen Gargoyle (6 gegen 6): der Halt läge außer Reichweite, er
## läuft heran. Weg und Wegkosten ohne Hindernisse, gerade 1, diagonal 1,41 [Annahme: die Fälle hatten freie Wege].
## Endet der Weg dieses Zugs vor dem ersten bedrohten Feld, hält der Stapel am letzten erreichbaren. Liefert das Feld
## (auch das eigene: warten) oder null -- dann gilt das gewöhnliche Heranziehen.
static func warteband(ich: Dictionary, ziel: Dictionary, unbedroht: Dictionary, felder: Dictionary):
	var g := int(ich.get("groesse", 1))
	var tempo := float(ich.get("tempo", 0))
	var start: Vector2i = ich.get("feld", Vector2i.ZERO)
	if not unbedroht.has(start): return null
	var stellung = naechste_angriffsstellung(start, g, ziel)
	if stellung == null: return null
	var halt := start
	for p in gerader_weg(start, stellung):
		if not felder.has(p): return halt if halt != start else null   # weiter kommt er in diesem Zug nicht
		if not unbedroht.has(p):
			return halt if weg_zum_angriff(halt, g, ziel) <= tempo + 0.001 else null
		halt = p
	return null


## K-969: Hat die Seite von `ich` einen anderen Stapel, der jetzt schießen kann -- Schütze mit Munition
## (`schuss_bereit`), keine Kriegsmaschine, keiner aus `feinde` angrenzend? Dann halten die Nahkämpfer (siehe `wahl`);
## mit der Gegenseite als `ich` gefragt, ob ein feindlicher Schütze zurückschießt.
static func schuetzen_schiessen(ich: Dictionary, alle: Array, feinde: Array) -> bool:
	for s in alle:
		if int(s.get("seite", 0)) != int(ich.get("seite", 0)) or str(s.get("id", "")) == str(ich.get("id", "")): continue
		if int(s.get("anzahl", 0)) <= 0: continue
		var masch = s.get("maschine")                      # "" oder null = keine Kriegsmaschine
		if masch != null and str(masch) != "" and str(masch) != "false": continue
		if not bool(s.get("schuetze", false)) or not bool(s.get("schuss_bereit", false)): continue
		var frei := true
		for f in feinde:
			if int(f.get("anzahl", 0)) <= 0: continue
			if _angrenzend(s.get("feld", Vector2i.ZERO), int(s.get("groesse", 1)), f.get("feld", Vector2i.ZERO), int(f.get("groesse", 1))):
				frei = false
				break
		if frei: return true
	return false


## Berühren sich die Fußabdrücke (Anker `a`, Größe `ga`; Anker `b`, Größe `gb`), auch über Eck?
static func _angrenzend(a: Vector2i, ga: int, b: Vector2i, gb: int) -> bool:
	var dx := maxi(0, maxi(b.x - (a.x + ga - 1), a.x - (b.x + gb - 1)))
	var dy := maxi(0, maxi(b.y - (a.y + ga - 1), a.y - (b.y + gb - 1)))
	return maxi(dx, dy) <= 1


## Der Weg von `a` nach `b` Feld für Feld, ohne `a`: erst die geraden Schritte, dann die schrägen [K-800, Annahme aus
## den gemessenen Halten].
static func gerader_weg(a: Vector2i, b: Vector2i) -> Array:
	var aus: Array = []
	var d := b - a
	var sx := signi(d.x)
	var sy := signi(d.y)
	var schraeg := mini(absi(d.x), absi(d.y))
	var gerade := maxi(absi(d.x), absi(d.y)) - schraeg
	var p := a
	for i in range(gerade):
		p += Vector2i(sx, 0) if absi(d.x) > absi(d.y) else Vector2i(0, sy)
		aus.append(p)
	for i in range(schraeg):
		p += Vector2i(sx, sy)
		aus.append(p)
	return aus


## Die Angriffsstellung am Ziel mit dem kürzesten Weg von `f` (siehe `weg_zum_angriff`), oder null.
static func naechste_angriffsstellung(f: Vector2i, g: int, ziel: Dictionary):
	var zf: Vector2i = ziel.get("feld", Vector2i.ZERO)
	var zg := maxi(1, int(ziel.get("groesse", 1)))
	var beste = null
	var best := INF
	for x in range(zf.x - g, zf.x + zg + 1):
		for y in range(zf.y - g, zf.y + zg + 1):
			var dx := maxi(0, maxi(zf.x - (x + g - 1), x - (zf.x + zg - 1)))
			var dy := maxi(0, maxi(zf.y - (y + g - 1), y - (zf.y + zg - 1)))
			if maxi(dx, dy) != 1: continue
			var k := _okt(f, Vector2i(x, y))
			if k < best - 0.001:
				best = k
				beste = Vector2i(x, y)
	return beste


static func _okt(a: Vector2i, b: Vector2i) -> float:
	var ax := absi(a.x - b.x)
	var ay := absi(a.y - b.y)
	return float(maxi(ax, ay) - mini(ax, ay)) + 1.41 * float(mini(ax, ay))


## Kürzester Weg (gerade 1, diagonal 1,41, ohne Hindernisse) vom Ankerfeld `f` eines Stapels der Größe `g` zu einer
## Stellung, deren Fußabdruck den des Ziels berührt.
static func weg_zum_angriff(f: Vector2i, g: int, ziel: Dictionary) -> float:
	var zf: Vector2i = ziel.get("feld", Vector2i.ZERO)
	var zg := maxi(1, int(ziel.get("groesse", 1)))
	var best := INF
	for x in range(zf.x - g, zf.x + zg + 1):
		for y in range(zf.y - g, zf.y + zg + 1):
			var dx := maxi(0, maxi(zf.x - (x + g - 1), x - (zf.x + zg - 1)))
			var dy := maxi(0, maxi(zf.y - (y + g - 1), y - (zf.y + zg - 1)))
			if maxi(dx, dy) != 1: continue
			best = minf(best, _okt(f, Vector2i(x, y)))
	return best


## Herbeirufung (K-560) [Annahme]: Wer rufen kann, ruft, sobald er am Zug ist. Der Rufer behält die halbe ATB
## (CallerStartATB 0,5 [Daten]), die Verstärkung kostet sonst nichts -- ein Grund, sie aufzuschieben, ist nicht zu sehen.
## Das Portalfeld hat der Kern schon gewählt (`Rules_Kampf.gating_feld_ki`: neben dem nächsten Gegner) und reicht es in
## `lage.gating` herein. {} wenn nicht gerufen werden kann.
static func gating_wahl(lage: Dictionary, m: String) -> Dictionary:
	var gt: Dictionary = lage.get("gating", {})
	if gt.is_empty() or not (gt.get("feld") is Vector2i): return {}
	return {"art": "gating", "ziel": "", "feld": gt.feld, "wert": 0.0, "modus": m}


## Die Regel, die bis Runde 18 in `combat.gd._ai_act` stand, auf derselben Lage:
## auf den Feind mit den wenigsten Trefferpunkten schießen; sonst der billigste
## erreichbare Nahkampf, bei gleichen Kosten der schwächste Gegner; sonst dem
## nächsten Gegner entgegen; sonst warten, dann verteidigen.
##
## Sie steht hier **als Vergleichsmaßstab**, nicht als Spielverhalten. Ohne einen
## Gegner, gegen den man antreten kann, ist jede Behauptung über eine bessere KI
## Geschmackssache (`tests/probe_ki_turnier.gd`).
static func wahl_gierig(lage: Dictionary) -> Dictionary:
	var ich: Dictionary = lage.get("handelnder", {})
	var feld: Vector2i = ich.get("feld", Vector2i.ZERO)
	var nach_id := {}
	for s in lage.get("stapel", []):
		if int(s.get("anzahl", 0)) > 0 and int(s.get("seite", 0)) != int(ich.get("seite", 0)):
			nach_id[str(s.get("id", ""))] = s
	if nach_id.is_empty():
		return {"art": "verteidigen", "ziel": "", "feld": feld, "wert": 0.0, "modus": "gierig"}
	var wg := gating_wahl(lage, "gierig")                             # K-560
	if not wg.is_empty(): return wg

	var schuss: Dictionary = lage.get("schuss", {})
	if not schuss.is_empty():
		var beste := ""
		var wenigste := 1 << 30
		for zid in schuss:
			var tp := gesamt_tp(nach_id.get(str(zid), {}))
			if tp < wenigste: wenigste = tp; beste = str(zid)
		if beste != "":
			return {"art": "schuss", "ziel": beste, "feld": feld, "wert": 0.0, "modus": "gierig"}

	var ziel_id := ""
	var billigste := INF
	var ziel_feld := feld
	for zid in lage.get("ziele", {}):
		var opt: Dictionary = lage["ziele"][zid]
		var kosten := float(opt.get("kosten", 0.0))
		if kosten < billigste or (kosten == billigste and ziel_id != ""
				and gesamt_tp(nach_id.get(str(zid), {})) < gesamt_tp(nach_id.get(ziel_id, {}))):
			billigste = kosten; ziel_id = str(zid); ziel_feld = opt.get("feld", feld)
	if ziel_id != "":
		return {"art": "nahkampf", "ziel": ziel_id, "feld": ziel_feld, "wert": 0.0, "modus": "gierig"}

	var groesse := int(ich.get("groesse", 1))
	var naechster = null
	var kleinster := 1 << 30
	for zid in nach_id:
		var d := abstand_feld(feld, groesse, nach_id[zid])
		if d < kleinster: kleinster = d; naechster = nach_id[zid]
	var felder: Dictionary = lage.get("felder", {})
	if naechster != null and not felder.is_empty():
		var ziel = null
		var ziel_d := kleinster
		var ziel_kosten := INF
		for f in felder:
			var d := abstand_feld(f, groesse, naechster)
			if d < ziel_d or (d == ziel_d and ziel != null and float(felder[f]) < ziel_kosten):
				ziel_d = d; ziel_kosten = float(felder[f]); ziel = f
		if ziel != null and ziel_d < kleinster:
			return {"art": "annaehern", "ziel": "", "feld": ziel, "wert": 0.0, "modus": "gierig"}

	if not bool(ich.get("gewartet", false)):
		return {"art": "warten", "ziel": "", "feld": feld, "wert": 0.0, "modus": "gierig"}
	return {"art": "verteidigen", "ziel": "", "feld": feld, "wert": 0.0, "modus": "gierig"}


## Nutzen eines Angriffs: angerichteter Wert plus die Bedrohung, die wir dem Feind
## damit nehmen, beides mit dem Angriffsgewicht des Modus.
## `bedroht`: gegen wen die Bedrohung des Ziels gerechnet wird, leer = nur gegen `ich`. K-953: `wahl` gibt die
## ganze eigene Armee mit -- ein Schütze, den der Drache nicht erreicht, unterschätzte sonst den Drachen, und die
## Schützen verteilten ihr Feuer, statt wie der Nutzer (K-955, 57_nutzerkaempfe.md) den gefährlichsten Stapel zu
## löschen. Gerechnet wird das **Maximum** über die eigenen Stapel, nicht die Summe **[Annahme]**: Ein Feindstapel
## handelt einmal je Zug und trifft dabei ein Ziel -- `bedrohung` unterstellt schon, dass er das beste findet; die
## Summe zählte denselben Zug so oft, wie wir Stapel haben, und machte große Armeen blind für den Schaden am Ziel.
static func _nutzen(ich: Dictionary, ziel: Dictionary, mult: float, feinde: Array, g: Dictionary,
		bedr: float = GEWICHT_BEDROHUNG, bedroht: Array = []) -> float:
	var schaden := erwarteter_schaden(ich, ziel, mult)
	var tp := float(gesamt_tp(ziel))
	if tp <= 0.0: return 0.0
	var wirksam := minf(schaden, tp)
	var wert := wirksam * wert_je_tp(ziel)
	# Anteil, den wir dem Ziel nehmen → so viel weniger kann es künftig anrichten.
	wert += bedr * (wirksam / tp) * bedrohung(ziel, [ich] if bedroht.is_empty() else bedroht)
	return float(g.angriff) * wert


# -------------------------------------------------------------- Held am Zug
## Die Entscheidung für den Helden: Heldenangriff oder der Zauber, der den größten
## **Wert** anrichtet, rettet oder verhindert – nicht der rohe Schaden. Seit I-060
## kennt die Wahl alle umgesetzten Wirkungsarten: Schaden (Einzelziel, Kettenblitz,
## Fläche mit Rücksicht auf eigene Stapel, „alle"), Segen und Flüche (einzeln und
## kollektiv, bewertet über die Bedrohung, die ein Stapel ausübt oder aushält),
## Heilung und Auferstehung, Phantom, Reinigung.
##
## `lage`: {held, feinde: Array, eigene: Array, max_stufe: int} – Stapel wie aus
## `Rules_Kampf.ki_stapel` (mit `effekte`, `start_anzahl`, `abilities`).
## Ergebnis: {art: "zauber"|"angriff", ziel: id, zauber: id, feld: Vector2i, wert: float}
## `feld` ist das Zielfeld für Flächenzauber (das Feld des gewählten Mittelpunkts).
##
## Alle Bewertungen sind **[Annahme]**; die Zahlen dazu stehen an den Konstanten. Mana
## kostet nichts – die Wahl ist der Vergleich der Zug-Erträge, nicht der Vorräte
## (MMH5.5 setzt `ValueOfSpellPerLevel` ohnehin auf 0, 07_gameKI §3).

## Über wie viele Züge des Ziels ein Statuseffekt gerechnet wird [Annahme]: Dauern reichen
## von 1 bis „Kampfende"; drei Züge sind der Horizont, in dem die Lage meist noch steht.
const HORIZONT_ZUEGE := 3.0
## Ein Punkt Angriff oder Verteidigung ≈ 5 %% Schaden (Rules_Damage: +5 %% je Punkt Angriff über
## Verteidigung, −2,5 %% je Punkt darunter – hier gemittelt) [Annahme].
const WERT_JE_PUNKT := 0.05
## Segen hebt den Mindestschaden auf den Höchstwert, Fluch senkt umgekehrt: rund ein Viertel des
## mittleren Schadens [Annahme aus der Spanne der Kreaturen, min ≈ ⅔ max].
const WERT_SEGEN_FLUCH := 0.25
## Ein Punkt Glück oder Moral ≈ 5 %% Schaden bzw. Zug [Annahme].
const WERT_JE_MORAL := 0.05
## Wert einer Reinigung je entferntem Effekt, in Anteilen des Stapelrestwerts [Annahme].
const WERT_REINIGUNG := 0.1


static func held_wahl(lage: Dictionary) -> Dictionary:
	var h = lage.get("held", null)
	var feinde: Array = lage.get("feinde", [])
	var eigene: Array = lage.get("eigene", [])
	var max_stufe := int(lage.get("max_stufe", 3))
	var beste := {"art": "angriff", "ziel": "", "zauber": "", "feld": Vector2i(-1, -1), "wert": -INF}
	if h == null or feinde.is_empty(): return beste
	var rz := rueckzug_wahl(lage)          # I-925: Flucht oder Kapitulation vor jeder Handlung des Helden
	if not rz.is_empty(): return rz
	# I-350: im Duell 3x3 zuerst das Feld räumen? (`lage.seite`; ohne sie die Seite der eigenen Stapel)
	var seite := int(lage.get("seite", int(eigene[0].get("seite", 0)) if not eigene.is_empty() else 0))
	var w3 := _dreier_wahl(lage, seite, eigene + feinde)
	if not w3.is_empty(): return w3

	var stufe := Rules_Held.von(h).level
	# Heldenangriff (00_kompendium §2.5): Schaden nach Stufe und Kreaturenstufe.
	for ziel in feinde:
		if int(ziel.get("anzahl", 0)) <= 0: continue
		var tp := float(gesamt_tp(ziel))
		var d_angriff := float(Rules_Damage.hero_damage(stufe, maxi(1, int(ziel.get("tier", 1))), int(ziel.get("tp_je", 1))))
		var w_angriff := minf(d_angriff, tp) * wert_je_tp(ziel)
		if w_angriff > float(beste.wert):
			beste = {"art": "angriff", "ziel": str(ziel.get("id", "")), "zauber": "", "feld": Vector2i(-1, -1), "wert": w_angriff}

	for id in Rules_Magic.known_spells(h):
		var sp := Rules_Magic.spell(id)
		if int(sp.get("level", 9)) > max_stufe: continue
		if Rules_Magic.can_cast(h, id) != "": continue
		if Rules_Magic.ort_grund(id, bool(lage.get("belagerung", false))) != "": continue     # K-970
		var m := Rules_Magic.mastery(h, str(sp.get("school", "")))
		var p := Rules_Magic.spellpower(h)
		var kand := zauber_wert(id, m, p, stufe, feinde, eigene, Array(lage.get("tote", [])))   # K-952
		if float(kand.wert) > float(beste.wert):
			beste = {"art": "zauber", "ziel": str(kand.ziel), "zauber": id, "feld": kand.feld, "wert": float(kand.wert)}
	# K-360: die Kriegsrufe aus `lage.rufe` (Rules_Kampf.rufe_einsetzbar) -- dieselbe Liste, die der
	# Kern ausführt; bewertet wie Zauber, dazu die Blutrage als kleiner Zuschlag [Annahme: Heuristik].
	for r in lage.get("rufe", []):
		if str(r.get("grund", "")) != "": continue
		var kr := ruf_wert(r, feinde, eigene)
		if float(kr.wert) > float(beste.wert):
			beste = {"art": "kriegsruf", "ziel": str(kr.ziel), "ruf": str(r.id), "zauber": "", "feld": Vector2i(-1, -1), "wert": float(kr.wert)}
	# K-390: die Befähigungs-Handlungen aus `lage.handlungen` (Rules_Kampf.heldenhandlungen).
	for hd in lage.get("handlungen", []):
		if str(hd.get("grund", "")) != "": continue
		var kh := handlungs_wert_held(hd, feinde, eigene)
		if float(kh.wert) > float(beste.wert):
			beste = {"art": "handlung", "ziel": str(kh.ziel), "handlung": str(hd.id), "zauber": "", "feld": Vector2i(-1, -1), "wert": float(kh.wert)}
	return beste


## Wert einer Befähigungs-Handlung des Helden (K-390) [Annahme: Heuristik wie `ruf_wert`]: Segnung 3 % des
## Truppenwerts, Heulen 3 % des Feindwerts (nur Lebende), Göttliche Führung 0,33 × Restwert des wertvollsten
## Stapels × 0,1, Bannen der Restwert der Beschworenen.
static func handlungs_wert_held(hd: Dictionary, feinde: Array, eigene: Array) -> Dictionary:
	var truppen := 0.0
	for e in eigene: truppen += stapel_restwert(e)
	match str(hd.get("id", "")):
		"HERO_SKILL_PRAYER": return {"wert": truppen * 0.03, "ziel": ""}
		"HERO_SKILL_DEATH_SCREAM":
			var feind := 0.0
			for f in feinde: feind += stapel_restwert(f)
			return {"wert": feind * 0.03, "ziel": ""}
		"HERO_SKILL_ENCOURAGE":
			var best := {"wert": -INF, "ziel": ""}
			for e in eigene:
				var w := stapel_restwert(e) * 0.033
				if w > float(best.wert): best = {"wert": w, "ziel": str(e.get("id", ""))}
			return best
		"HERO_SKILL_UNSUMMON":
			var w2 := 0.0
			for f in feinde:
				if bool(f.get("gerufen", false)) or bool(f.get("phantom", false)): w2 += stapel_restwert(f)
			return {"wert": w2, "ziel": ""}
	return {"wert": -INF, "ziel": ""}


## Wert eines Kriegsrufs in der Lage (K-360): {wert, ziel}. Wut der Horde wie ein Schadenszauber,
## Schlachtruf und Sammelruf als Verstärkung der Armee (Angriffs-/Moralpunkte × Truppenwert
## [Annahme: 2 % je Angriffspunkt, 1 % je Moralpunkt]), Ruf des Blutes und Beinemachen nach der
## Blutrage (0,01 je Punkt [Annahme]), Fürchte die Rache: Chance × Restwert des Ziels × 0,3 [Annahme].
static func ruf_wert(r: Dictionary, feinde: Array, eigene: Array) -> Dictionary:
	var w: Dictionary = r.get("wirkung", {})
	var nichts := {"wert": -INF, "ziel": ""}
	var rage_bonus := float(r.get("rage", 0.0)) * 0.01
	var truppen := 0.0
	for e in eigene: truppen += stapel_restwert(e)
	match str(r.get("id", "")):
		"SPELL_WARCRY_SHOUT_OF_MANY":
			var dmg := int(w.get("schaden", 0))
			var best := nichts.duplicate()
			for f in feinde:
				if int(f.get("anzahl", 0)) <= 0: continue
				var wert := minf(float(dmg), float(gesamt_tp(f))) * wert_je_tp(f) + rage_bonus
				if wert > float(best.wert): best = {"wert": wert, "ziel": str(f.get("id", ""))}
			return best
		"SPELL_WARCRY_BATTLECRY":
			return {"wert": truppen * 0.02 * float(w.get("angriff", 1)) + rage_bonus, "ziel": ""}
		"SPELL_WARCRY_RALLING_CRY":
			return {"wert": truppen * 0.01 * float(w.get("moral", 1)) + rage_bonus, "ziel": ""}
		"SPELL_WARCRY_CALL_OF_BLOOD", "SPELL_WARCRY_WORD_OF_THE_CHIEF":
			var best2 := nichts.duplicate()
			for e in eigene:
				if int(e.get("anzahl", 0)) <= 0: continue
				var wert2 := rage_bonus + (float(w.get("rage_ziel", 0.0)) * 0.01) + stapel_restwert(e) * 0.001
				if wert2 > float(best2.wert): best2 = {"wert": wert2, "ziel": str(e.get("id", ""))}
			return best2
		"SPELL_WARCRY_FEAR_MY_ROAR":
			var best3 := nichts.duplicate()
			for f in feinde:
				if int(f.get("anzahl", 0)) <= 0: continue
				var wert3 := float(w.get("furcht_chance", 0.5)) * stapel_restwert(f) * 0.3 + rage_bonus
				if wert3 > float(best3.wert): best3 = {"wert": wert3, "ziel": str(f.get("id", ""))}
			return best3
	return nichts


## Wert eines Zaubers in der Lage: {wert, ziel, feld}. −INF, wenn er nichts bringt.
static func zauber_wert(id: String, m: int, p: int, stufe: int, feinde: Array, eigene: Array, tote: Array = []) -> Dictionary:
	var sp := Rules_Magic.spell(id)
	var base := str(sp.get("base", id))
	var nichts := {"wert": -INF, "ziel": "", "feld": Vector2i(-1, -1)}
	match str(sp.get("kind", "")):
		"damage":
			var dmg := Rules_Magic.damage(base, m, p)
			if Rules_Magic.hits_all(id):
				var w := 0.0
				for f in feinde: w += _schadenswert(id, dmg, f, sp, true)
				for e in eigene: w -= _schadenswert(id, dmg, e, sp, false)
				return {"wert": w, "ziel": "", "feld": Vector2i(-1, -1)} if w > 0.0 else nichts
			if Rules_Magic.is_area(id):
				# Mittelpunkt auf einem Feind (CenterAreaSpellsOnCreatureOnly [Daten]); eigene Stapel in der
				# Fläche zählen negativ.
				var best := nichts
				for f in feinde:
					var mitte: Vector2i = f.get("feld", Vector2i.ZERO)
					var zellen := Rules_Magic.area_cells(id, mitte)
					var w := 0.0
					for g in feinde:
						if _in_flaeche(g, zellen): w += _schadenswert(id, dmg, g, sp, true)
					for e in eigene:
						if _in_flaeche(e, zellen): w -= _schadenswert(id, dmg, e, sp, false)
					if w > float(best.wert):
						best = {"wert": w, "ziel": str(f.get("id", "")), "feld": mitte}
				return best
			var best := nichts
			for f in feinde:
				var w := _schadenswert(id, dmg, f, sp, true)
				if base == "Chain_Lightning_Hit":
					# die drei nächsten Stapel zum Ziel, je halber Schaden, eigene zählen negativ
					var andere: Array = (feinde + eigene).filter(func(o): return o != f and int(o.get("anzahl", 0)) > 0)
					andere.sort_custom(func(x, y): return feld_abstand(f, x) < feld_abstand(f, y))
					var teil := 2
					for o in andere.slice(0, 3):
						var wo := _schadenswert(id, int(dmg / teil), o, sp, int(o.get("seite", -1)) == int(f.get("seite", -1)))
						w += wo if int(o.get("seite", -1)) == int(f.get("seite", -1)) else -wo
						teil *= 2
				if w > float(best.wert):
					best = {"wert": w, "ziel": str(f.get("id", "")), "feld": f.get("feld", Vector2i(-1, -1))}
			return best
		"buff", "debuff":
			var e := Rules_Magic.effect_for(id, m, p, stufe)
			if e.is_empty(): return nichts
			var ziele: Array = eigene if str(sp.get("kind", "")) == "buff" else feinde
			var dauer := minf(Rules_Magic.duration(base, m, p), HORIZONT_ZUEGE)
			if bool(sp.get("mass", false)):
				var w := 0.0
				for z in ziele: w += _effektwert(id, base, e, z, feinde, eigene, dauer)
				return {"wert": w, "ziel": "", "feld": Vector2i(-1, -1)} if w > 0.0 else nichts
			var best := nichts
			for z in ziele:
				var w := _effektwert(id, base, e, z, feinde, eigene, dauer)
				if w > float(best.wert):
					best = {"wert": w, "ziel": str(z.get("id", "")), "feld": z.get("feld", Vector2i(-1, -1))}
			return best
		"heal":
			var menge := float(Rules_Magic.damage(base, m, p))
			# K-952: Auferstehung und Tote erwecken senken die Höchst-TP des Ziels bis Kampfende (`RESURRECT_REDUCTION`
			# [Daten-Text]); der Wert des Zaubers sinkt um diesen Anteil [Annahme: der Malus entwertet linear die Heilung]
			var malus := float(Rules_Magic.RESURRECT_REDUCTION.get(base, 0.0))
			var best := nichts
			for z in eigene:
				if int(z.get("anzahl", 0)) <= 0 or Rules_Magic.immunity_reason(id, z.get("abilities", [])) != "": continue
				var fehlend := float(int(z.get("start_anzahl", z.get("anzahl", 0))) * int(z.get("tp_je", 1))) - float(gesamt_tp(z))
				var w := minf(menge, fehlend) * wert_je_tp(z) * (1.0 - malus)
				if w > float(best.wert):
					best = {"wert": w, "ziel": str(z.get("id", "")), "feld": z.get("feld", Vector2i(-1, -1))}
			# K-952: ganz gefallene eigene Stapel (CanSelectDead [Daten]) kommen mit der Heilmenge zurück, höchstens
			# `start_anzahl` Kreaturen; Phantome, Herbeigerufene und Maschinen filtert die Lage (`held_lage.tote`)
			if Rules_Magic.waehlt_tote(id):
				for z in tote:
					if Rules_Magic.immunity_reason(id, z.get("abilities", [])) != "": continue
					var gesamt := float(int(z.get("start_anzahl", 0)) * int(z.get("tp_je", 1)))
					var w2 := minf(menge, gesamt) * wert_je_tp(z) * (1.0 - malus)
					if w2 > float(best.wert):
						best = {"wert": w2, "ziel": str(z.get("id", "")), "feld": z.get("feld", Vector2i(-1, -1))}
			return best
		"summon":
			if base != "Phantom": return nichts
			# Ein Phantom schlägt einmal zu wie sein Vorbild und fängt einen Schlag ab [Annahme: ein Zug Bedrohung].
			var max_tier := int(Rules_Magic.value(base, m, p))
			var best := nichts
			for z in eigene:
				if int(z.get("anzahl", 0)) <= 0 or int(z.get("tier", 1)) > max_tier or str(z.get("maschine", "")) != "": continue
				var w := bedrohung(z, feinde)
				if w > float(best.wert):
					best = {"wert": w, "ziel": str(z.get("id", "")), "feld": z.get("feld", Vector2i(-1, -1))}
			return best
		"other":
			if base != "Dispel": return nichts
			var best := nichts
			for z in eigene:
				var w := float(int(z.get("flueche", 0))) * WERT_REINIGUNG * stapel_restwert(z)
				if w > float(best.wert): best = {"wert": w, "ziel": str(z.get("id", "")), "feld": z.get("feld", Vector2i(-1, -1))}
			for z in feinde:
				var w := float(int(z.get("segen", 0))) * WERT_REINIGUNG * stapel_restwert(z)
				if w > float(best.wert): best = {"wert": w, "ziel": str(z.get("id", "")), "feld": z.get("feld", Vector2i(-1, -1))}
			return best if float(best.wert) > 0.0 else nichts
	return nichts


## Wert des Schadens `dmg` an einem Stapel: Immunität, Magieschutz, Widerstand (nur Feinde) und
## die Bedrohung, die mit den getroffenen Trefferpunkten wegfällt (wie `_nutzen`).
static func _schadenswert(id: String, dmg: int, s: Dictionary, sp: Dictionary, feind: bool) -> float:
	if int(s.get("anzahl", 0)) <= 0: return 0.0
	var abilities: Array = s.get("abilities", [])
	if Rules_Magic.immunity_reason(id, abilities) != "": return 0.0
	var prot := Rules_Magic.protection(abilities, str(sp.get("element", "NONE")))
	var wirklich := float(Rules_Magic.reduce_damage(id, dmg, prot))
	var tp := float(gesamt_tp(s))
	var wirksam := minf(wirklich, tp)
	var w := wirksam * wert_je_tp(s)
	if feind: w *= 1.0 - Rules_Magic.resistance(abilities)
	return w


## Liegt eines der Felder des Stapels in der Fläche?
static func _in_flaeche(s: Dictionary, zellen: Array) -> bool:
	var f: Vector2i = s.get("feld", Vector2i.ZERO)
	var g := maxi(1, int(s.get("groesse", 1)))
	for dx in range(g):
		for dy in range(g):
			if zellen.has(f + Vector2i(dx, dy)): return true
	return false


## Wert eines Segens oder Fluchs auf `ziel` über `dauer` Züge: Angriffs- und Initiativeänderungen
## an dem, was der Stapel je Zug anrichtet (`bedrohung`), Verteidigungsänderungen an dem, was er je
## Zug aushält (`gefahr`). Trägt er den Effekt schon oder ist er immun, bringt der Zauber nichts;
## bei Feinden mindert der Widerstand den Wert.
static func _effektwert(id: String, base: String, e: Dictionary, ziel: Dictionary, feinde: Array, eigene: Array, dauer: float) -> float:
	if int(ziel.get("anzahl", 0)) <= 0: return 0.0
	var abilities: Array = ziel.get("abilities", [])
	if Rules_Magic.immunity_reason(id, abilities) != "": return 0.0
	if Array(ziel.get("effekte", [])).has(base): return 0.0
	var eigen := int(ziel.get("seite", 0)) == int(eigene[0].get("seite", -1)) if not eigene.is_empty() else not feinde.has(ziel)
	var gegner: Array = feinde if eigen else eigene
	if gegner.is_empty(): return 0.0
	var austeilen := bedrohung(ziel, gegner)                  # was das Ziel je Zug anrichtet
	var einstecken := gefahr(ziel.get("feld", Vector2i.ZERO), ziel, gegner)   # was es je Zug aushält
	var mods: Dictionary = e.get("modifiers", {})
	var w := 0.0
	if mods.has("attack"): w += absf(float(mods.attack)) * WERT_JE_PUNKT * austeilen
	if mods.has("defence"): w += absf(float(mods.defence)) * WERT_JE_PUNKT * einstecken
	if mods.has("initiative_pct"): w += absf(float(mods.initiative_pct)) / 100.0 * austeilen
	if mods.has("damage_pct"): w += absf(float(mods.damage_pct)) / 100.0 * austeilen
	if mods.has("min_t") or mods.has("max_t"): w += WERT_SEGEN_FLUCH * austeilen
	if mods.has("luck"): w += absf(float(mods.luck)) * WERT_JE_MORAL * austeilen
	if mods.has("morale"): w += absf(float(mods.morale)) * WERT_JE_MORAL * austeilen
	if mods.has("ranged_taken_pct"): w += 0.5 * absf(float(mods.ranged_taken_pct)) / 100.0 * einstecken
	if mods.has("dot"): w += float(mods.dot) * wert_je_tp(ziel)
	if mods.has("lifesteal_pct"): w += 0.5 * float(mods.lifesteal_pct) / 100.0 * austeilen
	if mods.has("regen_pct"):
		var angeschlagen := int(ziel.get("tp_spitze", 0)) < int(ziel.get("tp_je", 1))
		w += float(mods.regen_pct) / 100.0 * float(ziel.get("tp_je", 1)) * wert_je_tp(ziel) * (1.0 if angeschlagen else 0.3)
	if mods.has("forget_pct"): w += (float(mods.forget_pct) * austeilen) if bool(ziel.get("schuetze", false)) else 0.0
	if mods.has("blind"): w += austeilen
	w *= maxf(1.0, dauer)
	if not eigen: w *= 1.0 - Rules_Magic.resistance(abilities)
	return w

# ------------------------------------------ Aktivierte Handlungen (§8.4, K-190)
## Wert einer aktivierten Handlung und ihr bestes Ziel. Die Handlung kommt fertig aus
## `Rules_Kampf.einsetzbare` -- mit `ziel` (Zielart) und `wirkung` (Art und Parameter).
##
## **Alle Gewichte hier sind [Annahme].** Sie schätzen in derselben Währung wie der Rest
## dieser Datei (Power je Trefferpunkt), damit eine Handlung mit einem Angriff vergleichbar
## wird. Genauer ginge nur, wenn die KI die Wirkung selbst ausrechnete -- das hieße, die
## halbe Kampfrechnung ein zweites Mal zu führen.
static func _handlungs_wahl(ich: Dictionary, h: Dictionary, feinde: Array, alle: Array,
		g: Dictionary, effekt: float = WERT_HANDLUNG_EFFEKT) -> Dictionary:
	var w: Dictionary = h.get("wirkung", {})
	var art := str(w.get("art", ""))
	var zielart := str(h.get("ziel", "feind"))
	# K-450: Art und Reichweite des Ziels stehen in der Handlung -- ohne sie wählte die KI Ziele, die der Kern
	# ablehnt (vertaner Zug) oder gar nicht meinen darf (der Zyklop als „Goblin“-Opfer).
	var nur := str(h.get("ziel_kreatur", "")).to_upper()
	var reich := int(w.get("reichweite", 0))
	var eigene: Array = []
	for s in alle:
		if int(s.get("seite", 0)) == int(ich.get("seite", 0)) and int(s.get("anzahl", 0)) > 0:
			eigene.append(s)
	var leer := {"art": "verteidigen", "ziel": "", "feld": ich.get("feld", Vector2i.ZERO), "wert": -INF}

	# Wieviel ist ein Trefferpunkt auf der jeweiligen Seite wert?
	var bestes = null
	var bester := -INF
	match zielart:
		"feind":
			for f in feinde:
				if not _ziel_taugt(ich, f, nur, reich): continue
				if art == "sprung" and not (w.get("ziele", {}) as Dictionary).has(str(f.get("id", ""))): continue   # K-630
				# K-957: Streufeuer nur auf Ziele, die der Schuss erreicht (lage.schuss), mit dessen Entfernungsfaktor
				if art == "streuschuss" and w.has("schuss_mult") and not (w.schuss_mult as Dictionary).has(str(f.get("id", ""))): continue
				var wert := _handlungs_nutzen(ich, f, art, w, g, false, effekt)
				if art == "streuschuss": wert += _streuschuss_umfeld(ich, f, w, feinde, alle, g)   # K-957
				if wert > bester: bester = wert; bestes = f
		"eigener_toter":
			# I-941: nur ganz gefallene eigene Stapel, die der Kern annimmt (`Rules_Kampf.einsetzbare` -> `tote`)
			for t in h.get("tote", []):
				var wert_t := _toten_nutzen(ich, t, art, w, g)
				if wert_t > bester: bester = wert_t; bestes = t
		"eigener", "beliebig":
			for o in eigene:
				if str(o.get("id", "")) == str(ich.get("id", "")): continue
				if not _ziel_taugt(ich, o, nur, reich): continue
				# I-941: Symbiose nur mit einem Treant, Reparieren nur an Mechanischen -- sonst lehnt der Kern ab, der Zug ist
				# vertan und die Einmal-Fähigkeit bleibt angeboten (Reparieren bis 189 Mal je Kampf, K-893)
				if art == "symbiose" and not _symbiose_ziel(o, w): continue      # K-884 Nr. 13: im Port auch Einhörner
				if bool(w.get("nur_mechanisch", false)) and not _mechanisch(o): continue
				var wert2 := _handlungs_nutzen(ich, o, art, w, g, true, effekt)
				if wert2 > bester: bester = wert2; bestes = o
		"selbst":
			bester = _handlungs_nutzen(ich, ich, art, w, g, true, effekt)
			bestes = ich
			# K-884/I-937 [Annahme: Port-Strategie]: Unsichtbarkeit nur, wenn ein Schütze des Gegners sie sonst treffen kann
			# (Schattenherrin vorher −0,035, der Zug fehlte und die Tarnung wurde nicht genutzt, K-887).
			if art == "eigen" and str(w.get("id", "")) == "Invisibility" \
					and not feinde.any(func(f): return bool(f.get("schuetze", false)) and bool(f.get("schuss_bereit", false))):
				bester = 0.0
		"feld":
			# K-500: "feld" ist NICHT "selbst" -- vorher stürzte der Königsgreif auf sein eigenes Feld und
			# vertat den Zug (9 von 38 Handlungen im Befundkampf aus K-490). Der Kern trifft, wer beim Einschlag
			# auf dem Zielfeld steht (sturzangriff) bzw. alles im 3x3 darum (wolke) -- die KI wählt also ein
			# Feld, nicht sich selbst. Je Wirkungsart einzeln, mit eigenem [Annahme] (07_gameKI/README.md).
			match art:
				"sturzangriff":
					# Sturzangriff/-flug (ABILITY_BATTLE_DIVE, ABILITY_PACK_DIVE): der Einschlag kommt erst zum
					# nächsten eigenen Zug und trifft, wer dann dort steht. Sinnvoll nur gegen einen Gegner, der
					# voraussichtlich stehen bleibt -- ein Schütze, der noch schießen kann [Annahme]; sonst ist
					# der gewöhnliche, sofortige Angriff sicherer. Bewertet wie ein normaler Treffer auf ihn.
					for f in feinde:
						if int(w.get("mindestzahl", 0)) > int(ich.get("anzahl", 0)): break   # I-941: Sturzflug erst ab 5
						if not bool(f.get("schuetze", false)) or not bool(f.get("schuss_bereit", true)): continue
						var wert3 := _handlungs_nutzen(ich, f, art, w, g, false, effekt)
						if wert3 > bester: bester = wert3; bestes = f
				"wolke":
					# Sturm Herbeirufen (ABILITY_CALL_STORM): der Kern trifft blind alle Stapel im 3x3 um das
					# Zielfeld, eigene wie fremde (_aktiviert_wirken kennt hier keinen Seitencheck). Mittelpunkt
					# auf einem Feind, eigene Stapel in der Fläche zählen negativ [Annahme, wie `zauber_wert` es
					# für flächenwirksame Zauber hält].
					for f in feinde:
						var wert4 := _wolken_wert(ich, f.get("feld", Vector2i.ZERO), w, feinde, eigene, g)
						if wert4 > bester: bester = wert4; bestes = f
				_:
					# ABILITY_SET_SNARES: die Wirkung ist im Kern "offen" (unsichtbare Falle -- der Port führt
					# keine Kartenobjekte im Kampf); die KI benutzt die Fähigkeit nicht [Annahme].
					pass
	if bestes == null or bester <= 0.0: return leer
	return {"art": "faehigkeit", "id": str(h.get("id", "")), "ziel": str(bestes.get("id", "")),
		"feld": bestes.get("feld", ich.get("feld", Vector2i.ZERO)), "wert": bester,
		"modus": str(g.get("modus", ""))}


## I-941: Was eine Handlung auf einen ganz gefallenen eigenen Stapel `t` bringt (Einträge aus `einsetzbare` -> `tote`),
## mit denselben Mengen wie der Kern (`Rules_Kampf._aktiviert_wirken`). Gewichte wie bisher [Annahme]: ein zurückgeholter
## oder gerufener Stapel zählt halb, die eigene Heilung des Aasfressers wie jede Heilung. 0, wenn nichts ankommt.
static func _toten_nutzen(ich: Dictionary, t: Dictionary, art: String, w: Dictionary, g: Dictionary) -> float:
	var n := int(ich.get("anzahl", 0))
	var tp_je := int(t.get("tp_je", 1))
	var je_tp := wert_je_tp(t)
	match art:
		"erwecken_stapel":
			var tp_gesamt := maxi(1, int(w.get("tp_je_kreatur", 1))) * n
			if int(t.get("anzahl", 0)) > 0:
				# K-884 Nr. 14 (Port): ein lebender, stark geschwächter Stapel -- was von der Heilung ankommt, halb gewichtet
				var fehlt_l := int(t.get("start_anzahl", 0)) * tp_je - gesamt_tp(t)
				return float(g.angriff) * float(mini(tp_gesamt, maxi(0, fehlt_l))) * je_tp * 0.5
			var zahl := mini(int(t.get("start_anzahl", 0)), int(tp_gesamt / maxi(1, tp_je)))
			return float(g.angriff) * float(zahl * tp_je) * je_tp * 0.5
		"beschwoeren":
			var je_stueck := maxi(1, int(w.get("tp_je_stueck", 1)))
			var anzahl := mini(int(w.get("je_rufer", 1)) * n, int(int(t.get("start_anzahl", 0)) * tp_je / je_stueck))
			return float(g.angriff) * float(maxi(0, anzahl) * je_stueck) * je_tp * 0.5
		"heilen_anteil":
			var heil := int(floor(float(int(t.get("start_anzahl", 0)) * tp_je) * float(w.get("anteil", 0.0))))
			var fehlt := int(ich.get("start_anzahl", n)) * int(ich.get("tp_je", 1)) - gesamt_tp(ich)
			return float(g.angriff) * float(mini(heil, maxi(0, fehlt))) * wert_je_tp(ich)
	return 0.0


## K-884 Nr. 13: Ziel der Symbiose wie `Rules_Kampf._symbiose_ziel` -- Teilwort der Kennung aus `w.ziele` (Original Treant).
static func _symbiose_ziel(o: Dictionary, w: Dictionary) -> bool:
	for teil in w.get("ziele", ["TREANT"]):
		if str(o.get("key", "")).to_upper().contains(str(teil)): return true
	return false


## I-941: mechanisch wie `Rules_Kampf._ist_mechanisch` (Kriegsmaschine oder ABILITY_MECHANICAL).
static func _mechanisch(o: Dictionary) -> bool:
	return str(o.get("maschine", "")) != "" or Array(o.get("abilities", [])).has("ABILITY_MECHANICAL")


## K-450: passt das Ziel zur Handlung? `nur` = verlangte Kreaturenart (Teilwort des Schlüssels, groß), `reich` =
## Reichweite der Wirkung in Feldern (0 = keine Angabe). Ohne Schlüssel im Stapel gilt die Art als unbekannt.
static func _ziel_taugt(ich: Dictionary, o: Dictionary, nur: String, reich: int) -> bool:
	if nur != "" and not str(o.get("key", "")).to_upper().contains(nur): return false
	if reich > 0 and feld_abstand(ich, o) > reich: return false
	return true


## K-957: Das Umfeld des Streufeuers (Zielfeld plus Achterring, Nebenziele mit `anteil`): weitere Feinde im Ring zählen
## anteilig als Nutzen, eigene Stapel im Ring als Verlust (erwarteter Schaden × Anteil, gedeckelt durch ihre
## Trefferpunkte, mit dem Verlustgewicht der Seite). Bis K-957 sah die KI nur das Ziel und schoss ihren Bogenschützen die
## eigenen Bauern zusammen (U-959: zweimal vier gefallene Bauern durch Streufeuer) [Annahme: dieselbe Abwägung wie
## `zauber_wert` für flächenwirksame Zauber].
static func _streuschuss_umfeld(ich: Dictionary, ziel: Dictionary, w: Dictionary, feinde: Array, alle: Array,
		g: Dictionary) -> float:
	var anteil := float(w.get("anteil", Rules_Faehigkeiten.STREUFEUER_ANTEIL)) * _schuss_mult(w, ziel)
	var delta := 0.0
	for o in alle:
		if int(o.get("anzahl", 0)) <= 0: continue
		var id := str(o.get("id", ""))
		if id == str(ich.get("id", "")) or id == str(ziel.get("id", "")): continue
		if feld_abstand(ziel, o) > 1: continue
		if int(o.get("seite", 0)) != int(ich.get("seite", 0)):
			delta += _nutzen(ich, o, anteil, feinde, g)
		else:
			var schaden := minf(erwarteter_schaden(ich, o, anteil), float(gesamt_tp(o)))
			delta -= float(g.verlust) * schaden * wert_je_tp(o)
	return delta


## K-957: der Entfernungsfaktor des Schusses auf `ziel` aus `lage.schuss` (von `wahl` in die Wirkung gelegt), 1 ohne.
static func _schuss_mult(w: Dictionary, ziel: Dictionary) -> float:
	var sm = w.get("schuss_mult")
	if sm is Dictionary and (sm as Dictionary).has(str(ziel.get("id", ""))):
		return float(Dictionary((sm as Dictionary)[str(ziel.get("id", ""))]).get("mult", 1.0))
	return 1.0


## K-500: Bewertung von Sturm Herbeirufen (ABILITY_CALL_STORM, Wirkungsart "wolke") an einem Zielfeld -- die
## einzige Fähigkeit mit Zielart "feld" und Flächenwirkung ohne Seitencheck im Kern (`Rules_Kampf._aktiviert_wirken`,
## "wolke": trifft alles im 3x3, eigene wie fremde). Feinde in der Fläche zählen positiv, eigene Stapel negativ --
## dieselbe Abwägung wie bei `zauber_wert` für flächenwirksame Zauber [Annahme]. Die Dauer geht wie bei
## Statuseffekten (`_effektwert`) nur bis `HORIZONT_ZUEGE` ein, nicht die volle Zauberdauer.
static func _wolken_wert(ich: Dictionary, feld: Vector2i, w: Dictionary, feinde: Array, eigene: Array,
		g: Dictionary) -> float:
	var je_zug := float(w.get("je_kreatur", 0.0)) * float(int(ich.get("anzahl", 0)))
	if je_zug <= 0.0: return -INF
	var gesamt := je_zug * maxf(1.0, minf(float(w.get("runden", 1.0)), HORIZONT_ZUEGE))
	var wert := 0.0
	for f in feinde:
		if feld_abstand({"feld": feld, "groesse": 1}, f) <= 1:
			wert += minf(gesamt, float(gesamt_tp(f))) * wert_je_tp(f)
	for e in eigene:
		if feld_abstand({"feld": feld, "groesse": 1}, e) <= 1:
			wert -= minf(gesamt, float(gesamt_tp(e))) * wert_je_tp(e)
	return float(g.angriff) * wert


## K-951: Wert der Verführung (ABILITY_SEDUCE, Kern K-976/R136) an einem Ziel. Der Kern lässt das Ziel `dauer` Züge für
## die Verführerin kämpfen (`Rules_Kampf.verfuehrung_dauer`: clamp(log2(Macht_eigen / Macht_Ziel) + 1,5; 0; 4), Macht =
## max(1, Power) · Zahl), während sie selbst stillsteht. Die KI rechnet:
## `2 · Restwert · min(dauer, HORIZONT_ZUEGE) / HORIZONT_ZUEGE` -- der Stapel kämpft für uns und nicht mehr gegen uns
## [Annahme: beide Beiträge gleich groß, linear in der Dauer] --, abzüglich des Angriffs, den die Verführerin in
## dieser Zeit ausgelassen hätte (`_nutzen` je Zug × Dauer) [Annahme]. Nicht verführbar (0): Kriegsmaschinen,
## Gedankenkontrollimmune (dieselbe Prüfung wie der Kern: `immunity_reason("Hypnotize")`), Verführer selbst
## (Succubus-Linie), schon Verführte, und Dauer 0.
static func _verfuehrungs_nutzen(ich: Dictionary, ziel: Dictionary, g: Dictionary) -> float:
	if str(ziel.get("maschine", "")) != "": return 0.0
	if Rules_Magic.immunity_reason("Hypnotize", ziel.get("abilities", [])) != "": return 0.0
	if str(ziel.get("key", "")).to_upper().contains("SUCCUBUS"): return 0.0
	if Array(ziel.get("effekte", [])).has("Seduce"): return 0.0
	var m_ich := float(maxi(1, int(ich.get("power", 1))) * int(ich.get("anzahl", 0)))
	var m_ziel := float(maxi(1, int(ziel.get("power", 1))) * int(ziel.get("anzahl", 0)))
	if m_ich <= 0.0 or m_ziel <= 0.0: return 0.0
	var dauer := clampf(log(m_ich / m_ziel) / log(2.0) + 1.5, 0.0, 4.0)
	dauer = float(int(dauer * 1000.0)) / 1000.0         # wie der Kern: auf Tausendstel abgeschnitten
	if dauer <= 0.0: return 0.0
	var horizont := minf(dauer, HORIZONT_ZUEGE)
	var gewinn := 2.0 * float(g.angriff) * stapel_restwert(ziel) * horizont / HORIZONT_ZUEGE
	var ausfall := _nutzen(ich, ziel, 1.0, [ziel], g) * horizont
	return maxf(0.0, gewinn - ausfall)


## Der geschätzte Ertrag einer Wirkungsart an einem Ziel. `freundlich` sagt, ob das Ziel
## auf der eigenen Seite steht -- dann ist der Ertrag Erhalt statt Schaden.
static func _handlungs_nutzen(ich: Dictionary, ziel: Dictionary, art: String, w: Dictionary,
		g: Dictionary, freundlich: bool, effekt: float = WERT_HANDLUNG_EFFEKT) -> float:
	var n := float(int(ich.get("anzahl", 0)))
	var je_tp := wert_je_tp(ziel)
	match art:
		"sprung":
			# K-630: Angriff mit dem Sprungfaktor, abzueglich der dreifachen Vergeltung -- dieselbe Abwaegung wie der
			# Nahkampf in `wahl`, mit den Faktoren aus Rules_Faehigkeiten [Exe] statt 1.
			var sz: Dictionary = (w.get("ziele", {}) as Dictionary).get(str(ziel.get("id", "")), {})
			var felder := float(int(sz.get("felder", Rules_Faehigkeiten.SPRUNG_WEITE_MIN)))
			var f_a := Rules_Faehigkeiten.SPRUNG_ANGRIFF_BASIS + 1.0 + Rules_Faehigkeiten.SPRUNG_JE_FELD * felder
			var wert_s := _nutzen(ich, ziel, f_a, [ziel], g)
			var rest := nach_schaden(ziel, erwarteter_schaden(ich, ziel, f_a))
			if int(rest.anzahl) > 0:
				var zurueck: Dictionary = (ziel as Dictionary).duplicate()
				zurueck["anzahl"] = rest.anzahl
				zurueck["tp_spitze"] = rest.tp_spitze
				var f_v := Rules_Faehigkeiten.SPRUNG_VERGELTUNG_BASIS + 1.0 + Rules_Faehigkeiten.SPRUNG_VERGELTUNG_JE_FELD * felder
				var rueck := minf(erwarteter_schaden(zurueck, ich, f_v), float(gesamt_tp(ich)))
				wert_s -= float(g.verlust) * rueck * wert_je_tp(ich)
			return wert_s
		"manazufuhr", "manaraub":
			# K-640: Mana-Leitung -- das Mana, das beim Helden ankommt (`w.mana`, vom Kern gerechnet), je Punkt
			# WERT_MANA_TP Trefferpunkte des eigenen Stapels [Annahme: ein Manapunkt ist etwa so viel Zauberschaden].
			# K-948: Mana Absaugen ebenso, doppelt gewichtet: es kommt der eigenen Zauberkreatur zu und fehlt dem Feindhelden [Annahme].
			return float(w.get("mana", 0)) * WERT_MANA_TP * je_tp * (2.0 if art == "manaraub" else 1.0)
		"direktschaden":
			# Fester Betrag je eigener Kreatur (Blitze: 30 je Titan).
			var dmg := float(w.get("je_kraft", 0.0)) * n
			return float(g.angriff) * minf(dmg, float(gesamt_tp(ziel))) * je_tp
		"flaechenschaden":
			# Fläche: der Betrag trifft mehrere -- hier nur das beste Ziel, mit einem
			# Zuschlag für die Nachbarn **[Annahme: die Hälfte eines weiteren Ziels]**.
			# ("wolke" hatte hier bis K-500 gestanden -- Zielart "feld" wählt jetzt _wolken_wert.)
			var dmg2 := float(w.get("basis", 0.0)) + float(w.get("je_kreatur", 0.0)) * n
			return float(g.angriff) * minf(dmg2, float(gesamt_tp(ziel))) * je_tp * 1.5
		"streuschuss", "sturzangriff":
			var mult := float(w.get("mult", 1.0)) if art == "sturzangriff" else _schuss_mult(w, ziel)   # K-957
			return _nutzen(ich, ziel, mult, [ziel], g)
		"haeuptlingsorder":
			# Eigener Stapel: er verliert Trefferpunkte und gewinnt Zeitstrahl. Lohnend nur,
			# wenn er mehr wert ist als der Schaden kostet **[Annahme]**.
			var kosten := n * je_tp
			var gewinn := stapel_restwert(ziel) * 0.1
			return float(g.angriff) * maxf(0.0, gewinn - kosten)
		"heilen_je":
			# I-941: Reparieren heilt je Kreatur, mit Auferstehung bis zur Anfangszahl -- gezählt wird, was davon ankommt.
			# Vorher zählte die volle Menge auch an einem unbeschädigten Ziel; der Kern heilte nichts und lehnte ab.
			var menge := int(w.get("je_kreatur", 0)) * int(ich.get("anzahl", 0))
			var fehlt_j := int(ziel.get("start_anzahl", ziel.get("anzahl", 0))) * int(ziel.get("tp_je", 1)) - gesamt_tp(ziel)
			return float(g.angriff) * float(mini(menge, maxi(0, fehlt_j))) * je_tp
		"heilen_voll", "heilen_anteil", "symbiose", "verschlingen":
			# Heilung zählt, was dem Ziel fehlt -- eine volle Heilung an einem vollen
			# Stapel ist wertlos.
			var fehlt := float(int(ziel.get("tp_je", 1)) - int(ziel.get("tp_spitze", 1)))
			if art != "heilen_voll": fehlt += float(w.get("je_kreatur", 0)) * n
			return float(g.angriff) * fehlt * je_tp
		"erwecken_stapel", "beschwoeren":
			# Ein ganzer Stapel zurück oder dazu: sein Restwert, gedeckelt durch die Menge.
			return float(g.angriff) * stapel_restwert(ziel) * 0.5
		"verfuehrung":
			return _verfuehrungs_nutzen(ich, ziel, g)
		"eigen", "zauber", "zufallszauber", "baerengebruell", "aussetzen", "goblin_opfern", "munition_stehlen":
			# K-884/I-937 [Annahme: Port-Strategie, in beiden Arten der Kreaturenfähigkeiten]: drei Dauereinsätze nur, wo sie
			# wirken. Bärengebrüll nicht, solange der Reiter das letzte gelungene noch trägt (Bear_Roar, 2 Züge) -- vorher
			# 9,4 Einsätze je Kampf statt Angriff (K-887). Sabotage nur gegen Mechanische unter der Schwelle des Kerns (`koeff`
			# × eigene TP) -- vorher 7,6 je Kampf ohne mechanisches Ziel. Munition stehlen nur von einem schussbereiten
			# Schützen, der mehr wert ist als der Poltergeist selbst -- vorher auch von Schützen ohne Wert (5,0 je Kampf).
			if art == "baerengebruell" and Array(ich.get("effekte", [])).has("Bear_Roar"): return 0.0
			if art == "aussetzen" and (not _mechanisch(ziel) \
					or float(gesamt_tp(ziel)) - float(w.get("koeff", 1.0)) * float(gesamt_tp(ich)) > -1.0):
				return 0.0
			if art == "munition_stehlen" and (not bool(ziel.get("schuetze", false)) or not bool(ziel.get("schuss_bereit", false)) \
					or stapel_restwert(ziel) < stapel_restwert(ich)):
				return 0.0
			# I-942: Wirbelwind, Unsichtbarkeit -- trägt der Stapel den Effekt schon, ändert ein zweiter Einsatz nichts (wie
			# `_effektwert`). Vorher wählte die Rakshasa Wirbelwind bis zu 397 Mal je Kampf (K-893) [Annahme: Port-Strategie].
			if art == "eigen" and Array(ziel.get("effekte", [])).has(str(w.get("id", ""))): return 0.0
			# Effekte lassen sich hier nicht ausrechnen; bewertet wird ein Anteil dessen,
			# was auf dem Spiel steht **[Annahme: ein Zehntel des Stapelrestwerts]**.
			var basis := stapel_restwert(ziel) * effekt
			return float(g.angriff) * basis * (1.0 if not freundlich else 0.8)
	return 0.0
