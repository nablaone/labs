`default_nettype none
`timescale 1ns/1ps

// Who uses the SDRAM when: ports in front of the controller (sdram.v).
//
//   scan   the monitor's lines, 16 words at a time. Always first: a late pixel is visible
//   cpu    the cache: reads one word, writes one byte     \  take turns when both
//   draw   the GPU's pixels: writes one byte              /   want it
//
// A port holds `req`, with its address and data, until `ack`: then the access has begun and
// the port may ask for the next one. The words of a read come later, in the clocks in which
// the port's `valid` is 1.
//
// To add a port (a copy engine): one more req and ack, and a place in `pick`.
//
// SEEN BY THE CPUS. Only what goes through the cache is always up to date there. A port that
// writes into the CPUs' own 60 KB would leave old copies in the cache.
module sdram_ports (
    input  wire        clk,
    input  wire        por,
    input  wire        scan_req,
    input  wire [22:0] scan_adr,
    output wire        scan_ack, scan_valid,
    input  wire        cpu_req, cpu_we,
    input  wire [22:0] cpu_adr,
    input  wire [7:0]  cpu_d,
    output wire        cpu_ack, cpu_valid,
    input  wire        draw_req,
    input  wire [22:0] draw_adr,
    input  wire [7:0]  draw_d,
    output wire        draw_ack,
    // the controller
    input  wire        ready,
    output wire        start,
    output wire        we,
    output wire [22:0] adr,
    output wire [7:0]  d,
    output wire [4:0]  len,
    input  wire        valid
);
    reg  cpu_was_last;                         // of the two that take turns
    reg  scan_reads;                           // the words that are coming are for scan
    wire pick_scan = scan_req;
    wire pick_cpu  = !scan_req && cpu_req && !(draw_req && cpu_was_last);
    wire pick_draw = !scan_req && draw_req && !pick_cpu;

    assign scan_ack = ready && pick_scan;
    assign cpu_ack  = ready && pick_cpu;
    assign draw_ack = ready && pick_draw;

    assign start = scan_ack || cpu_ack || draw_ack;
    assign we    = pick_scan ? 1'b0 : pick_cpu ? cpu_we : 1'b1;
    assign adr   = pick_scan ? scan_adr : pick_cpu ? cpu_adr : draw_adr;
    assign d     = pick_cpu ? cpu_d : draw_d;
    assign len   = pick_scan ? 5'd16 : 5'd1;

    always @(posedge clk)
        if (por) begin cpu_was_last <= 1'b0;  scan_reads <= 1'b0; end
        else if (start) begin
            scan_reads <= pick_scan;
            if (!pick_scan) cpu_was_last <= pick_cpu;
        end

    assign scan_valid = valid && scan_reads;
    assign cpu_valid  = valid && !scan_reads;
endmodule
