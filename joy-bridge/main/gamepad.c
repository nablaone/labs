/*
 * BLE HID gamepad: HID over GATT (HOGP) on NimBLE.
 *
 * A Bluetooth LE game controller is an ordinary GATT server with three
 * standard services. The host (macOS) reads them once, while pairing,
 * and from then on just listens to one characteristic:
 *
 *   HID service (0x1812)
 *     HID Information   bcdHID version + flags
 *     Report Map        the HID report descriptor: the same bytes a USB
 *                       gamepad sends, telling the host what each bit of
 *                       a report means (here: 8 buttons, 5 axes)
 *     HID Control Point host says "suspend" / "exit suspend" (ignored)
 *     Protocol Mode     report protocol only (no boot protocol)
 *     Report            the live input report; the host subscribes and
 *                       we notify it every time a value changes.
 *                       Its Report Reference descriptor says "input
 *                       report, ID 1", tying it to the report map.
 *   Device Information (0x180A)
 *     PnP ID            vendor/product IDs the host uses to identify us
 *   Battery (0x180F)
 *     Battery Level     HOGP requires it; we're USB powered, so 100 %
 *
 * HOGP also requires an encrypted link: the HID characteristics are
 * flagged READ_ENC, so the first read makes macOS pair. We have no
 * display or keyboard, so pairing is "Just Works" (no PIN), and the keys
 * are bonded (kept in NVS) so the Mac reconnects by itself after a
 * reboot of either side.
 *
 * Signal-flow view: set_axes() -> report[] (the "register") -> notify on
 * change -> host. Nothing is sent while the sticks are still, and the
 * host keeps the last value, like a sample-and-hold.
 */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <inttypes.h>

#include "freertos/FreeRTOS.h"
#include "freertos/task.h"
#include "esp_log.h"
#include "esp_console.h"
#include "nvs_flash.h"
#include "nimble/nimble_port.h"
#include "nimble/nimble_port_freertos.h"
#include "host/ble_hs.h"
#include "host/util/util.h"
#include "services/gap/ble_svc_gap.h"
#include "services/gatt/ble_svc_gatt.h"

#include "gamepad.h"

static const char *TAG = "gamepad";

#define DEVICE_NAME "Joy Bridge"

/* GAP appearance "Gamepad" (Bluetooth Assigned Numbers, category HID). */
#define APPEARANCE_GAMEPAD 0x03C4

#define REPORT_ID  1
#define REPORT_LEN (1 + 2 * GAMEPAD_AXES)

/* Not in a NimBLE header, though it ships with it (ble_store_config.c):
 * keeps bonds in NVS when CONFIG_BT_NIMBLE_NVS_PERSIST is set. */
void ble_store_config_init(void);

/*
 * HID report descriptor. Read it as a list of "global" settings (usage
 * page, value range, field size and count) followed by an Input item
 * that emits that many fields into the report, in order.
 */
static const uint8_t report_map[] = {
	0x05, 0x01,       /* Usage Page (Generic Desktop) */
	0x09, 0x05,       /* Usage (Game Pad) */
	0xA1, 0x01,       /* Collection (Application) */
	0x85, REPORT_ID,  /*   Report ID (1) */

	/* Byte 0: 8 buttons, 1 bit each. None are wired yet, but a gamepad
	 * without buttons is unusual enough that some hosts skip it. */
	0x05, 0x09,       /*   Usage Page (Button) */
	0x19, 0x01,       /*   Usage Minimum (Button 1) */
	0x29, 0x08,       /*   Usage Maximum (Button 8) */
	0x15, 0x00,       /*   Logical Minimum (0) */
	0x25, 0x01,       /*   Logical Maximum (1) */
	0x75, 0x01,       /*   Report Size (1 bit) */
	0x95, 0x08,       /*   Report Count (8) */
	0x81, 0x02,       /*   Input (Data, Variable, Absolute) */

	/* Bytes 1-10: 5 axes, signed 16 bit, centre 0. */
	0x05, 0x01,       /*   Usage Page (Generic Desktop) */
	0x09, 0x30,       /*   Usage (X) */
	0x09, 0x31,       /*   Usage (Y) */
	0x09, 0x32,       /*   Usage (Z) */
	0x09, 0x35,       /*   Usage (Rz) */
	0x09, 0x36,       /*   Usage (Slider) */
	0x16, 0x01, 0x80, /*   Logical Minimum (-32767) */
	0x26, 0xFF, 0x7F, /*   Logical Maximum (32767) */
	0x75, 0x10,       /*   Report Size (16 bits) */
	0x95, GAMEPAD_AXES, /* Report Count (5) */
	0x81, 0x02,       /*   Input (Data, Variable, Absolute) */

	0xC0,             /* End Collection */
};

