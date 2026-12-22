`default_nettype none

// UART transmitter, 8N1: start bit (0), 8 data bits LSB first, stop bit (1).
// The line idles high. Each bit lasts CLKS_PER_BIT clocks.
//
// Pulse start for one clock while busy is low; data is copied at that edge.
module uart_tx #(
    parameter CLKS_PER_BIT = 234        // 27 MHz / 115200 baud = 234.4
) (
    input  wire       clk,
    input  wire       rst,
    input  wire [7:0] data,
    input  wire       start,
    output reg        tx,
    output wire       busy
);
    reg [8:0]  shift;                   // bits still to send after the current one
    reg [3:0]  nbits;                   // bits left, counting the one on the line
    reg [15:0] cnt;                     // clocks into the current bit

    assign busy = (nbits != 4'd0);

    always @(posedge clk) begin
        if (rst) begin
            tx    <= 1'b1;
            nbits <= 4'd0;
            cnt   <= 16'd0;
            shift <= 9'h1FF;
        end else if (!busy) begin
            if (start) begin
                tx    <= 1'b0;                  // start bit goes out now
                shift <= {1'b1, data};          // then data, then stop
                nbits <= 4'd10;
                cnt   <= 16'd0;
            end
        end else if (cnt == CLKS_PER_BIT - 1) begin
            cnt   <= 16'd0;
            tx    <= shift[0];                  // next bit (1 = idle after the stop bit)
            shift <= {1'b1, shift[8:1]};
            nbits <= nbits - 4'd1;
        end else begin
            cnt <= cnt + 16'd1;
        end
    end
endmodule
