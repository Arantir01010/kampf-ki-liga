## Rules_KI_Aktionen – die Züge eines Stapels als feste Nummern mit Maske (L-020).
##
## Ein gelerntes Netz gibt eine Nummer aus, der Kern erwartet die Form von `Rules_KI_Kampf.wahl`
## (`{art, ziel, feld}`, bei Zaubern dazu `zauber`). Diese Datei ist die Übersetzung in beide Richtungen, engine-frei
## (INV-2), und sie sagt zu jeder Lage, welche Nummern gelten (`maske`) – **aus der Lage des Kerns**, nie aus einer
## Kopie der Regeln: beschießbar ist, was in `lage.schuss` steht, angreifbar, was in `lage.ziele` steht, betretbar,
## was in `lage.felder` steht, verzauberbar, was der Kern je Zauber in `lage.kreaturzauber[k].ziele` nennt. Ohne Maske
## hätte ein untrainiertes Netz fast nur ungültige Züge (MMAI: rund 2 % gültig).
##
## **Nummern der Fassung 2** (`ANZAHL` = 196; Fassung 1 hatte 136, ohne den Zauberblock):
##
##   0            verteidigen
##   1            warten (nur, wenn in dieser Runde noch nicht gewartet)
##   2 …  8       Schuss auf den Gegner an Platz 0 … 6
##   9 … 15       Nahkampf gegen den Gegner an Platz 0 … 6 – vom Angriffsfeld, das der Kern nennt
##                (`lage.ziele[id].feld`, das günstigste erreichbare; die Wahl des Feldes lernt das Netz nicht)
##  16 … 135      annähern/bewegen auf das Ankerfeld y · 12 + x, x aus Sicht der eigenen Seite gespiegelt
## 136 … 195      Kreaturzauber (I-520): Zauber k (0 … 3, die Reihenfolge von `lage.kreaturzauber`, also der
##                `KnownSpells` der Kreatur) mal 15, plus Ziel: 0 ohne Ziel (Zauber auf alle), 1 … 7 Gegner an
##                Platz 0 … 6, 8 … 14 eigener Stapel an Platz 0 … 6. Das Feld ist das des Ziels (Flächenzauber
##                zentriert der Kern auf dem Ziel, wie `Rules_KI_Kampf.zauber_wert`).
##
## Die Plätze sind die von `Rules_KI_Beobachtung.plaetze` – dieselbe Zählung wie im Vektor.
## **Nicht enthalten** (Lücken, im README vermerkt): aktivierte Handlungen (`lage.handlungen` – gemessen in I-520:
## der Lehrer über Nummern verliert ohne sie nichts, 43,1 gegen 43,2 %; die Kreaturzauber dagegen 6,4 Punkte), das
## Aufbrechen von Bauwerken, die Herbeirufung, der Zug des Helden (Zauber, Heldenangriff – den spielt weiter
## `Rules_KI_Kampf.held_wahl`), Belagerungsfelder (14 × 14). Wählt `Rules_KI_Kampf.wahl` so etwas, liefert
## `wahl_zu_nummer` −1, und der Kampfserver fragt die Regel ohne diese Möglichkeiten noch einmal.
class_name Rules_KI_Aktionen
extends RefCounted

## Über `preload` statt über den Klassennamen: ein Arbeitsbaum, dessen Klassencache die neue Klasse noch nicht kennt
## (Stolperstein 6.4), übersetzt die Datei sonst nicht -- und mit ihr fielen die Regeltests aller Sitzungen um.
const Beob := preload("res://rules/ki_beobachtung.gd")

const FASSUNG := 2
const VERTEIDIGEN := 0
const WARTEN := 1
const SCHUSS_AB := 2
const NAHKAMPF_AB := 9                  ## SCHUSS_AB + 7
const FELD_AB := 16                     ## NAHKAMPF_AB + 7
const ZAUBER_AB := 136                  ## FELD_AB + 12 · 10 (I-520, Fassung 2)
const ZAUBER_SLOTS := 4                 ## höchstens vier bekannte Zauber je Kreatur [Daten: creatures.json, KnownSpells]
const ZAUBER_ZIELE := 1 + 2 * 7         ## 0 ohne Ziel, 1 … 7 Gegnerplatz, 8 … 14 eigener Platz
const ANZAHL := 196                     ## ZAUBER_AB + ZAUBER_SLOTS · ZAUBER_ZIELE


