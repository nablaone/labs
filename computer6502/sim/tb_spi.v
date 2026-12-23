`default_nettype none
`timescale 1ns/1ps
// wb_spi: bytes go out and come in unchanged, at both speeds. The other side
// changes its bit after the falling edge, as an SD card does.
module tb;
    reg clk = 0, rst = 1, stb = 0, we = 0, adr = 0;  reg [7:0] wdat = 0;
    wire [7:0] rdat;  wire ack, sck, mosi, cs_n;
    integer errors = 0, i, f, t0, edges, n = 0;
    always #5 clk = ~clk;
    reg [7:0] peer = 0, got = 0, send, want;
    wire #14 miso = peer[7];
    wb_spi dut (.clk(clk), .rst(rst), .wb_stb_i(stb), .wb_we_i(we), .wb_adr_i(adr), .wb_dat_i(wdat),
                .wb_dat_o(rdat), .wb_ack_o(ack), .sck(sck), .mosi(mosi), .miso(miso), .cs_n(cs_n));
    always @(posedge sck) begin got = {got[6:0], mosi}; edges = edges + 1; end
    always @(negedge sck) peer = {peer[6:0], 1'b1};
    task bus(input w, input a, input [7:0] d); begin
        @(negedge clk); stb = 1; we = w; adr = a; wdat = d;
        @(posedge clk); #1; if (!ack) begin $display("FAIL: no ack"); errors = errors + 1; end
        @(negedge clk); stb = 0; @(posedge clk); #1;
    end endtask
    task expect_(input ok, input [255:0] what); if (!ok) begin $display("FAIL: %0s", what); errors = errors + 1; end endtask
    initial begin
        repeat (3) @(posedge clk); rst = 0;
        expect_(cs_n && mosi && !sck, "idle after reset");
        for (f = 0; f < 2; f = f + 1) begin
            bus(1, 1, {6'd0, f[0], 1'b1}); expect_(!cs_n, "select");
            for (i = 0; i < 64; i = i + 1) begin
                send = $random; want = $random; peer = want; edges = 0; t0 = $time;
                bus(1, 0, send); bus(0, 1, 0); expect_(rdat[7] && rdat[1:0] == {f[0], 1'b1}, "busy");
                while (rdat[7]) bus(0, 1, 0);
                expect_(edges == 8 && got === send, "sent"); expect_(!sck, "clock rests low");
                expect_(f ? $time - t0 < 400 : $time - t0 > 5000, "speed");
                bus(0, 0, 0); expect_(rdat === want, "received"); n = n + 1;
            end
        end
        bus(1, 1, 0); expect_(cs_n, "deselect");
        if (errors == 0) $display("PASS spi: %0d bytes both ways, two speeds", n); else $display("FAIL");
        $finish;
    end
endmodule
