`default_nettype none
`timescale 1ns/1ps

// Wishbone interconnect: the shared bus (whichever master the arbiter picked)
// to the slaves.
//
//   - the address decoder picks the slave from the address (the memory map);
//   - that slave alone sees STB; ADR, DAT and WE go to all of them;
//   - the read data and ACK come back from the selected slave only.
//
// Memory map (as the bus sees it; $0000-$01FF never get here, each core has
// its own - see cpu/cpu6502_wb.v):
//   $0000-$BFFF  RAM            48 KB; the screen is wherever the video's BASE
//                               register points (the firmware uses $A000)
//   $C000-$CFFF  FLASH          (through the cache)
//   $D000-$D7FF  I/O            $D200 UART, $D400 video, $D500 cache, $D600 system
//                               ($D700, the core ID, is inside each core: never here)
//   $D800-$FFFF  FLASH          vectors at $FFFA-$FFFF
//   anything else in I/O: the default slave answers ACK with $FF.
module wb_intercon (
    input  wire        clk,
    // from the arbiter
    input  wire        m_cyc,
    input  wire        m_stb,
    input  wire [15:0] m_adr,
    output reg  [7:0]  m_dat_o,
    output reg         m_ack,
    // slave selects
    output wire        ram_stb,
    output wire        flash_stb,
    output wire        uart_stb,
    output wire        video_stb,
    output wire        cache_stb,
    output wire        sys_stb,
    // slave answers
    input  wire [7:0]  ram_dat,   input wire ram_ack,
    input  wire [7:0]  flash_dat, input wire flash_ack,
    input  wire [7:0]  uart_dat,  input wire uart_ack,
    input  wire [7:0]  video_dat, input wire video_ack,
    input  wire [7:0]  cache_dat, input wire cache_ack,
    input  wire [7:0]  sys_dat,   input wire sys_ack
);
    wire req       = m_cyc & m_stb;
    wire sel_ram   = (m_adr <  16'hC000);
    wire sel_io    = (m_adr >= 16'hD000) && (m_adr < 16'hD800);
    wire sel_flash = (m_adr >= 16'hC000) && !sel_io;
    wire sel_uart  = (m_adr[15:8] == 8'hD2);
    wire sel_video = (m_adr[15:8] == 8'hD4);
    wire sel_cache = (m_adr[15:8] == 8'hD5);
    wire sel_sys   = (m_adr[15:8] == 8'hD6);
    wire sel_none  = !(sel_ram || sel_flash || sel_uart || sel_video || sel_cache || sel_sys);

    assign ram_stb   = req & sel_ram;
    assign flash_stb = req & sel_flash;
    assign uart_stb  = req & sel_uart;
    assign video_stb = req & sel_video;
    assign cache_stb = req & sel_cache;
    assign sys_stb   = req & sel_sys;

    // default slave
    reg none_ack;
    initial none_ack = 1'b0;
    always @(posedge clk) none_ack <= req & sel_none & ~none_ack;

    always @(*)
        if (sel_ram)        begin m_dat_o = ram_dat;   m_ack = ram_ack;   end
        else if (sel_flash) begin m_dat_o = flash_dat; m_ack = flash_ack; end
        else if (sel_uart)  begin m_dat_o = uart_dat;  m_ack = uart_ack;  end
        else if (sel_video) begin m_dat_o = video_dat; m_ack = video_ack; end
        else if (sel_cache) begin m_dat_o = cache_dat; m_ack = cache_ack; end
        else if (sel_sys)   begin m_dat_o = sys_dat;   m_ack = sys_ack;   end
        else                begin m_dat_o = 8'hFF;     m_ack = none_ack;  end
endmodule
