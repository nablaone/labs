// Experiment 12: exp 10's core (dot4, mulsr) plus the memory-mapped
// matmul accelerator (rtl/accel.v, ACCEL_LANES lanes) on the data bus,
// with 1 MB RAM, on the Harvard lab bench. At the end it prints the pipeline's own counters:
// CPI and branch-prediction accuracy.
`timescale 1ns/1ps

module tb;
    wire        clk, reset_n;
    wire [31:0] i_addr, i_rdata, d_addr, d_wdata, d_rdata;
    wire [3:0]  d_wmask;
    wire        i_rstrb, d_rstrb;
    wire        illegal;

    // [exp12] the data bus is split between the bench (RAM, UART, exit)
    // and the accelerator: an address decoder on the strobes, and a read
    // mux selected by where the last read went (both answer one cycle
    // after the strobe and then hold, so the mux select is registered too).
    wire        a_hit;
    wire [31:0] a_rdata, b_rdata;
    reg         rd_from_accel = 1'b0;
    always @(posedge clk) if (d_rstrb) rd_from_accel <= a_hit;
    assign d_rdata = rd_from_accel ? a_rdata : b_rdata;

    soc_h bench (
        .clk(clk), .reset_n(reset_n),
        .i_addr(i_addr), .i_rstrb(i_rstrb), .i_rdata(i_rdata),
        .d_addr(d_addr), .d_wdata(d_wdata), .d_wmask(d_wmask & {4{!a_hit}}),
        .d_rstrb(d_rstrb && !a_hit), .d_rdata(b_rdata)
    );

`ifndef ACCEL_LANES
`define ACCEL_LANES 8
`endif
    accel #(.LANES(`ACCEL_LANES)) accelerator (
        .clk(clk), .reset_n(reset_n),
        .addr(d_addr), .wdata(d_wdata), .wmask(d_wmask), .rstrb(d_rstrb),
        .hit(a_hit), .rdata(a_rdata)
    );

    Processor #(.RESET_ADDR(32'h80000000)) cpu (
        .clk(clk), .resetn(reset_n),
        .i_addr(i_addr), .i_rstrb(i_rstrb), .i_rdata(i_rdata),
        .d_addr(d_addr), .d_wdata(d_wdata), .d_wmask(d_wmask),
        .d_rstrb(d_rstrb), .d_rdata(d_rdata),
        .illegal(illegal)
    );

    always @(posedge clk)
        if (illegal) begin
            $display("[tb] ILLEGAL vector instruction 0x%08x, pc 0x%08x, after %0d cycles",
                     cpu.vector_unit.ir, cpu.DE_PC, bench.cycle);
            $finish;
        end

    // Instruction profiler, off unless +prof (common/sim/prof.v). An
    // instruction retires when it leaves W: MW_instr is not a bubble.
    prof profiler (
        .clk(clk), .reset_n(reset_n),
        .retire(cpu.MW_instr != 32'h00000033), .pc(cpu.MW_PC), .instr(cpu.MW_instr)
    );

    final begin
        $display("[tb] pipeline: %0d cycles, %0d instructions retired, CPI %0.3f",
                 cpu.cycle, cpu.instret, cpu.cycle * 1.0 / cpu.instret);
        if (cpu.nbBranch > 0)
            $display("[tb] branches: %0d, predicted ok %0.1f%%",
                     cpu.nbBranch, cpu.nbPredictOk * 100.0 / cpu.nbBranch);
    end
endmodule
