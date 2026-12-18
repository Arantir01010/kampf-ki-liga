"""Taktische Kennzahlen aus der Beobachtung (L-300): Deckung der Schützen und Abwarten bei Fernkampfvorteil.

Liest nur den Beobachtungsvektor der Fassung 2 (`rules/ki_beobachtung.gd`) und die gewählte Nummer
(`rules/ki_aktionen.gd`) – keine Regel des Kerns, keine Kopie davon. Die Lernseite steht im Vektor immer links
(x gespiegelt), die Gegenseite also rechts: „vorrücken“ heißt x größer.

Begriffe **[Annahme: L-300]**, gewählt, weil sie aus dem Vektor allein ablesbar sind:
- **frei**: ein eigener Schütze, an dessen Fußabdruck kein Gegnerstapel angrenzt (Tschebyschew-Abstand der
  Fußabdrücke > 1). Ein angrenzender Gegner bindet den Schützen im Original (Nahkampfabzug) – das ist es, was die
  Aufstellung verhindern soll.
- **geschirmt**: ein freier Schütze, vor dem (x größer, Abstand in y höchstens 2) ein eigener Nahkämpfer steht.
- **Fernkampfvorteil**: die eigene Fernkampfmacht (Σ Anzahl × Power der Schützen) ist größer als die gegnerische und
  größer als null.
- **abwarten**: ein eigener Nahkämpfer, der gerade keinen Gegner im Nahkampf erreicht, wählt verteidigen, warten oder
  ein Feld, das nicht weiter nach vorn liegt als sein jetziges.

`potential(b)` ist das Formungspotenzial Φ ∈ [0, 1] (Anteil freier eigener Schützen, gewichtet nach Macht). Die
Umgebung formt damit potenzialbasiert (Ng, Harada, Russell 1999: F = γΦ(s') − Φ(s)) – das ändert die beste Politik
nicht, lenkt aber die Suche; Gewicht klein halten.
"""
from __future__ import annotations

import math

import numpy as np

PLAETZE = 7
MERKMALE = 27
SPALTEN = 12
ZEILEN = 10
# Stellen in MERKMAL_NAMEN (rules/ki_beobachtung.gd, Fassung 2)
VORHANDEN, HANDELND, ANZAHL, POWER, SCHUETZE, GROSS, X, Y = 0, 1, 2, 6, 14, 17, 18, 19
# Nummern (rules/ki_aktionen.gd, Fassung 2)
VERTEIDIGEN, WARTEN, SCHUSS_AB, NAHKAMPF_AB, FELD_AB, ZAUBER_AB = 0, 1, 2, 9, 16, 136


def _log_zurueck(v: float, hoechst: float) -> float:
    return math.exp(float(v) * math.log(1.0 + hoechst)) - 1.0


def stapel(b: np.ndarray) -> tuple[list[dict], list[dict]]:
    """(eigene, fremde) Stapel mit Platz, Feld, Größe, Schütze, Macht."""
    eigene, fremde = [], []
    for k in range(2 * PLAETZE):
        m = b[k * MERKMALE:(k + 1) * MERKMALE]
        if m[VORHANDEN] < 0.5:
            continue
        g = 2 if m[GROSS] > 0.5 else 1
        s = {"platz": k % PLAETZE, "x": int(round(float(m[X]) * (SPALTEN - 1))), "y": int(round(float(m[Y]) * (ZEILEN - 1))),
             "g": g, "schuetze": bool(m[SCHUETZE] > 0.5), "handelnd": bool(m[HANDELND] > 0.5),
             "macht": _log_zurueck(m[ANZAHL], 10000.0) * _log_zurueck(m[POWER], 10000.0)}
        (eigene if k < PLAETZE else fremde).append(s)
    return eigene, fremde


