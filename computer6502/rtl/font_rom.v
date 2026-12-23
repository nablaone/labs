`default_nettype none
`timescale 1ns/1ps

// The character shapes: 128 characters x 8 rows x 8 pixels = 1 KB, one block
// RAM filled from the bitstream. Address = {character, row}; bit 0 of the
// byte is the LEFT pixel. Data comes the clock after the address.
module font_rom #(
    parameter INIT_FILE = "font/font8x8.hex"
) (
    input  wire       clk,
    input  wire [9:0] addr,
    output reg  [7:0] q
);
    reg [7:0] mem [0:1023];
    initial $readmemh(INIT_FILE, mem);
    always @(posedge clk) q <= mem[addr];
endmodule
