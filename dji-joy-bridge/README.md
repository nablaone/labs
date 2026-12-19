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
boots, blinks and has a CLI. The serial receiver and the HID gamepad
are next.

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
are silenced while you're in it), and type `exit` to leave. Commands:
`help`, `version`, `exit`.

## Layout (`main/`)

- `main.c`: orchestration only. Init modules, register CLI commands,
  create tasks.
- `console.c/.h`: USB-Serial/JTAG driver + esp_console/linenoise REPL,
  run as `console_task`.
- `heartbeat_task.c/.h`: toggles the onboard LED (GPIO8) every 500 ms.
  The template for new task modules.
- `node_config.h`: pins and `FIRMWARE_VERSION`.
