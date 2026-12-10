# EdukARt robot firmware v2 (MicroPython, ESP32 / ESP32-C3, e.g. Bambu Lab CyberBrick).
#
# The robot opens its own WLAN (name and password from wifi_config.py) and listens
# for UDP JSON packets on port 50505 at 192.168.4.1. No internet and no ROS needed.
#
# Game packets (same format the app sends to Eduard):
#   {"kind":"publish","topic":"cmd_vel", ...Twist...}            -> mecanum drive
#   {"kind":"publish","topic":"set_lighting_color", ...}         -> lights
#   {"kind":"service","service":"set_mode", ...mode 2 / 0...}    -> enable / disable
#
# Setup packets (in-app configuration, robot answers to the sender):
#   {"kind":"health","id":"x"}                                   -> robot info
#   {"kind":"configure","wheel":"S1","reverse":false}            -> spin one port briefly
#   {"kind":"configure","lights":"test","colors":[0,1,...]}      -> every LED its own color
#   {"kind":"configure","lights":"off"}                          -> all LEDs off
#   {"kind":"save_config","wheelAssignments":{...},
#    "reversedWheels":{...},"lightColors":{...}}                  -> store on robot
#
# Files on the robot (written by prepare_robot.sh and the app):
#   wifi_config.py    AP_SSID / AP_PASSWORD (optional SSID / PASSWORD to join a WLAN)
#   hardware.json     servo port -> GPIO, LED strips (pin, count)
#   robot_config.json wheel and light assignment, written by "Save Configuration"
#
# On the robot: import edukart; edukart.main()

import os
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

VERSION = 2
UDP_PORT = 50505
WATCHDOG_MS = 400          # app sends every 50 ms; stop wheels after silence
TEST_SPIN_MS = 900         # "configure wheel" spin time
TEST_SPEED = 1.0           # weak servos do not move below ~full speed
CONFIG_FILE = "robot_config.json"
HARDWARE_FILE = "hardware.json"

# ------------------------------------------------------------- hardware ---
# Defaults = Bambu Lab CyberBrick shield (bbl/servos.py, bbl/leds.py).
HARDWARE = {
    "servo_pins": {"S1": 3, "S2": 2, "S3": 1, "S4": 0},
    "led_strips": [[21, 4], [20, 4]],        # D1, D2: [GPIO, LED count]
}

NEUTRAL_US = 1500          # pulse where a 360° servo stands still
RANGE_US = 500             # +-500 us = full speed
MIN_US = 40                # smallest pulse offset that still turns a wheel
MAX_WHEEL_MS = 0.32        # wheel speed (m/s) that maps to full servo speed
ROT_K = 0.10               # (half wheelbase + half track) in m

WHEEL_IDS = ("front-left-wheel", "front-right-wheel",
             "back-left-wheel", "back-right-wheel")

# Light positions as used by the app, in a ring around the robot
# (used for running lights).
LIGHT_RING = ("front-outer-left", "front-inner-left",
              "front-inner-right", "front-outer-right",
              "back-outer-right", "back-inner-right",
              "back-inner-left", "back-outer-left")

# Same order as the color picker in CyberbrickConfigurationView.
PALETTE = (
    (180, 210, 255),   # 0 Cool white
    (255, 0, 0),       # 1 Red
    (255, 45, 0),      # 2 Orange
    (255, 170, 0),     # 3 Yellow
    (0, 255, 0),       # 4 Green
    (0, 200, 120),     # 5 Teal
    (0, 0, 255),       # 6 Blue
    (150, 0, 255),     # 7 Purple
)

# Mapping used until the app saved one (CyberBrick robot from 2026-12-09).
DEFAULT_CONFIG = {
    "wheels": {
        "S1": {"wheel": "back-right-wheel", "reverse": True},
        "S2": {"wheel": "front-right-wheel", "reverse": True},
        "S3": {"wheel": "back-left-wheel", "reverse": False},
        "S4": {"wheel": "front-left-wheel", "reverse": False},
    },
    "lights": {
        "0": "back-outer-right", "1": "back-inner-right",
        "2": "back-inner-left", "3": "back-outer-left",
        "4": "front-outer-left", "5": "front-inner-left",
        "6": "front-inner-right", "7": "front-outer-right",
    },
    "test_colors": [0, 1, 2, 3, 4, 5, 6, 7],
}


def clamp(v, lo, hi):
    return lo if v < lo else hi if v > hi else v


def num(v, default=0.0):
    try:
        return float(v)
    except (TypeError, ValueError):
        return default


def load_json(path, default):
    try:
        with open(path) as f:
            return ujson.load(f)
    except (OSError, ValueError):
        return default


