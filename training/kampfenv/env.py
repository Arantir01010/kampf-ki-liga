"""KampfEnv – der Regelkern des Ports als Gymnasium-Umgebung (L-030).

Eine Episode ist ein Kampf. Die Umgebung ist nur Leitung: Beobachtung, erlaubte Nummern und Belohnung kommen vom
Kampfserver (`Rules_KI_Beobachtung`, `Rules_KI_Aktionen`), die Größe von Vektor und Aktionsraum aus seiner
Info-Nachricht. Python rechnet keine Regel und fügt der Beobachtung nichts hinzu (L-080: was das Netz sieht, muss
GDScript später genauso liefern).

**Hänger:** antwortet der Server nicht innerhalb der Frist (oder reißt die Leitung), bricht die Umgebung nicht ab. Sie
schreibt eine **Fallakte** nach `laeufe/haenger/` (Reset-Befehl, alle Züge bis dahin, die letzten Zeilen des Servers –
damit ist der Kampf wiederholbar: `haenger_suchen.py --fall …`), startet einen neuen Server und beendet die Episode als
abgebrochen mit Belohnung 0 und `info["haenger"] = True`. Ein langer Lernlauf überlebt so einen Fehler des Kerns, und
der Fehler geht trotzdem nicht verloren. Gezählt wird in `env.haenger`.

    env = KampfEnv()                      # Prüfarmeen (training), Lernseite 0, Gegner "wert"
    obs, info = env.reset(seed=1)
    maske = env.action_masks()            # für MaskablePPO (sb3-contrib)
    obs, r, fertig, abgebrochen, info = env.step(aktion)
"""
from __future__ import annotations

import base64
import json
import os
import time
from pathlib import Path
from typing import Any

import gymnasium as gym
import numpy as np
from gymnasium import spaces

from .server import PROJEKT, Kampfserver

PRUEFARMEEN = PROJEKT / "data" / "pruefarmeen.json"
PRUEFARMEEN_GROSS = PROJEKT / "data" / "pruefarmeen_gross.json"      # L-210: rueckhalt_bauen.py
FALLABLAGE = Path(__file__).resolve().parents[1] / "laeufe" / "haenger"


class _Haenger(Exception):
    """Innen: der Server hat nicht geantwortet; die Fallakte ist geschrieben, ein neuer Server läuft."""


class KampfOhneZug(RuntimeError):
    """Ein fest vorgegebener Kampf (Paar und Seed in den Optionen) endete, ohne dass die Lernseite je am Zug war.
    `ende` ist die Schlussnachricht des Servers – die Bewertung zählt den Kampf damit trotzdem."""

    def __init__(self, ende: dict):
        super().__init__("Die Lernseite kam in diesem Kampf nie zum Zug.")
        self.ende = ende


def pruefarmeen(menge: str = "training") -> list[dict]:
    """Die festen Prüfarmeen: `training` und `rueckhalt` aus pruefarmeen.json (L-090), `rueckhalt_gross` aus
    pruefarmeen_gross.json (L-210: 128 gewürfelte Paare aus festem Keim, disjunkt zu Training und Auswahl)."""
    daten = json.load(open(PRUEFARMEEN, encoding="utf-8"))
    if menge in daten:
        return daten[menge]
    return json.load(open(PRUEFARMEEN_GROSS, encoding="utf-8"))[menge]


