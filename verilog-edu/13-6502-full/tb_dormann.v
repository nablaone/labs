`default_nettype none
`timescale 1ns/1ps

// Klaus Dormann's 6502 functional test (github.com/Klaus2m5/6502_65C02_functional_tests,
// GPLv3; downloaded by `make dormann`, not part of this repository).
//
// The test runs every documented instruction with many operand values and
// checks results and flags. Every check that fails ends in a loop to itself
// ("trap"); success is the loop at $3469. So: run until the CPU loops on one
// instruction, then look at where.
//
// On the way, every instruction's clock count is checked EXACTLY: the base
// count from the reference table in opcodes.vh (from 6502 documentation, typed
// separately from the CPU), plus the extra clocks this execution must take,
// worked out here from the operands and registers: +1 when an indexed read
// crosses a page, +1 for a taken branch, +1 more if the branch crosses a page.
module tb;
    localparam [15:0] SUCCESS = 16'h3469;
    localparam integer MAX_CLOCKS = 200_000_000;

    reg         clk = 1'b0, rst = 1'b1;
    wire [15:0] addr;
    wire [7:0]  data_out;
    wire        we, sync;
    reg  [7:0]  mem [0:65535];
    wire [7:0]  data_in = mem[addr];

    cpu6502 dut (.clk(clk), .rst(rst), .irq(1'b0), .nmi(1'b0), .addr(addr),
                 .data_in(data_in), .data_out(data_out), .we(we), .sync(sync));

    always #5 clk = ~clk;
    always @(posedge clk) if (we) mem[addr] <= data_out;

    `include "opcodes.vh"
    `include "expect.vh"

    integer    clocks = 0, last_sync = 0, count = 0, cycle_errors = 0, n;
    reg [3:0]  expected;
    reg [15:0] prev_pc;
    reg [7:0]  prev_op;
    reg        have_prev = 1'b0, done = 1'b0;
    reg [8*9-1:0]  bytes;
    reg [8*16-1:0] text;

    always @(posedge clk) if (!rst && !done) begin
        clocks = clocks + 1;
        if (sync) begin
            if (have_prev) begin
                n = clocks - last_sync;
                if (n != expected) begin
                    disasm(prev_pc, bytes, text);
                    if (cycle_errors < 10)
                        $display("CLOCKS: %h %-16s took %0d, expected %0d", prev_pc, text, n, expected);
                    cycle_errors = cycle_errors + 1;
                end
                count = count + 1;
                if (addr == prev_pc) done = 1'b1;          // an instruction looping to itself
            end
            prev_pc = addr;  prev_op = data_in;  last_sync = clocks;  have_prev = 1'b1;
            expected = expected_cycles(addr, dut.x, dut.y, dut.p);
            if (count % 5_000_000 == 0 && count > 0) $display("  %0d M instructions...", count / 1_000_000);
        end
        if (dut.state == 4'd12) begin                      // S_JAM: undocumented opcode
            $display("JAM: opcode %h at %h", dut.ir, prev_pc);
            done = 1'b1;
        end
    end

    initial begin
        $readmemh("build/dormann.hex", mem);
        mem[16'hFFFC] = 8'h00;  mem[16'hFFFD] = 8'h04;    // start at $0400
        repeat (2) @(posedge clk);
        @(negedge clk) rst = 1'b0;

        while (!done && clocks < MAX_CLOCKS) @(posedge clk);

        disasm(prev_pc, bytes, text);
        $display("stopped at %h  %-16s after %0d instructions, %0d clocks", prev_pc, text, count, clocks);
        $display("A=%h X=%h Y=%h SP=%h P=%b", dut.a, dut.x, dut.y, dut.sp, dut.p);
        if (prev_pc == SUCCESS && cycle_errors == 0) $display("PASS");
        else begin
            if (prev_pc != SUCCESS) $display("FAIL: trapped at %h (look it up in 6502_functional_test.lst)", prev_pc);
            if (cycle_errors != 0)  $display("FAIL: %0d instructions with the wrong clock count", cycle_errors);
        end
        $finish;
    end
endmodule
