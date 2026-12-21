## Rules_KI_Netz (L-160): das gelernte Politiknetz des Kampfagenten im Port ausführen.
##
## Godot hat keine ONNX-Laufzeit, und ein Python-Nebenprozess taugt nicht für ein Spiel (L-080). Das Netz ist deshalb
## ein kleines Perzeptron, dessen Gewichte als Zahlenlisten in `data/kampfnetz.json` stehen – geschrieben von
## `11_lernen/export_kampfnetz.py`, in den Port gesetzt nur von `ablauf.py abnahme` (L-040, L-110). Hier wird es
## gelesen und gerechnet, engine-frei (INV-2) und ohne Netzwerk (INV-10):
##
##     a = Rules_KI_Beobachtung.vektor(lage)
##     je Schicht:  y[j] = b[j] + Σ_i w[j * ein + i] * a[i];   a = tanh(y)   – in der letzten Schicht ohne tanh
##     Zug = die erlaubte Nummer (Rules_KI_Aktionen.maske) mit dem größten y; bei Gleichstand die kleinste Nummer
##
## Die Datei nennt die Fassung von Beobachtung und Nummerierung, mit denen das Netz gelernt hat. Passt eine nicht zum
## Kern, wird das Netz **abgelehnt** – ein Netz, das die Zahlen anders liest als der Kern sie schreibt, spielte Unsinn,
## ohne dass es jemand merkte. Ohne (brauchbare) Datei gibt `vorgabe()` null zurück; `Rules_KI_Kampf` spielt dann wie
## `"wert"` und meldet es einmal.
##
## Tempo [Messung 21.09.2026, Ryzen 7 9800X3D]: 369-128-128-136 (81 416 Gewichte) in 1,6 ms, mit übersprungenen Nullen
## im Eingang rund 1,0 ms – der Beobachtungsvektor ist dünn besetzt, leere Armeeplätze sind Nullen.
##
## **Dateiformat 2 – Stapelnetz (L-120):** `"architektur": "stapel"`, statt `schichten` die Schichten je Modul
## (`module`). Jeder Stapel wird mit denselben Gewichten gelesen (11_lernen/kampfenv/stapelnetz.py):
##
##     z_i = kodierer_eigen(eigener Platz i), w_k = kodierer_feind(Gegnerplatz k)          (tanh, leere Plätze = 0)
##     c   = lage(Mittel z, Mittel w, z des Handelnden, Maximum w über besetzte Plätze, global)          (tanh)
##     kopf(c)             → verteidigen, warten, 120 Felder, je Zauber „ohne Ziel“                     (linear)
##     bewerter_feind(c, w_k) → Schuss, Nahkampf, je Zauber auf Gegner k                                 (linear am Ende)
##     bewerter_eigen(c, z_i) → je Zauber auf eigenen Stapel i                                           (linear am Ende)
##
## Die Ausgabe ist derselbe Vektor in der Nummerierung von Rules_KI_Aktionen; gewählt wird wie oben.
class_name Rules_KI_Netz
extends RefCounted

const Beob := preload("res://rules/ki_beobachtung.gd")
const Akt := preload("res://rules/ki_aktionen.gd")
const DATEI := "res://data/kampfnetz.json"
const FORMAT := 1                        ## Feld `fassung` der Datei: Perzeptron
const FORMAT_STAPEL := 2                 ## Feld `fassung` der Datei: Stapelnetz (L-120)
const MODULE := ["kodierer_eigen", "kodierer_feind", "lage", "kopf", "bewerter_feind", "bewerter_eigen"]
const TANH_AM_ENDE := {"kodierer_eigen": true, "kodierer_feind": true, "lage": true, "kopf": false,
	"bewerter_feind": false, "bewerter_eigen": false}

var schichten: Array = []                ## je Schicht {ein, aus, w: PackedFloat32Array, b: PackedFloat32Array}
var module: Dictionary = {}              ## Stapelnetz: Modulname -> Array von Schichten wie oben
var freigabe := "ungeprueft"             ## aus der Abnahme: erreicht | besser_als_lehrer | unter_der_latte | ungeprueft
var quelle := ""
var fehler := ""                         ## "" heißt: brauchbar
var beob_fassung: int = Beob.FASSUNG     ## Helden-Stufe 2: in welcher Fassung das Netz die Lage liest (2 oder 3)

static var _vorgabe: Rules_KI_Netz = null
static var _versucht := false
static var _gemeldet := false
static var _datei := DATEI               ## Tests zeigen hier auf eine andere (oder keine) Datei


