# All LEDs red -> green -> blue, then blink white. Wheels do not move.
import time

import neopixel
from machine import Pin

front = neopixel.NeoPixel(Pin(21, Pin.OUT), 4)
back = neopixel.NeoPixel(Pin(20, Pin.OUT), 4)


def color(rgb):
    for strip in (front, back):
        strip.fill(rgb)
        strip.write()


for rgb in ((255, 0, 0), (0, 255, 0), (0, 0, 255)):
    print("Farbe", rgb)
    color(rgb)
    time.sleep(1.5)
for _ in range(6):
    color((255, 255, 255))
    time.sleep(0.15)
    color((0, 0, 0))
    time.sleep(0.15)
color((0, 0, 0))
print("fertig")
