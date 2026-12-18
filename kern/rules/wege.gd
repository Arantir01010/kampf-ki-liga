## Die Wegsuche der Abenteuerkarte auf flachen Feldern (I-950) -- reine Rechnung ohne Karte, Figur und Knoten (INV-2).
##
## Bis I-950 lief die Ausbreitung der Wegkosten (HeroController.kosten_feld) ueber Dictionaries mit Vector2i-Schluesseln und
## fragte je Nachbarfeld ein Dutzend Funktionen: 35 von 100 Mikrosekunden je Feld allein fuer "sitzt der Held im Schiff?".
## 87 % eines KI-Zugs gingen dort hin [Messung I-950, 16.12.2026: ZK_64_7, acht Tage]. Jetzt beschreibt HeroController sein
## Wissen einmal als Byte je Feld (die Merkmale unten), und hier laeuft nur noch die Suche -- in GDScript oder, wenn die
## Erweiterung gebaut ist, in C++ (erweiterung/h5kern/src/wege.cpp, Klasse H5Wege). Beide geben dasselbe Ergebnis, Feld fuer
## Feld, samt Vorgaenger und Reihenfolge (tests/regeln/test_wege.gd); die GDScript-Fassung bleibt Quelle und Rueckfall.
##
## Alle Funktionen lesen nur ihre Eingaben und geben neue Felder zurueck: Sie duerfen in Arbeitsfaeden laufen.
##
## Das Mass einer Welle ist **eine** Zahl je Feld, `wert` = Zonenfelder · 2^21 + (Pfadklasse −1) · 2^20 + Bewegungspunkte: erst
## die Zonen (A-370, I-500), dann die Pfadklasse (I-995), dann die Punkte -- wie `_wellenschluessel` vorher.
extends RefCounted

## Merkmale je Feld
const BETRETBAR := 1      ## ein Weg darf hierher (frei oder Durchgang, keine gesperrte Wachzone)
const WASSER := 2         ## zaehlt fuer die Diagonale als Wasser (zu Fuss: es sperrt; zur See: ein Wasserfeld)
const ENDE := 4           ## hier endet jeder Weg (Haufen, Schiff zu Fuss, Land zur See)
const DURCHGANG := 8      ## hier kann man nicht anhalten (A-700)
const HAUFEN := 32        ## Feld eines Schatzes oder Artefakts (die Suche braucht nur ENDE, die Besuchsfelder den Grund; A-984)
const ZONE := 16          ## Wachzone oder fremdes Tor, das der Weg meidet (A-370, A-490)

## Wann ein diagonaler Schritt erlaubt ist
const QUER_LAND := 0      ## nicht zwischen zwei Wasserfeldern hindurch
const QUER_SEE := 1       ## nicht zwischen zwei Landfeldern hindurch
const QUER_FREI := 2      ## immer (Fluegel, Schwebestiefel)

const GERADE := 100       ## Rules_Bewegung.SCHRITT: in der Luft ohne Gelaendefaktor (A-700)
const DIAGONAL := 141     ## Rules_Bewegung.SCHRITT_DIAGONAL
const STUFE := 20         ## Bits der Bewegungspunkte in `wert`
const PUNKTE := (1 << STUFE) - 1
const UNERREICHT := 1 << 62
const HEURISTIK := 75     ## HeroController.MIN_STEP_COST

## Die acht Richtungen in der Reihenfolge der alten Schleifen (dx aussen, dy innen) -- sie entscheidet bei gleichen Kosten,
## welcher Vorgaenger gilt.
const DX := [-1, -1, -1, 0, 0, 1, 1, 1]
const DY := [-1, 0, 1, -1, 1, -1, 0, 1]


