#!/usr/bin/env python3
"""Finish a program image: check it and fill in its CRC (format: boot/boot.s).
usage: image.py linked.bin image.bin"""
import binascii, sys

d = bytearray(open(sys.argv[1], 'rb').read())
end = d[4] | d[5] << 8
if d[:4] != b'C65\x01' or end != 0x200 + len(d):
    sys.exit(f'{sys.argv[1]}: bad header: end {end:04x}, {len(d)} bytes')
d[6:8] = binascii.crc_hqx(d[8:], 0xFFFF).to_bytes(2, 'little')
open(sys.argv[2], 'wb').write(d)
print(f'      {len(d)} bytes, $0200-${end - 1:04X}')
