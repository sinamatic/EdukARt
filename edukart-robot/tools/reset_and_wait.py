# Hardware-resets the ESP over USB and prints its boot log until the firmware
# is ready ("Warte auf UDP") or an error appears.
#   python tools/reset_and_wait.py <port> [timeout seconds]
import sys
import time

import serial

port_name = sys.argv[1]
timeout = float(sys.argv[2]) if len(sys.argv) > 2 else 30

port = serial.Serial(port_name, 115200, timeout=0.3)
port.dtr = False
port.rts = True
time.sleep(0.1)
port.rts = False

out = b""
start = time.time()
while time.time() - start < timeout:
    out += port.read(512)
    text = out.decode(errors="replace")
    if "Warte auf UDP" in text or "Traceback" in text:
        time.sleep(0.5)
        out += port.read(2048)
        break
port.close()

text = out.decode(errors="replace")
lines = [l for l in text.splitlines()
         if any(k in l for k in ("WLAN", "Warte", "Error", "Traceback", "File", "konfig"))]
print("\n".join(lines) if lines else text[-600:])
if "Warte auf UDP" not in text:
    sys.exit("Roboter meldet sich nicht bereit (siehe Ausgabe oben).")
