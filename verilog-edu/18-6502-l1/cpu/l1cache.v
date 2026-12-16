`default_nettype none
`timescale 1ns/1ps

// Level-1 cache: one per core, between the 6502 and the shared bus.
//
// It caches reads from the flash region only ($C000-$CFFF, $D800-$FFFF): the
// code and the read-only constants. The 6502 has one bus for code and data and
// does not say which an access is (SYNC marks only opcode fetches, not the
// operand bytes), so "instruction cache" here means "cache of the read-only
// memory the code lives in". Read-only means a copy can never be stale: no
// coherence problem, even with one copy in each core.
//
// Same organization as the flash cache of lesson 16 - direct-mapped, 32 lines
// of 8 bytes - with an 8-bit tag, because it sees full CPU addresses:
//
//     15          8 7        3 2    0
//    +-------------+----------+------+
//    |  tag (8)    | line (5) | byte |
//    +-------------+----------+------+
//
// Hit: answer inside the core, one clock later - the bus never sees it.
// Miss: fetch the 8-byte line over the bus as one Wishbone block cycle (CYC
// held for all 8 transfers), from the shared flash cache behind the bus - the
// level 2.
module l1cache (
    input  wire        clk,
    input  wire        rst,
    // from the CPU: a cacheable read, held until ack
    input  wire        req,
    input  wire [15:0] adr,
    output reg  [7:0]  dat,
    output reg         ack,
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

    reg [2:0]  cnt;
    reg [4:0]  fill_line;
    reg [15:0] hits, misses;           // for the testbench

    assign m_last = (cnt == 3'd7);

    always @(posedge clk) begin
        if (rst) begin
            valid <= 32'd0; m_cyc <= 1'b0; ack <= 1'b0; hits <= 16'd0; misses <= 16'd0;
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
        end
    end
endmodule
