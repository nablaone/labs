"""Raw serial ports and finding them by USB vendor ID, standard library only.

Both devices here are USB CDC-ACM (no UART bridge chip), so the baud rate
is ignored: data moves at USB speed. What matters is raw mode, so the tty
layer doesn't translate CR/LF or treat 0x03 as Ctrl-C in binary data.
"""

import os
import re
import select
import subprocess
import termios

VID_REMOTE = 0x2CA3  # the RC-N2 remote
VID_ESPRESSIF = 0x303A


def find_ports(vid):
    """Callout devices (/dev/cu.*) of every USB device with this vendor ID.

    Reads the IOKit registry with ioreg: each IOUSBHostDevice node is
    followed by its properties (idVendor) and, further down its subtree,
    the serial ports macOS created for it (IOCalloutDevice). Nodes are
    nested by indentation, so a port belongs to the nearest device above
    it that's indented less (this keeps devices behind a hub apart).
    """
    out = subprocess.run(["ioreg", "-r", "-c", "IOUSBHostDevice", "-l", "-w0"],
                         capture_output=True, text=True).stdout
    stack = []  # [indent, vendor id] per open IOUSBHostDevice node
    ports = []
    for line in out.splitlines():
        m = re.search(r"-o .*<class IOUSBHostDevice", line)
        if m:
            depth = m.start()
            while stack and stack[-1][0] >= depth:
                stack.pop()
            stack.append([depth, None])
            continue
        m = re.search(r'"idVendor" = (\d+)', line)
        if m and stack and stack[-1][1] is None:
            stack[-1][1] = int(m.group(1))
            continue
        m = re.search(r'"IOCalloutDevice" = "([^"]+)"', line)
        if m:
            depth = m.start()
            owner = next((v for d, v in reversed(stack) if d < depth), None)
            if owner == vid:
                ports.append(m.group(1))
    return sorted(set(ports))


class Port:
    """A raw, non-blocking serial port."""

    def __init__(self, path):
        self.path = path
        self.fd = os.open(path, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
        a = termios.tcgetattr(self.fd)
        a[0] = 0                                   # iflag: no CR/LF mapping, no XON/XOFF
        a[1] = 0                                   # oflag: no output processing
        a[2] = termios.CS8 | termios.CREAD | termios.CLOCAL
        a[3] = 0                                   # lflag: no echo, no canonical, no signals
        a[4] = a[5] = termios.B115200              # ignored by CDC-ACM
        a[6][termios.VMIN] = 0
        a[6][termios.VTIME] = 0
        termios.tcsetattr(self.fd, termios.TCSANOW, a)
        termios.tcflush(self.fd, termios.TCIOFLUSH)

    def fileno(self):
        return self.fd

    def write(self, data):
        """Writes everything, or raises OSError if the device is gone."""
        view = memoryview(data)
        while view:
            try:
                n = os.write(self.fd, view)
                view = view[n:]
            except BlockingIOError:
                select.select([], [self.fd], [], 0.05)

    def read(self):
        """Whatever is waiting, b"" if nothing. OSError if the device is gone."""
        try:
            data = os.read(self.fd, 4096)
        except BlockingIOError:
            return b""
        if data == b"" and not os.path.exists(self.path):
            raise OSError(f"{self.path} disappeared")
        return data

    def close(self):
        try:
            os.close(self.fd)
        except OSError:
            pass
