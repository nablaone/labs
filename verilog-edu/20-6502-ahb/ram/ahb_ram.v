`default_nettype none
`timescale 1ns/1ps

// RAM as an AHB-Lite slave: 48 KB at $0000-$BFFF, zero wait states.
//
// The address phase brings the address; the data phase, a clock later, brings
// the data. Block RAM fits that well for reads: the address goes into the RAM
// on the clock edge that ends the address phase, and the byte comes out
// during the data phase.
//
// Writes are the awkward case: HWDATA only arrives in the data phase. So the
// slave remembers the address (waddr) and writes on the edge that ends the
// data phase. If the very next transfer reads that same address, its address
// enters the RAM on that same edge and would see the OLD byte - so a bypass
// hands it the byte being written. (This 6502 master never reads right after
// a write - there is an IDLE between them - but a pipelined master does.)
module ahb_ram #(
    parameter SIZE = 49152
) (
    input  wire        clk,
    input  wire        rst,
    input  wire        hsel,
    input  wire [15:0] haddr,
    input  wire [1:0]  htrans,
    input  wire        hwrite,
    input  wire [7:0]  hwdata,
    input  wire        hready,
    output reg  [7:0]  hrdata,
    output wire        hreadyout
);
    reg [7:0]  mem [0:SIZE-1];
    reg        wpend;                       // a write is in its data phase
    reg [15:0] waddr;

    wire start = hsel && htrans[1] && hready;   // an address phase is accepted (NONSEQ or SEQ)

    assign hreadyout = 1'b1;                // never needs a wait state

    always @(posedge clk)
        if (rst) wpend <= 1'b0;
        else begin
            if (wpend) mem[waddr] <= hwdata;                 // end of the write's data phase
            if (hready) begin
                wpend <= start && hwrite;
                waddr <= haddr;
                if (start && !hwrite)
                    hrdata <= (wpend && waddr == haddr) ? hwdata : mem[haddr];
            end
        end
    wire unused = &{1'b0, htrans[0]};      // NONSEQ or SEQ: the same to us
endmodule
