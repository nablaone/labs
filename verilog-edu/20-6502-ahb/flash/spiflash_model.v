`default_nettype none
`timescale 1ns/1ps

// Simulation model of an SPI NOR flash chip (testbench only - this is the
// chip on the board, not part of the SoC). Supports the READ command (03h):
// 8 command bits and 24 address bits in on MOSI, then data bytes out on MISO,
// MSB first, the address counting up for as long as CS# stays low.
// Mode 0: inputs sampled on SCK rising, outputs changed on SCK falling.
module spiflash_model #(
    parameter SIZE      = 16384,
    parameter INIT_FILE = ""
) (
    input  wire cs_n,
    input  wire sck,
    input  wire mosi,
    output reg  miso
);
    reg [7:0]  mem [0:SIZE-1];
    reg [31:0] cmd_addr;
    reg [23:0] addr;
    integer    bits;

    initial begin
        miso = 1'b0;
        if (INIT_FILE != "") $readmemh(INIT_FILE, mem);
    end

    always @(negedge cs_n) bits = 0;

    always @(posedge sck) if (!cs_n) begin
        if (bits < 32) cmd_addr = {cmd_addr[30:0], mosi};
        bits = bits + 1;
        if (bits == 32) begin
            if (cmd_addr[31:24] != 8'h03)
                $display("spiflash_model: command %h not supported", cmd_addr[31:24]);
            addr = cmd_addr[23:0];
        end
    end

    always @(negedge sck) if (!cs_n && bits >= 32) begin
        if (bits > 32 && (bits - 32) % 8 == 0) addr = addr + 24'd1;    // next byte
        miso <= mem[addr % SIZE][7 - (bits - 32) % 8];
    end
endmodule
