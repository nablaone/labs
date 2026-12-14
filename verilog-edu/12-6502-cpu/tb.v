`default_nettype none
`timescale 1ns/1ps

// Now the testbench is only the COMPUTER AROUND THE CPU: 64 KB of memory, a
// clock and a reset. It drives nothing inside the CPU; it watches the bus and
// prints a trace each time SYNC marks an opcode fetch.
module tb;
    reg         clk = 1'b0, rst = 1'b1;
    wire [15:0] addr;
    wire [7:0]  data_out;
    wire        we, sync;
    reg  [7:0]  mem [0:65535];
    wire [7:0]  data_in = mem[addr];         // memory answers in the same clock

    cpu6502 dut (.clk(clk), .rst(rst), .addr(addr), .data_in(data_in),
                 .data_out(data_out), .we(we), .sync(sync));

    always #5 clk = ~clk;

    always @(posedge clk)
        if (we) mem[addr] <= data_out;

    // Disassemble the instruction at 'at' (only the opcodes cpu6502 knows).
    task disasm(input [15:0] at, output [8*9-1:0] bytes, output [8*14-1:0] text);
        reg [7:0] op, b1, b2;
        reg [15:0] target;
        begin
            op = mem[at];  b1 = mem[at + 16'd1];  b2 = mem[at + 16'd2];
            target = at + 16'd2 + {{8{b1[7]}}, b1};
            $sformat(bytes, "%h", op);
            case (op)
                8'hA9: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "LDA #$%h", b1); end
                8'hA2: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "LDX #$%h", b1); end
                8'hA0: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "LDY #$%h", b1); end
                8'h69: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "ADC #$%h", b1); end
                8'hE9: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "SBC #$%h", b1); end
                8'hC9: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "CMP #$%h", b1); end
                8'hD0: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "BNE $%h", target); end
                8'hF0: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "BEQ $%h", target); end
                8'hAD: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "LDA $%h%h", b2, b1); end
                8'h8D: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "STA $%h%h", b2, b1); end
                8'h4C: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "JMP $%h%h", b2, b1); end
                8'hE8: text = "INX";  8'hCA: text = "DEX";  8'hC8: text = "INY";  8'h88: text = "DEY";
                8'hAA: text = "TAX";  8'h8A: text = "TXA";  8'hA8: text = "TAY";  8'h98: text = "TYA";
                8'h18: text = "CLC";  8'h38: text = "SEC";  8'hEA: text = "NOP";
                default: text = "???";
            endcase
        end
    endtask

    // Trace: at each opcode fetch, the previous instruction has just finished,
    // so print it with the registers it left behind.
    integer    cycles = 0, last_sync = 0, first_sync = 0, count = 0;
    reg        have_prev = 1'b0, halted = 1'b0;
    reg [15:0] prev_pc;
    reg [8*9-1:0]  bytes;
    reg [8*14-1:0] text;

    always @(posedge clk) if (!rst) begin
        cycles = cycles + 1;
        if (sync && !halted) begin
            if (have_prev) begin
                disasm(prev_pc, bytes, text);
                $display("%h  %-9s %-14s %h %h %h %b  %0d", prev_pc, bytes, text,
                         dut.a, dut.x, dut.y, dut.p, cycles - last_sync);
                count = count + 1;
                if (addr == prev_pc && mem[prev_pc] == 8'h4C) halted = 1'b1;   // JMP to itself
            end else
                first_sync = cycles;
            prev_pc   = addr;
            last_sync = cycles;
            have_prev = 1'b1;
        end
    end

    integer errors = 0;

    initial begin
        $dumpfile("build/wave.vcd");
        $dumpvars(0, tb);
        $readmemh("program.hex", mem);

        repeat (2) @(posedge clk);
        @(negedge clk) rst = 1'b0;
        $display("PC    bytes     instruction    A  X  Y  NV-BDIZC clocks");

        while (!halted && cycles < 500) @(posedge clk);
        #1;

        $display("%0d instructions, %0d clocks; $0200 = %h, $0201 = %h", count, last_sync - first_sync,
                 mem[16'h0200], mem[16'h0201]);
        if (!halted)                     begin $display("FAIL: did not halt (stuck at %h)", addr); errors = errors + 1; end
        if (mem[16'h0200] !== 8'h0F)     begin $display("FAIL: expected $0200 = 0f"); errors = errors + 1; end
        if (mem[16'h0201] !== 8'h03)     begin $display("FAIL: expected $0201 = 03"); errors = errors + 1; end
        if ({dut.a, dut.x, dut.y} !== 24'h030505) begin $display("FAIL: expected A=03 X=05 Y=05"); errors = errors + 1; end
        if (dut.p[1] !== 1'b1 || dut.p[0] !== 1'b1) begin $display("FAIL: expected Z=1 C=1"); errors = errors + 1; end
        if (last_sync - first_sync != 86) begin $display("FAIL: expected 86 clocks, as on a real 6502"); errors = errors + 1; end
        if (errors == 0) $display("PASS"); else $display("FAIL: %0d errors", errors);
        $finish;
    end
endmodule