## Nummer eines Ankerfelds aus Sicht des Handelnden, −1 außerhalb des 12 × 10-Felds.
static func feldnummer(feld: Vector2i, ich: Dictionary) -> int:
	var x: int = Beob.x_gespiegelt(feld.x, int(ich.get("groesse", 1)), int(ich.get("seite", 0)))
	if x < 0 or x >= Beob.SPALTEN or feld.y < 0 or feld.y >= Beob.ZEILEN: return -1
	return FELD_AB + feld.y * Beob.SPALTEN + x


## Das Ankerfeld zu einer Feldnummer (Umkehrung von `feldnummer`).
static func nummer_zu_feld(n: int, ich: Dictionary) -> Vector2i:
	var k := n - FELD_AB
	var x := k % Beob.SPALTEN
	var y := int(k / Beob.SPALTEN)
	return Vector2i(Beob.x_gespiegelt(x, int(ich.get("groesse", 1)), int(ich.get("seite", 0))), y)


## Nummer eines Kreaturzaubers: Zauber `k` (Stelle in `lage.kreaturzauber`) auf Zielindex `zi` (0 ohne Ziel).
static func zaubernummer(k: int, zi: int) -> int:
	return ZAUBER_AB + k * ZAUBER_ZIELE + zi


## Zielindex eines Stapels: 1 … 7 Gegnerplatz, 8 … 14 eigener Platz, −1 ohne Platz (Maschinen, Phantome, Gerufene).
static func _zielindex(id: String, feinde: Array, eigene: Array) -> int:
	for p in range(Beob.PLAETZE):
		if feinde[p] != null and str(feinde[p].get("id", "")) == id: return 1 + p
		if eigene[p] != null and str(eigene[p].get("id", "")) == id: return 1 + Beob.PLAETZE + p
	return -1


## Der Stapel zu einem Zielindex (Umkehrung von `_zielindex`), {} für 0 oder einen leeren Platz.
static func _ziel_von_index(zi: int, feinde: Array, eigene: Array) -> Dictionary:
	if zi <= 0 or zi >= ZAUBER_ZIELE: return {}
	var s = feinde[zi - 1] if zi <= Beob.PLAETZE else eigene[zi - 1 - Beob.PLAETZE]
	return s if s != null else {}


## Welche Nummern in dieser Lage gelten: 1 = erlaubt. Verteidigen gilt immer.
static func maske(lage: Dictionary) -> PackedByteArray:
	var m := PackedByteArray()
	m.resize(ANZAHL)
	var ich: Dictionary = lage.get("handelnder", {})
	m[VERTEIDIGEN] = 1
	if not bool(ich.get("gewartet", false)): m[WARTEN] = 1
	var schuss: Dictionary = lage.get("schuss", {})
	var ziele: Dictionary = lage.get("ziele", {})
	var pl: Dictionary = Beob.plaetze(lage)
	var feinde: Array = pl.feinde
	for k in range(feinde.size()):
		if feinde[k] == null: continue
		var id := str(feinde[k].get("id", ""))
		if schuss.has(id): m[SCHUSS_AB + k] = 1
		if ziele.has(id): m[NAHKAMPF_AB + k] = 1
	var eigen: Vector2i = ich.get("feld", Vector2i.ZERO)
	for feld in lage.get("felder", {}):
		if feld == eigen: continue
		var n := feldnummer(feld, ich)
		if n >= 0: m[n] = 1
	# I-520 (Fassung 2): Kreaturzauber -- je bekanntem Zauber die Ziele, die der Kern nennt, oder „ohne Ziel“.
	var zauber: Array = lage.get("kreaturzauber", [])
	for k in range(mini(ZAUBER_SLOTS, zauber.size())):
		var kz: Dictionary = zauber[k]
		if bool(kz.get("ohne_ziel", false)): m[zaubernummer(k, 0)] = 1
		for id in kz.get("ziele", []):
			var zi := _zielindex(str(id), feinde, pl.eigene)
			if zi > 0: m[zaubernummer(k, zi)] = 1
	return m


## Die erlaubten Nummern als Liste (so schickt sie der Kampfserver – kürzer als 196 Nullen und Einsen).
static func erlaubte(m: PackedByteArray) -> Array:
	var out: Array = []
	for n in range(m.size()):
		if m[n] != 0: out.append(n)
	return out