/* bcdHID 1.11, country 0 (not localised), flags: normally connectable. */
static const uint8_t hid_info[] = { 0x11, 0x01, 0x00, 0x02 };

/* Report Reference descriptor: report ID, type 1 = input. */
static const uint8_t report_ref[] = { REPORT_ID, 0x01 };

/* PnP ID: vendor ID source 1 = Bluetooth SIG company ID, 0x02E5 =
 * Espressif (the chip maker), product 0x0001, version 1.0.0. Hosts use
 * VID/PID to pick a known layout; an unknown pair gets the generic HID
 * gamepad treatment, which is what we want. */
static const uint8_t pnp_id[] = { 0x01, 0xE5, 0x02, 0x01, 0x00, 0x00, 0x01 };

static const char manufacturer[] = "labs";
static const uint8_t battery_level = 100;

/* The current input report: written by any task through set_axes(),
 * read by the NimBLE host task. A spinlock, because the critical
 * sections are a few bytes long. */
static uint8_t report[REPORT_LEN];
static portMUX_TYPE report_lock = portMUX_INITIALIZER_UNLOCKED;

static uint16_t report_handle;
static uint8_t own_addr_type;

/* Written by the NimBLE host task (GAP events), read elsewhere. */
static volatile uint16_t conn_handle = BLE_HS_CONN_HANDLE_NONE;
static volatile bool subscribed;
static volatile bool sweep = true;

static volatile struct {
	uint32_t connects;
	uint32_t reports;
	uint32_t dropped;  /* notify failed (BLE buffers full) */
} stats;

/* ---- GATT ---- */

static int append(struct ble_gatt_access_ctxt *ctxt, const void *data, size_t len)
{
	return os_mbuf_append(ctxt->om, data, len) == 0 ? 0 : BLE_ATT_ERR_INSUFFICIENT_RES;
}

/* One access callback for every characteristic and descriptor, told
 * apart by UUID. Runs in the NimBLE host task. */
static int gatt_access(uint16_t conn, uint16_t attr,
		       struct ble_gatt_access_ctxt *ctxt, void *arg)
{
	if (ctxt->op == BLE_GATT_ACCESS_OP_READ_DSC) {
		if (ble_uuid_u16(ctxt->dsc->uuid) == 0x2908) {
			return append(ctxt, report_ref, sizeof(report_ref));
		}
		return BLE_ATT_ERR_UNLIKELY;
	}

	uint16_t uuid = ble_uuid_u16(ctxt->chr->uuid);

	if (ctxt->op == BLE_GATT_ACCESS_OP_WRITE_CHR) {
		/* HID Control Point and Protocol Mode: accepted and ignored.
		 * We have nothing to suspend, and only report protocol. */
		return 0;
	}

