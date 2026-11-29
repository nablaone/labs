// Experiment 06: Bruno Levy's 5-stage pipeline (pipeline7.v) on the
// Harvard lab bench. At the end it prints the pipeline's own counters:
// CPI and branch-prediction accuracy.
`timescale 1ns/1ps

module tb;
    wire        clk, reset_n;
    wire [31:0] i_addr, i_rdata, d_addr, d_wdata, d_rdata;
    wire [3:0]  d_wmask;
    wire        i_rstrb, d_rstrb;

    soc_h bench (
        .clk(clk), .reset_n(reset_n),
        .i_addr(i_addr), .i_rstrb(i_rstrb), .i_rdata(i_rdata),
        .d_addr(d_addr), .d_wdata(d_wdata), .d_wmask(d_wmask),
        .d_rstrb(d_rstrb), .d_rdata(d_rdata)
    );

    Processor #(.RESET_ADDR(32'h80000000)) cpu (
        .clk(clk), .resetn(reset_n),
        .i_addr(i_addr), .i_rstrb(i_rstrb), .i_rdata(i_rdata),
        .d_addr(d_addr), .d_wdata(d_wdata), .d_wmask(d_wmask),
        .d_rstrb(d_rstrb), .d_rdata(d_rdata)
    );

    final begin
        $display("[tb] pipeline: %0d cycles, %0d instructions retired, CPI %0.3f",
                 cpu.cycle, cpu.instret, cpu.cycle * 1.0 / cpu.instret);
        if (cpu.nbBranch > 0)
            $display("[tb] branches: %0d, predicted ok %0d%%",
                     cpu.nbBranch, cpu.nbPredictOk * 100 / cpu.nbBranch);
    end
endmodule