def save_json(path, data):
    tmp = path + ".tmp"
    with open(tmp, "w") as f:
        ujson.dump(data, f)
    try:
        os.remove(path)
    except OSError:
        pass
    os.rename(tmp, path)


def robot_name():
    return getattr(cfg, "AP_SSID", "EdukARt-Robot") if cfg else "EdukARt-Robot"


# --------------------------------------------------------------- wheels ---
class Wheels:
    def __init__(self, servo_pins):
        self.pwm = {}
        for port, gpio in servo_pins.items():
            self.pwm[port] = PWM(Pin(gpio), freq=50, duty=0)  # no twitch at start
        self.wheel_port = {}      # wheel id -> port
        self.direction = {}       # port -> 1 / -1

    def apply(self, wheels_cfg):
        self.wheel_port = {}
        self.direction = {}
        for port, item in wheels_cfg.items():
            if port in self.pwm and item.get("wheel") in WHEEL_IDS:
                self.wheel_port[item["wheel"]] = port
                self.direction[port] = -1 if item.get("reverse") else 1

    def set_port(self, port, frac):
        """frac in [-1, 1] after direction correction; 0 = stop."""
        frac = clamp(frac, -1.0, 1.0)
        if abs(frac) < 0.02:
            self.pwm[port].duty(0)          # no pulse = servo fully off
            return
        offset = MIN_US + (RANGE_US - MIN_US) * abs(frac)
        us = NEUTRAL_US + (offset if frac > 0 else -offset)
        self.pwm[port].duty_ns(int(us * 1000))

    def drive(self, x, y, z):
        # ROS convention: x forward, y left, z counter-clockwise.
        speeds = {
            "front-left-wheel": x - y - ROT_K * z,
            "front-right-wheel": x + y + ROT_K * z,
            "back-left-wheel": x + y - ROT_K * z,
            "back-right-wheel": x - y + ROT_K * z,
        }
        peak = max(abs(v) for v in speeds.values())
        scale = MAX_WHEEL_MS if peak <= MAX_WHEEL_MS else peak
        for wheel, v in speeds.items():
            port = self.wheel_port.get(wheel)
            if port:
                self.set_port(port, v / scale * self.direction[port])

    def test_port(self, port, reverse):
        """Spin one physical port, ignoring the saved assignment."""
        self.stop()
        self.set_port(port, -TEST_SPEED if reverse else TEST_SPEED)

    def stop(self):
        for p in self.pwm.values():
            p.duty(0)


