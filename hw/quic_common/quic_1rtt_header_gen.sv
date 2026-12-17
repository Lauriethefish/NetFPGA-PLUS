import inter_structs::*;

module quic_1rtt_header_gen
#(
    localparam unsigned MAX_QUIC_HEADERS_LEN=1+20+4
)
(
    input quic_summary_header tuser,
    output wire [MAX_QUIC_HEADERS_LEN*8-1:0] quic_1rtt_header,
    output [MAX_QUIC_HEADERS_LEN-1:0] quic_1rtt_header_keep,
    output wire [7:0] header_length
    );


    wire [1:0] packet_number_length =
        tuser.quic_packet_number <= 8'hff ? 0 :
        tuser.quic_packet_number <= 16'hffff ? 1 :
        tuser.quic_packet_number <= 24'hffffff ? 2 : 3;
    assign header_length = 2 + packet_number_length + tuser.quic_dcid_length;

    assign quic_1rtt_header_keep = (MAX_QUIC_HEADERS_LEN)'('1) 
        << (MAX_QUIC_HEADERS_LEN - header_length);

    assign quic_1rtt_header[MAX_QUIC_HEADERS_LEN*8-1:MAX_QUIC_HEADERS_LEN*8-8]
        = 8'b01000000 | 8'(packet_number_length);

    wire [160-1:0] dcid_mask = 160'('1) << ((20 - tuser.quic_dcid_length)*8);
    wire [160-1:0] dcid_masked = dcid_mask & tuser.quic_dcid;
    wire [MAX_QUIC_HEADERS_LEN*8-8-1:0] dcid_masked_shifted =
        (MAX_QUIC_HEADERS_LEN*8-8)'(dcid_masked) << ((MAX_QUIC_HEADERS_LEN-1-20)*8);

    wire [7:0] packet_number_pos = MAX_QUIC_HEADERS_LEN-1-tuser.quic_dcid_length-(packet_number_length+1);

    assign quic_1rtt_header[MAX_QUIC_HEADERS_LEN*8-8-1:0] =
        dcid_masked_shifted
        | (MAX_QUIC_HEADERS_LEN*8-8)'(tuser.quic_packet_number) << (packet_number_pos*8);

endmodule
