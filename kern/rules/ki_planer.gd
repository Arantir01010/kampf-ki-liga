## Rules_KI_Planer (I-948): In welcher Reihenfolge besucht ein Held seine Ziele über mehrere Tage?
##
## Der Suchkern aus dem eigenen Prototyp vom 20./21.11.2026 (planer.py, parallel.py, schnell.cpp), auf flachen Feldern. Er weiß
## nichts von Karte, Held und Zielarten: Der Aufrufer beschreibt die Lage als `Aufgabe` -- je Ziel Wert, Heerzuwachs, Wache, dazu
## die Wegkosten von jedem Ort zu jedem anderen. Heraus kommt eine Besuchsfolge, die ausführt, wer die Regeln des Zugs kennt.
##
## Drei Stufen (`planen`):
##   1. Portfolio: mehrere Suchen (`suchen`), die sich nur darin unterscheiden, welche Wege je Ziel sie behalten, wenn es mehr als
##      `pfade` sind. Ein Weg fällt sonst nur weg, wenn ein anderer zum selben Ziel mindestens so viele Punkte, mindestens so viel
##      Heer und höchstens so viel Zeit hat. Variante 0 zählt nur Punkte -- mehr Varianten machen den Plan nie schlechter.
##   2. Reststrecke: An jeder zweiten Station sucht das Portfolio den Rest neu; über die kürzere Strecke ist es genauer.
##   3. Umbau: einfügen, ersetzen, verschieben, tauschen, umdrehen, entfernen, dann stören und wieder umbauen (`verbessern`).
##
## **Gleiche Eingabe, gleicher Plan** -- auf jedem Rechner, im Netzspiel rechnet jeder die KI selbst nach: keine Uhr, nur gezählte
## Budgets; nur + − · /, Wurzel, floor und fmod in fester Reihenfolge; kein gemeinsamer Bestwert zwischen laufenden Varianten,
## kein fremder Würfel. Alle Funktionen lesen nur ihre Eingaben und dürfen in Arbeitsfäden laufen. Diese Datei kennt keine Fäden
## (INV-2): `planen` bekommt einen Verteiler, der f(0) … f(n−1) in beliebiger Reihenfolge rufen darf.
##
## `suchen` und `verbessern` gibt es auch kompiliert (H5Planer, erweiterung/h5kern/src/planer.cpp), bitgleich. Ist die Bibliothek
## da, rechnet sie, sonst diese Datei; sie bleibt Quelle und Rückfall. Wer hier etwas ändert, zieht es dort nach und zählt
## FASSUNG in beiden hoch -- eine ältere Bibliothek wird dann nicht mehr benutzt.
##
## Gegenprobe: tests/regeln/test_ki_planer.gd gegen Pläne des Prototyps (Erzeuger tests/ki_planer_aufgaben.py).
## Ohne `class_name`: `preload("res://rules/ki_planer.gd")` (ein neuer Klassenname fehlt im Klassencache bis zum nächsten Import).
extends RefCounted

const ZIELE_MAX := 64                 ## besuchte Ziele stehen als Bits in einer Zahl
const VERLUST_MODELL := 0             ## Verlust 0,5 · F² / E, wie der Prototyp -- nur für die Gegenprobe
const VERLUST_SCHEIN := 1             ## Scheinkampf des Spiels (Rules_KI.ueberlebensanteil, R105), mit `daempfung`
const SCHWELLE := 1e-9                ## ein Umbau muss mehr bringen als das (Rundung)

## Spannen der Variantengewichte aus dem Prototyp (parallel.py): Heer −0,5 bis 2,5 je Punkt Heerwert, Zeit 0 bis 750 Punkte je
## Tag bei einem mittleren Zielgewinn von rund 220 -- also das 3,4-Fache des mittleren Gewinns `[Annahme: Port-Strategie]`.
const HEER_VON := -0.5
const HEER_BIS := 2.5
const ZEIT_JE_GEWINN := 3.4

## `[Annahme: Port-Strategie; gemessen am Modell des Prototyps, I-948]`: 8 Varianten mit 4 Wegen je Ziel schlagen eine einzelne um
## 2 bis 3 %. 1000 Schritte schneiden bei 48 Zielen und 7 Tagen nie ab (größter Bedarf 748 von 640 Suchen), 200 kosten dort 16 %.
## Stufe 2 bringt rund 1 % und kostet in GDScript das Drei- bis Fünffache, Stufe 3 bringt nichts Nachweisbares, sobald Ziele
## verschwinden: Beide sind aus, bis die KI-Liga anderes zeigt (`rest_schritt` 2 = jede zweite Station, `ketten` > 0).
const VORGABE := {"pfade": 4, "varianten": 8, "schritte": 1000, "rest_schritt": 0,
	"ketten": 0, "stoerungen": 5, "bewertungen": 20000, "saat": 0}

