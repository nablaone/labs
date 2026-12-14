`default_nettype none
`timescale 1ns/1ps

// The board around the SoC:
//   - the SPI flash chip, holding the firmware (firmware/flash.hex);
//   - a serial terminal on the UART: decodes TX and prints the text, and types
//     a key on RX when the firmware asks for one;
//   - a "display" that reads the picture through the framebuffer's video port
//     at the end, saves it as build/screen.pbm and prints a small preview.
// Clock: 1.8432 MHz (542.5 ns), the classic UART crystal.
module tb;
    reg  clk = 1'b0, rst = 1'b1, uart_rx = 1'b1;
    wire uart_tx, spi_cs_n, spi_sck, spi_mosi, spi_miso;
    reg  [12:0] vid_adr = 13'd0;
    wire [7:0]  vid_dat;

    always #271.267 clk = ~clk;

    soc u_soc (.clk(clk), .rst(rst), .uart_tx(uart_tx), .uart_rx(uart_rx),
               .spi_cs_n(spi_cs_n), .spi_sck(spi_sck), .spi_mosi(spi_mosi), .spi_miso(spi_miso),
               .vid_adr(vid_adr), .vid_dat(vid_dat));

    spiflash_model #(.INIT_FILE("firmware/flash.hex"))
        u_flash (.cs_n(spi_cs_n), .sck(spi_sck), .mosi(spi_mosi), .miso(spi_miso));

    localparam integer BIT = 16;                     // clocks per UART bit (divisor 1)

    // ---- terminal: receive from TX -----------------------------------------
    reg [8*128-1:0] text = 0;                        // everything received
    reg [8*5-1:0]   last5 = 0;
    reg             asked = 1'b0;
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

    // ---- bus statistics: where the clocks go ----------------------------------
    integer clocks = 0, waits = 0, instr = 0;
    integer n_ram = 0, n_fb = 0, n_flash = 0, n_uart = 0;
    reg [15:0] last_fetch = 16'hFFFF;
    reg        halted = 1'b0;
    always @(posedge clk) if (!rst && !halted) begin
        clocks = clocks + 1;
        if (!u_soc.ack) waits = waits + 1;
        if (u_soc.u_ram.wb_ack_o)   n_ram   = n_ram + 1;
        if (u_soc.u_fb.wb_ack_o)    n_fb    = n_fb + 1;
        if (u_soc.u_flash.wb_ack_o) n_flash = n_flash + 1;
        if (u_soc.u_uart.wb_ack_o)  n_uart  = n_uart + 1;
        if (u_soc.sync && u_soc.ack) begin                         // an opcode fetch completes
            instr = instr + 1;
            if (u_soc.adr == last_fetch) halted = 1'b1;           // JMP to itself
            last_fetch = u_soc.adr;
        end
    end

    // ---- display: read the picture through the video port --------------------
    reg [7:0] screen [0:7999];
    integer   x, y, a, f, pixels, errors = 0;
    function pixel(input integer px, input integer py);
        pixel = screen[py * 40 + px / 8][7 - px % 8];
    endfunction

    task read_screen;
        begin
            for (a = 0; a < 8000; a = a + 1) begin
                vid_adr = a[12:0];
                @(posedge clk); #1;                  // synchronous read: data after the edge
                screen[a] = vid_dat;
            end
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

    // watchdog: a broken SoC may never print the prompt or halt
    initial begin
        #(3_000_000 * 542.535);
        $display("\nFAIL: timeout after 3,000,000 clocks (pc stuck? no ACK? text so far above)");
        $finish;
    end

    initial begin
        $dumpfile("build/wave.vcd");
        $dumpvars(1, tb);
        $dumpvars(1, u_soc);                         // the bus, not the CPU's insides
        repeat (4) @(posedge clk);
        @(negedge clk) rst = 1'b0;

        wait (asked);
        repeat (200) @(posedge clk);
        send("A");

        wait (halted);
        repeat (40 * BIT) @(posedge clk);            // let the last characters go out
        $display("");

        // statistics
        $display("%0d clocks, %0d instructions; %0d clocks (%0d%%) waiting for ACK",
                 clocks, instr, waits, waits * 100 / clocks);
        $display("bus cycles: RAM %0d, framebuffer %0d, flash %0d, UART %0d",
                 n_ram, n_fb, n_flash, n_uart);

        // the text
        if (!halted) begin $display("FAIL: did not halt"); errors = errors + 1; end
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
        $display("screen: %0d pixels set, saved to build/screen.pbm; preview (1 char = 8x8 pixels):", pixels);
        for (y = 0; y < 200; y = y + 8) begin
            for (x = 0; x < 320; x = x + 8) begin
                a = 0;
                for (b = 0; b < 64; b = b + 1) a = a + pixel(x + b % 8, y + b / 8);
                $write("%s", a ? "#" : ".");
            end
            $write("\n");
        end
        // border 2*320 + 2*198 = 1036, X 2*200 = 400, 4 X ends on the border
        if (pixels != 1432) begin $display("FAIL: expected 1432 pixels"); errors = errors + 1; end
        check_pixel(0, 0, 1);     check_pixel(319, 199, 1);   check_pixel(160, 100, 1);
        check_pixel(259, 0, 1);   check_pixel(1, 1, 0);       check_pixel(160, 50, 0);

        if (errors == 0) $display("PASS"); else $display("FAIL: %0d errors", errors);
        $finish;
    end
endmodule
