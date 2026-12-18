"""Grundlinien für KampfEnv (L-030): woran sich ein gelernter Agent messen muss.

  zufall      irgendeine erlaubte Nummer
  heuristik   „nächstes Ziel angreifen“: schießen, wenn es geht (auf den wertvollsten Gegner), sonst den nächsten
              erreichbaren Gegner im Nahkampf, sonst auf den nächsten Gegner zugehen, sonst warten, sonst verteidigen

Beide lesen nur, was der Server schickt: den Vektor, die erlaubten Nummern und – für die Aufteilung von Vektor und
Nummern – seine Info-Nachricht. Keine Regel, keine eigene Geometrie außer dem Abstand zweier Felder.
"""
from __future__ import annotations

import numpy as np


def zufall(rng: np.random.Generator, erlaubt: list[int]) -> int:
    return int(erlaubt[int(rng.integers(len(erlaubt)))])


class Heuristik:
    def __init__(self, info: dict):
        self.merkmale = list(info["merkmale"])
        self.n = len(self.merkmale)
        self.plaetze = int(info["plaetze"])
        self.spalten = int(info["spalten"])
        self.zeilen = int(info["zeilen"])
        self.warten = int(info["warten"])
        self.verteidigen = int(info["verteidigen"])
        self.schuss_ab = int(info["schuss_ab"])
        self.nahkampf_ab = int(info["nahkampf_ab"])
        self.feld_ab = int(info["feld_ab"])
        self.i = {name: k for k, name in enumerate(self.merkmale)}

    def _gegner(self, b: np.ndarray, k: int, name: str) -> float:
        return float(b[(self.plaetze + k) * self.n + self.i[name]])

    def __call__(self, b: np.ndarray, erlaubt: list[int]) -> int:
        schuesse = [a for a in erlaubt if self.schuss_ab <= a < self.nahkampf_ab]
        if schuesse:                                   # den wertvollsten beschießbaren Gegner
            return max(schuesse, key=lambda a: self._gegner(b, a - self.schuss_ab, "power") + self._gegner(b, a - self.schuss_ab, "anzahl"))
        nahkaempfe = [a for a in erlaubt if self.nahkampf_ab <= a < self.feld_ab]
        if nahkaempfe:                                 # den nächsten erreichbaren Gegner
            return min(nahkaempfe, key=lambda a: self._gegner(b, a - self.nahkampf_ab, "abstand"))
        felder = [a for a in erlaubt if a >= self.feld_ab]
        ziele = [(self._gegner(b, k, "x") * (self.spalten - 1), self._gegner(b, k, "y") * (self.zeilen - 1))
                 for k in range(self.plaetze) if self._gegner(b, k, "vorhanden") > 0.5]
        if felder and ziele:                           # auf den nächsten Gegner zu (Felder und Vektor sind gleich gespiegelt)
            def naehe(a: int) -> float:
                x, y = (a - self.feld_ab) % self.spalten, (a - self.feld_ab) // self.spalten
                return min(max(abs(x - zx), abs(y - zy)) for zx, zy in ziele)
            return min(felder, key=naehe)
        if self.warten in erlaubt:
            return self.warten
        return self.verteidigen
