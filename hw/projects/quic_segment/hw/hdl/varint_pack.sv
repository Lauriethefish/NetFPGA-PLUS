// Module for producing QUIC variable-length integers
module varint_pack
#(
    OUTPUT_WIDTH=512
)
(
    // Decides whether a varint will even be written.
    // If it is 0, then the varint is not written, post_output_offset is
    // driven to output_offset, and packed_varint will be 0.
    input en,
    input [61:0] value,
    input [$clog2(OUTPUT_WIDTH/8):0] output_offset,
    output [$clog2(OUTPUT_WIDTH/8):0] post_output_offset,
    output [OUTPUT_WIDTH-1:0] packed_varint
);
    wire[1:0] msb2 = value < (1'b1 << 6) ? 2'b00
        : value < (1'b1 << 14) ? 2'b01
        : value < (1'b1 << 30) ? 2'b10
        : 2'b11;

    wire [3:0] num_bytes = 1 << msb2;

    wire [63:0] ext_value = 64'(value);
    wire [63:0] varint = {<<8{(ext_value)}};
    wire [63:0] varint_shifted = varint >> (8 - num_bytes)*8;
    wire [63:0] varint_mask = (1 << (num_bytes*8)) - 1;

    
    wire [OUTPUT_WIDTH-1:0] packed_varint_mask = OUTPUT_WIDTH'(varint_mask) << (output_offset*8);
    assign post_output_offset = output_offset + (en ? num_bytes : '0);

    assign packed_varint = en ? ((OUTPUT_WIDTH'(varint_shifted | 64'(msb2 << 6)) << (output_offset*8))
        & packed_varint_mask) : '0;
endmodule
