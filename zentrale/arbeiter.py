"""Arbeiter: holt Pakete vom Auftragsdienst, rechnet sie und meldet das Ergebnis zurück.

    python zentrale/arbeiter.py --dienst http://127.0.0.1:8765 --name <name> [--geheim <wort>]

Braucht nur Python 3.12+, NumPy, Gymnasium und Godot 4.7 (KAMPFKERN_GODOT) – kein PyTorch, keine Grafikkarte. Damit
kann jeder alte Rechner mitrechnen: ein Arbeiter belegt einen Prozessorkern (plus einen zweiten für den Kampfserver
während der Suche). Bricht er ab, vergibt der Dienst sein Paket nach Ablauf der Frist neu.
"""
from __future__ import annotations

import argparse
import base64
import io
import json
import os
import socket
import sys
import time
import traceback
import urllib.error
import urllib.request
from pathlib import Path

import numpy as np

HIER = Path(__file__).resolve().parent
sys.path.insert(0, str(HIER))

from netz import Netz  # noqa: E402
from suche import messen_paket, suchen_paket  # noqa: E402


def anfrage(url: str, geheim: str, daten: bytes | None = None, frist: float = 60) -> tuple[int, bytes]:
    req = urllib.request.Request(url, data=daten, method="POST" if daten is not None else "GET")
    if geheim:
        req.add_header("X-Geheim", geheim)
    if daten is not None:
        req.add_header("Content-Type", "application/json")
    with urllib.request.urlopen(req, timeout=frist) as r:
        return r.status, r.read()


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--dienst", default="http://127.0.0.1:8765")
    ap.add_argument("--name", default=f"{socket.gethostname()}-{os.getpid()}")
    ap.add_argument("--geheim", default=os.environ.get("ZENTRALE_GEHEIM", ""))
    ap.add_argument("--zwischenspeicher", default=str(HIER / ".netze"))
    ap.add_argument("--einmal", action="store_true", help="nur ein Paket rechnen (Test)")
    a = ap.parse_args()
    ablage = Path(a.zwischenspeicher)
    ablage.mkdir(parents=True, exist_ok=True)
    netze: dict[str, Netz] = {}
    pause = 5.0
    print(f"Arbeiter {a.name} an {a.dienst}", flush=True)
    while True:
        try:
            code, roh = anfrage(f"{a.dienst}/auftrag?arbeiter={a.name}", a.geheim)
            if code == 204:
                time.sleep(pause)
                pause = min(60.0, pause * 1.5)
                continue
            pause = 5.0
            auftrag = json.loads(roh)
            if auftrag.get("ende"):
                print("Der Lauf ist fertig – Arbeiter endet.", flush=True)
                return 0
            h = auftrag["netz"]
            if h not in netze:
                datei = ablage / f"{h}.json"
                if not datei.is_file():
                    _, inhalt = anfrage(f"{a.dienst}/netz/{h}", a.geheim)
                    datei.write_bytes(inhalt)
                netze[h] = Netz(datei)
                if len(netze) > 8:
                    netze.pop(next(iter(netze)))
            def gegner_holen(gegner: str) -> str:
                """"netzhash:<h>" → "netz:<lokale Datei>" (Gegnernetz über den Dienst holen); Regeln bleiben."""
                if not gegner.startswith("netzhash:"):
                    return gegner
                gh = gegner.split(":", 1)[1]
                gdatei = ablage / f"{gh}.json"
                if not gdatei.is_file():
                    _, inhalt = anfrage(f"{a.dienst}/netz/{gh}", a.geheim)
                    gdatei.write_bytes(inhalt)
                return "netz:" + str(gdatei.resolve())

            if auftrag["daten"].get("gegner"):              # messen: z. B. der Champion
                auftrag["daten"]["gegner"] = gegner_holen(str(auftrag["daten"]["gegner"]))
            for f in auftrag["daten"].get("kaempfe", []):   # suchen mit Gegnermix (PFSP): je Kampf ein Gegner
                if f.get("gegner"):
                    f["name_gegner"] = f["gegner"]          # unter diesem Namen zählt der Dienst die Siege
                    f["gegner"] = gegner_holen(str(f["gegner"]))
            t0 = time.perf_counter()
            if auftrag["typ"] == "suchen":
                kennzahlen, arrays = suchen_paket(netze[h], auftrag["daten"])
                puffer = io.BytesIO()
                np.savez_compressed(puffer, **arrays)
                antwort = dict(kennzahlen, npz_b64=base64.b64encode(puffer.getvalue()).decode())
            elif auftrag["typ"] == "messen":
                antwort = messen_paket(netze[h], auftrag["daten"])
            else:
                raise RuntimeError(f"unbekannter Pakettyp {auftrag['typ']}")
            for versuch in range(5):
                try:
                    anfrage(f"{a.dienst}/ergebnis/{auftrag['id']}?arbeiter={a.name}", a.geheim, json.dumps(antwort).encode())
                    break
                except (urllib.error.URLError, OSError):
                    time.sleep(10 * (versuch + 1))
            print(f"Paket {auftrag['id']} ({auftrag['typ']}, Linie {auftrag['linie']}, Runde {auftrag['runde'] + 1}) "
                  f"in {time.perf_counter() - t0:.0f} s", flush=True)
            if a.einmal:
                return 0
        except (urllib.error.URLError, ConnectionError, OSError) as e:
            print(f"Dienst nicht erreichbar ({e}) – neuer Versuch in 30 s", flush=True)
            time.sleep(30)
        except Exception:
            traceback.print_exc()
            time.sleep(30)


if __name__ == "__main__":
    sys.exit(main())
