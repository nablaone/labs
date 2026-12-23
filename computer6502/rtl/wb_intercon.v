`default_nettype none
`timescale 1ns/1ps

// Wishbone interconnect: the shared bus (whichever core the arbiter picked)
// to the slaves.
//
//   $0000-$5FFF  RAM     24 KB ($0000-$01FF never get here: private to each core)
//   $6000-$67FF  I/O     $6000 UART, $6100 GPU, $6200 timer, $6300 system control
//   $6800-$FFFF  ROM     38 KB in one piece, vectors at $FFFA-$FFFF
//   the rest of the I/O page: the default slave answers ACK with $FF.
module wb_intercon (
    input  wire        clk,
    input  wire        m_cyc,
    input  wire        m_stb,
    input  wire [15:0] m_adr,
    output reg  [7:0]  m_dat_o,
    output reg         m_ack,
    output wire        ram_stb, rom_stb, uart_stb, gpu_stb, tim_stb, sys_stb,
    input  wire [7:0]  ram_dat,  input wire ram_ack,
    input  wire [7:0]  rom_dat,  input wire rom_ack,
    input  wire [7:0]  uart_dat, input wire uart_ack,
    input  wire [7:0]  gpu_dat,  input wire gpu_ack,
    input  wire [7:0]  tim_dat,  input wire tim_ack,
    input  wire [7:0]  sys_dat,  input wire sys_ack
);
    wire req      = m_cyc & m_stb;
    wire sel_ram  = (m_adr[15:13] < 3'd3);
    wire sel_io   = (m_adr[15:11] == 5'b01100);
    wire sel_rom  = !sel_ram && !sel_io;
    wire sel_uart = (m_adr[15:8] == 8'h60);
    wire sel_gpu  = (m_adr[15:8] == 8'h61);
    wire sel_tim  = (m_adr[15:8] == 8'h62);
    wire sel_sys  = (m_adr[15:8] == 8'h63);
    wire sel_none = sel_io && (m_adr[10:8] > 3'd3);

    assign ram_stb  = req & sel_ram;
    assign rom_stb  = req & sel_rom;
    assign uart_stb = req & sel_uart;
    assign gpu_stb  = req & sel_gpu;
    assign tim_stb  = req & sel_tim;
    assign sys_stb  = req & sel_sys;

    reg none_ack;
    initial none_ack = 1'b0;
    always @(posedge clk) none_ack <= req & sel_none & ~none_ack;

    always @(*)
        if (sel_ram)       begin m_dat_o = ram_dat;  m_ack = ram_ack;  end
        else if (sel_rom)  begin m_dat_o = rom_dat;  m_ack = rom_ack;  end
        else if (sel_uart) begin m_dat_o = uart_dat; m_ack = uart_ack; end
        else if (sel_gpu)  begin m_dat_o = gpu_dat;  m_ack = gpu_ack;  end
        else if (sel_tim)  begin m_dat_o = tim_dat;  m_ack = tim_ack;  end
        else if (sel_sys)  begin m_dat_o = sys_dat;  m_ack = sys_ack;  end
        else               begin m_dat_o = 8'hFF;    m_ack = none_ack; end

    wire unused = &{1'b0, m_adr[7:0]};
endmodule
