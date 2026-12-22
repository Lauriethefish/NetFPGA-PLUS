// Top module for exported IP: must use bit vectors for input/output instead
// of structs as using packed structs for this purpose is not supported
// by Vivado. (specifically, module top files must be Verilog, not SystemVerilog)

// See quic_conntable.sv for port documentations.

module quic_conntable_top #(
    // Must be a power of two
    parameter NUM_ENTRIES=1024,

    // Hardcoded because Vivado doesn't support SystemVerilog top modules.
    localparam QUIC_CONN_KEY_SIZE=261,
    localparam QUIC_CONN_VALUE_SIZE=414,
    localparam QUIC_CONN_LOOKUP_RESULT_SIZE=414
)   (
    input clk,
    input rst,
    output ready,

    input [QUIC_CONN_KEY_SIZE-1:0] key,

    input [1:0] packet_no_length,
    input [31:0] packet_no,

    input [QUIC_CONN_VALUE_SIZE-1:0] w_value,
    output [QUIC_CONN_LOOKUP_RESULT_SIZE-1:0] r_value,

    output op_complete,
    output r_value_v,
    output delete_v,

    input start_read,
    input start_write,
    input start_delete
);

    quic_conntable #(
        .NUM_ENTRIES(NUM_ENTRIES)
     ) quic_conntable (
        .clk             (clk),
        .rst             (rst),
        .ready           (ready),
        .key             (key),
        .packet_no_length(packet_no_length),
        .packet_no       (packet_no),
        .w_value         (w_value),
        .r_value         (r_value),
        .op_complete     (op_complete),
        .r_value_v       (r_value_v),
        .delete_v        (delete_v),
        .start_read      (start_read),
        .start_write     (start_write),
        .start_delete    (start_delete)
    );
endmodule
