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
advertises as the BLE gamepad "DJI Bridge" and sweeps its axes with a
test pattern. The serial receiver from the Mac is next.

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

## Layout (`main/`)

- `main.c`: orchestration only. Init modules, register CLI commands,
  create tasks.
- `console.c/.h`: USB-Serial/JTAG driver + esp_console/linenoise REPL,
  run as `console_task`.
- `heartbeat_task.c/.h`: toggles the onboard LED (GPIO8) every 500 ms.
  The template for new task modules.
- `gamepad.c/.h`: BLE HID gamepad, HID over GATT on NimBLE: HID,
  Device Information and Battery services, a report map with 8 buttons
  and 5 signed 16-bit axes (X, Y, Z, Rz, Slider), encrypted and bonded
  link. `gamepad_set_axes()` notifies the Mac only when a value changes.
  `gamepad_task` runs the test pattern. Provides the `pad` CLI command.
- `node_config.h`: pins and `FIRMWARE_VERSION`.
