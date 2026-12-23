`default_nettype none
`timescale 1ns/1ps

// SPI master at $F500, for the SD card. Mode 0, most significant bit first.
//
//   0  DATA  write: send this byte, and receive one at the same time
//            read:  the byte received last
//   1  CTRL  bit 0: select the card    bit 1: fast (6.3 MHz; otherwise 394 kHz,
//            which a card needs until it is initialised)
//            read, bit 7: a transfer is running (don't touch the other bits then)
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
    reg       select, fast, busy;
    reg [7:0] shift;               // out at the top, in at the bottom
    reg [2:0] bits;
    reg [4:0] div;                 // clocks left in this half of SCK
    reg [1:0] miso_s;              // miso comes from outside the clock domain
    wire [4:0] half = fast ? 5'd1 : 5'd31;

    assign mosi = shift[7] | !busy;                       // idle: high
    assign cs_n = !select;

    always @(posedge clk) begin
        miso_s <= {miso_s[0], miso};
        if (rst) begin
            select <= 1'b0;  fast <= 1'b0;  busy <= 1'b0;  sck <= 1'b0;  wb_ack_o <= 1'b0;
        end else begin
            wb_ack_o <= wb_stb_i & ~wb_ack_o;
            if (busy) begin
                if (div != 5'd0) div <= div - 5'd1;
                else begin
                    div <= half;
                    sck <= !sck;
                    if (sck) begin                        // falling edge: the bit was sampled
                        shift <= {shift[6:0], miso_s[1]}; // by both sides, on to the next one
                        bits  <= bits - 3'd1;
                        if (bits == 3'd0) busy <= 1'b0;
                    end
                end
            end
            if (wb_stb_i && !wb_ack_o) begin
                if (wb_we_i) begin
                    if (wb_adr_i) {fast, select} <= wb_dat_i[1:0];
                    else if (!busy) begin shift <= wb_dat_i;  bits <= 3'd7;  div <= half;  busy <= 1'b1; end
                end
                wb_dat_o <= wb_adr_i ? {busy, 5'd0, fast, select} : shift;
            end
        end
    end
endmodule
