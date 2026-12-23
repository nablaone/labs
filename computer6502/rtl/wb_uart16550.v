`default_nettype none
`timescale 1ns/1ps

// UART with the 16550's register layout (as in a PC's COM port), at $F000.
// 8N1 only. Received bytes wait in a 16-byte FIFO (always on), so a burst
// survives while a context switch keeps interrupts masked. No transmit FIFO.
//
//   offset  read                      write
//     0     RBR  received byte        THR  byte to send          (DLAB = 0)
//     0     DLL  divisor, low byte    DLL                        (DLAB = 1)
//     1     IER  interrupt enable     IER: bit0 received data, bit1 THR empty
//     1     DLM  divisor, high byte   DLM                        (DLAB = 1)
//     2     IIR  interrupt id         (FCR, ignored)
//     3     LCR  line control         LCR: bit 7 = DLAB, the rest stored only
//     4     MCR                       MCR (stored only)
//     5     LSR  line status: bit0 DR data ready, bit1 OE overrun (a byte was lost;
//                reading LSR clears it), bit5 THRE, bit6 TEMT
//     6     MSR  (0)
//     7     SCR  scratch              SCR
//
// Baud rate = clk / (16 * divisor). At 25.2 MHz,
// divisor 14 gives 112500 baud: 2.3 % below 115200, well inside what a UART
// tolerates (the receiver resynchronizes on every start bit).
// Each bit is 16 ticks of the 16x clock; the receiver samples in the middle.
//
// irq is high while an enabled condition holds (level, like the 6502's IRQ):
// received data (until the FIFO is read empty) or THR empty (cleared by writing THR).
module wb_uart16550 (
    input  wire       clk,
    input  wire       rst,
    input  wire       wb_stb_i,
    input  wire       wb_we_i,
    input  wire [2:0] wb_adr_i,
    input  wire [7:0] wb_dat_i,
    output reg  [7:0] wb_dat_o,
    output reg        wb_ack_o,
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
    reg [7:0] rx_shift;
    reg       rx_busy, overrun;
    reg [7:0] fifo [0:15];
    reg [3:0] wptr, rptr;
    reg [4:0] count /* verilator public_flat_rd */;
    wire      dr  = (count != 5'd0);
    wire [7:0] rbr = fifo[rptr];
    reg [3:0] rx_bits, rx_ticks;

    // --- bus access ---
    wire access = wb_stb_i & ~wb_ack_o;
    wire wr     = access &  wb_we_i;
    wire rd     = access & ~wb_we_i;

    // --- receive FIFO ---
    wire rx_done = rx_busy && tick && rx_ticks == 4'd7 && rx_bits == 4'd9;    // in the stop bit
    wire push    = rx_done && !count[4];
    wire pop     = rd && wb_adr_i == 3'd0 && !dlab && dr;
    always @(posedge clk) if (push) fifo[wptr] <= rx_shift;
    always @(posedge clk)
        if (rst) begin wptr <= 4'd0; rptr <= 4'd0; count <= 5'd0; overrun <= 1'b0; end
        else begin
            if (push) wptr <= wptr + 4'd1;
            if (pop)  rptr <= rptr + 4'd1;
            count <= count + {4'd0, push} - {4'd0, pop};
            if (rx_done && count[4])          overrun <= 1'b1;
            else if (rd && wb_adr_i == 3'd5)  overrun <= 1'b0;
        end

    always @(posedge clk) begin
        if (rst) begin
            ier <= 8'd0; lcr <= 8'd0; mcr <= 8'd0; scr <= 8'd0; dll <= 8'd1; dlm <= 8'd0;
            thr_full <= 1'b0; tx_busy <= 1'b0; tx <= 1'b1;
            rx_busy <= 1'b0; rx_sync <= 2'b11;
            wb_ack_o <= 1'b0;
        end else begin
            wb_ack_o <= wb_stb_i & ~wb_ack_o;

            // register writes
            if (wr)
                case (wb_adr_i)
                    3'd0: if (dlab) dll <= wb_dat_i; else begin thr <= wb_dat_i; thr_full <= 1'b1; end
                    3'd1: if (dlab) dlm <= wb_dat_i; else ier <= wb_dat_i;
                    3'd3: lcr <= wb_dat_i;
                    3'd4: mcr <= wb_dat_i;
                    3'd7: scr <= wb_dat_i;
                    default: ;
                endcase

            // register reads (registered, like everything on this bus)
            if (rd) begin
                case (wb_adr_i)
                    3'd0: wb_dat_o <= dlab ? dll : rbr;
                    3'd1: wb_dat_o <= dlab ? dlm : ier;
                    3'd2: wb_dat_o <= (ier[0] & dr)   ? 8'h04 :     // received data
                                      (ier[1] & thre) ? 8'h02 :     // THR empty
                                                        8'h01;      // nothing pending
                    3'd3: wb_dat_o <= lcr;
                    3'd4: wb_dat_o <= mcr;
                    3'd5: wb_dat_o <= {1'b0, temt, thre, 3'b000, overrun, dr};
                    3'd6: wb_dat_o <= 8'h00;
                    default: wb_dat_o <= scr;
                endcase
            end

            // transmitter
            if (!tx_busy) begin
                if (thr_full && !(wr && wb_adr_i == 3'd0 && !dlab)) begin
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
                        rx_busy <= 1'b0;                       // rx_done: into the FIFO
                    end else
                        rx_shift <= {rx_sync[1], rx_shift[7:1]};    // LSB first
                    rx_bits <= rx_bits + 4'd1;
                end
            end
        end
    end

    assign irq = (ier[0] & dr) | (ier[1] & thre);
endmodule
