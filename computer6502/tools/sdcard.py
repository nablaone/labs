#!/usr/bin/env python3
"""Put a program image on an SD card for the boot ROM (format: boot/boot.s).
usage: sudo sdcard.py DISK image.bin [--write]        DISK: disk4, or a disk image file
Without --write: only say what would happen.

The program goes into a partition of type $7F. If the card has none, one is made
in the unused sectors between the partition table and the first partition. The
other partitions and their files stay as they are. Sector 0 is first saved to
sdcard-sector0-DATE.bin in the current directory; to undo, write it back."""
import os, plistlib, subprocess, sys, time

SECTOR, TYPE, NEED = 512, 0x7F, 119                       # 119 sectors: $0200-$EFFF
args = [a for a in sys.argv[1:] if a != '--write']
write = '--write' in sys.argv
if len(args) != 2:
    sys.exit(__doc__)
disk, image = args[0], open(args[1], 'rb').read()
if image[:4] != b'C65\x01' or image[4] | image[5] << 8 != 0x200 + len(image):
    sys.exit(f'{args[1]} is not a program image')
image += bytes(-len(image) % SECTOR)

device = not os.path.isfile(disk)
if device:
    disk = disk.removeprefix('/dev/')
    r = subprocess.run(['diskutil', 'info', '-plist', disk], capture_output=True)
    if r.returncode:
        sys.exit(f'no disk {disk}')
    i = plistlib.loads(r.stdout)
    if not i.get('WholeDisk') or not i.get('RemovableMedia') or i.get('VirtualOrPhysical') == 'Virtual' \
       or i['TotalSize'] > 256e9:
        sys.exit(f'{disk} is not a whole removable card of at most 256 GB: not touching it')
    print(f"{disk}: {i.get('MediaName')}, {i['TotalSize'] / 1e6:.0f} MB")
    path = '/dev/r' + disk
else:
    path = disk

def read(first, n):
    with open(path, 'rb', buffering=0) as f:
        f.seek(first * SECTOR)
        d = f.read(n * SECTOR)
    if len(d) != n * SECTOR:
        sys.exit(f'only {len(d)} bytes at sector {first}')
    return d

def put(f, first, d):
    f.seek(first * SECTOR)
    if f.write(d) != len(d):
        sys.exit(f'write to sector {first} failed')
    f.seek(first * SECTOR)
    if f.read(len(d)) != d:
        sys.exit(f'sector {first}: reads back wrong')

try:
    mbr = read(0, 1)
except PermissionError:
    sys.exit(f'no permission to read {path}: run it with sudo')
if mbr[510:] != b'\x55\xAA' or mbr[0x36:0x39] == b'FAT' or mbr[0x52:0x55] == b'FAT':
    sys.exit('no partition table in sector 0')
parts = []
for k in range(4):
    e = mbr[446 + 16 * k:][:16]
    if e[4]:
        parts.append((k, e[4], int.from_bytes(e[8:12], 'little'), int.from_bytes(e[12:16], 'little')))
        print(f'partition {k + 1}: type {e[4]:02X}, sectors {parts[-1][2]}-{parts[-1][2] + parts[-1][3] - 1}')
        if e[0] not in (0, 0x80) or not parts[-1][2] or not parts[-1][3]:
            sys.exit('that makes no sense: is this really a partition table?')
        if e[4] == 0xEE:
            sys.exit('the card has a GPT, which uses the first sectors itself')

new = None
ours = [p for p in parts if p[1] == TYPE]
if ours:
    first, room = ours[0][2:]
    if any(p is not ours[0] and p[2] < first + room and first < p[2] + p[3] for p in parts):
        sys.exit('the boot partition overlaps another one')
else:
    first, room = 1, min([p[2] for p in parts], default=2048) - 1
    free = [k for k in range(4) if not mbr[446 + 16 * k + 4]]
    if not free:
        sys.exit('all four partition entries are in use')
    if room < NEED:
        sys.exit(f'only {room} sectors before the first partition, {NEED} needed')
    old = read(first, room)
    # Empty, or left by an earlier run that didn't finish: then it is this program.
    mine = other = 0
    for k in range(room):
        s = old[k * SECTOR:][:SECTOR]
        if s == image[k * SECTOR:][:SECTOR]:
            mine += 1
        elif s.strip(b'\0') and s.strip(b'\xFF'):
            other += 1
    if other:
        sys.exit(f'sectors 1-{room} belong to no partition, but {other} of them have something in them that is '
                 f'not this program ({mine} are): not touching it')
    if mine:
        print(f'{mine} of {len(image) // SECTOR} sectors of this program are there already: finishing an earlier run')
    new = bytearray(mbr)
    entry = bytes([0, 0xFE, 0xFF, 0xFF, TYPE, 0xFE, 0xFF, 0xFF]) + first.to_bytes(4, 'little') + room.to_bytes(4, 'little')
    new[446 + 16 * free[0]:446 + 16 * free[0] + 16] = entry
    print(f'new partition {free[0] + 1}: type {TYPE:02X}, sectors 1-{room}')
n = len(image) // SECTOR
if n > room:
    sys.exit(f'the program needs {n} sectors, the boot partition has {room}')
print(f'program: sectors {first}-{first + n - 1}')
if not write:
    sys.exit('nothing written: that needs --write')

if new:
    name = time.strftime('sdcard-sector0-%Y%m%d-%H%M%S.bin')
    with open(name, 'xb') as f:
        f.write(mbr)
    print('the old sector 0 is in', name)
if device:                                                # macOS keeps mounted disks busy
    subprocess.run(['diskutil', 'unmountDisk', disk], check=True)
try:
    # Open once for everything: after a close macOS may mount the disk again, and then
    # it is busy.
    with open(path, 'r+b', buffering=0) as f:
        put(f, first, image)                              # the table last: it makes it valid
        if new:
            put(f, 0, bytes(new))
except OSError as e:
    sys.exit(f'NOT finished: {e}')
finally:
    if device:
        subprocess.run(['diskutil', 'mountDisk', disk])
print('written, and read back to check')
