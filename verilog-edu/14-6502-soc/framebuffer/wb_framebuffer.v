`default_nettype none
`timescale 1ns/1ps

// Framebuffer: 320 x 200 pixels, 1 bit each, at $A000-$BF3F (8000 bytes), the
// top of RAM where the Atari keeps its GRAPHICS 8 screen.
//
// Layout as on the Atari: 40 bytes per row, rows one after another; in each
// byte bit 7 is the leftmost pixel.
//     address = $A000 + y * 40 + x / 8        bit = 7 - (x mod 8)
//
// Two ports: the CPU reads and writes pixels over Wishbone; the video side has
// its own read port (vid_adr -> vid_dat), so a display can scan the picture out
// without stealing bus cycles. (The Atari's ANTIC does steal them: it reads the
// screen from main RAM by DMA, halting the CPU.) In this lesson the testbench
// saves the picture as an image instead.
module wb_framebuffer (
    input  wire        clk,
    // Wishbone slave (CPU side)
    input  wire        wb_stb_i,
    input  wire        wb_we_i,
    input  wire [12:0] wb_adr_i,       // 0..7999
    input  wire [7:0]  wb_dat_i,
    output reg  [7:0]  wb_dat_o,
    output reg         wb_ack_o,
    // video side: read-only
    input  wire [12:0] vid_adr,
    output reg  [7:0]  vid_dat
);
    localparam SIZE = 8000;
    reg [7:0] mem [0:SIZE-1];

    initial wb_ack_o = 1'b0;

    always @(posedge clk) begin
        wb_ack_o <= wb_stb_i & ~wb_ack_o;
        if (wb_stb_i & ~wb_ack_o) begin
            if (wb_we_i) mem[wb_adr_i] <= wb_dat_i;
            wb_dat_o <= mem[wb_adr_i];
        end
        vid_dat <= mem[vid_adr];
    end
endmodule
