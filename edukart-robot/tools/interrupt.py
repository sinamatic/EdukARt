# Stops whatever program runs on the CyberBrick so mpremote can talk to it.
import sys
import time

import serial

port = serial.Serial(sys.argv[1], 115200, timeout=0.3)
for _ in range(10):
    port.write(b"\x03")
    time.sleep(0.1)
time.sleep(0.5)
port.reset_input_buffer()
port.close()
