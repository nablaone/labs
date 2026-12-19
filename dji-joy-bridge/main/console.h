#pragma once

#include <stdbool.h>
#include <stdint.h>

/* esp_console/linenoise setup plus the built-in "help"/"version"/"exit"
 * commands. Other modules register their own commands after this
 * returns. */
void console_init(void);

/* Waits for Enter on the USB console while logs flow normally; switches
 * into an interactive CLI (silencing logs) once it sees one, then goes
 * back to waiting once the user types "exit". */
void console_task(void *arg);

/* Bytes that arrive while the CLI is closed go to this hook first (raw,
 * straight from the USB driver, no line-ending translation). If it
 * returns true the byte is consumed; otherwise Enter opens the CLI and
 * anything else is ignored. Lets a binary protocol share the port. */
typedef bool (*console_rx_hook_t)(uint8_t b);
void console_set_rx_hook(console_rx_hook_t hook);
