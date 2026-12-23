/* The computer's firmware. FreeRTOS runs three tasks on two cores, wherever there
 * is room:
 *
 *   clock    priority 3  moves the time on every second
 *   shell    priority 2  the command line on the UART
 *   display  priority 1  draws the text and the clock (started by board_init) */
#include "FreeRTOS.h"
#include "task.h"
#include "board.h"
#include "clock.h"
#include "shell.h"

int main( void )
{
    TaskHandle_t shell;

    board_init();
    con_puts( "\n6502 computer, 2 x 25 MHz\nFreeRTOS " tskKERNEL_VERSION_NUMBER "\n" );

    xTaskCreate( vClockTask, "clock", configMINIMAL_STACK_SIZE, NULL, 3, NULL );
    xTaskCreate( vShellTask, "shell", configMINIMAL_STACK_SIZE * 3, NULL, 2, &shell );
    con_set_reader( shell );
    vTaskStartScheduler();
    return 0;                               /* never gets here */
}
