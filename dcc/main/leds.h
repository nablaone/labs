#pragma once
#include <stdbool.h>
#include <stdint.h>

/*
 * Addressable LED chain (5 mm through-hole WS2812D-F5 / PL9823) on
 * LEDS_GPIO -- for now just a wiring test driven from the CLI and the
 * web page; later these become turnout position indicators.
 *
 * How the chain is addressed: there are no addresses on the wire. The
 * ESP sends one 24-bit colour per LED back to back on DIN; each LED
 * keeps the first 24 bits it sees and passes everything after that on
 * through DOUT. So the first colour lands in the LED nearest the ESP
 * (index 0), the second in the next one, and so on. A pause of
 * >= 280 us with the line low ("reset"/latch) makes every LED show
 * what it just received. Sending more colours than there are LEDs is
 * harmless -- the surplus falls off the end of the chain -- so
 * LEDS_COUNT only needs to be >= the real chain length.
 *
 * Bit timing (each bit is a high pulse followed by a low gap, the
 * *length of the high part* encodes the value -- same idea as DCC's
 * half-bit lengths, just 50x faster):
 *   "0"  0.4 us high, 0.9 us low
 *   "1"  0.9 us high, 0.4 us low
 * The ESP32-C3's RMT peripheral generates this in hardware from a
 * buffer of bytes, so the CPU never has to bit-bang sub-microsecond
 * pulses (an interrupt in the middle would corrupt the frame).
 *
 * Each LED has a colour and an on/off flag; "off" keeps the colour so
 * "on" brings it back. A global brightness (0-255) scales everything
 * at send time -- these LEDs are blinding at full power, and it keeps
 * current draw low (~60 mA per LED at full white).
 *
 * An LED can also blink. The LEDs have no blink feature of their own
 * (they just show the last colour sent), so a timer here re-sends the
 * frame every LEDS_BLINK_HALF_MS with blinking LEDs alternately lit and
 * dark. All blinking LEDs share that one timer, so they flash in step
 * -- which is what a real signal head does too (see semafor.h).
 */

typedef struct {
	bool on;
	bool blink;     /* only matters while on */
	uint8_t r, g, b;
} led_state_t;

/* Blink half period: lit for this long, then dark for this long, i.e.
 * 1 Hz. PKP's operating rules (Ie-1) only say "migające" (flashing);
 * the rate is a technical-standard detail, and ~1 Hz is what PKP
 * signals look like in practice. */
#define LEDS_BLINK_HALF_MS 500

/* Index meaning "every LED" for leds_set_on()/leds_set_color(). */
#define LEDS_ALL 0xff

/* RMT channel + bytes encoder on LEDS_GPIO, then sends all-off (some
 * LEDs power up showing random colours). */
void leds_init(void);

/* Each setter updates the chain immediately and calls the change
 * callback. Return false on a bad index. */
bool leds_set_on(uint8_t index, bool on);
bool leds_set_color(uint8_t index, uint8_t r, uint8_t g, uint8_t b); /* also turns it on, steady */
bool leds_set_blink(uint8_t index, bool blink);
void leds_set_brightness(uint8_t brightness);

/* Sets LEDs 0..n-1 from states[] in one go: one frame on the wire and
 * one change callback, so a multi-LED pattern (a signal aspect) appears
 * at once instead of LED by LED. Restarts the blink phase in its lit
 * half, so a new flashing aspect shows up immediately. */
void leds_set_states(const led_state_t *states, uint8_t n);

/* Snapshot of the current state. */
uint8_t leds_count(void);
uint8_t leds_brightness(void);
led_state_t leds_get(uint8_t index);

/* Called (from whichever task made the change) after every update --
 * ble_link uses it to notify the web page so it follows CLI changes. */
void leds_set_change_cb(void (*cb)(void));

/* Registers the "led" CLI command. */
void leds_register_cli_commands(void);
