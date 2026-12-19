# dji-joy-bridge

Use a DJI RC-N2 remote as a joystick in Liftoff on macOS:

```
DJI RC-N2 ──USB──▶ Mac script ──USB serial──▶ ESP32 ──BLE HID gamepad──▶ Mac ──▶ Liftoff
```

Why it has to be hardware, what's known about the remote's protocol, and
the plan: [ESP32_BT_BRIDGE.md](ESP32_BT_BRIDGE.md).

Firmware for an **ESP32-C3 Super Mini** in plain ESP-IDF (FreeRTOS).
Started as a stripped copy of [`../dcc`](../dcc): the console, heartbeat
task and Docker build came over, nothing DCC-specific did. So far it
advertises as the BLE gamepad "DJI Bridge" and takes stick frames from
the Mac over USB serial; until the first frame arrives it sweeps its
axes with a test pattern. `mac/bridge.py` reads the remote and feeds it.

## Mac scripts (`mac/`)

Python 3, standard library only (nothing to install). Devices are found
by USB vendor ID (DJI `0x2ca3`, Espressif `0x303a`), so port numbers
don't matter.

```sh
make bridge                       # = python3 mac/bridge.py: remote -> ESP32, run while playing
python3 mac/bridge.py --demo      # no remote: sine waves through the ESP32 path
python3 mac/calibrate.py          # step by step: which channel is which control -> mac/axis_map.json
python3 mac/sticks.py             # live channel view with min/max
python3 mac/scan.py               # version query on every DUML address
```

- `duml.py`: DUML CRCs, frame build, streaming parser, stick and version
  decoding. The protocol notes are in [ESP32_BT_BRIDGE.md](ESP32_BT_BRIDGE.md).
- `serialport.py`: raw serial port, port lookup by vendor ID via `ioreg`.
- `remote.py`: finds the DUML port of the remote (of its two, the one
  that answers) and polls the sticks.
- `bridge.py`: polls at 100 Hz with up to 4 requests in flight (so the
  rate isn't capped by the USB round trip), maps channels to axes
  (`mac/axis_map.json` from `calibrate.py` if present, else `AXIS_MAP` at
  the top) and sends each reading to the ESP32.
  Reconnects if either device is unplugged. `-v` shows the ESP32's logs.

`bridge.py` holds the ESP32's port, so stop it before `make monitor`.

## Serial frames from the Mac

Same USB port as the console. 13 bytes per frame:
`0xAA 0x55 | 5× int16 LE (X, Y, Z, Rz, Slider; -32767..32767) | xor of
the 10 value bytes`. No baud rate (USB CDC). The format is documented in
`main/serial_link.h`. With no frame for 200 ms the axes go back to centre.
While frames are flowing, Enter doesn't open the CLI (a value byte can
be 0x0D), so stop the Mac script before using the CLI.

## Pairing

Pair **DJI Bridge** in System Settings → Bluetooth (Just Works, no PIN).
The board keeps the bond in NVS, so the Mac reconnects by itself after a
reset. While the test pattern runs, all five axes swing slowly through
their full range, each at its own speed (4–8 s), so any controller
tester shows whether the Mac sees it. If pairing gets stuck, run
`pad unpair` and remove the device on the Mac too.

## Build / flash / monitor

Builds run in Docker (official `espressif/idf` image, see `Dockerfile`).
Flashing and the serial monitor run natively on the host, over the
board's USB-C port (the C3's built-in USB-Serial/JTAG).

```sh
make build              # docker build + idf.py build
make flash              # esptool over USB-serial (PORT auto-detected)
make monitor            # minicom, Ctrl-A X to quit
make shell              # interactive shell in the IDF container
```

Override the port with `PORT=/dev/cu.usbmodemXXXX`. With the remote
plugged in too, auto-detection may pick the remote's port, so pass
`PORT` explicitly. If flashing fails to connect, hold BOOT while
plugging in.

## CLI

Logs flow normally. Press **Enter** to switch to the `djb>` prompt (logs
are silenced while you're in it), and type `exit` to leave. Built-in
commands: `help`, `version`, `exit`, plus:

- `pad`: gamepad state (advertising / encrypted / streaming), connection
  interval chosen by the Mac, bonded hosts, current axes, report counters.
- `pad sweep [on|off]`: the test pattern, on at boot.
- `pad set <x> <y> <z> <rz> <slider>`: set axes by hand, -32767..32767
  (stops the sweep). `pad center` sets them all to 0.
- `pad btn <mask>`: the 8 buttons, bit 0 = button 1.
- `pad unpair`: forget all bonded hosts.
- `link [clear]`: serial frames: receiving / failsafe, frame rate, last
  axes received, counters (frames, bad xor, sync lost, junk, failsafes).

## Layout (`main/`)

- `main.c`: orchestration only. Init modules, register CLI commands,
  create tasks.
- `console.c/.h`: USB-Serial/JTAG driver + esp_console/linenoise REPL,
  run as `console_task`. While the CLI is closed it reads raw bytes and
  offers each to an rx hook first, so a binary protocol shares the port.
- `heartbeat_task.c/.h`: toggles the onboard LED (GPIO8) every 500 ms.
  The template for new task modules.
- `gamepad.c/.h`: BLE HID gamepad, HID over GATT on NimBLE: HID,
  Device Information and Battery services, a report map with 8 buttons
  and 5 signed 16-bit axes (X, Y, Z, Rz, Slider), encrypted and bonded
  link. `gamepad_set_axes()` notifies the Mac only when a value changes.
  `gamepad_task` runs the test pattern. Provides the `pad` CLI command.
- `serial_link.c/.h`: the rx hook. Byte-wise parser for the frames
  above, feeding `gamepad_set_axes()`, plus `serial_link_task`
  (200 ms failsafe, frame-rate meter). Provides the `link` CLI command.
- `node_config.h`: pins and `FIRMWARE_VERSION`.