const FASSUNG := 1                    ## wie FASSUNG in planer.cpp
const KLASSE := &"H5Planer"
static var kompiliert_erlaubt := true ## falsch = immer GDScript (Vergleich beider Fassungen)
static var _kompiliert := -1          # −1 ungeprüft, 0 nicht da, 1 benutzbar


## Eine Lage. Ort 0 ist der Standort des Helden (oder ein beliebiger Punkt), Ort 1 … n sind die Ziele; Felder je Ziel haben den
## Index Ort − 1. Nach dem Bau nur noch lesen. Zeit heißt hier: Bewegungspunkte seit Beginn des ersten Plantags.
class Aufgabe:
	extends RefCounted
	var n := 0
	var einmal := PackedFloat64Array()        ## Punkte beim Besuch
	var je_tag := PackedFloat64Array()        ## Punkte je Tag ab dem Folgetag, bis `zahltage`
	var zuwachs := PackedFloat64Array()       ## Heer, das dort dazukommt
	var wache := PackedFloat64Array()         ## Stärke der Wache, 0 = keine
	var mindest := PackedFloat64Array()       ## nötiges Heer, um den Kampf anzunehmen; leer = `wache`
	var daempfung := PackedFloat64Array()     ## Anteil der Verluste, der zählt (VERLUST_SCHEIN: 1 oder 0,25); leer = 1
	var frist := PackedFloat64Array()         ## späteste Ankunft; leer = keine Fristen
	var erste := PackedByteArray()            ## 1 = darf erster Schritt sein; leer = alle
	var kosten := PackedFloat64Array()        ## (n+1)·(n+1), Zeile = von, Spalte = nach, INF = kein Weg
	var sperre := PackedByteArray()           ## (n+1)·(n+1): Ort der Wache, die vorher fallen muss, 0 = frei; leer = alles frei
	var tagesbewegung := 1.0
	var heer_gewicht := 1.0                   ## Punkte je Einheit Heer am Ende des Plans
	var verlust := VERLUST_MODELL
	var start_ort := 0
	var start_zeit := 0.0                     ## heute schon verbrauchte Bewegungspunkte
	var start_heer := 0.0
	var besucht := 0                          ## Bit Ort − 1
	var ende := 0.0                           ## so lange darf der Plan dauern
	var zahltage := 0                         ## `je_tag` zahlt bis zu diesem Tag

	## Passen die Felder zusammen? Eine Aufgabe, die das nicht tut, bekommt einen leeren Plan.
	func gueltig() -> bool:
		var q := (n + 1) * (n + 1)
		for f in [einmal, je_tag, zuwachs, wache]:
			if f.size() != n: return false
		for f in [mindest, daempfung, frist, erste]:
			if not f.is_empty() and f.size() != n: return false
		return n >= 0 and n <= ZIELE_MAX and kosten.size() == q and (sperre.is_empty() or sperre.size() == q) \
			and start_ort >= 0 and start_ort <= n and tagesbewegung > 0.0

	## Alle Felder in der Reihenfolge, in der planer.cpp sie liest. Die gepackten Felder werden geteilt, nicht kopiert.
	func felder() -> Array:
		return [n, start_ort, zahltage, verlust, besucht, tagesbewegung, heer_gewicht, start_zeit, start_heer, ende,
			einmal, je_tag, zuwachs, wache, mindest, daempfung, frist, kosten, erste, sperre]

	## Der Tag eines Zeitpunkts, gezählt ab 0: ganzzahlige Division wie im Prototyp (nicht floor(zeit / tagesbewegung), das
	## rundet an der Tagesgrenze anders). Eine Zeit vor Beginn zählt zum ersten Tag.
	func tag(zeit: float) -> int:
		var d := (zeit - fmod(zeit, tagesbewegung)) / tagesbewegung
		var f := floorf(d)
		if d - f > 0.5: f += 1.0
		return maxi(0, int(f))

	## Reicht das Heer für die Wache von Ziel i (Ort − 1)?
	func nimmt_an(h: float, i: int) -> bool:
		return wache[i] <= 0.0 or h >= (wache[i] if mindest.is_empty() else mindest[i])

	## Heer nach dem Kampf gegen die Wache (> 0) von Ziel i; angenommen ist er schon.
	func nach_kampf(h: float, i: int) -> float:
		var w := wache[i]
		if verlust == VERLUST_MODELL:
			return h - 0.5 * w * w / h
		# R105 in derselben Rechenfolge wie Rules_KI.ueberlebensanteil (verlustfrei ab zehnfacher Stärke); der Regeltest vergleicht
		if h >= 10.0 * w: return h
		if h <= w: return 0.0
		var v := h / w
		return h * (1.0 - (1.0 if daempfung.is_empty() else daempfung[i]) * (1.0 - sqrt(1.0 - 1.0 / (v * v))))

	## Ein Schritt nach Ort j: [Zeit, Heer, Wertzuwachs], leer = nicht möglich. `suchen` und `_Umbau.bewerten` rechnen dasselbe
	## ausgeschrieben, dort zählt jeder Aufruf -- wer hier ändert, ändert dort (der Regeltest vergleicht).
	func schritt(ort: int, zeit: float, heer: float, maske: int, j: int, erster: bool) -> PackedFloat64Array:
		if j < 1 or j > n or (maske >> (j - 1)) & 1: return PackedFloat64Array()
		var i := j - 1
		var feld := ort * (n + 1) + j
		if erster and not erste.is_empty() and erste[i] == 0: return PackedFloat64Array()
		if not sperre.is_empty() and sperre[feld] != 0 and not (maske >> (sperre[feld] - 1)) & 1: return PackedFloat64Array()
		var t := zeit + kosten[feld]
		if t > ende or (not frist.is_empty() and t > frist[i]) or not nimmt_an(heer, i): return PackedFloat64Array()
		var h := nach_kampf(heer, i) if wache[i] > 0.0 else heer
		h += zuwachs[i]
		var gewinn := einmal[i]
		if je_tag[i] != 0.0: gewinn += je_tag[i] * float(maxi(0, zahltage - 1 - tag(t)))
		return PackedFloat64Array([t, h, gewinn])

	## Dieselbe Aufgabe von einem späteren Standpunkt aus; die Felder bleiben geteilt.
	func ab(ort: int, zeit: float, heer: float, maske: int) -> Aufgabe:
		var b := Aufgabe.new()
		b.n = n
		b.einmal = einmal
		b.je_tag = je_tag
		b.zuwachs = zuwachs
		b.wache = wache
		b.mindest = mindest
		b.daempfung = daempfung
		b.frist = frist
		b.kosten = kosten
		b.sperre = sperre
		b.tagesbewegung = tagesbewegung
		b.heer_gewicht = heer_gewicht
		b.verlust = verlust
		b.ende = ende
		b.zahltage = zahltage
		b.start_ort = ort
		b.start_zeit = zeit
		b.start_heer = heer
		b.besucht = maske
		return b


