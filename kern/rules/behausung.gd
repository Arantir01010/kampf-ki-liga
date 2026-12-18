## Behausungen auf der Karte (A-170): Vorrat je Woche, Preis, Anwerben in die Heldenarmee.
##
## Regeln (docs/mechanik/40_wirtschaft_stadt_ki.md §3.4, 00_kompendium §1):
##   - Zu Wochenbeginn stehen neue Kreaturen bereit [offiziell]. Karten-Behausungen akkumulieren
##     NICHT [offiziell, 40_wirtschaft §3.3] -- der Vorrat wird je Woche auf das Wachstum
##     gesetzt, nicht addiert.
##   - Vorrat je Kreatur = WeeklyGrowth aus creatures.json [Daten], mit dem Wochenereignis wie
##     in der Stadt, ohne Gebaeudeboni (Rules_Economy.weekly_growth) [Annahme: das Handbuch
##     spricht von "allen Behausungen", 40_wirtschaft §5].
##   - Preis = Cost der Kreatur je Stueck [Daten]; Platz: 7 Stapel (Rules_Town.MAX_SLOTS).
##   - Welche Kreaturen eine Behausung fuehrt, steht im Kartenpaket (`behausung_kreaturen`,
##     von build_map.py aufgeloest: feste Behausungen aus der Shared-Datei, Zufallsbehausungen
##     nach Stufe und verknuepfter Stadt bzw. Spieler).
## Der Zustand liegt im Kartenobjekt (`_vorrat`, `_vorrat_woche`): "_"-Felder gehen mit dem
## Kartenzustand ueber den Szenenwechsel (map_view._monster_armies), wie bei den Neutralen.
class_name Rules_Behausung
extends RefCounted


## Kreaturenschluessel dieser Behausung (creatures.json-Schluessel wie "Haven/Peasant").
static func kreaturen(obj: Dictionary) -> Array:
	var out: Array = []
	for k in obj.get("behausung_kreaturen", []):
		out.append(str(k))
	return out


## Wochenvorrat einer Kreatur: Basiswachstum [Daten] mit dem Wochenereignis.
static func wachstum(key: String, creatures: Dictionary, week_id: String = "") -> int:
	var base := int(creatures.get(key, {}).get("WeeklyGrowth", 0))
	if base <= 0: return 0
	return Rules_Economy.weekly_growth(base, {"week": week_id})


## Vorrat dieser Woche je Kreatur; zu Wochenbeginn neu gesetzt (kein Aufstauen).
static func vorrat(obj: Dictionary, creatures: Dictionary, woche_abs: int, week_id: String = "") -> Dictionary:
	if int(obj.get("_vorrat_woche", -1)) != woche_abs:
		var v := {}
		for k in kreaturen(obj):
			v[k] = wachstum(k, creatures, week_id)
		obj["_vorrat"] = v
		obj["_vorrat_woche"] = woche_abs
	return obj.get("_vorrat", {})


## Preis von n Kreaturen (Cost aus creatures.json, Schluessel Gold/Wood/... -> gold/wood/...).
static func preis(key: String, n: int, creatures: Dictionary) -> Dictionary:
	var c: Dictionary = creatures.get(key, {}).get("Cost", {})
	var out := {}
	for k in c:
		if int(c[k]) > 0: out[str(k).to_lower()] = int(c[k]) * n
	return out


## Wie viele lassen sich anwerben: Vorrat, Rohstoffe und ein freier oder passender Armeeplatz.
static func max_anwerbbar(key: String, vorrat_n: int, ressourcen: Dictionary, armee: Array, creatures: Dictionary) -> int:
	if vorrat_n <= 0 or not Rules_Town.has_slot(armee, key): return 0
	var n := vorrat_n
	var einzel := preis(key, 1, creatures)
	for r in einzel:
		n = mini(n, int(ressourcen.get(r, 0)) / int(einzel[r]))
	return maxi(n, 0)


## Anwerben: zahlt, mindert den Vorrat, legt die Kreaturen in die Armee. false = nichts passiert.
static func anwerben(obj: Dictionary, key: String, n: int, ressourcen: Dictionary, armee: Array, creatures: Dictionary) -> bool:
	var v: Dictionary = obj.get("_vorrat", {})
	if n <= 0 or int(v.get(key, 0)) < n: return false
	var kosten := preis(key, n, creatures)
	if not Rules_Town.can_afford(kosten, ressourcen) or not Rules_Town.has_slot(armee, key): return false
	Rules_Town.pay(kosten, ressourcen)
	v[key] = int(v[key]) - n
	Rules_Town.add_to_army(armee, key, n)
	return true


## Anwerben für eine Karawane (S-160): zahlt und mindert den Vorrat, ohne Armee -- die Kreaturen lädt
## Rules_Karawane.zuladen. `obj` ist das Kartenobjekt oder sein gesicherter Zustand (map_state.monsters[ort]), beide
## tragen `_vorrat`. false = nichts passiert.
static func abgeben(obj: Dictionary, key: String, n: int, ressourcen: Dictionary, creatures: Dictionary) -> bool:
	var v: Dictionary = obj.get("_vorrat", {})
	if n <= 0 or int(v.get(key, 0)) < n: return false
	var kosten := preis(key, n, creatures)
	if not Rules_Town.can_afford(kosten, ressourcen): return false
	Rules_Town.pay(kosten, ressourcen)
	v[key] = int(v[key]) - n
	return true
