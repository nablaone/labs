`default_nettype none
`timescale 1ns/1ps

// The 6502 as an AHB-Lite master (ARM's AMBA AHB-Lite: one master, many slaves).
//
// AHB splits every transfer into two phases, each at least one clock long:
//
//   ADDRESS phase: the master drives HADDR, HTRANS, HWRITE (what and where)
//   DATA phase:    HWDATA (a write) or HRDATA (a read) moves; the slave may
//                  stretch it with HREADY = 0 (wait states)
//
// and it overlaps them: the address phase of the next transfer happens in the
// same clock as the data phase of this one - a two-stage pipeline:
//
//   clock      1        2        3        4
//   HADDR    < A1     >< A2     >< A3     >
//   HWDATA/            < D1     >< D2     >< D3     >
//   HRDATA
//
// So a pipelined master gets one transfer per clock from a zero-wait slave.
// The 6502 cannot: its next address depends on the data it is reading (the
// opcode decides what comes next; an indirect read decides where). Its address
// appears only after the clock edge that delivered the data. So this master
// alternates: an address phase (NONSEQ), then a data phase in which it has
// nothing to ask for (IDLE). Two clocks per 6502 cycle - like lesson 14, with
// no gap clock: there is no arbiter to give the bus away to.
//
//   clock      1        2        3        4
//   HTRANS   < NONSEQ >< IDLE   >< NONSEQ >< IDLE   >
//   HADDR    < A1     >< (A1)   >< A2     >< (A2)   >
//   data              < D1     >          < D2     >
//   rdy      ________/‾‾‾‾‾‾‾‾\_________/‾‾‾‾‾‾‾‾\___   (the CPU steps)
//
// HREADY low stretches the data phase, and the CPU (RDY low) with it.
// HMASTLOCK: high across a read-modify-write (INC/DEC/shifts on memory). With
// one master nobody can come in between anyway; a multi-layer system would use
// it to keep other masters out, like Wishbone's held CYC.
module cpu6502_ahb (
    input  wire        clk,
    input  wire        rst,                // active high (AHB's HRESETn is active low)
    input  wire        irq,
    input  wire        nmi,
    // AHB-Lite master
    output wire [15:0] haddr,
    output wire [1:0]  htrans,             // 00 IDLE, 10 NONSEQ (01 BUSY, 11 SEQ: bursts, not used here)
    output wire        hwrite,
    output wire [2:0]  hsize,              // 000: a byte
    output wire [2:0]  hburst,             // 000: SINGLE
    output wire        hmastlock,
    output wire [7:0]  hwdata,
    input  wire [7:0]  hrdata,
    input  wire        hready,
    // for the testbench
    output wire        sync,
    output wire        rdy
);
    localparam [1:0] IDLE = 2'b00, NONSEQ = 2'b10;

    reg dphase;                            // 1: our transfer is in its data phase
    always @(posedge clk)
        if (rst)          dphase <= 1'b0;
        else if (!dphase) dphase <= hready;          // address phase accepted
        else if (hready)  dphase <= 1'b0;            // data phase done

    assign htrans = (!rst && !dphase) ? NONSEQ : IDLE;
    assign hsize  = 3'b000;
    assign hburst = 3'b000;
    assign rdy    = dphase && hready;      // the data arrives (or the write lands) this clock

    // The CPU holds its address and write data while rdy is low - through both
    // phases - so HWDATA is simply the CPU's data out, valid in the data phase.
    cpu6502 u_cpu (.clk(clk), .rst(rst), .irq(irq), .nmi(nmi), .rdy(rdy),
                   .addr(haddr), .data_in(hrdata), .data_out(hwdata),
                   .we(hwrite), .sync(sync), .lock(hmastlock));
endmodule
