`default_nettype none
`timescale 1ns/1ps

// Draws one 8x8 character with its top left corner at (x, y).
//
// For each of the 8 rows: one clock to read the row from the font ROM, then
// 8 clocks, one per pixel: 72 clocks a character if the memory never stalls.
//   opaque = 0: only the character's own pixels are set, the rest stays as it was
//   opaque = 1: the other pixels of the 8x8 cell are cleared (replaces what was there)
//
// Same handshake with the memory as line_engine (21): req with (px, py) until gnt.
module char_engine (
    input  wire       clk,
    input  wire       rst,
    input  wire       start,           // take a new character (only while !busy)
    input  wire [8:0] x,
    input  wire [7:0] y,
    input  wire [6:0] code,
    input  wire       opaque,
    output reg        busy,
    output wire       req,
    output wire [8:0] px,
    output wire [7:0] py,
    output wire       pd,              // the pixel's value
    input  wire       gnt
);
    reg  [8:0] x_r;
    reg  [7:0] y_r;
    reg  [6:0] code_r;
    reg        opaque_r;
    reg  [2:0] row, col;
    reg        fetch;                  // the font ROM is reading this row

    wire [7:0] bits;
    font_rom u_font (.clk(clk), .addr({code_r, row}), .q(bits));

    // Past the right or bottom edge: stay outside the screen, don't wrap around.
    wire [9:0] xs = {1'b0, x_r} + {7'd0, col};
    wire [8:0] ys = {1'b0, y_r} + {6'd0, row};
    assign px = xs[9] ? 9'd511 : xs[8:0];
    assign py = ys[8] ? 8'd255 : ys[7:0];

    assign pd   = bits[col];
    assign req  = busy && !fetch && (pd || opaque_r);
    wire   step = busy && !fetch && (gnt || !req);     // this pixel is done

    always @(posedge clk)
        if (rst) busy <= 1'b0;
        else if (start && !busy) begin
            x_r <= x;  y_r <= y;  code_r <= code;  opaque_r <= opaque;
            row <= 3'd0;  col <= 3'd0;
            fetch <= 1'b1;
            busy  <= 1'b1;
        end else if (fetch) fetch <= 1'b0;
        else if (step) begin
            col <= col + 3'd1;
            if (col == 3'd7) begin
                row   <= row + 3'd1;
                fetch <= 1'b1;
                if (row == 3'd7) busy <= 1'b0;
            end
        end
endmodule