	switch (uuid) {
	case 0x2A4A:  /* HID Information */
		return append(ctxt, hid_info, sizeof(hid_info));
	case 0x2A4B:  /* Report Map */
		return append(ctxt, report_map, sizeof(report_map));
	case 0x2A4E: {  /* Protocol Mode: 1 = report protocol */
		uint8_t mode = 1;
		return append(ctxt, &mode, 1);
	}
	case 0x2A4D: {  /* Report */
		uint8_t copy[REPORT_LEN];
		taskENTER_CRITICAL(&report_lock);
		memcpy(copy, report, REPORT_LEN);
		taskEXIT_CRITICAL(&report_lock);
		return append(ctxt, copy, REPORT_LEN);
	}
	case 0x2A50:  /* PnP ID */
		return append(ctxt, pnp_id, sizeof(pnp_id));
	case 0x2A29:  /* Manufacturer Name */
		return append(ctxt, manufacturer, sizeof(manufacturer) - 1);
	case 0x2A19:  /* Battery Level */
		return append(ctxt, &battery_level, 1);
	}
	return BLE_ATT_ERR_UNLIKELY;
}

/* Readable only over an encrypted link: this is what triggers pairing. */
#define F_READ_ENC (BLE_GATT_CHR_F_READ | BLE_GATT_CHR_F_READ_ENC)

static const struct ble_gatt_svc_def gatt_svcs[] = {
	{
		.type = BLE_GATT_SVC_TYPE_PRIMARY,
		.uuid = BLE_UUID16_DECLARE(0x1812),  /* HID */
		.characteristics = (struct ble_gatt_chr_def[]) {
			{
				.uuid = BLE_UUID16_DECLARE(0x2A4A),
				.access_cb = gatt_access,
				.flags = F_READ_ENC,
			},
			{
				.uuid = BLE_UUID16_DECLARE(0x2A4B),
				.access_cb = gatt_access,
				.flags = F_READ_ENC,
			},
			{
				.uuid = BLE_UUID16_DECLARE(0x2A4C),
				.access_cb = gatt_access,
				.flags = BLE_GATT_CHR_F_WRITE_NO_RSP | BLE_GATT_CHR_F_WRITE_ENC,
			},
			{
				.uuid = BLE_UUID16_DECLARE(0x2A4E),
				.access_cb = gatt_access,
				.flags = F_READ_ENC | BLE_GATT_CHR_F_WRITE_NO_RSP |
					 BLE_GATT_CHR_F_WRITE_ENC,
			},
			{
				.uuid = BLE_UUID16_DECLARE(0x2A4D),
				.access_cb = gatt_access,
				/* NimBLE adds the CCCD (the "subscribe"
				 * switch) for NOTIFY by itself. */
				.flags = F_READ_ENC | BLE_GATT_CHR_F_NOTIFY,
				.val_handle = &report_handle,
				.descriptors = (struct ble_gatt_dsc_def[]) {
					{
						.uuid = BLE_UUID16_DECLARE(0x2908),
						.att_flags = BLE_ATT_F_READ | BLE_ATT_F_READ_ENC,
						.access_cb = gatt_access,
					},
					{ 0 },
				},
			},
			{ 0 },
		},
	},
	{
		.type = BLE_GATT_SVC_TYPE_PRIMARY,
		.uuid = BLE_UUID16_DECLARE(0x180A),  /* Device Information */
		.characteristics = (struct ble_gatt_chr_def[]) {
			{
				.uuid = BLE_UUID16_DECLARE(0x2A50),
				.access_cb = gatt_access,
				.flags = BLE_GATT_CHR_F_READ,
			},
			{
				.uuid = BLE_UUID16_DECLARE(0x2A29),
				.access_cb = gatt_access,
				.flags = BLE_GATT_CHR_F_READ,
			},
			{ 0 },
		},
	},
	{
		.type = BLE_GATT_SVC_TYPE_PRIMARY,
		.uuid = BLE_UUID16_DECLARE(0x180F),  /* Battery */
		.characteristics = (struct ble_gatt_chr_def[]) {
			{
				.uuid = BLE_UUID16_DECLARE(0x2A19),
				.access_cb = gatt_access,
				.flags = BLE_GATT_CHR_F_READ,
			},
			{ 0 },
		},
	},
	{ 0 },
};

