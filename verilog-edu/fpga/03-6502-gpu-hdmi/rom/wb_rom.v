`default_nettype none
`timescale 1ns/1ps

// ROM as a Wishbone B4 slave: the 16 KB firmware window $C000-$FFFF (the
// interconnect's "flash" select), filled from a hex file when the FPGA loads.
// It takes the place of 14's SPI flash controller: on the Tang Nano 20K the
// only flash chip holds the bitstream, on the FPGA's configuration pins.
//
// Same handshake as wb_ram, so a read takes 2 clocks instead of ~82.
// yosys turns this into 8 block RAMs and puts the file's contents in the
// bitstream; Icarus loads the same file, so simulation and hardware match.
// Writes are ignored (and still ACK), as the flash controller did.
module wb_rom #(
    parameter INIT_FILE = "firmware/rom.hex"
) (
    input  wire        clk,
    input  wire        wb_stb_i,
    input  wire        wb_we_i,
    input  wire [13:0] wb_adr_i,       // offset in the 16 KB window
    output reg  [7:0]  wb_dat_o,
    output reg         wb_ack_o
);
    reg [7:0] mem [0:16383];
    initial $readmemh(INIT_FILE, mem);

    initial wb_ack_o = 1'b0;

    always @(posedge clk) begin
        wb_ack_o <= wb_stb_i & ~wb_ack_o;
        if (wb_stb_i & ~wb_ack_o) wb_dat_o <= mem[wb_adr_i];
    end

    wire unused = &{1'b0, wb_we_i};
endmodule
