`default_nettype none
`timescale 1ns/1ps

module tb;
    localparam WORDS = 16;

    reg         clk = 1'b0, we = 1'b0;
    reg  [3:0]  addr = 4'd0;
    reg  [31:0] wdata = 32'd0;
    wire [31:0] rdata;
    integer errors = 0;

    ram #(.WORDS(WORDS), .INIT_FILE("firmware.hex"))
        dut (.clk(clk), .we(we), .addr(addr), .wdata(wdata), .rdata(rdata));

    always #5 clk = ~clk;

    task read_check(input [3:0] a, input [31:0] want);
        begin
            @(negedge clk) begin addr = a; we = 1'b0; end
            @(posedge clk); #1;                  // synchronous read: 1 clock latency
            $display("read  [%0d] = %h", a, rdata);
            if (rdata !== want) begin $display("FAIL: expected %h", want); errors = errors + 1; end
        end
    endtask

    task write(input [3:0] a, input [31:0] d);
        begin
            @(negedge clk) begin addr = a; wdata = d; we = 1'b1; end
            @(posedge clk); #1;
            $display("write [%0d] <- %h", a, d);
            @(negedge clk) we = 1'b0;
        end
    endtask

    initial begin
        $dumpfile("build/wave.vcd");
        $dumpvars(0, tb);

        read_check(0,  32'h00500093);            // contents from firmware.hex
        read_check(2,  32'h002081b3);
        read_check(15, 32'hdeadbeef);
        write(5, 32'h12345678);
        read_check(5,  32'h12345678);            // written value comes back
        read_check(0,  32'h00500093);            // other words unchanged

        if (errors == 0) $display("PASS"); else $display("FAIL: %0d errors", errors);
        $finish;
    end
endmodule
