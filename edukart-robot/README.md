# edukart-robot

Eigener EdukARt-Roboter auf Basis des **Bambu Lab CyberBrick** (ESP32-C3, MicroPython).
Die Firmware versteht dieselben UDP-JSON-Pakete, die die EdukARt-App an Eduard schickt
(Port 50505). Es braucht **kein ROS** und **keine Fernbedienung**, in der App wird nur
die IP des Roboters eingetragen. Räder und Lichter werden in der App zugeordnet,
die CyberBrick-IDE wird nicht gebraucht.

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

## Roboter vorbereiten (vom Mac, einmal pro Roboter)

1. Roboter per USB-C anschließen, Batterie an. Thonny und die CyberBrick-App trennen.
2. In [prepare_robot.sh](prepare_robot.sh) oben `ROBOT_NAME` und `WIFI_SSID` setzen,
   oder als Argumente übergeben. Standard: Robotername **Ceddi**, WLAN-Name und
   WLAN-Passwort **Ceddi_Green**. WPA2 verlangt mindestens 8 Zeichen für das Passwort.
3. Starten:

```bash
./prepare_robot.sh Ceddi Ceddi_Green
```

Das Skript richtet beim ersten Mal `.venv/` mit `mpremote` ein, sichert die Original-`boot.py`
nach `backups/<Name>/`, kopiert die Firmware und startet den Roboter neu. Danach öffnet er
das WLAN `Ceddi_Green` (Passwort ebenfalls `Ceddi_Green`, IP `192.168.4.1`, UDP-Port 50505). Internet braucht
es nicht.

Eine schon gespeicherte Zuordnung bleibt erhalten. Neu anfangen:

```bash
RESET_ASSIGNMENT=1 ./prepare_robot.sh Ceddi Ceddi_Green
```

**Anderer ESP32 statt CyberBrick:** Zuerst MicroPython aufspielen (micropython.org,
`esptool`). Dann in `prepare_robot.sh` `SERVO_PINS` und `LED_STRIPS` (NeoPixel/WS2812)
an die eigene Verkabelung anpassen.

## Zuordnung in der App

iPhone mit dem WLAN des Roboters verbinden, in EdukARt unter Settings den Cyberbrick-Roboter
öffnen (IP `192.168.4.1`):

- **Räder:** Jeder Port dreht kurz, das bewegte Rad im Bild antippen, Richtung wählen.
- **Lichter:** Alle LEDs leuchten gleichzeitig in 8 verschiedenen Farben (Reihenfolge der
  Farbauswahl in der App). Jede LED im Bild antippen und die gesehene Farbe wählen.
- **Save Configuration** speichert die Zuordnung auf dem Roboter (`robot_config.json`).
  Ohne gespeicherte Zuordnung nutzt die Firmware die Belegung aus der Hardware-Tabelle oben.

## Weitere Befehle

**Thonny muss getrennt sein**, sonst ist der USB-Port belegt.

```bash
./robot.sh lights      # LED-Test, Räder bewegen sich nicht
./robot.sh calibrate   # S1-S4 drehen nacheinander je 2 s (Roboter aufbocken!)
./robot.sh repl        # MicroPython-Konsole
./robot.sh restore     # zurück zur Original-CyberBrick-Steuerung
```

## Feineinstellung

In [firmware/edukart.py](firmware/edukart.py) oben:

- `NEUTRAL_US`: Kriecht ein Rad im Stand, den Wert um 10–20 µs verschieben.
- `ROT_K`: Dreht sich der Roboter in der App zu schnell oder zu langsam, ändern.
- `TEST_SPEED` / `TEST_SPIN_MS`: Tempo und Dauer der Raddrehung bei der Zuordnung.

## Was die Firmware versteht

Spielbetrieb (dasselbe Format wie bei Eduard):

| Paket | Wirkung |
|---|---|
| `cmd_vel` (Twist) | Mecanum-Fahrt: vor/zurück, seitwärts, drehen |
| `set_lighting_color` | Farbe + Modus (aus, an, blinken, pulsieren, Lauflicht) für `all`, `left_side`, `right_side` |
| `set_mode` | Modus 0 sperrt die Räder, Modus 2 gibt sie frei |

Kommt 400 ms lang kein Fahrbefehl, bleiben die Räder stehen.

Einrichtung (der Roboter antwortet per UDP an den Absender):

| Paket | Wirkung / Antwort |
|---|---|
| `{"kind":"health","id":"x"}` | `{"kind":"health","id":"x","instance":"<Name>","version":2,"ports":[...],"leds":8,"configured":false}` |
| `{"kind":"configure","wheel":"S1","reverse":false}` | dreht diesen Port 900 ms, Antwort `{"kind":"configure","ok":true}` |
| `{"kind":"configure","lights":"test"}` | LED 1–8 leuchten in Farbe 0–7 der App-Palette; optional `"colors":[3,0,...]` für eine eigene Reihenfolge |
| `{"kind":"configure","lights":"off"}` | alle LEDs aus |
| `{"kind":"save_config","wheelAssignments":{"S1":"back-right-wheel",...},"reversedWheels":{"back-right-wheel":true},"lightColors":{"front-outer-left":4,...}}` | speichert auf dem Roboter, Antwort `{"kind":"saved","ok":true,"wheels":4,"lights":8}`. Die Felder sind genau die aus `RobotProfile`. |
