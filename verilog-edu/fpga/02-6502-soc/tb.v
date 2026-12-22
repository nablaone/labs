`default_nettype none
`timescale 1ns/1ps

// The board and the PC around top.v, at the real 27 MHz:
//   - a serial terminal on the UART at the firmware's 112500 baud
//     (16 x 15 = 240 clocks a bit): prints what arrives, types a key when asked;
//   - the S1 button: pressed after the run, the firmware must start again;
//   - a "display" that reads the picture out of the framebuffer.
// The firmware is the same as in 14, so the text and the picture must be too.
module tb;
    reg  clk = 1'b0, s1 = 1'b0, uart_rx = 1'b1;
    wire uart_tx;
    wire [5:0] led;

    always #18.5185 clk = ~clk;                      // 27 MHz

    top dut (.clk(clk), .s1(s1), .uart_rx(uart_rx), .uart_tx(uart_tx), .led(led));

    localparam integer BIT = 16 * 15;                // clocks per UART bit

    // ---- terminal: receive from TX -----------------------------------------
    reg [8*128-1:0] text = 0;                        // everything received
    reg [8*5-1:0]   last5 = 0;
    reg             asked = 1'b0, greeted = 1'b0;
    integer         b;
    reg [7:0]       ch;
    always begin
        @(negedge uart_tx);
        repeat (BIT / 2) @(posedge clk);             // middle of the start bit
        if (!uart_tx) begin
            for (b = 0; b < 8; b = b + 1) begin
                repeat (BIT) @(posedge clk);
                ch[b] = uart_tx;                     // LSB first
            end
            repeat (BIT) @(posedge clk);             // stop bit
            $write("%c", ch);
            text  = {text[8*127-1:0], ch};
            last5 = {last5[8*4-1:0], ch};
            if (last5 == "KEY: ") asked = 1'b1;
            if (last5 == {"SOC", 8'd13, 8'd10}) greeted = 1'b1;
        end
    end

    // ---- terminal: type on RX ------------------------------------------------
    task send(input [7:0] c);
        integer k;
        begin
            uart_rx = 1'b0;  repeat (BIT) @(posedge clk);                   // start
            for (k = 0; k < 8; k = k + 1) begin uart_rx = c[k]; repeat (BIT) @(posedge clk); end
            uart_rx = 1'b1;  repeat (BIT) @(posedge clk);                   // stop
        end
    endtask

    // ---- bus statistics ------------------------------------------------------
    integer clocks = 0, waits = 0, instr = 0;
    integer n_ram = 0, n_fb = 0, n_rom = 0, n_uart = 0;
    reg [15:0] last_fetch = 16'hFFFF;
    reg        halted = 1'b0;
    always @(posedge clk) if (!dut.rst && !halted) begin
        clocks = clocks + 1;
        if (!dut.u_soc.ack) waits = waits + 1;
        if (dut.u_soc.u_ram.wb_ack_o)  n_ram  = n_ram + 1;
        if (dut.u_soc.u_fb.wb_ack_o)   n_fb   = n_fb + 1;
        if (dut.u_soc.u_rom.wb_ack_o)  n_rom  = n_rom + 1;
        if (dut.u_soc.u_uart.wb_ack_o) n_uart = n_uart + 1;
        if (dut.u_soc.sync && dut.u_soc.ack) begin                  // an opcode fetch completes
            instr = instr + 1;
            if (dut.u_soc.adr == last_fetch) halted = 1'b1;        // JMP to itself
            last_fetch = dut.u_soc.adr;
        end
    end

    // ---- display: read the picture --------------------------------------------
    // top.v ties the video port's address to 0 (no display yet), so read the
    // framebuffer's memory directly. (14's testbench checks the video port.)
    reg [7:0] screen [0:7999];
    integer   x, y, a, f, pixels, errors = 0;
    function pixel(input integer px, input integer py);
        pixel = screen[py * 40 + px / 8][7 - px % 8];
    endfunction

    task read_screen;
        begin
            for (a = 0; a < 8000; a = a + 1) screen[a] = dut.u_soc.u_fb.mem[a];
        end
    endtask

    task check_pixel(input integer px, input integer py, input want);
        begin
            if (pixel(px, py) !== want) begin
                $display("FAIL: pixel (%0d,%0d) = %b, expected %b", px, py, pixel(px, py), want);
                errors = errors + 1;
            end
        end
    endtask

    task check_led(input integer n, input want, input [8*24-1:0] what);
        begin
            if (led[n] !== ~want) begin
                $display("FAIL: LED%0d (%0s) is %s", n, what, led[n] ? "off" : "lit");
                errors = errors + 1;
            end
        end
    endtask

    // watchdog
    initial begin
        #(4_000_000 * 37.037);
        $display("\nFAIL: timeout after 4,000,000 clocks (text so far above)");
        $finish;
    end

    initial begin
        $dumpfile("build/wave.vcd");
        $dumpvars(1, tb);
        $dumpvars(1, dut);
        $dumpvars(1, dut.u_soc);                     // the bus, not the CPU's insides

        // power-on reset: 2^15 clocks with LED1 lit
        repeat (100) @(posedge clk);
        check_led(1, 1, "reset");
        wait (!dut.rst);

        wait (asked);
        check_led(2, 1, "started");
        repeat (200) @(posedge clk);
        send("A");

        wait (halted);
        repeat (40 * BIT) @(posedge clk);            // let the last characters go out
        $display("");

        $display("%0d clocks, %0d instructions; %0d clocks (%0d%%) waiting for ACK",
                 clocks, instr, waits, waits * 100 / clocks);
        $display("bus cycles: RAM %0d, framebuffer %0d, ROM %0d, UART %0d",
                 n_ram, n_fb, n_rom, n_uart);

        // the text
        if (text !== {"HELLO FROM THE 6502 SOC", 8'd13, 8'd10,
                      "FRAMEBUFFER: BORDER AND X DRAWN", 8'd13, 8'd10,
                      "PRESS A KEY: ", 8'd13, 8'd10, "GOT A", 8'd13, 8'd10, "BYE", 8'd13, 8'd10}) begin
            $display("FAIL: unexpected UART output"); errors = errors + 1;
        end

        // the picture
        read_screen;
        f = $fopen("build/screen.pbm", "w");
        $fwrite(f, "P1\n320 200\n");
        pixels = 0;
        for (y = 0; y < 200; y = y + 1) begin
            for (x = 0; x < 320; x = x + 1) begin
                $fwrite(f, "%0d", pixel(x, y));
                pixels = pixels + pixel(x, y);
            end
            $fwrite(f, "\n");
        end
        $fclose(f);
        $display("screen: %0d pixels set, saved to build/screen.pbm", pixels);
        if (pixels != 1432) begin $display("FAIL: expected 1432 pixels"); errors = errors + 1; end
        check_pixel(0, 0, 1);     check_pixel(319, 199, 1);   check_pixel(160, 100, 1);
        check_pixel(259, 0, 1);   check_pixel(1, 1, 0);       check_pixel(160, 50, 0);

        // S1: press for 1000 clocks, the firmware starts again and greets
        $display("pressing S1:");
        greeted = 1'b0;
        s1 = 1'b1;
        repeat (1000) @(posedge clk);
        check_led(1, 1, "reset (S1 held)");
        check_led(2, 0, "started (S1 held)");
        s1 = 1'b0;
        wait (greeted);
        $display("");

        if (errors == 0) $display("PASS"); else $display("FAIL: %0d errors", errors);
        $finish;
    end
endmodule
