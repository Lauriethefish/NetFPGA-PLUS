// Module for parsing QUIC variable-length integers
module varint_pack
#(
    OUTPUT_WIDTH=512
)
(
    input [61:0] value,
    input [$clog2(OUTPUT_WIDTH/8)-1:0] output_offset,
    output [OUTPUT_WIDTH-1:0] packed_varint,
    output [OUTPUT_WIDTH-1:0] packed_varint_mask
);
    wire[1:0] msb2 = value < (1 << 6) ? 2'b00
        : value < (1 << 14) ? 2'b01
        : value < (1 << 30) ? 2'b10
        : 2'b11;

    wire [3:0] num_bytes = 1 << msb2;

    wire [63:0] varint = {<<8{64'(value)}};
    wire [63:0] varint_shifted = varint >> (8 - num_bytes)*8;
    wire [63:0] varint_mask = (1 << num_bytes*8) - 1;

    assign packed_varint = (varint_shifted | 64'(msb2 << 6)) << output_offset*8;
    assign packed_varint_mask = varint_mask << output_offset*8;
endmodule
