`default_nettype none
`timescale 1ns/1ps

// ROM: the firmware, in block RAM that the bitstream fills. The array covers
// $6000-$FFFF (40 KB) so that the address needs only a small subtraction; its
// first 2 KB lie under the I/O registers and are never read.
module wb_rom #(
    parameter INIT_FILE = "build/rom.hex"
) (
    input  wire        clk,
    input  wire        wb_stb_i,
    input  wire [15:0] wb_adr_i,
    output reg  [7:0]  wb_dat_o,
    output reg         wb_ack_o
);
    reg [7:0] mem [0:40959];
    initial $readmemh(INIT_FILE, mem);

    initial wb_ack_o = 1'b0;
    wire [15:0] offset = wb_adr_i - 16'h6000;

    always @(posedge clk) begin
        wb_ack_o <= wb_stb_i & ~wb_ack_o;
        if (wb_stb_i & ~wb_ack_o) wb_dat_o <= mem[offset];
    end
endmodule
