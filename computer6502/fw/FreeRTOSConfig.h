#ifndef FREERTOS_CONFIG_H
#define FREERTOS_CONFIG_H
#include <stdint.h>

#define configCPU_CLOCK_HZ              ( 25200000UL )
#define configTICK_RATE_HZ              ( ( TickType_t ) 100 )
#define configTICK_TYPE_WIDTH_IN_BITS   TICK_TYPE_WIDTH_16_BITS     /* wraps every 11 minutes */

/* The kernel's default uses uint64_t, which cc65 doesn't have. */
#define pdMS_TO_TICKS( ms )             ( ( TickType_t ) ( ( ( uint32_t ) ( ms ) * configTICK_RATE_HZ ) / 1000U ) )

/* Two cores, one scheduler: any task runs on any core. Tasks of different
 * priorities may run at the same time. */
#define configNUMBER_OF_CORES           2
#define configRUN_MULTIPLE_PRIORITIES   1
#define configUSE_CORE_AFFINITY         0           /* cc65 can't compile it */
#define configUSE_PASSIVE_IDLE_HOOK     1           /* idle tasks sleep: port/port.c */

#define configUSE_PREEMPTION            1
#define configUSE_TIME_SLICING          1
#define configUSE_PORT_OPTIMISED_TASK_SELECTION 0
#define configUSE_IDLE_HOOK             1
#define configUSE_TICK_HOOK             0
#define configMAX_PRIORITIES            ( 4 )
#define configMAX_TASK_NAME_LEN         ( 8 )
#define configSTACK_DEPTH_TYPE          uint16_t    /* StackType_t is 8-bit */
#define configMINIMAL_STACK_SIZE        ( 256 )     /* bytes: C stack + saved context */
#define configTOTAL_HEAP_SIZE           ( 8192 )
#define configSUPPORT_DYNAMIC_ALLOCATION 1
#define configSUPPORT_STATIC_ALLOCATION 0
#define configUSE_TASK_NOTIFICATIONS    1
#define configUSE_MUTEXES               1
#define configUSE_COUNTING_SEMAPHORES   0
#define configUSE_TIMERS                0
#define configQUEUE_REGISTRY_SIZE       0
#define configCHECK_FOR_STACK_OVERFLOW  2
#define configUSE_MALLOC_FAILED_HOOK    1

/* For the commands `tasks` and `top`. Run time is counted in 100 us steps. */
#define configUSE_TRACE_FACILITY        1
#define configGENERATE_RUN_TIME_STATS   1
#define configRUN_TIME_COUNTER_TYPE     uint32_t
#define portCONFIGURE_TIMER_FOR_RUN_TIME_STATS()
uint32_t board_time_100us( void );
#define portGET_RUN_TIME_COUNTER_VALUE()    board_time_100us()

/* In the middle of a task switch, when the kernel has got its locks. */
void vBoardSwitch( void );
#define traceTASK_SWITCHED_OUT()        vBoardSwitch()

#define INCLUDE_vTaskDelay              1
#define INCLUDE_vTaskDelete             1
#define INCLUDE_xTaskDelayUntil         1
#define INCLUDE_uxTaskGetStackHighWaterMark 1
#define INCLUDE_xTaskGetSchedulerState  1

void vAssertCalled( const char * file, int line );
#define configASSERT( x )    if( ( x ) == 0 ) vAssertCalled( __FILE__, __LINE__ )
#endif
