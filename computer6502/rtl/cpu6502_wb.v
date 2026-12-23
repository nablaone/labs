`default_nettype none
`timescale 1ns/1ps

// One core: the 6502, its private memory, and a Wishbone master port.
//
//            +------------------------------ core ------------------+
//            |                                                       |
//            |  6502 --addr--+--> private: $0000-$01FF  local RAM   |
//            |               +--> everything else --> Wishbone ------+--> shared bus
//            +-------------------------------------------------------+
//
// Private memory ("tightly coupled memory"): the 6502's zero page ($00xx) and
// stack ($01xx) are at fixed addresses - with two cores on one RAM, each would
// overwrite the other's stack and variables. So each core gets its own 512
// bytes, answered inside the core: the bus never sees these accesses. They are
// also the most frequent ones, so the shared bus gets much less traffic.
//
// Who am I: both cores run the same code from the same reset vector. The CPU
// gets CORE_ID on its core_id input, and the CID instruction (opcode $02, new)
// loads it into A - like RISC-V's csrr a0, mhartid.
//
// The bus side: CYC per access, dropped for one clock after
// each ACK so the arbiter can switch; held through read-modify-write (lock).
module cpu6502_wb #(
    parameter [7:0] CORE_ID = 8'd0
) (
    input  wire        clk,
    input  wire        rst,
    input  wire        irq,
    input  wire        nmi,
    // Wishbone master
    output wire        wb_cyc_o,
    output wire        wb_stb_o,
    output wire        wb_we_o,
    output wire [15:0] wb_adr_o,
    output wire [7:0]  wb_dat_o,
    input  wire [7:0]  wb_dat_i,
    input  wire        wb_ack_i,
    // the shared bus, whoever has it: a finished write, for TAKE
    input  wire        bus_write_i,
    input  wire [15:0] bus_adr_i,
    // for the testbench
    output wire        sync,
    output wire        lock,
    output wire        local_ack
);
    wire [15:0] addr;
    wire [7:0]  data_out, data_in;
    wire        we, rdy, waiting;

    cpu6502 u_cpu (.clk(clk), .rst(rst), .irq(irq), .nmi(nmi), .rdy(rdy), .core_id(CORE_ID),
                   .addr(addr), .data_in(data_in), .data_out(data_out),
                   .we(we), .sync(sync), .waiting(waiting), .lock(lock),
                   .wake(bus_write_i && bus_adr_i == addr));

    // ---- which side: private or shared ----
    wire is_local = (addr < 16'h0200) && !waiting;

    // ---- private side: same timing as a bus slave (answer one clock later) ----
    reg [7:0] ram [0:511];
    reg [7:0] local_dat;
    reg       lack;
    always @(posedge clk) begin
        lack <= !rst && is_local && !lack;
        if (!rst && is_local && !lack) begin
            if (we) ram[addr[8:0]] <= data_out;
            local_dat <= ram[addr[8:0]];
        end
    end
    assign local_ack = lack;

    // ---- shared side: Wishbone ----
    reg gap;                                   // the clock after a bus access: bus released
    always @(posedge clk)
        gap <= !rst && wb_ack_i && !lock;

    assign wb_cyc_o = !rst && !gap && !is_local && !waiting;    // asleep: no access at all
    assign wb_stb_o = wb_cyc_o;
    assign wb_we_o  = we;
    assign wb_adr_o = addr;
    assign wb_dat_o = data_out;

    assign rdy     = waiting ? 1'b1 : is_local ? lack : wb_ack_i;
    assign data_in = is_local ? local_dat : wb_dat_i;
endmodule
