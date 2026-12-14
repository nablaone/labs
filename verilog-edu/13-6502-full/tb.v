`default_nettype none
`timescale 1ns/1ps

// The complete 6502 running program.hex, with a trace of every instruction.
//
// The testbench is the computer around the CPU, now including a "device" that
// raises IRQ when the program waits for it and lowers it once the handler has
// counted it (a write to $0211), and a button that pulses NMI after the BRK.
// Every instruction's clock count is checked exactly (expect.vh).
module tb;
    reg         clk = 1'b0, rst = 1'b1, irq = 1'b0, nmi = 1'b0;
    wire [15:0] addr;
    wire [7:0]  data_out;
    wire        we, sync;
    reg  [7:0]  mem [0:65535];
    wire [7:0]  data_in = mem[addr];

    cpu6502 dut (.clk(clk), .rst(rst), .irq(irq), .nmi(nmi), .addr(addr),
                 .data_in(data_in), .data_out(data_out), .we(we), .sync(sync));

    always #5 clk = ~clk;
    always @(posedge clk) if (we) mem[addr] <= data_out;

    `include "opcodes.vh"
    `include "expect.vh"

    integer    clocks = 0, last_sync = 0, count = 0, errors = 0;
    reg [15:0] prev_pc;
    reg [3:0]  expected;
    reg        have_prev = 1'b0, halted = 1'b0;
    reg [8*9-1:0]  bytes;
    reg [8*16-1:0] text;

    // The device: IRQ up when the CPU first reaches the wait loop at $8014,
    // down when the handler writes its counter (only while IRQ is up: the
    // program's own clearing of the counter is not an acknowledgement).
    // NMI: a button held for 50 clocks, a little after the BRK has been counted.
    // NMI reacts to the EDGE, so holding the button gives one NMI, not many.
    reg irq_done = 1'b0;
    integer nmi_at = -1;
    always @(posedge clk) if (!rst) begin
        if (sync && addr == 16'h8014 && !irq_done) irq <= 1'b1;
        if (we && addr == 16'h0211 && irq) begin irq <= 1'b0; irq_done <= 1'b1; end   // handler's INC
        if (we && addr == 16'h0213 && data_out != 8'd0) nmi_at = clocks + 20;          // BRK counted
        nmi <= (nmi_at >= 0) && (clocks >= nmi_at) && (clocks < nmi_at + 50);
    end

    // Trace: at each SYNC the previous instruction (or interrupt entry) is done.

    always @(posedge clk) if (!rst && !halted) begin
        clocks = clocks + 1;
        if (sync) begin
            if (have_prev) begin
                $display("%h  %-9s %-16s %h %h %h %h %b  %0d", prev_pc, bytes, text,
                         dut.a, dut.x, dut.y, dut.sp, dut.p, clocks - last_sync);
                if (clocks - last_sync != expected) begin
                    $display("FAIL: took %0d clocks, expected %0d", clocks - last_sync, expected);
                    errors = errors + 1;
                end
                count = count + 1;
                if (addr == prev_pc) halted = 1'b1;                  // looping on itself
            end
            prev_pc = addr;  last_sync = clocks;  have_prev = 1'b1;
            if (dut.int_request) begin                               // forced BRK: an interrupt
                bytes = "";
                text  = dut.nmi_pending ? "--- NMI ---" : "--- IRQ ---";
                expected = 4'd7;
            end else begin
                disasm(addr, bytes, text);
                expected = expected_cycles(addr, dut.x, dut.y, dut.p);
            end
        end
    end

    task expect_mem(input [15:0] a, input [7:0] want, input [8*24-1:0] what);
        begin
            $display("  $%h = %h  %0s", a, mem[a], what);
            if (mem[a] !== want) begin $display("FAIL: expected %h", want); errors = errors + 1; end
        end
    endtask

    initial begin
        $dumpfile("build/wave.vcd");
        $dumpvars(0, tb);
        $readmemh("program.hex", mem);
        repeat (2) @(posedge clk);
        @(negedge clk) rst = 1'b0;
        $display("PC    bytes     instruction      A  X  Y  SP NV-BDIZC clocks");

        while (!halted && clocks < 2000) @(posedge clk);
        #1;

        $display("%0d instructions, %0d clocks, halted at %h", count, clocks, prev_pc);
        if (prev_pc !== 16'h802E) begin $display("FAIL: expected to halt at 802e"); errors = errors + 1; end
        expect_mem(16'h0200, 8'h48, "'H'");
        expect_mem(16'h0204, 8'h4F, "'O'");
        expect_mem(16'h0210, 8'h47, "decimal 19 + 28");
        expect_mem(16'h0211, 8'h01, "IRQs");
        expect_mem(16'h0212, 8'h01, "NMIs");
        expect_mem(16'h0213, 8'h01, "BRKs");
        expect_mem(16'h0214, 8'h4F, "($10),Y");
        if (dut.sp !== 8'hFF) begin $display("FAIL: stack not balanced, SP=%h", dut.sp); errors = errors + 1; end
        if (errors == 0) $display("PASS"); else $display("FAIL: %0d errors", errors);
        $finish;
    end
endmodule