## Den Plan Schritt für Schritt nachrechnen: {gueltig, punkte, zeit, heer, wert} -- die drei Felder haben einen Eintrag mehr als
## der Plan, Nummer 0 ist der Start. `gueltig` ist falsch ab dem ersten unmöglichen Schritt, die Felder enden davor.
static func nachspielen(a: Aufgabe, weg: PackedInt32Array) -> Dictionary:
	var zeiten := PackedFloat64Array([a.start_zeit])
	var heere := PackedFloat64Array([a.start_heer])
	var werte := PackedFloat64Array([0.0])
	var ort := a.start_ort
	var maske := a.besucht
	var gut := a.gueltig()
	if gut:
		for i in weg.size():
			var s := a.schritt(ort, zeiten[i], heere[i], maske, weg[i], i == 0)
			if s.is_empty():
				gut = false
				break
			zeiten.append(s[0])
			heere.append(s[1])
			werte.append(werte[i] + s[2])
			ort = weg[i]
			maske |= 1 << (ort - 1)
	return {"gueltig": gut, "punkte": werte[-1] + a.heer_gewicht * heere[-1], "zeit": zeiten, "heer": heere, "wert": werte}


# ---------------------------------------------------------------- die kompilierte Fassung
## Rechnet H5Planer? Geprüft wird einmal je Lauf und nur im Hauptfaden, weil dabei die Bibliothek geladen werden kann (über
## Rules_Kampf, dieselbe wie der Kampfkern). Ein Arbeitsfaden, der vorher fragt, rechnet in GDScript -- mit demselben Ergebnis.
static func kompiliert_da() -> bool:
	if _kompiliert < 0 and OS.get_thread_caller_id() == OS.get_main_thread_id():
		_kompiliert = 0                              # während der Selbstprobe rechnet `suchen` in GDScript
		if Rules_Kampf._h5kern_da() and ClassDB.class_exists(KLASSE) \
				and int(ClassDB.class_call_static(KLASSE, &"fassung")) == FASSUNG and _selbstprobe():
			_kompiliert = 1
	return _kompiliert == 1 and kompiliert_erlaubt


