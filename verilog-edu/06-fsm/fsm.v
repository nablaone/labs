`default_nettype none
`timescale 1ns/1ps

// State machine: a state register plus next-state logic.
// A simple multi-cycle CPU's control unit is exactly this shape.
module fsm (
    input  wire       clk,
    input  wire       rst,
    input  wire       start,      // pulse to leave IDLE
    output reg  [1:0] state
);
    localparam IDLE  = 2'd0,
               FETCH = 2'd1,
               EXEC  = 2'd2;

    always @(posedge clk)
        if (rst) state <= IDLE;
        else case (state)
            IDLE:    if (start) state <= FETCH;
            FETCH:              state <= EXEC;
            EXEC:               state <= FETCH;
            default:            state <= IDLE;   // recover from the unused code 3
        endcase
endmodule
