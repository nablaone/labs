`default_nettype none
`timescale 1ns/1ps

// UART with the 16550's register layout (as in a PC's COM port), at $D200,
// as an APB slave. 8N1 only, no FIFOs (one byte each way, like the 16450).
//
// APB: a transfer happens at the end of the ACCESS phase (PSEL, PENABLE and
// PREADY high). That edge writes a register, or performs a read's side effect
// (reading RBR takes the byte). The read data itself is combinational: the
// bridge samples it at that same edge. PREADY is always 1: no wait states.
//
//   offset  read                      write
//     0     RBR  received byte        THR  byte to send          (DLAB = 0)
//     0     DLL  divisor, low byte    DLL                        (DLAB = 1)
//     1     IER  interrupt enable     IER: bit0 received data, bit1 THR empty
//     1     DLM  divisor, high byte   DLM                        (DLAB = 1)
//     2     IIR  interrupt id         (FCR, ignored)
//     3     LCR  line control         LCR: bit 7 = DLAB, the rest stored only
//     4     MCR                       MCR (stored only)
//     5     LSR  line status: bit0 DR data ready, bit5 THRE, bit6 TEMT
//     6     MSR  (0)
//     7     SCR  scratch              SCR
//
// Baud rate = clk / (16 * divisor). With the 25.175 MHz VGA clock used here,
// divisor 14 gives 112400 baud: 2.4 % below 115200, well inside what a UART
// tolerates (the receiver resynchronizes on every start bit).
// Each bit is 16 ticks of the 16x clock; the receiver samples in the middle.
//
// irq is high while an enabled condition holds (level, like the 6502's IRQ):
// received data (cleared by reading RBR) or THR empty (cleared by writing THR).
module apb_uart16550 (
    input  wire       clk,
    input  wire       rst,
    input  wire       psel,
    input  wire       penable,
    input  wire       pwrite,
    input  wire [2:0] paddr,
    input  wire [7:0] pwdata,
    output reg  [7:0] prdata,
    output wire       pready,
    output reg        tx,
    input  wire       rx,
    output wire       irq
);
    reg [7:0]  ier, lcr, mcr, scr, dll, dlm;
    wire       dlab = lcr[7];

    // --- 16x baud tick ---
    reg [15:0] div_cnt;
    wire       tick = (div_cnt == 16'd0);
    always @(posedge clk)
        if (rst || tick) div_cnt <= {dlm, dll} - 16'd1;
        else             div_cnt <= div_cnt - 16'd1;

    // --- transmitter: THR (holding register) -> shift register -> tx ---
    reg [7:0] thr;
    reg       thr_full, tx_busy;
    reg [8:0] tx_shift;               // data bits then stop bit; start bit is sent first
    reg [3:0] tx_bits, tx_ticks;
    wire      thre = ~thr_full;
    wire      temt = ~thr_full & ~tx_busy;

    // --- receiver ---
    reg [1:0] rx_sync;                // two flip-flops: rx comes from outside the clock domain
    reg [7:0] rbr, rx_shift;
    reg       dr, rx_busy;
    reg [3:0] rx_bits, rx_ticks;

    // --- bus access ---
    assign pready = 1'b1;
    wire access = psel & penable;          // the edge that ends ACCESS
    wire wr     = access &  pwrite;
    wire rd     = access & ~pwrite;

    always @(*)
        case (paddr)
            3'd0: prdata = dlab ? dll : rbr;
            3'd1: prdata = dlab ? dlm : ier;
            3'd2: prdata = (ier[0] & dr)   ? 8'h04 :     // received data
                           (ier[1] & thre) ? 8'h02 :     // THR empty
                                             8'h01;      // nothing pending
            3'd3: prdata = lcr;
            3'd4: prdata = mcr;
            3'd5: prdata = {1'b0, temt, thre, 4'b0000, dr};
            3'd6: prdata = 8'h00;
            default: prdata = scr;
        endcase

    always @(posedge clk) begin
        if (rst) begin
            ier <= 8'd0; lcr <= 8'd0; mcr <= 8'd0; scr <= 8'd0; dll <= 8'd1; dlm <= 8'd0;
            thr_full <= 1'b0; tx_busy <= 1'b0; tx <= 1'b1;
            dr <= 1'b0; rx_busy <= 1'b0; rx_sync <= 2'b11;
        end else begin

            // register writes
            if (wr)
                case (paddr)
                    3'd0: if (dlab) dll <= pwdata; else begin thr <= pwdata; thr_full <= 1'b1; end
                    3'd1: if (dlab) dlm <= pwdata; else ier <= pwdata;
                    3'd3: lcr <= pwdata;
                    3'd4: mcr <= pwdata;
                    3'd7: scr <= pwdata;
                    default: ;
                endcase

            // a read's side effect
            if (rd && paddr == 3'd0 && !dlab) dr <= 1'b0;          // reading RBR takes the byte

            // transmitter
            if (!tx_busy) begin
                if (thr_full && !(wr && paddr == 3'd0 && !dlab)) begin
                    tx_shift <= {1'b1, thr};                       // stop bit, data
                    thr_full <= 1'b0;
                    tx_busy  <= 1'b1;
                    tx       <= 1'b0;                              // start bit
                    tx_bits  <= 4'd0;
                    tx_ticks <= 4'd0;
                end
            end else if (tick) begin
                tx_ticks <= tx_ticks + 4'd1;
                if (tx_ticks == 4'd15) begin                       // one bit time over
                    if (tx_bits == 4'd9) tx_busy <= 1'b0;          // start + 8 data + stop sent
                    else begin
                        tx       <= tx_shift[0];                   // LSB first
                        tx_shift <= {1'b1, tx_shift[8:1]};
                        tx_bits  <= tx_bits + 4'd1;
                    end
                end
            end

            // receiver: falling edge -> wait half a bit -> sample every 16 ticks
            rx_sync <= {rx_sync[0], rx};
            if (!rx_busy) begin
                if (!rx_sync[1]) begin rx_busy <= 1'b1; rx_ticks <= 4'd0; rx_bits <= 4'd0; end
            end else if (tick) begin
                rx_ticks <= rx_ticks + 4'd1;
                if (rx_ticks == 4'd7) begin                        // middle of a bit
                    if (rx_bits == 4'd0) begin
                        if (rx_sync[1]) rx_busy <= 1'b0;           // start bit gone: a glitch
                    end else if (rx_bits == 4'd9) begin            // stop bit
                        rx_busy <= 1'b0;
                        rbr <= rx_shift;
                        dr  <= 1'b1;
                    end else
                        rx_shift <= {rx_sync[1], rx_shift[7:1]};    // LSB first
                    rx_bits <= rx_bits + 4'd1;
                end
            end
        end
    end

    assign irq = (ier[0] & dr) | (ier[1] & thre);
endmodule
