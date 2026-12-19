#include "freertos/FreeRTOS.h"
#include "freertos/task.h"
#include "esp_log.h"

#include "node_config.h"
#include "console.h"
#include "heartbeat_task.h"
#include "gamepad.h"
#include "serial_link.h"

static const char *TAG = "main";

/*
 * Orchestration only -- each module owns its own init/task-loop/CLI-
 * registration. Data path: Mac -> USB -> console_task -> serial_link
 * (frame parser, failsafe) -> gamepad (BLE HID reports) -> Mac. New
 * modules slot in the same way: an _init() and _register_cli_commands()
 * call, plus an xTaskCreate() if they need one.
 */
void app_main(void)
{
	console_init();

	heartbeat_task_init();
	gamepad_init();
	gamepad_register_cli_commands();
	serial_link_init();
	serial_link_register_cli_commands();
	console_set_rx_hook(serial_link_rx_byte);

	xTaskCreate(heartbeat_task, "heartbeat", 2048, NULL, 5, NULL);
	xTaskCreate(gamepad_task, "gamepad", 3072, NULL, 6, NULL);
	xTaskCreate(serial_link_task, "link", 3072, NULL, 6, NULL);
	xTaskCreate(console_task, "console", 4096, NULL, 5, NULL);

	ESP_LOGI(TAG, "dji-joy-bridge %s up -- press Enter for the CLI", FIRMWARE_VERSION);
}
