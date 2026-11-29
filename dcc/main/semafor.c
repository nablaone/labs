#include <stdio.h>
#include <string.h>
#include <strings.h>

#include "freertos/FreeRTOS.h"
#include "freertos/task.h"

#include "node_config.h"
#include "leds.h"
#include "semafor.h"

/* Lamp colours. Orange is far more red than green: WS2812 green is very
 * bright, so an "even" mix looks yellow. White is a little warm, closer
 * to the "matowobiałe" (frosted white) of the real lamp. */
typedef enum { C_OFF, C_RED, C_GREEN, C_ORANGE, C_WHITE } colour_t;

static const uint8_t rgb[][3] = {
	[C_OFF]    = {   0,   0,   0 },
	[C_RED]    = { 255,   0,   0 },
	[C_GREEN]  = {   0, 255,   0 },
	[C_ORANGE] = { 255,  60,   0 },
	[C_WHITE]  = { 255, 220, 160 },
};

typedef struct {
	uint8_t colour;   /* colour_t */
	bool blink;
} lamp_t;

typedef struct {
	const char *name;
	lamp_t top, red, lower, bottom;   /* see semafor.h for the positions */
	const char *meaning;
} aspect_t;

/* Shorthand for the table. "m" = migające (flashing), as in Ie-1. */
#define __  { C_OFF, false }
#define G   { C_GREEN, false }
#define Gm  { C_GREEN, true }
#define O   { C_ORANGE, false }
#define Om  { C_ORANGE, true }
#define R   { C_RED, false }
#define Wm  { C_WHITE, true }

/*
 * The PKP aspects. Reading the table: speed "now" is set by the lower
 * light (none = line speed, lower orange = 40, + orange strip = 60,
 * + green strip = 100), and the upper light announces the NEXT signal
 * (green = line speed, green flashing = 100, orange flashing = 40/60,
 * orange = Stop). The upper and lower halves combine freely -- that's
 * why there are 4 x 4 aspects plus S1, Sz and dark.
 *
 * Vmax = the line speed allowed for this train.
 */
static const aspect_t aspects[] = {
	/* name    top  red  lower bottom */
	{ "S1",   __,  R,   __,  __, "Stop" },
	{ "S2",   G,   __,  __,  __, "Vmax; next signal: Vmax" },
	{ "S3",   Gm,  __,  __,  __, "Vmax; next signal: max 100 km/h (or two block sections clear)" },
	{ "S4",   Om,  __,  __,  __, "Vmax; next signal: 40 or 60 km/h" },
	{ "S5",   O,   __,  __,  __, "Vmax; next signal: Stop" },
	{ "S6",   G,   __,  O,   G,  "100 km/h; next signal: Vmax" },
	{ "S7",   Gm,  __,  O,   G,  "100 km/h; next signal: 100 km/h" },
	{ "S8",   Om,  __,  O,   G,  "100 km/h; next signal: 40 or 60 km/h" },
	{ "S9",   O,   __,  O,   G,  "100 km/h; next signal: Stop" },
	{ "S10",  G,   __,  O,   __, "40 km/h; next signal: Vmax" },
	{ "S10a", G,   __,  O,   O,  "60 km/h; next signal: Vmax" },
	{ "S11",  Gm,  __,  O,   __, "40 km/h; next signal: 100 km/h" },
	{ "S11a", Gm,  __,  O,   O,  "60 km/h; next signal: 100 km/h" },
	{ "S12",  Om,  __,  O,   __, "40 km/h; next signal: 40 or 60 km/h" },
	{ "S12a", Om,  __,  O,   O,  "60 km/h; next signal: 40 or 60 km/h" },
	{ "S13",  O,   __,  O,   __, "40 km/h; next signal: Stop" },
	{ "S13a", O,   __,  O,   O,  "60 km/h; next signal: Stop" },
	{ "Sz",   __,  R,   __,  Wm, "Substitute: pass the red signal at max 40 km/h, no written order" },
	{ "off",  __,  __,  __,  __, "Dark (unlit signal: treat as Stop)" },
};

#undef __
#undef G
#undef Gm
#undef O
#undef Om
#undef R
#undef Wm

#define N_ASPECTS ((int)(sizeof(aspects) / sizeof(aspects[0])))

int semafor_count(void)
{
	return N_ASPECTS;
}

const char *semafor_name(int a)
{
	return a >= 0 && a < N_ASPECTS ? aspects[a].name : "?";
}

const char *semafor_meaning(int a)
{
	return a >= 0 && a < N_ASPECTS ? aspects[a].meaning : "";
}

