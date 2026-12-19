#include "freertos/FreeRTOS.h"
#include "freertos/task.h"
#include "esp_log.h"

#include "node_config.h"
#include "console.h"
#include "heartbeat_task.h"
#include "gamepad.h"

static const char *TAG = "main";

/*
 * Orchestration only -- each module owns its own init/task-loop/CLI-
 * registration. The bridge modules planned in ../ESP32_BT_BRIDGE.md
 * (next: the serial frame receiver from the Mac) slot in here
 * the same way: an _init() and _register_cli_commands() call, plus an
 * xTaskCreate() if they need one.
 */
void app_main(void)
{
	console_init();

	heartbeat_task_init();
	gamepad_init();
	gamepad_register_cli_commands();

	xTaskCreate(heartbeat_task, "heartbeat", 2048, NULL, 5, NULL);
	xTaskCreate(gamepad_task, "gamepad", 3072, NULL, 6, NULL);
	xTaskCreate(console_task, "console", 4096, NULL, 5, NULL);

	ESP_LOGI(TAG, "dji-joy-bridge %s up -- press Enter for the CLI", FIRMWARE_VERSION);
}
