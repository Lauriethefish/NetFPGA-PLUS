// Module for parsing QUIC variable-length integers
module varint_parse
#(
    parameter INPUT_WIDTH=512,
    parameter OFFSETS_WIDTH=5
)
(
    input  [INPUT_WIDTH-1:0] in_data,
    output [INPUT_WIDTH-1:0] shifted_payload,
    input  [OFFSETS_WIDTH-1:0] varint_offset,
    output [62-1:0] out_val,
    output [OFFSETS_WIDTH-1:0] post_varint_offset
);

    // Instead of doing variable shift, provide shifted output.
    wire [64-1:0] in_data_limited = in_data[63:0];
    wire [64-1:0] in_data_ordered = {<<8{in_data_limited}};
    wire[1:0] msb2 = in_data[7:6];

    wire [3:0] num_bytes = 1 << msb2;

    // Shift output in one of 4 possible ways depending on the varint size.
    assign shifted_payload = msb2 == 2'b00 ? in_data >> 8 :
        msb2 == 2'b01 ? in_data >> 16 :
        msb2 == 2'b10 ? in_data >> 32 : in_data >> 64;

    // Cut off the 2MSB indicating the length, and shift the number
    // of bytes actually present to the correct location in the output.

    assign out_val = 62'(in_data_ordered) >> (8 - num_bytes)*8;
    assign post_varint_offset = num_bytes + varint_offset;
endmodule
