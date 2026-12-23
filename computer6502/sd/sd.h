/* The SD card (sd.s): whole sectors of 512 bytes. All return 0 = good. Only one
 * task at a time may use it. */
#ifndef SD_H
#define SD_H
#include <stdint.h>
extern uint32_t sd_lba;                     /* the sector to read or write */
uint8_t sd_init( void );
uint8_t __fastcall__ sd_read( void * buf );
uint8_t __fastcall__ sd_write( const void * buf );
#endif
