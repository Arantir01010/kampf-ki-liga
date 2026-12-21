"""Stapelnetz (L-120): ein Politiknetz, das jeden Stapel mit denselben Gewichten liest.

**Warum:** Das Perzeptron aus L-040 (`MlpPolicy`, 369 → 128 → 128 → 196) sieht die Armee als 14 feste Plätze. Was es
über einen Greif auf Platz 2 lernt, weiß es über einen Greif auf Platz 5 nicht. Auf den 24 Trainingspaaren, die sich
wiederholen, reicht das (lauf3 nachtrainiert: 76,6 % gegen `wert`); auf gewürfelten Armeen, in denen jede Kreatur auf
jedem Platz stehen kann, bleibt es beim Lehrer (Validierungsmenge 50,7 % [Messung 25.09.2026, `validieren.py`]).
Dieses Netz teilt die Gewichte über die Plätze:

    je eigener Stapel  z_i = φ_eigen(x_i)          je gegnerischer Stapel  w_k = φ_feind(y_k)   (26 → h → h, tanh)
    Lage               c  = ψ(Mittel z, Mittel w, z des Handelnden, Maximum w, global)          (4h + 5 → c → c)
    verteidigen, warten, 120 Felder, 4 Zauber ohne Ziel:      linear aus c
    Schuss, Nahkampf, 4 Zauber auf Gegner k:                  β_feind(c, w_k)   (c + h → h → 6), gleich für jedes k
    4 Zauber auf eigenen Stapel i:                            β_eigen(c, z_i)   (c + h → h → 4), gleich für jedes i

Die Ausgabe ist derselbe Vektor aus 196 Zahlen in der Nummerierung von `Rules_KI_Aktionen` (Fassung 2), die Maske
bleibt die des Kerns. Leere Plätze (Merkmal `vorhanden` = 0) zählen im Mittel nicht mit. Gewichte im Politikteil bei
h = 64, c = 112: 91 320 (L-080: unter 100 000). Der Kritiker rechnet nur beim Lernen und wird nicht ausgeschrieben:
ein gewöhnliches Perzeptron auf dem ganzen Vektor (`kritiker_art="mlp"`, Vorgabe) oder wie der Aktor mit eigenen
Stapelkodierern und derselben Verdichtung (`kritiker_art="stapel"`, L-120: ob ein Kritiker, der gewürfelte Armeen
ebenso gut liest, das Lernen trägt).

Für MaskablePPO: `MaskablePPO(StapelPolitik, env)`. Der Aufbau des Beobachtungsvektors steht in
`04_engine/godot/rules/ki_beobachtung.gd` (7 eigene Plätze × 26, 7 fremde × 26, 5 global).
"""
from __future__ import annotations

import torch
from sb3_contrib.common.maskable.policies import MaskableActorCriticPolicy
from torch import nn

PLAETZE = 7
MERKMALE = 27                                        # Fassung 2 (L-240): + zeit_bis_zug
GLOBAL = 5
LAENGE = 2 * PLAETZE * MERKMALE + GLOBAL           # 383, Rules_KI_Beobachtung.LAENGE (Fassung 1: 369)
AKTIONEN = 196                                       # Rules_KI_Aktionen.ANZAHL (Fassung 2)
FELDER = 120
ZAUBER = 4
VORHANDEN, HANDELNDER = 0, 1                         # Merkmalsnummern (MERKMAL_NAMEN)


# Helden-Stufe 2: je Fassung der Beobachtung (Merkmale je Stapel, globale Zahlen) – wie kampfenv.netzrechnung
FASSUNGEN = {2: (MERKMALE, GLOBAL), 3: (53, 251)}


def _kodierer(h: int, merkmale: int = MERKMALE) -> nn.Sequential:
    return nn.Sequential(nn.Linear(merkmale, h), nn.Tanh(), nn.Linear(h, h), nn.Tanh())


