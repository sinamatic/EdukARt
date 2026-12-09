# edukart-robot

Eigener EdukARt-Roboter auf Basis des **Bambu Lab CyberBrick** (ESP32-C3, MicroPython).
Die Firmware versteht dieselben UDP-JSON-Pakete, die die EdukARt-App an Eduard schickt
(Port 50505). Es braucht **kein ROS** und **keine Fernbedienung**, in der App wird nur
die IP des Roboters eingetragen.

## Hardware

| Shield-Anschluss | GPIO | Belegung |
|---|---|---|
| S1 / S2 / S3 / S4 | 3 / 2 / 1 / 0 | 360°-Servos: hinten rechts / vorne rechts / hinten links / vorne links |
| D1 | 21 | **Rücklicht**, 4 RGB-LEDs: 1+2 hinten rechts, 3+4 hinten links |
| D2 | 20 | **Frontlicht**, 4 RGB-LEDs: 1+2 vorne links, 3+4 vorne rechts |
| M1 / M2 | 4+5 / 6+7 | DC-Motoren (aktuell nicht benutzt) |

## Einkaufsliste

> **Offen:** Vorne rechts (S2) steckt noch ein blaues 180°-Servo (SG90). Es dreht nur ruckweise und muss gegen ein 360°-Servo getauscht werden.

Wichtig: Es müssen **360°-Servos** sein (auch „continuous rotation“ genannt). Normale
180°-Servos wie das blaue SG90 fahren nur auf eine Position und bleiben dann stehen.

| Anzahl | Teil | Hinweis |
|---|---|---|
| 1 (besser 4 + 1 Ersatz) | **360°-Servo**, am besten dasselbe Modell wie die schwarzen CyberBrick-Servos (Bambu Lab Store) | Gleiche Servos an allen 4 Rädern, sonst fahren die Räder unterschiedlich schnell und der Roboter zieht schief |
| alternativ | **Feetech FS90R** (360°, SG90-Bauform) | Stecker prüfen: Er hat einen 3-poligen Servo-Stecker (S/V/G), die passenden Stiftleisten sind auf dem Shield |

## Einrichtung (einmalig)

```bash
./robot.sh setup
```

Legt `.venv/` mit `mpremote` an. Danach WLAN eintragen:

```bash
cp firmware/wifi_config.example.py firmware/wifi_config.py
```

Name und Passwort des WLANs eintragen, in dem auch das iPad/iPhone ist. Die Datei wird
nicht committet. Ohne diese Datei öffnet der Roboter ein eigenes WLAN `EdukARt-Robot`
(Passwort `edukart123`, IP `192.168.4.1`).

**Thonny muss getrennt sein**, sonst ist der USB-Port belegt.

## Benutzung

```bash
./robot.sh lights      # LED-Test, Räder bewegen sich nicht
./robot.sh calibrate   # S1-S4 drehen nacheinander je 2 s (Roboter aufbocken!)
./robot.sh run         # Firmware hochladen und starten, zeigt die IP an
./robot.sh install     # dauerhaft als Autostart (Batterie aus/an)
./robot.sh restore     # zurück zur Original-CyberBrick-Steuerung
```

## Kalibrieren

In [firmware/edukart.py](firmware/edukart.py) oben:

- `WHEELS`: welcher Servo an welchem Rad hängt und ob er umgekehrt dreht (`1` / `-1`).
  Mit `./robot.sh calibrate` herausfinden: Jeder Servo bekommt ein „vorwärts“-Signal.
  Dreht das Rad rückwärts, die Richtung auf `-1` setzen.
- `NEUTRAL_US`: Kriecht ein Rad im Stand, den Wert dieses Rads um 10–20 µs verschieben.
- `ROT_K`: Dreht sich der Roboter in der App zu schnell oder zu langsam, ändern.

## Was die Firmware versteht

| Paket aus der App | Wirkung |
|---|---|
| `cmd_vel` (Twist) | Mecanum-Fahrt: vor/zurück, seitwärts, drehen |
| `set_lighting_color` | Farbe + Modus (aus, an, blinken, pulsieren, Lauflicht) für `all`, `left_side`, `right_side` |
| `set_mode` | Modus 0 sperrt die Räder, Modus 2 gibt sie frei |

Kommt 400 ms lang kein Fahrbefehl, bleiben die Räder stehen.
