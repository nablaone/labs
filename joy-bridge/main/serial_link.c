/*
 * Serial stick frames from the Mac: a byte-wise state machine, fed by the
 * console task (see console_set_rx_hook()), plus a watchdog task.
 *
 * The parser hunts for the 0xAA 0x55 sync pair, collects 11 more bytes
 * (10 value bytes + xor) and checks the xor. A frame that fails just
 * gets dropped and the hunt starts again; the next frame is 10 ms away
 * anyway, so there's no point in retransmission.
 *
 * Why xor and not a CRC: the transport is USB, which already CRCs every
 * packet, so the check only has to catch framing slips (starting
 * mid-frame, a byte lost when the port opens), not line noise.
 */

#include <stdio.h>
#include <string.h>
#include <inttypes.h>

#include "freertos/FreeRTOS.h"
#include "freertos/task.h"
#include "esp_log.h"
#include "esp_timer.h"
#include "esp_console.h"

#include "gamepad.h"
#include "serial_link.h"

static const char *TAG = "link";

/* How long after the last good frame the link counts as "active", i.e.
 * Enter doesn't open the CLI. Longer than the failsafe, so a short
 * hiccup doesn't hand the port to the CLI. */
#define ACTIVE_MS 500

#define PAYLOAD_LEN (2 * GAMEPAD_AXES + 1)  /* values + xor */

enum { WAIT_AA, WAIT_55, PAYLOAD };

/* Parser state: only touched by the console task (the caller of
 * serial_link_rx_byte()). */
static int state = WAIT_AA;
static uint8_t payload[PAYLOAD_LEN];
static int fill;

/* Shared with the watchdog task and the CLI. Each is a single 32-bit
 * (or smaller) word written by one task, so readers can't see half an
 * update and no lock is needed. That's why the timestamp is 32-bit
 * milliseconds (wraps after 49 days; differences are taken unsigned, so
 * the wrap doesn't matter) and not esp_timer's 64-bit microseconds. */
static volatile bool have_frame;
static volatile uint32_t last_frame_ms;
static volatile bool failsafe;
static volatile int16_t last_axes[GAMEPAD_AXES];
static volatile uint32_t rate;           /* frames in the last second */

static volatile struct {
	uint32_t frames;
	uint32_t bad_xor;
	uint32_t sync_lost;  /* 0xAA not followed by 0x55 */
	uint32_t junk;       /* stray bytes swallowed while active */
	uint32_t failsafes;
} stats;

static uint32_t now_ms(void)
{
	return (uint32_t)(esp_timer_get_time() / 1000);
}

static bool link_active(void)
{
	return have_frame && now_ms() - last_frame_ms < ACTIVE_MS;
}

static void frame_received(void)
{
	uint8_t x = 0;
	for (int i = 0; i < PAYLOAD_LEN - 1; i++) {
		x ^= payload[i];
	}
	if (x != payload[PAYLOAD_LEN - 1]) {
		stats.bad_xor++;
		return;
	}

	int16_t axes[GAMEPAD_AXES];
	for (int i = 0; i < GAMEPAD_AXES; i++) {
		axes[i] = (int16_t)(payload[2 * i] | payload[2 * i + 1] << 8);
		last_axes[i] = axes[i];
	}

	if (stats.frames == 0) {
		gamepad_set_sweep(false);  /* real data from now on */
	}
	stats.frames++;
	last_frame_ms = now_ms();
	have_frame = true;
	failsafe = false;
	gamepad_set_axes(axes);
}

bool serial_link_rx_byte(uint8_t b)
{
	switch (state) {
	case WAIT_55:
		if (b == 0x55) {
			state = PAYLOAD;
			fill = 0;
			return true;
		}
		stats.sync_lost++;
		state = WAIT_AA;
		/* Not a frame after all: look at b again as a fresh byte,
		 * it may be the start of the next frame, or Enter. */
		return serial_link_rx_byte(b);

	case PAYLOAD:
		payload[fill++] = b;
		if (fill == PAYLOAD_LEN) {
			frame_received();
			state = WAIT_AA;
		}
		return true;

	default:  /* WAIT_AA */
		if (b == 0xAA) {
			state = WAIT_55;
			return true;
		}
		if (link_active()) {
			stats.junk++;
			return true;
		}
		return false;
	}
}

void serial_link_init(void)
{
	/* Nothing to set up: the console owns the port and feeds us. Kept
	 * for the module shape (main.c calls every module's _init()). */
}

#define WATCHDOG_MS 20

void serial_link_task(void *arg)
{
	TickType_t wake = xTaskGetTickCount();
	uint32_t frames_at_second = 0;
	uint32_t second_start = now_ms();

	while (1) {
		vTaskDelayUntil(&wake, pdMS_TO_TICKS(WATCHDOG_MS));
		uint32_t now = now_ms();

		/* Failsafe: the Mac script stopped, crashed or the remote
		 * was unplugged. Sticks to centre rather than frozen at the
		 * last value. (On the RC-N2 every stick, throttle included,
		 * springs back to centre, so this is its resting state.) */
		if (have_frame && !failsafe && now - last_frame_ms > SERIAL_LINK_FAILSAFE_MS) {
			failsafe = true;
			stats.failsafes++;
			const int16_t centre[GAMEPAD_AXES] = { 0 };
			gamepad_set_axes(centre);
			ESP_LOGW(TAG, "no frame for %d ms, axes centred", SERIAL_LINK_FAILSAFE_MS);
		}

		if (now - second_start >= 1000) {
			uint32_t f = stats.frames;
			rate = f - frames_at_second;
			frames_at_second = f;
			second_start = now;
		}
	}
}

/* ---- CLI ---- */

static int cmd_link(int argc, char **argv)
{
	if (argc == 2 && strcmp(argv[1], "clear") == 0) {
		memset((void *)&stats, 0, sizeof(stats));
		return 0;
	}

	printf("state         %s\n",
	       !have_frame ? "no frame yet" : failsafe ? "failsafe (axes centred)" : "receiving");
	if (have_frame) {
		printf("last frame    %" PRIu32 " ms ago\n", now_ms() - last_frame_ms);
	}
	printf("rate          %" PRIu32 " frames/s\n", rate);
	printf("last axes     ");
	for (int i = 0; i < GAMEPAD_AXES; i++) {
		printf("%7d", last_axes[i]);
	}
	printf("   (X Y Z Rz Slider)\n");
	printf("frames        %" PRIu32 "\n", stats.frames);
	printf("bad xor       %" PRIu32 "\n", stats.bad_xor);
	printf("sync lost     %" PRIu32 "\n", stats.sync_lost);
	printf("junk bytes    %" PRIu32 "\n", stats.junk);
	printf("failsafes     %" PRIu32 "\n", stats.failsafes);
	return 0;
}

void serial_link_register_cli_commands(void)
{
	const esp_console_cmd_t link_cmd = {
		.command = "link",
		.help = "Serial stick frames from the Mac: state and counters ('link clear' resets them)",
		.func = &cmd_link,
	};
	ESP_ERROR_CHECK(esp_console_cmd_register(&link_cmd));
}
