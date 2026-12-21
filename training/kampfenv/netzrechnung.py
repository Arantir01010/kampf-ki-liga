"""Die Rechnung eines Kampfnetzes aus seinem Dokument (kampfnetz.json, Format 2: Stapelnetz), nur mit NumPy.

Ohne PyTorch, damit die Liga und die Prüfung von Einreichungen keine Lernumgebung brauchen. Dieselbe Rechnung wie
`StapelNetz.forward_actor` (kampfenv/stapelnetz.py) und wie `Rules_KI_Netz` im Kern (kern/rules/ki_netz.gd).
"""
from __future__ import annotations

PLAETZE = 7
MERKMALE = 27                                        # Fassung 2 (L-240): + zeit_bis_zug
GLOBAL = 5
LAENGE = 2 * PLAETZE * MERKMALE + GLOBAL           # 383, Rules_KI_Beobachtung.LAENGE (Fassung 1: 369)
# Helden-Stufe 2: Fassung 3 (Rules_KI_Beobachtung.MERKMALE_F3, GLOBAL_F3) – je Fassung (Merkmale je Stapel, global)
FASSUNGEN = {2: (MERKMALE, GLOBAL), 3: (53, 251)}


def laenge(fassung: int = 2) -> int:
    m, g = FASSUNGEN[int(fassung)]
    return 2 * PLAETZE * m + g


def aufteilung(module: dict[str, list[dict]]) -> tuple[int, int]:
    """(Merkmale je Stapel, globale Zahlen) aus den Breiten eines Stapelnetzes – so rechnet dieselbe Funktion Netze
    der Fassungen 2 und 3."""
    m = int(module["kodierer_eigen"][0]["ein"])
    h = int(module["kodierer_eigen"][-1]["aus"])
    return m, int(module["lage"][0]["ein"]) - 4 * h
AKTIONEN = 196                                       # Rules_KI_Aktionen.ANZAHL (Fassung 2)
FELDER = 120
ZAUBER = 4
VORHANDEN, HANDELNDER = 0, 1                         # Merkmalsnummern (MERKMAL_NAMEN)

MODULE = ("kodierer_eigen", "kodierer_feind", "lage", "kopf", "bewerter_feind", "bewerter_eigen")
MIT_TANH_AM_ENDE = {"kodierer_eigen": True, "kodierer_feind": True, "lage": True, "kopf": False,
                    "bewerter_feind": False, "bewerter_eigen": False}


def vorwaerts_stapel(module: dict[str, list[dict]], x):
    """Dieselbe Rechnung wie `StapelNetz.forward_actor` und wie später in GDScript – aus dem Dokument, in numpy."""
    import numpy as np

    def lin(s: dict, a):
        return np.asarray(s["w"], np.float64).reshape(s["aus"], s["ein"]) @ a + np.asarray(s["b"], np.float64)

    def kette(name: str, a):
        schichten = module[name]
        for k, s in enumerate(schichten):
            a = lin(s, a)
            if k < len(schichten) - 1 or MIT_TANH_AM_ENDE[name]:
                a = np.tanh(a)
        return a

    x = np.asarray(x, np.float64)
    mz, _ = aufteilung(module)
    eigen = x[: PLAETZE * mz].reshape(PLAETZE, mz)
    feind = x[PLAETZE * mz: 2 * PLAETZE * mz].reshape(PLAETZE, mz)
    glob = x[2 * PLAETZE * mz:]
    m_e, m_f = eigen[:, VORHANDEN] > 0.5, feind[:, VORHANDEN] > 0.5
    z_roh = np.stack([kette("kodierer_eigen", e) for e in eigen])
    w_roh = np.stack([kette("kodierer_feind", f) for f in feind])
    z, w = z_roh * m_e[:, None], w_roh * m_f[:, None]
    mittel_z = z.sum(0) / max(1.0, float(m_e.sum()))
    mittel_w = w.sum(0) / max(1.0, float(m_f.sum()))
    handelnder = (z * eigen[:, HANDELNDER:HANDELNDER + 1]).sum(0)
    max_w = np.where(m_f[:, None], w_roh, -1.0).max(0)
    c = kette("lage", np.concatenate([mittel_z, mittel_w, handelnder, max_w, glob]))
    kopf = kette("kopf", c)
    bf = np.stack([kette("bewerter_feind", np.concatenate([c, w[k]])) for k in range(PLAETZE)])
    be = np.stack([kette("bewerter_eigen", np.concatenate([c, z[k]])) for k in range(PLAETZE)])
    teile = [kopf[0:2], bf[:, 0], bf[:, 1], kopf[2:2 + FELDER]]
    for k in range(ZAUBER):
        teile += [kopf[2 + FELDER + k: 3 + FELDER + k], bf[:, 2 + k], be[:, k]]
    return np.concatenate(teile)
