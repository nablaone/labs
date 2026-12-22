`default_nettype none
`timescale 1ns/1ps

// Wishbone interconnect: the shared bus (whichever master the arbiter picked)
// to the slaves. As in 17, without the video DMA's and the flash cache's
// registers: here the GPU has its own memory and the firmware is in a ROM.
//
//   $0000-$7FFF  RAM     32 KB ($0000-$01FF never get here: private to each core)
//   $C000-$CFFF  ROM
//   $D000-$D7FF  I/O     $D200 UART, $D400 GPU, $D600 system control
//   $D800-$FFFF  ROM     vectors at $FFFA-$FFFF
//   anything else: the default slave answers ACK with $FF.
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
    output wire        rom_stb,
    output wire        uart_stb,
    output wire        gpu_stb,
    output wire        sys_stb,
    // slave answers
    input  wire [7:0]  ram_dat,  input wire ram_ack,
    input  wire [7:0]  rom_dat,  input wire rom_ack,
    input  wire [7:0]  uart_dat, input wire uart_ack,
    input  wire [7:0]  gpu_dat,  input wire gpu_ack,
    input  wire [7:0]  sys_dat,  input wire sys_ack
);
    wire req      = m_cyc & m_stb;
    wire sel_ram  = !m_adr[15];
    wire sel_io   = (m_adr[15:11] == 5'b11010);          // $D000-$D7FF
    wire sel_rom  = (m_adr[15:14] == 2'b11) && !sel_io;
    wire sel_uart = (m_adr[15:8] == 8'hD2);
    wire sel_gpu  = (m_adr[15:8] == 8'hD4);
    wire sel_sys  = (m_adr[15:8] == 8'hD6);
    wire sel_none = !(sel_ram || sel_rom || sel_uart || sel_gpu || sel_sys);

    assign ram_stb  = req & sel_ram;
    assign rom_stb  = req & sel_rom;
    assign uart_stb = req & sel_uart;
    assign gpu_stb  = req & sel_gpu;
    assign sys_stb  = req & sel_sys;

    // default slave
    reg none_ack;
    initial none_ack = 1'b0;
    always @(posedge clk) none_ack <= req & sel_none & ~none_ack;

    always @(*)
        if (sel_ram)       begin m_dat_o = ram_dat;  m_ack = ram_ack;  end
        else if (sel_rom)  begin m_dat_o = rom_dat;  m_ack = rom_ack;  end
        else if (sel_uart) begin m_dat_o = uart_dat; m_ack = uart_ack; end
        else if (sel_gpu)  begin m_dat_o = gpu_dat;  m_ack = gpu_ack;  end
        else if (sel_sys)  begin m_dat_o = sys_dat;  m_ack = sys_ack;  end
        else               begin m_dat_o = 8'hFF;    m_ack = none_ack; end

    wire unused = &{1'b0, m_adr[7:0]};
endmodule
