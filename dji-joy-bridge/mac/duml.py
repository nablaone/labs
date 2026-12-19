"""DJI DUML protocol helpers: CRCs, frame build, streaming parse, stick decode.

Frame layout (all fields little-endian):

    0   0x55                      start of frame
    1   len & 0xff                total frame length, header to crc16
    2   (len >> 8) & 0x03 | 0x04  2 more length bits, version 1 (<< 2)
    3   crc8(bytes 0..2)          header check
    4   src                       sender address
    5   dst                       receiver address
    6-7 seq                       sequence number, echoed in the reply
    8   attr                      0x40 = request, ack wanted; 0x80 = reply
    9   cmdset                    command group
    10  cmd                       command within the group
    11  payload ...
    -2  crc16(everything before)  frame check

Addresses seen on the RC-N2: 0x0a = host (PC), 0x06 = RC main board
("rc151"), 0x0e = RC radio module ("rc151b").

Both CRCs are the usual reflected (LSB-first) shift-register kind, run
bit by bit: XOR the byte in, then 8 times "shift right, and if a 1 fell
out, XOR the polynomial in". crc8 is verified against published DUML
headers (55 0e 04 -> 66); both were checked against captures of this remote.
"""

import struct

HOST = 0x0A
RC = 0x06
RC_RADIO = 0x0E

ATTR_REQUEST = 0x40
ATTR_REPLY = 0x80

CMDSET_GENERAL = 0x00
CMD_GET_VERSION = 0x01
CMDSET_RC = 0x06
CMD_RC_STICKS = 0x01

HEADER_LEN = 11  # up to and including cmd
MIN_LEN = HEADER_LEN + 2

# Raw stick range, from the RC's reply: centre 1024, +-660.
STICK_MIN = 364
STICK_CENTRE = 1024
STICK_MAX = 1684
STICK_SPAN = STICK_MAX - STICK_CENTRE


def _crc_reflected(data, crc, poly):
    for b in data:
        crc ^= b
        for _ in range(8):
            crc = (crc >> 1) ^ poly if crc & 1 else crc >> 1
    return crc


def crc8(data):
    return _crc_reflected(data, 0x77, 0x8C)


def crc16(data):
    return _crc_reflected(data, 0x3692, 0x8408)


class Frame:
    __slots__ = ("src", "dst", "seq", "attr", "cmdset", "cmd", "payload")

    def __init__(self, src, dst, seq, attr, cmdset, cmd, payload=b""):
        self.src, self.dst, self.seq = src, dst, seq
        self.attr, self.cmdset, self.cmd = attr, cmdset, cmd
        self.payload = bytes(payload)

    @property
    def is_reply(self):
        return bool(self.attr & 0x80)

    def __repr__(self):
        return (f"Frame({self.src:02x}->{self.dst:02x} seq={self.seq} attr={self.attr:02x} "
                f"cmd={self.cmdset:02x}/{self.cmd:02x} payload={self.payload.hex(' ')})")


def build(src, dst, seq, attr, cmdset, cmd, payload=b""):
    """Return the bytes of one DUML frame."""
    length = MIN_LEN + len(payload)
    head = bytes([0x55, length & 0xFF, ((length >> 8) & 0x03) | 0x04])
    body = head + bytes([crc8(head)]) + struct.pack(
        "<BBHBBB", src, dst, seq & 0xFFFF, attr, cmdset, cmd) + bytes(payload)
    return body + struct.pack("<H", crc16(body))


class Parser:
    """Turns a byte stream into Frames. Resyncs on any CRC failure by
    dropping one byte and hunting for the next 0x55."""

    def __init__(self):
        self.buf = bytearray()
        self.bad = 0  # CRC failures (resyncs)

    def feed(self, data):
        self.buf.extend(data)
        frames = []
        buf = self.buf
        while True:
            start = buf.find(0x55)
            if start < 0:
                buf.clear()
                break
            del buf[:start]
            if len(buf) < 4:
                break
            if crc8(buf[:3]) != buf[3]:
                self.bad += 1
                del buf[:1]
                continue
            length = buf[1] | (buf[2] & 0x03) << 8
            if length < MIN_LEN:
                self.bad += 1
                del buf[:1]
                continue
            if len(buf) < length:
                break
            raw = bytes(buf[:length])
            if crc16(raw[:-2]) != struct.unpack_from("<H", raw, length - 2)[0]:
                self.bad += 1
                del buf[:1]
                continue
            del buf[:length]
            src, dst, seq, attr, cmdset, cmd = struct.unpack_from("<BBHBBB", raw, 4)
            frames.append(Frame(src, dst, seq, attr, cmdset, cmd, raw[HEADER_LEN:-2]))
        return frames


def stick_request(seq):
    """Ask the RC for its stick positions. The reply comes from RC_RADIO."""
    return build(HOST, RC, seq, ATTR_REQUEST, CMDSET_RC, CMD_RC_STICKS)


def is_stick_reply(f):
    return f.is_reply and f.cmdset == CMDSET_RC and f.cmd == CMD_RC_STICKS


def decode_sticks(payload):
    """Stick reply payload -> list of raw channel values (364..1684).

    Layout: 1 status byte, then one [flag, lo, hi] group per channel.
    Channel meaning (RC-N1 layout, partly verified, see ESP32_BT_BRIDGE.md):
    0 right X, 1 right Y, 2 left Y, 3 left X, 4 camera wheel, 5-7 unknown.
    """
    return [payload[i + 1] | payload[i + 2] << 8 for i in range(1, len(payload) - 2, 3)]


def version_request(dst, seq):
    return build(HOST, dst, seq, ATTR_REQUEST, CMDSET_GENERAL, CMD_GET_VERSION)


def decode_version(payload):
    """Get-version reply -> (hardware string, firmware version string).

    Best guess at the usual DUML layout: status byte, 16-byte hardware
    name, then 4 bytes of firmware version, least significant first.
    Anything that doesn't fit comes back as hex.
    """
    if len(payload) < 17:
        return payload.hex(" "), ""
    hw = payload[1:17].split(b"\0", 1)[0].decode("ascii", "replace").strip()
    fw = ""
    if len(payload) >= 21:
        a, b, c, d = payload[17:21]
        fw = f"{d:02d}.{c:02d}.{b:02d}.{a:02d}"
    return hw, fw
