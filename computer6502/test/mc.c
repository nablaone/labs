/* Multicore test: does the hardware do what an operating system on two cores
 * needs? No FreeRTOS here. A program image like the firmware:
 *
 *     make mctest       on the board: runs it again and again
 *     make sim          in simulation: once
 *
 * Core 0 runs the tests and prints. Core 1 waits for a job number in shared
 * RAM, does the job and writes 0. */
#include "hw.h"

/* test/mc_asm.s, port/smp.s */
extern volatile uint8_t counter[ 3 ], byte, buf[ 256 ], bells[ 2 ], ticks[ 2 ], uarts[ 2 ];
extern volatile uint8_t smp_owner[ 2 ];
void __fastcall__ race( uint8_t n );
void __fastcall__ locked( uint8_t n );
void __fastcall__ inc_n( uint8_t n );
void __fastcall__ dec_n( uint8_t n );
void __fastcall__ incx_n( uint8_t n );
void __fastcall__ decx_n( uint8_t n );
uint8_t __fastcall__ private( uint8_t seed );
void __fastcall__ fill( uint8_t seed );
uint8_t __fastcall__ verify( uint8_t seed );
void work( void );
void hammer( void );
void wai( void );
void wai_masked( void );
uint8_t take( void );
void __fastcall__ skew( uint8_t n );
void smp_init( void );
uint8_t smp_core( void );
void __fastcall__ smp_take( uint8_t lock );
void __fastcall__ smp_give( uint8_t lock );

#define SEI()   __asm__( "sei" )
#define CLI()   __asm__( "cli" )

enum { J_NONE, J_ID, J_PRIVATE, J_FILL, J_VERIFY, J_RACE, J_INC, J_DEC, J_INCX, J_DECX, J_LOCKED,
       J_NEST, J_COUNT, J_PING, J_MASKED, J_TICKS, J_WAI, J_WAIMASK, J_MAIL, J_HAMMER, J_SOAK, J_TAKE, J_TAKEIRQ, J_MEET };

static volatile uint8_t job, result, go, mail, seen, inside, clash, turns[ 2 ];

/* ---- output: UART and screen ------------------------------------------------------- */

static uint8_t row;

static void line_start( void )
{
    uint8_t i;

    GPU_MODE = MODE_OPAQUE;
    GPU_X0L = 0; GPU_X0H = 0; GPU_Y0 = row;
    for( i = 0; i < 40; i++ ) GPU_CHAR = ' ';
    while( GPU_STATUS & GPU_BUSY ) { }
    GPU_X0L = 0; GPU_X0H = 0;
}

static void putch( char c )
{
    if( UART_LSR & LSR_DR ) SYS_RESET = RESET_KEY;  /* somebody typed: back to the boot ROM */
    while( !( UART_LSR & LSR_THRE ) ) { }
    UART_DATA = c;
    if( c == '\n' )
    {
        row = row == 192 ? 0 : row + 8;
        line_start();
    }
    else if( c != '\r' ) GPU_CHAR = c;
}

static void print( const char * s )
{
    for( ; *s; s++ )
    {
        if( *s == '\n' ) putch( '\r' );
        putch( *s );
    }
}

static void printu( uint16_t v )
{
    char b[ 6 ];
    uint8_t i = 5;

    b[ 5 ] = 0;
    do { b[ --i ] = '0' + v % 10; v /= 10; } while( v );
    print( b + i );
}

/* ---- helpers -------------------------------------------------------------------------- */

static uint16_t failures;

static void check( uint8_t ok, const char * name )
{
    print( ok ? "ok   " : "FAIL " );
    print( name );
    print( "\n" );
    if( !ok ) failures++;
}

static uint16_t now( void )                 /* 100 us steps; core 0 only */
{
    uint8_t lo = TIM_COUNT( 0 );
    return lo | ( uint16_t ) TIM_COUNT( 1 ) << 8;
}

static void delay( uint16_t t )
{
    uint16_t from = now();
    while( ( uint16_t ) ( now() - from ) < t ) { }
}

static void core1_start( void ) { SYS_CORES = 3; }
static void core1_stop( void )  { SYS_CORES = 1; }

static void start( uint8_t j )
{
    result = 0;
    job = j;
}

