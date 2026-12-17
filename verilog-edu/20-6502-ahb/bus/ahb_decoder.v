`default_nettype none
`timescale 1ns/1ps

// AHB-Lite interconnect: a decoder and a slave-to-master multiplexer.
//
//   - the DECODER looks at HADDR in the address phase and raises one HSEL;
//     HADDR, HTRANS, HWRITE and HWDATA go to every slave (a slave ignores them
//     unless its HSEL was high in the address phase);
//   - the MULTIPLEXER brings back HRDATA and HREADYOUT from the slave that is
//     in its DATA phase - one clock later than the address. So the select is
//     registered: it moves on when HREADY says the address phase was accepted.
//
//   HREADY (the bus's) = the data-phase slave's HREADYOUT. It goes to the
//   master AND back to every slave: a slave may only accept a new address
//   phase while HREADY is high (the previous transfer has finished).
//
// Memory map (the whole 64 KB is decoded: no default slave is needed):
//   $0000-$BFFF  RAM
//   $C000-$CFFF  FLASH, through the cache
//   $D000-$D7FF  APB bridge: the peripherals ($D200 UART, $D500 cache registers)
//   $D800-$FFFF  FLASH
module ahb_decoder (
    input  wire        clk,
    input  wire        rst,
    input  wire [15:0] haddr,
    output wire        hsel_ram,
    output wire        hsel_flash,
    output wire        hsel_apb,
    input  wire [7:0]  hrdata_ram,   input wire hreadyout_ram,
    input  wire [7:0]  hrdata_flash, input wire hreadyout_flash,
    input  wire [7:0]  hrdata_apb,   input wire hreadyout_apb,
    output reg  [7:0]  hrdata,
    output reg         hready_o
);
    assign hsel_apb   = (haddr >= 16'hD000) && (haddr < 16'hD800);
    assign hsel_ram   = (haddr <  16'hC000);
    assign hsel_flash = (haddr >= 16'hC000) && !hsel_apb;

    // which slave is in its data phase
    localparam [1:0] S_RAM = 2'd0, S_FLASH = 2'd1, S_APB = 2'd2;
    reg [1:0] dsel;
    always @(posedge clk)
        if (rst)         dsel <= S_RAM;
        else if (hready_o) dsel <= hsel_apb ? S_APB : hsel_flash ? S_FLASH : S_RAM;

    always @(*)
        case (dsel)
            S_FLASH: begin hrdata = hrdata_flash; hready_o = hreadyout_flash; end
            S_APB:   begin hrdata = hrdata_apb;   hready_o = hreadyout_apb;   end
            default: begin hrdata = hrdata_ram;   hready_o = hreadyout_ram;   end
        endcase
endmodule
