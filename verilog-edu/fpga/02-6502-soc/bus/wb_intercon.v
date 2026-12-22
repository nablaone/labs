`default_nettype none
`timescale 1ns/1ps

// Wishbone interconnect: one master (the CPU), several slaves on a shared bus.
//
//   - the address decoder picks the slave from the address (the memory map);
//   - that slave alone sees STB; ADR, DAT and WE go to all of them;
//   - the read data and ACK come back from the selected slave only.
//
// Memory map (Atari 800XL style):
//   $0000-$9FFF  RAM            40 KB: zero page, stack, programs
//   $A000-$BF3F  FRAMEBUFFER    320x200x1 (the Atari's GRAPHICS 8 screen lives here)
//   $C000-$CFFF  FLASH          \ the Atari's OS ROM area, with the I/O hole
//   $D000-$D7FF  I/O            |   $D200 UART (Atari: POKEY, serial I/O)
//   $D800-$FFFF  FLASH          /   vectors at $FFFA-$FFFF
//   anything else: the default slave answers ACK with $FF, so a stray access
//   cannot hang the CPU (a real bus would flag an error with ERR).
module wb_intercon (
    input  wire        clk,
    // from the master
    input  wire        m_cyc,
    input  wire        m_stb,
    input  wire [15:0] m_adr,
    output reg  [7:0]  m_dat_o,
    output reg         m_ack,
    // slave selects
    output wire        ram_stb,
    output wire        fb_stb,
    output wire        flash_stb,
    output wire        uart_stb,
    // slave answers
    input  wire [7:0]  ram_dat,   input wire ram_ack,
    input  wire [7:0]  fb_dat,    input wire fb_ack,
    input  wire [7:0]  flash_dat, input wire flash_ack,
    input  wire [7:0]  uart_dat,  input wire uart_ack
);
    wire req       = m_cyc & m_stb;
    wire sel_ram   = (m_adr <  16'hA000);
    wire sel_fb    = (m_adr >= 16'hA000) && (m_adr < 16'hBF40);
    wire sel_io    = (m_adr >= 16'hD000) && (m_adr < 16'hD800);
    wire sel_flash = (m_adr >= 16'hC000) && !sel_io;
    wire sel_uart  = (m_adr[15:8] == 8'hD2);
    wire sel_none  = !(sel_ram || sel_fb || sel_flash || sel_uart);

    assign ram_stb   = req & sel_ram;
    assign fb_stb    = req & sel_fb;
    assign flash_stb = req & sel_flash;
    assign uart_stb  = req & sel_uart;

    // default slave
    reg none_ack;
    initial none_ack = 1'b0;
    always @(posedge clk) none_ack <= req & sel_none & ~none_ack;

    always @(*)
        if (sel_ram)        begin m_dat_o = ram_dat;   m_ack = ram_ack;   end
        else if (sel_fb)    begin m_dat_o = fb_dat;    m_ack = fb_ack;    end
        else if (sel_flash) begin m_dat_o = flash_dat; m_ack = flash_ack; end
        else if (sel_uart)  begin m_dat_o = uart_dat;  m_ack = uart_ack;  end
        else                begin m_dat_o = 8'hFF;     m_ack = none_ack;  end
endmodule
