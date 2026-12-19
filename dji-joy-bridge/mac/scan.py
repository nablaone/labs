#!/usr/bin/env python3
"""Ask every DUML address on the remote for its version.

A DUML address byte is a device type (low 5 bits) plus an index (high 3
bits). With no drone linked, the doc saw 0x06 (RC main, "rc151") and
0x0e (RC radio module, "rc151b rc ver.a") answer.

    python3 mac/scan.py              # index 0 and 1 (64 addresses, ~10 s)
    python3 mac/scan.py --all        # all 256
"""

import argparse
import select
import sys
import time

import duml
from remote import Remote


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--all", action="store_true", help="scan every index, not just 0 and 1")
    ap.add_argument("--timeout", type=float, default=0.15, help="seconds to wait per address")
    args = ap.parse_args()

    remote = Remote.open()
    if remote is None:
        sys.exit("no DJI remote answering (is it plugged in and switched on?)")
    print(f"remote on {remote.path}")

    addrs = range(256) if args.all else [t | i << 5 for i in (0, 1) for t in range(32)]
    seen = 0
    try:
        for seq, dst in enumerate(addrs, 1):
            remote.port.write(duml.version_request(dst, seq))
            end = time.monotonic() + args.timeout
            while time.monotonic() < end:
                select.select([remote.port], [], [], max(0, end - time.monotonic()))
                for f in remote.parser.feed(remote.port.read()):
                    if f.is_reply and f.cmdset == duml.CMDSET_GENERAL and f.cmd == duml.CMD_GET_VERSION:
                        hw, fw = duml.decode_version(f.payload)
                        print(f"  0x{f.src:02x} (asked 0x{dst:02x})  {hw:<20} {fw}")
                        print(f"        raw {f.payload.hex(' ')}")
                        seen += 1
    except KeyboardInterrupt:
        pass
    finally:
        remote.close()
    print(f"{seen} replies")


if __name__ == "__main__":
    main()
