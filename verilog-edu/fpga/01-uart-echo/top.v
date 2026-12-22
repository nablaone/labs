`default_nettype none

// UART echo on the Tang Nano 20K.
//  - at power-on it sends a greeting;
//  - every byte typed comes back with letters' case swapped (so you can see
//    the FPGA answered, not the terminal's local echo); Enter comes back as
//    CR LF; '?' sends the greeting again;
//  - the six LEDs show the low 6 bits of the last byte received (lit = 1).
module top #(
    parameter CLK_HZ = 27_000_000,
    parameter BAUD   = 115_200
) (
    input  wire       clk,
    input  wire       uart_rx,
    output wire       uart_tx,
    output wire [5:0] led
);
    localparam CPB = CLK_HZ / BAUD;     // 234: 115385 baud, 0.16 % fast, well inside 8N1's ~4 %

    // Power-on reset: the FPGA starts every flip-flop at its initial value,
    // so a counter that starts at 0 holds rst high for 2^15 clocks (1.2 ms).
    /* verilator lint_off PROCASSINIT */
    reg [15:0] por = 16'd0;
    /* verilator lint_on PROCASSINIT */
    wire       rst = ~por[15];
    always @(posedge clk) if (rst) por <= por + 16'd1;

    // The greeting. "\015\012" is CR LF (Verilog-2005 strings have \n but no \r).
    localparam MSG = "\015\012Tang Nano 20K: UART echo. Type something, ? = this text.\015\012";
    localparam N   = 60;                // characters in MSG
    reg  [6:0] midx;                    // next character to send; N = done
    wire [7:0] mchar = MSG[8*(N-1-midx) +: 8];

    wire [7:0] rx_data;
    wire       rx_valid;
    reg  [7:0] tx_data;
    reg        tx_start;
    wire       tx_busy;

    uart_rx #(.CLKS_PER_BIT(CPB)) urx (.clk(clk), .rst(rst), .rx(uart_rx),
                                        .data(rx_data), .valid(rx_valid));
    uart_tx #(.CLKS_PER_BIT(CPB)) utx (.clk(clk), .rst(rst), .data(tx_data),
                                        .start(tx_start), .tx(uart_tx), .busy(tx_busy));

    function [7:0] swapcase(input [7:0] c);
        if ((c >= "a" && c <= "z") || (c >= "A" && c <= "Z")) swapcase = c ^ 8'h20;
        else                                                  swapcase = c;
    endfunction

    reg [7:0] pbyte;                    // received, waiting to be answered
    reg       pend;
    reg       lf;                       // an LF is owed after an echoed CR
    reg [5:0] leds;
    assign led = ~leds;                 // the LEDs light on a low pin

    always @(posedge clk) begin
        tx_start <= 1'b0;
        if (rst) begin
            midx <= 7'd0;               // greet
            pend <= 1'b0;
            lf   <= 1'b0;
            leds <= 6'd0;
            tx_data <= 8'd0;
            pbyte   <= 8'd0;
        end else begin
            // The transmitter is free: send the next thing, greeting first.
            // (!tx_start: busy rises one clock after start, don't start twice.)
            if (!tx_busy && !tx_start) begin
                if (midx != N) begin
                    tx_data <= mchar; tx_start <= 1'b1; midx <= midx + 7'd1;
                end else if (lf) begin
                    tx_data <= 8'h0A; tx_start <= 1'b1; lf <= 1'b0;
                end else if (pend) begin
                    pend <= 1'b0;
                    if (pbyte == "?") midx <= 7'd0;
                    else begin
                        tx_data <= swapcase(pbyte); tx_start <= 1'b1;
                        if (pbyte == 8'h0D) lf <= 1'b1;
                    end
                end
            end
            // A byte arrived. Last, so it wins over the pend <= 0 above.
            // One byte of buffer: fine for typing; a fast paste during the
            // greeting would lose bytes.
            if (rx_valid) begin
                pbyte <= rx_data;
                pend  <= 1'b1;
                leds  <= rx_data[5:0];
            end
        end
    end
endmodule
