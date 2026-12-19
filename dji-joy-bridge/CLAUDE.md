# dji-joy-bridge

ESP32/ESP-IDF firmware that turns a DJI RC-N2 remote into a BLE HID
gamepad for Liftoff on macOS. A Mac script reads the sticks over USB
(DJI DUML) and forwards them to the ESP32 over serial. Design, verified
protocol facts and the plan are in `ESP32_BT_BRIDGE.md`.

- Forked from `../dcc` with everything DCC-related (decoder, LEDs,
  semafor, BLE sniffer link, web page) stripped. Only the console/CLI,
  the heartbeat task and the `app_main` skeleton remain.
- Board: **ESP32-C3 Super Mini** (`IDF_TARGET=esp32c3`, console over
  native USB-Serial/JTAG at `/dev/cu.usbmodem*`, LED GPIO8 active-low,
  BOOT GPIO9).
- Build in Docker (`make build`). Flash and monitor natively (`make flash`,
  `make monitor`).
- One `.c/.h` per module: `xxx_init()`, `xxx_task()`,
  `xxx_register_cli_commands()`. `main.c` only orchestrates.
