# Rezept: Startnetz (l240_b)

Das erste Netz der Liga stammt aus dem Spielprojekt, in dem der Kampfkern entstanden ist.

- **Architektur:** Stapelnetz (`training/kampfenv/stapelnetz.py`): jeder der 7 eigenen und 7 gegnerischen Stapel wird
  mit denselben Gewichten gelesen (Breite 64), dazu eine Lageschicht (Breite 112); 91 448 Gewichte, tanh.
- **Verfahren:** Vortraining am Lehrer `wert` (Verhaltensklonen), dann MaskablePPO mit 8 Mio. Schritten auf 32
  Umgebungen und gewürfelten Armeen (Plan `training/plaene/l240_b.json`), danach die Expertenschleife (4 Runden zu
  1 000 Kämpfen, Suchzüge mit frischen Würfeln, Nachlernen nur nach der Siegquote).
- **Beobachtung:** Fassung 2 (383 Zahlen, mit der Zeit bis zum nächsten Zug auf der Initiative-Leiste).
- **Ergebnis bei Erstellung (02.10.2026):** 71,8 % Siege gegen `wert` auf den Trainingspaaren, 61,9 % auf der großen
  Rückhaltmenge (1 024 Kämpfe), 69,1 % gegen `gierig`. Rechnung auf einem Ryzen 7 9800X3D, nur CPU.
- **Bekannte Schwächen:** Das Netz hat ohne Moral und ohne Helden gelernt; mit Moral sinkt die Siegquote um einige
  Punkte. Mehr Schritte gegen denselben Lehrer brachten früher keinen Gewinn; der nächste Hebel ist der Gegnermix
  (Selbstspiel gegen eingefrorene Netze, PFSP in `training/kampfenv/pfsp.py`).
