#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <inttypes.h>

#include "freertos/FreeRTOS.h"
#include "freertos/task.h"
#include "esp_log.h"
#include "esp_console.h"

#include "node_config.h"
#include "dcc.h"
#include "semafor.h"
#include "acc.h"

static const char *TAG = "acc";

/*
 * The address is kept as a wire address because that's what packets
 * carry: matching is then a single compare. It can be changed with
 * "acc addr" for testing, but isn't saved (a real decoder keeps it in
 * CV1/CV9 in flash; that's for later).
 */
static volatile uint16_t sem_wire;
static uint16_t sem_user;  /* as typed (0 and 2048 are the same wire 3) */

static volatile struct {
	uint32_t accessory;  /* basic accessory packets seen, any address */
	uint32_t ours;       /* ... of which ON packets for our address */
	uint32_t changes;    /* ... of which actually changed the aspect */
} stats;

static int aspect_stop;     /* S1 */
static int aspect_proceed;  /* S2 */

void acc_init(void)
{
	sem_user = SEM_DCC_ADDRESS;
	sem_wire = dcc_acc_wire_address(sem_user);
	aspect_stop = semafor_find("S1");
	aspect_proceed = semafor_find("S2");
}

/*
 * What a command station sends for one tap on the controller:
 *
 *   ACC n R=1 ON     several times in a row (repeats in case one is lost)
 *   ACC n R=1 off    sometimes, later: "coil off" for a turnout motor
 *
 * A signal only needs the ON packet. The repeats are harmless but each
 * would restart the blink phase and notify the web page, so a packet
 * that asks for the aspect already shown is skipped. Comparing with
 * what the LEDs show (rather than with the last packet) also means that
 * after "led sem S8" or a manual LED change, the next tap on the
 * controller takes over again.
 */
static void handle(const dcc_acc_t *a)
{
	stats.accessory++;
	if (a->wire != sem_wire || !a->on) {
		return;
	}
	stats.ours++;

	int want = a->r ? aspect_proceed : aspect_stop;
	if (semafor_current() == want) {
		return;
	}
	stats.changes++;
	semafor_set(want);
	ESP_LOGI(TAG, "ACC %u %s -> %s", sem_user,
		 a->r ? "green" : "red", semafor_name(want));
}

void acc_task(void *arg)
{
	while (1) {
		dcc_packet_t p;
		dcc_acc_t a;
		if (dcc_receive_accessory(&p, portMAX_DELAY) &&
		    dcc_parse_basic_accessory(&p, &a)) {
			handle(&a);
		}
	}
}

/* ---- CLI ---- */

static int cmd_acc(int argc, char **argv)
{
	if (argc == 3 && strcmp(argv[1], "addr") == 0) {
		char *end;
		long v = strtol(argv[2], &end, 10);
		if (*end != '\0' || v < 0 || v > 2048) {
			printf("address must be 0-2048\n");
			return 1;
		}
		sem_user = (uint16_t)v;
		sem_wire = dcc_acc_wire_address(sem_user);
	} else if (argc != 1) {
		printf("usage: acc [addr <0-2048>]\n");
		return 1;
	}

	printf("semafor address %u (wire %u): red -> S1, green -> S2\n",
	       sem_user, sem_wire);
	printf("accessory packets %" PRIu32 ", ON for us %" PRIu32 ", aspect changes %" PRIu32 "\n",
	       stats.accessory, stats.ours, stats.changes);
	return 0;
}

void acc_register_cli_commands(void)
{
	const esp_console_cmd_t acc_cmd = {
		.command = "acc",
		.help = "DCC accessory -> semafor: show status | addr <0-2048> (not saved)",
		.func = &cmd_acc,
	};
	ESP_ERROR_CHECK(esp_console_cmd_register(&acc_cmd));
}
