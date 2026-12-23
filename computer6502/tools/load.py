#!/usr/bin/env python3
"""Send a program image to the computer's boot ROM and start it.
usage: load.py PORT image.bin [--watch SECONDS]        (protocol: boot/boot.s)
--watch: for test programs. Shows the output for that long, or until a line
starts with FAIL. Succeeds if there was a PASS and no FAIL."""
import binascii, os, select, subprocess, sys, termios, time

ACK, NAK = 0x06, 0x15
port, path = sys.argv[1:3]
image = open(path, 'rb').read()

# Two programs on one port each get only a part of the bytes.
r = subprocess.run(['lsof', '-t', port, port.replace('/cu.', '/tty.')], capture_output=True, text=True)
if r.stdout.split():
    sys.exit(f'{port} is in use (process {" ".join(r.stdout.split())}): close the terminal first')

fd = os.open(port, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
a = termios.tcgetattr(fd)
a[0] = a[1] = a[3] = 0
a[2] = termios.CS8 | termios.CREAD | termios.CLOCAL
a[4] = a[5] = termios.B115200
termios.tcsetattr(fd, termios.TCSANOW, a)

def read(timeout):
    return os.read(fd, 4096) if select.select([fd], [], [], timeout)[0] else b''

def write(b):
    while b:
        select.select([], [fd], [])
        b = b[os.write(fd, b):]

def frame(kind, addr=0, data=b''):
    body = kind + addr.to_bytes(2, 'little') + bytes([len(data) & 0xFF]) + data
    return b'\xA5\x5A' + body + binascii.crc_hqx(body, 0xFFFF).to_bytes(2, 'little')

def answer(timeout):
    """The next ACK or NAK; other bytes are text. None: nothing came."""
    end = time.time() + timeout
    while time.time() < end:
        for c in read(0.02):
            if c in (ACK, NAK):
                return c
    return None

def ask(f, what, tries=5):
    for _ in range(tries):
        if answer_to(f) == ACK:
            return
    sys.exit(f'\nno success with {what}')

def answer_to(f):
    termios.tcflush(fd, termios.TCIFLUSH)
    write(f)
    return answer(2)

# Into the boot ROM: ask the running shell to reboot, then ping. If the shell
# doesn't listen, S1 on the board does the same.
write(b'\rreboot\r')
time.sleep(0.2)
start, told = time.time(), False
while True:
    write(frame(b'P'))
    if answer(0.1) == ACK:
        break
    if time.time() - start > 3 and not told:
        print('no answer: press S1 on the board', flush=True)
        told = True
    if time.time() - start > 30:
        sys.exit('no boot ROM on ' + port)
while answer(0.15) is not None:                 # answers to earlier pings
    pass

start = time.time()
for i in range(0, len(image), 256):
    ask(frame(b'W', 0x200 + i, image[i:i + 256]), f'the block at ${0x200 + i:04X}')
    print(f'\r{min(i + 256, len(image))} of {len(image)} bytes', end='', flush=True)
print(f', {time.time() - start:.1f} s')
write(frame(b'G'))
out, end = b'', time.time() + 1.5
while time.time() < end:
    out += read(0.05)
if ACK not in out:
    sys.exit('the boot ROM refused the image: ' + repr(out))
out = out[out.index(ACK) + 1:]
if '--watch' not in sys.argv:
    print(out.decode('latin1').replace('\r', '').strip())
    sys.exit()

end = time.time() + float(sys.argv[sys.argv.index('--watch') + 1])
shown = 0
while time.time() < end and b'\nFAIL:' not in out:
    text = out.decode('latin1').replace('\r', '')
    print(text[shown:], end='', flush=True)
    shown = len(text)
    out += read(0.1)
print(out.decode('latin1').replace('\r', '')[shown:])
passes, fails = out.count(b'\nPASS'), out.count(b'\nFAIL')
print(f'{passes} passes, {fails} failures')
sys.exit(fails > 0 or passes == 0)
