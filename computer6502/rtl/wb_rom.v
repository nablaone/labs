`default_nettype none
`timescale 1ns/1ps

// The boot ROM (boot/boot.s): 2 KB, one block RAM that the bitstream fills.
module wb_rom #(
    parameter INIT_FILE = "build/boot.hex"
) (
    input  wire        clk,
    input  wire        wb_stb_i,
    input  wire [10:0] wb_adr_i,
    output reg  [7:0]  wb_dat_o,
    output reg         wb_ack_o
);
    reg [7:0] mem [0:2047];
    initial $readmemh(INIT_FILE, mem);

    initial wb_ack_o = 1'b0;
    always @(posedge clk) begin
        wb_ack_o <= wb_stb_i & ~wb_ack_o;
        if (wb_stb_i & ~wb_ack_o) wb_dat_o <= mem[wb_adr_i];
    end
endmodule
