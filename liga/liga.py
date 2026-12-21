"""Die Liga: misst ein eingereichtes Netz gegen den Champion und entscheidet, ob es neuer Champion wird.

  python liga/liga.py einreichungen/<github-name>/<netzname>              messen, Ergebnis ausgeben
  python liga/liga.py einreichungen/<github-name>/<netzname> --schreiben  dazu ergebnis.json schreiben und, wenn es
                                                                          gewinnt, Champion und Rangliste erneuern

Ablauf (docs/REGELN.md):
  1. Haupttest: Herausforderer gegen Champion auf verdeckten Armeepaaren, jedes Paar mit jedem Startwert auf beiden
     Seiten. Bestanden, wenn die Untergrenze des 95-%-Bereichs der Elo-Differenz über 0 liegt.
  2. Bestätigungslauf: dasselbe mit frischen Armeepaaren und Startwerten. Die Schätzung muss über 0 liegen und beide
     Läufe zusammen müssen die 95-%-Regel ebenfalls erfüllen.
  3. Gegenprobe: Herausforderer und Champion spielen gegen die geschriebene Kampf-KI (`wert`). Der Herausforderer darf
     dort höchstens 3 Prozentpunkte schlechter sein als der Champion.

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


# ---------------------------------------------------------------- Kämpfe
def _keim(geheim: str, lauf: str) -> int:
    return int.from_bytes(hashlib.sha256(f"{geheim}:{lauf}".encode()).digest()[:8], "little") % (2**31 - 1)


def armeepaare(geheim: str, lauf: str, n: int) -> list[dict]:
    from kampfenv.armeen import Armeewuerfel
    wuerfel = Armeewuerfel()
    rng = np.random.default_rng(_keim(geheim, lauf + ":armeen"))
    return [{"name": f"{lauf} {i + 1:03d}", **wuerfel(rng)} for i in range(n)]


def startwerte(geheim: str, lauf: str, n: int) -> list[int]:
    rng = np.random.default_rng(_keim(geheim, lauf + ":seeds"))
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
def messen(ordner: Path, geheim: str, paare_n: int, seeds_n: int, gegenprobe_n: int, prozesse: int) -> dict:
    netz = ordner / "kampfnetz.json"
    champ = "netz:" + str(CHAMPION.resolve())
    champion_kopie = WURZEL / "liga" / ".champion_vorher.json"
    shutil.copyfile(CHAMPION, champion_kopie)          # der Champion, gegen den gemessen wurde (für die Gegenprobe)
    erg: dict = {"geheim": "LIGA_GEHEIM" if geheim != OEFFENTLICH else OEFFENTLICH}

    k1 = spielen(netz, champ, armeepaare(geheim, "haupt", paare_n), startwerte(geheim, "haupt", seeds_n), prozesse)
    erg["haupttest"] = auswerten(k1)
    print(_zeile("Haupttest", erg["haupttest"]), flush=True)
    if erg["haupttest"]["elo_unten"] <= 0:
        erg["entscheidung"] = "kein_champion"
        erg["grund"] = "Haupttest: Untergrenze des 95-%-Bereichs nicht über 0"
    else:
        k2 = spielen(netz, champ, armeepaare(geheim, "bestaetigung", paare_n), startwerte(geheim, "bestaetigung", seeds_n), prozesse)
        erg["bestaetigung"] = auswerten(k2)
        erg["zusammen"] = auswerten(k1 + k2)
        print(_zeile("Bestätigung", erg["bestaetigung"]), flush=True)
        print(_zeile("Zusammen", erg["zusammen"]), flush=True)
        if erg["bestaetigung"]["elo"] <= 0 or erg["zusammen"]["elo_unten"] <= 0:
            erg["entscheidung"] = "kein_champion"
            erg["grund"] = "Bestätigungslauf nicht bestanden"
        else:
            paare_g = armeepaare(geheim, "gegenprobe", gegenprobe_n)
            seeds_g = startwerte(geheim, "gegenprobe", 2)
            g_neu = auswerten(spielen(netz, "wert", paare_g, seeds_g, prozesse))
            g_alt = auswerten(spielen(champion_kopie, "wert", paare_g, seeds_g, prozesse))
            erg["gegenprobe"] = {"herausforderer": g_neu, "champion": g_alt}
            print(_zeile("Gegenprobe neu", g_neu), flush=True)
            print(_zeile("Gegenprobe alt", g_alt), flush=True)
            if g_neu["punktquote"] < g_alt["punktquote"] - GEGENPROBE_TOLERANZ:
                erg["entscheidung"] = "kein_champion"
                erg["grund"] = "Gegenprobe: gegen die geschriebene KI deutlich schwächer als der Champion"
            else:
                erg["entscheidung"] = "neuer_champion"
                erg["grund"] = "alle drei Prüfungen bestanden"
    champion_kopie.unlink(missing_ok=True)
    return erg


def _zeile(name: str, e: dict) -> str:
    return (f"{name:<16} {e['siege']:4d} S / {e['unentschieden']:3d} U / {e['niederlagen']:4d} N   "
            f"Punkte {100 * e['punktquote']:5.1f} %   Elo {e['elo']:+7.1f}  [{e['elo_unten']:+7.1f} … {e['elo_oben']:+7.1f}]")


def markdown(ordner: Path, erg: dict) -> str:
    rel = ordner.relative_to(WURZEL).as_posix()
    h = erg["haupttest"]
    z = [f"### Liga-Ergebnis für `{rel}`", "",
         f"**Entscheidung: {'neuer Champion' if erg['entscheidung'] == 'neuer_champion' else 'kein neuer Champion'}** "
         f"({erg['grund']})", "",
         "| Prüfung | Kämpfe | S / U / N | Punkte | Elo gegen Champion | 95-%-Bereich |", "|---|---|---|---|---|---|"]
    for name, e in [("Haupttest", h), ("Bestätigung", erg.get("bestaetigung")), ("Beide zusammen", erg.get("zusammen"))]:
        if e:
            z.append(f"| {name} | {e['kaempfe']} | {e['siege']} / {e['unentschieden']} / {e['niederlagen']} | "
                     f"{100 * e['punktquote']:.1f} % | {e['elo']:+.1f} | {e['elo_unten']:+.1f} … {e['elo_oben']:+.1f} |")
    if "gegenprobe" in erg:
        g = erg["gegenprobe"]
        z += ["", f"Gegenprobe gegen die geschriebene KI: Herausforderer {100 * g['herausforderer']['punktquote']:.1f} %, "
                  f"Champion {100 * g['champion']['punktquote']:.1f} % (erlaubt: höchstens 3 Punkte schlechter)."]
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
                       "ordner": p.parent.relative_to(WURZEL).as_posix(), "ausgangspunkt": s.get("ausgangspunkt", "")})
    zeilen.append({"elo": 1000.0, "name": "startnetz", "autor": "Startnetz", "datum": "", "champion": True,
                   "ordner": "netze/startnetz", "ausgangspunkt": "Training des Ports (l240_b)"})
    zeilen.sort(key=lambda z: -z["elo"])
    beste: dict[str, dict] = {}
    for z in zeilen:
        beste.setdefault(z["autor"], z)
    t = ["# Rangliste", "",
         f"Aktueller Champion: **{champ['name']}** von **{champ['autor']}** (Elo {champ['elo']:.0f}).", "",
         "Elo ist auf das Startnetz bezogen (1000). Ein Netz bekommt die Elo des Champions, gegen den es gemessen wurde, "
         "plus seine gemessene Differenz.", "",
         "## Bestleistung je Mitwirkendem", "", "| Platz | Autor | Netz | Elo | Datum |", "|---|---|---|---|---|"]
    for i, z in enumerate(sorted(beste.values(), key=lambda z: -z["elo"]), 1):
        t.append(f"| {i} | {z['autor']} | [{z['name']}]({z['ordner']}) | {z['elo']:.0f} | {z['datum']} |")
    t += ["", "## Alle gemessenen Netze", "", "| Elo | Netz | Autor | Champion geworden | Ausgangspunkt | Datum |",
          "|---|---|---|---|---|---|"]
    for z in zeilen:
        t.append(f"| {z['elo']:.0f} | [{z['name']}]({z['ordner']}) | {z['autor']} | {'ja' if z['champion'] else ''} | "
                 f"{z['ausgangspunkt']} | {z['datum']} |")
    RANGLISTE.write_text("\n".join(t) + "\n", encoding="utf-8")


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("ordner", type=Path)
    ap.add_argument("--paare", type=int, default=160, help="Armeepaare je Lauf (Vorgabe 160)")
    ap.add_argument("--seeds", type=int, default=2, help="Startwerte je Paar (Vorgabe 2, also 640 Kämpfe je Lauf)")
    ap.add_argument("--gegenprobe", type=int, default=48, help="Armeepaare der Gegenprobe")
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
    champ = champion_info()
    erg = messen(ordner, geheim, a.paare, a.seeds, a.gegenprobe, a.prozesse)
    erg["datum"] = datetime.now(timezone.utc).isoformat(timespec="seconds")
    erg["gegen_champion"] = {"name": champ["name"], "autor": champ["autor"], "elo": champ["elo"]}
    erg["elo_absolut"] = round(float(champ["elo"]) + erg["haupttest"]["elo"], 1)
    erg["einstellungen"] = {"paare": a.paare, "seeds": a.seeds, "gegenprobe": a.gegenprobe}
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
