`default_nettype none
`timescale 1ns/1ps

// Timer at $F200: the periodic interrupt behind the FreeRTOS tick, and a
// free-running clock for measuring how long tasks run.
//
//   0-2  PERIOD  clocks per interrupt - 1 (low, middle, high byte), write only
//   3    CTRL    write: bit 0 = run (restarts the period). Read: bit 0 = run,
//                bit 7 = an interrupt is pending
//   4    ACK     write anything: clears the pending interrupt
//   8-11 COUNT   32 bits, one step per UNIT clocks (100 us), never stops.
//                Reading byte 8 latches the other three, so read it first.
module wb_timer #(
    parameter UNIT = 2520              // clocks per COUNT step: 100 us at 25.2 MHz
) (
    input  wire       clk,
    input  wire       rst,
    input  wire       wb_stb_i,
    input  wire       wb_we_i,
    input  wire [3:0] wb_adr_i,
    input  wire [7:0] wb_dat_i,
    output reg  [7:0] wb_dat_o,
    output reg        wb_ack_o,
    output wire       irq
);
    reg [23:0] period, left;
    reg        run, pending;
    reg [15:0] pre;
    reg [31:0] count;
    reg [23:0] latch;

    wire access = wb_stb_i & ~wb_ack_o;
    wire wr     = access &  wb_we_i;
    wire rd     = access & ~wb_we_i;
    wire expire = run && (left == 24'd0);

    always @(posedge clk)
        if (rst) begin
            period <= 24'hFFFFFF;  left <= 24'd0;  run <= 1'b0;  pending <= 1'b0;
            pre <= 16'd0;  count <= 32'd0;  latch <= 24'd0;  wb_ack_o <= 1'b0;
        end else begin
            wb_ack_o <= access;

            left <= expire ? period : left - 24'd1;
            if (wr)
                case (wb_adr_i)
                    4'd0: period[7:0]   <= wb_dat_i;
                    4'd1: period[15:8]  <= wb_dat_i;
                    4'd2: period[23:16] <= wb_dat_i;
                    4'd3: begin run <= wb_dat_i[0]; left <= period; end
                    4'd4: pending <= 1'b0;
                    default: ;
                endcase
            if (expire) pending <= 1'b1;               // wins over an ACK in the same clock

            if (pre == UNIT - 1) begin pre <= 16'd0; count <= count + 32'd1; end
            else pre <= pre + 16'd1;

            if (rd) begin
                case (wb_adr_i)
                    4'd3:    wb_dat_o <= {pending, 6'd0, run};
                    4'd8:    begin wb_dat_o <= count[7:0]; latch <= count[31:8]; end
                    4'd9:    wb_dat_o <= latch[7:0];
                    4'd10:   wb_dat_o <= latch[15:8];
                    4'd11:   wb_dat_o <= latch[23:16];
                    default: wb_dat_o <= 8'h00;
                endcase
            end
        end

    assign irq = pending;
endmodule
