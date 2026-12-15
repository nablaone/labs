/* Extra FreeRTOS settings for this lesson (included by common/FreeRTOSConfig.h). */

/* uxTaskGetSystemState(): the list of tasks behind the `tasks` and `top` commands. */
#define configUSE_TRACE_FACILITY            1

/* Run-time stats: the kernel adds up how long each task ran, reading this
 * clock at every context switch. The OS's 50 Hz frame counter is enough. */
#define configGENERATE_RUN_TIME_STATS       1
#define configRUN_TIME_COUNTER_TYPE         uint32_t
#define portCONFIGURE_TIMER_FOR_RUN_TIME_STATS()
uint32_t ulBoardRunTimeCounter( void );
#define portGET_RUN_TIME_COUNTER_VALUE()    ulBoardRunTimeCounter()

/* `suspend` and `resume`, which find tasks by name. */
#define INCLUDE_vTaskSuspend                1
#define INCLUDE_xTaskGetHandle              1
