`default_nettype none
`timescale 1ns/1ps

// AHB-to-APB bridge: an AHB-Lite slave on the fast bus, the only master on
// the slow peripheral bus (APB, ARM's Advanced Peripheral Bus).
//
// APB is deliberately simple: not pipelined, every transfer two phases long,
// one after the other:
//
//   clock       1         2          3
//   PSEL      __/‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾\______
//   PENABLE   ____________/‾‾‾‾‾‾‾‾‾\______
//   PADDR     ==< A                 >======
//   PWDATA    ==< D (a write)       >======
//   PRDATA                 < Q      >        sampled at the end of ACCESS
//   PREADY                 ‾‾‾‾‾‾‾‾‾          (low: wait states)
//                SETUP      ACCESS
//
// A peripheral needs only: "PSEL and PENABLE and PREADY: the transfer
// happens now". No pipelining, no bursts, no locking - cheap logic for slow
// devices (a UART register does not need 25 million transfers a second).
// Peripherals sit behind one bridge, so the fast bus sees one slave.
//
// The bridge's AHB data phase covers SETUP and ACCESS plus one clock to hand
// over the data: three clocks of an access that costs the CPU four (the
// address phase first), against two for RAM. Peripheral accesses are rare.
//
// APB select decoding (inside the bridge, on PADDR = HADDR[11:0]):
//   $D2xx  UART
//   $D4xx  GPU
//   $D5xx  cache registers
//   other  nobody: the bridge answers by itself with $FF
//          (a real bridge could report an error: PSLVERR -> HRESP)
module ahb2apb (
    input  wire        clk,
    input  wire        rst,
    // AHB-Lite slave
    input  wire        hsel,
    input  wire [11:0] haddr,
    input  wire [1:0]  htrans,
    input  wire        hwrite,
    input  wire [7:0]  hwdata,
    input  wire        hready,
    output reg  [7:0]  hrdata,
    output wire        hreadyout,
    // APB master
    output reg  [11:0] paddr,
    output reg         pwrite,
    output wire [7:0]  pwdata,
    output reg         penable,
    output wire        psel_uart,
    output wire        psel_cache,
    output wire        psel_gpu,
    input  wire [7:0]  prdata_uart,  input wire pready_uart,
    input  wire [7:0]  prdata_gpu,   input wire pready_gpu,
    input  wire [7:0]  prdata_cache, input wire pready_cache
);
    localparam [1:0] IDLE = 2'd0, SETUP = 2'd1, ACCESS = 2'd2, DONE = 2'd3;
    reg [1:0] state;

    wire start = hsel && htrans[1] && hready;
    assign hreadyout = (state == IDLE) || (state == DONE);

    // PSEL: during SETUP and ACCESS, for the peripheral PADDR points at
    wire active = (state == SETUP) || (state == ACCESS);
    assign psel_uart  = active && paddr[11:8] == 4'h2;
    assign psel_cache = active && paddr[11:8] == 4'h5;
    assign psel_gpu   = active && paddr[11:8] == 4'h4;

    // the write data arrives in the AHB data phase - exactly when APB needs it,
    // and the AHB master holds it while HREADY is low
    assign pwdata = hwdata;

    reg       pready;
    reg [7:0] prdata;
    always @(*)
        if (psel_uart)       begin pready = pready_uart;  prdata = prdata_uart;  end
        else if (psel_cache) begin pready = pready_cache; prdata = prdata_cache; end
        else if (psel_gpu)   begin pready = pready_gpu;   prdata = prdata_gpu;   end
        else                 begin pready = 1'b1;         prdata = 8'hFF;        end

    always @(posedge clk)
        if (rst) begin
            state <= IDLE; penable <= 1'b0;
        end else
            case (state)
                IDLE, DONE:                     // DONE: HREADY is high, a new transfer may start
                    if (start) begin
                        paddr  <= haddr;
                        pwrite <= hwrite;
                        state  <= SETUP;
                    end else state <= IDLE;
                SETUP: begin
                    penable <= 1'b1;
                    state   <= ACCESS;
                end
                default:                        // ACCESS
                    if (pready) begin
                        hrdata  <= prdata;
                        penable <= 1'b0;
                        state   <= DONE;
                    end
            endcase

    wire unused = &{1'b0, htrans[0]};       // NONSEQ or SEQ: the same to us
endmodule