int semafor_find(const char *name)
{
	for (int a = 0; a < N_ASPECTS; a++) {
		if (strcasecmp(name, aspects[a].name) == 0) {
			return a;
		}
	}
	return -1;
}

/* Lamp position -> LED index, and the lamp each position shows. */
static const uint8_t lamp_led[4] = { SEM_LED_TOP, SEM_LED_RED, SEM_LED_LOWER, SEM_LED_BOTTOM };

static void lamps_of(int a, lamp_t out[4])
{
	out[0] = aspects[a].top;
	out[1] = aspects[a].red;
	out[2] = aspects[a].lower;
	out[3] = aspects[a].bottom;
}

bool semafor_set(int a)
{
	if (a < 0 || a >= N_ASPECTS) {
		return false;
	}
	/* Start from the current state so LEDs that aren't lamps keep
	 * whatever they show, then overwrite the four lamps. */
	led_state_t st[LEDS_COUNT];
	for (int i = 0; i < LEDS_COUNT; i++) {
		st[i] = leds_get(i);
	}
	lamp_t l[4];
	lamps_of(a, l);
	for (int p = 0; p < 4; p++) {
		const uint8_t *c = rgb[l[p].colour];
		st[lamp_led[p]] = (led_state_t){
			.on = l[p].colour != C_OFF,
			.blink = l[p].blink,
			.r = c[0], .g = c[1], .b = c[2],
		};
	}
	leds_set_states(st, LEDS_COUNT);
	return true;
}

int semafor_current(void)
{
	led_state_t st[4];
	for (int p = 0; p < 4; p++) {
		st[p] = leds_get(lamp_led[p]);
	}
	for (int a = 0; a < N_ASPECTS; a++) {
		lamp_t l[4];
		lamps_of(a, l);
		bool match = true;
		for (int p = 0; p < 4 && match; p++) {
			if (l[p].colour == C_OFF) {
				match = !st[p].on;   /* a dark lamp's colour doesn't matter */
			} else {
				const uint8_t *c = rgb[l[p].colour];
				match = st[p].on && st[p].blink == l[p].blink &&
					st[p].r == c[0] && st[p].g == c[1] && st[p].b == c[2];
			}
		}
		if (match) {
			return a;
		}
	}
	return -1;
}

/* One line per aspect: "S8    o  .  O  G   100 km/h; next ..." with
 * capital = steady, small = flashing, "." = dark. */
static void print_lamps(int a)
{
	static const char letter[] = { '.', 'R', 'G', 'O', 'W' };
	lamp_t l[4];
	lamps_of(a, l);
	for (int p = 0; p < 4; p++) {
		char ch = letter[l[p].colour];
		if (l[p].blink) {
			ch = (char)(ch - 'A' + 'a');
		}
		printf(" %c", ch);
	}
}

static void list(void)
{
	int cur = semafor_current();
	printf("PKP signal aspects. Lamps: top (LED %d), red (LED %d), lower orange (LED %d),\n"
	       "strip/Sz (LED %d). Capital = steady, small = flashing, . = dark.\n\n",
	       SEM_LED_TOP, SEM_LED_RED, SEM_LED_LOWER, SEM_LED_BOTTOM);
	for (int a = 0; a < N_ASPECTS; a++) {
		printf("%c %-5s", a == cur ? '>' : ' ', aspects[a].name);
		print_lamps(a);
		printf("   %s\n", aspects[a].meaning);
	}
}

/* Steps through every aspect, so the whole table can be checked by eye
 * against docs/semafor.md. Ends on S1, the safe default of a signal. */
static int demo(void)
{
	for (int a = 0; a < N_ASPECTS; a++) {
		printf("%-5s", aspects[a].name);
		print_lamps(a);
		printf("   %s\n", aspects[a].meaning);
		semafor_set(a);
		vTaskDelay(pdMS_TO_TICKS(3000));
	}
	semafor_set(semafor_find("S1"));
	return 0;
}

int semafor_cli(int argc, char **argv)
{
	if (argc == 1) {
		list();
		return 0;
	}
	if (argc == 2 && strcmp(argv[1], "demo") == 0) {
		return demo();
	}
	if (argc == 2) {
		int a = semafor_find(argv[1]);
		if (a >= 0) {
			semafor_set(a);
			printf("%s: %s\n", aspects[a].name, aspects[a].meaning);
			return 0;
		}
	}
	printf("usage: led sem               list aspects, > marks the current one\n"
	       "       led sem <aspect>      show one: S1 .. S13a, Sz, off\n"
	       "       led sem demo          step through all of them, 3 s each\n");
	return 1;
}
