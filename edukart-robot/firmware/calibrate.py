# Spins one servo at a time so you can see which wheel sits on which port
# and in which direction it turns. Robot on a stand, wheels in the air!
#   ./robot.sh calibrate
from machine import Pin, PWM
import time

PORTS = {"S1": 3, "S2": 2, "S3": 1, "S4": 0}
OFFSET_US = 200            # +200 us = forward-ish at moderate speed

for name, gpio in PORTS.items():
    p = PWM(Pin(gpio), freq=50)
    print(name, "(GPIO", gpio, ") dreht +", OFFSET_US, "us")
    p.duty_ns((1500 + OFFSET_US) * 1000)
    time.sleep(2)
    p.duty(0)
    time.sleep(1.5)
print("fertig")
