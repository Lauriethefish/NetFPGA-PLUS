import inter_structs::*;
import quic_conn_structs::*;

module quic_1rtt_header_gen
#(
    localparam unsigned MAX_QUIC_HEADERS_LEN=1+20+4
)
(
    input quic_early_header_parse tuser,
    input [5*8-1:0] hp_mask,
    output wire [MAX_QUIC_HEADERS_LEN*8-1:0] quic_1rtt_header,
    output [MAX_QUIC_HEADERS_LEN-1:0] quic_1rtt_header_keep,
    output wire [7:0] header_length
);


    wire [1:0] packet_number_length = tuser.quic_trunc_packet_number_length;
    wire [1:0] packet_number_length_hp = tuser.quic_trunc_packet_number_length ^ hp_mask[33:32];
    wire [31:0] packet_number_hp = packet_number_length == 0 ? {tuser.quic_trunc_packet_number[7:0] ^ hp_mask[31:24], 24'b0}
        : packet_number_length == 1 ? {tuser.quic_trunc_packet_number[15:0] ^ hp_mask[31:16], 16'b0}
        : packet_number_length == 2 ? {tuser.quic_trunc_packet_number[23:0] ^ hp_mask[31:8], 8'b0}
        : tuser.quic_trunc_packet_number ^ hp_mask[31:0];

    assign header_length = 2 + packet_number_length + tuser.quic_dcid_length;

    assign quic_1rtt_header_keep = (MAX_QUIC_HEADERS_LEN)'('1) 
        << (MAX_QUIC_HEADERS_LEN - header_length);

    assign quic_1rtt_header[MAX_QUIC_HEADERS_LEN*8-1:MAX_QUIC_HEADERS_LEN*8-8]
        = (8'b01000000 | 8'(packet_number_length))
        ^ (hp_mask[39:32] & 8'b00011111);

    wire [160-1:0] dcid_mask = 160'('1) << ((20 - tuser.quic_dcid_length)*8);
    wire [160-1:0] dcid_masked = dcid_mask & tuser.quic_dcid;
    wire [MAX_QUIC_HEADERS_LEN*8-8-1:0] dcid_masked_shifted =
        (MAX_QUIC_HEADERS_LEN*8-8)'(dcid_masked) << ((MAX_QUIC_HEADERS_LEN-1-20)*8);
        
    wire [7:0] packet_number_pos = MAX_QUIC_HEADERS_LEN-1-tuser.quic_dcid_length-4;

    assign quic_1rtt_header[MAX_QUIC_HEADERS_LEN*8-8-1:0] =
        dcid_masked_shifted
        | (MAX_QUIC_HEADERS_LEN*8-8)'(packet_number_hp) << (packet_number_pos*8);

endmodule
