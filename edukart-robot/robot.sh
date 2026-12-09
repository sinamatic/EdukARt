#!/usr/bin/env bash
# Helper for the EdukARt CyberBrick robot. Run ./robot.sh without arguments for help.
set -euo pipefail
cd "$(dirname "$0")"

VENV=.venv
MP="$VENV/bin/mpremote"
PY="$VENV/bin/python"

setup() {
  python3 -m venv "$VENV"
  "$VENV/bin/pip" install -q --upgrade pip
  "$VENV/bin/pip" install -q -r requirements.txt
  echo "Umgebung fertig: $("$MP" --version)"
}

need_venv() { [ -x "$MP" ] || { echo "Erst ./robot.sh setup ausführen."; exit 1; }; }

find_port() {
  if [ -n "${ROBOT_PORT:-}" ]; then echo "$ROBOT_PORT"; return; fi
  local port
  port=$(ls /dev/cu.usbmodem* 2>/dev/null | head -n1 || true)
  [ -n "$port" ] || { echo "Kein Roboter per USB gefunden." >&2; exit 1; }
  if lsof "$port" >/dev/null 2>&1; then
    echo "$port ist belegt (Thonny offen?). Bitte dort trennen." >&2; exit 1
  fi
  echo "$port"
}

mp() {
  need_venv
  local port; port=$(find_port)
  "$PY" -I tools/interrupt.py "$port"
  "$MP" connect "$port" resume "$@"
}

upload_code() {
  mp cp firmware/edukart.py :edukart.py
  if [ -f firmware/wifi_config.py ]; then
    mp cp firmware/wifi_config.py :wifi_config.py
  else
    echo "Keine firmware/wifi_config.py: Roboter öffnet eigenes WLAN."
  fi
}

case "${1:-help}" in
  setup)     setup ;;
  run)       upload_code; echo "Starte (Strg+C beendet) ..."; PYTHONUNBUFFERED=1 mp exec "import edukart; edukart.main()" ;;
  install)   upload_code; mp cp firmware/boot.edukart.py :boot.py
             echo "Installiert. Batterie aus/an: Roboter startet mit EdukARt-Firmware." ;;
  restore)   mp cp firmware/boot.original.py :boot.py
             echo "Original-CyberBrick-Start wiederhergestellt. Batterie aus/an." ;;
  calibrate) mp run firmware/calibrate.py ;;
  lights)    mp run firmware/lights_test.py ;;
  repl)      mp repl ;;
  ls)        mp fs ls ;;
  *)
    cat <<'HELP'
./robot.sh setup      Python-Umgebung mit mpremote anlegen (einmalig)
./robot.sh run        Firmware hochladen und einmal starten (Ausgabe im Terminal)
./robot.sh install    Firmware dauerhaft als Autostart installieren
./robot.sh restore    Original-CyberBrick-Start zurück
./robot.sh calibrate  Servos S1-S4 nacheinander drehen
./robot.sh lights     LED-Test (rot, grün, blau, blinken)
./robot.sh repl       MicroPython-Konsole
./robot.sh ls         Dateien auf dem Roboter anzeigen
Port automatisch, oder: ROBOT_PORT=/dev/cu.usbmodemXXXX ./robot.sh ...
HELP
    ;;
esac
