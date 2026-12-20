"""The RC-N2 remote: find its DUML port and poll the sticks.

The RC-N2 exposes two CDC-ACM ports; only one answers DUML (the doc saw
the ...3 one active, ...5 silent, and the numbers change on reconnect),
so each is tried with a stick request and the one that replies wins.
"""

import select
import time

import duml
from serialport import VID_REMOTE, Port, find_ports


class Remote:
    def __init__(self, port):
        self.port = port
        self.parser = duml.Parser()
        self.seq = 0

    @classmethod
    def open(cls, timeout=0.5):
        """Opens the first remote port that answers a stick request, or
        returns None if there's no remote (or none answers)."""
        for path in find_ports(VID_REMOTE):
            try:
                port = Port(path)
            except OSError:
                continue
            r = cls(port)
            try:
                if r.read_sticks(timeout) is not None:
                    return r
            except OSError:
                pass
            port.close()
        return None

    @property
    def path(self):
        return self.port.path

    def fileno(self):
        return self.port.fileno()

    def request(self):
        self.seq = (self.seq + 1) & 0xFFFF
        self.port.write(duml.stick_request(self.seq))

    def poll(self):
        """Every stick reply received since the last call, as channel lists."""
        out = []
        for f in self.parser.feed(self.port.read()):
            if duml.is_stick_reply(f):
                out.append(duml.decode_sticks(f.payload))
        return out

    def read_sticks(self, timeout=0.2):
        """One request, wait for its reply. None on timeout."""
        self.request()
        end = time.monotonic() + timeout
        while time.monotonic() < end:
            select.select([self.port], [], [], max(0, end - time.monotonic()))
            replies = self.poll()
            if replies:
                return replies[-1]
        return None

    def close(self):
        self.port.close()
