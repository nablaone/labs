`default_nettype none
`timescale 1ns/1ps

// RISC-V register file: 32 registers x 32 bits, x0 hard-wired to zero.
//
// - 2 read ports, combinational: rdata follows raddr immediately (no clock),
//   so a single-cycle CPU can read rs1 and rs2 in the same cycle it decodes.
// - 1 write port, synchronous: wdata is stored on the rising clock edge if we=1.
// - A read of the register being written shows the OLD value until the edge,
//   then the new one. (A pipelined CPU adds a bypass for that; not here.)
// - x0: reads return 0, so writes to it have no visible effect. It is a real
//   RISC-V rule: `addi x0, x0, 0` is the nop, and x0 is a free source of zero.
//   The read mux alone does it: regs[0] may be written, but nothing ever reads
//   it, so synthesis removes those 32 flip-flops. (A `waddr != 0` check on the
//   write would change nothing that can be observed at the ports.)
//
// No reset: like on a real CPU, registers start undefined (X in simulation).
module regfile (
    input  wire        clk,
    input  wire        we,         // write enable
    input  wire [4:0]  waddr,      // rd
    input  wire [31:0] wdata,
    input  wire [4:0]  raddr1,     // rs1
    output wire [31:0] rdata1,
    input  wire [4:0]  raddr2,     // rs2
    output wire [31:0] rdata2
);
    reg [31:0] regs [0:31];        // regs[0] is never read: x0 reads come from the mux

    always @(posedge clk)
        if (we)
            regs[waddr] <= wdata;

    assign rdata1 = (raddr1 == 5'd0) ? 32'd0 : regs[raddr1];
    assign rdata2 = (raddr2 == 5'd0) ? 32'd0 : regs[raddr2];
endmodule
