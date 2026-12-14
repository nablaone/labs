// Exact clock count of one instruction, for the testbenches: the base count
// from opcodes.vh plus the extra clocks this execution must take. Hand-written,
// separately from the CPU. Needs 'mem' and opcodes.vh in the including module.

// Exact clock count for the instruction at 'at', from the registers and
// memory as they are when its opcode is fetched.
function [3:0] expected_cycles(input [15:0] at, input [7:0] x, input [7:0] y, input [7:0] p);
    reg [7:0]  op, b1;
    reg [15:0] ptr, next_pc, target;
    reg        flag;
    begin
        op = mem[at];  b1 = mem[at + 16'd1];
        expected_cycles = base_cycles(op);
        if (extra_cycles(op) == 2'd2) begin                       // branch
            case (op[7:6]) 2'd0: flag = p[7]; 2'd1: flag = p[6]; 2'd2: flag = p[0]; default: flag = p[1]; endcase
            next_pc = at + 16'd2;
            target  = next_pc + {{8{b1[7]}}, b1};
            if (flag == op[5])
                expected_cycles = (target[15:8] != next_pc[15:8]) ? 4'd4 : 4'd3;
        end else if (extra_cycles(op) == 2'd1) begin              // indexed read
            if (op[4:0] == 5'h11) begin                           // (zp),Y
                ptr = {mem[{8'h00, b1 + 8'd1}], mem[{8'h00, b1}]};
                if ({1'b0, ptr[7:0]} + {1'b0, y} > 9'hFF) expected_cycles = expected_cycles + 4'd1;
            end else if (op[4:0] == 5'h19 || op == 8'hBE) begin   // abs,Y
                if ({1'b0, b1} + {1'b0, y} > 9'hFF) expected_cycles = expected_cycles + 4'd1;
            end else begin                                        // abs,X
                if ({1'b0, b1} + {1'b0, x} > 9'hFF) expected_cycles = expected_cycles + 4'd1;
            end
        end
    end
endfunction
