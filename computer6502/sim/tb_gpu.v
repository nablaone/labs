`default_nettype none
`timescale 1ns/1ps
// wb_gpu's ERASE bit: erasing exactly what was drawn leaves an empty screen,
// and erasing one of two crossing lines removes only its own pixels.
module tb;
    reg clk = 0, rst = 1, stb = 0, we = 0;
    reg [3:0] adr = 0;  reg [7:0] wdat = 0;
    wire [7:0] rdat;  wire ack;
    integer errors = 0, i, a, n;
    always #5 clk = ~clk;
    wb_gpu dut (.clk(clk), .rst(rst), .vid_rst(rst), .wb_stb_i(stb), .wb_we_i(we), .wb_adr_i(adr),
                .wb_dat_i(wdat), .wb_dat_o(rdat), .wb_ack_o(ack),
                .vid_hsync(), .vid_vsync(), .vid_de(), .vid_pixel());
    task bus(input w, input [3:0] ad, input [7:0] d); begin
        @(negedge clk); stb = 1; we = w; adr = ad; wdat = d;
        @(negedge clk); stb = 0; @(negedge clk);
    end endtask
    task idle; begin rdat_busy; while (rdat[1]) rdat_busy; end endtask
    task rdat_busy; bus(0, 6, 0); endtask
    task line(input [8:0] x0, input [7:0] y0, input [8:0] x1, input [7:0] y1); begin
        bus(1, 0, x0[7:0]); bus(1, 1, x0[8]); bus(1, 2, y0);
        bus(1, 3, x1[7:0]); bus(1, 4, x1[8]); bus(1, 5, y1);
    end endtask
    task count; begin
        n = 0;
        for (a = 0; a < 16000; a = a + 1)
            n = n + dut.bank[0].u_bank.mem[a] + dut.bank[1].u_bank.mem[a]
                  + dut.bank[2].u_bank.mem[a] + dut.bank[3].u_bank.mem[a];
    end endtask
    task want(input integer w, input [8*20-1:0] what);
        begin count; if (n != w) begin $display("FAIL: %0s: %0d pixels, expected %0d", what, n, w); errors = errors + 1; end end
    endtask
    task fan; for (i = 0; i < 12; i = i + 1) line(280, 40, 245 + 6 * i, (i & 1) ? 5 : 75); endtask
    initial begin
        repeat (3) @(posedge clk); rst = 0;
        fan; bus(1, 8, 100); idle; count;
        if (n < 300) begin $display("FAIL: nothing drawn"); errors = errors + 1; end
        bus(1, 10, 2); bus(0, 10, 0);
        if (rdat !== 8'h02) begin $display("FAIL: MODE %h", rdat); errors = errors + 1; end
        fan; bus(1, 8, 100); idle; want(0, "all erased");
        bus(1, 10, 0); line(10, 50, 109, 50); line(50, 10, 50, 109); idle; want(199, "a cross");
        bus(1, 10, 2); line(10, 50, 109, 50); idle; want(99, "one line of it");
        if (errors == 0) $display("PASS gpu: lines and points erase"); else $display("FAIL");
        $finish;
    end
endmodule
