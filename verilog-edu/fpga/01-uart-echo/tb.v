`default_nettype none
`timescale 1ns/1ps

// The testbench is the PC on the other end of the serial cable: a terminal
// that types bytes into uart_rx and collects what comes back on uart_tx.
// Real clock and baud rate (27 MHz, 115200), so it checks the real timing.
module tb;
    localparam CPB = 27_000_000 / 115_200;

    reg        clk = 1'b0;
    reg        rx  = 1'b1;              // idle line
    wire       tx;
    wire [5:0] led;

    always #18.518 clk = ~clk;          // 27 MHz

    top dut (.clk(clk), .uart_rx(rx), .uart_tx(tx), .led(led));

    initial begin
        $dumpfile("build/wave.vcd");
        $dumpvars(0, tb);
    end

    // --- the terminal's receiver: sample tx in the middle of each bit ---
    reg [7:0] got [0:1023];
    integer   ngot = 0;
    integer   i;
    reg [7:0] b;
    initial forever begin
        @(negedge tx);
        repeat (CPB/2) @(posedge clk);
        if (tx !== 1'b0) $display("FAIL: start bit glitch");
        for (i = 0; i < 8; i = i + 1) begin
            repeat (CPB) @(posedge clk);
            b[i] = tx;
        end
        repeat (CPB) @(posedge clk);
        if (tx !== 1'b1) begin $display("FAIL: no stop bit"); $finish; end
        got[ngot] = b;
        ngot = ngot + 1;
    end

    // --- the terminal's transmitter: one 8N1 byte ---
    task send(input [7:0] c);
        integer k;
        begin
            rx = 1'b0; repeat (CPB) @(posedge clk);                       // start
            for (k = 0; k < 8; k = k + 1) begin rx = c[k]; repeat (CPB) @(posedge clk); end
            rx = 1'b1; repeat (CPB) @(posedge clk);                       // stop
        end
    endtask

    // Wait until the line has been idle for 20 bit times: the reply is complete.
    task settle;
        integer quiet;
        begin
            quiet = 0;
            while (quiet < 20*CPB) begin
                @(posedge clk);
                if (tx) quiet = quiet + 1; else quiet = 0;
            end
        end
    endtask

    // Compare the bytes received from position from with the string s (len chars).
    integer errors = 0;
    task expect_str(input integer from, input [8*80-1:0] s, input integer len);
        integer k;
        reg [7:0] want;
        begin
            if (ngot != from + len) begin
                $display("FAIL: %0d bytes received, expected %0d", ngot - from, len);
                errors = errors + 1;
            end
            for (k = 0; k < len; k = k + 1) begin
                want = s[8*(len-1-k) +: 8];
                if (got[from+k] !== want) begin
                    $display("FAIL: byte %0d is %h, expected %h", k, got[from+k], want);
                    errors = errors + 1;
                end
            end
        end
    endtask

    task show(input integer from);
        integer k;
        begin
            $write("  terminal: \"");
            for (k = from; k < ngot; k = k + 1)
                if (got[k] == 8'h0D) $write("\\r");
                else if (got[k] == 8'h0A) $write("\\n");
                else $write("%c", got[k]);
            $display("\"");
        end
    endtask

    localparam GREET = "\015\012Tang Nano 20K: UART echo. Type something, ? = this text.\015\012";
    integer mark;
    initial begin
        // 1. Greeting at power-on (after the 1.2 ms reset, which is quiet too).
        wait (!dut.rst);
        settle;
        show(0);
        expect_str(0, GREET, 60);

        // 2. Echo with case swapped; Enter comes back as CR LF.
        mark = ngot;
        send("a"); send("B"); send("1"); send(8'h0D);
        settle;
        show(mark);
        expect_str(mark, "Ab1\015\012", 5);

        // 3. The LEDs show the last byte, CR = 0x0D: low 6 bits 001101, lit = 0.
        if (led !== ~6'b001101) begin $display("FAIL: led = %b", led); errors = errors + 1; end

        // 4. '?' repeats the greeting.
        mark = ngot;
        send("?");
        settle;
        expect_str(mark, GREET, 60);

        if (errors == 0) $display("PASS");
        else             $display("FAIL: %0d errors", errors);
        $finish;
    end
endmodule
