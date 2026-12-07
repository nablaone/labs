#pragma once

/*
 * Accessory layer: the part of a decoder that decides which DCC
 * accessory commands are *ours* and acts on them (primer section 7,
 * "address matching"). Today it drives one thing, the test semafor, as
 * a 2-aspect signal on one address:
 *
 *   ACC <SEM_DCC_ADDRESS> red   (R=0)  ->  S1  red    "Stop"
 *   ACC <SEM_DCC_ADDRESS> green (R=1)  ->  S2  green  "line speed"
 *
 * which is what a 2-state signal or turnout article on the PIKO
 * SmartControl sends. See ../docs/smartcontrol-accessories.md.
 */

/* Sets the address from SEM_DCC_ADDRESS (node_config.h). */
void acc_init(void);

/* Reads dcc_receive_accessory() forever and switches the semafor. */
void acc_task(void *arg);

/* Registers the "acc" CLI command (status, address change). */
void acc_register_cli_commands(void);
