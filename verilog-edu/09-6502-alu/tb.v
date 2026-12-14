`default_nettype none
`timescale 1ns/1ps

module tb;
    // Must match the op codes in alu6502.v.
    localparam OP_ADC = 4'd0, OP_SBC = 4'd1, OP_CMP = 4'd2,
               OP_AND = 4'd3, OP_ORA = 4'd4, OP_EOR = 4'd5,
               OP_ASL = 4'd6, OP_LSR = 4'd7, OP_ROL = 4'd8, OP_ROR = 4'd9;

    reg  [3:0] op = 4'd0;
    reg  [7:0] a = 8'd0, b = 8'd0;
    reg        c_in = 1'b0, v_in = 1'b0;
    wire [7:0] result;
    wire       n, v, z, c;
    integer    ia, ib, ic, iop, errors = 0, checks = 0, seed = 1;

    // Reference model: computed a different way from the design (plain integer
    // arithmetic and range checks, no bit tricks), so the two check each other.
    reg [7:0] exp_result;
    reg       exp_n, exp_v, exp_z, exp_c;

    alu6502 dut (.op(op), .a(a), .b(b), .c_in(c_in), .v_in(v_in),
                 .result(result), .n_out(n), .v_out(v), .z_out(z), .c_out(c));

    function integer signed8(input [7:0] x);    // 0..255 -> -128..127
        signed8 = (x > 127) ? x - 256 : x;
    endfunction

    function [8*3-1:0] name(input [3:0] o);
        case (o)
            OP_ADC: name = "ADC";  OP_SBC: name = "SBC";  OP_CMP: name = "CMP";
            OP_AND: name = "AND";  OP_ORA: name = "ORA";  OP_EOR: name = "EOR";
            OP_ASL: name = "ASL";  OP_LSR: name = "LSR";  OP_ROL: name = "ROL";
            default: name = "ROR";
        endcase
    endfunction

    task model;
        integer r, s;
        begin
            exp_c = c_in;  exp_v = v_in;
            case (op)
                OP_ADC: begin r = a + b + c_in;       s = signed8(a) + signed8(b) + c_in;
                              exp_c = (r > 255);      exp_v = (s < -128 || s > 127); end
                OP_SBC: begin r = a - b - (1 - c_in); s = signed8(a) - signed8(b) - (1 - c_in);
                              exp_c = (r >= 0);       exp_v = (s < -128 || s > 127); end
                OP_CMP: begin r = a - b;              exp_c = (a >= b); end
                OP_AND: r = a & b;
                OP_ORA: r = a | b;
                OP_EOR: r = a ^ b;
                OP_ASL: begin r = a * 2;              exp_c = a[7]; end
                OP_LSR: begin r = a / 2;              exp_c = a[0]; end
                OP_ROL: begin r = a * 2 + c_in;       exp_c = a[7]; end
                default: begin r = a / 2 + 128 * c_in; exp_c = a[0]; end
            endcase
            exp_result = r[7:0];
            exp_n = exp_result[7];
            exp_z = (exp_result == 0);
        end
    endtask

    task compare;
        begin
            model;
            checks = checks + 1;
            if ({result, n, v, z, c} !== {exp_result, exp_n, exp_v, exp_z, exp_c}) begin
                if (errors < 10)
                    $display("FAIL %s a=%h b=%h c=%b v=%b -> %h NVZC=%b%b%b%b, expected %h NVZC=%b%b%b%b",
                             name(op), a, b, c_in, v_in, result, n, v, z, c,
                             exp_result, exp_n, exp_v, exp_z, exp_c);
                errors = errors + 1;
            end
        end
    endtask

    // A worked example: set the inputs, print the result, check it twice:
    // against the hand-written expectation and against the model.
    task example(input [3:0] o, input [7:0] aa, input [7:0] bb, input cc,
                 input [7:0] want_result, input [3:0] want_nvzc, input [8*40-1:0] note);
        begin
            op = o; a = aa; b = bb; c_in = cc; v_in = 1'b0;
            #1;
            $display("%s a=%h b=%h C=%b -> %h  N=%b V=%b Z=%b C=%b   %0s",
                     name(op), a, b, c_in, result, n, v, z, c, note);
            if ({result, n, v, z, c} !== {want_result, want_nvzc}) begin
                $display("FAIL: expected %h NVZC=%b", want_result, want_nvzc);
                errors = errors + 1;
            end
            compare;
        end
    endtask

    initial begin
        $dumpfile("build/wave.vcd");
        $dumpvars(0, tb);

        //       op      a      b      C  result NVZC   what it shows
        example(OP_ADC, 8'h50, 8'h10, 0, 8'h60, 4'b0000, "80 + 16 = 96");
        example(OP_ADC, 8'h50, 8'h50, 0, 8'hA0, 4'b1100, "80 + 80 = 160: signed overflow");
        example(OP_ADC, 8'hD0, 8'h90, 0, 8'h60, 4'b0101, "-48 + -112 = -160: overflow + carry");
        example(OP_ADC, 8'hFF, 8'h01, 0, 8'h00, 4'b0011, "255 + 1 = 256: carry, Z (-1 + 1 = 0)");
        example(OP_ADC, 8'hFF, 8'h00, 1, 8'h00, 4'b0011, "carry in counts as +1");
        example(OP_SBC, 8'h05, 8'h03, 1, 8'h02, 4'b0001, "5 - 3 = 2, C=1: no borrow");
        example(OP_SBC, 8'h05, 8'h03, 0, 8'h01, 4'b0001, "C=0 subtracts 1 more");
        example(OP_SBC, 8'h03, 8'h05, 1, 8'hFE, 4'b1000, "3 - 5 = -2, C=0: borrow");
        example(OP_SBC, 8'h50, 8'hB0, 1, 8'hA0, 4'b1100, "80 - -80 = 160: signed overflow");
        example(OP_CMP, 8'h10, 8'h10, 0, 8'h00, 4'b0011, "equal: Z=1 C=1");
        example(OP_CMP, 8'h10, 8'h20, 0, 8'hF0, 4'b1000, "a < b: C=0");
        example(OP_AND, 8'hF0, 8'h3C, 1, 8'h30, 4'b0001, "C unchanged");
        example(OP_EOR, 8'hFF, 8'hFF, 0, 8'h00, 4'b0010, "x ^ x = 0");
        example(OP_ASL, 8'h81, 8'h00, 0, 8'h02, 4'b0001, "bit 7 -> C");
        example(OP_LSR, 8'h01, 8'h00, 0, 8'h00, 4'b0011, "bit 0 -> C");
        example(OP_ROL, 8'h80, 8'h00, 0, 8'h00, 4'b0011, "C -> bit 0, bit 7 -> C");
        example(OP_ROR, 8'h01, 8'h00, 1, 8'h80, 4'b1001, "C -> bit 7, bit 0 -> C");

        // Exhaustive: every op, every a, every b, both carries (1.3 million cases).
        // Not dumped to the waveform: it would be hundreds of MB.
        $dumpoff;
        for (iop = 0; iop < 10; iop = iop + 1)
            for (ia = 0; ia < 256; ia = ia + 1)
                for (ib = 0; ib < 256; ib = ib + 1)
                    for (ic = 0; ic < 2; ic = ic + 1) begin
                        op = iop[3:0]; a = ia[7:0]; b = ib[7:0]; c_in = ic[0]; v_in = $random(seed);
                        #1 compare;
                    end

        $display("%0d checks (every op x a x b x carry)", checks);
        if (errors == 0) $display("PASS"); else $display("FAIL: %0d errors", errors);
        $finish;
    end
endmodule