/* Wait for core 1's job. If it hangs, say so and restart core 1. */
static uint8_t finish( void )
{
    uint16_t from = now();

    while( job )
    {
        if( ( uint16_t ) ( now() - from ) > 20000 )     /* 2 s */
        {
            print( "FAIL core 1 hangs in job " ); printu( job ); print( "\n" );
            failures++;
            core1_stop();
            job = J_NONE;
            smp_init();
            core1_start();
            return 0;
        }
    }
    return 1;
}

static void clear_counter( void )
{
    counter[ 0 ] = counter[ 1 ] = counter[ 2 ] = 0;
}

static uint16_t count16( void )
{
    return counter[ 0 ] | ( uint16_t ) counter[ 1 ] << 8;
}

/* ---- what both cores do in some tests ------------------------------------------------------ */

/* Take both locks, nested and repeatedly, and look for the other core inside. */
static void nest( uint8_t me )
{
    uint16_t i;

    SEI();
    for( i = 0; i < 300; i++ )
    {
        smp_take( 1 );
        smp_take( 0 );
        smp_take( 1 );
        inside++;
        if( inside != 1 || smp_owner[ 0 ] != me || smp_owner[ 1 ] != me ) clash = 1;
        smp_give( 1 );
        smp_give( 0 );                      /* lock 1 is still taken once */
        if( inside != 1 || smp_owner[ 1 ] != me ) clash = 1;
        inside--;
        smp_give( 1 );
    }
}

/* Take the lock as often as possible until core 0 says stop. */
static void count_turns( uint8_t me )
{
    SEI();
    while( go )
    {
        smp_take( 0 );
        if( ++turns[ me ] == 0 ) turns[ me ] = 255;
        smp_give( 0 );
        if( me == 0 && turns[ 0 ] >= 200 ) go = 0;
    }
}

/* Both cores reach for a free lock at the same moment, a little earlier or later
 * each time. Only one may get it. (In normal use they hardly ever meet like this:
 * a lock that isn't atomic passes all the other tests.) */
static void meet( uint8_t me )
{
    uint8_t i, next, d;

    SEI();
    for( i = 0; i != 240; i = next )
    {
        next = i + 1;                       /* worked out before the start signal */
        d = me ? 20 : i % 40;
        if( me == 0 )
        {
            while( seen != i ) { }          /* core 1 is ready for round i */
            go = next;
        }
        else
        {
            seen = i;
            while( go != next ) { }
        }
        skew( d );
        while( !take() ) { }
        inside++;
        skew( 20 );
        if( inside != 1 ) clash++;
        inside--;
        byte = 1;
    }
}

/* Everything at once: locked counting, with doorbells to the other core going
 * back and forth and interrupts on. */
static void soak( uint8_t me )
{
    uint8_t i;
    uint8_t other = me ^ 1;

    INT_ENABLE( me ) = INT_BELL;
    CLI();
    for( i = 0; i < 100; i++ )
    {
        INT_RING = 1 << other;
        locked( 5 );
        if( private( i ) ) clash = 1;
    }
    SEI();
}

/* ---- core 1 ------------------------------------------------------------------------------------ */