# --------------------------------------------------------------- lights ---
class Lights:
    # App modes: 0 off, 1 dim (steady), 2 flash, 3 pulsation, 4 rotation, 5 running
    def __init__(self, strips):
        self.strips = []
        self.leds = []            # physical index -> (strip, index in strip)
        for gpio, count in strips:
            strip = neopixel.NeoPixel(Pin(gpio, Pin.OUT), count)
            self.strips.append(strip)
            for i in range(count):
                self.leds.append((strip, i))
        self.state = [[(0, 0, 0), 0] for _ in self.leds]
        self.position = {}        # physical index -> app position id
        self.ring = {}            # physical index -> place in running light

    def apply(self, lights_cfg):
        self.position = {}
        for key, pos in lights_cfg.items():
            n = int(key)
            if 0 <= n < len(self.leds) and pos in LIGHT_RING:
                self.position[n] = pos
        order = sorted(self.position, key=lambda n: LIGHT_RING.index(self.position[n]))
        self.ring = {n: i for i, n in enumerate(order)}

    def set_group(self, group, rgb, mode):
        side = "left" if group.endswith("left_side") else \
            "right" if group.endswith("right_side") else None
        end = "front-" if group == "front" else \
            "back-" if group == "back" else None
        for n in range(len(self.leds)):
            pos = self.position.get(n, "")
            if (end is not None and pos.startswith(end)) or \
                    (end is None and (side is None or pos.endswith(side))):
                self.state[n] = [rgb, mode]

    def test(self, colors):
        for n in range(len(self.leds)):
            c = colors[n] if n < len(colors) else n
            self.state[n] = [PALETTE[int(c) % len(PALETTE)], 1]

    def fill(self, rgb, mode=1):
        for n in range(len(self.leds)):
            self.state[n] = [rgb, mode]

    def render(self, now):
        ring_len = max(len(self.ring), 1)
        for n, (rgb, mode) in enumerate(self.state):
            if mode == 0:
                c = (0, 0, 0)
            elif mode == 2:                                   # flash
                c = rgb if (now // 250) % 2 == 0 else (0, 0, 0)
            elif mode == 3:                                   # pulsation
                phase = (now % 1600) / 800
                f = phase if phase < 1 else 2 - phase
                c = (int(rgb[0] * f), int(rgb[1] * f), int(rgb[2] * f))
            elif mode in (4, 5):                              # rotation / running
                place = self.ring.get(n, n)
                c = rgb if (now // 120) % ring_len == place else (0, 0, 0)
            else:                                             # dim / steady
                c = rgb
            strip, i = self.leds[n]
            strip[i] = c
        for strip in self.strips:
            strip.write()

    def show_now(self, rgb):
        for strip in self.strips:
            strip.fill(rgb)
            strip.write()


# ----------------------------------------------------------------- WLAN ---
def start_wifi(lights):
    if cfg is not None and getattr(cfg, "SSID", ""):
        sta = network.WLAN(network.STA_IF)
        sta.active(True)
        sta.connect(cfg.SSID, cfg.PASSWORD)
        t0 = time.ticks_ms()
        while not sta.isconnected() and time.ticks_diff(time.ticks_ms(), t0) < 15000:
            lights.show_now((0, 0, 40) if (time.ticks_ms() // 300) % 2 else (0, 0, 0))
            time.sleep_ms(50)
        if sta.isconnected():
            ip = sta.ifconfig()[0]
            print("WLAN verbunden, IP:", ip)
            return ip
        sta.active(False)
        print("WLAN", cfg.SSID, "nicht erreichbar, starte eigenes WLAN")
    ap = network.WLAN(network.AP_IF)
    ap.active(True)
    password = getattr(cfg, "AP_PASSWORD", "edukart123") if cfg else "edukart123"
    ap.config(essid=robot_name(), password=password, authmode=3)   # WPA2
    ip = ap.ifconfig()[0]
    print("Eigenes WLAN", robot_name(), "aktiv, IP:", ip)
    return ip


# -------------------------------------------------------------- packets ---
class Robot:
    def __init__(self):
        hw = load_json(HARDWARE_FILE, {})
        self.hardware = {
            "servo_pins": hw.get("servo_pins", HARDWARE["servo_pins"]),
            "led_strips": hw.get("led_strips", HARDWARE["led_strips"]),
        }
        self.wheels = Wheels(self.hardware["servo_pins"])
        self.lights = Lights(self.hardware["led_strips"])
        self.config = load_json(CONFIG_FILE, None)
        self.configured = self.config is not None
        if not self.configured:
            self.config = DEFAULT_CONFIG
        self.wheels.apply(self.config.get("wheels", {}))
        self.lights.apply(self.config.get("lights", {}))
        self.test_colors = list(self.config.get("test_colors", DEFAULT_CONFIG["test_colors"]))
        self.enabled = False
        self.last_cmd = 0
        self.moving = False
        self.spin_stop = None

    def info(self, request_id=None):
        return {"kind": "health", "id": request_id, "instance": robot_name(),
                "version": VERSION, "robot": "cyberbrick",
                "ports": sorted(self.hardware["servo_pins"]),
                "leds": len(self.lights.leds), "configured": self.configured}

    def handle(self, packet):
        """Returns a reply dict for setup packets, else None."""
        kind = packet.get("kind")
        if kind == "publish":
            topic = str(packet.get("topic", ""))
            msg = packet.get("message", {})
            if topic.endswith("cmd_vel"):
                lin = msg.get("linear", {})
                ang = msg.get("angular", {})
                self.last_cmd = time.ticks_ms()
                self.spin_stop = None
                if self.enabled:
                    self.wheels.drive(num(lin.get("x")), num(lin.get("y")), num(ang.get("z")))
                    self.moving = True
            elif topic.endswith("set_lighting_color"):
                self.set_lights(msg)
        elif kind == "service":
            if str(packet.get("service", "")).endswith("set_mode"):
                mode = packet.get("request", {}).get("mode", {})
                self.enabled = int(num(mode.get("mode", 2), 2)) != 0
                if not self.enabled:
                    self.wheels.stop()
                print("Modus:", "aktiv" if self.enabled else "gesperrt")
                return {"kind": "mode", "ok": True, "enabled": self.enabled}
        elif kind == "health":
            return self.info(packet.get("id"))
        elif kind == "configure":
            return self.configure(packet)
        elif kind == "save_config":
            return self.save(packet)
        return None

    def set_lights(self, msg):
        b = msg.get("brightness", 1)
        bright = clamp(num(b.get("data", 1) if isinstance(b, dict) else b, 1), 0, 1)
        rgb = tuple(int(clamp(num(msg.get(c, 0)), 0, 255) * bright) for c in ("r", "g", "b"))
        self.lights.set_group(str(msg.get("lighting_name", "all")), rgb,
                              int(num(msg.get("mode", 1), 1)))

    def configure(self, packet):
        port = packet.get("wheel")
        if port is not None:
            if port not in self.wheels.pwm:
                return {"kind": "configure", "ok": False, "error": "unknown port " + str(port)}
            self.wheels.test_port(port, bool(packet.get("reverse", False)))
            self.moving = False
            self.spin_stop = time.ticks_add(time.ticks_ms(), TEST_SPIN_MS)
            return {"kind": "configure", "ok": True, "wheel": port}
        lights = packet.get("lights")
        if lights == "test":
            colors = packet.get("colors") or DEFAULT_CONFIG["test_colors"]
            self.test_colors = [int(c) for c in colors]
            self.lights.test(self.test_colors)
            return {"kind": "configure", "ok": True, "lights": "test",
                    "colors": self.test_colors[:len(self.lights.leds)]}
        if lights == "off":
            self.lights.fill((0, 0, 0), 0)
            return {"kind": "configure", "ok": True, "lights": "off"}
        return {"kind": "configure", "ok": False, "error": "unknown configure packet"}

    def save(self, packet):
        # Wheels: app sends wheelAssignments {port: wheel id} and reversedWheels {wheel id: bool}.
        reversed_wheels = packet.get("reversedWheels", {})
        wheels = {}
        for port, wheel in packet.get("wheelAssignments", {}).items():
            if port in self.wheels.pwm and wheel in WHEEL_IDS:
                wheels[port] = {"wheel": wheel, "reverse": bool(reversed_wheels.get(wheel, False))}
        if wheels and (len(wheels) != len(WHEEL_IDS) or
                       set(item["wheel"] for item in wheels.values()) != set(WHEEL_IDS)):
            return {"kind": "saved", "ok": False,
                    "error": "assign each of the four wheels to one port"}
        # Lights: either explicit {physical index: position} or the colors the user
        # matched in the app {position: color index}, inverted with the test colors.
        lights = {}
        if isinstance(packet.get("lights"), dict):
            lights = {str(k): v for k, v in packet["lights"].items()}
        else:
            colors = packet.get("testColors") or self.test_colors
            for pos, color in packet.get("lightColors", {}).items():
                matches = [n for n, c in enumerate(colors[:len(self.lights.leds)]) if c == int(color)]
                if len(matches) == 1:
                    lights[str(matches[0])] = pos
        if not wheels and not lights:
            return {"kind": "saved", "ok": False, "error": "nothing to save"}
        config = {
            "wheels": wheels or self.config.get("wheels", {}),
            "lights": lights or self.config.get("lights", {}),
            "test_colors": self.test_colors,
        }
        save_json(CONFIG_FILE, config)
        self.config = config
        self.configured = True
        self.wheels.apply(config["wheels"])
        self.lights.apply(config["lights"])
        self.lights.fill((0, 0, 0), 0)
        print("Konfiguration gespeichert:", len(config["wheels"]), "Raeder,",
              len(config["lights"]), "LEDs")
        return {"kind": "saved", "ok": True, "wheels": len(config["wheels"]),
                "lights": len(config["lights"])}

    def tick(self, now):
        if self.moving and time.ticks_diff(now, self.last_cmd) > WATCHDOG_MS:
            self.wheels.stop()
            self.moving = False
        if self.spin_stop is not None and time.ticks_diff(now, self.spin_stop) >= 0:
            self.wheels.stop()
            self.spin_stop = None


def main():
    robot = Robot()
    ip = start_wifi(robot.lights)
    robot.lights.show_now((0, 40, 0))
    time.sleep_ms(400)
    robot.lights.show_now((0, 0, 0))

    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.bind(("0.0.0.0", UDP_PORT))
    sock.setblocking(False)
    print("Warte auf UDP-Pakete auf", ip, "Port", UDP_PORT,
          "| konfiguriert:", robot.configured)

    last_render = 0
    try:
        while True:
            now = time.ticks_ms()
            try:
                data, addr = sock.recvfrom(2048)
            except OSError:
                data = None
            if data:
                for line in data.split(b"\n"):
                    if not line.strip():
                        continue
                    try:
                        reply = robot.handle(ujson.loads(line))
                    except (ValueError, AttributeError, TypeError, KeyError) as e:
                        print("Ungueltiges Paket:", e)
                        reply = {"kind": "error", "error": str(e)}
                    except OSError as e:
                        print("Speicherfehler:", e)
                        reply = {"kind": "error", "error": "storage: " + str(e)}
                    if reply is not None:
                        try:
                            sock.sendto(ujson.dumps(reply).encode() + b"\n", addr)
                        except OSError:
                            pass
            robot.tick(now)
            if time.ticks_diff(now, last_render) >= 30:
                robot.lights.render(now)
                last_render = now
            time.sleep_ms(5)
    finally:
        robot.wheels.stop()
        robot.lights.show_now((0, 0, 0))
        sock.close()


if __name__ == "__main__":
    main()
