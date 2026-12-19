#!/usr/bin/env python3
"""Find out which remote channel is which control, step by step.

Asks you to push one control at a time to one side and hold it, reads
which channel moved and in which direction, then saves the result to
axis_map.json next to this script. bridge.py uses that file when it's
there (otherwise its built-in AXIS_MAP guess).

    python3 mac/calibrate.py

Run it in a normal terminal; it needs the keyboard. Stop bridge.py first
(both want the remote's port).
"""

import json
import os
import sys
import time

import duml
from remote import Remote

MAP_FILE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "axis_map.json")

MIN_DEFLECTION = 200  # raw units off centre (of +-660) to count as "moved"

# One step per gamepad axis, in gamepad axis order (X, Y, Z, Rz, Slider).
# The direction asked for is the one that becomes the positive value.
STEPS = [
    ("X",      "LEFT stick",  "fully RIGHT", False),
    ("Y",      "LEFT stick",  "fully UP",    False),
    ("Z",      "RIGHT stick", "fully RIGHT", False),
    ("Rz",     "RIGHT stick", "fully UP",    False),
    ("Slider", "camera wheel (top left)", "to the RIGHT", True),  # optional
]


def read_avg(remote, n=5):
    """Average of n stick readings, or None if the remote stops answering."""
    got = []
    while len(got) < n:
        ch = remote.read_sticks()
        if ch is None:
            return None
        got.append(ch)
        time.sleep(0.02)
    return [round(sum(c) / n) for c in zip(*got)]


def ask(prompt):
    """input(), but Ctrl-D / end of input quits cleanly."""
    try:
        return input(prompt).strip().lower()
    except EOFError:
        print("\nno more input, stopping")
        sys.exit(1)


def main():
    remote = Remote.open()
    if remote is None:
        sys.exit("no DJI remote answering (plugged in, switched on, bridge.py stopped?)")
    print(f"remote on {remote.path}\n")

    try:
        ask("Let go of all sticks (everything centred), then press Enter ")
        centre = read_avg(remote)
        if centre is None:
            sys.exit("remote stopped answering")
        print(f"  centre: {' '.join(map(str, centre))}\n")

        result = []  # (axis name, channel, invert) per step
        used = set()
        for axis, control, direction, optional in STEPS:
            while True:
                extra = "  (s = skip)" if optional else ""
                a = ask(f"Push the {control} {direction} and HOLD it, then press Enter{extra} ")
                if optional and a == "s":
                    result.append((axis, None, False))
                    print("  skipped\n")
                    break
                now = read_avg(remote)
                if now is None:
                    sys.exit("remote stopped answering")
                dev = [n - c for n, c in zip(now, centre)]
                ch = max(range(len(dev)), key=lambda i: abs(dev[i]))
                if abs(dev[ch]) < MIN_DEFLECTION:
                    print(f"  no channel moved more than {MIN_DEFLECTION} "
                          f"(largest: ch{ch} {dev[ch]:+d}). Try again, push all the way.")
                    if optional:
                        print("  (if this control doesn't show up at all, type s to skip it)")
                    continue
                if ch in used:
                    print(f"  that's ch{ch} again, already taken by an earlier step. Try again.")
                    continue
                invert = dev[ch] < 0
                used.add(ch)
                result.append((axis, ch, invert))
                print(f"  -> channel {ch}, {'decreases' if invert else 'increases'} "
                      f"({centre[ch]} -> {now[ch]})\n")
                ask("Let go, then press Enter ")
                break
    except KeyboardInterrupt:
        print("\nstopped, nothing saved")
        return
    finally:
        remote.close()

    print("\nResult (gamepad axis <- remote channel):")
    for (axis, ch, inv), step in zip(result, STEPS):
        what = f"{step[1]}, {step[2].replace('fully ', '')} = +"
        src = "not found (stays centred)" if ch is None else f"ch{ch}{' inverted' if inv else ''}"
        print(f"  {axis:<7} <- {src:<26} {what}")

    with open(MAP_FILE, "w") as f:
        json.dump({"axes": [{"axis": a, "channel": c, "invert": i} for a, c, i in result]}, f, indent=2)
        f.write("\n")
    print(f"\nsaved to {MAP_FILE}; bridge.py will use it")


if __name__ == "__main__":
    main()
