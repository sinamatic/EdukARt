# EdukARt firmware for the Bambu Lab CyberBrick core (ESP32-C3, MicroPython).
#
# Listens for the same UDP JSON packets the EdukARt app already sends to the
# ROS receiver (RobotBridge/edukart_ros2_receiver.py), so no app change and
# no ROS is needed:
#   {"kind":"publish","topic":"cmd_vel", ...Twist...}           -> 4 servos
#   {"kind":"publish","topic":"set_lighting_color", ...}        -> LEDs
#   {"kind":"service","service":"set_mode", ...mode 2 / 0...}   -> enable / disable
#
# Start from the Mac: ./robot.sh run (once) or ./robot.sh install (autostart).
# On the robot: import edukart; edukart.main()
# See ../README.md

import time
import network
import socket
import ujson
from machine import Pin, PWM
import neopixel

try:
    import wifi_config as cfg
except ImportError:
    cfg = None

UDP_PORT = 50505
WATCHDOG_MS = 400          # app sends every 50 ms; stop wheels after silence

# ---------------------------------------------------------------- servos ---
# Shield port -> GPIO (from bbl/servos.py): S1=3, S2=2, S3=1, S4=0.
# WHEELS: wheel -> (GPIO, direction). Direction flips mirrored servos.
# Calibrate with calibrate.py, then adjust here.
# Mapping from the wheel test on 2026-12-09 (directions not checked yet).
WHEELS = {
    "rr": (3, -1),   # S1 hinten rechts
    "fr": (2, -1),   # S2 vorne rechts  !! FALSCHES SERVO: blaues 180°-Servo (SG90),
                     #    dreht nur ruckweise. Gegen ein 360°-Servo tauschen.
    "rl": (1, 1),    # S3 hinten links
    "fl": (0, 1),    # S4 vorne links
}
# Pulse in microseconds where each servo really stands still (trim).
NEUTRAL_US = {"fl": 1500, "fr": 1500, "rl": 1500, "rr": 1500}
RANGE_US = 500             # +-500 us = full speed
MIN_US = 40                # smallest pulse offset that still turns a wheel
MAX_WHEEL_MS = 0.32        # wheel speed (m/s) that maps to full servo speed
ROT_K = 0.10               # (half wheelbase + half track) in m

# ------------------------------------------------------------------ LEDs ---
# 4 NeoPixels per port. Positions from the LED test on 2026-12-09:
#   D1 = GPIO21 = back:  index 0+1 back right, 2+3 back left
#   D2 = GPIO20 = front: index 0+1 front left, 2+3 front right
BACK = neopixel.NeoPixel(Pin(21, Pin.OUT), 4)
FRONT = neopixel.NeoPixel(Pin(20, Pin.OUT), 4)
STRIPS = (FRONT, BACK)
# All 8 LEDs as (strip, index, side), in a ring around the robot
# (front left -> front right -> back right -> back left) for running lights.
LEDS = (
    (FRONT, 0, "left"), (FRONT, 1, "left"),
    (FRONT, 2, "right"), (FRONT, 3, "right"),
    (BACK, 0, "right"), (BACK, 1, "right"),
    (BACK, 2, "left"), (BACK, 3, "left"),
)
# App modes: 0 off, 1 dim (steady), 2 flash, 3 pulsation, 4 rotation, 5 running
led_state = [[(0, 0, 0), 0] for _ in LEDS]   # per LED: (r,g,b), mode


def clamp(v, lo, hi):
    return lo if v < lo else hi if v > hi else v


class Wheels:
    def __init__(self):
        self.pwm = {}
        for name, (gpio, _) in WHEELS.items():
            self.pwm[name] = PWM(Pin(gpio), freq=50, duty=0)  # no twitch at start
        self.stop()

    def set(self, name, frac):
        """frac in [-1, 1]; 0 = stop."""
        _, direction = WHEELS[name]
        frac = clamp(frac * direction, -1.0, 1.0)
        if abs(frac) < 0.02:
            self.pwm[name].duty(0)          # no pulse = servo fully off
            return
        offset = MIN_US + (RANGE_US - MIN_US) * abs(frac)
        us = NEUTRAL_US[name] + (offset if frac > 0 else -offset)
        self.pwm[name].duty_ns(int(us * 1000))

    def drive(self, x, y, z):
        # ROS convention: x forward, y left, z counter-clockwise.
        speeds = {
            "fl": x - y - ROT_K * z,
            "fr": x + y + ROT_K * z,
            "rl": x + y - ROT_K * z,
            "rr": x - y + ROT_K * z,
        }
        peak = max(abs(v) for v in speeds.values())
        scale = MAX_WHEEL_MS if peak <= MAX_WHEEL_MS else peak
        for name, v in speeds.items():
            self.set(name, v / scale)

    def stop(self):
        for p in self.pwm.values():
            p.duty(0)


def num(v, default=0.0):
    try:
        return float(v)
    except (TypeError, ValueError):
        return default


