#include <stdio.h>
#include <stdbool.h>
#include <unistd.h>
#include <fcntl.h>

#include "driver/usb_serial_jtag.h"
#include "driver/usb_serial_jtag_vfs.h"
#include "esp_log.h"
#include "esp_console.h"
#include "esp_idf_version.h"
#include "linenoise/linenoise.h"

#include "node_config.h"
#include "console.h"

#define CLI_PROMPT "djb> "

static int cmd_version(int argc, char **argv)
{
	printf("dji-joy-bridge %s (ESP-IDF %s)\n", FIRMWARE_VERSION, esp_get_idf_version());
	return 0;
}

static volatile bool cli_exit_requested;

static int cmd_exit(int argc, char **argv)
{
	cli_exit_requested = true;
	return 0;
}

static void register_core_cli_commands(void)
{
	esp_console_register_help_command();

	const esp_console_cmd_t version_cmd = {
		.command = "version",
		.help = "Show firmware version",
		.func = &cmd_version,
	};
	ESP_ERROR_CHECK(esp_console_cmd_register(&version_cmd));

	const esp_console_cmd_t exit_cmd = {
		.command = "exit",
		.help = "Leave CLI mode, resume logging",
		.func = &cmd_exit,
	};
	ESP_ERROR_CHECK(esp_console_cmd_register(&exit_cmd));
}

/*
 * Installs the interrupt-driven USB-Serial/JTAG driver and points the VFS
 * console layer at it -- needed for linenoise's line editing (backspace,
 * history) to work; without it stdin falls back to a busy-polling
 * boot-console reader with no editing support.
 *
 * The ESP32-C3 Super Mini has no USB-UART bridge chip: its USB-C port is
 * wired straight to the C3's built-in USB-Serial/JTAG peripheral, so
 * that (not UART0) is the console -- selected by
 * CONFIG_ESP_CONSOLE_USB_SERIAL_JTAG in ../sdkconfig.defaults. There's
 * no baud rate either; it's a USB CDC device.
 */
void console_init(void)
{
	fflush(stdout);
	fsync(fileno(stdout));

	usb_serial_jtag_vfs_set_rx_line_endings(ESP_LINE_ENDINGS_CR);
	usb_serial_jtag_vfs_set_tx_line_endings(ESP_LINE_ENDINGS_CRLF);

	usb_serial_jtag_driver_config_t usb_config = USB_SERIAL_JTAG_DRIVER_CONFIG_DEFAULT();
	ESP_ERROR_CHECK(usb_serial_jtag_driver_install(&usb_config));
	usb_serial_jtag_vfs_use_driver();

	/* Force blocking stdin/stdout, same as ESP-IDF's own
	 * esp_console_new_repl_usb_serial_jtag() does. */
	fcntl(fileno(stdin), F_SETFL, 0);
	fcntl(fileno(stdout), F_SETFL, 0);

	const esp_console_config_t console_config = {
		.max_cmdline_args = 8,
		.max_cmdline_length = 256,
	};
	ESP_ERROR_CHECK(esp_console_init(&console_config));

	/* Without this, newlib's stdio buffering means fgetc()'s first call
	 * issues one large underlying read() rather than a 1-byte one; the
	 * VFS driver's read() blocks *inside that single call* character
	 * by character until it either fills the requested size or sees '\n'
	 * -- so nothing is visible while typing and the whole line (echo +
	 * response) appears at once on Enter. ESP-IDF's own REPL task
	 * (esp_console_repl_task(), which we don't use -- we run our own
	 * console_task/run_cli() instead) sets this for exactly this reason. */
	setvbuf(stdin, NULL, _IONBF, 0);

	linenoiseHistorySetMaxLen(20);

	/* Forced rather than probed: linenoise's normal mode redraws the
	 * line by cursor-position escape sequences, which didn't render in
	 * minicom (garbled/invisible input while typing) even though minicom
	 * answers the terminal capability probe as if it supports them. Dumb
	 * mode just echoes each character as it's typed -- no cursor
	 * repositioning -- which is all this CLI needs and is confirmed
	 * working. */
	linenoiseSetDumbMode(1);

	register_core_cli_commands();
}

/*
 * Runs the read-eval-print loop until "exit". Logging is silenced for the
 * duration so the prompt/output isn't interleaved with task log lines, and
 * restored on the way out.
 */
static void run_cli(void)
{
	cli_exit_requested = false;
	esp_log_level_set("*", ESP_LOG_NONE);
	printf("\n-- CLI mode -- 'help' for commands, 'exit' to leave --\n");

	while (!cli_exit_requested) {
		char *line = linenoise(CLI_PROMPT);
		if (line == NULL) {
			/* linenoise error/EOF -- not a normal way to leave,
			 * but bail rather than spin. */
			break;
		}

		if (line[0] != '\0') {
			linenoiseHistoryAdd(line);

			int ret;
			esp_err_t err = esp_console_run(line, &ret);
			if (err == ESP_ERR_NOT_FOUND) {
				printf("Unknown command: '%s'\n", line);
			} else if (err != ESP_OK && err != ESP_ERR_INVALID_ARG) {
				printf("Command error: 0x%x\n", err);
			}
		}

		linenoiseFree(line);
	}

	printf("-- leaving CLI mode --\n");
	esp_log_level_set("*", ESP_LOG_INFO);

	/* Discards any stray buffered byte (e.g. a trailing '\n' from a
	 * terminal that sends CRLF for Enter -- the VFS RX line-ending mode
	 * only special-cases '\r') so it doesn't immediately re-trigger
	 * console_task's "enter CLI mode" check below. The USB-Serial/JTAG
	 * driver has no flush call, so drain it with zero-timeout reads. */
	char discard[16];
	while (usb_serial_jtag_read_bytes(discard, sizeof(discard), 0) > 0) {
	}
}

static console_rx_hook_t rx_hook;

void console_set_rx_hook(console_rx_hook_t hook)
{
	rx_hook = hook;
}

/*
 * Waits for Enter while logs are flowing normally; switches into CLI mode
 * once it sees one, then goes back to waiting once run_cli() returns.
 *
 * Reads straight from the USB-Serial/JTAG driver, not stdin: the VFS
 * layer turns every received '\r' into '\n' (set up in console_init()
 * for linenoise), which is right for typing but would corrupt binary
 * frames for the rx hook. stdin is unbuffered, so nothing is left
 * stranded in a stdio buffer when run_cli() switches over to it.
 *
 * The read returns as soon as any bytes are in the driver's ring
 * buffer, so a frame is handed on within one USB packet's time.
 */
void console_task(void *arg)
{
	uint8_t buf[64];

	while (1) {
		int n = usb_serial_jtag_read_bytes(buf, sizeof(buf), portMAX_DELAY);
		for (int i = 0; i < n; i++) {
			if (rx_hook && rx_hook(buf[i])) {
				continue;
			}
			if (buf[i] == '\n' || buf[i] == '\r') {
				/* Rest of buf is dropped: it's typing that
				 * raced the prompt. */
				run_cli();
				break;
			}
		}
	}
}