class StapelNetz(nn.Module):
    """Aktor mit geteilten Gewichten je Stapel, Kritiker als Perzeptron. Liefert (Logits[196], Kritiker-Latent)."""

    def __init__(self, h: int = 64, c: int = 112, kritiker: tuple[int, ...] = (128, 128), kritiker_art: str = "mlp",
                 fassung: int = 2):
        super().__init__()
        assert kritiker_art in ("mlp", "stapel"), kritiker_art
        self.kritiker_art = kritiker_art
        self.h, self.c = h, c
        self.fassung = int(fassung)                         # Helden-Stufe 2: Fassung der Beobachtung
        self.merkmale, self.glob = FASSUNGEN[self.fassung]
        self.laenge = 2 * PLAETZE * self.merkmale + self.glob
        self.kodierer_eigen = _kodierer(h, self.merkmale)
        self.kodierer_feind = _kodierer(h, self.merkmale)
        self.lage = nn.Sequential(nn.Linear(4 * h + self.glob, c), nn.Tanh(), nn.Linear(c, c), nn.Tanh())
        self.kopf = nn.Linear(c, 2 + FELDER + ZAUBER)
        self.bewerter_feind = nn.Sequential(nn.Linear(c + h, h), nn.Tanh(), nn.Linear(h, 2 + ZAUBER))
        self.bewerter_eigen = nn.Sequential(nn.Linear(c + h, h), nn.Tanh(), nn.Linear(h, ZAUBER))
        schichten: list[nn.Module] = []
        ein = self.laenge
        if kritiker_art == "stapel":
            self.kritiker_eigen = _kodierer(h, self.merkmale)
            self.kritiker_feind = _kodierer(h, self.merkmale)
            ein = 4 * h + self.glob
        for n in kritiker:
            schichten += [nn.Linear(ein, n), nn.Tanh()]
            ein = n
        self.kritiker = nn.Sequential(*schichten)
        self.latent_dim_pi = AKTIONEN
        self.latent_dim_vf = ein

    def politik_module(self) -> list[nn.Module]:
        """Die Teile, die der Port rechnet (und die L-080 zählt) – ohne den Kritiker."""
        return [self.kodierer_eigen, self.kodierer_feind, self.lage, self.kopf, self.bewerter_feind, self.bewerter_eigen]

    def _zerlegen(self, x: torch.Tensor):
        n, m = x.shape[0], self.merkmale
        eigen = x[:, : PLAETZE * m].reshape(n, PLAETZE, m)
        feind = x[:, PLAETZE * m: 2 * PLAETZE * m].reshape(n, PLAETZE, m)
        return eigen, feind, x[:, 2 * PLAETZE * m:]

    @staticmethod
    def _verdichten(eigen, feind, glob, z_roh, w_roh):
        """(Lage-Eingang [Mittel z, Mittel w, z des Handelnden, Maximum w, global], z, w) – z, w maskiert."""
        m_e = (eigen[:, :, VORHANDEN:VORHANDEN + 1] > 0.5).to(glob.dtype)
        m_f = (feind[:, :, VORHANDEN:VORHANDEN + 1] > 0.5).to(glob.dtype)
        z, w = z_roh * m_e, w_roh * m_f
        mittel_z = z.sum(1) / m_e.sum(1).clamp(min=1.0)
        mittel_w = w.sum(1) / m_f.sum(1).clamp(min=1.0)
        handelnder = (z * eigen[:, :, HANDELNDER:HANDELNDER + 1]).sum(1)
        max_w = w_roh.masked_fill(m_f < 0.5, -1.0).max(1).values        # tanh ≥ −1: leere Plätze nie das Maximum
        return torch.cat([mittel_z, mittel_w, handelnder, max_w, glob], 1), z, w

    def forward_actor(self, x: torch.Tensor) -> torch.Tensor:
        n = x.shape[0]
        eigen, feind, glob = self._zerlegen(x)
        m_e = (eigen[:, :, VORHANDEN:VORHANDEN + 1] > 0.5).to(x.dtype)
        m_f = (feind[:, :, VORHANDEN:VORHANDEN + 1] > 0.5).to(x.dtype)
        z_roh, w_roh = self.kodierer_eigen(eigen), self.kodierer_feind(feind)
        z, w = z_roh * m_e, w_roh * m_f
        mittel_z = z.sum(1) / m_e.sum(1).clamp(min=1.0)
        mittel_w = w.sum(1) / m_f.sum(1).clamp(min=1.0)
        handelnder = (z * eigen[:, :, HANDELNDER:HANDELNDER + 1]).sum(1)
        max_w = w_roh.masked_fill(m_f < 0.5, -1.0).max(1).values        # tanh ≥ −1: leere Plätze nie das Maximum
        c = self.lage(torch.cat([mittel_z, mittel_w, handelnder, max_w, glob], 1))
        kopf = self.kopf(c)
        c_je = c.unsqueeze(1).expand(n, PLAETZE, self.c)
        bf = self.bewerter_feind(torch.cat([c_je, w], 2))              # [n, 7, 6]
        be = self.bewerter_eigen(torch.cat([c_je, z], 2))              # [n, 7, 4]
        teile = [kopf[:, 0:2], bf[:, :, 0], bf[:, :, 1], kopf[:, 2:2 + FELDER]]
        for k in range(ZAUBER):                                         # 136 + 15·k: ohne Ziel, Gegner 0–6, eigene 0–6
            teile += [kopf[:, 2 + FELDER + k: 3 + FELDER + k], bf[:, :, 2 + k], be[:, :, k]]
        return torch.cat(teile, 1)

    def forward_critic(self, x: torch.Tensor) -> torch.Tensor:
        if self.kritiker_art == "stapel":
            eigen, feind, glob = self._zerlegen(x)
            ein, _, _ = self._verdichten(eigen, feind, glob, self.kritiker_eigen(eigen), self.kritiker_feind(feind))
            return self.kritiker(ein)
        return self.kritiker(x)

    def forward(self, x: torch.Tensor) -> tuple[torch.Tensor, torch.Tensor]:
        return self.forward_actor(x), self.forward_critic(x)


