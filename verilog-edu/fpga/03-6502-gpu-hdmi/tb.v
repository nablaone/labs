`default_nettype none
`timescale 1ns/1ps

// The board, the PC and the monitor around top.v:
//   - a serial terminal at the firmware's 112500 baud: checks the text, types keys;
//   - a MONITOR that sees only the HDMI wires: it takes the bits off the pairs,
//     finds the words with the TMDS clock, decodes them, measures the timing
//     and captures a frame -> build/screen.ppm;
//   - a REFERENCE: every command that enters the GPU's FIFO is logged, and the
//     testbench draws it itself (Bresenham and characters, written again here).
//     The captured frame must match it pixel for pixel;
//   - S1 pressed: the picture must be drawn again from scratch, and the
//     monitor's signal must not be interrupted.
// Two runs, so that they can go in parallel: make (keys, picture) and make s1.
module tb;
    reg  clk = 1'b0, s1 = 1'b0, uart_rx = 1'b1;
    wire uart_tx, tmds_clk_p, tmds_clk_n;
    wire [2:0] tmds_d_p, tmds_d_n;
    wire [5:0] led;

    always #18.5185 clk = ~clk;                      // 27 MHz

    top dut (.clk(clk), .s1(s1), .uart_rx(uart_rx), .uart_tx(uart_tx), .led(led),
             .tmds_clk_p(tmds_clk_p), .tmds_clk_n(tmds_clk_n),
             .tmds_d_p(tmds_d_p), .tmds_d_n(tmds_d_n));

    wire pclk = dut.pclk;
    localparam integer BIT = 16 * 14;                // pixel clocks per UART bit

    integer errors = 0;

    // ---- terminal: receive -----------------------------------------------------------
    reg [8*400-1:0] text = 0;
    integer         b, prompts = 0;
    reg [7:0]       ch;
    always begin
        @(negedge uart_tx);
        repeat (BIT / 2) @(posedge pclk);
        if (!uart_tx) begin
            for (b = 0; b < 8; b = b + 1) begin
                repeat (BIT) @(posedge pclk);
                ch[b] = uart_tx;
            end
            repeat (BIT) @(posedge pclk);
            $write("%c", ch);
            text = {text[8*399-1:0], ch};
            if (text[8*5-1:0] == "KEY: ") prompts = prompts + 1;
        end
    end

    // ---- terminal: type ----------------------------------------------------------------
    task send(input [7:0] c);
        integer k;
        begin
            uart_rx = 1'b0;  repeat (BIT) @(posedge pclk);
            for (k = 0; k < 8; k = k + 1) begin uart_rx = c[k]; repeat (BIT) @(posedge pclk); end
            uart_rx = 1'b1;  repeat (BIT) @(posedge pclk);
        end
    endtask

    // ---- the reference picture ------------------------------------------------------------
    reg       ref_pic [0:319][0:199];
    reg [7:0] font [0:1023];
    integer   n_line = 0, n_point = 0, n_char = 0, n_dropped = 0;
    initial $readmemh("font/font8x8.hex", font);

    task ref_dot(input integer x, input integer y, input d);
        if (x >= 0 && x < 320 && y >= 0 && y < 200) ref_pic[x][y] = d;
    endtask

    task ref_line(input integer xa, input integer ya, input integer xb, input integer yb);
        integer dx, dy, sx, sy, err, e2, x, y, fin;
        begin
            dx = (xb > xa) ? xb - xa : xa - xb;   sx = (xa < xb) ? 1 : -1;
            dy = (yb > ya) ? ya - yb : yb - ya;   sy = (ya < yb) ? 1 : -1;
            err = dx + dy;  x = xa;  y = ya;  fin = 0;
            while (!fin) begin
                ref_dot(x, y, 1'b1);
                if (x == xb && y == yb) fin = 1;
                else begin
                    e2 = 2 * err;
                    if (e2 >= dy) begin err = err + dy; x = x + sx; end
                    if (e2 <= dx) begin err = err + dx; y = y + sy; end
                end
            end
        end
    endtask

    task ref_char(input integer x, input integer y, input [6:0] c, input op);
        integer i, k;
        for (k = 0; k < 8; k = k + 1) for (i = 0; i < 8; i = i + 1)
            if (font[c * 8 + k][i]) ref_dot(x + i, y + k, 1'b1);
            else if (op)            ref_dot(x + i, y + k, 1'b0);
    endtask

    // the registers as the bus writes them, kept separately from the GPU's own
    reg [8:0] rx0 = 0, rx1 = 0;
    reg [7:0] ry0 = 0;
    reg       rop = 0;
    wire      gw = dut.u_soc.gpu_stb && dut.u_soc.we && dut.u_soc.gpu_ack;
    wire [7:0] gd = dut.u_soc.dat_m2s;
    reg       was_full = 1'b0;
    always @(posedge pclk) begin
        if (dut.rst) begin rx0 = 0; rx1 = 0; ry0 = 0; rop = 0; end
        else if (gw)
            case (dut.u_soc.adr[3:0])
                4'd0: rx0[7:0] = gd;
                4'd1: rx0[8]   = gd[0];
                4'd2: ry0      = gd;
                4'd3: rx1[7:0] = gd;
                4'd4: rx1[8]   = gd[0];
                4'd5: begin ref_line(rx0, ry0, rx1, gd); n_line = n_line + 1; end
                4'd8: begin ref_dot(rx0, gd, 1'b1); n_point = n_point + 1; end
                4'd9: begin ref_char(rx0, ry0, gd[6:0], rop); n_char = n_char + 1; rx0 = rx0 + 9'd8; end
                4'd10: rop = gd[0];
                default: ;
            endcase
        // a command sent into a full FIFO would be lost
        was_full = dut.u_soc.u_gpu.full;
        if ((dut.u_soc.u_gpu.wr_line || dut.u_soc.u_gpu.wr_point || dut.u_soc.u_gpu.wr_char) && was_full)
            n_dropped = n_dropped + 1;
    end

    // ---- the monitor: bits off the wires ------------------------------------------------------
    localparam real TBIT = 1000.0 / 252.0;           // ns
    reg        watch = 1'b0;                         // decode only when needed (it is slow)
    reg [9:0]  w0, w1, w2;
    // Between frames the serializers stand still. All four stop and start on the
    // same edge, so they stay in step with each other.
    always @(posedge pclk) begin
        dut.u_hdmi.lane[0].u_ser.off <= !watch;  dut.u_hdmi.lane[1].u_ser.off <= !watch;
        dut.u_hdmi.lane[2].u_ser.off <= !watch;  dut.u_hdmi.lane[3].u_ser.off <= !watch;
    end
    integer    k, pair_bad = 0;
    event      word;
    reg        first = 1'b1;                         // a restarted serializer finishes a half word first
    always @(posedge tmds_clk_p) if (!watch) first = 1'b1; else if (first) first = 1'b0; else begin
        #(TBIT / 2);
        for (k = 0; k < 10; k = k + 1) begin
            w0[k] = tmds_d_p[0];  w1[k] = tmds_d_p[1];  w2[k] = tmds_d_p[2];
            if ((tmds_d_p ^ tmds_d_n) !== 3'b111) pair_bad = pair_bad + 1;
            if (k < 9) #(TBIT);
        end
        -> word;
    end

    function is_ctl(input [9:0] w);
        is_ctl = (w == 10'b1101010100 || w == 10'b0010101011 || w == 10'b0101010100 || w == 10'b1010101011);
    endfunction
    function [1:0] ctl(input [9:0] w);
        ctl = (w == 10'b1101010100) ? 2'd0 : (w == 10'b0010101011) ? 2'd1 : (w == 10'b0101010100) ? 2'd2 : 2'd3;
    endfunction
    function [7:0] dec(input [9:0] w);
        reg [7:0] m;
        begin
            m = w[7:0] ^ {8{w[9]}};
            dec = {m[7:1] ^ m[6:0] ^ {7{~w[8]}}, m[0]};
        end
    endfunction
    function integer weight(input [9:0] w);          // ones - zeros
        integer i;
        begin weight = -10; for (i = 0; i < 10; i = i + 1) if (w[i]) weight = weight + 2; end
    endfunction

    // ---- the monitor: timing and one frame ---------------------------------------------------------
    integer chan_bad = 0, colour_bad = 0, dc = 0, dc_max = 0;
    integer t = 0, h_last = -1, h_period = 0, h_bad = 0, hs_len = 0;
    integer v_last = -1, v_period = 0, frames = 0, sx = 0, sy = 0, line_bad = 0, lines = 0;
    reg     hs = 1'b1, vs = 1'b1, hs_p = 1'b1, vs_p = 1'b1, de, de_p = 1'b0;
    reg     screen [0:639][0:479];
    reg [23:0] rgb;
    always @(word) begin
        t  = t + 1;
        de = !is_ctl(w0);
        if (is_ctl(w1) != !de || is_ctl(w2) != !de) chan_bad = chan_bad + 1;
        if (!de) begin
            {vs, hs} = ctl(w0);
            if (ctl(w1) != 0 || ctl(w2) != 0) chan_bad = chan_bad + 1;
            dc = 0;
            if (de_p) begin                          // a visible line ended
                if (sx != 640 && v_last >= 0) line_bad = line_bad + 1;
                sy = sy + 1;
            end
        end else begin
            if (!de_p) sx = 0;
            rgb = {dec(w2), dec(w1), dec(w0)};
            if (rgb != 24'hFFFFFF && rgb != 24'h000060) colour_bad = colour_bad + 1;
            if (sx < 640 && sy < 480) screen[sx][sy] = (rgb == 24'hFFFFFF);
            sx = sx + 1;
            dc = dc + weight(w0);
            if (dc > dc_max) dc_max = dc;
            if (-dc > dc_max) dc_max = -dc;
        end
        if (!hs) hs_len = hs_len + 1;
        if (hs_p && !hs) begin
            if (h_last >= 0) begin h_period = t - h_last; if (h_period != 800) h_bad = h_bad + 1; end
            h_last = t;
        end
        if (!hs_p && hs) begin if (hs_len != 96 && h_last > 96) h_bad = h_bad + 1; hs_len = 0; end
        if (vs_p && !vs) begin
            if (v_last >= 0) begin v_period = t - v_last; lines = sy; frames = frames + 1; end
            v_last = t;  sy = 0;
        end
        hs_p = hs;  vs_p = vs;  de_p = de;
    end

    task look(input integer nframes);                // watch until nframes whole frames are in
        begin
            v_last = -1;  h_last = -1;  frames = 0;  hs_len = 0;
            hs_p = 1'b0;  vs_p = 1'b0;  de_p = 1'b0;
            wait (dut.vsync && dut.u_soc.u_gpu.v == 10'd489);   // nothing to see before the vsync
            watch = 1'b1;
            wait (frames == nframes);
            watch = 1'b0;
        end
    endtask

    integer x, y, f, pix_bad, pixels, want;
    task check_screen;
        begin
            pix_bad = 0;  pixels = 0;
            for (y = 0; y < 480; y = y + 1)
                for (x = 0; x < 640; x = x + 1) begin
                    want = (y >= 40 && y < 440) ? ref_pic[x / 2][(y - 40) / 2] : 0;
                    if (screen[x][y] !== want[0]) pix_bad = pix_bad + 1;
                    pixels = pixels + want;
                end
            $display("HDMI: line %0d, frame %0d pixel clocks, %0d visible lines; running DC at most %0d bits",
                     h_period, v_period, lines, dc_max);
            $display("screen: %0d pixels lit (expected), %0d differ", pixels / 4, pix_bad);
            if (h_period != 800 || v_period != 420000 || lines != 480 || h_bad != 0 || line_bad != 0) begin
                $display("FAIL: video timing (%0d bad hsyncs, %0d bad lines)", h_bad, line_bad); errors = errors + 1;
            end
            if (pair_bad != 0 || chan_bad != 0 || colour_bad != 0 || dc_max > 20) begin
                $display("FAIL: TMDS: %0d bad pairs, %0d bad channel words, %0d wrong colours, DC %0d",
                         pair_bad, chan_bad, colour_bad, dc_max); errors = errors + 1;
            end
            if (pix_bad != 0 || pixels == 0) begin $display("FAIL: the screen differs from the reference"); errors = errors + 1; end
        end
    endtask

    // ---- cheap checks for the whole run, on the signals going into the HDMI encoder: hsync
    // every 800 clocks, vsync every 420000, no reset - also while S1 is pressed ----------------
    integer now = 0, hl = -1, vl = -1, sync_bad = 0;
    reg     hq = 1'b1, vq = 1'b1;
    always @(posedge pclk) if (!dut.por_rst) begin
        now = now + 1;
        if (hq && !dut.hsync) begin if (hl >= 0 && now - hl != 800)    sync_bad = sync_bad + 1; hl = now; end
        if (vq && !dut.vsync) begin if (vl >= 0 && now - vl != 420000) sync_bad = sync_bad + 1; vl = now; end
        hq = dut.hsync;  vq = dut.vsync;
    end else if (hl >= 0) sync_bad = sync_bad + 1;

    // ---- watchdog --------------------------------------------------------------------------------------
    initial begin
        #(6_000_000 * 39.683);
        $display("\nFAIL: timeout after 6,000,000 clocks (text so far above)");
        $finish;
    end

    // ---- the run ------------------------------------------------------------------------------------------
    localparam [8*89-1:0] BOOT = {"HELLO WORLD FROM THE DUAL 6502 GPU SOC", 8'd13, 8'd10,
                                  "CORE 0 DREW THE TEXT, CORE 1 THE LINES AND POINTS"};
    integer p;
    initial begin
        for (x = 0; x < 320; x = x + 1) for (y = 0; y < 200; y = y + 1) ref_pic[x][y] = 1'b0;
        if ($test$plusargs("wave")) begin
            $dumpfile("build/wave.vcd");
            $dumpvars(1, dut);
            $dumpvars(1, dut.u_soc);
            $dumpvars(1, dut.u_soc.u_gpu);
        end
        wait (prompts == 1);
        if ($test$plusargs("s1")) test_s1; else test_keys;
        if (sync_bad != 0) begin $display("FAIL: the picture signal was disturbed %0d times", sync_bad); errors = errors + 1; end
        if (errors == 0) $display("PASS"); else $display("FAIL: %0d errors", errors);
        $finish;
    end

    // run 1: the UART, then the picture
    task test_keys; begin
        send("H");
        wait (prompts == 2);
        send("i"); send(8'd13); send("!");           // in a row: they wait in the key buffer; Enter = new row
        wait (prompts == 5);
        repeat (2000) @(posedge pclk);
        $display("");
        $display("GPU: %0d lines, %0d points, %0d characters; %0d lost to a full FIFO", n_line, n_point, n_char, n_dropped);
        if (text[8*192-1:0] !== {BOOT, 8'd13, 8'd10, "PRESS A KEY: ", 8'd13, 8'd10, "GOT H", 8'd13, 8'd10,
                      "PRESS A KEY: ", 8'd13, 8'd10, "GOT i", 8'd13, 8'd10,
                      "PRESS A KEY: ", 8'd13, 8'd10, "GOT ", 8'd13, 8'd13, 8'd10,
                      "PRESS A KEY: ", 8'd13, 8'd10, "GOT !", 8'd13, 8'd10, "PRESS A KEY: "}) begin
            $display("FAIL: unexpected UART output"); errors = errors + 1;
        end
        if (n_line != 46 || n_point != 192 || n_char != 1000 + 11 + 27 + 17 + 3 + 38 || n_dropped != 0) begin
            $display("FAIL: wrong number of GPU commands"); errors = errors + 1;
        end
        if (led[3:1] !== 3'b001) begin $display("FAIL: LEDs %b", led); errors = errors + 1; end

        look(1);
        check_screen;
        f = $fopen("build/screen.ppm", "w");
        $fwrite(f, "P3\n640 480\n255\n");
        for (y = 0; y < 480; y = y + 1)
            for (x = 0; x < 640; x = x + 1) $fwrite(f, "%s\n", screen[x][y] ? "255 255 255" : "0 0 96");
        $fclose(f);
    end endtask

    // run 2 (+s1): a key on the screen, then S1
    task test_s1; begin
        send("#");
        wait (prompts == 2);
        $display("\npressing S1:");
        p = prompts;
        s1 = 1'b1;  repeat (1000) @(posedge pclk);
        if (led[1] !== 1'b0) begin $display("FAIL: LED1 (reset) is off"); errors = errors + 1; end
        s1 = 1'b0;
        wait (prompts == p + 1);
        look(1);                                     // the new picture, without the typed keys
        $display("");
        check_screen;
    end endtask
endmodule
