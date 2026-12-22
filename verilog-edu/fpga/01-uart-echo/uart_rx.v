`default_nettype none

// UART receiver, 8N1. Waits for the falling edge of a start bit, checks it is
// still low half a bit later (a glitch is ignored), then samples each data bit
// in its middle, one bit time apart. valid pulses for one clock with the byte.
//
// rx comes from outside, unrelated to our clock: two flip-flops in a row give
// a metastable first stage a whole clock to settle before anything uses it.
module uart_rx #(
    parameter CLKS_PER_BIT = 234
) (
    input  wire       clk,
    input  wire       rst,
    input  wire       rx,
    output reg  [7:0] data,
    output reg        valid
);
    localparam IDLE = 2'd0, START = 2'd1, DATA = 2'd2, STOP = 2'd3;

    reg [1:0]  sync;
    wire       rxs = sync[1];
    reg [1:0]  state;
    reg [15:0] cnt;
    reg [2:0]  nbit;
    reg [7:0]  shift;

    always @(posedge clk) begin
        sync  <= {sync[0], rx};
        valid <= 1'b0;
        if (rst) begin
            sync  <= 2'b11;
            state <= IDLE;
            cnt   <= 16'd0;
            nbit  <= 3'd0;
            shift <= 8'd0;
            data  <= 8'd0;
        end else case (state)
            IDLE:
                if (!rxs) begin state <= START; cnt <= 16'd0; end
            START:                                          // to the middle of the start bit
                if (cnt == CLKS_PER_BIT/2 - 1) begin
                    cnt   <= 16'd0;
                    nbit  <= 3'd0;
                    state <= rxs ? IDLE : DATA;             // high again: it was a glitch
                end else cnt <= cnt + 16'd1;
            DATA:                                           // middle of each data bit
                if (cnt == CLKS_PER_BIT - 1) begin
                    cnt   <= 16'd0;
                    shift <= {rxs, shift[7:1]};             // LSB arrives first
                    nbit  <= nbit + 3'd1;
                    if (nbit == 3'd7) state <= STOP;
                end else cnt <= cnt + 16'd1;
            STOP:                                           // middle of the stop bit
                if (cnt == CLKS_PER_BIT - 1) begin
                    cnt   <= 16'd0;
                    state <= IDLE;
                    if (rxs) begin data <= shift; valid <= 1'b1; end   // 0 here: framing error, dropped
                end else cnt <= cnt + 16'd1;
        endcase
    end
endmodule