## Ein Netz aus dem Dokument von `export_kampfnetz.py`. Das Ergebnis trägt in `fehler`, warum es unbrauchbar ist.
static func aus_dokument(doc: Dictionary) -> Rules_KI_Netz:
	var n := Rules_KI_Netz.new()
	n.quelle = str(doc.get("_quelle", ""))
	n.freigabe = str(doc.get("freigabe", "ungeprueft"))
	var format := int(doc.get("fassung", -1))
	if format != FORMAT and not (format == FORMAT_STAPEL and str(doc.get("architektur", "")) == "stapel"):
		n.fehler = "Dateiformat %s, erwartet %d (oder %d mit Architektur 'stapel')" % [str(doc.get("fassung", "?")), FORMAT,
			FORMAT_STAPEL]
		return n
	if not Beob.FASSUNGEN.has(int(doc.get("beobachtung_fassung", -1))):
		n.fehler = "Beobachtung in Fassung %s gelernt, der Kern schreibt die Fassungen %s" % [str(doc.get("beobachtung_fassung", "?")), str(Beob.FASSUNGEN)]
		return n
	n.beob_fassung = int(doc.get("beobachtung_fassung", Beob.FASSUNG))
	if int(doc.get("aktionen_fassung", -1)) != Akt.FASSUNG:
		n.fehler = "Nummerierung in Fassung %s gelernt, der Kern zählt in Fassung %d" % [str(doc.get("aktionen_fassung", "?")), Akt.FASSUNG]
		return n
	if str(doc.get("aktivierung", "")) != "tanh":
		n.fehler = "Aktivierung '%s' kennt der Port nicht (nur tanh)" % str(doc.get("aktivierung", ""))
		return n
	if format == FORMAT_STAPEL:
		n._module_lesen(doc.get("module", {}))
		return n
	var erwartet: int = Beob.laenge(n.beob_fassung)
	for roh in doc.get("schichten", []):
		var s: Dictionary = roh
		var ein := int(s.get("ein", 0))
		var aus := int(s.get("aus", 0))
		var w := PackedFloat32Array(s.get("w", []))
		var b := PackedFloat32Array(s.get("b", []))
		if ein != erwartet or aus <= 0 or w.size() != ein * aus or b.size() != aus:
			n.fehler = "[Text] %d %d %d %d %d %d" % [
				n.schichten.size(), ein, erwartet, aus, w.size(), b.size()]
			n.schichten = []
			return n
		n.schichten.append({"ein": ein, "aus": aus, "w": w, "b": b})
		erwartet = aus
	if n.schichten.is_empty() or erwartet != Akt.ANZAHL:
		n.fehler = "das Netz endet mit %d Ausgaben, der Kern zählt %d Aktionen" % [erwartet, Akt.ANZAHL]
		n.schichten = []
	return n


static func laden(pfad: String = DATEI) -> Rules_KI_Netz:
	if not FileAccess.file_exists(pfad):
		var leer := Rules_KI_Netz.new()
		leer.fehler = "keine Datei %s" % pfad
		return leer
	var doc = JSON.parse_string(FileAccess.get_file_as_string(pfad))
	if not doc is Dictionary:
		var kaputt := Rules_KI_Netz.new()
		kaputt.fehler = "%s ist kein JSON-Objekt" % pfad
		return kaputt
	return aus_dokument(doc)


## Das Netz des Ports – einmal geladen, dann behalten. Null, wenn es keines gibt oder es nicht zum Kern passt.
static func vorgabe() -> Rules_KI_Netz:
	if not _versucht:
		_versucht = true
		var n := laden(_datei)
		if n.fehler == "":
			_vorgabe = n
		elif not _gemeldet:
			_gemeldet = true
			print("[Text] %s" % n.fehler)
	return _vorgabe


## Für Tests und für ein neu gesetztes Netz: ein Netz vorgeben (oder mit null das Laden neu erlauben) und sagen, aus
## welcher Datei `vorgabe()` liest. Ohne Pfad gilt wieder `data/kampfnetz.json`.
static func vorgabe_setzen(n: Rules_KI_Netz, pfad: String = DATEI) -> void:
	_vorgabe = n
	_versucht = n != null
	_gemeldet = false
	_datei = pfad


