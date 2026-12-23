`default_nettype none
`timescale 1ns/1ps

// Interrupt controller at $F400: which core gets which interrupt, and the
// "doorbell" with which one core interrupts the other (or itself).
//
//   0  ENABLE0  which sources interrupt core 0      bit 0 UART, 1 timer, 2 doorbell
//   1  ENABLE1  the same for core 1                 (all 0 after reset)
//   2  ACTIVE0  read: sources that interrupt core 0 now (enabled and pending)
//   3  ACTIVE1  the same for core 1
//   4  RING     write: bit n rings core n's doorbell.  Read: doorbells pending
//   5  ANSWER   write: bit n clears core n's doorbell
//
// The UART and the timer are cleared at the device, so enable each for one core
// only. A doorbell rung twice before it is answered interrupts once: it says
// "look at the shared memory", not how often.
module wb_intc (
    input  wire       clk,
    input  wire       rst,
    input  wire       wb_stb_i,
    input  wire       wb_we_i,
    input  wire [2:0] wb_adr_i,
    input  wire [7:0] wb_dat_i,
    output reg  [7:0] wb_dat_o,
    output reg        wb_ack_o,
    input  wire       uart_irq,
    input  wire       tim_irq,
    output wire [1:0] irq              // to the cores: level
);
    reg  [2:0] en0, en1;
    reg  [1:0] bell;
    wire [2:0] act0 = en0 & {bell[0], tim_irq, uart_irq};
    wire [2:0] act1 = en1 & {bell[1], tim_irq, uart_irq};
    assign     irq  = {|act1, |act0};

    always @(posedge clk)
        if (rst) begin
            en0 <= 3'd0;  en1 <= 3'd0;  bell <= 2'd0;  wb_ack_o <= 1'b0;
        end else begin
            wb_ack_o <= wb_stb_i & ~wb_ack_o;
            if (wb_stb_i && !wb_ack_o) begin
                if (wb_we_i)
                    case (wb_adr_i)
                        3'd0: en0  <= wb_dat_i[2:0];
                        3'd1: en1  <= wb_dat_i[2:0];
                        3'd4: bell <= bell |  wb_dat_i[1:0];
                        3'd5: bell <= bell & ~wb_dat_i[1:0];
                        default: ;
                    endcase
                case (wb_adr_i)
                    3'd0:    wb_dat_o <= {5'd0, en0};
                    3'd1:    wb_dat_o <= {5'd0, en1};
                    3'd2:    wb_dat_o <= {5'd0, act0};
                    3'd3:    wb_dat_o <= {5'd0, act1};
                    3'd4:    wb_dat_o <= {6'd0, bell};
                    default: wb_dat_o <= 8'h00;
                endcase
            end
        end

    wire unused = &{1'b0, wb_dat_i[7:3]};
endmodule
