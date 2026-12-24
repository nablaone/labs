`default_nettype none
`timescale 1ns/1ps

// SPI master at $F500, for the SD card. Mode 0, most significant bit first.
//
//   0  DATA  write: send this byte, and receive one at the same time
//            read:  the byte received last
//   1  CTRL  bit 0: select the card    bit 1: fast (6.3 MHz; otherwise 394 kHz,
//            which a card needs until it is initialised)
//            read, bit 7: a transfer is running (don't touch the other bits then)
//
// THE WIRES
//   sck   the clock. Only we drive it: the card never sends by itself.
//   mosi  data to the card          (master out, slave in)
//   miso  data from the card        (master in, slave out)
//   cs_n  low: the card is selected and listens
//
// ONE SHIFT REGISTER DOES BOTH DIRECTIONS
// Our 8 bits and the card's 8 bits form a ring. Every clock pulse moves it on by one:
//
//        +--------- shift ---------+   mosi    +------ in the card ------+
//        | 7  6  5  4  3  2  1  0  | --------> |                         |
//        +-------------------------+           +-------------------------+
//                    ^                 miso                  |
//                    +---------------------------------------+
//
// Bit 7 leaves on mosi while the card's bit comes in at bit 0. After 8 pulses our
// byte is in the card, and the card's byte is in `shift`. So sending and receiving are
// the same thing:
//   to send     write the byte to DATA, and ignore what came back;
//   to receive  write $FF to DATA (the card takes it for silence), wait until bit 7
//               of CTRL is 0, and read DATA.
//
// ONE BYTE ON THE WIRES (mode 0: sck rests low)
//
//   sck    ______/~~\__/~~\__/~~\__/~~\__/~~\__/~~\__/~~\__/~~\______
//   mosi   ~~~X 7   X 6   X 5   X 4   X 3   X 2   X 1   X 0   X~~~~~~
//   miso   ---X 7   X 6   X 5   X 4   X 3   X 2   X 1   X 0   X------
//                ^ rising edge: the data is steady, and the receiver reads it
//                   ^ falling edge: both senders put out their next bit
//
// Each bit is put out half a period before it is read, so it has time to arrive.
module wb_spi (
    input  wire       clk,
    input  wire       rst,
    input  wire       wb_stb_i,
    input  wire       wb_we_i,
    input  wire       wb_adr_i,
    input  wire [7:0] wb_dat_i,
    output reg  [7:0] wb_dat_o,
    output reg        wb_ack_o,
    output reg        sck,
    output wire       mosi,
    input  wire       miso,
    output wire       cs_n
);
    reg       select, fast;        // CTRL bits 0 and 1
    reg       busy;                // a byte is on its way: 8 sck pulses
    reg [7:0] shift;               // out at the top, in at the bottom
    reg [2:0] bits;                // bits still to come after this one: 7 to 0
    reg [4:0] div;                 // clocks left in this half of SCK
    reg [1:0] miso_s;              // miso comes from outside the clock domain

    // Clocks in half a period of sck, minus 1. The clock is 25.2 MHz:
    //   fast   2 + 2 clocks per bit:   6.3 MHz, a byte in 1.3 us
    //   slow  32 + 32 clocks per bit:  394 kHz, a byte in 20 us
    wire [4:0] half = fast ? 5'd1 : 5'd31;

    // SENDING needs no more than this: the top bit of `shift` is always on the wire.
    // Between bytes the wire is high, which the card takes for silence.
    assign mosi = shift[7] | !busy;                       // idle: high
    assign cs_n = !select;

    always @(posedge clk) begin
        // RECEIVING, first step: two flip-flops in a row. The card changes miso at any
        // moment relative to our clock, and a flip-flop that samples a changing signal
        // can take a while to settle. The second one sees it settled. So miso_s[1] is
        // miso as it was two clocks ago.
        miso_s <= {miso_s[0], miso};

        if (rst) begin
            select <= 1'b0;  fast <= 1'b0;  busy <= 1'b0;  sck <= 1'b0;  wb_ack_o <= 1'b0;
        end else begin
            wb_ack_o <= wb_stb_i & ~wb_ack_o;

            // ---- the transfer: runs by itself after a write to DATA ----
            if (busy) begin
                if (div != 5'd0) div <= div - 5'd1;       // wait for the end of this half
                else begin
                    div <= half;
                    sck <= !sck;
                    // sck was low: this is the rising edge. The card reads mosi now;
                    // we have nothing to do.
                    //
                    // sck was high: this is the falling edge. Everything moves up by one:
                    //   - our next bit gets to shift[7], and so to mosi;
                    //   - the card's bit goes in at the bottom. It is miso from two clocks
                    //     ago, before the card could react to this edge. (Fast, a half is
                    //     two clocks, so that is exactly the rising edge.)
                    if (sck) begin
                        shift <= {shift[6:0], miso_s[1]};
                        bits  <= bits - 3'd1;
                        if (bits == 3'd0) busy <= 1'b0;   // that was the 8th: sck stays low
                    end
                end
            end

            // ---- the CPU's side ----
            if (wb_stb_i && !wb_ack_o) begin
                if (wb_we_i) begin
                    if (wb_adr_i) {fast, select} <= wb_dat_i[1:0];
                    // A write to DATA starts a transfer: bit 7 is on mosi from the next clock
                    // on, and half a period later comes the first rising edge. During a
                    // transfer the write is ignored, so software must wait for bit 7 of CTRL.
                    else if (!busy) begin shift <= wb_dat_i;  bits <= 3'd7;  div <= half;  busy <= 1'b1; end
                end
                // DATA is `shift` itself: the card's byte, once the transfer is over.
                wb_dat_o <= wb_adr_i ? {busy, 5'd0, fast, select} : shift;
            end
        end
    end
endmodule
