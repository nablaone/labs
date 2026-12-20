# joy-bridge: RC-N2 remote → ESP32 Bluetooth Gamepad (for Liftoff on macOS)

## Goal

Use the RC-N2 remote (model **RC151**) as a joystick in **Liftoff** on macOS.

## Problem

- The RC-N2 does **not** show up as a USB joystick (HID). Over USB it only exposes
  CDC-ACM serial ports and vendor-specific interfaces, so Liftoff can't see it.
  Liftoff officially supports only a few specific controllers, and this isn't one of them.
- A software-only bridge on macOS isn't possible: creating a virtual HID joystick
  (`IOHIDUserDeviceCreateWithProperties`) requires the Apple-granted entitlement
  `com.apple.developer.hid.virtual.device`.
  - Without it, the call returns NULL.
  - With an ad-hoc signed entitlement, AMFI kills the process (exit 137).
- A **real hardware** joystick needs no entitlement. An ESP32 acting as a
  Bluetooth gamepad gets around the block.

## Architecture

```
RC-N2 remote ──USB──▶ Mac script ──USB serial──▶ ESP32 ──BLE HID gamepad──▶ Mac ──▶ Liftoff
```

- **Mac script (Python)** polls the remote for stick positions over its serial port
  and forwards them to the ESP32.
- **ESP32 firmware** presents itself as a Bluetooth LE HID gamepad ("Joy Bridge") and
  reports the received axis values.
- Works with any ESP32 that has BLE: classic ESP32, S3, C3, C6 (not S2).
- A classic ESP32 can't read the remote directly (no USB host), which is why the Mac
  does the reading.

## What's known about the remote (verified)

| Item | Value |
|---|---|
| USB VID / PID | `0x2ca3` / `0x1020`, product "C5" |
| USB interfaces | 2× vendor (class 255, subclass 67, "HS/SS-Data Channel"), 2× CDC-ACM |
| Serial ports | `/dev/cu.usbmodemXXX3` (active), `/dev/cu.usbmodemXXX5` (silent). The number changes on reconnect |
| Protocol | DUML. Frames start with `0x55` |
| Unsolicited traffic | ~1 Hz status frame, cmdset `0x06`, cmd `0x1e`, src `0x06` → dst `0x0a` |
| Responders | `0x06` (RC main, "rc151"), `0x0e` (RC radio module, "rc151b rc ver.a"). No drone linked |

### DUML frame format

```
0x55 | len_lo | (len_hi & 0x03) | 0x04 (version<<2) | crc8(header[0:3])
src | dst | seq_lo | seq_hi | attr | cmdset | cmd | payload... | crc16_lo | crc16_hi
```

- `crc8`: reflected poly `0x8C`, init `0x77`, computed over the first 3 bytes.
- `crc16`: reflected poly `0x8408`, init `0x3692`, computed over everything before the crc16.
- Both checked against captured frames.
- Host address: `0x0a` (PC). Remote: `0x06`.

### Stick request

- **Request:** `src 0x0a → dst 0x06`, attr `0x40`, cmdset `0x06`, cmd `0x01`, empty payload.
- **Reply:** comes from `0x0e` with attr `0x80`.
- **Payload layout:** 1 status byte, then 3-byte groups `[flag, lo, hi]`. The value is
  little-endian `lo | hi<<8`.
- **Range:** `364 … 1024 (centre) … 1684`, i.e. ±660.

| Channel | Meaning | Status |
|---|---|---|
| 0 | Right stick X, right = higher | ✅ verified (calibrate.py, 2026-12-20) |
| 1 | Right stick Y, up = higher | ✅ verified |
| 2 | Left stick Y, up = higher | ✅ verified |
| 3 | Left stick X, right = higher | ✅ verified |
| 4 | Camera wheel, right = higher | ✅ verified |
| 5–7 | unknown (stayed at 1024) | — |

All channels move independently through the full 364…1684 range.

Polling at ~20 Hz worked at first; 100 Hz (pipelined) works too, see step 3.

