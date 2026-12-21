"""Die Liga: misst ein eingereichtes Netz gegen den Champion und entscheidet, ob es neuer Champion wird.

  python liga/liga.py einreichungen/<github-name>/<netzname>              messen, Ergebnis ausgeben
  python liga/liga.py einreichungen/<github-name>/<netzname> --schreiben  dazu ergebnis.json schreiben und, wenn es
                                                                          gewinnt, Champion und Rangliste erneuern

Ablauf (docs/REGELN.md, Saison 2 seit Helden-Stufe 3):
  Gemessen wird auf zwei verdeckten Mengen: der Menge ohne Helden (wie in Saison 1, bitgleich) und der Heldenmenge
  (jedes Paar mit einem gewürfelten Helden auf beiden Seiten, `HELDEN_WUERFEL`).
  1. Haupttest: Herausforderer gegen Champion auf beiden Mengen, jedes Paar mit jedem Startwert auf beiden Seiten.
     Bestanden, wenn die Untergrenze des 95-%-Bereichs der Elo-Differenz über beide Mengen zusammen über 0 liegt und
     keine Menge allein gesichert schlechter ist (Obergrenze ihres 95-%-Bereichs über 0).
  2. Bestätigungslauf: dasselbe mit frischen Armeepaaren und Startwerten. Die Schätzung (beide Mengen) muss über 0
     liegen, beide Läufe zusammen müssen die 95-%-Regel erfüllen, und über beide Läufe ist keine Menge gesichert
     schlechter.
  3. Gegenprobe: Herausforderer und Champion spielen gegen die geschriebene Kampf-KI (`wert`), auf beiden Mengen. Der
     Herausforderer darf dort auf jeder Menge höchstens 3 Prozentpunkte schlechter sein als der Champion.
  Mit `--helden-paare 0` entfällt die Heldenmenge (nur zum Vortesten); dann gelten die Regeln von Saison 1.

Die verdeckten Armeepaare entstehen aus dem Geheimnis LIGA_GEHEIM (Umgebungsvariable, im Repo nur als GitHub-Secret).
Ohne Geheimnis nimmt die Liga einen öffentlichen Startwert; so kann jeder lokal vortesten, zählt aber nicht.
Braucht Godot 4.7 (KAMPFKERN_GODOT), Python 3.12+, numpy und gymnasium.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
import os
import shutil
import sys
from concurrent.futures import ProcessPoolExecutor
from datetime import datetime, timezone
from pathlib import Path

import numpy as np

WURZEL = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(WURZEL / "training"))
sys.path.insert(0, str(WURZEL / "liga"))

CHAMPION = WURZEL / "kern" / "data" / "kampfnetz.json"
CHAMPION_INFO = WURZEL / "netze" / "champion.json"
RANGLISTE = WURZEL / "RANGLISTE.md"
OEFFENTLICH = "oeffentlich-nur-zum-vortesten"
GEGENPROBE_TOLERANZ = 0.03
Z95 = 1.959964
# Helden-Stufe 3: Saison 2 misst zusätzlich auf einer Heldenmenge (docs/REGELN.md, „Saisons“). Der Würfel ist der
# Armeewürfel des Trainings mit Heldenwürfel (Stufe 1), aber jedes Paar trägt Helden: Kämpfe ohne Helden misst schon
# die alte Menge, und so geht keine Rechenzeit der Heldenmenge an heldenlose Kämpfe. Gleich starke Heldenpaare im
# selben Anteil wie im Training.
SAISON = 2
HELDEN_WUERFEL = {"helden": True, "helden_anteil": 1.0, "helden_gleich": 0.3}
MENGEN = ("ohne_helden", "mit_helden")


# ---------------------------------------------------------------- Kämpfe
def _keim(geheim: str, lauf: str) -> int:
    return int.from_bytes(hashlib.sha256(f"{geheim}:{lauf}".encode()).digest()[:8], "little") % (2**31 - 1)


def armeepaare(geheim: str, lauf: str, n: int, helden: bool = False) -> list[dict]:
    """Die verdeckten Paare eines Laufs. Ohne Helden genau wie in Saison 1 (Keim `<lauf>:armeen`, Vorgabewürfel); die
    Heldenmenge hat einen eigenen Keim (`<lauf>:helden:armeen`) und eigene Namen, damit die alte Menge bitgleich bleibt
    und keine Doppelpartie der einen Menge mit einer der anderen zusammenfällt."""
    from kampfenv.armeen import Armeewuerfel
    if not helden:
        wuerfel = Armeewuerfel()
        rng = np.random.default_rng(_keim(geheim, lauf + ":armeen"))
        return [{"name": f"{lauf} {i + 1:03d}", **wuerfel(rng)} for i in range(n)]
    wuerfel = Armeewuerfel(**HELDEN_WUERFEL)
    rng = np.random.default_rng(_keim(geheim, lauf + ":helden:armeen"))
    return [{"name": f"{lauf} held {i + 1:03d}", **wuerfel(rng)} for i in range(n)]


def startwerte(geheim: str, lauf: str, n: int, helden: bool = False) -> list[int]:
    rng = np.random.default_rng(_keim(geheim, lauf + (":helden:seeds" if helden else ":seeds")))
    return [int(x) for x in rng.integers(1, 2**31 - 1, n)]


def _politik(doc: dict):
    from einreichung_pruefen import vorwaerts

    def wahl(b, maske, info) -> int:
        return int(np.argmax(np.where(maske, vorwaerts(doc, np.asarray(b, np.float64)), -np.inf)))
    return wahl


def _teil_spielen(auftrag: dict) -> list[dict]:
    """Ein Arbeitsprozess: spielt seine Paare mit allen Startwerten auf beiden Seiten. Ergebnis je Kampf 1 / 0,5 / 0."""
    from kampfenv.env import KampfEnv, KampfOhneZug
    doc = json.loads(Path(auftrag["netz"]).read_text(encoding="utf-8"))
    politik = _politik(doc)
    # Helden-Stufe 2: die Lage in der Fassung, in der das Netz liest (das Gegnernetz rechnet im Kern seine eigene)
    env = KampfEnv(paare=auftrag["paare"], gegner=auftrag["gegner"], max_aktionen=300,
                   beobachtung=int(doc.get("beobachtung_fassung", 2)))
    aus = []
    try:
        for paar in auftrag["paare"]:
            for seed in auftrag["seeds"]:
                for seite in (0, 1):
                    try:
                        b, info = env.reset(options={"paar": paar, "lernseite": seite, "kampf_seed": int(seed)})
                        fertig = False
                        while not fertig:
                            b, r, ende, abbruch, info = env.step(politik(b, env.action_masks(), info))
                            fertig = ende or abbruch
                        sieger = int(info["sieger"])
                    except KampfOhneZug as e:
                        sieger = int(e.ende["sieger"])
                    punkte = 1.0 if sieger == seite else (0.0 if sieger == 1 - seite else 0.5)
                    aus.append({"paar": paar["name"], "seed": int(seed), "seite": seite, "punkte": punkte})
    finally:
        env.close()
    return aus


def spielen(netz: Path, gegner: str, paare: list[dict], seeds: list[int], prozesse: int) -> list[dict]:
    prozesse = max(1, min(prozesse, len(paare)))
    teile = [paare[i::prozesse] for i in range(prozesse)]
    auftraege = [{"netz": str(netz), "gegner": gegner, "paare": t, "seeds": seeds} for t in teile if t]
    if prozesse == 1:
        return _teil_spielen(auftraege[0])
    with ProcessPoolExecutor(max_workers=prozesse) as pool:
        return [k for teil in pool.map(_teil_spielen, auftraege) for k in teil]


# ---------------------------------------------------------------- Statistik
def elo(s: float) -> float:
    s = min(max(s, 1e-4), 1 - 1e-4)
    return 400.0 * math.log10(s / (1.0 - s))


def auswerten(kaempfe: list[dict]) -> dict:
    """Elo-Differenz mit 95-%-Bereich. Einheit ist die Doppelpartie (dasselbe Paar, derselbe Startwert, beide Seiten),
    damit der Vorteil einer Seite nicht als Zufall zählt."""
    doppel: dict[tuple, list[float]] = {}
    for k in kaempfe:
        doppel.setdefault((k["paar"], k["seed"]), []).append(k["punkte"])
    werte = np.array([np.mean(v) for v in doppel.values()], np.float64)
    n = len(werte)
    s = float(werte.mean()) if n else 0.5
    se = float(werte.std(ddof=1) / math.sqrt(n)) if n > 1 else 0.5
    unten, oben = s - Z95 * se, s + Z95 * se
    return {"kaempfe": len(kaempfe), "doppelpartien": n,
            "siege": sum(1 for k in kaempfe if k["punkte"] == 1.0),
            "niederlagen": sum(1 for k in kaempfe if k["punkte"] == 0.0),
            "unentschieden": sum(1 for k in kaempfe if k["punkte"] == 0.5),
            "punktquote": round(s, 4), "elo": round(elo(s), 1),
            "elo_unten": round(elo(unten), 1), "elo_oben": round(elo(oben), 1)}


# ---------------------------------------------------------------- Ablauf
def mengen_spielen(netz: Path, gegner: str, geheim: str, lauf: str, paare_n: int, helden_n: int, seeds_n: int,
                   prozesse: int) -> dict[str, list[dict]]:
    """Spielt einen Lauf auf beiden Mengen. Ohne Heldenpaare (helden_n = 0) nur die Menge ohne Helden."""
    k = {"ohne_helden": spielen(netz, gegner, armeepaare(geheim, lauf, paare_n), startwerte(geheim, lauf, seeds_n), prozesse)}
    if helden_n > 0:
        k["mit_helden"] = spielen(netz, gegner, armeepaare(geheim, lauf, helden_n, True),
                                  startwerte(geheim, lauf, seeds_n, True), prozesse)
    return k


def _je_menge(*laeufe: dict[str, list[dict]]) -> dict[str, dict]:
    return {m: auswerten([k for l in laeufe for k in l[m]]) for m in MENGEN if all(m in l for l in laeufe)}


def _alle(*laeufe: dict[str, list[dict]]) -> list[dict]:
    return [k for l in laeufe for m in MENGEN for k in l.get(m, [])]


def _gesichert_schlechter(mengen: dict[str, dict]) -> list[str]:
    return [m for m, e in mengen.items() if e["elo_oben"] <= 0]


def messen(ordner: Path, geheim: str, paare_n: int, seeds_n: int, gegenprobe_n: int, prozesse: int,
           helden_n: int = 0, helden_gegenprobe_n: int = 0) -> dict:
    netz = ordner / "kampfnetz.json"
    champ = "netz:" + str(CHAMPION.resolve())
    champion_kopie = WURZEL / "liga" / ".champion_vorher.json"
    shutil.copyfile(CHAMPION, champion_kopie)          # der Champion, gegen den gemessen wurde (für die Gegenprobe)
    erg: dict = {"geheim": "LIGA_GEHEIM" if geheim != OEFFENTLICH else OEFFENTLICH, "saison": SAISON,
                 "mengen": {}}

    k1 = mengen_spielen(netz, champ, geheim, "haupt", paare_n, helden_n, seeds_n, prozesse)
    erg["haupttest"] = auswerten(_alle(k1))            # beide Mengen zusammen: das zählt für Urteil und Elo
    erg["mengen"]["haupttest"] = _je_menge(k1)
    print(_zeile("Haupttest", erg["haupttest"]), flush=True)
    for m, e in erg["mengen"]["haupttest"].items():
        print(_zeile("  " + m, e), flush=True)
    schlechter = _gesichert_schlechter(erg["mengen"]["haupttest"])
    if erg["haupttest"]["elo_unten"] <= 0:
        erg["entscheidung"] = "kein_champion"
        erg["grund"] = "Haupttest: Untergrenze des 95-%-Bereichs nicht über 0"
    elif schlechter:
        erg["entscheidung"] = "kein_champion"
        erg["grund"] = "Haupttest: gesichert schlechter auf der Menge " + ", ".join(schlechter)
    else:
        k2 = mengen_spielen(netz, champ, geheim, "bestaetigung", paare_n, helden_n, seeds_n, prozesse)
        erg["bestaetigung"] = auswerten(_alle(k2))
        erg["zusammen"] = auswerten(_alle(k1, k2))
        erg["mengen"]["bestaetigung"] = _je_menge(k2)
        erg["mengen"]["zusammen"] = _je_menge(k1, k2)
        print(_zeile("Bestätigung", erg["bestaetigung"]), flush=True)
        print(_zeile("Zusammen", erg["zusammen"]), flush=True)
        for m, e in erg["mengen"]["zusammen"].items():
            print(_zeile("  " + m, e), flush=True)
        schlechter = _gesichert_schlechter(erg["mengen"]["zusammen"])
        if erg["bestaetigung"]["elo"] <= 0 or erg["zusammen"]["elo_unten"] <= 0:
            erg["entscheidung"] = "kein_champion"
            erg["grund"] = "Bestätigungslauf nicht bestanden"
        elif schlechter:
            erg["entscheidung"] = "kein_champion"
            erg["grund"] = "Bestätigungslauf: über beide Läufe gesichert schlechter auf der Menge " + ", ".join(schlechter)
        else:
            erg["gegenprobe"] = {}
            for m, n in (("ohne_helden", gegenprobe_n), ("mit_helden", helden_gegenprobe_n if helden_n > 0 else 0)):
                if n <= 0:
                    continue
                paare_g = armeepaare(geheim, "gegenprobe", n, m == "mit_helden")
                seeds_g = startwerte(geheim, "gegenprobe", 2, m == "mit_helden")
                g_neu = auswerten(spielen(netz, "wert", paare_g, seeds_g, prozesse))
                g_alt = auswerten(spielen(champion_kopie, "wert", paare_g, seeds_g, prozesse))
                erg["gegenprobe"][m] = {"herausforderer": g_neu, "champion": g_alt}
                print(_zeile(f"Gegenprobe neu {m}", g_neu), flush=True)
                print(_zeile(f"Gegenprobe alt {m}", g_alt), flush=True)
            schwach = [m for m, g in erg["gegenprobe"].items()
                       if g["herausforderer"]["punktquote"] < g["champion"]["punktquote"] - GEGENPROBE_TOLERANZ]
            if schwach:
                erg["entscheidung"] = "kein_champion"
                erg["grund"] = ("Gegenprobe: gegen die geschriebene KI deutlich schwächer als der Champion (Menge "
                                + ", ".join(schwach) + ")")
            else:
                erg["entscheidung"] = "neuer_champion"
                erg["grund"] = "alle drei Prüfungen bestanden"
    champion_kopie.unlink(missing_ok=True)
    return erg


def _zeile(name: str, e: dict) -> str:
    return (f"{name:<28} {e['siege']:4d} S / {e['unentschieden']:3d} U / {e['niederlagen']:4d} N   "
            f"Punkte {100 * e['punktquote']:5.1f} %   Elo {e['elo']:+7.1f}  [{e['elo_unten']:+7.1f} … {e['elo_oben']:+7.1f}]")


def markdown(ordner: Path, erg: dict) -> str:
    rel = ordner.relative_to(WURZEL).as_posix()
    h = erg["haupttest"]
    z = [f"### Liga-Ergebnis für `{rel}`", "",
         f"**Entscheidung: {'neuer Champion' if erg['entscheidung'] == 'neuer_champion' else 'kein neuer Champion'}** "
         f"({erg['grund']})", "",
         "| Prüfung | Kämpfe | S / U / N | Punkte | Elo gegen Champion | 95-%-Bereich |", "|---|---|---|---|---|---|"]
    mengen = erg.get("mengen", {})
    namen = {"ohne_helden": "ohne Helden", "mit_helden": "mit Helden"}
    for name, schluessel, e in [("Haupttest", "haupttest", h), ("Bestätigung", "bestaetigung", erg.get("bestaetigung")),
                                ("Beide zusammen", "zusammen", erg.get("zusammen"))]:
        if not e:
            continue
        teile = mengen.get(schluessel, {})
        zeilen = [(f"**{name}**" if len(teile) > 1 else name, e)]
        if len(teile) > 1:
            zeilen += [(f"{name}, {namen[m]}", teile[m]) for m in MENGEN if m in teile]
        for titel, x in zeilen:
            z.append(f"| {titel} | {x['kaempfe']} | {x['siege']} / {x['unentschieden']} / {x['niederlagen']} | "
                     f"{100 * x['punktquote']:.1f} % | {x['elo']:+.1f} | {x['elo_unten']:+.1f} … {x['elo_oben']:+.1f} |")
    if "gegenprobe" in erg:
        g = erg["gegenprobe"]
        if "herausforderer" in g:                        # Ergebnis aus Saison 1: eine Menge
            g = {"ohne_helden": g}
        teile = [f"{namen[m]}: Herausforderer {100 * x['herausforderer']['punktquote']:.1f} %, Champion "
                 f"{100 * x['champion']['punktquote']:.1f} %" for m, x in g.items()]
        z += ["", "Gegenprobe gegen die geschriebene KI – " + "; ".join(teile)
              + " (erlaubt: je Menge höchstens 3 Punkte schlechter)."]
    if len(mengen.get("haupttest", {})) > 1:
        z += ["", f"_Saison {erg.get('saison', SAISON)}: Urteil und Elo über beide Mengen zusammen; keine Menge darf "
                  "allein gesichert schlechter sein (docs/REGELN.md)._"]
    if erg["geheim"] == OEFFENTLICH:
        z += ["", "_Gemessen mit dem öffentlichen Startwert: nur ein Vortest, zählt nicht für die Liga._"]
    return "\n".join(z) + "\n"


def champion_info() -> dict:
    if CHAMPION_INFO.is_file():
        return json.loads(CHAMPION_INFO.read_text(encoding="utf-8"))
    return {"name": "startnetz", "autor": "Startnetz", "elo": 1000.0, "ordner": ""}


def rangliste_schreiben() -> None:
    champ = champion_info()
    zeilen = []
    for p in sorted((WURZEL / "einreichungen").glob("*/*/ergebnis.json")):
        e = json.loads(p.read_text(encoding="utf-8"))
        s = json.loads((p.parent / "steckbrief.json").read_text(encoding="utf-8"))
        zeilen.append({"elo": float(e.get("elo_absolut", 0)), "name": s["name"], "autor": s["autor"],
                       "datum": e.get("datum", "")[:10], "champion": e.get("entscheidung") == "neuer_champion",
                       "ordner": p.parent.relative_to(WURZEL).as_posix(), "ausgangspunkt": s.get("ausgangspunkt", ""),
                       "saison": int(e.get("saison", 1))})
    zeilen.append({"elo": 1000.0, "name": "startnetz", "autor": "Startnetz", "datum": "", "champion": True,
                   "ordner": "netze/startnetz", "ausgangspunkt": "Training des Ports (l240_b)", "saison": 1})
    zeilen.sort(key=lambda z: (-z["saison"], -z["elo"]))
    beste: dict[str, dict] = {}
    for z in zeilen:                                   # je Autor das beste Netz der jüngsten Saison, in der er misst
        beste.setdefault(z["autor"], z)
    t = ["# Rangliste", "",
         f"Aktueller Champion: **{champ['name']}** von **{champ['autor']}** (Elo {champ['elo']:.0f}).", "",
         "Elo ist auf das Startnetz bezogen (1000). Ein Netz bekommt die Elo des Champions, gegen den es gemessen wurde, "
         "plus seine gemessene Differenz.", "",
         f"Laufende Saison: **{SAISON}** – gemessen auf der Menge ohne Helden und der Heldenmenge zusammen "
         "(docs/REGELN.md, „Saisons“). Elo aus verschiedenen Saisons ist nicht direkt vergleichbar.", "",
         "## Bestleistung je Mitwirkendem", "", "| Platz | Autor | Netz | Elo | Saison | Datum |", "|---|---|---|---|---|---|"]
    for i, z in enumerate(sorted(beste.values(), key=lambda z: (-z["saison"], -z["elo"])), 1):
        t.append(f"| {i} | {z['autor']} | [{z['name']}]({z['ordner']}) | {z['elo']:.0f} | {z['saison']} | {z['datum']} |")
    t += ["", "## Alle gemessenen Netze", "", "| Elo | Saison | Netz | Autor | Champion geworden | Ausgangspunkt | Datum |",
          "|---|---|---|---|---|---|---|"]
    for z in zeilen:
        t.append(f"| {z['elo']:.0f} | {z['saison']} | [{z['name']}]({z['ordner']}) | {z['autor']} | {'ja' if z['champion'] else ''} | "
                 f"{z['ausgangspunkt']} | {z['datum']} |")
    RANGLISTE.write_text("\n".join(t) + "\n", encoding="utf-8")


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("ordner", type=Path)
    ap.add_argument("--paare", type=int, default=160, help="Armeepaare je Lauf (Vorgabe 160)")
    ap.add_argument("--seeds", type=int, default=2, help="Startwerte je Paar (Vorgabe 2, also 640 Kämpfe je Lauf)")
    ap.add_argument("--gegenprobe", type=int, default=48, help="Armeepaare der Gegenprobe")
    ap.add_argument("--helden-paare", type=int, default=160,
                    help="Heldenpaare je Lauf (Vorgabe 160, Saison 2; 0 = ohne Heldenmenge, nur zum Vortesten)")
    ap.add_argument("--helden-gegenprobe", type=int, default=48, help="Heldenpaare der Gegenprobe")
    ap.add_argument("--prozesse", type=int, default=os.cpu_count() or 2)
    ap.add_argument("--schreiben", action="store_true", help="ergebnis.json schreiben, Champion und Rangliste erneuern")
    ap.add_argument("--markdown", type=Path, help="Zusammenfassung als Markdown hierhin (für den Kommentar im Pull Request)")
    a = ap.parse_args()

    from einreichung_pruefen import pruefen
    ordner = a.ordner.resolve()
    fehler = pruefen(ordner)
    if fehler:
        print("Einreichung abgelehnt:\n  - " + "\n  - ".join(fehler))
        if a.markdown:
            a.markdown.write_text("### Einreichung abgelehnt\n\n" + "\n".join(f"- {f}" for f in fehler) + "\n", encoding="utf-8")
        return 2
    geheim = os.environ.get("LIGA_GEHEIM", "") or OEFFENTLICH
    if a.schreiben and geheim == OEFFENTLICH:
        print("--schreiben braucht LIGA_GEHEIM: ohne Geheimnis ist es nur ein Vortest.")
        return 2
    if a.schreiben and a.helden_paare <= 0:
        print(f"--schreiben braucht die Heldenmenge (Saison {SAISON}): --helden-paare 0 ist nur ein Vortest.")
        return 2
    champ = champion_info()
    erg = messen(ordner, geheim, a.paare, a.seeds, a.gegenprobe, a.prozesse, a.helden_paare, a.helden_gegenprobe)
    erg["datum"] = datetime.now(timezone.utc).isoformat(timespec="seconds")
    erg["gegen_champion"] = {"name": champ["name"], "autor": champ["autor"], "elo": champ["elo"]}
    erg["elo_absolut"] = round(float(champ["elo"]) + erg["haupttest"]["elo"], 1)
    erg["einstellungen"] = {"paare": a.paare, "seeds": a.seeds, "gegenprobe": a.gegenprobe,
                            "helden_paare": a.helden_paare, "helden_gegenprobe": a.helden_gegenprobe,
                            "heldenwuerfel": HELDEN_WUERFEL}
    md = markdown(ordner, erg)
    print("\n" + md)
    if a.markdown:
        a.markdown.write_text(md, encoding="utf-8")
    if a.schreiben:
        (ordner / "ergebnis.json").write_text(json.dumps(erg, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
        if erg["entscheidung"] == "neuer_champion":
            s = json.loads((ordner / "steckbrief.json").read_text(encoding="utf-8"))
            shutil.copyfile(ordner / "kampfnetz.json", CHAMPION)
            CHAMPION_INFO.write_text(json.dumps({"name": s["name"], "autor": s["autor"], "elo": erg["elo_absolut"],
                                                 "ordner": ordner.relative_to(WURZEL).as_posix(), "seit": erg["datum"]},
                                                ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
        rangliste_schreiben()
    return 0 if erg["entscheidung"] == "neuer_champion" else 1


if __name__ == "__main__":
    sys.exit(main())
