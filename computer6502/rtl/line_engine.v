`default_nettype none
`timescale 1ns/1ps

// One line-drawing core: Bresenham's algorithm, one pixel per clock.
//
// A line from (x0,y0) to (x1,y1) in any direction. Instead of computing
// y = y0 + slope * (x - x0) with a division, it keeps an error term - how far
// the ideal line is from the pixel just drawn - and steps x, y or both,
// whichever keeps that error smallest. Only additions and comparisons:
//
//   dx =  |x1 - x0|,  sx = x0 < x1 ? +1 : -1
//   dy = -|y1 - y0|,  sy = y0 < y1 ? +1 : -1
//   err = dx + dy
//   loop: plot (x, y); stop at (x1, y1)
//         e2 = 2 err
//         if e2 >= dy: err += dy, x += sx     (time to step in x)
//         if e2 <= dx: err += dx, y += sy     (time to step in y)
//
// In signal terms it is a digital differential analyser: an accumulator that
// overflows at the rate of the slope, like a phase accumulator in an NCO
// (numerically controlled oscillator) whose carries make the steps.
//
// Handshake with the memory: req is high while a pixel (px, py) is waiting to
// be written; the engine moves on only in a clock where gnt is high. A clock
// without gnt (the memory bank is taken by another engine) is a stall.
module line_engine (
    input  wire       clk,
    input  wire       rst,
    input  wire       start,           // take a new line (only while !busy)
    input  wire [8:0] x0, x1,
    input  wire [7:0] y0, y1,
    output reg        busy,
    output wire       req,
    output reg  [8:0] px,
    output reg  [7:0] py,
    input  wire       gnt
);
    reg  signed [11:0] dx, dy, err;
    reg                sx, sy;         // 1: step backwards
    reg         [8:0]  xe;
    reg         [7:0]  ye;

    wire signed [11:0] e2   = err <<< 1;
    wire               go_x = (e2 >= dy);
    wire               go_y = (e2 <= dx);
    wire               last = (px == xe) && (py == ye);

    assign req = busy;

    always @(posedge clk)
        if (rst) busy <= 1'b0;
        else if (start && !busy) begin
            px <= x0;  py <= y0;  xe <= x1;  ye <= y1;
            sx <= (x1 < x0);
            sy <= (y1 < y0);
            dx <=  ((x1 < x0) ? $signed({3'd0, x0 - x1}) : $signed({3'd0, x1 - x0}));
            dy <= -((y1 < y0) ? $signed({4'd0, y0 - y1}) : $signed({4'd0, y1 - y0}));
            err <= ((x1 < x0) ? $signed({3'd0, x0 - x1}) : $signed({3'd0, x1 - x0}))
                 - ((y1 < y0) ? $signed({4'd0, y0 - y1}) : $signed({4'd0, y1 - y0}));
            busy <= 1'b1;
        end else if (busy && gnt) begin                // this pixel is written now
            if (last) busy <= 1'b0;
            else begin
                err <= err + (go_x ? dy : 12'sd0) + (go_y ? dx : 12'sd0);
                if (go_x) px <= sx ? px - 9'd1 : px + 9'd1;
                if (go_y) py <= sy ? py - 8'd1 : py + 8'd1;
            end
        end
endmodule
