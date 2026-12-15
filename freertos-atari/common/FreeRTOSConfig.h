#ifndef FREERTOS_CONFIG_H
#define FREERTOS_CONFIG_H

/* A lesson can add or change settings in its own lesson_config.h: common.mk
 * defines LESSON_CONFIG when that file exists. Settings below that a lesson
 * may change are wrapped in #ifndef. */
#ifdef LESSON_CONFIG
    #include "lesson_config.h"
#endif

/* Atari 800, PAL: the CPU runs at 1.77 MHz; POKEY's "64 kHz" clock is the
 * machine clock / 28. The tick is a POKEY timer IRQ at 10 Hz (see port.c). */
#define configCPU_CLOCK_HZ              ( 1773447UL )
#define configPOKEY_CLOCK_HZ            ( 63337UL )
#define configTICK_RATE_HZ              ( ( TickType_t ) 10 )
#define configTICK_TYPE_WIDTH_IN_BITS   TICK_TYPE_WIDTH_16_BITS

/* The kernel's default uses uint64_t, which cc65 doesn't have. */
#define pdMS_TO_TICKS( ms )             ( ( TickType_t ) ( ( ( uint32_t ) ( ms ) * configTICK_RATE_HZ ) / 1000U ) )

#define configUSE_PREEMPTION            1
#define configUSE_TIME_SLICING          1
#define configUSE_PORT_OPTIMISED_TASK_SELECTION 0
#define configUSE_IDLE_HOOK             0
#define configUSE_TICK_HOOK             0
#define configMAX_PRIORITIES            ( 4 )
#define configMAX_TASK_NAME_LEN         ( 8 )
#define configSTACK_DEPTH_TYPE          uint16_t    /* StackType_t is 8-bit */
#define configMINIMAL_STACK_SIZE        ( 256 )     /* bytes: C stack + saved context */
#ifndef configTOTAL_HEAP_SIZE
    #define configTOTAL_HEAP_SIZE       ( 4096 )
#endif
#define configSUPPORT_DYNAMIC_ALLOCATION 1
#define configSUPPORT_STATIC_ALLOCATION 0
#define configUSE_MUTEXES               0
#define configUSE_COUNTING_SEMAPHORES   0
#define configUSE_TIMERS                0
#define configQUEUE_REGISTRY_SIZE       0
#ifndef configUSE_TRACE_FACILITY
    #define configUSE_TRACE_FACILITY    0
#endif
#define configCHECK_FOR_STACK_OVERFLOW  2
#define configUSE_MALLOC_FAILED_HOOK    1

#define INCLUDE_vTaskDelay              1
#define INCLUDE_vTaskDelete             1
#define INCLUDE_xTaskDelayUntil         1
#define INCLUDE_uxTaskGetStackHighWaterMark 1

void vAssertCalled( const char * file, int line );
#define configASSERT( x )    if( ( x ) == 0 ) vAssertCalled( __FILE__, __LINE__ )

#endif
