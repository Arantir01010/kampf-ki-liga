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
## Die Skalierungen sind **[Annahme]** – sie sollen die Größen nur in einen ähnlichen Bereich bringen; ändert sich
## etwas an Reihenfolge, Länge oder Skalierung, steigt `FASSUNG`, und ein gespeichertes Netz passt nicht mehr
## (`data/kampfnetz.json` trägt die Fassung, L-040/L-100).
class_name Rules_KI_Beobachtung
extends RefCounted

const FASSUNG := 2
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
static func vektor(lage: Dictionary) -> PackedFloat32Array:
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
