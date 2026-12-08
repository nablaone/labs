`default_nettype none
`timescale 1ns/1ps

// Single-port RAM with synchronous read: this pattern maps onto FPGA block RAM.
// INIT_FILE gives the initial contents (on an FPGA: loaded with the bitstream).
module ram #(
    parameter WORDS     = 1024,
    parameter INIT_FILE = ""
) (
    input  wire                     clk,
    input  wire                     we,        // write enable
    input  wire [$clog2(WORDS)-1:0] addr,      // word address
    input  wire [31:0]              wdata,
    output reg  [31:0]              rdata
);
    reg [31:0] mem [0:WORDS-1];

    initial
        if (INIT_FILE != "") $readmemh(INIT_FILE, mem);

    always @(posedge clk) begin
        if (we) mem[addr] <= wdata;
        rdata <= mem[addr];                    // data appears one clock after addr
    end
endmodule
