"""Der Kampfserver als Prozess und Leitung (L-030).

Startet `kern/lernen/kampfserver.gd` kopflos, verbindet sich und tauscht JSON-Zeilen. Das Protokoll steht
im Kopf des Servers und in `kern/README.md`; hier ist nur die Leitung – keine Regel, keine Deutung der Zahlen.
"""
from __future__ import annotations

import collections
import json
import os
import socket
import subprocess
import threading
import time
from pathlib import Path

STAMM = Path(__file__).resolve().parents[2]            # Wurzel des Repos (…/training/kampfenv/server.py)
PROJEKT = STAMM / "kern"                               # das kopflose Godot-Projekt mit dem Regelkern
GODOT_NAMEN = ["godot_console.exe", "godot.exe", "Godot_v4.7.2-stable_win64_console.exe",
               "Godot_v4.7.2-stable_linux.x86_64", "godot"]


def godot_finden(angabe: str | os.PathLike | None = None) -> Path:
    """Godot 4.7: Angabe, Umgebungsvariable KAMPFKERN_GODOT, dann `werkzeuge/godot/` im Repo, dann `godot` im PATH."""
    import shutil
    kandidaten = []
    if angabe:
        kandidaten.append(Path(angabe))
    for v in ("KAMPFKERN_GODOT", "HOMM5_GODOT"):
        if os.environ.get(v):
            kandidaten.append(Path(os.environ[v]))
    for name in GODOT_NAMEN:
        kandidaten.append(STAMM / "werkzeuge" / "godot" / name)
    for name in GODOT_NAMEN:
        w = shutil.which(name)
        if w:
            kandidaten.append(Path(w))
    for k in kandidaten:
        if k.is_file():
            return k
    raise FileNotFoundError("Godot 4.7 nicht gefunden: KAMPFKERN_GODOT setzen oder Godot nach werkzeuge/godot/ legen "
                            "(siehe docs/MITMACHEN.md)")


def freier_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return int(s.getsockname()[1])


class Kampfserver:
    """Ein Serverprozess und eine Verbindung dazu. Als Kontextmanager benutzbar."""

    def __init__(self, godot: str | os.PathLike | None = None, port: int | None = None, start_frist: float = 90.0,
                 frist: float = 60.0, binaer: bool = False, beobachtung: int | None = None):
        """`frist`: so lange wartet `lesen()` auf eine Antwort, dann `TimeoutError` (KampfEnv macht daraus eine Fallakte).
        `binaer`: die Beobachtung kommt als "b64" (float32, Base64) statt als Zahlenliste "b" (L-150, Protokoll 2).
        `beobachtung`: Fassung der Beobachtung (Helden-Stufe 2: 3); None = Vorgabe des Kerns (2)."""
        self.port = port or freier_port()
        self.ausgabe: collections.deque[str] = collections.deque(maxlen=200)
        self.prozess = subprocess.Popen(
            [str(godot_finden(godot)), "--headless", "--path", str(PROJEKT), "--script",
             "res://lernen/kampfserver.gd", "--", f"port={self.port}", "einmal=1"],
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, encoding="utf-8", errors="replace",
            # L-120: ein losgelöster Lauf hat keine Konsole – ohne diesen Schalter bekäme jeder der Godot-Konsolenprozesse
            # ein eigenes Fenster auf dem Bildschirm des Nutzers (32 bei l120_a), und ein geschlossenes Fenster beendet
            # seinen Server
            creationflags=subprocess.CREATE_NO_WINDOW if os.name == "nt" else 0)
        self.bereit_zeile = ""
        start = time.time()
        while time.time() - start < start_frist:
            zeile = self.prozess.stdout.readline()
            if not zeile:
                break
            self.ausgabe.append(zeile.rstrip())
            if "Kampfserver bereit" in zeile:
                self.bereit_zeile = zeile.strip()
                break
            if "nicht frei" in zeile or "kein GameData" in zeile:
                break
        if not self.bereit_zeile:
            self.prozess.kill()
            raise RuntimeError("Der Kampfserver hat sich nicht gemeldet:\n" + "\n".join(self.ausgabe))
        # Die Ausgabe weiter leeren – eine volle Pipe hielte den Server an.
        threading.Thread(target=self._leeren, daemon=True).start()
        self.sock = socket.create_connection(("127.0.0.1", self.port), timeout=60)
        self.sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        self.sock.settimeout(frist)
        self.puffer = b""
        frage = {"befehl": "info", "format": "f32"} if binaer else {"befehl": "info"}
        if beobachtung is not None:
            frage["beobachtung"] = int(beobachtung)
        self.senden(frage)
        self.info = self.lesen()
        if self.info.get("art") != "info":
            raise RuntimeError(f"Der Kampfserver lehnt die Anfrage ab: {self.info}")
        if binaer and self.info.get("format") != "f32":
            raise RuntimeError("Der Kampfserver kennt das Format f32 nicht (Protokoll 2, L-150): " + str(self.info.get("protokoll")))

    def _leeren(self) -> None:
        try:
            for zeile in self.prozess.stdout:
                self.ausgabe.append(zeile.rstrip())
        except (ValueError, OSError):
            pass

    def senden(self, nachricht: dict) -> None:
        self.sock.sendall((json.dumps(nachricht, separators=(",", ":")) + "\n").encode("utf-8"))

    def lesen(self) -> dict:
        while b"\n" not in self.puffer:
            teil = self.sock.recv(65536)
            if not teil:
                raise ConnectionError("Der Kampfserver hat die Verbindung geschlossen:\n" + "\n".join(self.ausgabe))
            self.puffer += teil
        zeile, self.puffer = self.puffer.split(b"\n", 1)
        return json.loads(zeile)

    def abschiessen(self) -> None:
        """Ein Server, der nicht mehr antwortet: Leitung zu, Prozess beenden – ohne auf ihn zu warten."""
        try:
            self.sock.close()
        except OSError:
            pass
        self.prozess.kill()

    def schliessen(self) -> None:
        try:
            self.senden({"befehl": "schluss"})
        except OSError:
            pass
        try:
            self.sock.close()
        except OSError:
            pass
        try:
            self.prozess.wait(timeout=10)
        except subprocess.TimeoutExpired:
            self.prozess.kill()

    def __enter__(self) -> "Kampfserver":
        return self

    def __exit__(self, *_) -> None:
        self.schliessen()
