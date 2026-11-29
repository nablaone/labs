// Instruction-level profiler for the lab testbenches (simulation only).
//
// Hook it to the core's retire point: retire = an instruction leaves the
// pipeline this cycle, pc / instr = that instruction. For every
// instruction address it counts
//   n       times retired
//   cycles  cycles since the previous retirement, charged to this one:
//           its own cycle plus any stall, bubble or vector wait before it
// With +prof the table goes to prof.txt (in the program's build dir) at
// the end of simulation: "pc instr n cycles" per line, hex pc/instr.
// common/tools/profile.py turns it into a report.
module prof #(
    parameter BASE  = 32'h80000000,
    parameter WORDS = 32768           // first 128 KB of RAM (code lives there)
) (
    input        clk,
    input        reset_n,
    input        retire,
    input [31:0] pc,
    input [31:0] instr
);
    reg [63:0] n   [0:WORDS-1];
    reg [63:0] cyc [0:WORDS-1];
    reg [31:0] ins [0:WORDS-1];
    reg [63:0] now = 0, last = 0;
    reg        on = 0;
    integer    k;
    wire [31:0] idx = (pc - BASE) >> 2;

    initial begin
        on = $test$plusargs("prof");
        for (k = 0; k < WORDS; k = k + 1) begin n[k] = 0; cyc[k] = 0; ins[k] = 0; end
    end

    always @(posedge clk) if (on && reset_n) begin
        now <= now + 1;
        if (retire && idx < WORDS) begin
            n[idx]   <= n[idx] + 1;
            cyc[idx] <= cyc[idx] + (now + 1 - last);
            ins[idx] <= instr;
            last     <= now + 1;
        end
    end

    integer f;
    final if (on) begin
        f = $fopen("prof.txt", "w");
        for (k = 0; k < WORDS; k = k + 1)
            if (n[k] != 0)
                $fwrite(f, "%08x %08x %0d %0d\n", BASE + k * 4, ins[k], n[k], cyc[k]);
        $fclose(f);
        $display("[tb] profile written to prof.txt");
    end
endmodule
