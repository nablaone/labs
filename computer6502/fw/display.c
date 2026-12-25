/* The display task: draws everything on the screen.
 *
 * Two layers on the 320x200 screen:
 *   - a 40x25 text terminal, fed by the ring in shared.h;
 *   - an analog clock in the top right corner, on top of the text: the text's
 *     10x10 cells there are kept in memory but never drawn.
 *
 * The GPU can't scroll or read its memory back. So the terminal keeps the
 * text (`text`) and what is on the screen now (`shown`), and after a scroll
 * redraws only the cells that differ. */
#include <string.h>
#include "FreeRTOS.h"
#include "task.h"
#include "hw.h"
#include "shared.h"

/* Only one task runs this file and nothing in it is recursive: static locals are
 * safe, and on a 6502 much faster than locals on the C stack. */
#pragma static-locals( on )

#define COLS        40
#define ROWS        25
#define CLK_COL     30          /* the clock's cells: columns 30-39, rows 0-9 */
#define CLK_ROWS    10
#define CX          280         /* centre of the clock, pixels */
#define CY          40

volatile uint8_t scr_ring[ 256 ];
volatile uint8_t scr_head, scr_tail;
volatile uint8_t clk_h, clk_m, clk_s, clk_seq;
volatile uint8_t scr_sleeps;

static char text[ ROWS * COLS ], shown[ ROWS * COLS ];
static uint8_t col, row;
static uint8_t dirty;           /* text and shown differ: redraw when there is time */

/* ---- the GPU --------------------------------------------------------------- */

static void gpu_idle( void )
{
    while( GPU_STATUS & GPU_BUSY ) { }
}

/* The FIFO holds 256 commands: leave room for a full row of text. */
static void gpu_room( void )
{
    while( GPU_WAITING > 200 ) { }
}

/* ---- the terminal ------------------------------------------------------------ */

static uint8_t visible( uint8_t r )         /* columns of row r not under the clock */
{
    return r < CLK_ROWS ? CLK_COL : COLS;
}

static void at( uint8_t r, uint8_t c )
{
    static uint16_t x;

    x = ( uint16_t ) c << 3;
    GPU_X0L = ( uint8_t ) x;
    GPU_X0H = x >> 8;
    GPU_Y0 = r << 3;
}

static void draw_cell( uint8_t c )          /* at the cursor position */
{
    if( col < visible( row ) )
    {
        gpu_room();
        at( row, col );
        GPU_CHAR = c;
    }
}

static void redraw( void )
{
    uint8_t r, c, n, there;
    char * t = text;
    char * s = shown;

    for( r = 0; r < ROWS; r++ )
    {
        n = visible( r );
        gpu_room();
        there = 0xFF;                       /* the column where the GPU's x0 is now */
        for( c = 0; c < n; c++ )
        {
            if( t[ c ] != s[ c ] )
            {
                s[ c ] = t[ c ];
                if( there != c ) at( r, c );
                GPU_CHAR = t[ c ];
                there = c + 1;              /* x0 moved on by itself */
            }
        }
        t += COLS;
        s += COLS;
    }
    dirty = 0;
}

/* Put a character at the cursor position. (Written with pointers: cc65 2.18's
 * optimizer crashes on the same thing written as shown[ i ] != c.) */
static void set_cell( uint8_t c )
{
    uint16_t i = ( uint16_t ) row * COLS + col;
    char * t = text + i;
    char * s = shown + i;

    *t = c;
    if( dirty ) return;                     /* redraw() will bring it */
    if( *s == c ) return;
    *s = c;
    draw_cell( c );
}

static void newline( void )
{
    col = 0;
    if( row < ROWS - 1 ) { row++; return; }
    memmove( text, text + COLS, ( ROWS - 1 ) * COLS );
    memset( text + ( ROWS - 1 ) * COLS, ' ', COLS );
    dirty = 1;
}

static void put( uint8_t c )
{
    set_cell( ' ' );                        /* the cursor goes away */
    if( c == '\n' )       newline();
    else if( c == '\b' )  { if( col ) col--; }
    else if( c == '\f' )
    {
        memset( text, ' ', sizeof( text ) );
        col = row = 0;
        dirty = 1;
    }
    else if( c >= ' ' && c < 0x7F )
    {
        set_cell( c );
        if( ++col == COLS ) newline();
    }
    set_cell( '_' );
}

/* ---- the clock ----------------------------------------------------------------- */

/* sin( 2 pi i / 60 ) * 127, halves rounded away from 0: one entry per minute mark */
static const int8_t sine[ 60 ] =
{
       0,   13,   26,   39,   52,   64,   75,   85,   94,  103,
     110,  116,  121,  124,  126,  127,  126,  124,  121,  116,
     110,  103,   94,   85,   75,   64,   52,   39,   26,   13,
       0,  -13,  -26,  -39,  -52,  -64,  -75,  -85,  -94, -103,
    -110, -116, -121, -124, -126, -127, -126, -124, -121, -116,
    -110, -103,  -94,  -85,  -75,  -64,  -52,  -39,  -26,  -13
};