## Eine kleine Lage mit allen Feldern in beiden Fassungen: Rechnet die Bibliothek auf diesem Rechner anders, bleibt sie aus --
## im Netzspiel vergleicht niemand die Bibliotheken.
static func _selbstprobe() -> bool:
	var a := Aufgabe.new()
	a.n = 8
	for i in a.n:
		a.einmal.append(37.0 * i / 7.0)
		a.je_tag.append(11.3 if i % 3 == 0 else 0.0)
		a.zuwachs.append(13.7 if i % 4 == 1 else 0.0)
		a.wache.append(29.1 * i if i % 2 == 0 else 0.0)
		a.mindest.append(a.wache[i] * 1.1)
		a.daempfung.append(0.25 if i == 4 else 1.0)
		a.frist.append(INF if i < 6 else 1900.5)
		a.erste.append(0 if i == 2 else 1)
	for u in a.n + 1:
		for v in a.n + 1:
			a.kosten.append(absf(float(u * 7 % 9) - float(v * 7 % 9)) * 171.3 + absf(float(u - v)) * 33.1)
			a.sperre.append(1 if v == 8 and u > 1 else 0)
	a.tagesbewegung = 1000.0
	a.verlust = VERLUST_SCHEIN
	a.start_heer = 103.3
	a.start_zeit = 211.7
	a.ende = 4000.0
	a.zahltage = 4
	var f := a.felder()
	for g in [[0.0, 0.0], [1.3, 0.21]]:
		if ClassDB.class_call_static(KLASSE, &"suchen", f, 2, g[0], g[1], 200) != suchen(a, 2, g[0], g[1], 200): return false
	var anfang := PackedInt32Array([3, 1])
	return ClassDB.class_call_static(KLASSE, &"verbessern", f, anfang, 2, 948, 300) == verbessern(a, anfang, 2, 948, 300)


# ---------------------------------------------------------------- Stufe 1: Suchen
## Glied `nummer` der Halton-Folge zur Basis `basis` in [0, 1): verteilt die Gewichte gleichmäßig ohne Würfel.
static func _halton(nummer: int, basis: int) -> float:
	var wert := 0.0
	var teil := 1.0 / float(basis)
	while nummer > 0:
		wert += teil * float(nummer % basis)
		nummer = nummer / basis
		teil /= float(basis)
	return wert


## Gewichte der Varianten als [Heer, Zeit, Heer, Zeit, …]; Variante 0 ist (0, 0). Die ersten m von `anzahl` sind immer dieselben.
## `zeit_spanne`: höchster Abzug je Tag in Punkten (Prototyp 750; im Spiel ZEIT_JE_GEWINN · mittlerer Zielgewinn).
static func gewichte(anzahl: int, zeit_spanne: float, tagesbewegung: float, heer_gewicht: float = 1.0) -> PackedFloat64Array:
	var aus := PackedFloat64Array([0.0, 0.0])
	for i in range(1, anzahl):
		aus.append((HEER_VON + (HEER_BIS - HEER_VON) * _halton(i, 2)) * heer_gewicht)
		aus.append(zeit_spanne * _halton(i, 3) / tagesbewegung)
	return aus


## Die Zeitspanne der Gewichte aus der Aufgabe: ZEIT_JE_GEWINN · mittlerer positiver Gewinn der offenen Ziele bei Besuch am
## ersten Tag (Heerzuwachs zählt mit). Ohne sie wären die Varianten im Maßstab des Spiels (Zehntausende Punkte) fast gleich.
static func zeit_spanne(a: Aufgabe) -> float:
	var summe := 0.0
	var zahl := 0
	for i in a.n:
		if a.besucht & (1 << i): continue
		var g := a.einmal[i] + a.je_tag[i] * float(maxi(0, a.zahltage - 1)) + a.heer_gewicht * a.zuwachs[i]
		if g > 0.0:
			summe += g
			zahl += 1
	return ZEIT_JE_GEWINN * summe / float(zahl) if zahl > 0 else 0.0


