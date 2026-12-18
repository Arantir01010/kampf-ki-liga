"""L-320: Gegnerauswahl nach Niederlagenquote (prioritized fictitious self-play, wie AlphaStar).

Statt fester Anteile aus `--gegner-mix` zieht jeder Trainingskampf seinen Gegner nach einem Gewicht, das aus der laufend
gemessenen Siegquote der Lernseite gegen genau diesen Gegner folgt: f(p) = (1 - p) ** exponent. Gegner, gegen die die
Lernseite oft verliert, kommen häufiger; keiner fällt unter `mindest` (Anteil je Gegner), damit nichts vergessen wird.
Gezählt werden die letzten `fenster` Kämpfe je Gegner; bis dahin gilt die Schätzung (Siege + 1) / (Kämpfe + 2).

Ein Stand wird von allen Umgebungen eines Laufs geteilt (KampfVecEnv hält sie im Hauptprozess, L-150). Die Auslosung
bleibt je Saat deterministisch – je Kampf derselbe eine Wurf aus `np_random` –, nur die Gewichte wandern mit der Zeit.
[Annahme: L-320, Exponent 2 und Fenster nach AlphaStar (Vinyals u. a. 2019, „PFSP hard“), Mindestanteil Port-Wahl]
"""
from __future__ import annotations

from collections import deque
from pathlib import PurePath

VORGABE = {"exponent": 2.0, "mindest": 0.03, "fenster": 200}


class PfspStand:
    def __init__(self, namen: list[str], exponent: float = 2.0, mindest: float = 0.03, fenster: int = 200):
        if not namen:
            raise ValueError("PFSP braucht mindestens einen Gegner")
        self.namen = [str(n) for n in namen]
        self.exponent = float(exponent)
        self.mindest = min(float(mindest), 1.0 / len(self.namen))
        self.fenster = int(fenster)
        self.ergebnisse: dict[str, deque] = {n: deque(maxlen=self.fenster) for n in self.namen}

    @classmethod
    def aus_optionen(cls, namen: list[str], optionen: dict | None) -> "PfspStand":
        o = {**VORGABE, **(optionen or {})}
        return cls(namen, o["exponent"], o["mindest"], o["fenster"])

    def eintragen(self, gegner: str, gewonnen: bool) -> None:
        if gegner in self.ergebnisse:
            self.ergebnisse[gegner].append(1 if gewonnen else 0)

    def siegquote(self, gegner: str) -> float:
        e = self.ergebnisse[gegner]
        return (sum(e) + 1.0) / (len(e) + 2.0)

    def gewichte(self) -> list[float]:
        f = [(1.0 - self.siegquote(n)) ** self.exponent for n in self.namen]
        s = sum(f)
        roh = [x / s for x in f] if s > 0 else [1.0 / len(f)] * len(f)
        rest = 1.0 - self.mindest * len(self.namen)
        return [self.mindest + rest * x for x in roh]

    def zeile(self) -> str:
        teile = []
        for n, w in zip(self.namen, self.gewichte()):
            kurz = "netz:" + PurePath(n[5:].replace("\\", "/")).parent.name if n.startswith("netz:") else n
            teile.append(f"{kurz} {100 * w:.1f} % (Sieg {100 * self.siegquote(n):.0f} %, n {len(self.ergebnisse[n])})")
        return "PFSP: " + "; ".join(teile)

    def als_dict(self) -> dict:
        return {"exponent": self.exponent, "mindest": self.mindest, "fenster": self.fenster,
                "ergebnisse": {n: list(e) for n, e in self.ergebnisse.items()},
                "gewichte": dict(zip(self.namen, self.gewichte()))}

    def laden(self, d: dict) -> None:
        for n, e in (d.get("ergebnisse") or {}).items():
            if n in self.ergebnisse:
                self.ergebnisse[n].clear()
                self.ergebnisse[n].extend(int(x) for x in e)
