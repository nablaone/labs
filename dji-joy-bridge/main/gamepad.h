#pragma once

#include <stdbool.h>
#include <stdint.h>

/*
 * BLE HID gamepad ("DJI Bridge"): a HID-over-GATT (HOGP) peripheral on
 * NimBLE that the Mac pairs with like any Bluetooth game controller.
 *
 * Report layout (report ID 1, 11 bytes, see the report map in gamepad.c):
 *
 *   byte 0      buttons 1..8, one bit each (none wired yet)
 *   bytes 1-10  5 axes, int16 little-endian, -32767..32767, centre 0:
 *               X, Y, Z, Rz, Slider
 *
 * The mapping of remote channels to these axes is the Mac script's
 * business; the firmware just reports what it's given.
 */

#define GAMEPAD_AXES     5
#define GAMEPAD_AXIS_MAX 32767

/* NVS, NimBLE host, GATT services, bonding. Starts advertising once the
 * BLE stack is up. */
void gamepad_init(void);

/* Sets all axes (clamped to +-GAMEPAD_AXIS_MAX). Sends a report if
 * anything changed and the host is listening. Safe from any task. */
void gamepad_set_axes(const int16_t axes[GAMEPAD_AXES]);

/* Sets the 8 buttons (bit 0 = button 1). Same rules as gamepad_set_axes(). */
void gamepad_set_buttons(uint8_t buttons);

/* Test pattern: while on, gamepad_task moves every axis through its full
 * range (slow sine waves, each axis at its own speed) so pairing alone
 * shows whether the Mac sees a working gamepad. On at boot. */
void gamepad_set_sweep(bool on);

/* Runs the test pattern at 50 Hz while it's on. */
void gamepad_task(void *arg);

void gamepad_register_cli_commands(void);
