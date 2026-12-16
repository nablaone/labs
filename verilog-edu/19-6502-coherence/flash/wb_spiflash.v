`default_nettype none
`timescale 1ns/1ps

// SPI flash controller: a Wishbone slave that turns bus reads into a READ
// command on the SPI bus of a serial NOR flash chip (W25Q-style).
// Here its only master is the cache (cache/wb_cache.v), on a private bus.
//
// Single read (CTI = 000, "classic"): 40 SPI clocks, about 82 system clocks.
//
//   CS#   ‾‾\______________________________________________________/‾‾
//   MOSI     [ 03h: READ ][ 24-bit address, MSB first  ][ (ignored) ]
//   MISO                                                [ data byte ]
//
// Burst (added in 16-6502-cache): the flash chip keeps sending the next byte
// for as long as CS# stays low. Wishbone's CTI signal (Cycle Type Identifier)
// says whether another transfer at the next address will follow:
//
//   CTI = 000  classic: this is a single transfer
//   CTI = 010  incrementing burst: the next transfer is at address + 1
//   CTI = 111  end of burst: this is the last one
//
// So while CTI says "more", the controller keeps CS# low after the ACK and
// clocks in 8 more bits for the next transfer - no new command, no address.
// An 8-byte line: 32 + 8 x 8 = 96 SPI clocks (~200 system clocks) instead of
// 8 x 40 = 320 (~660).
// Writes are ignored (programming flash needs more commands); they still ACK.
module wb_spiflash (
    input  wire        clk,
    input  wire        rst,
    input  wire        wb_cyc_i,
    input  wire        wb_stb_i,
    input  wire        wb_we_i,
    input  wire [13:0] wb_adr_i,       // offset in the 16 KB flash
    input  wire [2:0]  wb_cti_i,
    output reg  [7:0]  wb_dat_o,
    output reg         wb_ack_o,
    // SPI
    output reg         spi_cs_n,
    output reg         spi_sck,
    output wire        spi_mosi,
    input  wire        spi_miso
);
    localparam [1:0] IDLE = 2'd0, SHIFT = 2'd1, DONE = 2'd2, HOLD = 2'd3;
    localparam [2:0] CTI_INCR = 3'b010;

    reg [1:0]  state;
    reg [31:0] out;                    // command + address, shifted out MSB first
    reg [7:0]  in;                     // the last 8 bits read from MISO
    reg [5:0]  bits;                   // rising edges still to go
    assign spi_mosi = out[31];

    wire req = wb_cyc_i && wb_stb_i && !wb_ack_o;

    always @(posedge clk) begin
        if (rst) begin
            state <= IDLE; spi_cs_n <= 1'b1; spi_sck <= 1'b0; out <= 32'd0; wb_ack_o <= 1'b0;
        end else begin
            wb_ack_o <= 1'b0;
            case (state)
                IDLE:
                    if (req) begin
                        if (wb_we_i) wb_ack_o <= 1'b1;                    // flash is read-only here
                        else begin
                            out      <= {8'h03, 10'd0, wb_adr_i};         // READ, address
                            spi_cs_n <= 1'b0;
                            bits     <= 6'd40;                            // command, address, data
                            state    <= SHIFT;
                        end
                    end
                SHIFT:
                    if (!spi_sck) begin                                   // rising edge next
                        spi_sck <= 1'b1;
                        in      <= {in[6:0], spi_miso};
                        bits    <= bits - 6'd1;
                    end else begin                                        // falling edge next
                        spi_sck <= 1'b0;
                        out     <= {out[30:0], 1'b0};                     // next bit onto MOSI
                        if (bits == 6'd0) state <= DONE;
                    end
                DONE: begin
                    wb_dat_o <= in;
                    wb_ack_o <= 1'b1;
                    if (wb_cti_i == CTI_INCR) state <= HOLD;              // more to come: keep CS# low
                    else begin spi_cs_n <= 1'b1; state <= IDLE; end
                end
                default:                                                  // HOLD: wait for the next transfer
                    if (!wb_cyc_i) begin spi_cs_n <= 1'b1; state <= IDLE; end   // master gave up
                    else if (req) begin bits <= 6'd8; state <= SHIFT; end      // just 8 more bits
            endcase
        end
    end
endmodule
