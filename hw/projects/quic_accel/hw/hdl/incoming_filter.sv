module incoming_filter #(
    parameter C_AXIS_DATA_WIDTH=512,
    parameter C_AXIS_TUSER_WIDTH=128,
    parameter QUIC_DCID_LENGTH_BYTES=8
) 
(
    input [C_AXIS_DATA_WIDTH - 1:0]         s_axis_tdata,
    input [C_AXIS_TUSER_WIDTH-1:0]          s_axis_tuser,
    
    output is_offloadable
);
    import inter_structs::*;

    wire [15:0] tuser_length = s_axis_tuser[15:0];

    wire [$bits(udp_header)-1:0] udp_header_bits = {<<8{s_axis_tdata[$bits(udp_header)-1:0]}};
    wire udp_header header = udp_header_bits;

    wire [7:0] quic_packet_type = s_axis_tdata[$bits(udp_header)+7:$bits(udp_header)];


    // Check: Ethertype
    wire ethertype_ipv4 = header.ether.ethertype == 16'h0800;
    // Check: Is UDP packet
    wire protocol_udp = header.ipv4.protocol == 8'd17;
    // Check: Is QUIC 1-RTT packet
    wire is_quic_1rtt_packet = quic_packet_type[7:6] == 2'b01;
    // Check: Has enough payload bytes to do header unprotection.
    // NB this also ensures there is a complete AEAD tag in the payload:
    // this check means the payload may be 16 bytes OR LONGER if the packet ID
    // is shorter.
    wire is_long_enough = tuser_length >= $bits(udp_header)/8 
        + 1 // QUIC packet type
        + 4  // QUIC full length packet number
        + QUIC_DCID_LENGTH_BYTES // QUIC DCID
        + 16; // 16 byte sample for header unprotection.

    // Check: Is long enough: assuming a maximum length packet number
    // and the fixed DCID length, we need there to be 16 bytes of payload.

    assign is_offloadable = ethertype_ipv4 && protocol_udp
        && is_quic_1rtt_packet && is_long_enough;

endmodule
