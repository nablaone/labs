#!/usr/bin/env python3
"""Live view of the remote's stick channels, with min/max per channel.

Move a control and watch its channel swing through 364..1684. The
labels are verified (calibrate.py): 0 right X, 1 right Y, 2 left Y,
3 left X, 4 camera wheel.

    python3 mac/sticks.py            # Ctrl-C to quit
    python3 mac/sticks.py --raw      # one line per reply, for logging
"""

import argparse
import sys
import time

import duml
from remote import Remote

LABELS = ["right X", "right Y", "left Y", "left X", "wheel", "?", "?", "?"]


def bar(v, width=31):
    """A centre-zero bar: '|' marks the centre, '#' the current value."""
    pos = round((v - duml.STICK_MIN) / (duml.STICK_MAX - duml.STICK_MIN) * (width - 1))
    pos = max(0, min(width - 1, pos))
    cells = ["-"] * width
    cells[width // 2] = "|"
    cells[pos] = "#"
    return "".join(cells)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--raw", action="store_true", help="print every reply on its own line")
    ap.add_argument("--rate", type=float, default=20, help="requests per second (default 20)")
    args = ap.parse_args()

    remote = Remote.open()
    if remote is None:
        sys.exit("no DJI remote answering (is it plugged in and switched on?)")
    print(f"remote on {remote.path}")

    lo, hi = {}, {}
    period = 1 / args.rate
    first = True
    try:
        while True:
            t0 = time.monotonic()
            ch = remote.read_sticks()
            if ch is None:
                print("no reply", file=sys.stderr)
                continue
            if args.raw:
                print(f"{time.time():.3f} " + " ".join(f"{v:4d}" for v in ch), flush=True)
            else:
                for i, v in enumerate(ch):
                    lo[i] = min(lo.get(i, v), v)
                    hi[i] = max(hi.get(i, v), v)
                if not first:
                    sys.stdout.write(f"\x1b[{len(ch) + 1}A")  # cursor back up
                first = False
                print(" ch  meaning     value  centre±   min   max")
                for i, v in enumerate(ch):
                    label = LABELS[i] if i < len(LABELS) else "?"
                    print(f" {i:2d}  {label:<9} {v:6d} {v - duml.STICK_CENTRE:+7d} {lo[i]:6d}"
                          f" {hi[i]:5d}  {bar(v)}")
                sys.stdout.flush()
            time.sleep(max(0, period - (time.monotonic() - t0)))
    except KeyboardInterrupt:
        pass
    finally:
        remote.close()


if __name__ == "__main__":
    main()