def set_lights(msg):
    group = str(msg.get("lighting_name", "all"))
    bright = clamp(num(msg.get("brightness", {}).get("data", 1)
                       if isinstance(msg.get("brightness"), dict)
                       else msg.get("brightness", 1), 1), 0, 1)
    rgb = tuple(int(clamp(num(msg.get(c, 0)), 0, 255) * bright)
                for c in ("r", "g", "b"))
    mode = int(num(msg.get("mode", 1), 1))
    if group.endswith("left_side"):
        side = "left"
    elif group.endswith("right_side"):
        side = "right"
    else:
        side = None
    for n, (_, _, led_side) in enumerate(LEDS):
        if side is None or led_side == side:
            led_state[n] = [rgb, mode]


def render_lights(now):
    for n, (rgb, mode) in enumerate(led_state):
        if mode == 0:
            c = (0, 0, 0)
        elif mode == 2:                                   # flash
            c = rgb if (now // 250) % 2 == 0 else (0, 0, 0)
        elif mode == 3:                                   # pulsation
            phase = (now % 1600) / 800
            f = phase if phase < 1 else 2 - phase
            c = tuple(int(v * f) for v in rgb)
        elif mode in (4, 5):                              # rotation / running
            c = rgb if (now // 120) % 8 == n else (0, 0, 0)
        else:                                             # dim / steady
            c = rgb
        strip, index, _ = LEDS[n]
        strip[index] = c
    FRONT.write()
    BACK.write()


def all_leds(rgb):
    for s in STRIPS:
        s.fill(rgb)
        s.write()


def connect_wifi():
    if cfg is not None and getattr(cfg, "SSID", ""):
        sta = network.WLAN(network.STA_IF)
        sta.active(True)
        sta.connect(cfg.SSID, cfg.PASSWORD)
        t0 = time.ticks_ms()
        while not sta.isconnected() and time.ticks_diff(time.ticks_ms(), t0) < 15000:
            all_leds((0, 0, 40) if (time.ticks_ms() // 300) % 2 else (0, 0, 0))
            time.sleep_ms(50)
        if sta.isconnected():
            ip = sta.ifconfig()[0]
            print("WLAN verbunden, IP:", ip)
            return ip
        sta.active(False)
        print("WLAN", cfg.SSID, "nicht erreichbar, starte eigenes WLAN")
    # Fallback: own access point
    ap = network.WLAN(network.AP_IF)
    ap.active(True)
    ap_ssid = getattr(cfg, "AP_SSID", "EdukARt-Robot") if cfg else "EdukARt-Robot"
    ap_pw = getattr(cfg, "AP_PASSWORD", "edukart123") if cfg else "edukart123"
    ap.config(essid=ap_ssid, password=ap_pw, authmode=3)
    ip = ap.ifconfig()[0]
    print("Eigenes WLAN", ap_ssid, "aktiv, IP:", ip)
    return ip


def handle(packet, wheels, state):
    kind = packet.get("kind")
    if kind == "publish":
        topic = str(packet.get("topic", ""))
        msg = packet.get("message", {})
        if topic.endswith("cmd_vel"):
            lin = msg.get("linear", {})
            ang = msg.get("angular", {})
            state["last_cmd"] = time.ticks_ms()
            if state["enabled"]:
                wheels.drive(num(lin.get("x")), num(lin.get("y")), num(ang.get("z")))
        elif topic.endswith("set_lighting_color"):
            set_lights(msg)
    elif kind == "service":
        if str(packet.get("service", "")).endswith("set_mode"):
            mode = packet.get("request", {}).get("mode", {})
            state["enabled"] = int(num(mode.get("mode", 2), 2)) != 0
            if not state["enabled"]:
                wheels.stop()
            print("Modus:", "aktiv" if state["enabled"] else "gesperrt")


def main():
    wheels = Wheels()
    ip = connect_wifi()
    all_leds((0, 40, 0))
    time.sleep_ms(400)
    all_leds((0, 0, 0))

    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.bind(("0.0.0.0", UDP_PORT))
    sock.setblocking(False)
    print("Warte auf UDP-Pakete auf", ip, "Port", UDP_PORT)

    state = {"enabled": True, "last_cmd": 0, "moving": False}
    last_render = 0
    try:
        while True:
            now = time.ticks_ms()
            try:
                data, _ = sock.recvfrom(1024)
            except OSError:
                data = None
            if data:
                for line in data.split(b"\n"):
                    if not line.strip():
                        continue
                    try:
                        handle(ujson.loads(line), wheels, state)
                        state["moving"] = True
                    except (ValueError, AttributeError, TypeError) as e:
                        print("Ungueltiges Paket:", e)
            if state["moving"] and time.ticks_diff(now, state["last_cmd"]) > WATCHDOG_MS:
                wheels.stop()
                state["moving"] = False
            if time.ticks_diff(now, last_render) >= 30:
                render_lights(now)
                last_render = now
            time.sleep_ms(5)
    finally:
        wheels.stop()
        all_leds((0, 0, 0))
        sock.close()


if __name__ == "__main__":
    main()
