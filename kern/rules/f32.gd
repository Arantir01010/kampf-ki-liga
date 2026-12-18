## Gleitkomma einfacher Genauigkeit, gerundet wie im Original (R-998).
##
## Das Original rechnet seine Regelformeln in 32-Bit-Gleitkomma (SSE `mulss`/`addss`/`divss`, x87 mit
## 24-Bit-Praezision) und rundet dabei **zur Null**: der Startcode `FUN_004db860` ruft als ersten Schritt
## `FUN_004e1330` = `_control87(0xA031F, 0xFFFFFFFF)` -- 0xA031F = alle Ausnahmen maskiert | _RC_CHOP (0x300)
## | _PC_24 (0x20000); dieselbe Funktion rufen acht weitere Stellen, darunter zwei im Kampf
## (`Kampf::f_00b90140`, `Kampf::f_00b50210`), um den Modus nach Bibliotheksaufrufen wiederherzustellen.
## Der Regelkern rechnete bisher in double und lag deshalb an Rundungsgrenzen um 1 daneben (Heldenangriff,
## Tagesbewegung, Heldenschlag, Ruhmeshalle: 10_dekompilierung/80_emulation.md).
## [Exe: FUN_004db860 -> FUN_004e1330 _control87(0xA031F); Rundung zur Null am laufenden Original unbestaetigt,
## Messpunkt: Angriffsvorschau Heldenstufe 2 gegen Bauern 6 (zur Null) oder 7 (zur Naechsten)] (R-998, R169)
##
## `r(x)` rundet einen double-Wert auf float32 in der Rundungsart des Originals; `mul`/`add`/`sub`/`div`
## rechnen einen Schritt in float32. Eingaben, die schon float32-Werte sind (Tabellenwerte, vorherige Schritte),
## bleiben exakt: Produkt und Summe zweier float32 passen in ein double, erst die Rundung des Ergebnisses
## entscheidet. `RUNDUNG_ZUR_NULL` ist der eine Schalter, der nach einer Messung am Original umgelegt wird.
extends RefCounted

const RUNDUNG_ZUR_NULL: bool = true


## Auf den naechsten float32-Wert runden (Rundung zur Naechsten, wie PackedFloat32Array).
static func naechst(x: float) -> float:
	var p := PackedFloat32Array([x])
	return p[0]


## Auf float32 runden, Richtung Null: der naechste float32-Wert, und wenn der betragsmaessig ueber dem
## double-Wert liegt, ein ulp Richtung Null (Vorzeichen-Betrag-Darstellung: Rohbits minus 1).
static func zur_null(x: float) -> float:
	var n := naechst(x)
	if n == 0.0 or is_inf(n) or is_nan(n):
		return n
	if absf(n) > absf(x):
		var b := PackedByteArray()
		b.resize(4)
		b.encode_float(0, n)
		var bits := b.decode_u32(0)
		b.encode_u32(0, bits - 1)
		return b.decode_float(0)
	return n


## Rundung in der Art des Originals (Schalter oben).
static func r(x: float) -> float:
	return zur_null(x) if RUNDUNG_ZUR_NULL else naechst(x)


static func mul(a: float, b: float) -> float:
	return r(a * b)


static func add(a: float, b: float) -> float:
	return r(a + b)


static func sub(a: float, b: float) -> float:
	return r(a - b)


static func div(a: float, b: float) -> float:
	return r(a / b)


## Ganzzahl aus float32 wie `cvttss2si`: Nachkommateil abschneiden (Richtung Null).
static func trunc_i(x: float) -> int:
	return int(x)


## Produkt a · b auf 24 Bit wie die x87 im Spielmodus (`r`): `mul` rundet das double-Produkt zweimal (erst zur Nächsten
## auf double, dann auf float32) und liegt deshalb bis 1 ulp zu hoch, wenn das exakte Produkt betragsmäßig knapp unter
## einem float32-Wert liegt, den das double-Produkt genau trifft. `mul24` zieht den exakten Fehlerterm nach (TwoProduct
## nach Dekker, Aufspaltung mit 2^27 + 1) und nimmt dann den float32-Wert darunter [Exe: KI::Geldwert FUN_00cb3ca0 fmul;
## bestätigt: Emulation (r142_rohstoffwerte, 630 von 630 Fällen; zentralisiert I-959 aus ki_wert.gd und dem Test)].
## Bei Rundung zur Nächsten (Schalter) ist es `r(a · b)`.
static func mul24(a: float, b: float) -> float:
	var p := a * b
	if not RUNDUNG_ZUR_NULL or p == 0.0 or is_inf(p) or is_nan(p):
		return r(p)
	var c := 134217729.0          # 2^27 + 1: Aufspaltung nach Dekker
	var t := c * a
	var ah := t - (t - a)
	var al := a - ah
	t = c * b
	var bh := t - (t - b)
	var bl := b - bh
	var e := ((ah * bh - p) + ah * bl + al * bh) + al * bl
	var n := zur_null(p)
	if n == p and e != 0.0 and signf(e) != signf(p):
		n = zur_null(p - signf(p) * absf(p) * pow(2.0, -30))
	return n