/* Notifies the host of the current report, if it's listening. */
static void send_report(void)
{
	if (conn_handle == BLE_HS_CONN_HANDLE_NONE || !subscribed) {
		return;
	}

	uint8_t copy[REPORT_LEN];
	taskENTER_CRITICAL(&report_lock);
	memcpy(copy, report, REPORT_LEN);
	taskEXIT_CRITICAL(&report_lock);

	/* ble_gatts_notify_custom() takes ownership of the mbuf, freeing it
	 * on failure too. */
	struct os_mbuf *om = ble_hs_mbuf_from_flat(copy, REPORT_LEN);
	int rc = om ? ble_gatts_notify_custom(conn_handle, report_handle, om) : BLE_HS_ENOMEM;
	if (rc == 0) {
		stats.reports++;
	} else {
		stats.dropped++;
	}
}

void gamepad_set_axes(const int16_t axes[GAMEPAD_AXES])
{
	uint8_t next[2 * GAMEPAD_AXES];
	for (int i = 0; i < GAMEPAD_AXES; i++) {
		int16_t v = axes[i] < -GAMEPAD_AXIS_MAX ? -GAMEPAD_AXIS_MAX : axes[i];
		next[2 * i] = (uint8_t)v;
		next[2 * i + 1] = (uint8_t)((uint16_t)v >> 8);
	}

	taskENTER_CRITICAL(&report_lock);
	bool changed = memcmp(report + 1, next, sizeof(next)) != 0;
	memcpy(report + 1, next, sizeof(next));
	taskEXIT_CRITICAL(&report_lock);

	if (changed) {
		send_report();
	}
}

void gamepad_set_buttons(uint8_t buttons)
{
	taskENTER_CRITICAL(&report_lock);
	bool changed = report[0] != buttons;
	report[0] = buttons;
	taskEXIT_CRITICAL(&report_lock);

	if (changed) {
		send_report();
	}
}

void gamepad_set_sweep(bool on)
{
	sweep = on;
}

/* ---- GAP: advertising, connection, pairing ---- */

static int gap_event(struct ble_gap_event *event, void *arg);

/* Flags + appearance + HID service UUID + name: 23 of the 31 bytes, so
 * it all fits the advertisement and no scan response is needed. The
 * appearance and the 0x1812 UUID are what make macOS show a gamepad
 * icon in the Bluetooth list. */
static void advertise(void)
{
	static const ble_uuid16_t hid_uuid = BLE_UUID16_INIT(0x1812);
	struct ble_hs_adv_fields fields = {
		.flags = BLE_HS_ADV_F_DISC_GEN | BLE_HS_ADV_F_BREDR_UNSUP,
		.appearance = APPEARANCE_GAMEPAD,
		.appearance_is_present = 1,
		.uuids16 = &hid_uuid,
		.num_uuids16 = 1,
		.uuids16_is_complete = 1,
		.name = (const uint8_t *)DEVICE_NAME,
		.name_len = sizeof(DEVICE_NAME) - 1,
		.name_is_complete = 1,
	};
	int rc = ble_gap_adv_set_fields(&fields);
	if (rc != 0) {
		ESP_LOGE(TAG, "adv fields: %d", rc);
		return;
	}

	/* 20-30 ms (units of 0.625 ms): fast, so a bonded Mac finds us
	 * again quickly after a reset. We're USB powered, power is free. */
	struct ble_gap_adv_params params = {
		.conn_mode = BLE_GAP_CONN_MODE_UND,
		.disc_mode = BLE_GAP_DISC_MODE_GEN,
		.itvl_min = 32,
		.itvl_max = 48,
	};
	rc = ble_gap_adv_start(own_addr_type, NULL, BLE_HS_FOREVER, &params, gap_event, NULL);
	if (rc != 0) {
		ESP_LOGE(TAG, "adv start: %d", rc);
	}
}

