`default_nettype none
`timescale 1ns/1ps

// 27 MHz crystal -> 126 MHz (HDMI bits, two per clock) -> 25.2 MHz (pixels and
// everything else). 640x480 at 60 Hz asks for 25.175 MHz; 25.2 is 0.1 % more.
//
//   PLL: 27 MHz / 3 * 14 = 126 MHz. Its oscillator runs at 126 * 4 = 504 MHz.
module clocks (
    input  wire clk_27,
    output wire clk_x5,
    output wire clk,
    output wire locked
);
    /* verilator lint_off PINCONNECTEMPTY */
    rPLL #(
        .FCLKIN("27"), .DEVICE("GW2AR-18C"),
        .IDIV_SEL(2), .FBDIV_SEL(13), .ODIV_SEL(4),        // divide by 2+1, multiply by 13+1
        .DYN_IDIV_SEL("false"), .DYN_FBDIV_SEL("false"), .DYN_ODIV_SEL("false"),
        .PSDA_SEL("0000"), .DUTYDA_SEL("1000"), .DYN_DA_EN("false"),
        .CLKFB_SEL("internal"), .DYN_SDIV_SEL(2)
    ) u_pll (
        .CLKIN(clk_27), .CLKOUT(clk_x5), .LOCK(locked),
        .CLKOUTP(), .CLKOUTD(), .CLKOUTD3(),
        .CLKFB(1'b0), .RESET(1'b0), .RESET_P(1'b0),
        .FBDSEL(6'd0), .IDSEL(6'd0), .ODSEL(6'd0), .PSDA(4'd0), .DUTYDA(4'd0), .FDLY(4'd0)
    );
    /* verilator lint_on PINCONNECTEMPTY */
    CLKDIV #(.DIV_MODE("5")) u_div (.HCLKIN(clk_x5), .RESETN(locked), .CALIB(1'b0), .CLKOUT(clk));
endmodule
