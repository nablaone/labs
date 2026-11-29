// Harvard version of the lab bench, for pipelined cores that fetch an
// instruction and access data in the same cycle. Same memory map,
// devices and plusargs as soc.v, so the same ELF runs unchanged:
//
//   0x80000000  RAM, RAM_KB (default 64) KB, loaded from +hex=<file>,
//               shared by both ports
//   0x10000000  UART (16550 register layout, like QEMU virt):
//               write THR = print a byte; read RBR = next byte of the
//               simulator's stdin (blocking; EOF reads as 0x04, EOT)
//   0x10000005  UART LSR (read): 0x61 = data ready, transmitter empty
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

`ifndef RAM_KB
`define RAM_KB 64
`endif
    localparam RAM_WORDS = `RAM_KB * 256;
    localparam RAM_BYTES = `RAM_KB * 1024;
    reg [31:0] ram [0:RAM_WORDS-1];

    wire        i_is_ram = (i_addr >= 32'h80000000) && (i_addr < 32'h80000000 + RAM_BYTES);
    wire        d_is_ram = (d_addr >= 32'h80000000) && (d_addr < 32'h80000000 + RAM_BYTES);
    wire [31:0] i_word   = (i_addr - 32'h80000000) >> 2;
    wire [31:0] d_word   = (d_addr - 32'h80000000) >> 2;
    wire        is_uart  = d_addr == 32'h10000000;
    wire        is_lsr   = d_addr == 32'h10000005;
    integer     rx;
    wire        is_exit  = d_addr == 32'h00100000;

    integer cycle = 0;
    integer maxcycles = 20_000_000;

    always @(posedge clk) begin
        if (i_rstrb)
            i_rdata <= i_is_ram ? ram[i_word] : 32'h0;

        if (d_rstrb) begin
            if (d_is_ram)
                d_rdata <= ram[d_word];
            else if (is_uart) begin
                rx = $fgetc(32'h8000_0000);          // stdin
                d_rdata <= (rx < 0) ? 32'h04 : rx;
            end else if (is_lsr)
                d_rdata <= 32'h61 << 8;              // byte lane 1 of word 0x10000004
            else
                d_rdata <= 32'h0;
        end

        if (|d_wmask) begin
            if (d_is_ram) begin
                if (d_wmask[0]) ram[d_word][ 7: 0] <= d_wdata[ 7: 0];
                if (d_wmask[1]) ram[d_word][15: 8] <= d_wdata[15: 8];
                if (d_wmask[2]) ram[d_word][23:16] <= d_wdata[23:16];
                if (d_wmask[3]) ram[d_word][31:24] <= d_wdata[31:24];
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
    end

    // Reset: released by the 4th rising edge. A clocked register rather
    // than "reset_n <= 1" in the initial block: Verilator runs a
    // non-blocking assignment in an initial block as a blocking one, which
    // would bring back the race with the CPU's edge.
    reg [2:0] rcnt = 0;
    always @(posedge clk) begin
        if (rcnt != 3'd4) rcnt <= rcnt + 3'd1;
        if (rcnt == 3'd3) reset_n <= 1'b1;
    end
endmodule
