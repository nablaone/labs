`default_nettype none
`timescale 1ns/1ps

// TMDS encoder (DVI 1.0): 8 bits of colour -> 10 bits on the wire.
//
// Two goals, two steps:
//  1. few transitions: each bit is XORed (or XNORed) with the one before,
//     whichever gives fewer 0/1 changes. Bit 8 says which was used.
//  2. no DC: `disp` keeps the running count of ones minus zeros sent so far;
//     when the next word would push it further away from 0, its 8 data bits
//     are sent inverted. Bit 9 says so. In signal terms it is a line code
//     with a feedback loop that holds the average at zero.
// Outside the picture (de = 0) one of four fixed words carries two control
// bits (hsync and vsync, on the blue channel). They have many transitions,
// unlike any data word, so the monitor finds the 10-bit word boundaries there.
module tmds_encoder (
    input  wire       clk,
    input  wire       rst,
    input  wire       de,
    input  wire [7:0] d,
    input  wire [1:0] c,
    output reg  [9:0] q                // bit 0 goes out first
);
    function [3:0] ones(input [7:0] b);
        ones = {3'd0, b[0]} + {3'd0, b[1]} + {3'd0, b[2]} + {3'd0, b[3]}
             + {3'd0, b[4]} + {3'd0, b[5]} + {3'd0, b[6]} + {3'd0, b[7]};
    endfunction

    // step 1
    wire       use_xnor = (ones(d) > 4'd4) || (ones(d) == 4'd4 && !d[0]);
    /* verilator lint_off UNOPTFLAT */
    wire [7:0] m;
    /* verilator lint_on UNOPTFLAT */
    assign m[0]   = d[0];
    assign m[7:1] = m[6:0] ^ d[7:1] ^ {7{use_xnor}};

    // step 2: bal = (ones - zeros) / 2 of the 8 bits, -4..4; disp counts in the same units
    wire signed [4:0] bal    = $signed({1'b0, ones(m)}) - 5'sd4;
    reg  signed [4:0] disp;
    wire              simple = (disp == 5'sd0) || (bal == 5'sd0);
    wire              invert = simple ? use_xnor : ((disp > 5'sd0) == (bal > 5'sd0));
    // the two flag bits' own share, (ones - zeros) / 2: {1,0} or {0,1} is 0, {1,1} +1, {0,0} -1
    wire signed [4:0] flags  = (invert == use_xnor) ? 5'sd0 : (invert ? 5'sd1 : -5'sd1);

    always @(posedge clk)
        if (rst) begin
            q <= 10'b1101010100;  disp <= 5'sd0;
        end else if (!de) begin
            disp <= 5'sd0;
            case (c)
                2'b00:   q <= 10'b1101010100;
                2'b01:   q <= 10'b0010101011;
                2'b10:   q <= 10'b0101010100;
                default: q <= 10'b1010101011;
            endcase
        end else begin
            q    <= {invert, !use_xnor, m ^ {8{invert}}};
            disp <= disp + (invert ? -bal : bal) + flags;
        end
endmodule
