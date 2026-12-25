`default_nettype none
`timescale 1ns/1ps
// wb_uart16550's receive FIFO: 64 bytes in a row survive without a reader, the
// 65th is reported as an overrun; the interrupt stays until all are read.
module tb;
    reg clk = 0, rst = 1, stb = 0, we = 0, rx = 1;
    reg [2:0] adr = 0;  reg [7:0] wdat = 0;
    wire [7:0] rdat;  wire ack, irq, tx;
    integer errors = 0, i, k, pass;
    localparam BIT = 32;
    always #5 clk = ~clk;
    wb_uart16550 dut (.clk(clk), .rst(rst), .wb_stb_i(stb), .wb_we_i(we), .wb_adr_i(adr), .wb_dat_i(wdat),
                      .wb_dat_o(rdat), .wb_ack_o(ack), .tx(tx), .rx(rx), .irq(irq));
    task bus(input w, input [2:0] a, input [7:0] d); begin
        @(negedge clk); stb = 1; we = w; adr = a; wdat = d;
        @(negedge clk); stb = 0; @(negedge clk);
    end endtask
    task send(input [7:0] c); begin
        rx = 0; repeat (BIT) @(posedge clk);
        for (k = 0; k < 8; k = k + 1) begin rx = c[k]; repeat (BIT) @(posedge clk); end
        rx = 1; repeat (BIT) @(posedge clk);
    end endtask
    task expect_(input [7:0] want, input [8*12-1:0] what);
        if (rdat !== want) begin $display("FAIL: %0s: %h, expected %h", what, rdat, want); errors = errors + 1; end
    endtask
    initial begin
        repeat (3) @(posedge clk); rst = 0;
        bus(1, 3, 8'h83); bus(1, 0, 2); bus(1, 1, 0); bus(1, 3, 8'h03); bus(1, 1, 1);
        for (pass = 0; pass < 3; pass = pass + 1) begin           // three times: the pointers wrap
            for (i = 0; i < 64 + (pass == 1); i = i + 1) send(8'h30 + i + pass);
            bus(0, 5, 0); expect_(pass == 1 ? 8'h63 : 8'h61, "LSR");
            bus(0, 5, 0); expect_(8'h61, "LSR again");
            for (i = 0; i < 64; i = i + 1) begin
                if (!irq) begin $display("FAIL: irq off with data waiting"); errors = errors + 1; end
                bus(0, 0, 0); expect_(8'h30 + i + pass, "byte");
            end
            if (irq) begin $display("FAIL: irq on when empty"); errors = errors + 1; end
            bus(0, 5, 0); expect_(8'h60, "LSR empty");
        end
        if (errors == 0) $display("PASS uart: 64-byte receive FIFO, overrun flag"); else $display("FAIL");
        $finish;
    end
endmodule
