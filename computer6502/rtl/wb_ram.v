`default_nettype none
`timescale 1ns/1ps

// RAM as a Wishbone B4 slave: 60 KB at $0000-$EFFF (the first
// 512 bytes are never used: each core has its own). Both cores use it - the RAM
// cannot tell them apart, the arbiter takes turns.
//
// Synchronous read, like FPGA block RAM: the address is registered on one clock
// edge and the data appears after it - so ACK comes one clock after STB.
// The pattern every slave here uses:
//   ack <= stb & ~ack     one clock to answer, then drop ACK for a clock
//   write when stb & we & ~ack, i.e. on the edge that raises ACK
module wb_ram #(
    parameter SIZE = 61440
) (
    input  wire        clk,
    input  wire        wb_stb_i,       // CYC & STB & "address is mine" (from the interconnect)
    input  wire        wb_we_i,
    input  wire [15:0] wb_adr_i,
    input  wire [7:0]  wb_dat_i,
    output reg  [7:0]  wb_dat_o,
    output reg         wb_ack_o
);
    // (public: the simulation puts a program here, as the boot ROM does)
    reg [7:0] mem [0:SIZE-1] /* verilator public_flat_rw */;

    initial wb_ack_o = 1'b0;

    always @(posedge clk) begin
        wb_ack_o <= wb_stb_i & ~wb_ack_o;
        if (wb_stb_i & ~wb_ack_o) begin
            if (wb_we_i) mem[wb_adr_i] <= wb_dat_i;
            wb_dat_o <= mem[wb_adr_i];
        end
    end
endmodule