def abstand(a: dict, c: dict) -> int:
    """Tschebyschew-Abstand der Fußabdrücke (0 = überlappend, 1 = angrenzend)."""
    dx = max(0, max(a["x"], c["x"]) - min(a["x"] + a["g"] - 1, c["x"] + c["g"] - 1))
    dy = max(0, max(a["y"], c["y"]) - min(a["y"] + a["g"] - 1, c["y"] + c["g"] - 1))
    return max(dx, dy)


def frei(s: dict, fremde: list[dict]) -> bool:
    return all(abstand(s, f) > 1 for f in fremde)


def geschirmt(s: dict, eigene: list[dict], fremde: list[dict]) -> bool:
    return frei(s, fremde) and any(not e["schuetze"] and e["x"] > s["x"] and abs(e["y"] - s["y"]) <= 2 for e in eigene)


def fernkampfvorteil(eigene: list[dict], fremde: list[dict]) -> bool:
    e = sum(s["macht"] for s in eigene if s["schuetze"])
    f = sum(s["macht"] for s in fremde if s["schuetze"])
    return e > 0 and e > f


def potential(b: np.ndarray) -> float:
    eigene, fremde = stapel(b)
    sch = [s for s in eigene if s["schuetze"]]
    gesamt = sum(s["macht"] for s in sch)
    if gesamt <= 0 or not fremde:
        return 0.0
    return sum(s["macht"] for s in sch if frei(s, fremde)) / gesamt


class Zaehler:
    """Sammelt die Kennzahlen über viele Entscheidungen der Lernseite."""

    def __init__(self):
        self.schuetzen = 0          # Beobachtungen (Entscheidung × eigener Schütze)
        self.frei = 0
        self.geschirmt = 0
        self.vorteil_lagen = 0      # Entscheidungen eines Nahkämpfers ohne Nahkampfziel bei Fernkampfvorteil
        self.vorteil_abwarten = 0
        self.ohne_lagen = 0         # dieselben Entscheidungen ohne Fernkampfvorteil (Vergleich)
        self.ohne_abwarten = 0

    def zug(self, b: np.ndarray, maske: np.ndarray, aktion: int) -> None:
        eigene, fremde = stapel(b)
        if not fremde:
            return
        for s in eigene:
            if s["schuetze"]:
                self.schuetzen += 1
                self.frei += int(frei(s, fremde))
                self.geschirmt += int(geschirmt(s, eigene, fremde))
        ich = next((s for s in eigene if s["handelnd"]), None)
        if ich is None or ich["schuetze"]:
            return
        if bool(np.any(maske[NAHKAMPF_AB:FELD_AB])):     # ein Gegner ist im Nahkampf erreichbar: keine Wartelage
            return
        w = wartet(ich, aktion)
        if fernkampfvorteil(eigene, fremde):
            self.vorteil_lagen += 1
            self.vorteil_abwarten += int(w)
        else:
            self.ohne_lagen += 1
            self.ohne_abwarten += int(w)

    def mischen(self, anderer: "Zaehler") -> None:
        for k, v in vars(anderer).items():
            setattr(self, k, getattr(self, k) + v)

    def kennzahlen(self) -> dict:
        def q(a, n):
            return round(a / n, 4) if n else None
        return {"schuetzen_frei": q(self.frei, self.schuetzen), "schuetzen_geschirmt": q(self.geschirmt, self.schuetzen),
                "abwarten_bei_vorteil": q(self.vorteil_abwarten, self.vorteil_lagen),
                "abwarten_ohne_vorteil": q(self.ohne_abwarten, self.ohne_lagen),
                "n_schuetzen": self.schuetzen, "n_vorteil": self.vorteil_lagen, "n_ohne": self.ohne_lagen}