## Eine Suche: Teilpläne in der Reihenfolge ihrer Dauer, je Ziel höchstens `pfade` (0 = beliebig viele). Sind es mehr, fällt der
## mit dem kleinsten Punkte + g_heer · Heer − g_zeit · Zeit weg. `schritte` begrenzt die weiterverfolgten Teilpläne (−1 = ohne
## Grenze); dann gilt der beste Plan bis dahin. {weg, punkte, schritte, abgebrochen}
static func suchen(a: Aufgabe, pfade: int, g_heer: float, g_zeit: float, schritte: int = -1) -> Dictionary:
	if not a.gueltig():
		return {"weg": PackedInt32Array(), "punkte": a.heer_gewicht * a.start_heer, "schritte": 0, "abgebrochen": false}
	if kompiliert_da(): return ClassDB.class_call_static(KLASSE, &"suchen", a.felder(), pfade, g_heer, g_zeit, schritte)
	var einmal := a.einmal
	var je_tag := a.je_tag
	var zuwachs := a.zuwachs
	var wache := a.wache
	var mindest := a.wache if a.mindest.is_empty() else a.mindest
	var frist := a.frist
	var befristet := not frist.is_empty()
	var erste := a.erste
	var kosten := a.kosten
	var sperre := a.sperre
	var gesperrt := not sperre.is_empty()
	var gewicht := a.heer_gewicht
	var ende := a.ende
	var letzter := a.zahltage - 1
	var breite := a.n + 1
	# Teilpläne als Spalten; Nummer 0 ist der Start
	var l_ort := PackedInt32Array([a.start_ort])
	var l_von := PackedInt32Array([-1])
	var l_zeit := PackedFloat64Array([a.start_zeit])
	var l_heer := PackedFloat64Array([a.start_heer])
	var l_wert := PackedFloat64Array([0.0])
	var l_punkte := PackedFloat64Array([gewicht * a.start_heer])
	var l_maske := PackedInt64Array([a.besucht])
	var l_tot := PackedByteArray([0])
	var je_ziel: Array[PackedInt32Array] = []       # die behaltenen Teilpläne je Ort, der jüngste hinten
	je_ziel.resize(breite)
	# Warteschlange als Haufen nach (Zeit, Nummer): die Nummer wächst mit der Einreihung, die Ordnung ist also vollständig
	var w_zeit := PackedFloat64Array([a.start_zeit])
	var w_plan := PackedInt32Array([0])
	var bester := 0
	var getan := 0
	var abgebrochen := false
	while not w_zeit.is_empty():
		var cur := w_plan[0]
		var rest := w_zeit.size() - 1
		var xz := w_zeit[rest]
		var xp := w_plan[rest]
		w_zeit.resize(rest)
		w_plan.resize(rest)
		if rest > 0:                                 # den letzten Eintrag von der Spitze aus einsinken lassen
			var o := 0
			while true:
				var c := 2 * o + 1
				if c >= rest: break
				if c + 1 < rest and (w_zeit[c + 1] < w_zeit[c] or (w_zeit[c + 1] == w_zeit[c] and w_plan[c + 1] < w_plan[c])): c += 1
				if w_zeit[c] > xz or (w_zeit[c] == xz and w_plan[c] > xp): break
				w_zeit[o] = w_zeit[c]
				w_plan[o] = w_plan[c]
				o = c
			w_zeit[o] = xz
			w_plan[o] = xp
		if l_tot[cur] != 0: continue
		if schritte >= 0 and getan >= schritte:
			abgebrochen = true
			break
		getan += 1
		var zeit0 := l_zeit[cur]
		var heer0 := l_heer[cur]
		var wert0 := l_wert[cur]
		var maske := l_maske[cur]
		var zeile := l_ort[cur] * breite
		var waehlt := cur == 0 and not erste.is_empty()
		for j in range(1, breite):
			var i := j - 1
			if (maske >> i) & 1: continue
			var t := zeit0 + kosten[zeile + j]
			if t > ende: continue
			if befristet and t > frist[i]: continue
			if waehlt and erste[i] == 0: continue
			if gesperrt:
				var s := sperre[zeile + j]
				if s != 0 and not (maske >> (s - 1)) & 1: continue
			var h := heer0
			if wache[i] > 0.0:
				if h < mindest[i]: continue
				h = a.nach_kampf(h, i)
			h += zuwachs[i]
			var gewinn := einmal[i]
			if je_tag[i] != 0.0: gewinn += je_tag[i] * float(maxi(0, letzter - a.tag(t)))
			var v := wert0 + gewinn
			var p := v + gewicht * h
			# behalten oder verwerfen
			var alle := je_ziel[j]
			var unterlegen := false
			for s in alle:
				if l_punkte[s] >= p and l_zeit[s] <= t and l_heer[s] >= h:
					unterlegen = true
					break
			if unterlegen: continue
			var bleibt := PackedInt32Array()
			for s in alle:
				if p >= l_punkte[s] and t <= l_zeit[s] and h >= l_heer[s]: l_tot[s] = 1
				else: bleibt.append(s)
			if pfade > 0 and bleibt.size() >= pfade:
				# der schlechteste fällt weg: kleinster Schlüssel, dann späteste Ankunft, dann der ältere
				var platz := 0
				var k_min := INF
				var t_min := 0.0
				for q in bleibt.size():
					var s := bleibt[q]
					var k := l_punkte[s] + g_heer * l_heer[s] - g_zeit * l_zeit[s]
					if q == 0 or k < k_min or (k == k_min and l_zeit[s] > t_min):
						platz = q
						k_min = k
						t_min = l_zeit[s]
				var k_neu := p + g_heer * h - g_zeit * t
				if k_neu < k_min or (k_neu == k_min and t > t_min):
					je_ziel[j] = bleibt                  # der neue ist es selbst
					continue
				l_tot[bleibt[platz]] = 1
				bleibt.remove_at(platz)
			var neu := l_ort.size()
			bleibt.append(neu)
			je_ziel[j] = bleibt
			l_ort.append(j)
			l_von.append(cur)
			l_zeit.append(t)
			l_heer.append(h)
			l_wert.append(v)
			l_punkte.append(p)
			l_maske.append(maske | (1 << i))
			l_tot.append(0)
			var u := w_zeit.size()                       # einreihen: von unten aufsteigen; `neu` ist die höchste Nummer
			w_zeit.append(t)
			w_plan.append(neu)
			while u > 0:
				var e := (u - 1) >> 1
				if w_zeit[e] <= t: break
				w_zeit[u] = w_zeit[e]
				w_plan[u] = w_plan[e]
				u = e
			w_zeit[u] = t
			w_plan[u] = neu
			if p > l_punkte[bester] or (p == l_punkte[bester] and t < l_zeit[bester]): bester = neu
	var weg := PackedInt32Array()
	var l := bester
	while l_von[l] != -1:
		weg.append(l_ort[l])
		l = l_von[l]
	weg.reverse()
	return {"weg": weg, "punkte": l_punkte[bester], "schritte": getan, "abgebrochen": abgebrochen}