/*
 * Ask for a short connection interval: it's the "sample period" of the
 * link, so it sets the latency floor. Apple's accessory guidelines allow
 * HID devices down to 11.25 ms, with max >= min + 15 ms; macOS picks the
 * actual value inside that window (see "pad" for what it chose). Units:
 * interval 1.25 ms, timeout 10 ms.
 */
static void request_fast_interval(uint16_t conn)
{
	struct ble_gap_upd_params p = {
		.itvl_min = 9,              /* 11.25 ms */
		.itvl_max = 21,             /* 26.25 ms */
		.latency = 0,
		.supervision_timeout = 300, /* 3 s */
	};
	int rc = ble_gap_update_params(conn, &p);
	if (rc != 0) {
		ESP_LOGW(TAG, "conn param update request: %d", rc);
	}
}

static int gap_event(struct ble_gap_event *event, void *arg)
{
	struct ble_gap_conn_desc desc;

	switch (event->type) {
	case BLE_GAP_EVENT_CONNECT:
		if (event->connect.status == 0) {
			conn_handle = event->connect.conn_handle;
			stats.connects++;
			ESP_LOGI(TAG, "host connected");
		} else {
			advertise();
		}
		break;

	case BLE_GAP_EVENT_DISCONNECT:
		ESP_LOGI(TAG, "host disconnected (reason 0x%x)", event->disconnect.reason);
		conn_handle = BLE_HS_CONN_HANDLE_NONE;
		subscribed = false;
		advertise();
		break;

	case BLE_GAP_EVENT_ENC_CHANGE:
		if (event->enc_change.status == 0 &&
		    ble_gap_conn_find(event->enc_change.conn_handle, &desc) == 0) {
			ESP_LOGI(TAG, "link encrypted%s", desc.sec_state.bonded ? ", bonded" : "");
			request_fast_interval(event->enc_change.conn_handle);
		} else {
			ESP_LOGW(TAG, "encryption failed: %d", event->enc_change.status);
		}
		break;

	case BLE_GAP_EVENT_SUBSCRIBE:
		if (event->subscribe.attr_handle == report_handle) {
			subscribed = event->subscribe.cur_notify;
			ESP_LOGI(TAG, "reports %s", subscribed ? "on" : "off");
			if (subscribed) {
				send_report();  /* host starts from the current state */
			}
		}
		break;

	case BLE_GAP_EVENT_CONN_UPDATE:
		if (ble_gap_conn_find(event->conn_update.conn_handle, &desc) == 0) {
			ESP_LOGI(TAG, "conn interval %.2f ms", desc.conn_itvl * 1.25);
		}
		break;

	case BLE_GAP_EVENT_REPEAT_PAIRING:
		/* The Mac forgot us (e.g. "Forget This Device") but we still
		 * hold its old keys. Drop them and let it pair again. */
		if (ble_gap_conn_find(event->repeat_pairing.conn_handle, &desc) == 0) {
			ble_store_util_delete_peer(&desc.peer_id_addr);
		}
		ESP_LOGI(TAG, "host re-pairing, old bond deleted");
		return BLE_GAP_REPEAT_PAIRING_RETRY;

	case BLE_GAP_EVENT_ADV_COMPLETE:
		advertise();
		break;
	}
	return 0;
}

static void on_sync(void)
{
	ble_hs_util_ensure_addr(0);
	ble_hs_id_infer_auto(0, &own_addr_type);
	advertise();
	ESP_LOGI(TAG, "advertising as \"%s\"", DEVICE_NAME);
}

static void on_reset(int reason)
{
	ESP_LOGW(TAG, "host reset, reason %d", reason);
}

static void host_task(void *arg)
{
	nimble_port_run();  /* returns only on nimble_port_stop() */
	nimble_port_freertos_deinit();
}

