// Harvard version of the lab bench, for pipelined cores that fetch an
// instruction and access data in the same cycle. Same memory map,
// devices and plusargs as soc.v, so the same ELF runs unchanged:
//
//   0x80000000  RAM, 64 KB, loaded from +hex=<file>, shared by both ports
//   0x10000000  UART: a byte written here is printed
//   0x00100000  exit device (sifive_test: 0x5555 pass, (code<<16)|0x3333 fail)
//
// Two ports onto one RAM array (a true dual-port RAM, as in an FPGA BRAM):
//
//   I port  read only:  i_rstrb + i_addr -> i_rdata the next cycle
//   D port  read/write: d_rstrb + d_addr -> d_rdata the next cycle;
//           a write is any cycle with non-zero d_wmask, at d_addr
//
// Both read registers hold their value when not strobed, like a BRAM
// output register with a clock enable, so a stalled pipeline can keep
// its instruction in i_rdata.
//
// Plusargs: +hex=<file> (required), +vcd (dump tb.vcd), +maxcycles=<n>.
`timescale 1ns/1ps

module soc_h (
    output reg        clk,
    output reg        reset_n,     // active low, released after 4 cycles

    input      [31:0] i_addr,
    input             i_rstrb,
    output reg [31:0] i_rdata,

    input      [31:0] d_addr,
    input      [31:0] d_wdata,
    input      [3:0]  d_wmask,
    input             d_rstrb,
    output reg [31:0] d_rdata
);
    initial clk = 0;
    always #5 clk = ~clk;

    localparam RAM_WORDS = 16384;
    reg [31:0] ram [0:RAM_WORDS-1];

    wire        i_is_ram = i_addr[31:16] == 16'h8000;
    wire        d_is_ram = d_addr[31:16] == 16'h8000;
    wire        is_uart  = d_addr == 32'h10000000;
    wire        is_exit  = d_addr == 32'h00100000;

    integer cycle = 0;
    integer maxcycles = 20_000_000;

    always @(posedge clk) begin
        if (i_rstrb)
            i_rdata <= i_is_ram ? ram[i_addr[15:2]] : 32'h0;

        if (d_rstrb)
            d_rdata <= d_is_ram ? ram[d_addr[15:2]] : 32'h0;

        if (|d_wmask) begin
            if (d_is_ram) begin
                if (d_wmask[0]) ram[d_addr[15:2]][ 7: 0] <= d_wdata[ 7: 0];
                if (d_wmask[1]) ram[d_addr[15:2]][15: 8] <= d_wdata[15: 8];
                if (d_wmask[2]) ram[d_addr[15:2]][23:16] <= d_wdata[23:16];
                if (d_wmask[3]) ram[d_addr[15:2]][31:24] <= d_wdata[31:24];
            end else if (is_uart) begin
                $write("%c", d_wdata[7:0]);
                $fflush;
            end else if (is_exit) begin
                if (d_wdata[15:0] == 16'h5555)
                    $display("[tb] PASS after %0d cycles", cycle);
                else
                    $display("[tb] FAIL exit code %0d after %0d cycles",
                             d_wdata[31:16], cycle);
                $finish;
            end else begin
                $display("[tb] write to unmapped 0x%08x", d_addr);
            end
        end
    end

    always @(posedge clk) begin
        cycle <= cycle + 1;
        if (cycle > maxcycles) begin
            $display("[tb] TIMEOUT after %0d cycles, fetch addr 0x%08x",
                     cycle, i_addr);
            $finish;
        end
    end

    reg [1023:0] hexfile;
    initial begin
        reset_n = 0;
        if (!$value$plusargs("hex=%s", hexfile)) begin
            $display("[tb] usage: vvp tb.vvp +hex=<file>");
            $finish;
        end
        if ($value$plusargs("maxcycles=%d", maxcycles)) ;
        $readmemh(hexfile, ram);
        if ($test$plusargs("vcd")) begin
            $dumpfile("tb.vcd");
            $dumpvars(0);
        end
        repeat (4) @(posedge clk);
        reset_n <= 1;   // non-blocking: no race with the CPU's clock edge
    end
endmodule