## Das Ergebnis einer Ausbreitung. Felder als Index y · breite + x.
class Welle:
	extends RefCounted
	var breite := 0
	var hoehe := 0
	var start := -1
	var wert := PackedInt64Array()        ## je Feld das Mass, UNERREICHT ohne Weg
	var von := PackedInt32Array()         ## je Feld sein Vorgaenger, −1 am Start und ohne Weg
	var folge := PackedInt32Array()       ## die erreichten Felder in der Reihenfolge, in der die Welle sie fand

	func index(f: Vector2i) -> int:
		return f.y * breite + f.x if f.x >= 0 and f.y >= 0 and f.x < breite and f.y < hoehe else -1

	func feld(i: int) -> Vector2i:
		return Vector2i(i % breite, i / breite)

	## Bewegungspunkte bis zu diesem Feld, −1 ohne Weg
	func kosten(f: Vector2i) -> int:
		var i := index(f)
		if i < 0 or i >= wert.size() or wert[i] == UNERREICHT: return -1
		return wert[i] & PUNKTE


## Eine Suche als Auftrag: alles, was sie liest, als Kopie -- HeroController.wegauftrag baut ihn im Hauptfaden, `rechnen`
## darf danach in einem Arbeitsfaden laufen.
class Auftrag:
	extends RefCounted
	var feld := PackedByteArray()         ## Merkmale je Feld
	var boden := PackedByteArray()        ## je Feld die Nummer seiner Bodenart in `gerade`/`quer`
	var gerade := PackedInt32Array()      ## Schrittkosten je Bodenart (256)
	var diagonal := PackedInt32Array()
	var breite := 0
	var hoehe := 0
	var start := -1
	var budget := -1
	var gefahr := PackedByteArray()       ## 1 = Gefahr ≥ 1 (I-995); leer = keine Gefahrenkarte
	var grenze := -1
	var quer := QUER_LAND
	var luft := false
	var welle: Welle = null

	## Dieselbe Frage? (Vergleicht die Felder selbst, nicht Verweise.)
	func gleicht(b: Auftrag) -> bool:
		return start == b.start and budget == b.budget and grenze == b.grenze and quer == b.quer and luft == b.luft \
			and breite == b.breite and hoehe == b.hoehe and feld == b.feld and gefahr == b.gefahr and gerade == b.gerade \
			and diagonal == b.diagonal and boden == b.boden


const KLASSE := &"H5Wege"
static var kompiliert := false            ## rechnet H5Wege? Gesetzt von `kompiliert_pruefen` (Hauptfaden)
static var _geprueft := false

## Einmal je Lauf: Ist die kompilierte Wegsuche da? Die Bibliothek laedt Rules_Kampf (dieselbe wie der Kampfkern).
static func kompiliert_pruefen() -> bool:
	if not _geprueft:
		_geprueft = true
		kompiliert = Rules_Kampf._h5kern_da() and ClassDB.class_exists(KLASSE)
	return kompiliert


## Den Auftrag rechnen, Ergebnis in `a.welle`. Darf in einem Arbeitsfaden laufen, wenn `kompiliert_pruefen` vorher im
## Hauptfaden lief (HeroController.wegauftrag tut es).
static func rechnen(a: Auftrag) -> void:
	var w := Welle.new()
	w.breite = a.breite
	w.hoehe = a.hoehe
	w.start = a.start
	if a.start >= 0 and a.start < a.breite * a.hoehe and a.feld.size() == a.breite * a.hoehe:
		var r: Array = []
		if kompiliert:
			r = ClassDB.class_call_static(KLASSE, &"welle", a.feld, a.boden, a.gerade, a.diagonal, a.breite, a.hoehe, a.start,
				a.budget, a.gefahr, a.grenze, a.quer, a.luft)
		else:
			r = welle_suchen(a.feld, a.boden, a.gerade, a.diagonal, a.breite, a.hoehe, a.start, a.budget, a.gefahr, a.grenze,
				a.quer, a.luft)
		w.wert = r[0]
		w.von = r[1]
		w.folge = r[2]
	a.welle = w


