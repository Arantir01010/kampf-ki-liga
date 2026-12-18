"""kampfenv – der Regelkern des HoMM5-Ports als Gymnasium-Umgebung (L-030).

`Kampfserver` und `godot_finden` brauchen nur die Standardbibliothek (so läuft `kampfserver_probe.py` ohne `uv sync`);
`KampfEnv` und `pruefarmeen` holen Gymnasium und NumPy erst, wenn man sie anfasst.
"""
from .server import Kampfserver, freier_port, godot_finden

__all__ = ["KampfEnv", "Kampfserver", "freier_port", "godot_finden", "pruefarmeen"]


def __getattr__(name: str):
    if name in ("KampfEnv", "pruefarmeen"):
        from . import env

        return getattr(env, name)
    raise AttributeError(f"module 'kampfenv' has no attribute {name!r}")
