`default_nettype none
`timescale 1ns/1ps

// The testbench plays the CONTROL UNIT: for every instruction it sets the
// control signals (which register loads, what din carries, which flags change)
// for one clock. A real 6502 takes 2-7 clocks per instruction and decodes the
// opcode itself; that comes in a later lesson.
module tb;
    localparam OP_ADC = 4'd0, OP_SBC = 4'd1, OP_CMP = 4'd2;   // as in alu6502.v
    localparam [7:0] F_N = 8'b1000_0000, F_V = 8'b0100_0000, F_D = 8'b0000_1000,
                     F_I = 8'b0000_0100, F_Z = 8'b0000_0010, F_C = 8'b0000_0001;

    reg        clk = 1'b0, rst = 1'b0;
    reg        load_a = 0, load_x = 0, load_y = 0, load_sp = 0, sp_inc = 0, sp_dec = 0;
    reg  [7:0] p_mask = 8'd0;
    reg        use_alu = 1'b0;           // din/p_in from the ALU, or from tb_din/tb_p
    reg  [7:0] tb_din = 8'd0, tb_p = 8'd0;
    reg  [3:0] alu_op = 4'd0;
    reg  [7:0] alu_a = 8'd0, alu_b = 8'd0;
    reg        alu_c = 1'b0;
    wire [7:0] a, x, y, sp, p;
    wire [7:0] alu_result;
    wire       alu_n, alu_v, alu_z, alu_c_out;
    reg  [7:0] stack [0:255];            // stands in for memory page $01
    integer    errors = 0;

    wire [7:0] din  = use_alu ? alu_result : tb_din;
    wire [7:0] p_in = use_alu ? {alu_n, alu_v, 4'b0000, alu_z, alu_c_out} : tb_p;

    regs6502 dut (.clk(clk), .rst(rst), .din(din),
                  .load_a(load_a), .load_x(load_x), .load_y(load_y), .load_sp(load_sp),
                  .sp_inc(sp_inc), .sp_dec(sp_dec), .p_mask(p_mask), .p_in(p_in),
                  .a(a), .x(x), .y(y), .sp(sp), .p(p));

    alu6502 u_alu (.op(alu_op), .a(alu_a), .b(alu_b), .c_in(alu_c), .v_in(p[6]),
                   .result(alu_result), .n_out(alu_n), .v_out(alu_v), .z_out(alu_z), .c_out(alu_c_out));

    always #5 clk = ~clk;

    // N and Z of a value, as loads and transfers set them.
    function [7:0] nz(input [7:0] val);
        nz = {val[7], 5'b00000, (val == 8'd0), 1'b0};
    endfunction

    // Let the controls set since the last falling edge act on one rising edge,
    // then drop them all.
    task clock;
        begin
            @(posedge clk) #1;
            {load_a, load_x, load_y, load_sp, sp_inc, sp_dec, use_alu} = 0;
            p_mask = 8'd0;
        end
    endtask

    // Print the registers and compare them with the expected values (x = undefined).
    task show(input [8*10-1:0] text, input [7:0] ea, ex, ey, esp, ep);
        begin
            $display("%-10s A=%h X=%h Y=%h SP=%h P=%b", text, a, x, y, sp, p);
            if ({a, x, y, sp, p} !== {ea, ex, ey, esp, ep}) begin
                $display("FAIL: expected A=%h X=%h Y=%h SP=%h P=%b", ea, ex, ey, esp, ep);
                errors = errors + 1;
            end
        end
    endtask

    // --- instructions, as the control unit would drive them ---
    task lda(input [7:0] v); begin @(negedge clk); tb_din = v; load_a = 1; tb_p = nz(v); p_mask = F_N | F_Z; clock; end endtask
    task ldx(input [7:0] v); begin @(negedge clk); tb_din = v; load_x = 1; tb_p = nz(v); p_mask = F_N | F_Z; clock; end endtask
    task ldy(input [7:0] v); begin @(negedge clk); tb_din = v; load_y = 1; tb_p = nz(v); p_mask = F_N | F_Z; clock; end endtask
    task tax;  begin @(negedge clk); tb_din = a; load_x = 1;  tb_p = nz(a); p_mask = F_N | F_Z; clock; end endtask
    task txs;  begin @(negedge clk); tb_din = x; load_sp = 1; clock; end endtask    // no flags
    task flag(input [7:0] f, input value);                                          // SEC CLC SEI CLD ...
        begin @(negedge clk); tb_p = value ? f : 8'd0; p_mask = f; clock; end
    endtask
    task alu(input [3:0] o, input [7:0] opnd, input [7:0] reg_in, input cin, input to_a, input [7:0] mask);
        begin
            @(negedge clk);
            use_alu = 1; alu_op = o; alu_a = reg_in; alu_b = opnd; alu_c = cin;
            load_a = to_a; p_mask = mask;
            clock;
        end
    endtask
    task pha; begin @(negedge clk); stack[sp] = a; sp_dec = 1; clock; end endtask  // write $0100+SP, SP-1
    task pla;                                                                       // SP+1, read $0100+SP
        begin
            @(negedge clk); sp_inc = 1; clock;
            @(negedge clk); tb_din = stack[sp]; load_a = 1; tb_p = nz(stack[sp]); p_mask = F_N | F_Z; clock;
        end
    endtask

    initial begin
        $dumpfile("build/wave.vcd");
        $dumpvars(0, tb);

        $display("                                  NV-BDIZC");
        @(negedge clk) rst = 1; @(posedge clk) #1 rst = 0;
        show("reset",      8'hxx, 8'hxx, 8'hxx, 8'hFD, 8'bxx11x1xx);   // only SP and I defined
        // The classic 6502 start-up code:
        flag(F_I, 1);  show("SEI",       8'hxx, 8'hxx, 8'hxx, 8'hFD, 8'bxx11x1xx);
        flag(F_D, 0);  show("CLD",       8'hxx, 8'hxx, 8'hxx, 8'hFD, 8'bxx1101xx);
        ldx(8'hFF);    show("LDX #$FF",  8'hxx, 8'hFF, 8'hxx, 8'hFD, 8'b1x11010x);
        txs;           show("TXS",       8'hxx, 8'hFF, 8'hxx, 8'hFF, 8'b1x11010x);
        // Arithmetic through the ALU:
        lda(8'h50);    show("LDA #$50",  8'h50, 8'hFF, 8'hxx, 8'hFF, 8'b0x11010x);
        flag(F_C, 0);  show("CLC",       8'h50, 8'hFF, 8'hxx, 8'hFF, 8'b0x110100);
        alu(OP_ADC, 8'h50, a, p[0], 1, F_N | F_V | F_Z | F_C);
                       show("ADC #$50",  8'hA0, 8'hFF, 8'hxx, 8'hFF, 8'b11110100);  // signed overflow
        tax;           show("TAX",       8'hA0, 8'hA0, 8'hxx, 8'hFF, 8'b11110100);
        // INX: X+1 on the same adder (ADC 1, carry 0), but only N and Z are kept.
        @(negedge clk); use_alu = 1; alu_op = OP_ADC; alu_a = x; alu_b = 8'd1; alu_c = 0;
                        load_x = 1; p_mask = F_N | F_Z; clock;
                       show("INX",       8'hA0, 8'hA1, 8'hxx, 8'hFF, 8'b11110100);  // V, C untouched
        ldy(8'h00);    show("LDY #$00",  8'hA0, 8'hA1, 8'h00, 8'hFF, 8'b01110110);
        alu(OP_CMP, 8'hA0, a, 1'b1, 0, F_N | F_Z | F_C);
                       show("CMP #$A0",  8'hA0, 8'hA1, 8'h00, 8'hFF, 8'b01110111);  // equal: Z=1 C=1
        alu(OP_SBC, 8'h01, a, p[0], 1, F_N | F_V | F_Z | F_C);
                       show("SBC #$01",  8'h9F, 8'hA1, 8'h00, 8'hFF, 8'b10110101);
        // The stack: save A, overwrite it, get it back.
        pha;           show("PHA",       8'h9F, 8'hA1, 8'h00, 8'hFE, 8'b10110101);
        $display("           (pushed %h to $01FF)", stack[8'hFF]);
        lda(8'h00);    show("LDA #$00",  8'h00, 8'hA1, 8'h00, 8'hFE, 8'b00110111);
        pla;           show("PLA",       8'h9F, 8'hA1, 8'h00, 8'hFF, 8'b10110101);

        if (errors == 0) $display("PASS"); else $display("FAIL: %0d errors", errors);
        $finish;
    end
endmodule
