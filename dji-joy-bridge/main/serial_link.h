#pragma once

#include <stdbool.h>
#include <stdint.h>

/*
 * Stick frames from the Mac script (bridge.py), on the same USB port as
 * the console (the C3's USB-Serial/JTAG, a CDC-ACM device on the Mac).
 *
 * Frame, 13 bytes:
 *
 *   0xAA 0x55 | 5 x int16 little-endian | xor
 *
 *   - the 5 values are the gamepad axes in order X, Y, Z, Rz, Slider,
 *     already scaled to -32767..32767 (centre 0) by the Mac script
 *   - xor = XOR of the 10 value bytes (not the 0xAA 0x55 header)
 *
 * No baud rate: USB CDC runs at USB speed, whatever the port setting.
 * 100 frames/s is 1.3 kB/s. Anything the board prints (logs) comes back
 * on the same port; the Mac script should just ignore it.
 *
 * Behaviour:
 *   - every valid frame goes straight to gamepad_set_axes()
 *   - the first valid frame switches the sweep test pattern off
 *   - no valid frame for SERIAL_LINK_FAILSAFE_MS -> axes re-centred
 *   - while frames are flowing, Enter doesn't open the CLI (a payload
 *     byte could be 0x0D); stop the Mac script first
 */

#define SERIAL_LINK_FRAME_LEN   13
#define SERIAL_LINK_FAILSAFE_MS 200

void serial_link_init(void);

/* Console RX hook: offered every byte read while the CLI is closed.
 * Returns true if the byte belonged to the link (frame, or junk while
 * the link is active), false to let the console treat it as typing. */
bool serial_link_rx_byte(uint8_t b);

/* Failsafe watchdog and frame-rate meter, 50 Hz. */
void serial_link_task(void *arg);

void serial_link_register_cli_commands(void);
