#pragma once
#include <stdbool.h>

/*
 * PKP light signal ("semafor świetlny") on the 4-LED chain -- a test
 * signal for the layout. The aspects and their meanings are from the
 * PKP signalling rules (Ie-1; checked against PKM-03, which quotes the
 * same signals), see ../docs/semafor.md.
 *
 * A real PKP main signal head has up to five lamps plus a light strip,
 * top to bottom: green, upper orange, red, lower orange, white (Sz),
 * with the horizontal strip below the lower orange. Our LEDs are RGB,
 * so four are enough for every aspect:
 *
 *   SEM_LED_TOP     upper light, green OR orange. A real head has two
 *                   lamps here, but no aspect lights both at once.
 *   SEM_LED_RED     red.
 *   SEM_LED_LOWER   lower orange.
 *   SEM_LED_BOTTOM  the light strip (green = 100 km/h, orange = 60 km/h)
 *                   OR the white Sz lamp -- again never needed together:
 *                   the strip only comes with a proceed aspect, Sz only
 *                   with S1 "Stop".
 *
 * Flashing ("migające") uses the LED driver's shared 1 Hz blink, so all
 * flashing lamps are in step.
 *
 * Aspects are numbered in table order (S1, S2, ... S13a, Sz, off); the
 * number is what the BLE "aspect" command and the web page use.
 */

/* Number of aspects, and their short names ("S1", "S10a", "Sz", "off"). */
int semafor_count(void);
const char *semafor_name(int aspect);
const char *semafor_meaning(int aspect);

/* Aspect number for a name, case-insensitive; -1 if unknown. */
int semafor_find(const char *name);

/* Shows an aspect on the LEDs. Other LEDs of the chain (beyond the four
 * lamps) are left as they are. Returns false on a bad number. */
bool semafor_set(int aspect);

/* The aspect the LEDs currently show, worked out from the LED state, or
 * -1 if they show something else (e.g. after a manual "led 0 blue").
 * Deriving it instead of remembering it means manual LED changes can
 * never leave a stale "current aspect" behind. */
int semafor_current(void);

/* "led sem ..." -- argv[0] is "sem". Called from the led command. */
int semafor_cli(int argc, char **argv);
