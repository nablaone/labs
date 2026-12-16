`default_nettype none
`timescale 1ns/1ps

// Level-1 cache, one per core, coherent: it caches the shared RAM as well as
// the flash, and keeps its copies consistent with the other core's writes.
//
// Direct-mapped, 32 lines of 8 bytes, 8-bit tag (full CPU addresses):
//
//     15          8 7        3 2    0
//    +-------------+----------+------+
//    |  tag (8)    | line (5) | byte |
//    +-------------+----------+------+
//
// Three things can happen to a line:
//
//   read (req)      hit: answer next clock, no bus. Miss: fetch the 8-byte line
//                   over the bus (one block cycle), then answer.
//   own write (wr)  WRITE-THROUGH: the write itself goes to the bus anyway (the
//                   core sends it); if this cache holds the line, the byte is
//                   updated here too, so the core reads back what it wrote.
//                   No write-allocate: a write miss does not fetch the line.
//   snoop (inv)     another master's write completed on the shared bus. If
//                   this cache holds that address, the line is INVALIDATED:
//                   the next read misses and fetches the new value.
//
// Write-through + snoop-invalidate is the simplest coherence protocol: memory
// always has the newest value (so the video DMA never sees an old picture),
// and every other copy is thrown away the moment it goes out of date.
module l1cache (
    input  wire        clk,
    input  wire        rst,
    // from the CPU: a cacheable read, held until ack
    input  wire        req,
    input  wire [15:0] adr,
    output reg  [7:0]  dat,
    output reg         ack,
    // the CPU's own write, completing on the bus this clock (address: adr)
    input  wire        wr,
    input  wire [7:0]  wr_dat,
    // snoop: someone else's write completing on the shared bus
    input  wire        inv,
    input  wire [15:0] inv_adr,
    // to the bus: line fills
    output reg         m_cyc,
    output reg  [15:0] m_adr,
    input  wire [7:0]  m_dat,
    input  wire        m_ack,
    output wire        m_last          // this transfer ends the line fill
);
    reg [7:0]  data [0:255];
    reg [7:0]  tags [0:31];
    reg [31:0] valid;

    wire [7:0] a_tag  = adr[15:8];
    wire [4:0] a_line = adr[7:3];
    wire [2:0] a_byte = adr[2:0];
    wire       hit    = valid[a_line] && tags[a_line] == a_tag;

    // the snoop looks up its own address: a second read port on the tags
    wire [4:0] s_line = inv_adr[7:3];
    wire       s_hit  = valid[s_line] && tags[s_line] == inv_adr[15:8];

    reg [2:0]  cnt;
    reg [4:0]  fill_line;
    reg [15:0] hits, misses, invalidations, write_hits;   // for the testbench

    assign m_last = (cnt == 3'd7);

    always @(posedge clk) begin
        if (rst) begin
            valid <= 32'd0; m_cyc <= 1'b0; ack <= 1'b0;
            hits <= 16'd0; misses <= 16'd0; invalidations <= 16'd0; write_hits <= 16'd0;
        end else begin
            ack <= 1'b0;
            if (!m_cyc) begin
                if (req && !ack) begin
                    if (hit) begin
                        dat  <= data[{a_line, a_byte}];
                        ack  <= 1'b1;
                        hits <= hits + 16'd1;
                    end else begin                                  // miss: fetch the line
                        m_cyc     <= 1'b1;
                        m_adr     <= {adr[15:3], 3'b000};
                        cnt       <= 3'd0;
                        fill_line <= a_line;
                        valid[a_line] <= 1'b0;
                        tags[a_line]  <= a_tag;
                        misses    <= misses + 16'd1;
                    end
                end
            end else if (m_ack) begin                               // filling
                data[{fill_line, cnt}] <= m_dat;
                m_adr <= m_adr + 16'd1;
                cnt   <= cnt + 3'd1;
                if (cnt == 3'd7) begin
                    m_cyc <= 1'b0;
                    valid[fill_line] <= 1'b1;   // the request is still waiting: now it hits
                end
            end

            // write-through: keep our own copy up to date
            if (wr && hit) begin
                data[{a_line, a_byte}] <= wr_dat;
                write_hits <= write_hits + 16'd1;
            end

            // snoop: another master wrote this address - our copy is stale.
            // (It can't collide with our own fill or write: those hold the bus.)
            if (inv && s_hit) begin
                valid[s_line] <= 1'b0;
                invalidations <= invalidations + 16'd1;
            end
        end
    end
    wire unused = &{1'b0, inv_adr[2:0]};   // a line, not a byte, is invalidated
endmodule