void gamepad_init(void)
{
	/* NVS holds the controller's PHY calibration and our bonds. */
	esp_err_t err = nvs_flash_init();
	if (err == ESP_ERR_NVS_NO_FREE_PAGES || err == ESP_ERR_NVS_NEW_VERSION_FOUND) {
		ESP_ERROR_CHECK(nvs_flash_erase());
		err = nvs_flash_init();
	}
	ESP_ERROR_CHECK(err);

	ESP_ERROR_CHECK(nimble_port_init());
	ble_hs_cfg.sync_cb = on_sync;
	ble_hs_cfg.reset_cb = on_reset;

	/* Security Manager: LE Secure Connections, Just Works (we have no
	 * I/O for a PIN), bond, and exchange the keys needed to recognise
	 * each other later (ENC = link key, ID = identity key, which
	 * resolves the Mac's changing private address). */
	ble_hs_cfg.sm_io_cap = BLE_SM_IO_CAP_NO_IO;
	ble_hs_cfg.sm_bonding = 1;
	ble_hs_cfg.sm_mitm = 0;
	ble_hs_cfg.sm_sc = 1;
	ble_hs_cfg.sm_our_key_dist = BLE_SM_PAIR_KEY_DIST_ENC | BLE_SM_PAIR_KEY_DIST_ID;
	ble_hs_cfg.sm_their_key_dist = BLE_SM_PAIR_KEY_DIST_ENC | BLE_SM_PAIR_KEY_DIST_ID;
	ble_hs_cfg.store_status_cb = ble_store_util_status_rr;

	ble_svc_gap_init();
	ble_svc_gatt_init();
	ESP_ERROR_CHECK(ble_gatts_count_cfg(gatt_svcs) == 0 ? ESP_OK : ESP_FAIL);
	ESP_ERROR_CHECK(ble_gatts_add_svcs(gatt_svcs) == 0 ? ESP_OK : ESP_FAIL);
	ble_svc_gap_device_name_set(DEVICE_NAME);
	ble_svc_gap_device_appearance_set(APPEARANCE_GAMEPAD);
	ble_store_config_init();

	nimble_port_freertos_init(host_task);
}

/* ---- test pattern ---- */

#define SWEEP_PERIOD_MS 20  /* 50 Hz */

void gamepad_task(void *arg)
{
	/* Each axis gets its own period (4..8 s), so they're easy to tell
	 * apart in a controller tester. */
	static const float period_s[GAMEPAD_AXES] = { 4, 5, 6, 7, 8 };
	TickType_t wake = xTaskGetTickCount();
	uint32_t ticks = 0;

	while (1) {
		vTaskDelayUntil(&wake, pdMS_TO_TICKS(SWEEP_PERIOD_MS));
		if (!sweep) {
			continue;
		}
		ticks++;
		float t = ticks * (SWEEP_PERIOD_MS / 1000.0f);
		int16_t axes[GAMEPAD_AXES];
		for (int i = 0; i < GAMEPAD_AXES; i++) {
			axes[i] = (int16_t)(GAMEPAD_AXIS_MAX * sinf(2.0f * (float)M_PI * t / period_s[i]));
		}
		gamepad_set_axes(axes);
	}
}

/* ---- CLI ---- */