## Stapelnetz: die Module lesen und ihre Breiten gegen Beobachtung und Nummerierung prüfen. Bei einem Fehler bleiben
## `module` leer und `fehler` sagt, welches Modul nicht passt.
func _module_lesen(roh) -> void:
	if not roh is Dictionary:
		fehler = "Stapelnetz ohne 'module'"
		return
	for name in MODULE:
		var liste: Array = []
		for s_roh in Array(roh.get(name, [])):
			var s: Dictionary = s_roh
			var ein := int(s.get("ein", 0))
			var aus := int(s.get("aus", 0))
			var w := PackedFloat32Array(s.get("w", []))
			var b := PackedFloat32Array(s.get("b", []))
			if ein <= 0 or aus <= 0 or w.size() != ein * aus or b.size() != aus:
				fehler = "[Text] %s %d %d %d %d %d" % [name, liste.size(),
					ein, aus, w.size(), b.size()]
				module = {}
				return
			if not liste.is_empty() and ein != int(liste[-1].aus):
				fehler = "Modul %s, Schicht %d: Eingang %d passt nicht zum Ausgang %d davor" % [name, liste.size(), ein,
					int(liste[-1].aus)]
				module = {}
				return
			liste.append({"ein": ein, "aus": aus, "w": w, "b": b})
		if liste.is_empty():
			fehler = "Modul %s fehlt" % name
			module = {}
			return
		module[name] = liste
	var h := int(module.kodierer_eigen[-1].aus)
	var c := int(module.lage[-1].aus)
	var mz := Beob.merkmale_zahl(beob_fassung)
	var soll := {"kodierer_eigen": [mz, h], "kodierer_feind": [mz, h],
		"lage": [4 * h + Beob.global_zahl(beob_fassung), c], "kopf": [c, 2 + Beob.SPALTEN * Beob.ZEILEN + Akt.ZAUBER_SLOTS],
		"bewerter_feind": [c + h, 2 + Akt.ZAUBER_SLOTS], "bewerter_eigen": [c + h, Akt.ZAUBER_SLOTS]}
	for name in MODULE:
		var ist := [int(module[name][0].ein), int(module[name][-1].aus)]
		if ist != Array(soll[name]):
			fehler = "Modul %s hat Ein/Ausgang %s, erwartet %s" % [name, str(ist), str(soll[name])]
			module = {}
			return


func gewichte() -> int:
	var summe := 0
	for s in schichten: summe += int(s.ein) * int(s.aus) + int(s.aus)
	for name in module:
		for s in module[name]: summe += int(s.ein) * int(s.aus) + int(s.aus)
	return summe


## Die Aktionswerte zu einem Beobachtungsvektor. In der ersten Schicht werden Nullen im Eingang übersprungen.
## Gerechnet wird in doppelter Genauigkeit: in einem 32-Bit-Feld rundete jede der gut hundert Additionen je Ausgang,
## und die Summe wiche merklich von PyTorch ab.
func werte(x: PackedFloat32Array) -> PackedFloat64Array:
	if not module.is_empty(): return _werte_stapel(x)
	var a := PackedFloat64Array()
	a.resize(x.size())
	for i in x.size(): a[i] = x[i]
	for k in schichten.size():
		var s: Dictionary = schichten[k]
		var w: PackedFloat32Array = s.w
		var b: PackedFloat32Array = s.b
		var ein: int = s.ein
		var aus: int = s.aus
		var y := PackedFloat64Array()
		y.resize(aus)
		for j in aus: y[j] = b[j]
		if k == 0:
			for i in ein:
				var xi := a[i]
				if xi == 0.0: continue
				for j in aus: y[j] += w[j * ein + i] * xi
		else:
			for j in aus:
				var summe := 0.0
				var ab := j * ein
				for i in ein: summe += w[ab + i] * a[i]
				y[j] += summe
		if k < schichten.size() - 1:
			for j in aus: y[j] = tanh(y[j])
		a = y
	return a


## Eine Schicht: y[j] = b[j] + Σ_i w[j · ein + i] · a[i], in doppelter Genauigkeit.
static func _linear(s: Dictionary, a: PackedFloat64Array) -> PackedFloat64Array:
	var w: PackedFloat32Array = s.w
	var b: PackedFloat32Array = s.b
	var ein: int = s.ein
	var aus: int = s.aus
	var y := PackedFloat64Array()
	y.resize(aus)
	for j in aus:
		var summe := float(b[j])
		var ab := j * ein
		for i in ein: summe += w[ab + i] * a[i]
		y[j] = summe
	return y


## Ein Modul des Stapelnetzes: Schicht für Schicht, tanh dazwischen und – je nach Modul – am Ende.
func _modul(name: String, a: PackedFloat64Array) -> PackedFloat64Array:
	var liste: Array = module[name]
	for k in liste.size():
		a = _linear(liste[k], a)
		if k < liste.size() - 1 or bool(TANH_AM_ENDE[name]):
			for j in a.size(): a[j] = tanh(a[j])
	return a


