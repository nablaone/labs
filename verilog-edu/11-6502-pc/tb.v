`default_nettype none
`timescale 1ns/1ps

// The testbench is the control unit again, now with memory: it FETCHES each
// instruction from memory at the PC, decodes it (only the 5 opcodes the program
// uses) and drives the PC, the registers and the ALU, clock by clock.
// It takes as many clocks per instruction as a real 6502.
module tb;
    localparam [7:0] F_N = 8'b1000_0000, F_Z = 8'b0000_0010;
    localparam OP_ADC = 4'd0;

    reg         clk = 1'b0;
    reg  [7:0]  mem [0:65535];       // 64 KB, contents from program.hex

    // PC controls
    reg         pc_inc = 0, pc_load = 0, pc_branch = 0;
    reg  [15:0] pc_value = 16'd0;
    reg  [7:0]  pc_offset = 8'd0;
    wire [15:0] pc;

    // Register and ALU controls (as in 10-6502-regs; only X and the flags used)
    reg         load_x = 0, use_alu = 0;
    reg  [7:0]  p_mask = 8'd0, tb_din = 8'd0, tb_p = 8'd0, alu_a = 8'd0, alu_b = 8'd0;
    wire [7:0]  a, x, y, sp, p, alu_result;
    wire        alu_n, alu_v, alu_z, alu_c;
    wire [7:0]  din  = use_alu ? alu_result : tb_din;
    wire [7:0]  p_in = use_alu ? {alu_n, alu_v, 4'b0000, alu_z, alu_c} : tb_p;

    integer cycles = 0, count = 0, errors = 0;
    reg [15:0] start, target;
    reg [7:0]  opcode, operand, lo;
    reg        halted = 1'b0;
    integer    c0;
    reg [8*8-1:0]  bytes;            // text for the trace line
    reg [8*16-1:0] text;
    reg [15:0] expected_pc [0:11];   // address of each instruction, in execution order

    pc6502 dut (.clk(clk), .inc(pc_inc), .load(pc_load), .load_value(pc_value),
                .branch(pc_branch), .offset(pc_offset), .pc(pc));

    regs6502 u_regs (.clk(clk), .rst(1'b0), .din(din), .load_a(1'b0), .load_x(load_x),
                     .load_y(1'b0), .load_sp(1'b0), .sp_inc(1'b0), .sp_dec(1'b0),
                     .p_mask(p_mask), .p_in(p_in), .a(a), .x(x), .y(y), .sp(sp), .p(p));

    alu6502 u_alu (.op(OP_ADC), .a(alu_a), .b(alu_b), .c_in(1'b0), .v_in(p[6]),
                   .result(alu_result), .n_out(alu_n), .v_out(alu_v), .z_out(alu_z), .c_out(alu_c));

    always #5 clk = ~clk;

    function [7:0] nz(input [7:0] val);
        nz = {val[7], 5'b00000, (val == 8'd0), 1'b0};
    endfunction

    // One clock: controls set since the falling edge act on the rising edge.
    task clock;
        begin
            @(posedge clk) #1;
            {pc_inc, pc_load, pc_branch, load_x, use_alu} = 0;
            p_mask = 8'd0;
            cycles = cycles + 1;
        end
    endtask

    // Read the byte at PC and step PC to the next one.
    task fetch(output [7:0] b);
        begin @(negedge clk); b = mem[pc]; pc_inc = 1; clock; end
    endtask

    initial begin
        $dumpfile("build/wave.vcd");
        $dumpvars(0, tb);
        $readmemh("program.hex", mem);
        expected_pc[0] = 16'h8000;  expected_pc[1]  = 16'h8002;  expected_pc[2]  = 16'h8008;
        expected_pc[3] = 16'h8009;  expected_pc[4]  = 16'h8008;  expected_pc[5]  = 16'h8009;
        expected_pc[6] = 16'h8008;  expected_pc[7]  = 16'h8009;  expected_pc[8]  = 16'h8008;
        expected_pc[9] = 16'h8009;  expected_pc[10] = 16'h800B;  expected_pc[11] = 16'h800C;

        // Reset: the PC is undefined until the reset vector is read.
        $display("reset   PC=%h, reading the reset vector at $FFFC", pc);
        @(negedge clk); lo = mem[16'hFFFC]; clock;
        @(negedge clk); pc_value = {mem[16'hFFFD], lo}; pc_load = 1; clock;
        $display("        PC=%h", pc);
        if (pc !== 16'h8000) begin $display("FAIL: expected PC=8000"); errors = errors + 1; end
        cycles = 0;

        $display("PC    bytes     instruction       X  Z  clocks");
        while (!halted && count < 12) begin
            start = pc;
            if (start !== expected_pc[count]) begin
                $display("FAIL: instruction %0d at %h, expected %h", count, start, expected_pc[count]);
                errors = errors + 1;
            end
            count = count + 1;
            c0 = cycles;
            fetch(opcode);
            case (opcode)
                8'hA2: begin                    // LDX #imm: the operand byte goes straight into X
                    @(negedge clk); operand = mem[pc]; pc_inc = 1;
                    tb_din = operand; load_x = 1; tb_p = nz(operand); p_mask = F_N | F_Z;
                    clock;
                    $sformat(bytes, "A2 %h", operand);  $sformat(text, "LDX #$%h", operand);
                end
                8'hE8: begin                    // INX: X + 1 through the ALU, flags N Z
                    @(negedge clk); use_alu = 1; alu_a = x; alu_b = 8'd1;
                    load_x = 1; p_mask = F_N | F_Z;
                    clock;
                    bytes = "E8";  text = "INX";
                end
                8'hD0: begin                    // BNE rel: branch if Z = 0
                    fetch(operand);             // PC now points past the branch
                    target = pc + {{8{operand[7]}}, operand};
                    if (!p[1]) begin
                        @(negedge clk); pc_offset = operand; pc_branch = 1; clock;
                    end
                    $sformat(bytes, "D0 %h", operand);
                    $sformat(text, "BNE $%h %0s", target, p[1] ? "no" : "taken");
                end
                8'h4C: begin                    // JMP abs: low byte, then high byte + load
                    fetch(lo);
                    @(negedge clk); pc_value = {mem[pc], lo}; pc_load = 1; clock;
                    $sformat(bytes, "4C %h %h", lo, pc_value[15:8]);  $sformat(text, "JMP $%h", pc_value);
                    if (pc == start) halted = 1;
                end
                8'hEA: begin                    // NOP: one idle clock
                    @(negedge clk); clock;
                    bytes = "EA";  text = "NOP";
                end
                default: begin
                    $display("FAIL: unknown opcode %h at %h", opcode, start);
                    errors = errors + 1; halted = 1;
                end
            endcase
            $display("%h  %-8s  %-16s  %h %b  %0d%0s", start, bytes, text, x, p[1], cycles - c0,
                     halted ? "   jumps to itself: halt" : "");
        end

        // Real 6502: LDX# 2, JMP 3, INX 2, BNE 3 taken / 2 not, NOP 2.
        $display("%0d instructions, %0d clocks", count, cycles);
        if (!halted)              begin $display("FAIL: program did not reach the halt"); errors = errors + 1; end
        if (x !== 8'h00 || !p[1]) begin $display("FAIL: expected X=00 Z=1 at the end"); errors = errors + 1; end
        if (cycles != 29)         begin $display("FAIL: expected 29 clocks, as on a real 6502"); errors = errors + 1; end

        // Priority when the control unit raises several PC controls at once:
        // load beats branch, branch beats inc.
        @(negedge clk); pc_value = 16'h1234; pc_load = 1; pc_branch = 1; pc_offset = 8'h10; pc_inc = 1; clock;
        if (pc !== 16'h1234) begin $display("FAIL: load should win, PC=%h", pc); errors = errors + 1; end
        @(negedge clk); pc_branch = 1; pc_offset = 8'h10; pc_inc = 1; clock;
        if (pc !== 16'h1244) begin $display("FAIL: branch should beat inc, PC=%h", pc); errors = errors + 1; end
        $display("priority: load > branch > inc checked");
        if (errors == 0) $display("PASS"); else $display("FAIL: %0d errors", errors);
        $finish;
    end
endmodule
