`default_nettype none
`timescale 1ns/1ps

// The computer on the Tang Nano 20K, with HDMI. Everything runs at the
// 25.2 MHz pixel clock, so there is one clock domain.
//   S1    resets the computer; the picture signal goes on
//   LED0  blinks: the PLL and the clock run     LED1  core 1 runs
//   LED2-LED5  the software's (shell command `led`)
module top (
    input  wire       clk,             // 27 MHz
    input  wire       s1,              // HIGH while pressed
    input  wire       uart_rx,
    output wire       uart_tx,
    output wire [5:0] led,
    output wire       sd_clk,          // the microSD slot, SPI mode
    output wire       sd_cmd,          // data to the card
    input  wire       sd_dat0,         // data from the card
    output wire       sd_dat3,         // LOW: selected
    // the SDRAM: inside the FPGA's package, no pins on the board
    output wire        O_sdram_clk, O_sdram_cke, O_sdram_cs_n,
    output wire        O_sdram_ras_n, O_sdram_cas_n, O_sdram_wen_n,
    output wire [3:0]  O_sdram_dqm,
    output wire [10:0] O_sdram_addr,
    output wire [1:0]  O_sdram_ba,
    inout  wire [31:0] IO_sdram_dq,
    output wire       tmds_clk_p,
    output wire       tmds_clk_n,
    output wire [2:0] tmds_d_p,
    output wire [2:0] tmds_d_n
);
    wire pclk, clk_x5, locked;
    clocks u_clocks (.clk_27(clk), .clk_x5(clk_x5), .clk(pclk), .locked(locked));

    // Power-on reset. pclk stands still until the PLL has locked, so this
    // counter starts only then.
    /* verilator lint_off PROCASSINIT */
    reg [15:0] por     = 16'd0;
    reg [1:0]  s1_sync = 2'b00;
    reg [24:0] blink   = 25'd0;
    /* verilator lint_on PROCASSINIT */
    always @(posedge pclk) begin
        if (!por[15]) por <= por + 16'd1;
        s1_sync <= {s1_sync[0], s1};
        blink   <= blink + 25'd1;
    end
    wire por_rst = ~por[15];

    wire hsync, vsync, de, core1_run;
    wire [7:0] pixel;                  // 3 bits red, 3 green, 2 blue: repeated to fill 8 bits each
    wire [23:0] rgb = {pixel[7:5], pixel[7:5], pixel[7:6],
                       pixel[4:2], pixel[4:2], pixel[4:3], {4{pixel[1:0]}}};
    wire [3:0] leds;
    soc u_soc (.clk(pclk), .rst_i(por_rst | s1_sync[1]), .vid_rst(por_rst),
               .uart_tx(uart_tx), .uart_rx(uart_rx),
               .vid_hsync(hsync), .vid_vsync(vsync), .vid_de(de), .vid_pixel(pixel),
               .sd_sck(sd_clk), .sd_mosi(sd_cmd), .sd_miso(sd_dat0), .sd_cs_n(sd_dat3),
               .dram_cke(O_sdram_cke), .dram_cs_n(O_sdram_cs_n), .dram_ras_n(O_sdram_ras_n),
               .dram_cas_n(O_sdram_cas_n), .dram_we_n(O_sdram_wen_n), .dram_ba(O_sdram_ba),
               .dram_a(O_sdram_addr), .dram_dqm(O_sdram_dqm),
               .dram_dq_o(dq_o), .dram_dq_oe(dq_oe), .dram_dq_i(dq_i),
               .core1_run(core1_run), .leds(leds));

    hdmi_out u_hdmi (.clk(pclk), .clk_x5(clk_x5), .rst(por_rst),
                     .hsync(hsync), .vsync(vsync), .de(de), .rgb(rgb),
                     .tmds_clk_p(tmds_clk_p), .tmds_clk_n(tmds_clk_n),
                     .tmds_d_p(tmds_d_p), .tmds_d_n(tmds_d_n));

    // The SDRAM's clock: ours, inverted, made by the output cell itself, so that it doesn't
    // depend on the placement. Low in the first half of each period, high in the second.
    wire [31:0] dq_o, dq_i;
    wire        dq_oe, q1_unused;
    ODDR u_dram_clk (.CLK(pclk), .D0(1'b0), .D1(1'b1), .TX(1'b0), .Q0(O_sdram_clk), .Q1(q1_unused));
    genvar k;
    generate
        for (k = 0; k < 32; k = k + 1) begin : dq
            IOBUF u_io (.IO(IO_sdram_dq[k]), .I(dq_o[k]), .O(dq_i[k]), .OEN(!dq_oe));
        end
    endgenerate

    wire unused = &{1'b0, locked, q1_unused};     // it holds the clock divider, inside clocks.v

    assign led = ~{leds, core1_run, blink[24]};                // the LEDs light on a low pin
endmodule