static int8_t px, py;           /* point()'s result, from the centre */

/* The point at radius r in the direction of minute mark m (0 = up, clockwise). */
static void point( uint8_t m, uint8_t r )
{
    px = ( int8_t ) ( ( ( int ) sine[ m ] * r + 64 ) >> 7 );
    m += 45;                                /* -cos( a ) = sin( a - 90 degrees ) */
    if( m >= 60 ) m -= 60;
    py = ( int8_t ) ( ( ( int ) sine[ m ] * r + 64 ) >> 7 );
}

static void line( int8_t xa, int8_t ya, int8_t xb, int8_t yb )
{
    static uint16_t x;

    x = CX + xa;  GPU_X0L = ( uint8_t ) x;  GPU_X0H = x >> 8;
    GPU_Y0 = CY + ya;
    x = CX + xb;  GPU_X1L = ( uint8_t ) x;  GPU_X1H = x >> 8;
    GPU_Y1_LINE = CY + yb;                  /* this write draws it */
}

static void hand( uint8_t m, uint8_t r, uint8_t thick )
{
    point( m, r );
    line( 0, 0, px, py );
    if( thick )                             /* three lines side by side */
    {
        line( 1, 0, px, py );
        line( 0, 1, px, py );
    }
}

static void face( void )
{
    uint8_t m, next, r;
    int8_t x, y;

    for( m = 0; m < 60; m++ )
    {
        gpu_room();
        point( m, 38 );
        x = px;  y = py;
        next = m == 59 ? 0 : m + 1;
        point( next, 38 );
        line( x, y, px, py );               /* the rim, a piece per minute */
        if( m % 5 == 0 )
        {
            r = m % 15 == 0 ? 31 : 34;      /* longer marks at 12, 3, 6 and 9 */
            point( m, 36 );
            x = px;  y = py;
            point( m, r );
            line( x, y, px, py );
        }
    }
}

static uint8_t clk_drawn;                   /* clk_seq of the time on the screen */
static uint8_t hh, hm, hs;                  /* the hands on the screen, minute marks */

static void hands( void )
{
    hand( hh, 17, 1 );
    hand( hm, 26, 1 );
    hand( hs, 29, 0 );
}

/* Erase the old hands and draw the new ones. The GPU draws in the order of the
 * commands, but MODE counts when a command is sent: no waiting is needed for it. */
static void clock_update( void )
{
    static uint8_t seq, h, m, s;

    taskENTER_CRITICAL();
    seq = clk_seq;
    h = clk_h;  m = clk_m;  s = clk_s;
    taskEXIT_CRITICAL();

    gpu_idle();
    GPU_MODE = MODE_ERASE;
    hands();
    gpu_idle();
    GPU_MODE = MODE_OPAQUE;
    while( h >= 12 ) h -= 12;
    hh = h * 5 + m / 12;
    hm = m;
    hs = s;
    hands();
    clk_drawn = seq;
}

/* ---------------------------------------------------------------------------------- */

static uint8_t ready;

static void put_next( void )
{
    put( scr_ring[ scr_tail ] );
    scr_tail++;                             /* only now is the place free */
}

static void init( void )
{
    uint8_t r, c;
    char * s;

    GPU_MODE = MODE_OPAQUE;
    memset( text, ' ', sizeof( text ) );
    /* The boot ROM's text is on the screen, and first in the ring (board_init). Take in
     * what is there without drawing, then draw all 1000 cells once: the text that is
     * already there doesn't change, and anything else on the screen goes away. */
    dirty = 1;
    while( scr_tail != scr_head ) put_next();
    memcpy( shown, text, sizeof( shown ) );
    s = shown;
    for( r = 0; r < ROWS; r++ )
    {
        gpu_room();
        at( r, 0 );
        for( c = 0; c < COLS; c++ ) GPU_CHAR = r < CLK_ROWS && c >= CLK_COL ? ' ' : *s++;
        if( r < CLK_ROWS ) s += COLS - CLK_COL;
    }
    dirty = 0;
    gpu_idle();
    face();
    clock_update();
    set_cell( '_' );
    ready = 1;
}

void vDisplayTask( void * pv )
{
    ( void ) pv;
    init();
    for( ;; )
    {
        if( clk_seq != clk_drawn ) clock_update();
        else if( scr_tail != scr_head ) put_next();
        else if( dirty ) redraw();
        else
        {
            scr_sleeps = 1;                 /* first say so, then look once more */
            if( clk_seq == clk_drawn && scr_tail == scr_head )
                ulTaskNotifyTake( pdTRUE, portMAX_DELAY );
            scr_sleeps = 0;
            vTaskDelay( 1 );                /* let more text come: fewer task switches */
        }
    }
}

/* After a crash: the task has stopped, perhaps halfway through something. */
void display_flush( void )
{
    if( !ready ) init();
    gpu_idle();
    GPU_MODE = MODE_OPAQUE;
    while( scr_tail != scr_head ) put_next();
    memset( shown, 0, sizeof( shown ) );    /* nothing is certain: draw it all */
    redraw();
}
