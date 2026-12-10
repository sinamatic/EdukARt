#!/usr/bin/env bash
# Prepares an ESP (Bambu Lab CyberBrick or any ESP32 with MicroPython) for EdukARt.
#
#   1. Set ROBOT_NAME and WIFI_SSID below (or pass them as arguments).
#      The WLAN password matches WIFI_SSID; WPA2 needs 8–63 characters.
#   2. Connect the robot by USB-C, close Thonny / the CyberBrick app.
#   3. ./prepare_robot.sh
#
# Afterwards the robot opens its own WLAN. Join it with the iPhone and do the
# wheel and light assignment in the EdukARt app (Settings -> Cyberbrick robot).

set -euo pipefail
cd "$(dirname "$0")"

# ------------------------------------------------------------- settings ---
ROBOT_NAME="${1:-Ceddi}"
WIFI_SSID="${2:-Ceddi_Green}"
WIFI_PASSWORD="$WIFI_SSID"

# Pins. Defaults fit the CyberBrick shield. For another ESP32, change them.
SERVO_PINS='{"S1": 3, "S2": 2, "S3": 1, "S4": 0}'
LED_STRIPS='[[21, 4], [20, 4]]'            # [[GPIO, number of LEDs], ...]

# Delete the wheel/light assignment saved on the robot (1 = yes).
RESET_ASSIGNMENT="${RESET_ASSIGNMENT:-0}"
# -------------------------------------------------------------------------

VENV=.venv
MP="$VENV/bin/mpremote"
PY="$VENV/bin/python"

fail() { echo "FEHLER: $*" >&2; exit 1; }

if [ ${#ROBOT_NAME} -lt 1 ] || [ ${#ROBOT_NAME} -gt 32 ]; then
  fail "ROBOT_NAME muss 1 bis 32 Zeichen lang sein."
fi
case "$ROBOT_NAME" in
  *[!A-Za-z0-9_-]*) fail "ROBOT_NAME nur mit Buchstaben, Zahlen, - und _." ;;
esac
if [ ${#WIFI_PASSWORD} -lt 8 ] || [ ${#WIFI_PASSWORD} -gt 63 ]; then
  fail "WIFI_SSID muss für das gleiche WPA2-Passwort 8 bis 63 Zeichen lang sein."
fi
if [ ${#WIFI_SSID} -gt 32 ]; then
  fail "WIFI_SSID darf höchstens 32 Zeichen lang sein."
fi
SSID_LITERAL=$(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$WIFI_SSID")
PASSWORD_LITERAL="$SSID_LITERAL"

if [ ! -x "$MP" ]; then
  echo "Richte Python-Umgebung ein ..."
  python3 -m venv "$VENV"
  "$VENV/bin/pip" install -q --upgrade pip
  "$VENV/bin/pip" install -q -r requirements.txt
fi

PORT="${ROBOT_PORT:-$(ls /dev/cu.usbmodem* /dev/cu.usbserial* /dev/cu.SLAB* /dev/cu.wchusbserial* 2>/dev/null | head -n1 || true)}"
[ -n "$PORT" ] || fail "Kein ESP per USB gefunden."
if lsof "$PORT" >/dev/null 2>&1; then
  fail "$PORT ist belegt. Thonny oder die CyberBrick-App schließen bzw. trennen."
fi
echo "ESP gefunden: $PORT"

mp() { "$PY" -I tools/interrupt.py "$PORT"; "$MP" connect "$PORT" resume "$@"; }

# 1. Is MicroPython running?
if ! INFO=$(mp exec "import sys, os; print(sys.implementation._machine); print('BOOT' if 'boot.py' in os.listdir() else 'NOBOOT')" 2>&1); then
  echo "$INFO" | tail -3
  fail "Keine MicroPython-Konsole. Ein anderer ESP braucht zuerst MicroPython (siehe README)."
fi
echo "Board: $(echo "$INFO" | head -n1)"

# 2. Back up the original boot.py once per robot (CyberBrick: Bambu start file).
BACKUP_DIR="backups/$ROBOT_NAME"
if echo "$INFO" | grep -q '^BOOT' && [ ! -f "$BACKUP_DIR/boot.py" ]; then
  mkdir -p "$BACKUP_DIR"
  mp cp :boot.py "$BACKUP_DIR/boot.py" >/dev/null
  if grep -q "edukart" "$BACKUP_DIR/boot.py"; then
    rm "$BACKUP_DIR/boot.py"
    echo "boot.py ist schon von EdukARt, keine neue Sicherung nötig."
  else
    echo "Original-boot.py gesichert: $BACKUP_DIR/boot.py"
  fi
fi

# 3. Generate the robot's own files.
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/wifi_config.py" <<EOF
# Written by prepare_robot.sh. The robot opens its own WLAN.
SSID = ""
PASSWORD = ""
AP_SSID = $SSID_LITERAL
AP_PASSWORD = $PASSWORD_LITERAL
EOF
printf '{"servo_pins": %s, "led_strips": %s}\n' "$SERVO_PINS" "$LED_STRIPS" > "$TMP/hardware.json"
"$PY" -I -c "import json,sys; json.load(open(sys.argv[1]))" "$TMP/hardware.json" \
  || fail "SERVO_PINS oder LED_STRIPS ist kein gültiges JSON."

# 4. Copy firmware and switch the start file.
echo "Kopiere Firmware ..."
mp cp firmware/edukart.py :edukart.py + cp "$TMP/wifi_config.py" :wifi_config.py \
   + cp "$TMP/hardware.json" :hardware.json + cp firmware/boot.edukart.py :boot.py >/dev/null
if [ "$RESET_ASSIGNMENT" = "1" ]; then
  mp exec "import os
try:
    os.remove('robot_config.json'); print('Zuordnung geloescht')
except OSError:
    pass"
fi

# 5. Restart and wait for the robot's WLAN.
echo "Starte Roboter neu ..."
"$PY" -I tools/reset_and_wait.py "$PORT" 30

echo
echo "Fertig. Roboter: $ROBOT_NAME"
echo "  WLAN:     $WIFI_SSID"
echo "  Passwort: $WIFI_PASSWORD"
echo "  IP:       192.168.4.1   UDP-Port 50505"
echo "iPhone mit diesem WLAN verbinden, dann in EdukARt Räder und Lichter zuordnen."
echo "Zurück zur CyberBrick-Steuerung: ./robot.sh restore"