## Welches Ergebnis gilt: die meisten Punkte, bei Gleichstand die kleinere Nummer. −1 ohne Ergebnisse.
static func bester_von(ergebnisse: Array) -> int:
	var b := -1
	for i in ergebnisse.size():
		if b < 0 or float(ergebnisse[i].punkte) > float(ergebnisse[b].punkte): b = i
	return b


## Alle Varianten rechnen und die beste nehmen: {weg, punkte, schritte (Summe), abgebrochen (irgendeine), variante}.
## `verteiler` (int anzahl, Callable f): ruft f(0) … f(anzahl − 1), gleich in welcher Reihenfolge und in welchem Faden, und kehrt
## zurück, wenn alle fertig sind -- etwa `Faeden.alle`. Leer = der Reihe nach.
static func portfolio(a: Aufgabe, pfade: int, g: PackedFloat64Array, schritte: int = -1, verteiler := Callable()) -> Dictionary:
	var ergebnisse: Array = []
	ergebnisse.resize(g.size() / 2)                  # jeder Auftrag schreibt nur seinen Platz
	_verteilen(ergebnisse.size(), func(i: int) -> void: ergebnisse[i] = suchen(a, pfade, g[2 * i], g[2 * i + 1], schritte), verteiler)
	var b := bester_von(ergebnisse)
	if b < 0:
		return {"weg": PackedInt32Array(), "punkte": a.heer_gewicht * a.start_heer, "schritte": 0, "abgebrochen": false, "variante": -1}
	var summe := 0
	var ab := false
	for e in ergebnisse:
		summe += int(e.schritte)
		ab = ab or bool(e.abgebrochen)
	return {"weg": ergebnisse[b].weg, "punkte": ergebnisse[b].punkte, "schritte": summe, "abgebrochen": ab, "variante": b}


static func _verteilen(anzahl: int, f: Callable, verteiler: Callable) -> void:
	if verteiler.is_valid() and anzahl > 1:
		verteiler.call(anzahl, f)
	else:
		for i in anzahl: f.call(i)


# ---------------------------------------------------------------- Stufe 2: Reststrecke
## Den Plan an jeder `schritt`-ten Station auftrennen und den Rest neu suchen; übernommen wird nur, was den ganzen Plan besser
## macht. Die Stationen hängen voneinander ab und laufen nacheinander, die Varianten je Station gehen an den Verteiler.
## {weg, punkte, schritte, abgebrochen}
static func reststrecke(a: Aufgabe, start: PackedInt32Array, pfade: int, g: PackedFloat64Array, schritte: int = -1, schritt: int = 2,
		verteiler := Callable()) -> Dictionary:
	var weg := start
	var lage := nachspielen(a, weg)
	var getan := 0
	var ab := false
	var i := schritt
	while schritt > 0 and bool(lage.gueltig) and i < weg.size():
		var maske := a.besucht
		for k in i: maske |= 1 << (weg[k] - 1)
		var r := portfolio(a.ab(weg[i - 1], lage.zeit[i], lage.heer[i], maske), pfade, g, schritte, verteiler)
		getan += int(r.schritte)
		ab = ab or bool(r.abgebrochen)
		if float(lage.wert[i]) + float(r.punkte) > float(lage.punkte) + SCHWELLE:
			weg = weg.slice(0, i) + PackedInt32Array(r.weg)
			lage = nachspielen(a, weg)
		i += schritt
	return {"weg": weg, "punkte": lage.punkte, "schritte": getan, "abgebrochen": ab}


# ---------------------------------------------------------------- Stufe 3: Umbau
## Eine Kette: den Plan umbauen, bis nichts mehr hilft, dann `stoerungen`-mal stören und wieder umbauen. Nie schlechter als der
## Anfang, sofern der möglich ist (unmögliche Besuche fallen heraus). `bewertungen` begrenzt die geprüften Umbauten (−1 = ohne
## Grenze). {weg, punkte, bewertungen, abgebrochen}
static func verbessern(a: Aufgabe, start: PackedInt32Array, stoerungen: int, saat: int, bewertungen: int = -1) -> Dictionary:
	if not a.gueltig():
		return {"weg": PackedInt32Array(), "punkte": a.heer_gewicht * a.start_heer, "bewertungen": 0, "abgebrochen": false}
	if kompiliert_da(): return ClassDB.class_call_static(KLASSE, &"verbessern", a.felder(), start, stoerungen, saat, bewertungen)
	var u := _Umbau.new()
	u.laufen(a, start, stoerungen, saat, bewertungen)
	return {"weg": u.beste, "punkte": u.beste_punkte, "bewertungen": u.getan, "abgebrochen": u.leer}


