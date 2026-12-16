`default_nettype none
`timescale 1ns/1ps

// Read cache for the SPI flash: the CPU runs its code straight from flash
// ("execute in place"), and this cache keeps the recently used parts close.
//
//   system bus --> [ cache ] --private bus--> [ SPI flash controller ] --> chip
//                    ^ registers at $D500
//
// Direct-mapped, 2^LINE_BITS lines of 8 bytes. In lesson 16 it was 32 lines
// (256 bytes); here, as the level 2 behind the cores' 256-byte L1 caches, it
// is 128 lines = 1 KB. An L2 the same shape as the L1 would have the same
// conflicts and help with none of them (see the README). The 14-bit flash
// address is cut into three fields (for 128 lines):
//
//     13    10 9          3 2    0
//    +--------+------------+------+
//    | tag (4)|  line (7)  | byte |
//    +--------+------------+------+
//
//   line: which line this address can live in (only one: "direct")
//   tag:  stored with the line, says which part of flash the line now holds
//   byte: which byte of the 8
//
// Hit (the line is valid and its tag matches): answer from the cache in one
// clock, like RAM. Miss: read the whole line from flash as one 8-byte burst
// (Wishbone CTI = incrementing), store it, then answer. The neighbours come
// along for free - code runs forward, so they are usually needed next.
//
// Registers ($D500):
//   0  CTRL     bit 0: enable (0 = every read goes to flash, like lesson 15
//               without the copy to RAM); write bit 1 = 1: flush (all lines
//               invalid); write bit 2 = 1: clear the counters
//   1  HITS_L   \  16-bit hit counter. Reading HITS_L also latches HITS_H, so
//   2  HITS_H   /  the two halves belong together (the counter keeps running
//   3  MISS_L   \  between the CPU's two reads - the CPU's own code fetches
//   4  MISS_H   /  count!). Same for the miss counter.
// Reads with the cache disabled are counted as neither.
module wb_cache #(
    parameter LINE_BITS = 7            // 2^7 = 128 lines of 8 bytes = 1 KB
) (
    input  wire        clk,
    input  wire        rst,
    // slave: the flash region of the system bus
    input  wire        wbs_stb_i,
    input  wire        wbs_we_i,
    input  wire [13:0] wbs_adr_i,
    output reg  [7:0]  wbs_dat_o,
    output reg         wbs_ack_o,
    // slave: registers
    input  wire        wbr_stb_i,
    input  wire        wbr_we_i,
    input  wire [2:0]  wbr_adr_i,
    input  wire [7:0]  wbr_dat_i,
    output reg  [7:0]  wbr_dat_o,
    output reg         wbr_ack_o,
    // master: to the flash controller
    output reg         wbm_cyc_o,
    output wire        wbm_stb_o,
    output reg  [13:0] wbm_adr_o,
    output reg  [2:0]  wbm_cti_o,
    input  wire [7:0]  wbm_dat_i,
    input  wire        wbm_ack_i
);
    localparam [1:0] IDLE = 2'd0, PASS = 2'd1, FILL = 2'd2;
    localparam [2:0] CTI_CLASSIC = 3'b000, CTI_INCR = 3'b010, CTI_END = 3'b111;

    localparam LINES    = 1 << LINE_BITS;
    localparam TAG_BITS = 14 - LINE_BITS - 3;

    reg [7:0]          data  [0:LINES*8-1];
    reg [TAG_BITS-1:0] tags  [0:LINES-1];
    reg [LINES-1:0]    valid;
    reg        enable;
    reg [15:0] hits, misses;
    reg [7:0]  hits_hi, misses_hi;     // latched high bytes

    wire [TAG_BITS-1:0]  a_tag  = wbs_adr_i[13:LINE_BITS+3];
    wire [LINE_BITS-1:0] a_line = wbs_adr_i[LINE_BITS+2:3];
    wire [2:0]           a_byte = wbs_adr_i[2:0];
    wire       hit    = valid[a_line] && tags[a_line] == a_tag;

    reg [1:0]  state;
    reg [2:0]  cnt;                    // bytes of the line filled so far
    reg [LINE_BITS-1:0] fill_line;

    assign wbm_stb_o = wbm_cyc_o;

    wire req      = wbs_stb_i && !wbs_ack_o;
    wire reg_req  = wbr_stb_i && !wbr_ack_o;

    always @(posedge clk) begin
        if (rst) begin
            state <= IDLE; wbm_cyc_o <= 1'b0; wbs_ack_o <= 1'b0; wbr_ack_o <= 1'b0;
            valid <= {LINES{1'b0}}; enable <= 1'b0; hits <= 16'd0; misses <= 16'd0;
        end else begin
            wbs_ack_o <= 1'b0;

            case (state)
                IDLE:
                    if (req) begin
                        if (wbs_we_i) wbs_ack_o <= 1'b1;                 // read-only
                        else if (!enable) begin                          // straight to flash
                            wbm_cyc_o <= 1'b1;
                            wbm_adr_o <= wbs_adr_i;
                            wbm_cti_o <= CTI_CLASSIC;
                            state     <= PASS;
                        end else if (hit) begin
                            wbs_dat_o <= data[{a_line, a_byte}];
                            wbs_ack_o <= 1'b1;
                            hits      <= hits + 16'd1;
                        end else begin                                   // miss: fetch the line
                            wbm_cyc_o <= 1'b1;
                            wbm_adr_o <= {wbs_adr_i[13:3], 3'b000};
                            wbm_cti_o <= CTI_INCR;
                            cnt       <= 3'd0;
                            fill_line <= a_line;
                            valid[a_line] <= 1'b0;
                            tags[a_line]  <= a_tag;
                            misses    <= misses + 16'd1;
                            state     <= FILL;
                        end
                    end
                PASS:
                    if (wbm_ack_i) begin
                        wbs_dat_o <= wbm_dat_i;
                        wbs_ack_o <= 1'b1;
                        wbm_cyc_o <= 1'b0;
                        state     <= IDLE;
                    end
                default:                                                 // FILL
                    if (wbm_ack_i) begin
                        data[{fill_line, cnt}] <= wbm_dat_i;
                        wbm_adr_o <= wbm_adr_o + 14'd1;
                        cnt       <= cnt + 3'd1;
                        if (cnt == 3'd6) wbm_cti_o <= CTI_END;           // the next one is the last
                        if (cnt == 3'd7) begin
                            wbm_cyc_o <= 1'b0;
                            valid[fill_line] <= 1'b1;
                            state <= IDLE;       // the request is still waiting: now it hits
                        end
                    end
            endcase

            // registers
            wbr_ack_o <= wbr_stb_i & ~wbr_ack_o;
            if (reg_req) begin
                if (wbr_we_i && wbr_adr_i == 3'd0) begin
                    enable <= wbr_dat_i[0];
                    if (wbr_dat_i[1]) valid <= {LINES{1'b0}};
                    if (wbr_dat_i[2]) begin hits <= 16'd0; misses <= 16'd0; end
                end
                case (wbr_adr_i)
                    3'd0: wbr_dat_o <= {7'd0, enable};
                    3'd1: begin wbr_dat_o <= hits[7:0];   hits_hi   <= hits[15:8];   end
                    3'd2: wbr_dat_o <= hits_hi;
                    3'd3: begin wbr_dat_o <= misses[7:0]; misses_hi <= misses[15:8]; end
                    3'd4: wbr_dat_o <= misses_hi;
                    default: wbr_dat_o <= 8'h00;
                endcase
            end
        end
    end
    wire unused = &{1'b0, wbr_dat_i[7:3]};
endmodule
