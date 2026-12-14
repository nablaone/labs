`default_nettype none
`timescale 1ns/1ps

// SPI flash controller: a Wishbone slave that turns each bus read into a READ
// command on the SPI bus of a serial NOR flash chip (W25Q-style; FPGA boards and
// microcontrollers boot from these). Mapped at $C000-$CFFF and $D800-$FFFF, where
// the Atari XL has its OS ROM; flash offset = CPU address - $C000.
//
// One read = 40 SPI clocks, mode 0 (SCK idles low; both sides sample on the
// rising edge and change their output on the falling edge):
//
//   CS#   ‾‾\______________________________________________________/‾‾
//   MOSI     [ 03h: READ ][ 24-bit address, MSB first  ][ (ignored) ]
//   MISO                                                [ data byte ]
//
// SCK = clk / 2, so a byte costs about 82 clocks: the CPU waits (no ACK) all
// that time. That is why real systems copy code from flash into RAM at boot
// (the firmware here does too) or add a cache.
// Writes are ignored (programming flash needs more commands); they still ACK.
module wb_spiflash (
    input  wire        clk,
    input  wire        rst,
    input  wire        wb_stb_i,
    input  wire        wb_we_i,
    input  wire [13:0] wb_adr_i,       // offset in the 16 KB window
    output reg  [7:0]  wb_dat_o,
    output reg         wb_ack_o,
    // SPI
    output reg         spi_cs_n,
    output reg         spi_sck,
    output wire        spi_mosi,
    input  wire        spi_miso
);
    localparam [1:0] IDLE = 2'd0, SHIFT = 2'd1, DONE = 2'd2;

    reg [1:0]  state;
    reg [31:0] out;                    // command + address, shifted out MSB first
    assign spi_mosi = out[31];
    reg [7:0]  in;                     // the last 8 bits read from MISO
    reg [5:0]  bits;                   // rising edges so far

    always @(posedge clk) begin
        if (rst) begin
            state <= IDLE; spi_cs_n <= 1'b1; spi_sck <= 1'b0; out <= 32'd0; wb_ack_o <= 1'b0;
        end else begin
            wb_ack_o <= 1'b0;
            case (state)
                IDLE:
                    if (wb_stb_i && !wb_ack_o) begin
                        if (wb_we_i) wb_ack_o <= 1'b1;                    // flash is read-only here
                        else begin
                            out      <= {8'h03, 10'd0, wb_adr_i};         // READ, address
                            spi_cs_n <= 1'b0;
                            bits     <= 6'd0;
                            state    <= SHIFT;
                        end
                    end
                SHIFT:
                    if (!spi_sck) begin                                   // rising edge next
                        spi_sck <= 1'b1;
                        in      <= {in[6:0], spi_miso};
                        bits    <= bits + 6'd1;
                    end else begin                                        // falling edge next
                        spi_sck  <= 1'b0;
                        out      <= {out[30:0], 1'b0};                    // next bit onto MOSI
                        if (bits == 6'd40) state <= DONE;
                    end
                default: begin                                            // DONE
                    spi_cs_n <= 1'b1;
                    wb_dat_o <= in;
                    wb_ack_o <= 1'b1;
                    state    <= IDLE;
                end
            endcase
        end
    end
endmodule