## Stapelnetz (Format 2): dieselbe Rechnung wie `StapelNetz.forward_actor` in PyTorch. Leere Plätze rechnet es nicht
## durch – ihr Beitrag ist null; ihr Bewerter (Nullvektor) ist für jeden leeren Platz derselbe.
func _werte_stapel(x: PackedFloat32Array) -> PackedFloat64Array:
	var p: int = Beob.PLAETZE
	var m: int = Beob.merkmale_zahl(beob_fassung)
	var h := int(module.kodierer_eigen[-1].aus)
	var z: Array = []
	var w: Array = []
	var besetzt_e: Array = []
	var besetzt_f: Array = []
	var anzahl_e := 0
	var anzahl_f := 0
	var mittel_z := PackedFloat64Array()
	var mittel_w := PackedFloat64Array()
	var handelnder := PackedFloat64Array()
	var max_w := PackedFloat64Array()
	mittel_z.resize(h)
	mittel_w.resize(h)
	handelnder.resize(h)
	max_w.resize(h)
	max_w.fill(-1.0)
	for k in p:
		var e := PackedFloat64Array()
		var f := PackedFloat64Array()
		e.resize(m)
		f.resize(m)
		for i in m:
			e[i] = x[k * m + i]
			f[i] = x[(p + k) * m + i]
		var ze := PackedFloat64Array()
		ze.resize(h)
		besetzt_e.append(e[0] > 0.5)
		if e[0] > 0.5:
			ze = _modul("kodierer_eigen", e)
			anzahl_e += 1
			for j in h:
				mittel_z[j] += ze[j]
				handelnder[j] += ze[j] * e[1]
		z.append(ze)
		var wf := PackedFloat64Array()
		wf.resize(h)
		besetzt_f.append(f[0] > 0.5)
		if f[0] > 0.5:
			wf = _modul("kodierer_feind", f)
			anzahl_f += 1
			for j in h:
				mittel_w[j] += wf[j]
				max_w[j] = maxf(max_w[j], wf[j])
		w.append(wf)
	for j in h:
		mittel_z[j] /= maxf(1.0, float(anzahl_e))
		mittel_w[j] /= maxf(1.0, float(anzahl_f))
	var ein := PackedFloat64Array()
	ein.append_array(mittel_z)
	ein.append_array(mittel_w)
	ein.append_array(handelnder)
	ein.append_array(max_w)
	for i in Beob.global_zahl(beob_fassung): ein.append(x[2 * p * m + i])
	var c := _modul("lage", ein)
	var kopf := _modul("kopf", c)
	var felder: int = Beob.SPALTEN * Beob.ZEILEN
	var y := PackedFloat64Array()
	y.resize(Akt.ANZAHL)
	y[Akt.VERTEIDIGEN] = kopf[0]
	y[Akt.WARTEN] = kopf[1]
	for n in felder: y[Akt.FELD_AB + n] = kopf[2 + n]
	for s in Akt.ZAUBER_SLOTS: y[Akt.ZAUBER_AB + s * Akt.ZAUBER_ZIELE] = kopf[2 + felder + s]
	# Leere Plätze tragen den Nullvektor: ihr Bewerter ist für jeden leeren Platz derselbe und wird einmal gerechnet.
	var leer := PackedFloat64Array(c)
	leer.resize(c.size() + h)
	var bf_leer := PackedFloat64Array()
	var be_leer := PackedFloat64Array()
	for k in p:
		var bf := PackedFloat64Array()
		if bool(besetzt_f[k]):
			var a_f := PackedFloat64Array(c)
			a_f.append_array(w[k])
			bf = _modul("bewerter_feind", a_f)
		else:
			if bf_leer.is_empty(): bf_leer = _modul("bewerter_feind", leer)
			bf = bf_leer
		var be := PackedFloat64Array()
		if bool(besetzt_e[k]):
			var a_e := PackedFloat64Array(c)
			a_e.append_array(z[k])
			be = _modul("bewerter_eigen", a_e)
		else:
			if be_leer.is_empty(): be_leer = _modul("bewerter_eigen", leer)
			be = be_leer
		y[Akt.SCHUSS_AB + k] = bf[0]
		y[Akt.NAHKAMPF_AB + k] = bf[1]
		for s in Akt.ZAUBER_SLOTS:
			y[Akt.ZAUBER_AB + s * Akt.ZAUBER_ZIELE + 1 + k] = bf[2 + s]
			y[Akt.ZAUBER_AB + s * Akt.ZAUBER_ZIELE + 1 + p + k] = be[s]
	return y


## Die gewählte Nummer: größter Aktionswert unter der Maske, bei Gleichstand die kleinste Nummer.
func nummer(lage: Dictionary) -> int:
	var y := werte(Beob.vektor(lage, beob_fassung))
	var m: PackedByteArray = Akt.maske(lage)
	var beste := -1
	for n in m.size():
		if m[n] != 0 and (beste < 0 or y[n] > y[beste]): beste = n
	return beste if beste >= 0 else Akt.VERTEIDIGEN


## Die Wahl in der Form von `Rules_KI_Kampf.wahl` – der Einbaupunkt `entscheider` versteht sie ohne Umweg.
func wahl(lage: Dictionary) -> Dictionary:
	var w: Dictionary = Akt.nummer_zu_wahl(lage, nummer(lage), Akt.maske(lage))
	w["modus"] = "gelernt"
	return w
