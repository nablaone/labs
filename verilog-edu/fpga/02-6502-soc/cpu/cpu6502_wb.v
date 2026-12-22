`default_nettype none
`timescale 1ns/1ps

// The 6502 with a Wishbone B4 (classic) master port.
//
// The 6502 uses the bus on every clock - even its "dummy" cycles read
// something - so the master simply requests all the time: CYC and STB stay
// high, and every cycle the CPU's address, data and write strobe go out.
// The slave answers with ACK; until then RDY is low and the CPU waits.
//
//          ___     ___     ___     ___     ___
//   clk  _|   |___|   |___|   |___|   |___|   |___
//   adr   ===< A1           >< A2           >=====
//   stb   ‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾
//   ack   ________/‾‾‾‾‾‾‾\_______/‾‾‾‾‾‾‾\______   slave answers one clock later
//   dat_i ========< D1    >=======< D2    >======   read data valid with ACK
//                         ^ CPU takes D1, moves on to A2
//
// With slaves that need one clock (registered ACK) every 6502 cycle takes
// 2 clocks; the SPI flash needs about 80.
module cpu6502_wb (
    input  wire        clk,
    input  wire        rst,
    input  wire        irq,
    input  wire        nmi,
    // Wishbone master
    output wire        wb_cyc_o,
    output wire        wb_stb_o,
    output wire        wb_we_o,
    output wire [15:0] wb_adr_o,
    output wire [7:0]  wb_dat_o,
    input  wire [7:0]  wb_dat_i,
    input  wire        wb_ack_i,
    // for the testbench trace
    output wire        sync
);
    assign wb_cyc_o = ~rst;
    assign wb_stb_o = ~rst;

    cpu6502 u_cpu (.clk(clk), .rst(rst), .irq(irq), .nmi(nmi), .rdy(wb_ack_i),
                   .addr(wb_adr_o), .data_in(wb_dat_i), .data_out(wb_dat_o),
                   .we(wb_we_o), .sync(sync));
endmodule