## Eine Nummer in die Form von `Rules_KI_Kampf.wahl` übersetzen. Eine Nummer, die in dieser Lage nicht gilt, wird
## zu „verteidigen“ mit `ungueltig: true` – der Kern bekommt nie einen Zug, den er nicht angeboten hat.
## `m`: die Maske, wenn der Aufrufer sie schon hat (sonst wird sie gerechnet).
static func nummer_zu_wahl(lage: Dictionary, n: int, m: PackedByteArray = PackedByteArray()) -> Dictionary:
	var ich: Dictionary = lage.get("handelnder", {})
	var eigen: Vector2i = ich.get("feld", Vector2i.ZERO)
	if m.size() != ANZAHL: m = maske(lage)
	if n < 0 or n >= ANZAHL or m[n] == 0:
		return {"art": "verteidigen", "ziel": "", "feld": eigen, "ungueltig": true}
	if n == VERTEIDIGEN: return {"art": "verteidigen", "ziel": "", "feld": eigen}
	if n == WARTEN: return {"art": "warten", "ziel": "", "feld": eigen}
	if n >= ZAUBER_AB:
		var k := int((n - ZAUBER_AB) / ZAUBER_ZIELE)
		var zi := (n - ZAUBER_AB) % ZAUBER_ZIELE
		var kz: Dictionary = Array(lage.get("kreaturzauber", []))[k]
		if zi == 0:
			return {"art": "kreaturzauber", "zauber": str(kz.get("id", "")), "ziel": "", "feld": Vector2i(-1, -1)}
		var pl: Dictionary = Beob.plaetze(lage)
		var z: Dictionary = _ziel_von_index(zi, pl.feinde, pl.eigene)
		return {"art": "kreaturzauber", "zauber": str(kz.get("id", "")), "ziel": str(z.get("id", "")),
			"feld": z.get("feld", Vector2i(-1, -1))}
	if n >= FELD_AB: return {"art": "annaehern", "ziel": "", "feld": nummer_zu_feld(n, ich)}
	var feinde: Array = Beob.plaetze(lage).feinde
	if n >= NAHKAMPF_AB:
		var id := str(feinde[n - NAHKAMPF_AB].get("id", ""))
		var stellung: Dictionary = Dictionary(lage.get("ziele", {})).get(id, {})
		return {"art": "nahkampf", "ziel": id, "feld": stellung.get("feld", eigen)}
	return {"art": "schuss", "ziel": str(feinde[n - SCHUSS_AB].get("id", "")), "feld": eigen}


## Die Nummer zu einer Entscheidung in der Form von `wahl` – oder −1, wenn die Fassung sie nicht kennt
## (aktivierte Handlung, Bauwerk, Herbeirufung, Ziel ohne Platz, Feld außerhalb, Zauber jenseits des vierten).
## Damit lässt sich die geschriebene KI als Lehrer aufzeichnen und die Übersetzung prüfen (test_kampfserver.gd).
static func wahl_zu_nummer(lage: Dictionary, w: Dictionary) -> int:
	var ich: Dictionary = lage.get("handelnder", {})
	match str(w.get("art", "")):
		"verteidigen": return VERTEIDIGEN
		"warten": return WARTEN
		"annaehern": return feldnummer(w.get("feld", Vector2i(-1, -1)), ich)
		"schuss", "nahkampf":
			var feinde: Array = Beob.plaetze(lage).feinde
			for k in range(feinde.size()):
				if feinde[k] != null and str(feinde[k].get("id", "")) == str(w.get("ziel", "")):
					return (SCHUSS_AB if str(w.art) == "schuss" else NAHKAMPF_AB) + k
		"kreaturzauber":
			var zauber: Array = lage.get("kreaturzauber", [])
			for k in range(mini(ZAUBER_SLOTS, zauber.size())):
				if str(zauber[k].get("id", "")) != str(w.get("zauber", "")): continue
				if str(w.get("ziel", "")) == "":
					return zaubernummer(k, 0) if bool(zauber[k].get("ohne_ziel", false)) else -1
				var pl: Dictionary = Beob.plaetze(lage)
				var zi := _zielindex(str(w.get("ziel", "")), pl.feinde, pl.eigene)
				return zaubernummer(k, zi) if zi > 0 else -1
	return -1
