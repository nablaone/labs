`default_nettype none
`timescale 1ns/1ps
// wb_timer: the interrupt's period is exact, ACK clears it without moving the
// next one, and COUNT reads as one consistent 32-bit number.
module tb;
    reg clk = 0, rst = 1, stb = 0, we = 0;
    reg [3:0] adr = 0;  reg [7:0] wdat = 0;
    wire [7:0] rdat;  wire ack, irq;
    integer errors = 0, now = 0, last = -1, n = 0;
    always #5 clk = ~clk;
    wb_timer #(.UNIT(3)) dut (.clk(clk), .rst(rst), .wb_stb_i(stb), .wb_we_i(we), .wb_adr_i(adr),
                              .wb_dat_i(wdat), .wb_dat_o(rdat), .wb_ack_o(ack), .irq(irq));
    task bus(input w, input [3:0] a, input [7:0] d); begin
        @(negedge clk); stb = 1; we = w; adr = a; wdat = d;
        @(posedge clk); #1; if (!ack) begin $display("FAIL: no ack"); errors = errors + 1; end
        @(negedge clk); stb = 0; @(posedge clk); #1;
    end endtask
    reg irq_q = 0;
    always @(posedge clk) begin
        now <= now + 1;  irq_q <= irq;
        if (irq && !irq_q) begin
            if (last >= 0 && now - last != 300) begin $display("FAIL: period %0d", now - last); errors = errors + 1; end
            last <= now;  n <= n + 1;
        end
    end
    integer i; reg [31:0] c, c0;
    initial begin
        repeat (3) @(posedge clk); rst = 0;
        bus(1, 0, 8'h2B); bus(1, 1, 8'h01); bus(1, 2, 8'h00);     // 299
        repeat (400) @(posedge clk);
        if (n != 0) begin $display("FAIL: runs before it is enabled"); errors = errors + 1; end
        bus(1, 3, 1);
        for (i = 0; i < 10; i = i + 1) begin
            wait (irq); repeat (i * 25) @(posedge clk);            // answered late, by a different delay
            bus(0, 3, 0); if (rdat !== 8'h81) begin $display("FAIL: CTRL %h", rdat); errors = errors + 1; end
            bus(1, 4, 0); if (irq) begin $display("FAIL: ACK"); errors = errors + 1; end
        end
        // COUNT near a carry through all four bytes
        dut.count = 32'h00FFFFFE;  c0 = 0;
        for (i = 0; i < 20; i = i + 1) begin
            bus(0, 8, 0); c[7:0] = rdat;   bus(0, 9, 0); c[15:8] = rdat;
            bus(0, 10, 0); c[23:16] = rdat; bus(0, 11, 0); c[31:24] = rdat;
            if (c < c0 || c < 32'h00FFFFFE || c > 32'h01000100) begin $display("FAIL: COUNT %h", c); errors = errors + 1; end
            c0 = c;
        end
        if (errors == 0) $display("PASS timer: %0d interrupts, 300 clocks apart", n); else $display("FAIL");
        $finish;
    end
endmodule