class StapelPolitik(MaskableActorCriticPolicy):
    """MaskableActorCriticPolicy mit dem Stapelnetz: die Logits kommen fertig aus dem Netz (`action_net` ist die
    Identität), kleine Anfangsgewichte an den Ausgängen wie bei SB3 (0,01)."""

    def __init__(self, *args, stapel_kwargs: dict | None = None, **kwargs):
        self.stapel_kwargs = dict(stapel_kwargs or {})       # vor dem Aufbau – _build_mlp_extractor liest es
        super().__init__(*args, **kwargs)

    def _get_constructor_parameters(self) -> dict:
        return {**super()._get_constructor_parameters(), "stapel_kwargs": self.stapel_kwargs}

    def _build_mlp_extractor(self) -> None:
        kw = dict(getattr(self, "stapel_kwargs", None) or {})
        if "fassung" not in kw:                              # Helden-Stufe 2: Fassung aus der Länge der Beobachtung
            n = int(self.observation_space.shape[0])
            kw["fassung"] = next((f for f, (m, g) in FASSUNGEN.items() if 2 * PLAETZE * m + g == n), 2)
        self.mlp_extractor = StapelNetz(**kw)

    def _build(self, lr_schedule) -> None:
        super()._build(lr_schedule)
        self.action_net = nn.Identity()
        netz = self.mlp_extractor
        for lin in (netz.kopf, netz.bewerter_feind[-1], netz.bewerter_eigen[-1]):
            nn.init.orthogonal_(lin.weight, gain=0.01)
            nn.init.zeros_(lin.bias)
        self.optimizer = self.optimizer_class(self.parameters(), lr=lr_schedule(1), **self.optimizer_kwargs)


def politik_gewichte(politik) -> int:
    """Gewichte des Politikteils – was der Port rechnet (L-080): beim Perzeptron `policy_net` und `action_net`."""
    if isinstance(politik.mlp_extractor, StapelNetz):
        return sum(p.numel() for m in politik.mlp_extractor.politik_module() for p in m.parameters())
    return sum(p.numel() for name, p in politik.named_parameters()
               if name.startswith("mlp_extractor.policy_net") or name.startswith("action_net"))


# ---------------------------------------------------------------- Ausschreiben für den Port (Dateiformat 2)
from .netzrechnung import MIT_TANH_AM_ENDE, MODULE, vorwaerts_stapel  # noqa: F401  (Rechnung ohne torch)


def module_lesen(netz: StapelNetz, stellen: int) -> dict[str, list[dict]]:
    """Die Schichten je Modul als {ein, aus, w (zeilenweise [aus, ein]), b}, auf `stellen` Nachkommastellen gerundet."""
    import numpy as np
    aus: dict[str, list[dict]] = {}
    for name in MODULE:
        modul = getattr(netz, name)
        schichten = [modul] if isinstance(modul, nn.Linear) else [m for m in modul if isinstance(m, nn.Linear)]
        aus[name] = []
        for lin in schichten:
            w = lin.weight.detach().cpu().numpy().astype(np.float64)
            b = lin.bias.detach().cpu().numpy().astype(np.float64)
            aus[name].append({"ein": int(w.shape[1]), "aus": int(w.shape[0]),
                              "w": [round(float(x), stellen) for x in w.reshape(-1)],
                              "b": [round(float(x), stellen) for x in b]})
    return aus


def module_laden(netz: StapelNetz, module: dict[str, list[dict]]) -> None:
    """Die (gerundeten) Zahlen eines Dokuments zurück ins Netz – PyTorch rechnet dann mit genau dem, was in der Datei
    steht (Prüfnetz, `pruefnetz_bauen.py`)."""
    for name in MODULE:
        modul = getattr(netz, name)
        schichten = [modul] if isinstance(modul, nn.Linear) else [m for m in modul if isinstance(m, nn.Linear)]
        with torch.no_grad():
            for lin, s in zip(schichten, module[name]):
                lin.weight.copy_(torch.as_tensor(s["w"], dtype=torch.float32).reshape(s["aus"], s["ein"]))
                lin.bias.copy_(torch.as_tensor(s["b"], dtype=torch.float32))


def dokument_gewichte(module: dict[str, list[dict]]) -> int:
    return sum(len(s["w"]) + len(s["b"]) for schichten in module.values() for s in schichten)


