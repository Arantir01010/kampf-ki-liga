## Zustand sichern (Kampfserver "sichern"/"laden"): eine tiefe Kopie eines laufenden Kampfs.
##
## Kopiert wird der ganze Objektgraph ab den Wurzeln -- Rules_Kampf mit Stapeln, Zeitleiste (Rules_ATB), Helden,
## Effekten, Feldwirkungen, Zählern -- und jeder RandomNumberGenerator mit Saat und Zustand. Geteilte Teile bleiben
## geteilt: jedes Objekt, jedes Array und jedes Dictionary wird genau einmal kopiert, jede weitere Stelle zeigt auf
## dieselbe Kopie (Stapel in `stapel`, `nach_id`, `besetzt`; Helden in `helden` und bei den Stapeln; der Würfel des
## Kampfs auch in der Zeitleiste). Nicht kopiert, sondern geteilt werden nur die Teile in `fest` (z. B. creatures.json:
## wird im Kampf nur gelesen).
##
## Was der Kopierer nicht kennt (Callables, fremde Engine-Objekte), steht in `fremd` -- der Server lehnt das Sichern
## dann ab, statt halb zu kopieren.
extends RefCounted

var fest: Array = []          ## geteilt statt kopiert (nur gelesene Daten)
var fremd: Array = []         ## was nicht kopiert werden konnte (Beschreibungen)
var anzahl := 0               ## kopierte Objekte und Sammlungen (Messung)

var _objekte: Dictionary = {}           ## Instanz-ID -> Kopie
var _sammlungen: Dictionary = {}        ## Inhalts-Hash -> [[Urbild, Kopie], …] (Identität über is_same)
static var _felder: Dictionary = {}     ## Skript -> Namen seiner Skriptvariablen (get_property_list ist teuer)


func kopie(v: Variant) -> Variant:
	match typeof(v):
		TYPE_OBJECT:
			return _objekt(v)
		TYPE_ARRAY:
			return _array(v)
		TYPE_DICTIONARY:
			return _dict(v)
		TYPE_PACKED_BYTE_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY, TYPE_PACKED_FLOAT32_ARRAY, \
		TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_STRING_ARRAY, TYPE_PACKED_VECTOR2_ARRAY, TYPE_PACKED_VECTOR3_ARRAY, \
		TYPE_PACKED_COLOR_ARRAY, TYPE_PACKED_VECTOR4_ARRAY:
			return v.duplicate()
		TYPE_CALLABLE:
			var c: Callable = v
			if c.is_null(): return v
			fremd.append("Callable %s" % str(c))
			return v
		TYPE_SIGNAL:
			fremd.append("Signal")
			return v
		_:
			return v        # Werttypen: int, float, String, Vector2i, …


func _fest(v: Variant) -> bool:
	for f in fest:
		if typeof(f) == typeof(v) and is_same(f, v): return true
	return false


func _gemerkt(v: Variant) -> Array:
	var h: int = v.hash()
	var liste: Array = _sammlungen.get(h, [])
	for paar in liste:
		if is_same(paar[0], v): return paar
	return []


func _merken(v: Variant, k: Variant) -> void:
	var h: int = v.hash()
	if not _sammlungen.has(h): _sammlungen[h] = []
	_sammlungen[h].append([v, k])


func _array(a: Array) -> Array:
	if _fest(a): return a
	var paar := _gemerkt(a)
	if not paar.is_empty(): return paar[1]
	var k: Array = a.duplicate(false)          # behält einen getypten Array-Typ
	_merken(a, k)
	anzahl += 1
	for i in range(k.size()):
		var x = k[i]
		var t := typeof(x)
		if t == TYPE_OBJECT or t == TYPE_ARRAY or t == TYPE_DICTIONARY or t == TYPE_CALLABLE or t >= TYPE_PACKED_BYTE_ARRAY:
			k[i] = kopie(x)
	return k


func _dict(d: Dictionary) -> Dictionary:
	if _fest(d): return d
	var paar := _gemerkt(d)
	if not paar.is_empty(): return paar[1]
	var k: Dictionary = d.duplicate(false)     # behält einen getypten Dictionary-Typ und die Reihenfolge
	_merken(d, k)
	anzahl += 1
	var schluessel_tief := false
	for s in d:
		var t := typeof(s)
		if t == TYPE_OBJECT or t == TYPE_ARRAY or t == TYPE_DICTIONARY:
			schluessel_tief = true
			break
	if schluessel_tief:
		# Objekte als Schlüssel: neu aufbauen, in derselben Reihenfolge
		k.clear()
		for s in d: k[kopie(s)] = kopie(d[s])
		return k
	for s in d:
		var x = d[s]
		var t := typeof(x)
		if t == TYPE_OBJECT or t == TYPE_ARRAY or t == TYPE_DICTIONARY or t == TYPE_CALLABLE or t >= TYPE_PACKED_BYTE_ARRAY:
			k[s] = kopie(x)
	return k


func _objekt(o: Object) -> Object:
	if o == null: return null
	if not is_instance_valid(o): return null
	var id := o.get_instance_id()
	if _objekte.has(id): return _objekte[id]
	if _fest(o): return o
	if o is RandomNumberGenerator:
		var alt := o as RandomNumberGenerator
		var r := RandomNumberGenerator.new()
		r.seed = alt.seed
		r.state = alt.state                       # nach der Saat: `seed` setzt den Zustand zurück
		_objekte[id] = r
		anzahl += 1
		return r
	var skript = o.get_script()
	if skript == null or not (o is RefCounted):
		fremd.append("Objekt %s" % o.get_class())
		_objekte[id] = o
		return o
	var k: Object = skript.new()
	_objekte[id] = k
	anzahl += 1
	var namen: Array = _felder.get(skript, [])
	if namen.is_empty():
		for p in o.get_property_list():
			if int(p.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE != 0: namen.append(StringName(p.name))
		_felder[skript] = namen
	for name in namen:
		var x = o.get(name)
		var t := typeof(x)
		if t == TYPE_OBJECT or t == TYPE_ARRAY or t == TYPE_DICTIONARY or t == TYPE_CALLABLE or t >= TYPE_PACKED_BYTE_ARRAY:
			x = kopie(x)
		k.set(name, x)
	return k
