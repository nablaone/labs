`default_nettype none
`timescale 1ns/1ps

// Simulation models of the four Gowin cells the design uses: only what this
// design needs. In synthesis yosys knows them as the chip's own blocks.
/* verilator lint_off DECLFILENAME */

// PLL: makes CLKOUT from its parameters (27 MHz in assumed), locks after 1 us.
module rPLL #(
    parameter FCLKIN = "27", parameter DEVICE = "",
    parameter integer IDIV_SEL = 0, parameter integer FBDIV_SEL = 0, parameter integer ODIV_SEL = 8,
    parameter DYN_IDIV_SEL = "false", parameter DYN_FBDIV_SEL = "false", parameter DYN_ODIV_SEL = "false",
    parameter PSDA_SEL = "0000", parameter DUTYDA_SEL = "1000", parameter DYN_DA_EN = "false",
    parameter CLKFB_SEL = "internal", parameter integer DYN_SDIV_SEL = 2
) (
    input  wire CLKIN, CLKFB, RESET, RESET_P,
    input  wire [5:0] FBDSEL, IDSEL, ODSEL,
    input  wire [3:0] PSDA, DUTYDA, FDLY,
    output reg  CLKOUT, LOCK,
    output wire CLKOUTP, CLKOUTD, CLKOUTD3
);
    localparam real HALF = 500.0 * (IDIV_SEL + 1) / (27.0 * (FBDIV_SEL + 1));   // ns
    initial begin CLKOUT = 1'b0; LOCK = 1'b0; #1000 LOCK = 1'b1; end
    always #(HALF) CLKOUT = ~CLKOUT;
    assign {CLKOUTP, CLKOUTD, CLKOUTD3} = 3'b000;
endmodule

// Divide by 5; stands still while RESETN is low.
module CLKDIV #(parameter DIV_MODE = "5") (
    input wire HCLKIN, RESETN, CALIB, output reg CLKOUT
);
    reg [2:0] n = 3'd0;
    initial CLKOUT = 1'b0;
    always @(posedge HCLKIN)
        if (!RESETN) begin n <= 3'd0; CLKOUT <= 1'b0; end
        else begin
            n <= (n == 3'd4) ? 3'd0 : n + 3'd1;
            CLKOUT <= (n < 3'd2);
        end
endmodule

// 10 bits in per PCLK, one bit out per FCLK edge, D0 first. A testbench can set
// `off` while nobody looks at the output: these are the busiest wires by far.
module OSER10 (
    input wire D9, D8, D7, D6, D5, D4, D3, D2, D1, D0, FCLK, PCLK, RESET, output reg Q
);
    reg [9:0] cap = 10'd0, sh = 10'd0;
    reg [3:0] n = 4'd0;
    reg       off = 1'b0;
    always @(posedge PCLK) cap <= {D9, D8, D7, D6, D5, D4, D3, D2, D1, D0};
    always begin
        wait (!off);
        @(FCLK);
        if (RESET) begin n = 4'd0; Q = 1'b0; end
        else begin
            if (n == 4'd0) sh = cap;
            Q = sh[n];
            n = (n == 4'd9) ? 4'd0 : n + 4'd1;
        end
    end
endmodule

module TLVDS_OBUF (input wire I, output wire O, OB);
    assign O = I;
    assign OB = ~I;
endmodule

// Two bits per clock: D0 while CLK is high, D1 while it is low.
module ODDR (input wire CLK, D0, D1, TX, output wire Q0, Q1);
    reg first = 1'b0, second = 1'b0;
    always @(posedge CLK) begin first <= D0; second <= D1; end
    assign Q0 = CLK ? first : second;
    assign Q1 = TX;
endmodule

module IOBUF (inout wire IO, input wire I, OEN, output wire O);
    assign IO = OEN ? 1'bz : I;
    assign O = IO;
endmodule
