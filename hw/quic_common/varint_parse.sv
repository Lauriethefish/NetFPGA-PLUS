// Module for parsing QUIC variable-length integers
module varint_parse
#(
    parameter INPUT_WIDTH=512,
    localparam INPUT_WIDTH_BYTES=INPUT_WIDTH/8
)
(
    input  [INPUT_WIDTH-1:0] in_data,
    input  [$clog2(INPUT_WIDTH_BYTES)-1:0] varint_offset,
    output [62-1:0] out_val,
    output [$clog2(INPUT_WIDTH_BYTES)-1:0] post_varint_offset
);

    wire [64-1:0] offset_in_data = 64'(in_data >> varint_offset*8);
    wire [64-1:0] in_data_ordered = {<<8{offset_in_data}};
    wire[1:0] msb2 = offset_in_data[7:6];

    wire [3:0] num_bytes = 1 << msb2;

    // Cut off the 2MSB indicating the length, and shift the number
    // of bytes actually present to the correct location in the output.

    assign out_val = 62'(in_data_ordered) >> (8 - num_bytes)*8;

    assign post_varint_offset = num_bytes + varint_offset;
endmodule
