`default_nettype none
`timescale 1ns/1ps

// System control at $D600. One register so far:
//
//   0  CORES   bit 1: core 1 runs (0 = held in reset). Reads back the same.
//
// After reset only core 0 runs. It sets up what both cores share (the
// UART, the screen, the variables) and then lets core 1 go - the usual way
// multicore chips boot (the RP2040's second core waits the same way).
module wb_sysctl (
    input  wire       clk,
    input  wire       rst,
    input  wire       wb_stb_i,
    input  wire       wb_we_i,
    input  wire [2:0] wb_adr_i,
    input  wire [7:0] wb_dat_i,
    output reg  [7:0] wb_dat_o,
    output reg        wb_ack_o,
    output reg        core1_run
);
    always @(posedge clk)
        if (rst) begin core1_run <= 1'b0; wb_ack_o <= 1'b0; end
        else begin
            wb_ack_o <= wb_stb_i & ~wb_ack_o;
            if (wb_stb_i && !wb_ack_o) begin
                if (wb_we_i && wb_adr_i == 3'd0) core1_run <= wb_dat_i[1];
                wb_dat_o <= (wb_adr_i == 3'd0) ? {6'd0, core1_run, 1'b1} : 8'h00;
            end
        end

    wire unused = &{1'b0, wb_dat_i[7:2], wb_dat_i[0]};
endmodule
