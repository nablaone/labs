`default_nettype none
`timescale 1ns/1ps

// The 6502's program counter: 16 bits, the address of the next byte to fetch.
// It drives the address bus while the CPU fetches instructions, so the 6502
// can reach 64 KB ($0000-$FFFF) although its data and registers are 8 bits.
//
// Three ways to change it, in priority order:
//   load    PC = load_value              JMP, JSR, RTS, the reset vector
//   branch  PC = PC + offset (signed)    BNE, BEQ, BCC, ... when the branch is taken
//   inc     PC = PC + 1                  after every byte fetched
//
// The branch offset is one byte, read as signed: $00-$7F jump forward 0..127,
// $80-$FF jump back 128..1. To add it to a 16-bit PC it is SIGN-EXTENDED: bit 7
// is copied into the 8 new high bits, so $FD (-3) becomes $FFFD, and
// $800B + $FFFD = $8008 (the carry out of bit 15 is dropped).
//
// No reset value: on reset the 6502 reads the start address from the reset
// vector at $FFFC (low byte) and $FFFD (high byte) and loads it here.
module pc6502 (
    input  wire        clk,
    input  wire        inc,
    input  wire        load,
    input  wire [15:0] load_value,
    input  wire        branch,
    input  wire [7:0]  offset,       // signed: -128..127
    output reg  [15:0] pc
);
    wire [15:0] offset16 = {{8{offset[7]}}, offset};   // sign extension

    always @(posedge clk)
        if (load)        pc <= load_value;
        else if (branch) pc <= pc + offset16;
        else if (inc)    pc <= pc + 16'd1;
endmodule