class KampfEnv(gym.Env):
    """Ein Kampf je Episode gegen eine benannte Regel des Ports.

    paare         Liste von {"a": Armee, "b": Armee} oder ein Würfel `f(rng) -> Paar` (kampfenv.armeen, L-040);
                  Vorgabe: die Trainingspaare der Prüfarmeen. L-290: ein Paar darf `held_neu_a`/`held_neu_b` und
                  `"koeder": "lernseite"` tragen – sie gehen so in den reset (`koeder: [Lernseite]`)
    lernseite     0 (Angreifer), 1 (Verteidiger) oder "wechselnd" (je Episode ausgelost)
    gegner        Regel der anderen Seite: "wert", "gierig", "gesucht", …
    max_aktionen  Reißleine des Kerns; ein abgebrochener Kampf endet mit truncated=True
    reihum        Paare der Reihe nach statt ausgelost (für Messungen)
    beobachtung   Helden-Stufe 2: Fassung der Beobachtung, die der Server schreibt (3: mit Helden, Zaubern, Effekten,
                  Maschinen – 993 Zahlen); None = Vorgabe des Kerns (Fassung 2, 383 Zahlen)
    lehrer        Name einer Regel ("wert"): jeder Zug trägt dann in info["lehrer"] die Nummer, die sie hier wählte
                  (Vortraining am Lehrer, L-040); kostet je Zug eine Bewertung mehr, deshalb nur auf Wunsch
    frist         Sekunden, die der Server für eine Antwort hat; danach Fallakte und Neustart (siehe oben)

    Selbstspiel-Liga (L-120): Ist `gegner_pool` eine nicht leere Liste von Netzdateien (Format data/kampfnetz.json), spielt
    je Kampf mit Anteil `anteil_regel` die Regel `gegner`, sonst ein zufälliges Netz aus dem Pool ("netz:<Datei>").
    Ohne Pool wird nichts zusätzlich gewürfelt – Seeds und Kämpfe bleiben wie zuvor.

    Gegnermix (L-300): Ist `gegner_mix` eine nicht leere Liste [(Gegner, Gewicht), …] – Regeln oder "netz:<Datei>" –,
    zieht jeder Kampf seinen Gegner nach den Gewichten; Pool und `anteil_regel` gelten dann nicht.
    Formung (L-300): `formung` > 0 schaltet die Taktik-Formung aus kampfenv.taktik.Formung zu (Regeln und Gewichte
    `formung_gewichte`, Vorgabe aus data/ki_strategiewissen.json, kampftaktik), mal `formung`; nach
    `formung_abklingen` eigenen Schritten dieser Umgebung linear auf 0. Vorgabe 0: alles wie vorher.
    """

    metadata = {"render_modes": []}

    def __init__(self, paare: list[dict] | None = None, lernseite: int | str = 0, gegner: str = "wert",
                 max_aktionen: int = 300, reihum: bool = False, godot: str | None = None, port: int | None = None,
                 lehrer: str = "", frist: float = 30.0, lehrer_durchgriff: list[str] | None = None,
                 sieg_gewicht: float = 1.0, beobachtung: int | None = None):
        super().__init__()
        # Helden-Stufe 2: Fassung der Beobachtung; ohne Angabe die Umgebungsvariable KAMPF_BEOBACHTUNG (setzt ein Plan mit
        # "beobachtung": 3 in lernen_ppo.py für alle Umgebungen und Prozesse), sonst die Vorgabe des Kerns (2)
        if beobachtung is None and os.environ.get("KAMPF_BEOBACHTUNG"):
            beobachtung = int(os.environ["KAMPF_BEOBACHTUNG"])
        self.beobachtung = beobachtung
        self.sieg_gewicht = float(sieg_gewicht)            # L-120: Gewicht des Endergebnisses in der Belohnung
        # L-120: gesetzt, würfelt der Kern vor dem nächsten Zug neu (Suche mit frischen Stichproben, Kampfserver "wuerfel");
        # step() verbraucht den Wert
        self.wuerfel: int | None = None
        self.lehrer_durchgriff = list(lehrer_durchgriff or [])    # I-520: Messung, nur mit lehrer
        self._godot = godot
        self.frist = float(frist)
        self.haenger = 0
        self._befehl: dict = {}
        self._zuege: list[int] = []
        self._gesichert: dict[int, tuple] = {}             # Zustand sichern: Kennung -> (Befehl, Züge, Seite)
        self.paare = paare if paare is not None else pruefarmeen("training")
        self.lehrer = lehrer
        self._lehrer_nummer = -1
        self.lernseite = lernseite
        self.gegner = gegner
        self.gegner_pool: list[str] = []
        self.anteil_regel = 1.0
        self.gegner_mix: list = []                          # L-300
        # L-310: Wahrscheinlichkeit, dass die Lernseite bei "wechselnd" angreift; None = Münzwurf wie bisher (gleiche Würfe)
        self.angreifer_anteil: float | None = None
        # L-320: geteilter PFSP-Stand (kampfenv.pfsp) ersetzt die festen Gewichte des Gegnermixes; None = wie bisher
        self.pfsp = None
        # L-320: Angreifer-Lehrplan – greift die Lernseite an, startet sie mit Anteil `vorteil_anteil` mit Stückzahlen
        # mal (1 + angreifer_vorteil); den Wert setzt der Lauf je Rollout (fällt linear auf 0). None = aus, kein Wurf
        self.vorteil_anteil: float | None = None
        self.angreifer_vorteil = 0.0
        self._gegner_jetzt = ""
        self.formung = 0.0                                   # L-300
        self.formung_gamma = 0.995
        self.formung_gewichte: dict | None = None
        self.formung_abklingen = 0
        self._formung = None
        self._b_alt: np.ndarray | None = None
        self._maske_alt: np.ndarray | None = None
        self.max_aktionen = int(max_aktionen)
        self.reihum = reihum
        self.server = Kampfserver(godot, port, frist=self.frist, binaer=True, beobachtung=beobachtung)
        self.info_server: dict = self.server.info
        self.laenge = int(self.info_server["laenge"])
        self.aktionen = int(self.info_server["aktionen"])
        self.observation_space = spaces.Box(0.0, 2.0, (self.laenge,), np.float32)
        self.action_space = spaces.Discrete(self.aktionen)
        self._erlaubt: list[int] = [0]
        self._seite = 0
        self._naechstes = 0
        self._laeuft = False
        self._optionen: dict[str, Any] = {}
        self._wuerfe = 0
        self._offen: dict = {}
        self._sendefehler: Exception | None = None
        self.kaempfe = 0
        self.schritte = 0

    # ------------------------------------------------------------ Gymnasium
    def reset(self, *, seed: int | None = None, options: dict[str, Any] | None = None):
        self.reset_senden(seed=seed, options=options)
        return self.reset_empfangen()

    def step(self, action):
        self.step_senden(action)
        return self.step_empfangen()

    # ------------------------------------------------------------ in zwei Hälften (L-150, KampfVecEnv)
    # `reset` und `step` sind je Senden und Abholen. KampfVecEnv schickt erst allen Servern ihre Nachricht und holt
    # dann die Antworten – so rechnen die Godot-Prozesse gleichzeitig, und ein Python-Prozess bedient alle Umgebungen.
    # Einzeln gerufen verhält sich die Umgebung wie vorher: dieselben Würfe aus `np_random` in derselben Reihenfolge.
    def reset_senden(self, *, seed: int | None = None, options: dict[str, Any] | None = None) -> None:
        super().reset(seed=seed)
        self._optionen = options or {}
        if self._laeuft:
            self._zu_ende_spielen()
        self._wuerfe = 0
        self._wurf_senden()

    def _wurf_senden(self) -> None:
        options = self._optionen
        if "paar" in options:
            paar = options["paar"] if isinstance(options["paar"], dict) else self.paare[int(options["paar"])]
        elif callable(self.paare):
            paar = self.paare(self.np_random)
        elif self.reihum:
            paar = self.paare[self._naechstes % len(self.paare)]
            self._naechstes += 1
        else:
            paar = self.paare[int(self.np_random.integers(len(self.paare)))]
        if "lernseite" in options:
            self._seite = int(options["lernseite"])
        elif self.lernseite == "wechselnd" and self.angreifer_anteil is not None:   # L-310
            self._seite = 0 if self.np_random.random() < float(self.angreifer_anteil) else 1
        elif self.lernseite == "wechselnd":
            self._seite = int(self.np_random.integers(2))
        else:
            self._seite = int(self.lernseite)
        keim = int(options["kampf_seed"]) if "kampf_seed" in options else int(self.np_random.integers(1, 2**31 - 1))
        gegner = self.gegner
        if self.gegner_mix and "gegner" not in options:      # L-300: Gegnermix nach Gewichten
            gewichte = np.array([float(w) for _, w in self.gegner_mix], dtype=float)
            if getattr(self, "pfsp", None) is not None:      # L-320: Gewichte aus der Niederlagenquote
                gewichte = np.array(self.pfsp.gewichte(), dtype=float)
            gegner = str(self.gegner_mix[int(self.np_random.choice(len(gewichte), p=gewichte / gewichte.sum()))][0])
        elif self.gegner_pool and "gegner" not in options and self.np_random.random() >= self.anteil_regel:
            gegner = "netz:" + str(self.gegner_pool[int(self.np_random.integers(len(self.gegner_pool)))])
        armee_a = paar["a"]
        if getattr(self, "vorteil_anteil", None) is not None and "paar" not in options:    # L-320: Angreifer-Lehrplan
            los = self.np_random.random() < float(self.vorteil_anteil)
            v = float(self.angreifer_vorteil)
            if los and v > 0 and self._seite == 0:
                armee_a = [{**e, "count": max(1, int(round(int(e["count"]) * (1.0 + v))))} for e in paar["a"]]
        self._gegner_jetzt = str(options.get("gegner", gegner))
        befehl = {"befehl": "reset", "armee_a": armee_a, "armee_b": paar["b"], "seed": keim,
                  "lernseiten": [self._seite], "gegner": options.get("gegner", gegner), "max_aktionen": self.max_aktionen}
        if self.sieg_gewicht != 1.0:
            befehl["sieg_gewicht"] = self.sieg_gewicht
        # L-290: Helden (der Server baut sie, L-270) und Köder-Splitter der Lernseite (K-954), wenn das Paar sie trägt
        for k in ("held_neu_a", "held_neu_b"):
            if k in paar:
                befehl[k] = paar[k]
        if paar.get("koeder") == "lernseite":
            befehl["koeder"] = [self._seite]
        if self.lehrer:
            befehl["lehrer"] = self.lehrer
            if self.lehrer_durchgriff:
                befehl["lehrer_durchgriff"] = self.lehrer_durchgriff
        self._befehl, self._zuege = befehl, []
        self._abschicken(befehl)

    def reset_empfangen(self):
        options = self._optionen
        fest = "paar" in options and "kampf_seed" in options
        while True:                              # ein Kampf, in dem die Lernseite nie zum Zug kommt, zählt nicht
            self._wuerfe += 1
            try:
                n = self._abholen()
            except _Haenger:
                if fest:
                    raise RuntimeError("Der fest vorgegebene Kampf hängt den Server auf – Fallakte unter " + str(FALLABLAGE))
                n = None                         # anderer Wurf, neuer Server
            if n is not None:
                if n["art"] == "zug":
                    self._laeuft = True
                    self.kaempfe += 1
                    b = self._beobachtung(n)
                    info = self._info(n)
                    self._formung_start(b)
                    return b, info
                if n["art"] == "fehler":
                    raise RuntimeError("Kampfserver: " + str(n.get("grund")))
                if n["art"] == "ende" and fest:
                    raise KampfOhneZug(n)        # ein neuer Wurf änderte nichts – der Kampf ist fest vorgegeben
            if self._wuerfe >= 24:
                raise RuntimeError("In 24 Versuchen kam kein Kampf mit einem Zug der Lernseite zustande – Armeen und Server prüfen.")
            self._wurf_senden()

    def step_senden(self, action) -> None:
        if not self._laeuft:
            raise RuntimeError("step() nach dem Ende der Episode – erst reset() rufen")
        self._zuege.append(int(action))
        if self.formung > 0:
            self._maske_alt = self.action_masks()
        self.schritte += 1
        befehl = {"befehl": "step", "aktion": int(action)}
        if self.wuerfel is not None:
            befehl["wuerfel"] = int(self.wuerfel)
            self.wuerfel = None
        self._abschicken(befehl)

    def step_empfangen(self):
        try:
            n = self._abholen()
        except _Haenger:
            self._lehrer_nummer = -1
            self._erlaubt = [int(self.info_server.get("verteidigen", 0))]
            info = {"sieger": -1, "gewonnen": False, "seite": self._seite, "aktionen": len(self._zuege), "ungueltig": 0,
                    "wert": {"0": 0.0, "1": 0.0}, "anfang": {}, "abgebrochen": True, "haenger": True,
                    "erlaubt": list(self._erlaubt)}
            return np.zeros(self.laenge, np.float32), 0.0, False, True, info
        if n["art"] == "zug":
            b = self._beobachtung(n)
            r = float(n["r"])
            info = self._info(n)
            r += self._formung_schritt(b)                    # L-300: 0 ohne Formung
            return b, r, False, False, info
        if n["art"] != "ende":
            raise RuntimeError("Kampfserver: " + json.dumps(n, ensure_ascii=False))
        self._laeuft = False
        self._lehrer_nummer = -1
        self._erlaubt = [int(self.info_server.get("verteidigen", 0))]
        abgebrochen = bool(n["abgebrochen"])
        info = {"sieger": int(n["sieger"]), "gewonnen": int(n["sieger"]) == self._seite, "seite": self._seite,
                "aktionen": int(n["aktionen"]), "ungueltig": int(n["ungueltig"]), "wert": n["wert"],
                "durchgriffe": int(n.get("durchgriffe", 0)),
                "anfang": n.get("anfang", {}),
                "abgebrochen": abgebrochen, "erlaubt": list(self._erlaubt)}
        r = float(n["r"].get(str(self._seite), 0.0)) + self._formung_schritt(None)
        if getattr(self, "pfsp", None) is not None:          # L-320: Abbruch an der Zuggrenze zählt als nicht gewonnen
            self.pfsp.eintragen(self._gegner_jetzt, info["gewonnen"])
        return (np.zeros(self.laenge, np.float32), r, not abgebrochen, abgebrochen, info)

    # L-300: Taktik-Formung. Die Maske der alten Lage wird beim Senden gemerkt (step_senden), die Rechnung steht in taktik.
    def _formung_start(self, b: np.ndarray) -> None:
        if self.formung <= 0:
            return
        if self._formung is None:
            from .taktik import Formung
            self._formung = Formung(self.formung_gewichte, self.formung_gamma)
        self._formung.start(b)
        self._b_alt = b

    def _formung_schritt(self, b_neu: np.ndarray | None) -> float:
        if self.formung <= 0 or self._formung is None or self._b_alt is None or not self._zuege:
            return 0.0
        faktor = self.formung
        if self.formung_abklingen > 0:
            faktor *= max(0.0, 1.0 - self.schritte / float(self.formung_abklingen))
        r = self._formung.schritt(self._b_alt, self._maske_alt, self._zuege[-1], b_neu) * faktor
        self._b_alt = b_neu
        return float(r)

    def action_masks(self) -> np.ndarray:
        """Welche Nummern jetzt gelten – die Schnittstelle von MaskablePPO (sb3-contrib)."""
        m = np.zeros(self.aktionen, dtype=bool)
        m[self._erlaubt] = True
        return m

    def lehrer_nummer(self) -> int:
        """Die Nummer, die der Lehrer in der jetzigen Lage wählte (−1 ohne Lehrer oder nach dem Ende)."""
        return self._lehrer_nummer

    # ------------------------------------------------------------ Zustand sichern (Kampfserver "sichern"/"laden")
    def sichern(self) -> int:
        """Den laufenden Kampf mitten in der jetzigen Entscheidung sichern (vor step); liefert die Kennung."""
        if not self._laeuft:
            raise RuntimeError("sichern() geht nur mitten in einem Kampf")
        try:
            n = self._austausch({"befehl": "sichern"})
        except _Haenger:
            raise RuntimeError("Der Kampfserver antwortet nicht auf sichern – Fallakte unter " + str(FALLABLAGE)) from None
        if n.get("art") != "gesichert":
            raise RuntimeError("Kampfserver: " + json.dumps(n, ensure_ascii=False))
        self._gesichert[int(n["kennung"])] = (self._befehl, list(self._zuege), self._seite)
        return int(n["kennung"])

    def laden(self, kennung: int):
        """Einen gesicherten Kampf fortsetzen (ein laufender wird verworfen) – wie reset(): (Beobachtung, info) der
        Entscheidung, an der gesichert wurde."""
        befehl, zuege, seite = self._gesichert.get(int(kennung), (self._befehl, [], self._seite))
        try:
            n = self._austausch({"befehl": "laden", "kennung": int(kennung)})
        except _Haenger:
            raise RuntimeError("Der Kampfserver antwortet nicht auf laden – Fallakte unter " + str(FALLABLAGE)) from None
        if n.get("art") != "zug":
            raise RuntimeError("Kampfserver: " + json.dumps(n, ensure_ascii=False))
        self._befehl, self._zuege, self._seite = befehl, list(zuege), seite
        self._laeuft = True
        return self._beobachtung(n), self._info(n)

    def freigeben(self, kennung: int) -> None:
        """Eine Sicherung im Server löschen."""
        self._gesichert.pop(int(kennung), None)
        try:
            n = self._austausch({"befehl": "freigeben", "kennung": int(kennung)})
        except _Haenger:
            raise RuntimeError("Der Kampfserver antwortet nicht auf freigeben – Fallakte unter " + str(FALLABLAGE)) from None
        if n.get("art") != "frei":
            raise RuntimeError("Kampfserver: " + json.dumps(n, ensure_ascii=False))

    def close(self) -> None:
        if getattr(self, "server", None) is not None:
            self.server.schliessen()
            self.server = None

    # ------------------------------------------------------------ innen
    def _austausch(self, nachricht: dict) -> dict:
        """Senden und die Antwort lesen. Bleibt sie aus: Fallakte schreiben, Server ersetzen, `_Haenger` werfen."""
        self._abschicken(nachricht)
        return self._abholen()

    def _abschicken(self, nachricht: dict) -> None:
        """Nur senden; ein Fehler dabei zeigt sich erst beim Abholen – dort wird er wie ein Hänger behandelt."""
        self._offen, self._sendefehler = nachricht, None
        try:
            self.server.senden(nachricht)
        except (TimeoutError, ConnectionError, OSError) as fehler:
            self._sendefehler = fehler

    def _abholen(self) -> dict:
        nachricht = self._offen
        try:
            if self._sendefehler is not None:
                raise self._sendefehler
            return self.server.lesen()
        except (TimeoutError, ConnectionError, OSError) as fehler:
            self.haenger += 1
            self._laeuft = False
            try:
                FALLABLAGE.mkdir(parents=True, exist_ok=True)
                # id(self): mehrere Umgebungen in einem Prozess (KampfVecEnv) teilen sich die Prozessnummer
                ziel = FALLABLAGE / f"fall_{os.getpid()}_{id(self) % 100000}_{self.haenger}_{int(time.time())}.json"
                with open(ziel, "w", encoding="utf-8", newline="\n") as f:
                    json.dump({"datum": time.strftime("%Y-%m-%dT%H:%M:%S"), "befehl": self._befehl, "zuege": self._zuege,
                               "letzte_nachricht": nachricht, "fehler": repr(fehler), "frist_s": self.frist,
                               "server_ausgabe": list(self.server.ausgabe)[-40:]}, f, ensure_ascii=False, indent=1)
            except OSError:
                pass                             # die Akte ist Beleg, kein Grund, den Lauf zu verlieren
            self.server.abschiessen()
            self.server = Kampfserver(self._godot, None, frist=self.frist, binaer=True, beobachtung=self.beobachtung)
            raise _Haenger() from fehler

    def _beobachtung(self, n: dict) -> np.ndarray:
        self._erlaubt = [int(x) for x in n["erlaubt"]]
        if "b64" in n:                           # Protokoll 2 (L-150): float32 wie im Port, ungerundet
            b = np.frombuffer(base64.b64decode(n["b64"]), dtype="<f4")
        else:
            b = np.asarray(n["b"], dtype=np.float32)
        return np.clip(b, 0.0, 2.0)

    def _info(self, n: dict) -> dict:
        info = {"seite": int(n["seite"]), "stapel": n.get("stapel", ""), "erlaubt": list(self._erlaubt)}
        self._lehrer_nummer = int(n.get("lehrer", -1))
        if self.lehrer:
            info["lehrer"] = self._lehrer_nummer
        return info

    def _zu_ende_spielen(self) -> None:
        """Ein neues reset() mitten im Kampf: den alten mit 'verteidigen' auslaufen lassen (der Server kennt kein Abbrechen)."""
        while self._laeuft:
            try:
                if self._austausch({"befehl": "step", "aktion": int(self.info_server.get("verteidigen", 0))})["art"] == "ende":
                    self._laeuft = False
            except _Haenger:
                return                           # `_austausch` hat den Kampf schon beendet und den Server ersetzt