## Die Ausbreitung (Dijkstra). Reihenfolge wie die alte Fassung: kleinstes Mass zuerst, bei Gleichstand der aeltere Eintrag.
## Statt eines Haufens eine Liste je Punktzahl -- innerhalb einer Stufe (Zonen, Pfadklasse) wachsen die Punkte nur, und was
## zuerst in eine Liste kam, kommt zuerst heraus. Eintraege hoeherer Stufen warten in `spaeter`, bis die Stufe dran ist: Die
## Stufe steigt auf einem Weg nie wieder ab.
## I-995: Mit `gefahr` und `grenze` traegt der Weg ab dem ersten Feld jenseits der Tagesgrenze die Pfadklasse −1, wenn das
## Haltefeld gefaehrlich ist; gefaehrliche Felder jenseits davon werden von sicheren aus nicht betreten (Einzelheiten und Beleg:
## HeroController.kosten_feld). Liefert [wert, von, folge].
static func welle_suchen(feld: PackedByteArray, boden: PackedByteArray, gerade: PackedInt32Array, diagonal: PackedInt32Array,
		breite: int, hoehe: int, start: int, budget: int, gefahr: PackedByteArray, grenze: int, quer: int, luft: bool) -> Array:
	var n := breite * hoehe
	var wert := PackedInt64Array()
	wert.resize(n)
	wert.fill(UNERREICHT)
	var von := PackedInt32Array()
	von.resize(n)
	von.fill(-1)
	var fertig := PackedByteArray()
	fertig.resize(n)
	var folge := PackedInt32Array([start])
	wert[start] = 0
	var mit_gefahr := grenze >= 0 and not gefahr.is_empty()
	var versatz := PackedInt32Array()
	for r in 8: versatz.append(DX[r] + DY[r] * breite)
	var spaeter := {0: [0, start]}                 # Stufe -> [Punkte, Feld, Punkte, Feld, …]
	while not spaeter.is_empty():
		var stufe := 1 << 60
		for st in spaeter: stufe = mini(stufe, st)
		var wartend: Array = spaeter[stufe]
		spaeter.erase(stufe)
		var basis := stufe << STUFE
		var zone_naechste := stufe + 2              # ein Zonenfeld mehr
		var kopf := PackedInt32Array()              # je Punktzahl der erste und der letzte Eintrag
		var ende := PackedInt32Array()
		var hoechste := 0
		for i in range(0, wartend.size(), 2): hoechste = maxi(hoechste, wartend[i])
		kopf.resize(maxi(hoechste + 1, 4096))
		kopf.fill(-1)
		ende.resize(kopf.size())
		var platz := kopf.size()
		var eintrag := PackedInt32Array()           # Feld je Eintrag
		var naechst := PackedInt32Array()           # der naechste Eintrag derselben Punktzahl
		var k := 1 << 60
		for i in range(0, wartend.size(), 2):
			var kw: int = wartend[i]
			var e := eintrag.size()
			eintrag.append(wartend[i + 1])
			naechst.append(-1)
			if kopf[kw] < 0: kopf[kw] = e
			else: naechst[ende[kw]] = e
			ende[kw] = e
			k = mini(k, kw)
		while k <= hoechste:
			var e := kopf[k]
			if e < 0:
				k += 1
				continue
			kopf[k] = naechst[e]
			var cur := eintrag[e]
			if fertig[cur] != 0 or wert[cur] != basis + k: continue      # veralteter Eintrag
			fertig[cur] = 1
			var fc := feld[cur]
			if fc & ENDE and cur != start: continue
			var x := cur % breite
			var y := cur / breite
			var innen := x > 0 and y > 0 and x < breite - 1 and y < hoehe - 1
			var schwebt := luft and fc & DURCHGANG
			var jenseits_moeglich := mit_gefahr and k <= grenze
			for r in 8:
				if not innen:
					var nx: int = x + DX[r]
					var ny: int = y + DY[r]
					if nx < 0 or ny < 0 or nx >= breite or ny >= hoehe: continue
				var nb := cur + versatz[r]
				var fn := feld[nb]
				if not (fn & BETRETBAR) or fertig[nb] != 0: continue
				var ng := k
				if r == 1 or r == 3 or r == 4 or r == 6:
					ng += GERADE if schwebt else gerade[boden[nb]]
				else:
					if quer != QUER_FREI:
						var s1: int = feld[cur + DX[r]] & WASSER
						var s2: int = feld[cur + DY[r] * breite] & WASSER
						if quer == QUER_LAND:
							if s1 and s2: continue
						elif not (s1 or s2): continue
					ng += DIAGONAL if schwebt else diagonal[boden[nb]]
				if budget >= 0 and ng > budget: continue
				var nst := zone_naechste if fn & ZONE else stufe
				if jenseits_moeglich and ng > grenze:
					if gefahr[cur] == 0:
						if gefahr[nb] != 0: continue
					else: nst |= 1
				var nw := (nst << STUFE) + ng
				var alt := wert[nb]
				if nw >= alt: continue
				if alt == UNERREICHT: folge.append(nb)
				wert[nb] = nw
				von[nb] = cur
				if nst != stufe:
					if not spaeter.has(nst): spaeter[nst] = []
					(spaeter[nst] as Array).append(ng)
					(spaeter[nst] as Array).append(nb)
					continue
				if ng >= platz:
					var alt_platz := platz
					platz = maxi(platz * 2, ng + 1)
					kopf.resize(platz)
					ende.resize(platz)
					for i in range(alt_platz, platz): kopf[i] = -1
				var neu := eintrag.size()
				eintrag.append(nb)
				naechst.append(-1)
				if kopf[ng] < 0: kopf[ng] = neu
				else: naechst[ende[ng]] = neu
				ende[ng] = neu
				if ng > hoechste: hoechste = ng
	return [wert, von, folge]


