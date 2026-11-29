// [exp12] Matrix-vector accelerator: LANES parallel dot4 lanes, each with
// its own weight bank, on the CPU's data bus (memory mapped). The software
// side, register map and a bit-exact C model are in common/sw/rt/accel.h.
//
// What it computes, for one START:
//   out[r] = sum_c  a[c] * W[r][c]      r < ROWS, c < COLS (int8 x int8 -> int32)
// The CPU then requantizes out[r] (one mulsr per row), as in exp 10.
//
// Signal flow (DSP view): LANES FIR filters side by side. The activation
// vector is the input line, broadcast to every lane; each lane has its own
// coefficient ROM (weight bank) and accumulator. Lane k computes rows
// k, k+LANES, k+2*LANES, ... (a "row group" g is the LANES rows
// g*LANES .. g*LANES+LANES-1), so lanes never need each other's results.
//
//                 ACT buffer (64 words)
//                      | a[c]  (one 32-bit word = 4 int8 per cycle)
//         +------------+------------+---- ... ----+
//         v            v            v             v
//      bank0 ->     bank1 ->     bank2 ->      bankN-1 ->   w[k][p]
//      dot4+acc     dot4+acc     dot4+acc      dot4+acc
//         |            |            |             |
//      out0[g]      out1[g]      out2[g]       outN-1[g]    int32 per row
//
// Weight layout (done by the uploading software, accel.h): row r of a
// matrix lives in bank r % LANES, at words base + (r / LANES) * COLS/4 ...
// So every lane reads the SAME local word address p in the same cycle, and
// p just counts up from base: group g occupies [base + g*C4, base+(g+1)*C4).
//
// Pipeline, one word per lane per cycle, no bubbles between groups:
//   issue (S0): read act[c] and bank[k][p]   (synchronous reads, BRAM-like)
//   MAC   (S1): acc = (first ? 0 : acc) + dot4(a, w); at the last word of a
//               group, also write acc into out[k][g]
// A START with ROWS rows and COLS columns keeps BUSY high for
// G*C4 + 1 cycles (G = ceil(ROWS/LANES), C4 = COLS/4): G*C4 issue cycles
// plus one cycle to drain S1.
//
// Bus: same timing as a RAM on soc_h's D port. A word write lands at the
// clock edge; a read returns data in the next cycle and holds it. Only
// full-word writes (wmask = 1111) do anything. Software must not write
// the act buffer, the weights or the registers while BUSY.
//
//   0x1100_0000  CTRL   w: start   r: bit 0 = BUSY
//   0x1100_0004  WBASE  word offset of the matrix in every bank
//   0x1100_0008  ROWS   1 .. OUT_ROWS
//   0x1100_000C  COLS   bytes, multiple of 4, 4 .. 4*ACT_WORDS
//   0x1100_0010  LANES  (read only)
//   0x1100_0014  BANKW  words per bank (read only)
//   0x1100_0018  BUSYC  cycles spent busy since reset (read only)
//   0x1100_0400  ACT    act[0..ACT_WORDS-1], 4 int8 per word (write only)
//   0x1100_1000  OUT    out[r] at + 4*r, int32 (read only)
//   0x1200_0000  WMEM   bank k, word i at + (k << 20) + 4*i (write only)
`timescale 1ns/1ps

module accel #(
    parameter LANES      = 8,                 // power of two, 1 .. 16
    parameter BANK_WORDS = 67584 / LANES,     // 264 KB of weights in total
    parameter OUT_ROWS   = 1024,
    parameter ACT_WORDS  = 64
) (
    input             clk,
    input             reset_n,
    input      [31:0] addr,
    input      [31:0] wdata,
    input      [3:0]  wmask,
    input             rstrb,
    output            hit,          // addr is in the accelerator's window
    output     [31:0] rdata
);
    localparam BW     = $clog2(BANK_WORDS);      // bank word address
    localparam GROUPS = OUT_ROWS / LANES;        // out words per lane
    localparam GW     = $clog2(GROUPS);

    // ---------------------------------------------------------------- decode
    wire is_regs = addr[31:12] == 20'h11000;
    wire is_act  = is_regs && addr[11:8] == 4'h4;
    wire is_out  = addr[31:12] == 20'h11001;
    wire is_wmem = addr[31:24] == 8'h12;
    assign hit   = addr[31:24] == 8'h11 || is_wmem;
    wire wr      = wmask == 4'hf;

    wire [9:0]  row  = addr[11:2];               // OUT row index
    wire [4:0]  lane = row % LANES;              // its lane ...
    wire [GW-1:0] grp = row / LANES;             // ... and row group

    // ---------------------------------------------------------------- state
    reg [31:0] act [0:ACT_WORDS-1];
    reg [BW:0]  wbase;                           // one bit wider: range check
    reg [10:0]  rows;
    reg [7:0]   cols4;                           // COLS / 4
    reg         busy;
    reg [31:0]  busyc;

    // issue stage S0
    reg         issuing;
    reg [BW:0]  p;                               // bank word being read
    reg [7:0]   c;                               // word within the row
    reg [GW-1:0] g, glast;                       // row group, last group
    // MAC stage S1 (control; the data registers live in the lanes)
    reg         s1_valid, s1_first, s1_last;
    reg [GW-1:0] s1_g;
    reg [31:0]  a1;                              // act word for S1

    wire start = is_regs && wr && addr[11:2] == 10'h000 && !busy &&
                 rows != 0 && cols4 != 0;

    always @(posedge clk) begin
        if (is_act && wr && !busy) act[addr[7:2]] <= wdata;
        if (issuing) a1 <= act[c];
    end

    always @(posedge clk) begin
        if (!reset_n) begin
            busy <= 1'b0; issuing <= 1'b0; s1_valid <= 1'b0; busyc <= 0;
            wbase <= 0; rows <= 0; cols4 <= 0;
        end else begin
            if (is_regs && wr && !busy) begin
                if (addr[11:2] == 10'h001) wbase <= wdata[BW:0];
                if (addr[11:2] == 10'h002) rows  <= wdata[10:0];
                if (addr[11:2] == 10'h003) cols4 <= wdata[9:2];
            end
            if (busy) busyc <= busyc + 1;

            // S0 -> S1
            s1_valid <= issuing;
            if (issuing) begin
                s1_first <= c == 0;
                s1_last  <= c == cols4 - 8'd1;
                s1_g     <= g;
                p        <= p + 1'b1;
                if (c == cols4 - 8'd1) begin
                    c <= 0;
                    g <= g + 1'b1;
                    if (g == glast) issuing <= 1'b0;
                end else
                    c <= c + 1'b1;
            end
            // S1: the last word of the last group is being accumulated
            if (s1_valid && s1_last && s1_g == glast) busy <= 1'b0;

            if (start) begin
                busy <= 1'b1; issuing <= 1'b1;
                p <= wbase; c <= 0; g <= 0;
                glast <= (rows - 11'd1) / LANES;
            end
        end
    end

    // ---------------------------------------------------------------- lanes
    wire [31:0] odata [0:LANES-1];
    genvar k;
    generate
        for (k = 0; k < LANES; k = k + 1) begin : L
            accel_lane #(.BANK_WORDS(BANK_WORDS), .BW(BW), .GROUPS(GROUPS), .GW(GW)) lane_k (
                .clk(clk),
                .we(is_wmem && wr && !busy && addr[23:20] == k),
                .waddr(addr[BW+1:2]), .wdata(wdata),
                .re(issuing), .raddr(p[BW-1:0]),
                .a1(a1), .s1_valid(s1_valid), .s1_first(s1_first),
                .s1_last(s1_last), .s1_g(s1_g),
                .ore(rstrb && is_out), .oaddr(grp), .odata(odata[k])
            );
        end
    endgenerate

    // ---------------------------------------------------------------- reads
    // Registers answer from rd_reg; OUT reads come from the lane's own
    // output RAM (registered there), selected by the lane latched here.
    reg [31:0] rd_reg;
    reg        rd_out;
    reg [4:0]  rd_lane;
    always @(posedge clk)
        if (rstrb && hit) begin
            rd_out  <= is_out;
            rd_lane <= lane;
            case (is_regs ? addr[11:2] : 10'h3ff)
                10'h000: rd_reg <= {31'b0, busy};
                10'h001: rd_reg <= wbase;
                10'h002: rd_reg <= rows;
                10'h003: rd_reg <= {cols4, 2'b00};
                10'h004: rd_reg <= LANES;
                10'h005: rd_reg <= BANK_WORDS;
                10'h006: rd_reg <= busyc;
                default: rd_reg <= 32'h0;
            endcase
        end
    assign rdata = rd_out ? odata[rd_lane] : rd_reg;
endmodule

// One lane: weight bank (written by the CPU's upload, read by S0), the
// dot4 + accumulator of S1, and the lane's slice of OUT.
module accel_lane #(
    parameter BANK_WORDS = 8448,
    parameter BW         = 14,
    parameter GROUPS     = 128,
    parameter GW         = 7
) (
    input              clk,
    input              we,
    input     [BW-1:0] waddr,
    input       [31:0] wdata,
    input              re,
    input     [BW-1:0] raddr,
    input       [31:0] a1,
    input              s1_valid, s1_first, s1_last,
    input     [GW-1:0] s1_g,
    input              ore,
    input     [GW-1:0] oaddr,
    output reg  [31:0] odata
);
    reg [31:0] bank [0:BANK_WORDS-1];
    reg [31:0] out  [0:GROUPS-1];
    reg [31:0] w1;                                // bank word for S1
    reg [31:0] acc;

    always @(posedge clk) begin
        if (we) bank[waddr] <= wdata;
        if (re) w1 <= bank[raddr];
    end

    // dot4: four signed 8x8 products and an adder tree (as exp 10's E stage)
    wire signed [15:0] d0 = $signed(a1[ 7: 0]) * $signed(w1[ 7: 0]);
    wire signed [15:0] d1 = $signed(a1[15: 8]) * $signed(w1[15: 8]);
    wire signed [15:0] d2 = $signed(a1[23:16]) * $signed(w1[23:16]);
    wire signed [15:0] d3 = $signed(a1[31:24]) * $signed(w1[31:24]);
    wire signed [17:0] dsum = ({{2{d0[15]}}, d0} + {{2{d1[15]}}, d1}) +
                              ({{2{d2[15]}}, d2} + {{2{d3[15]}}, d3});
    wire [31:0] sum = (s1_first ? 32'd0 : acc) + {{14{dsum[17]}}, dsum};

    always @(posedge clk) begin
        if (s1_valid) begin
            acc <= sum;
            if (s1_last) out[s1_g] <= sum;
        end
        if (ore) odata <= out[oaddr];
    end
endmodule
