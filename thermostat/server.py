#!/usr/bin/env python3
"""Local web UI for a Tuya thermostat (category "wk"), talking to it over the LAN.

Config comes from .env next to this file: DEVICE_ID, DEVICE_IP, LOCAL_KEY,
DEVICE_VERSION. Run:  .venv/bin/python server.py [--port 8080]
"""
import argparse
import json
import pathlib
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import tinytuya

HERE = pathlib.Path(__file__).resolve().parent

# Data points (DPs) of this model. Temperatures are stored x10.
DP_SWITCH = "1"
DP_MODE = "2"
DP_TEMP_SET = "16"
DP_UPPER = "19"
DP_TEMP_CUR = "24"
DP_LOWER = "26"
DP_CORRECTION = "27"
DP_VALVE = "36"
DP_CHILD_LOCK = "40"
DP_SENSOR = "43"
DP_FAULT = "45"
DP_BACKLIGHT = "52"


def load_env(path):
    env = {}
    for line in path.read_text().splitlines():
        line = line.strip()
        if line and not line.startswith("#") and "=" in line:
            k, v = line.split("=", 1)
            env[k.strip()] = v.strip().strip("'\"")
    return env


class Thermostat:
    def __init__(self, dev_id, ip, key, version):
        self.dev = tinytuya.Device(dev_id, ip, key, version=float(version))
        self.dev.set_socketTimeout(4)
        self.dev.set_socketRetryLimit(2)
        self.lock = threading.Lock()
        self.dps = {}

    def _merge(self, reply):
        if isinstance(reply, dict) and "dps" in reply:
            self.dps.update(reply["dps"])
            return True
        return False

    def status(self):
        with self.lock:
            reply = self.dev.status()
            if not self._merge(reply):
                raise RuntimeError((reply or {}).get("Error", "no reply"))
            return self.view()

    def set(self, dp, value):
        with self.lock:
            reply = self.dev.set_value(dp, value)
            self._merge(reply)
            if isinstance(reply, dict) and "Error" in reply:
                raise RuntimeError(reply["Error"])
        return self.status()

    def view(self):
        d = self.dps

        def t(dp):
            return d[dp] / 10 if dp in d else None

        return {
            "on": d.get(DP_SWITCH),
            "mode": d.get(DP_MODE),
            "target": t(DP_TEMP_SET),
            "current": t(DP_TEMP_CUR),
            "min": t(DP_LOWER) or 5.0,
            "max": t(DP_UPPER) or 35.0,
            "correction": d.get(DP_CORRECTION),
            "valve": d.get(DP_VALVE),
            "child_lock": d.get(DP_CHILD_LOCK),
            "sensor": d.get(DP_SENSOR),
            "fault": d.get(DP_FAULT),
            "backlight": d.get(DP_BACKLIGHT),
            "raw": d,
        }


def apply_change(th, body):
    """Validate one change from the page and send it to the device."""
    if "on" in body:
        return th.set(DP_SWITCH, bool(body["on"]))
    if "mode" in body:
        if body["mode"] not in ("auto", "manual"):
            raise ValueError("mode must be auto or manual")
        return th.set(DP_MODE, body["mode"])
    if "child_lock" in body:
        return th.set(DP_CHILD_LOCK, bool(body["child_lock"]))
    if "target" in body:
        v = th.view()
        target = float(body["target"])
        target = min(max(target, v["min"]), v["max"])
        raw = int(round(target * 2)) * 5  # 0.5 °C steps, stored x10
        return th.set(DP_TEMP_SET, raw)
    raise ValueError("nothing to change")


def make_handler(th, page):
    class Handler(BaseHTTPRequestHandler):
        def _send(self, code, body, ctype="application/json"):
            data = body if isinstance(body, bytes) else json.dumps(body).encode()
            self.send_response(code)
            self.send_header("Content-Type", ctype)
            self.send_header("Cache-Control", "no-store")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        def do_GET(self):
            if self.path in ("/", "/index.html"):
                return self._send(200, page.read_bytes(), "text/html; charset=utf-8")
            if self.path == "/api/status":
                try:
                    return self._send(200, th.status())
                except Exception as e:
                    return self._send(502, {"error": str(e)})
            self._send(404, {"error": "not found"})

        def do_POST(self):
            if self.path != "/api/set":
                return self._send(404, {"error": "not found"})
            try:
                n = int(self.headers.get("Content-Length", 0))
                body = json.loads(self.rfile.read(n) or b"{}")
                return self._send(200, apply_change(th, body))
            except ValueError as e:
                return self._send(400, {"error": str(e)})
            except Exception as e:
                return self._send(502, {"error": str(e)})

        def log_message(self, fmt, *args):
            pass

    return Handler


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--host", default="0.0.0.0")
    ap.add_argument("--port", type=int, default=8080)
    args = ap.parse_args()

    env = load_env(HERE / ".env")
    th = Thermostat(env["DEVICE_ID"], env["DEVICE_IP"], env["LOCAL_KEY"],
                    env.get("DEVICE_VERSION", "3.4"))
    srv = ThreadingHTTPServer((args.host, args.port),
                              make_handler(th, HERE / "index.html"))
    print(f"thermostat UI on http://{args.host}:{args.port}")
    srv.serve_forever()


if __name__ == "__main__":
    main()
