#!/usr/bin/env python3
"""DJI remote -> ESP32 -> BLE gamepad. Run this while playing.

Polls the remote's sticks over DUML and forwards each reading to the
ESP32 as a serial frame (format in ../main/serial_link.h). Both devices
are found by USB vendor ID; either can be unplugged and replugged, the
script waits and reconnects.

    python3 mac/bridge.py              # Ctrl-C to quit
    python3 mac/bridge.py --demo       # no remote: sine waves, tests the ESP32 side
    python3 mac/bridge.py -v           # also show the ESP32's log lines

Note it holds the ESP32's USB port: stop it before `make monitor`.
"""

import argparse
import json
import math
import os
import select
import struct
import sys
import time

import duml
from remote import Remote
from serialport import VID_ESPRESSIF, Port, find_ports

# Which remote channel drives which gamepad axis, and whether to flip it.
# Gamepad convention: left stick = X/Y, right stick = Z/Rz. Liftoff lets
# you assign and invert axes in its calibration anyway, so this only has
# to be consistent. Channels 0, 1 and 4 are still to be verified (step 1).
AXIS_MAP = [
    # (channel, invert)       gamepad axis   remote control (mode 2)
    (3, False),               # X            left X: yaw
    (2, False),               # Y            left Y: throttle
    (0, False),               # Z            right X: roll
    (1, False),               # Rz           right Y: pitch
    (4, False),               # Slider       camera wheel
]

# calibrate.py writes the measured mapping here; it wins over AXIS_MAP.
MAP_FILE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "axis_map.json")

AXIS_MAX = 32767
MAX_IN_FLIGHT = 4      # requests sent without a reply before we stop and wait
REPLY_TIMEOUT = 0.1    # s; after this with no reply, forget the in-flight count


def scale(raw, invert=False):
    """Raw 364..1684 (centre 1024) -> -32767..32767 (centre 0)."""
    v = (raw - duml.STICK_CENTRE) * AXIS_MAX / duml.STICK_SPAN
    v = -v if invert else v
    return int(max(-AXIS_MAX, min(AXIS_MAX, round(v))))


def load_axis_map():
    """axis_map.json from calibrate.py if it exists, else AXIS_MAP.
    A channel of None (control not found) keeps that axis centred."""
    try:
        with open(MAP_FILE) as f:
            axes = json.load(f)["axes"]
        return [(a["channel"], a["invert"]) for a in axes], MAP_FILE
    except FileNotFoundError:
        return AXIS_MAP, "built-in AXIS_MAP (run calibrate.py to measure it)"


def axes_from_channels(ch, axis_map=AXIS_MAP):
    return [scale(ch[c], inv) if c is not None and c < len(ch) else 0 for c, inv in axis_map]


def esp_frame(axes):
    """0xAA 0x55 | 5 x int16 LE | xor of the 10 value bytes."""
    body = struct.pack("<5h", *axes)
    x = 0
    for b in body:
        x ^= b
    return b"\xaa\x55" + body + bytes([x])


class Demo:
    """Stands in for the remote: slow sines on the stick channels."""
    path = "demo"

    def __init__(self):
        self.t0 = time.monotonic()
        self.pending = 0

    def request(self):
        self.pending += 1

    def poll(self):
        t = time.monotonic() - self.t0
        n, self.pending = self.pending, 0
        ch = [round(duml.STICK_CENTRE + duml.STICK_SPAN * math.sin(2 * math.pi * t / p))
              for p in (4, 5, 6, 7, 8)] + [duml.STICK_CENTRE] * 3
        return [ch] * min(n, 1)

    def fileno(self):
        return None

    def close(self):
        pass


def open_esp(path=None):
    paths = [path] if path else find_ports(VID_ESPRESSIF)
    for p in paths:
        try:
            return Port(p)
        except OSError:
            pass
    return None


def run(args):
    axis_map, source = load_axis_map()
    print(f"axis map: {source}")
    for name, (c, inv) in zip(("X", "Y", "Z", "Rz", "Slider"), axis_map):
        print(f"  {name:<6} <- {'-' if c is None else f'ch{c}'}{' inverted' if inv else ''}")
    esp = remote = None
    waiting = None
    while True:
        # ---- (re)connect ----
        try:
            if esp is None:
                esp = open_esp(args.esp)
            if remote is None:
                remote = Demo() if args.demo else Remote.open()
        except OSError:
            pass
        if esp is None or remote is None:
            msg = " and ".join(n for n, d in (("ESP32", esp), ("DJI remote", remote)) if d is None)
            if msg != waiting:
                print(f"waiting for {msg} ...", flush=True)
                waiting = msg
            time.sleep(1)
            continue
        waiting = None
        print(f"bridging {remote.path} -> {esp.path} at {args.rate:g} Hz", flush=True)

        # ---- pump ----
        period = 1 / args.rate
        next_req = time.monotonic()
        in_flight = 0
        last_reply = time.monotonic()
        stat_t = time.monotonic()
        replies = frames = 0
        ch = []
        esp_line = bytearray()
        try:
            while True:
                now = time.monotonic()
                if now >= next_req:
                    # Pipelined: keep a few requests in flight instead of
                    # waiting out each round trip, so the rate isn't capped
                    # by USB latency. Stop if the remote falls behind.
                    if now - last_reply > REPLY_TIMEOUT:
                        in_flight = 0
                    if in_flight < MAX_IN_FLIGHT:
                        remote.request()
                        in_flight += 1
                    next_req += period
                    if next_req < now:  # we fell behind (e.g. laptop slept): don't burst
                        next_req = now + period

                fds = [f for f in (remote.fileno(), esp.fileno()) if f is not None]
                select.select(fds, [], [], max(0, next_req - time.monotonic()))

                got = remote.poll()
                if got:
                    replies += len(got)
                    in_flight = max(0, in_flight - len(got))
                    last_reply = time.monotonic()
                    ch = got[-1]
                    esp.write(esp_frame(axes_from_channels(ch, axis_map)))
                    frames += 1

                # ESP32 log output comes back on the same port: drain it
                # (so it can't back up), show it only with -v.
                data = esp.read()
                if args.verbose and data:
                    esp_line.extend(data)
                    *lines, rest = esp_line.split(b"\n")
                    for line in lines:
                        print("  esp: " + line.decode(errors="replace").rstrip(), flush=True)
                    esp_line = bytearray(rest)

                if time.monotonic() - stat_t >= 1:
                    bad = getattr(getattr(remote, "parser", None), "bad", 0)
                    sticks = " ".join(f"{v:4d}" for v in ch[:5]) if ch else "-"
                    sys.stdout.write(f"\r{replies:3d} replies/s  {frames:3d} frames/s  "
                                     f"crc errors {bad}  ch0-4 {sticks}   ")
                    sys.stdout.flush()
                    stat_t = time.monotonic()
                    replies = frames = 0
        except OSError as e:
            print(f"\nlost a device ({e}), reconnecting", flush=True)
            for dev in (esp, remote):
                if dev:
                    dev.close()
            esp = remote = None
            time.sleep(0.5)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--rate", type=float, default=100, help="stick polls per second (default 100)")
    ap.add_argument("--demo", action="store_true", help="no remote: feed sine waves")
    ap.add_argument("--esp", help="ESP32 port (default: auto-detect by USB vendor ID)")
    ap.add_argument("-v", "--verbose", action="store_true", help="show the ESP32's log lines")
    args = ap.parse_args()
    try:
        run(args)
    except KeyboardInterrupt:
        print()


if __name__ == "__main__":
    main()
