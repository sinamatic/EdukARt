# Sends the same UDP JSON packets as the EdukARt app, for testing from the Mac.
#   python3 tools/send.py <robot-ip> drive <x> <y> <z> [seconds]
#   python3 tools/send.py <robot-ip> light <all|left_side|right_side> <r> <g> <b> <mode>
import json
import socket
import sys
import time

PORT = 50505


def send(sock, ip, packet):
    sock.sendto((json.dumps(packet) + "\n").encode(), (ip, PORT))


def main():
    ip, cmd = sys.argv[1], sys.argv[2]
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    if cmd == "drive":
        x, y, z = (float(v) for v in sys.argv[3:6])
        seconds = float(sys.argv[6]) if len(sys.argv) > 6 else 1.0
        packet = {"kind": "publish", "topic": "cmd_vel",
                  "messageType": "geometry_msgs/msg/Twist",
                  "message": {"linear": {"x": x, "y": y, "z": 0},
                              "angular": {"x": 0, "y": 0, "z": z}}}
        end = time.time() + seconds
        while time.time() < end:          # app repeats every 50 ms
            send(sock, ip, packet)
            time.sleep(0.05)
        print("Fahrbefehl", x, y, z, "fuer", seconds, "s gesendet")
    elif cmd == "light":
        group, r, g, b, mode = sys.argv[3], *(int(v) for v in sys.argv[4:8])
        send(sock, ip, {"kind": "publish", "topic": "set_lighting_color",
                        "messageType": "edu_robot/msg/SetLightingColor",
                        "message": {"lighting_name": group, "r": r, "g": g, "b": b,
                                    "brightness": {"data": 1.0}, "mode": mode}})
        print("Licht", group, (r, g, b), "Modus", mode, "gesendet")


main()