static void print_state(void)
{
	struct ble_gap_conn_desc desc;
	bool connected = conn_handle != BLE_HS_CONN_HANDLE_NONE &&
			 ble_gap_conn_find(conn_handle, &desc) == 0;

	const char *state = !connected ? "advertising"
			  : !desc.sec_state.encrypted ? "connected, not encrypted"
			  : !subscribed ? "encrypted, not subscribed"
			  : "streaming";

	int bonded = 0;
	ble_addr_t peers[MYNEWT_VAL(BLE_STORE_MAX_BONDS)];
	ble_store_util_bonded_peers(peers, &bonded, MYNEWT_VAL(BLE_STORE_MAX_BONDS));

	uint8_t copy[REPORT_LEN];
	taskENTER_CRITICAL(&report_lock);
	memcpy(copy, report, REPORT_LEN);
	taskEXIT_CRITICAL(&report_lock);

	printf("name          %s\n", DEVICE_NAME);
	printf("state         %s\n", state);
	if (connected) {
		printf("interval      %.2f ms\n", desc.conn_itvl * 1.25);
	}
	printf("bonded hosts  %d\n", bonded);
	printf("sweep         %s\n", sweep ? "on" : "off");
	printf("axes          ");
	for (int i = 0; i < GAMEPAD_AXES; i++) {
		printf("%7d", (int16_t)(copy[1 + 2 * i] | copy[2 + 2 * i] << 8));
	}
	printf("   (X Y Z Rz Slider)\n");
	printf("buttons       0x%02x\n", copy[0]);
	printf("connects      %" PRIu32 "\n", stats.connects);
	printf("reports sent  %" PRIu32 "\n", stats.reports);
	printf("reports lost  %" PRIu32 "\n", stats.dropped);
}

static int cmd_pad(int argc, char **argv)
{
	if (argc == 1) {
		print_state();
		return 0;
	}

	const char *sub = argv[1];
	if (strcmp(sub, "sweep") == 0) {
		if (argc == 3 && strcmp(argv[2], "off") == 0) {
			sweep = false;
		} else if (argc == 2 || (argc == 3 && strcmp(argv[2], "on") == 0)) {
			sweep = true;
		} else {
			goto usage;
		}
		printf("sweep %s\n", sweep ? "on" : "off");
		return 0;
	}
	if (strcmp(sub, "set") == 0 && argc == 2 + GAMEPAD_AXES) {
		int16_t axes[GAMEPAD_AXES];
		for (int i = 0; i < GAMEPAD_AXES; i++) {
			long v = strtol(argv[2 + i], NULL, 0);
			axes[i] = v > GAMEPAD_AXIS_MAX ? GAMEPAD_AXIS_MAX
				: v < -GAMEPAD_AXIS_MAX ? -GAMEPAD_AXIS_MAX : (int16_t)v;
		}
		sweep = false;
		gamepad_set_axes(axes);
		return 0;
	}
	if (strcmp(sub, "center") == 0 && argc == 2) {
		const int16_t zero[GAMEPAD_AXES] = { 0 };
		sweep = false;
		gamepad_set_axes(zero);
		return 0;
	}
	if (strcmp(sub, "btn") == 0 && argc == 3) {
		gamepad_set_buttons((uint8_t)strtol(argv[2], NULL, 0));
		return 0;
	}
	if (strcmp(sub, "unpair") == 0 && argc == 2) {
		if (conn_handle != BLE_HS_CONN_HANDLE_NONE) {
			ble_gap_terminate(conn_handle, BLE_ERR_REM_USER_CONN_TERM);
		}
		int rc = ble_store_clear();
		printf("bonds %s; also remove \"%s\" in the Mac's Bluetooth settings\n",
		       rc == 0 ? "cleared" : "clear failed", DEVICE_NAME);
		return 0;
	}

usage:
	printf("pad                      state and counters\n"
	       "pad sweep [on|off]       test pattern (on at boot)\n"
	       "pad set <x> <y> <z> <rz> <slider>   axes, -32767..32767 (stops sweep)\n"
	       "pad center               all axes to 0 (stops sweep)\n"
	       "pad btn <mask>           buttons, bit 0 = button 1\n"
	       "pad unpair               forget all bonded hosts\n");
	return 0;
}

void gamepad_register_cli_commands(void)
{
	const esp_console_cmd_t pad_cmd = {
		.command = "pad",
		.help = "BLE gamepad: state, test pattern, set axes, unpair",
		.func = &cmd_pad,
	};
	ESP_ERROR_CHECK(esp_console_cmd_register(&pad_cmd));
}
