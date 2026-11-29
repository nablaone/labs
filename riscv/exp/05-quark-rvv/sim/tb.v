// Experiment 05: Quark + Zmmul + mac + RVV vector unit on the common lab bench.
// Adds a watcher on the core's 'illegal' pin (unsupported vector instruction).
`timescale 1ns/1ps

module tb;
    wire        clk, reset_n;
    wire [31:0] mem_addr, mem_wdata, mem_rdata;
    wire [3:0]  mem_wmask;
    wire        mem_rstrb, mem_rbusy, mem_wbusy;
    wire        illegal;

    soc bench (
        .clk(clk), .reset_n(reset_n),
        .mem_addr(mem_addr), .mem_wdata(mem_wdata), .mem_wmask(mem_wmask),
        .mem_rstrb(mem_rstrb), .mem_rdata(mem_rdata),
        .mem_rbusy(mem_rbusy), .mem_wbusy(mem_wbusy)
    );

    // ADDR_WIDTH=32: the default 24 would alias 0x10000000 and 0x80000000 to 0.
    FemtoRV32 #(.RESET_ADDR(32'h80000000), .ADDR_WIDTH(32)) cpu (
        .clk(clk), .reset(reset_n),
        .mem_addr(mem_addr), .mem_wdata(mem_wdata), .mem_wmask(mem_wmask),
        .mem_rdata(mem_rdata), .mem_rstrb(mem_rstrb),
        .mem_rbusy(mem_rbusy), .mem_wbusy(mem_wbusy),
        .illegal(illegal)
    );

    always @(posedge clk)
        if (illegal) begin
            $display("[tb] ILLEGAL vector instruction 0x%08x, pc 0x%08x, after %0d cycles",
                     cpu.vector_unit.ir, cpu.PC - 4, bench.cycle);
            $finish;
        end
endmodule
