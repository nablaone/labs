`default_nettype none
`timescale 1ns/1ps

// Read cache for the SPI flash, with three bus ports:
//
//   system AHB --slave--> [ cache ] --master--> private AHB --> [ SPI flash controller ]
//   APB        --slave--> [ registers ]
//
// Direct-mapped, 8-byte lines, 2^LINE_BITS of them. Here 128 lines = 1 KB
// (lesson 16 had 32 = 256 bytes; at that size this firmware's line routine
// and picture loop evict each other - lesson 18 found the same):
//
//     13         10 9        3 2    0
//    +-------------+----------+------+
//    |  tag (4)    | line (7) | byte |
//    +-------------+----------+------+
//
// SLAVE side. A hit answers with no wait state: the line's byte is read on
// the edge that ends the address phase and is on HRDATA in the data phase,
// like RAM. A miss holds HREADYOUT low (the CPU waits) while the line is
// fetched, then answers.
//
// MASTER side. A miss fetches the line as one AHB burst, HBURST = INCR8:
//
//   clock      1        2        3            ...      8        9
//   HTRANS   < NONSEQ >< SEQ    >< SEQ     >  ...   < SEQ    >< IDLE   >
//   HADDR    < L+0    >< L+1    >< L+2     >  ...   < L+7    >
//   HRDATA              (L+0)    (L+1)        ...    (L+6)     (L+7)
//                       each data phase stretched by the flash (HREADY low)
//
// The address of beat k+1 is on the bus while beat k's data is being read - the
// pipeline at work - so the flash controller knows to keep its READ command
// going. Two counters track the two phases: `abeat` addresses sent, `dbeat`
// bytes received. The byte the CPU asked for is caught on its way in.
//
// With the cache disabled, a read is a single transfer (HBURST = SINGLE).
//
// Registers (APB, $D500):
//   0  CTRL     bit 0: enable; write bit 1 = 1: flush; write bit 2 = 1: clear counters
//   1  HITS_L   \  16-bit hit counter; reading HITS_L latches HITS_H
//   2  HITS_H   /
//   3  MISS_L   \  miss counter, the same
//   4  MISS_H   /
module ahb_cache #(
    parameter LINE_BITS = 7
) (
    input  wire        clk,
    input  wire        rst,
    // AHB-Lite slave: the flash region of the system bus
    input  wire        hsel,
    input  wire [13:0] haddr,
    input  wire [1:0]  htrans,
    input  wire        hwrite,
    input  wire        hready,
    output reg  [7:0]  hrdata,
    output wire        hreadyout,
    // AHB-Lite master: to the flash controller
    output wire [13:0] m_haddr,
    output wire [1:0]  m_htrans,
    output wire [2:0]  m_hburst,
    input  wire [7:0]  m_hrdata,
    input  wire        m_hready,
    // APB slave: registers
    input  wire        psel,
    input  wire        penable,
    input  wire        pwrite,
    input  wire [2:0]  paddr,
    input  wire [7:0]  pwdata,
    output reg  [7:0]  prdata,
    output wire        pready
);
    localparam [1:0] IDLE = 2'b00, NONSEQ = 2'b10, SEQ = 2'b11;
    localparam [2:0] SINGLE = 3'b000, INCR8 = 3'b101;

    localparam integer LINES = 1 << LINE_BITS;
    localparam integer TAG_BITS = 14 - LINE_BITS - 3;

    reg [7:0]          data  [0:LINES*8-1];
    reg [TAG_BITS-1:0] tags  [0:LINES-1];
    reg [LINES-1:0]    valid;
    reg        enable;
    reg [15:0] hits, misses;
    reg [7:0]  hits_hi, misses_hi;     // latched high bytes

    wire [TAG_BITS-1:0]  a_tag  = haddr[13:LINE_BITS+3];
    wire [LINE_BITS-1:0] a_line = haddr[LINE_BITS+2:3];
    wire [2:0] a_byte = haddr[2:0];
    wire       hit    = valid[a_line] && tags[a_line] == a_tag;

    // ---- slave side ----------------------------------------------------------------
    reg        busy;                   // fetching: the CPU's data phase is stretched
    reg        fill;                   // 1: a line fill (INCR8), 0: a single read
    reg [13:0] want;                   // the address the CPU asked for
    reg [13:0] base;                   // the first address of the fetch
    reg [3:0]  abeat, dbeat;           // address phases sent, data phases done
    reg        mdata;                  // a master transfer is in its data phase
    wire [3:0] beats = fill ? 4'd8 : 4'd1;

    wire start = hsel && htrans[1] && hready;
    assign hreadyout = !busy;

    // ---- master side: the burst ------------------------------------------------------
    assign m_htrans = !busy || abeat == beats ? IDLE : (abeat == 4'd0 ? NONSEQ : SEQ);
    assign m_haddr  = base + {10'd0, abeat};
    assign m_hburst = fill ? INCR8 : SINGLE;

    always @(posedge clk) begin
        if (rst) begin
            busy <= 1'b0; mdata <= 1'b0; valid <= 0; enable <= 1'b0;
            hits <= 16'd0; misses <= 16'd0;
        end else begin
            if (start && !hwrite) begin                 // a read: writes to flash are ignored
                want <= haddr;
                if (enable && hit) begin
                    hrdata <= data[{a_line, a_byte}];
                    hits   <= hits + 16'd1;
                end else begin
                    busy  <= 1'b1;
                    fill  <= enable;
                    base  <= enable ? {haddr[13:3], 3'b000} : haddr;
                    abeat <= 4'd0;
                    dbeat <= 4'd0;
                    if (enable) begin
                        valid[a_line] <= 1'b0;
                        tags[a_line]  <= a_tag;
                        misses <= misses + 16'd1;
                    end
                end
            end

            if (busy && m_hready) begin
                if (m_htrans[1]) abeat <= abeat + 4'd1;   // an address phase accepted
                mdata <= m_htrans[1];
                if (mdata) begin                          // a data phase done: a byte
                    if (fill) data[{want[LINE_BITS+2:3], dbeat[2:0]}] <= m_hrdata;
                    if (base + {10'd0, dbeat} == want) hrdata <= m_hrdata;   // the CPU's byte
                    dbeat <= dbeat + 4'd1;
                    if (dbeat == beats - 4'd1) begin
                        busy <= 1'b0;
                        if (fill) valid[want[LINE_BITS+2:3]] <= 1'b1;
                    end
                end
            end

            // registers: written at the end of the APB access phase
            if (psel && penable && pwrite && paddr == 3'd0) begin
                enable <= pwdata[0];
                if (pwdata[1]) valid <= 0;
                if (pwdata[2]) begin hits <= 16'd0; misses <= 16'd0; end
            end
            if (psel && penable && !pwrite) begin
                if (paddr == 3'd1) hits_hi   <= hits[15:8];
                if (paddr == 3'd3) misses_hi <= misses[15:8];
            end
        end
    end

    // APB read data: combinational, sampled by the bridge at the end of the access phase
    assign pready = 1'b1;
    always @(*)
        case (paddr)
            3'd0:    prdata = {7'd0, enable};
            3'd1:    prdata = hits[7:0];
            3'd2:    prdata = hits_hi;
            3'd3:    prdata = misses[7:0];
            3'd4:    prdata = misses_hi;
            default: prdata = 8'h00;
        endcase

    wire unused = &{1'b0, pwdata[7:3], htrans[0]};
endmodule
