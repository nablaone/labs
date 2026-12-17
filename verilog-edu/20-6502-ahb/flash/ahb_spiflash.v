`default_nettype none
`timescale 1ns/1ps

// SPI flash controller as an AHB-Lite slave: turns reads into a READ command
// on the SPI bus of a serial NOR flash chip (W25Q-style). Its only master is
// the cache (cache/ahb_cache.v), on a private AHB-Lite bus.
//
//   CS#   ‾‾\______________________________________________________/‾‾
//   MOSI     [ 03h: READ ][ 24-bit address, MSB first  ][ (ignored) ]
//   MISO                                                [ data byte ][ next byte ]...
//
// A single read: 40 SPI clocks (~82 system clocks) of HREADY low.
//
// Bursts. AHB marks each transfer with HTRANS:
//   NONSEQ  the first transfer of a burst (or a single one): any address
//   SEQ     the next transfer of the burst: the previous address + 1 (here)
//   IDLE    nothing
// The flash chip keeps sending the next byte for as long as CS# stays low. So
// when the address phase that arrives with a finished byte is SEQ, the
// controller keeps CS# low and clocks in just 8 more bits - no new command,
// no address (in lesson 16 Wishbone's CTI did this job). An 8-byte burst:
// 32 + 8 x 8 = 96 SPI clocks instead of 8 x 40 = 320.
//
// Note the pipelining: the master puts the next address (SEQ) on the bus
// while the current byte is still being read. The controller sees what comes
// next in the same clock in which it hands over this byte, and doesn't have to
// stop the SPI clock to wait for the master to make up its mind.
module ahb_spiflash (
    input  wire        clk,
    input  wire        rst,
    // AHB-Lite slave (the only slave on its bus: HSEL is always 1, and the
    // bus's HREADY is this slave's HREADYOUT)
    input  wire [13:0] haddr,              // offset in the 16 KB flash
    input  wire [1:0]  htrans,
    output wire [7:0]  hrdata,
    output wire        hreadyout,
    // SPI
    output reg         spi_cs_n,
    output reg         spi_sck,
    output wire        spi_mosi,
    input  wire        spi_miso
);
    localparam [1:0] IDLE = 2'd0, START = 2'd1, SHIFT = 2'd2, DONE = 2'd3;
    localparam [1:0] NONSEQ = 2'b10, SEQ = 2'b11;

    reg [1:0]  state;
    reg [31:0] out;                        // command + address, shifted out MSB first
    reg [7:0]  in;                         // the last 8 bits read from MISO
    reg [5:0]  bits;                       // rising edges still to go
    reg [13:0] cur;                        // the address being read
    assign spi_mosi  = out[31];
    assign hrdata    = in;
    assign hreadyout = (state == IDLE) || (state == DONE);

    wire start = htrans[1] && hreadyout;   // an address phase is accepted

    always @(posedge clk) begin
        if (rst) begin
            state <= IDLE; spi_cs_n <= 1'b1; spi_sck <= 1'b0; out <= 32'd0;
        end else
            case (state)
                IDLE:
                    if (start) begin cur <= haddr; state <= START; end
                START: begin                                      // CS# goes low, command out
                    out      <= {8'h03, 10'd0, cur};
                    spi_cs_n <= 1'b0;
                    bits     <= 6'd40;                            // command, address, data
                    state    <= SHIFT;
                end
                SHIFT:
                    if (!spi_sck) begin                           // rising edge next
                        spi_sck <= 1'b1;
                        in      <= {in[6:0], spi_miso};
                        bits    <= bits - 6'd1;
                    end else begin                                // falling edge next
                        spi_sck <= 1'b0;
                        out     <= {out[30:0], 1'b0};             // next bit onto MOSI
                        if (bits == 6'd0) state <= DONE;
                    end
                default:                                          // DONE: the byte is on HRDATA
                    if (start && htrans == SEQ && haddr == cur + 14'd1) begin
                        cur <= haddr; bits <= 6'd8; state <= SHIFT;   // the burst goes on
                    end else begin
                        spi_cs_n <= 1'b1;                         // end of the READ command
                        if (start) begin cur <= haddr; state <= START; end   // a new one
                        else state <= IDLE;
                    end
            endcase
    end
    wire unused = &{1'b0, NONSEQ};
endmodule