# Gewichte der Formung je Regel: Vorgabe aus data/ki_strategiewissen.json, kampftaktik.regeln[].belohnung
# (Zweig claude/ki-strategiewissen, PR 150, 16.12.2026) [Annahme: Community-Strategie]. Nur die Regeln, deren Maß aus
# dem Beobachtungsvektor ablesbar ist; die übrigen (vergeltung_abholen, koeder, ohne_vergeltung_zuerst,
# initiative_zuerst, flaeche_streuen, verlust_hochwert) brauchen das Kampfprotokoll und fehlen hier.
GEWICHTE = {"schuetzen_decken": 0.02, "schuetzen_binden": 0.02, "abwarten_fernkampf": 0.01, "fokusfeuer": 0.02,
            "stapel_toeten": 0.03}


def binden_anteil(eigene: list[dict], fremde: list[dict]) -> float:
    """Anteil (nach Macht) der feindlichen Schützen, an die ein eigener Stapel grenzt."""
    sch = [s for s in fremde if s["schuetze"]]
    gesamt = sum(s["macht"] for s in sch)
    if gesamt <= 0:
        return 0.0
    return sum(s["macht"] for s in sch if any(abstand(s, e) <= 1 for e in eigene)) / gesamt


def wartet(ich: dict, aktion: int) -> bool:
    a = int(aktion)
    if a in (VERTEIDIGEN, WARTEN):
        return True
    return FELD_AB <= a < ZAUBER_AB and (a - FELD_AB) % SPALTEN <= ich["x"]


class Formung:
    """Belohnungsformung je Entscheidung der Lernseite (L-300). Deckung und Binden potenzialbasiert
    (F = γΦ(b') − Φ(b), am Ende Φ = 0), Abwarten, Fokusfeuer und vernichtete Stapel als kleine Zuschläge."""

    def __init__(self, gewichte: dict | None = None, gamma: float = 0.995):
        self.w = dict(GEWICHTE if gewichte is None else gewichte)
        self.gamma = float(gamma)
        self.phi = 0.0
        self.ziel = -1

    def _phi(self, b: np.ndarray | None) -> float:
        if b is None:
            return 0.0
        eigene, fremde = stapel(b)
        if not fremde:
            return 0.0
        return (self.w.get("schuetzen_decken", 0.0) * potential(b)
                + self.w.get("schuetzen_binden", 0.0) * binden_anteil(eigene, fremde))

    def start(self, b: np.ndarray) -> None:
        self.phi = self._phi(b)
        self.ziel = -1

    def schritt(self, b_alt: np.ndarray, maske_alt: np.ndarray | None, aktion: int, b_neu: np.ndarray | None) -> float:
        phi_neu = self._phi(b_neu)
        r = (self.gamma * phi_neu if b_neu is not None else 0.0) - self.phi
        self.phi = phi_neu
        eigene, fremde = stapel(b_alt)
        ich = next((s for s in eigene if s["handelnd"]), None)
        a = int(aktion)
        # Abwarten: eigener Nahkämpfer ohne Nahkampfziel bei Fernkampfvorteil
        w = self.w.get("abwarten_fernkampf", 0.0)
        if w and ich is not None and not ich["schuetze"] and fremde and fernkampfvorteil(eigene, fremde):
            if maske_alt is None or not bool(np.any(maske_alt[NAHKAMPF_AB:FELD_AB])):
                r += w if wartet(ich, a) else 0.0
        # Fokusfeuer: dasselbe Ziel wie der letzte eigene Angriff, solange es lebt
        w = self.w.get("fokusfeuer", 0.0)
        if SCHUSS_AB <= a < FELD_AB:
            ziel = (a - SCHUSS_AB) if a < NAHKAMPF_AB else (a - NAHKAMPF_AB)
            if w and ziel == self.ziel and any(f["platz"] == ziel for f in fremde):
                r += w
            self.ziel = ziel
        # vernichtete feindliche Stapel seit der letzten eigenen Entscheidung
        w = self.w.get("stapel_toeten", 0.0)
        if w and b_neu is not None:
            r += w * max(0, len(fremde) - len(stapel(b_neu)[1]))
        return r