void display_main( void )                   /* the name crt0.s calls */
{
    uint8_t i;

    for( ;; )
    {
        while( job == J_NONE ) { }
        switch( job )
        {
            case J_ID:      result = smp_core() + 0x40; break;
            case J_PRIVATE: for( i = 0; i < 100; i++ ) result |= private( i ^ 0xA5 ); break;
            case J_FILL:    fill( 0x3C ); break;
            case J_VERIFY:  result = verify( 0x99 ); break;
            case J_RACE:    race( 200 ); race( 200 ); break;
            case J_INC:     for( i = 0; i < 9; i++ ) inc_n( 251 ); break;
            case J_DEC:     for( i = 0; i < 9; i++ ) dec_n( 251 ); break;
            case J_INCX:    for( i = 0; i < 9; i++ ) incx_n( 251 ); break;
            case J_DECX:    for( i = 0; i < 9; i++ ) decx_n( 251 ); break;
            case J_LOCKED:  for( i = 0; i < 10; i++ ) locked( 200 ); break;
            case J_NEST:    nest( 1 ); break;
            case J_COUNT:   count_turns( 1 ); break;

            case J_PING:                    /* answer every bell with a bell */
                INT_ENABLE( 1 ) = INT_BELL;
                CLI();
                for( i = 0; i != 200; i++ )
                {
                    while( bells[ 1 ] == i ) { }
                    INT_RING = 1;
                }
                SEI();
                break;

            case J_MASKED:                  /* the bell waits while I is set */
                SEI();
                INT_ENABLE( 1 ) = INT_BELL;
                go = 1;
                while( go ) { }
                result = bells[ 1 ];
                CLI();
                __asm__( "nop" );
                SEI();
                break;

            case J_TICKS:
                CLI();
                while( go ) { }
                SEI();
                break;

            case J_WAI:                     /* asleep until the bell */
                INT_ENABLE( 1 ) = INT_BELL;
                CLI();
                go = 1;
                wai();
                SEI();
                break;

            case J_WAIMASK:                 /* wakes up, but no interrupt is taken */
                SEI();
                INT_ENABLE( 1 ) = INT_BELL;
                go = 1;
                wai_masked();
                result = 0x80 | bells[ 1 ];
                INT_ANSWER = 2;
                break;

            case J_MAIL:                    /* how an idle task sleeps: no wake-up may be lost */
                INT_ENABLE( 1 ) = INT_BELL;
                while( seen != 250 )
                {
                    SEI();
                    if( mail == seen ) wai_masked();
                    CLI();
                    __asm__( "nop" );
                    if( mail != seen ) seen++;
                }
                SEI();
                break;

            case J_TAKEIRQ:                 /* wait for a lock with interrupts on */
                CLI();
                /* fall through */
            case J_TAKE:                    /* the same, masked */
                INT_ENABLE( 1 ) = INT_BELL;
                go = 1;
                result = 0x80 | take();
                SEI();
                break;

            case J_MEET:    meet( 1 ); break;
            case J_HAMMER:  hammer(); break;            /* never returns */
            case J_SOAK:    soak( 1 ); break;
        }
        INT_ENABLE( 1 ) = 0;
        job = J_NONE;
    }
}

/* ---- the tests ------------------------------------------------------------------------------------ */

static void test_basics( void )
{
    uint8_t i, bad = 0;

    start( J_ID );
    check( finish() && result == 0x41 && smp_core() == 0, "each core knows its number" );

    start( J_PRIVATE );
    for( i = 0; i < 100; i++ ) bad |= private( i );
    check( finish() && !result && !bad, "own zero page and stack" );

    start( J_FILL );
    bad = !finish() || verify( 0x3C );
    fill( 0x99 );
    start( J_VERIFY );
    check( finish() && !bad && !result, "shared RAM, both directions" );
}

static void test_atomic( void )
{
    uint8_t i, ok;
    uint16_t n;

    clear_counter();
    start( J_RACE );
    race( 200 ); race( 200 );
    finish();
    n = count16();
    check( n < 800, "without a lock, updates get lost" );
    print( "     " ); printu( n ); print( " of 800\n" );

    byte = 7;
    start( J_INC );
    for( i = 0; i < 9; i++ ) inc_n( 251 );
    ok = finish() && byte == ( uint8_t ) ( 7 + 18 * 251 );
    start( J_DEC );
    for( i = 0; i < 9; i++ ) inc_n( 251 );
    check( finish() && ok && byte == ( uint8_t ) ( 7 + 18 * 251 ), "INC and DEC are atomic" );

    start( J_INCX );
    for( i = 0; i < 9; i++ ) decx_n( 251 );
    ok = finish() && byte == ( uint8_t ) ( 7 + 18 * 251 );
    start( J_DECX );
    for( i = 0; i < 9; i++ ) decx_n( 251 );
    check( finish() && ok && byte == 7, "INC and DEC indexed" );
}

static void test_locks( void )
{
    uint8_t i;
    uint16_t t;

    clear_counter();
    t = now();
    start( J_LOCKED );
    for( i = 0; i < 10; i++ ) locked( 200 );
    finish();
    t = now() - t;
    check( count16() == 4000 && counter[ 2 ] == 0, "a lock: 4000 of 4000" );
    print( "     " ); printu( t / 40 ); print( " us each\n" );

    inside = clash = 0;
    start( J_NEST );
    nest( 0 );
    check( finish() && !clash && !inside && smp_owner[ 0 ] == 0xFF && smp_owner[ 1 ] == 0xFF,
           "two locks, nested and repeated" );

    turns[ 0 ] = turns[ 1 ] = 0;
    go = 1;
    start( J_COUNT );
    while( !turns[ 1 ] ) { }                /* core 1 is in the race */
    count_turns( 0 );
    check( finish() && turns[ 1 ] >= 50, "neither core starves at a lock" );
    print( "     core 0 " ); printu( turns[ 0 ] ); print( ", core 1 " ); printu( turns[ 1 ] ); print( "\n" );
}