## Der A* zu einem von mehreren Zielfeldern (HeroController.find_path_to_any) auf denselben Merkmalen: kleinstes
## Zonen · 10^7 + Punkte + Heuristik, bei Gleichstand das Feld, das zuerst in die offene Liste kam (I-330). `ziele`: Indizes
## freier Felder ohne das Startfeld. Liefert den Weg ohne das Startfeld, leer ohne Weg.
static func weg_suchen(feld: PackedByteArray, boden: PackedByteArray, gerade: PackedInt32Array, diagonal: PackedInt32Array,
		breite: int, hoehe: int, start: int, ziele: PackedInt32Array, quer: int, luft: bool) -> PackedInt32Array:
	var n := breite * hoehe
	const ZONEN := 10000000
	var g := PackedInt32Array()
	g.resize(n)
	var zn := PackedInt32Array()
	zn.resize(n)
	var h := PackedInt32Array()
	h.resize(n)
	var reihe := PackedInt32Array()                # Platz in der offenen Liste, −1 = noch nicht gesehen
	reihe.resize(n)
	reihe.fill(-1)
	var von := PackedInt32Array()
	von.resize(n)
	von.fill(-1)
	var zu := PackedByteArray()
	zu.resize(n)
	var ist_ziel := PackedByteArray()
	ist_ziel.resize(n)
	var zx := PackedInt32Array()
	var zy := PackedInt32Array()
	for z in ziele:
		if ist_ziel[z] != 0: continue
		ist_ziel[z] = 1
		zx.append(z % breite)
		zy.append(z / breite)
	var feld_der_reihe := PackedInt32Array([start])
	reihe[start] = 0
	h[start] = _heuristik(start % breite, start / breite, zx, zy)
	var haufen := PackedInt64Array([h[start] << 24])     # Schluessel · 2^24 + Reihe
	while not haufen.is_empty():
		var oben := haufen[0]
		var letzt := haufen[haufen.size() - 1]
		haufen.resize(haufen.size() - 1)
		var m := haufen.size()
		if m > 0:
			var i := 0
			while true:
				var l := 2 * i + 1
				if l >= m: break
				if l + 1 < m and haufen[l + 1] < haufen[l]: l += 1
				if haufen[l] >= letzt: break
				haufen[i] = haufen[l]
				i = l
			haufen[i] = letzt
		var cur := feld_der_reihe[oben & 0xFFFFFF]
		if zu[cur] != 0 or oben >> 24 != zn[cur] * ZONEN + g[cur] + h[cur]: continue
		if ist_ziel[cur] != 0:
			var weg := PackedInt32Array()
			while cur != start:
				weg.append(cur)
				cur = von[cur]
			weg.reverse()
			return weg
		zu[cur] = 1
		var fc := feld[cur]
		if fc & ENDE and cur != start: continue
		var x := cur % breite
		var y := cur / breite
		var schwebt := luft and fc & DURCHGANG
		for r in 8:
			var nx: int = x + DX[r]
			var ny: int = y + DY[r]
			if nx < 0 or ny < 0 or nx >= breite or ny >= hoehe: continue
			var nb := ny * breite + nx
			var fn := feld[nb]
			if not (fn & BETRETBAR) or zu[nb] != 0: continue
			var ng := g[cur]
			if r == 1 or r == 3 or r == 4 or r == 6:
				ng += GERADE if schwebt else gerade[boden[nb]]
			else:
				if quer != QUER_FREI:
					var s1: int = feld[y * breite + nx] & WASSER
					var s2: int = feld[ny * breite + x] & WASSER
					if quer == QUER_LAND:
						if s1 and s2: continue
					elif not (s1 or s2): continue
				ng += DIAGONAL if schwebt else diagonal[boden[nb]]
			var nz := zn[cur] + (1 if fn & ZONE else 0)
			if reihe[nb] >= 0 and not (nz < zn[nb] or (nz == zn[nb] and ng < g[nb])): continue
			g[nb] = ng
			zn[nb] = nz
			von[nb] = cur
			if reihe[nb] < 0:
				reihe[nb] = feld_der_reihe.size()
				feld_der_reihe.append(nb)
				h[nb] = _heuristik(nx, ny, zx, zy)
			var neu := ((nz * ZONEN + ng + h[nb]) << 24) + reihe[nb]
			var j := haufen.size()
			haufen.append(neu)
			while j > 0:
				var p := (j - 1) >> 1
				if haufen[p] <= neu: break
				haufen[j] = haufen[p]
				j = p
			haufen[j] = neu
	return PackedInt32Array()


