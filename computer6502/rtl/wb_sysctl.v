`default_nettype none
`timescale 1ns/1ps

// System control at $6300.
//
//   0  CORES   bit 1: core 1 runs (0 = held in reset). Bit 0 always reads 1.
//   1  LEDS    bits 0-3: LED2-LED5 on the board, 1 = lit
//   2  RESET   write $A5: reset the whole computer, as the S1 button does
module wb_sysctl (
    input  wire       clk,
    input  wire       rst,
    input  wire       wb_stb_i,
    input  wire       wb_we_i,
    input  wire [2:0] wb_adr_i,
    input  wire [7:0] wb_dat_i,
    output reg  [7:0] wb_dat_o,
    output reg        wb_ack_o,
    output reg        core1_run,
    output reg  [3:0] leds,
    output reg        reset_req        // one clock
);
    always @(posedge clk)
        if (rst) begin
            core1_run <= 1'b0;  leds <= 4'd0;  reset_req <= 1'b0;  wb_ack_o <= 1'b0;
        end else begin
            wb_ack_o  <= wb_stb_i & ~wb_ack_o;
            reset_req <= 1'b0;
            if (wb_stb_i && !wb_ack_o) begin
                if (wb_we_i)
                    case (wb_adr_i)
                        3'd0: core1_run <= wb_dat_i[1];
                        3'd1: leds      <= wb_dat_i[3:0];
                        3'd2: reset_req <= (wb_dat_i == 8'hA5);
                        default: ;
                    endcase
                case (wb_adr_i)
                    3'd0:    wb_dat_o <= {6'd0, core1_run, 1'b1};
                    3'd1:    wb_dat_o <= {4'd0, leds};
                    default: wb_dat_o <= 8'h00;
                endcase
            end
        end
endmodule