static void test_bells( void )
{
    uint8_t i, ok;
    uint16_t t;

    bells[ 0 ] = bells[ 1 ] = 0;
    INT_ENABLE( 0 ) = INT_BELL;
    CLI();
    INT_RING = 1;
    __asm__( "nop" );
    check( bells[ 0 ] == 1 && bells[ 1 ] == 0, "a core rings itself" );

    bells[ 0 ] = 0;
    start( J_PING );
    t = now();
    for( i = 0; i != 200; i++ )
    {
        INT_RING = 2;
        while( bells[ 0 ] == i ) if( ( uint16_t ) ( now() - t ) > 10000 ) break;
    }
    t = now() - t;
    ok = finish();
    check( ok && bells[ 0 ] == 200 && bells[ 1 ] == 200, "200 bells there and back" );
    print( "     " ); printu( t >> 1 ); print( " us each round\n" );

    bells[ 1 ] = 0;
    go = 0;
    start( J_MASKED );
    while( !go ) { }
    INT_RING = 2;
    INT_RING = 2;                           /* twice: still one interrupt */
    delay( 2 );
    ok = INT_ACTIVE( 1 ) == INT_BELL && INT_ACTIVE( 0 ) == 0;
    go = 0;
    check( finish() && ok && result == 0 && bells[ 1 ] == 1, "a masked bell waits, then rings once" );

    INT_RING = 2;                           /* not enabled for core 1 now */
    ok = INT_ACTIVE( 1 ) == 0 && INT_RING == 2;
    INT_ANSWER = 2;
    check( ok && INT_RING == 0, "a disabled bell stays silent" );
    INT_ENABLE( 0 ) = 0;
    INT_RING = 3;
    INT_ANSWER = 1;
    ok = INT_RING == 2;
    INT_RING = 1;
    INT_ANSWER = 2;
    ok = ok && INT_RING == 1;
    INT_ANSWER = 1;
    check( ok && INT_RING == 0, "each bell is answered by itself" );
    SEI();
    INT_ENABLE( 0 ) = 0;
}

static void test_routing( void )
{
    uint8_t ok;

    ticks[ 0 ] = ticks[ 1 ] = uarts[ 0 ] = uarts[ 1 ] = 0;
    TIM_PERIOD_L = ( uint8_t ) 25199;       /* 1 ms */
    TIM_PERIOD_M = 25199 >> 8;
    TIM_PERIOD_H = 0;
    TIM_ACK = 0;
    go = 1;
    INT_ENABLE( 0 ) = INT_BELL;
    CLI();
    INT_ENABLE( 1 ) = INT_TIMER;
    start( J_TICKS );
    TIM_CTRL = TIM_RUN;
    delay( 505 );
    go = 0;
    ok = finish();
    TIM_CTRL = 0;
    TIM_ACK = 0;
    check( ok && ticks[ 1 ] >= 49 && ticks[ 1 ] <= 51 && ticks[ 0 ] == 0, "timer to core 1: 50 ms, 50 ticks" );

    go = 1;
    INT_ENABLE( 1 ) = INT_UART;
    start( J_TICKS );
    while( !( UART_LSR & LSR_TEMT ) ) { }
    UART_IER = 2;                           /* "ready to send": pending at once */
    delay( 2 );
    go = 0;
    check( finish() && uarts[ 1 ] == 1 && uarts[ 0 ] == 0, "UART to core 1" );
    SEI();
    INT_ENABLE( 0 ) = 0;
}

static uint16_t time_work( void )
{
    uint16_t t = now();
    work(); work(); work();
    return now() - t;
}

