"""Schnelle Rechnung eines Kampfnetzes (kampfnetz.json, Format 2: Stapelnetz) nur mit NumPy.

Dieselbe Rechnung wie `training/kampfenv/netzrechnung.vorwaerts_stapel`, aber die Gewichte werden einmal in Arrays
gelegt und die sieben Stapel je Seite in einem Matrixprodukt gerechnet. Ein Arbeiter braucht damit weder PyTorch noch
eine Grafikkarte – nur Python, NumPy und Godot. `pruefen()` vergleicht mit der Referenzrechnung.
"""
from __future__ import annotations

import hashlib
import json
from pathlib import Path

import numpy as np

PLAETZE, MERKMALE, GLOBAL = 7, 27, 5
FELDER, ZAUBER = 120, 4
VORHANDEN, HANDELNDER = 0, 1
MIT_TANH_AM_ENDE = {"kodierer_eigen": True, "kodierer_feind": True, "lage": True, "kopf": False,
                    "bewerter_feind": False, "bewerter_eigen": False}


def datei_hash(pfad: str | Path) -> str:
    return hashlib.sha256(Path(pfad).read_bytes()).hexdigest()[:16]


class Netz:
    """Lädt ein Dokument; `logits(b)` liefert die 196 Aktionswerte."""

    def __init__(self, doc: dict | str | Path):
        if not isinstance(doc, dict):
            doc = json.loads(Path(doc).read_text(encoding="utf-8"))
        assert int(doc.get("fassung", 1)) == 2, "nur Stapelnetz (Format 2)"
        self.doc = doc
        # Helden-Stufe 2: Aufteilung des Vektors aus den Breiten (Fassung 2: 27 + 5, Fassung 3: 53 + 251)
        h = int(doc["module"]["kodierer_eigen"][-1]["aus"])
        self.merkmale = int(doc["module"]["kodierer_eigen"][0]["ein"])
        self.glob = int(doc["module"]["lage"][0]["ein"]) - 4 * h
        self.laenge = 2 * PLAETZE * self.merkmale + self.glob
        self.ketten = {}
        for name, schichten in doc["module"].items():
            self.ketten[name] = [(np.asarray(s["w"], np.float64).reshape(s["aus"], s["ein"]).T.copy(),
                                  np.asarray(s["b"], np.float64)) for s in schichten]

    def _kette(self, name: str, a: np.ndarray) -> np.ndarray:
        """a: [..., ein] → [..., aus] (Zeilen sind unabhängige Eingänge)."""
        schichten = self.ketten[name]
        for k, (w, b) in enumerate(schichten):
            a = a @ w + b
            if k < len(schichten) - 1 or MIT_TANH_AM_ENDE[name]:
                a = np.tanh(a)
        return a

    def logits(self, x) -> np.ndarray:
        x = np.asarray(x, np.float64)
        m = self.merkmale
        eigen = x[: PLAETZE * m].reshape(PLAETZE, m)
        feind = x[PLAETZE * m: 2 * PLAETZE * m].reshape(PLAETZE, m)
        glob = x[2 * PLAETZE * m:]
        m_e, m_f = eigen[:, VORHANDEN] > 0.5, feind[:, VORHANDEN] > 0.5
        z_roh = self._kette("kodierer_eigen", eigen)
        w_roh = self._kette("kodierer_feind", feind)
        z, w = z_roh * m_e[:, None], w_roh * m_f[:, None]
        mittel_z = z.sum(0) / max(1.0, float(m_e.sum()))
        mittel_w = w.sum(0) / max(1.0, float(m_f.sum()))
        handelnder = (z * eigen[:, HANDELNDER:HANDELNDER + 1]).sum(0)
        max_w = np.where(m_f[:, None], w_roh, -1.0).max(0)
        c = self._kette("lage", np.concatenate([mittel_z, mittel_w, handelnder, max_w, glob]))
        kopf = self._kette("kopf", c)
        c_je = np.broadcast_to(c, (PLAETZE, c.shape[0]))
        bf = self._kette("bewerter_feind", np.concatenate([c_je, w], 1))
        be = self._kette("bewerter_eigen", np.concatenate([c_je, z], 1))
        teile = [kopf[0:2], bf[:, 0], bf[:, 1], kopf[2:2 + FELDER]]
        for k in range(ZAUBER):
            teile += [kopf[2 + FELDER + k: 3 + FELDER + k], bf[:, 2 + k], be[:, k]]
        return np.concatenate(teile)

    def wahl(self, b, maske) -> int:
        return int(np.argmax(np.where(maske, self.logits(b), -np.inf)))

    def wahrscheinlichkeiten(self, b, maske) -> np.ndarray:
        y = np.where(maske, self.logits(b), -np.inf)
        y = np.exp(y - y.max())
        return y / y.sum()


def pruefen(doc_pfad: str, lagen: int = 200, keim: int = 1) -> float:
    """Größte Abweichung zur Referenzrechnung auf zufälligen Eingängen (mit gültigen `vorhanden`-Merkmalen)."""
    import sys
    sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "training"))
    from kampfenv.netzrechnung import vorwaerts_stapel
    doc = json.loads(Path(doc_pfad).read_text(encoding="utf-8"))
    netz = Netz(doc)
    rng = np.random.default_rng(keim)
    groesste = 0.0
    for _ in range(lagen):
        m = netz.merkmale
        x = rng.normal(size=netz.laenge)
        for s in range(2 * PLAETZE):
            x[s * m + VORHANDEN] = float(rng.random() < 0.7)
            x[s * m + HANDELNDER] = 0.0
        x[VORHANDEN] = 1.0
        x[HANDELNDER] = 1.0
        groesste = max(groesste, float(np.abs(netz.logits(x) - vorwaerts_stapel(doc["module"], x)).max()))
    return groesste