The Mac-side tools are in `mac/` (`duml.py`, `sticks.py`, `scan.py`, `bridge.py`).
They were rewritten from the notes above; the earlier prototypes were lost with
their scratchpad.

## Plan

1. ✅ **Verify channels:** done with `mac/calibrate.py` (2026-12-20). The RC-N1 layout
   holds and nothing is inverted (table above). Saved in `mac/axis_map.json`.
2. **ESP32 firmware** (ESP-IDF on an ESP32-C3 Super Mini, forked from `../dcc`;
   the skeleton is in `main/`):
   - ✅ BLE HID gamepad module on NimBLE (`main/gamepad.c`: HID-over-GATT with HID,
     battery and device-info services, bonding). Device name "Joy Bridge",
     5 axes (X, Y, Z, Rz, Slider) plus 8 unused buttons. Verified 2026-12-20: the Mac
     pairs (Just Works, bonded) and registers a HID Game Pad over BLE. It chose a
     15 ms connection interval; the sweep test pattern streamed with no lost reports.
   - ✅ Serial receiver (`main/serial_link.c`, format in `main/serial_link.h`): frame
     `0xAA 0x55 | 5× int16 LE | xor of the 10 value bytes`, on the same USB-Serial/JTAG
     port as the console. The console hands raw bytes to the parser first; Enter only
     opens the CLI while no frames are flowing. Report only on change; axes re-centre
     after 200 ms without a frame. Verified 2026-12-20 with a test sender: 300/300
     frames at 100 Hz, bad-xor frame dropped, CR/LF bytes in values and stray junk
     didn't open the CLI, failsafe centred the axes.
3. **Mac bridge script** (`mac/bridge.py`):
   - ✅ Auto-detects the remote's port (VID `0x2ca3`, the one of its two ports that answers)
     and the ESP32 port (VID `0x303a`).
   - ✅ Polls at 100 Hz, pipelined (up to 4 requests in flight), maps 364–1684 to
     ±32767 through `AXIS_MAP`, forwards each reading, reconnects if either drops.
   - Verified 2026-12-20 with the real remote: auto-detect picks `...3` of its two
     ports, CRC16 checks out on live frames, and the remote answers 100 Hz
     pipelined requests (100 replies/s, no CRC errors), all forwarded to the ESP32.
4. **Pair** "Joy Bridge" in macOS Bluetooth settings.
5. **Liftoff:** Settings → Controls → select the device → run the calibration wizard.
   Assign throttle, yaw, pitch and roll.

## Tooling

- `esptool` is installed (Homebrew).
- ESP-IDF builds run in Docker (`make build`), as in `../dcc`. Nothing else to install.

## Caveats

- **Latency:** BLE adds ~10–20 ms. Fine for learning, and possibly noticeable in fast racing.
- **Reliability:** macOS can be fussy with generic BLE gamepads (sleep, re-pairing). Re-pairing usually fixes it.
- **Mac script must run** while playing, with the remote plugged in.
- **Charging:** the remote may draw charging current over USB.
- **Verify first:** Liftoff picking up a generic BLE HID gamepad on macOS is expected
  but unconfirmed. Test it with a minimal firmware first.

## Alternatives considered

| Option | Verdict |
|---|---|
| macOS virtual HID (software only) | ❌ Blocked by the entitlement requirement |
| ESP32-S2/S3 as **USB** joystick, Mac script feeding it | ✅ Better latency. Use this if an S2/S3 is available |
| ESP32-S3 as USB host to the remote + BLE gamepad (no Mac script) | ✅ Standalone, but more work |
| RP2040 / RP2350 with PIO USB host (Adafruit Feather RP2040 USB Host, Waveshare RP2350-USB-A) | ✅ Standalone USB→USB. Best hardware option |
| EdgeTX radio (e.g. RadioMaster Pocket) | ✅ Native USB joystick, zero work |
| Xbox / PlayStation gamepad | ✅ Works natively. Throttle springs back to centre |