## Saat der Kette `kette`; `saat` kommt vom Aufrufer, nie aus einem gemeinsamen Würfel.
static func kettensaat(saat: int, kette: int) -> int:
	return saat + 0x51ED270B0A1F * (kette + 1)


class _Umbau:
	extends RefCounted
	var a: Aufgabe
	var plan := PackedInt32Array()
	var lage: Dictionary = {}                   # `nachspielen` des Plans: die Lage vor jedem Besuch
	var masken := PackedInt64Array()            # besuchte Ziele vor jedem Besuch
	var frei := PackedInt32Array()              # noch nicht besuchte Ziele, aufsteigend
	var punkte := 0.0
	var beste := PackedInt32Array()
	var beste_punkte := 0.0
	var getan := 0
	var grenze := -1
	var leer := false                           # das Budget ist verbraucht
	var _zustand := 0

	func laufen(aufgabe: Aufgabe, start: PackedInt32Array, stoerungen: int, saat: int, bewertungen: int) -> void:
		a = aufgabe
		grenze = bewertungen
		_zustand = saat
		uebernehmen(start)
		while einmal(): pass
		beste = plan
		beste_punkte = punkte
		for r in stoerungen:
			if leer: break
			var alt := plan
			var alt_punkte := punkte
			stoeren()
			while einmal(): pass
			if punkte > beste_punkte:
				beste_punkte = punkte
				beste = plan
			if punkte < alt_punkte: uebernehmen(alt)

	## splitmix64, Rest ohne Vorzeichen (GDScript kennt nur vorzeichenbehaftete 64 Bit)
	func wurf(unter: int) -> int:
		_zustand += -7046029254386353131                                         # 0x9E3779B97F4A7C15
		var z := _zustand
		z = (z ^ ((z >> 30) & 0x3FFFFFFFF)) * -4658895280553007687                # 0xBF58476D1CE4E5B9
		z = (z ^ ((z >> 27) & 0x1FFFFFFFFF)) * -7723592293110705685               # 0x94D049BB133111EB
		z = z ^ ((z >> 31) & 0x1FFFFFFFF)
		if z >= 0: return z % unter
		return (((z >> 1) & 0x7FFFFFFFFFFFFFFF) % unter * 2 + (z & 1)) % unter

	## Einen Plan zum aktuellen machen; was darin nicht möglich ist, fällt heraus.
	func uebernehmen(neu: PackedInt32Array) -> void:
		plan = PackedInt32Array()
		masken = PackedInt64Array([a.besucht])
		var zeiten := PackedFloat64Array([a.start_zeit])
		var heere := PackedFloat64Array([a.start_heer])
		var werte := PackedFloat64Array([0.0])
		var ort := a.start_ort
		for j in neu:
			var i := plan.size()
			var s := a.schritt(ort, zeiten[i], heere[i], masken[i], j, i == 0)
			if s.is_empty(): continue
			plan.append(j)
			zeiten.append(s[0])
			heere.append(s[1])
			werte.append(werte[i] + s[2])
			masken.append(masken[i] | (1 << (j - 1)))
			ort = j
		lage = {"zeit": zeiten, "heer": heere, "wert": werte}
		punkte = werte[-1] + a.heer_gewicht * heere[-1]
		frei = PackedInt32Array()
		for j in range(1, a.n + 1):
			if not (masken[-1] >> (j - 1)) & 1: frei.append(j)

	## Punkte eines Kandidaten, der bis zum Platz `ab` mit dem Plan übereinstimmt; −INF, wenn er nicht möglich ist.
	func bewerten(kand: PackedInt32Array, ab: int) -> float:
		getan += 1
		var breite := a.n + 1
		var kosten := a.kosten
		var wache := a.wache
		var mindest := a.wache if a.mindest.is_empty() else a.mindest
		var befristet := not a.frist.is_empty()
		var gesperrt := not a.sperre.is_empty()
		var ende := a.ende
		var ort := a.start_ort if ab == 0 else plan[ab - 1]
		var t: float = lage.zeit[ab]
		var h: float = lage.heer[ab]
		var v: float = lage.wert[ab]
		var maske := masken[ab]
		if ab == 0 and not a.erste.is_empty() and not kand.is_empty() and a.erste[kand[0] - 1] == 0: return -INF
		for q in range(ab, kand.size()):
			var j := kand[q]
			var i := j - 1
			t += kosten[ort * breite + j]
			if t > ende: return -INF
			if befristet and t > a.frist[i]: return -INF
			if gesperrt:
				var s := a.sperre[ort * breite + j]
				if s != 0 and not (maske >> (s - 1)) & 1: return -INF
			if wache[i] > 0.0:
				if h < mindest[i]: return -INF
				h = a.nach_kampf(h, i)
			h += a.zuwachs[i]
			var gewinn := a.einmal[i]
			if a.je_tag[i] != 0.0: gewinn += a.je_tag[i] * float(maxi(0, a.zahltage - 1 - a.tag(t)))
			v += gewinn
			maske |= 1 << i
			ort = j
		return v + a.heer_gewicht * h

	func versuch(kand: PackedInt32Array, ab: int) -> bool:
		if grenze >= 0 and getan >= grenze:
			leer = true
			return false
		if bewerten(kand, ab) > punkte + SCHWELLE:
			uebernehmen(kand)
			return true
		return false

	## Ein Durchgang durch alle Umbauten; wahr, sobald einer geholfen hat -- dann beginnt der nächste von vorn.
	func einmal() -> bool:
		var l := plan.size()
		for u in frei:                              # einfügen
			for q in l + 1:
				var c := plan.duplicate()
				c.insert(q, u)
				if versuch(c, q): return true
				if leer: return false
		for q in l:                                 # ersetzen
			for u in frei:
				var c := plan.duplicate()
				c[q] = u
				if versuch(c, q): return true
				if leer: return false
		for i in l:                                 # verschieben
			for j in l:
				if i == j: continue
				var c := plan.duplicate()
				c.remove_at(i)
				c.insert(j, plan[i])
				if versuch(c, mini(i, j)): return true
				if leer: return false
		for i in l - 1:                             # tauschen, Abschnitt umdrehen
			for j in range(i + 1, l):
				var c := plan.duplicate()
				c[i] = plan[j]
				c[j] = plan[i]
				if versuch(c, i): return true
				if j - i >= 2:
					for q in range(i, j + 1): c[q] = plan[i + j - q]
					if versuch(c, i): return true
				if leer: return false
		for q in l:                                 # entfernen
			var c := plan.duplicate()
			c.remove_at(q)
			if versuch(c, q): return true
			if leer: return false
		return false

	## Ein bis drei Besuche streichen, einen freien an zufälliger Stelle einfügen.
	func stoeren() -> void:
		var neu := plan.duplicate()
		for r in 1 + wurf(3):
			if neu.is_empty(): break
			neu.remove_at(wurf(neu.size()))
		if not frei.is_empty():
			var u := frei[wurf(frei.size())]
			neu.insert(wurf(neu.size() + 1), u)
		uebernehmen(neu)


