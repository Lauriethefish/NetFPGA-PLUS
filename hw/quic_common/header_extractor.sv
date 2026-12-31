`timescale 1ns / 1ps

import inter_structs::*;
import quic_conn_structs::*;

// Extracts Ether/IP/UDP/QUIC headers from the datastream.
// Only pass QUIC 1-RTT packets into this interface.
module header_extractor #(
    parameter unsigned C_AXIS_DATA_WIDTH = 512,
    parameter unsigned C_AXIS_TUSER_WIDTH = 128
) (
    input axis_aclk,
    input axis_resetn,

    input [C_AXIS_DATA_WIDTH-1:0] s_axis_tdata,
    input [C_AXIS_DATA_WIDTH/8-1:0] s_axis_tkeep,
    input [15:0] s_axis_tuser_packet_size,
    input [7:0]  s_axis_tuser_dcid_length,
    input [C_AXIS_TUSER_WIDTH-1:0] s_axis_tuser_generic,
    // 5-byte header protection mask.
    input [5*8-1:0]                s_axis_hp_mask,
    input s_axis_tvalid,
    output s_axis_tready,
    input s_axis_tlast,

    output [C_AXIS_DATA_WIDTH-1:0] m_axis_tdata,
    output [C_AXIS_DATA_WIDTH/8-1:0] m_axis_tkeep,
    output quic_early_header_parse m_axis_tuser,
    output reg [C_AXIS_TUSER_WIDTH-1:0] m_axis_tuser_generic,
    output m_axis_tvalid,
    input m_axis_tready,
    output m_axis_tlast
);
    // Maximum length of QUIC 1-RTT headers in bytes.
    localparam MAX_QUIC_HEADER_BYTES=1+20+4;
    // Maximum length of Ether+UDP+IPv4+QUIC headers in bytes.
    localparam TOTAL_HEADER_BYTES=$bits(udp_header)/8+1+20+4;

    reg is_new_packet;

    reg [5*8-1:0] hp_mask_r;
    wire [5*8-1:0] hp_mask = is_new_packet ? s_axis_hp_mask : hp_mask_r;

    wire [TOTAL_HEADER_BYTES*8-1:0] headers_buf;
    wire [7:0] headers_buf_size;


    wire [TOTAL_HEADER_BYTES*8-1:0] headers_rev = {<<8{headers_buf}};
    wire udp_header udp_header = headers_rev[TOTAL_HEADER_BYTES*8-1:TOTAL_HEADER_BYTES*8-$bits(udp_header)];
    wire ether_header ether_header = udp_header.ether;
    wire ipv4_header ipv4_header = udp_header.ipv4;

    wire [MAX_QUIC_HEADER_BYTES*8-1:0] quic_headers = 
        headers_rev[TOTAL_HEADER_BYTES*8-$bits(udp_header)-1:0];

    // 1-RTT packet layoutayload_buf_num_bytes > 0
    wire [7:0] quic_packet_type_hp = quic_headers[MAX_QUIC_HEADER_BYTES*8-1:MAX_QUIC_HEADER_BYTES*8-8];
    wire [7:0] quic_packet_type = quic_packet_type_hp ^ (hp_mask[39:32] & 8'b00011111);

    wire [1:0] quic_pn_len_masked = quic_packet_type[1:0];
    wire [2:0] quic_packet_number_length_bytes = 3'((quic_pn_len_masked & 2'b11) + 1);

    reg [7:0] dcid_length_buf;
    wire [7:0] quic_dcid_length_bytes = is_new_packet ? s_axis_tuser_dcid_length : dcid_length_buf;

    wire [MAX_QUIC_HEADER_BYTES*8-1:0] quic_headers_post_dcid = 
        quic_headers << (1 + quic_dcid_length_bytes)*8;

    wire [31:0] max_length_packet_number_hp = quic_headers_post_dcid[MAX_QUIC_HEADER_BYTES*8-1:MAX_QUIC_HEADER_BYTES*8-32];
    wire [31:0] max_length_packet_number = max_length_packet_number_hp ^ hp_mask[31:0];

    wire [31:0] quic_packet_number = quic_packet_number_length_bytes == 1 ? max_length_packet_number[31:24]
        : quic_packet_number_length_bytes == 2 ? max_length_packet_number[31:16]
        : quic_packet_number_length_bytes == 3 ? max_length_packet_number[31:8]
        : max_length_packet_number;

    wire quic_early_header_parse summary_header = '{
        udpip: '{
            src_mac: ether_header.src_addr,
            dst_mac: ether_header.dst_addr,
            src_addr: ipv4_header.src_addr,
            dst_addr: ipv4_header.dst_addr,
            src_port: udp_header.src_port,
            dst_port: udp_header.dst_port,
            dscp: ipv4_header.dscp,
            ecn: ipv4_header.ecn,
            ttl: ipv4_header.ttl,
            identification: ipv4_header.identification
        },
        quic_trunc_packet_number: quic_packet_number,
        quic_trunc_packet_number_length: quic_packet_number_length_bytes - 1,
        quic_dcid: quic_headers[MAX_QUIC_HEADER_BYTES*8-9:MAX_QUIC_HEADER_BYTES*8-(8+160)],
        quic_dcid_length: 5'(dcid_length_buf),
                    order_id: 0, // Assigned later in the pipeline
        payload_length: 16'(udp_header.length - 8
            - 1 - quic_dcid_length_bytes - quic_packet_number_length_bytes)
    };
    assign m_axis_tuser = summary_header;

    // Must be computed based upon the first transfer of the packet.
    wire [7:0] full_headers_len = 8'($bits(udp_header)/8
        + 1 + quic_dcid_length_bytes + quic_packet_number_length_bytes);

    // Check lengths as specified in the IP and UDP headers
    // Check the full length of the datagram is at least as long as the headers.
    // For sanity, make sure the header form is correct
    // NB some of these bits can't traverse the pipeline right now, shouldn't
    // be too hard to add them to the summary header.
    wire [15:0] tuser_len = s_axis_tuser_packet_size;
    wire ipv4_header_length_valid = ipv4_header.total_length == (tuser_len - $bits(ether_header)/8);
    wire udp_header_length_valid = udp_header.length == (tuser_len - $bits(ipv4_header)/8 - $bits(ether_header)/8);
    wire quic_packet_type_valid = quic_packet_type[7:2] == 8'b010000;

    wire headers_valid = ipv4_header_length_valid
        && udp_header_length_valid
        && tuser_len >= full_headers_len
        && quic_packet_type_valid;

    take_start_buf #(
        .MAX_HEADER_BYTES (TOTAL_HEADER_BYTES),
        .C_AXIS_DATA_WIDTH(C_AXIS_DATA_WIDTH)
    ) header_remover (
        .axis_aclk            (axis_aclk),
        .axis_resetn          (axis_resetn),
        .is_new_packet        (),
        .s_axis_tvalid        (s_axis_tvalid),
        .s_axis_tlast         (s_axis_tlast),
        .s_axis_tready        (s_axis_tready),
        .s_axis_tkeep         (s_axis_tkeep),
        .s_axis_tuser_len     (s_axis_tuser_packet_size),
        .s_axis_tdata         (s_axis_tdata),
        .s_axis_headers_size  (full_headers_len),
        .s_axis_headers_valid (headers_valid),
        .m_axis_tvalid        (m_axis_tvalid),
        .m_axis_tlast         (m_axis_tlast),
        .m_axis_tready        (m_axis_tready),
        .m_axis_tdata         (m_axis_tdata),
        .m_axis_tkeep         (m_axis_tkeep),
        .buffered_headers     (headers_buf),
        .buffered_headers_size(headers_buf_size)
    );

    always_ff @(posedge axis_aclk) begin
        if(!axis_resetn) begin
            is_new_packet <= 1;
            dcid_length_buf <= 0;
            hp_mask_r <= 0;
            m_axis_tuser_generic <= '0;
        end else begin
            if(is_new_packet && s_axis_tvalid && s_axis_tready) begin
                dcid_length_buf <= quic_dcid_length_bytes;
                hp_mask_r <= s_axis_hp_mask;
                m_axis_tuser_generic <= s_axis_tuser_generic;
                is_new_packet <= 0;
            end

            if(m_axis_tvalid && m_axis_tready && m_axis_tlast) begin
                is_new_packet <= 1;
            end
        end
    end
endmodule