static void test_wai( void )
{
    uint16_t alone, asleep, busy;
    uint8_t ok;

    core1_stop();
    alone = time_work();
    core1_start();

    bells[ 1 ] = 0;
    go = 0;
    start( J_WAI );
    while( !go ) { }
    delay( 1 );
    asleep = time_work();
    ok = job == J_WAI;                      /* still asleep */
    INT_RING = 2;
    ok = finish() && ok && bells[ 1 ] == 1;
    busy = time_work();                     /* core 1 looks for a job all the time */
    check( ok, "WAI sleeps until the bell" );
    check( asleep <= alone + 2, "a sleeping core leaves the bus alone" );
    print( "     core 0's speed: other core asleep " ); printu( ( uint16_t ) ( 100UL * alone / asleep ) );
    print( "%\n     other core busy " ); printu( ( uint16_t ) ( 100UL * alone / busy ) ); print( "%\n" );

    bells[ 1 ] = 0;
    go = 0;
    start( J_WAIMASK );
    while( !go ) { }
    delay( 1 );
    INT_RING = 2;
    check( finish() && result == 0x80 && bells[ 1 ] == 0, "WAI with interrupts masked only wakes" );

    mail = seen = 0;
    start( J_MAIL );
    while( job && mail != 250 )
    {
        uint16_t t = now();
        uint8_t d = mail & 31;
        while( d-- ) { }                    /* a different moment every time */
        mail++;
        INT_RING = 2;
        while( seen != mail && ( uint16_t ) ( now() - t ) < 1000 ) { }
        if( seen != mail ) break;
    }
    ok = mail == 250 && seen == 250;
    if( !ok ) { mail = seen = 250; INT_RING = 2; }
    check( finish() && ok, "250 messages, no wake-up lost" );
}

static void test_take( void )
{
    uint16_t alone, waiting;
    uint8_t ok;

    byte = 1;
    ok = take();
    check( ok && byte == 0, "TAKE a free lock" );

    core1_stop();
    alone = time_work();
    core1_start();
    go = 0;
    start( J_TAKE );                        /* byte is 0: taken */
    while( !go ) { }
    delay( 1 );
    waiting = time_work();
    byte = 0;                               /* a write, but not a release */
    buf[ 0 ] = 1;
    INT_RING = 2;                           /* masked: must not end the wait */
    delay( 2 );
    ok = job == J_TAKE;
    byte = 1;
    ok = finish() && ok && result == 0x81 && byte == 0;
    check( ok, "TAKE sleeps until the release" );
    check( waiting <= alone + 2, "a core waiting for a lock leaves the bus alone" );
    INT_ANSWER = 2;

    byte = 1;
    inside = clash = go = 0;
    seen = 255;
    start( J_MEET );
    meet( 0 );
    check( finish() && !clash, "both cores TAKE at the same moment" );
    byte = 0;

    bells[ 1 ] = 0;
    go = 0;
    start( J_TAKEIRQ );
    while( !go ) { }
    delay( 1 );
    INT_RING = 2;
    check( finish() && result == 0x80 && bells[ 1 ] == 1 && byte == 0, "an interrupt ends the wait" );
}

static void test_stop( void )
{
    uint8_t i, bad = 0;

    fill( 0x66 );
    start( J_HAMMER );
    for( i = 0; i < 200; i++ )
    {
        uint8_t d = i & 15;
        core1_start();
        while( d-- ) { }
        core1_stop();
        bad |= verify( 0x66 );
    }
    job = J_NONE;
    core1_start();
    start( J_ID );
    check( finish() && !bad && result == 0x41, "stop and restart core 1, 200 times" );
}

static void test_soak( void )
{
    uint8_t ok;

    clear_counter();
    clash = 0;
    bells[ 0 ] = bells[ 1 ] = 0;
    start( J_SOAK );
    soak( 0 );
    ok = finish();
    INT_ENABLE( 0 ) = 0;
    INT_ANSWER = 3;
    check( ok && !clash && count16() == 1000 && bells[ 0 ] > 20 && bells[ 1 ] > 20, "locks, bells and memory at once" );
}

int main( void )
{
    uint16_t pass = 0;

    UART_LCR = LCR_DLAB | LCR_8N1;
    UART_DLL = UART_DIVISOR;
    UART_DLM = 0;
    UART_LCR = LCR_8N1;
    UART_IER = 0;
    job = J_NONE;
    smp_init();
    line_start();
    core1_start();
    for( ;; )
    {
        print( "\nMulticore test, pass " ); printu( ++pass ); print( "\n" );
        failures = 0;
        test_basics();
        test_atomic();
        test_locks();
        test_bells();
        test_routing();
        test_wai();
        test_take();
        test_stop();
        test_soak();
        if( failures ) { print( "FAIL: " ); printu( failures ); print( " tests\n" ); }
        else print( "PASS\n" );
    }
}