# ---------------------------------------------------------------- alles zusammen
## Der Plan einer Lage, `opts` über VORGABE. Nie schlechter als Stufe 1 allein.
## {weg: PackedInt32Array (Orte), punkte, gewinn (Punkte ohne das Heer vom Start), punkte_stufe1, variante, schritte, bewertungen,
## abgebrochen}. Das Ergebnis hängt nicht davon ab, wie `verteiler` die Aufträge verteilt.
static func planen(a: Aufgabe, opts: Dictionary = {}, verteiler := Callable()) -> Dictionary:
	kompiliert_da()                                  # prüfen, bevor der Verteiler Arbeitsfäden startet
	var o := VORGABE.merged(opts, true)
	var g := gewichte(maxi(1, int(o.varianten)), zeit_spanne(a), a.tagesbewegung, a.heer_gewicht) if a.gueltig() else PackedFloat64Array([0.0, 0.0])
	var p := portfolio(a, int(o.pfade), g, int(o.schritte), verteiler)
	var aus := {"weg": p.weg, "punkte": p.punkte, "gewinn": 0.0, "punkte_stufe1": p.punkte, "variante": p.variante,
		"schritte": p.schritte, "bewertungen": 0, "abgebrochen": p.abgebrochen}
	if int(o.rest_schritt) > 0:
		var r := reststrecke(a, p.weg, int(o.pfade), g, int(o.schritte), int(o.rest_schritt), verteiler)
		aus.weg = r.weg
		aus.punkte = r.punkte
		aus.schritte += int(r.schritte)
		aus.abgebrochen = aus.abgebrochen or bool(r.abgebrochen)
	if int(o.ketten) > 0:
		var ketten: Array = []
		ketten.resize(int(o.ketten))
		var anfang: PackedInt32Array = aus.weg
		_verteilen(ketten.size(), func(i: int) -> void:
			ketten[i] = verbessern(a, anfang, int(o.stoerungen), kettensaat(int(o.saat), i), int(o.bewertungen)), verteiler)
		var b := bester_von(ketten)
		aus.weg = ketten[b].weg
		aus.punkte = ketten[b].punkte
		for k in ketten:
			aus.bewertungen += int(k.bewertungen)
			aus.abgebrochen = aus.abgebrochen or bool(k.abgebrochen)
	aus.gewinn = float(aus.punkte) - a.heer_gewicht * a.start_heer
	return aus