static func _heuristik(x: int, y: int, zx: PackedInt32Array, zy: PackedInt32Array) -> int:
	var d := 1 << 30
	for i in zx.size(): d = mini(d, maxi(absi(x - zx[i]), absi(y - zy[i])))
	return HEURISTIK * d


## `weg_suchen` auf dem schnellsten Weg, den es gibt.
static func weg(a: Auftrag, ziele: PackedInt32Array) -> PackedInt32Array:
	if a.start < 0 or a.start >= a.breite * a.hoehe or a.feld.size() != a.breite * a.hoehe or ziele.is_empty():
		return PackedInt32Array()
	if kompiliert_pruefen():
		return ClassDB.class_call_static(KLASSE, &"weg", a.feld, a.boden, a.gerade, a.diagonal, a.breite, a.hoehe, a.start,
			ziele, a.quer, a.luft)
	return weg_suchen(a.feld, a.boden, a.gerade, a.diagonal, a.breite, a.hoehe, a.start, ziele, a.quer, a.luft)


## I-995/R154: die Felder, deren Gefahr mindestens 1 ist -- je Feld −E plus, je Feindwelle, die es erreicht, S − Punkte / 32
## (dieselbe Summe in derselben Reihenfolge wie Rules_KI.feldgefahr). Leer, wenn es kein solches Feld gibt.
static func gefahrfelder(wellen: Array, staerken: PackedFloat64Array, eigen: float) -> PackedByteArray:
	var aus := PackedByteArray()
	if wellen.is_empty(): return aus
	var summe := PackedFloat64Array()
	summe.resize(wellen[0].wert.size())
	summe.fill(-eigen)
	for i in wellen.size():
		var w: Welle = wellen[i]
		var st := staerken[i]
		var wert := w.wert
		for f in w.folge: summe[f] += st - float((wert[f] & PUNKTE) >> 5)
	aus.resize(summe.size())
	var etwas := false
	for w in wellen:
		for f in (w as Welle).folge:
			if summe[f] >= 1.0:
				aus[f] = 1
				etwas = true
	return aus if etwas else PackedByteArray()
