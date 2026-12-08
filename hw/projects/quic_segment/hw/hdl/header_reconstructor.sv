import inter_structs::*;

module header_reconstructor #(
    parameter unsigned C_AXIS_DATA_WIDTH = 512,
    parameter unsigned C_AXIS_TUSER_WIDTH = 128
) (
    input axis_aclk,
    input axis_resetn,

    input [C_AXIS_DATA_WIDTH-1:0] s_axis_tdata,
    input [C_AXIS_DATA_WIDTH/8-1:0] s_axis_tkeep,
    input quic_summary_header s_axis_tuser,
    input s_axis_tvalid,
    output s_axis_tready,
    input s_axis_tlast,

    output [C_AXIS_DATA_WIDTH-1:0] m_axis_tdata,
    output [C_AXIS_DATA_WIDTH/8-1:0] m_axis_tkeep,
    // Includes only the field:
    // [15:0]: packet size
    output [C_AXIS_TUSER_WIDTH-1:0] m_axis_tuser,
    output m_axis_tvalid,
    input m_axis_tready,
    output m_axis_tlast
);
    // TODO: Find a nice way to share these constants.

    // Maximum length of QUIC 1-RTT headers in bytes.
    localparam MAX_QUIC_HEADER_BYTES=1+20+4;
    // Maximum length of Ether+UDP+IPv4+QUIC headers in bytes.
    localparam TOTAL_HEADER_BYTES=$bits(udp_header)/8+1+20+4;

    wire is_transfer_with_header;

    wire [7:0] full_headers_length;
    wire [1:0] packet_number_length = 
        s_axis_tuser.quic_packet_number < (9'h100) ? 0 : 
        s_axis_tuser.quic_packet_number < (17'h10000) ? 1 :
        s_axis_tuser.quic_packet_number < (25'h1000000) ? 2 : 3;

    assign full_headers_length = 8'($bits(udp_header)/8 
        + 1 
        + s_axis_tuser.quic_dcid_length
        + (packet_number_length + 1));

    wire udp_header udp_header_reconstr = '{
        ether: '{
            dst_addr: s_axis_tuser.dst_mac,
            src_addr: s_axis_tuser.src_mac,
            ethertype: 16'h0800
        },
        ipv4: '{
            version: 4,
            ihl: 5,
            dscp: s_axis_tuser.dscp,
            ecn: s_axis_tuser.ecn,
            total_length: s_axis_tuser.payload_length + full_headers_length - $bits(ether_header)/8,
            identification: s_axis_tuser.identification,
            flags: 0,
            frag_offset: 0,
            ttl: s_axis_tuser.ttl,
            protocol: 8'h11,
            header_checksum: 0, // Calculate later
            src_addr: s_axis_tuser.src_addr,
            dst_addr: s_axis_tuser.dst_addr
        },
        src_port: s_axis_tuser.src_port,
        dst_port: s_axis_tuser.dst_port,
        length: s_axis_tuser.payload_length + full_headers_length - $bits(ether_header)/8 - $bits(ipv4_header)/8,
        checksum: 0
    };

    wire [$bits(udp_header)-1:0] reordered_udp_header = {<<8{udp_header_reconstr}};

    wire [TOTAL_HEADER_BYTES*8-1:0] full_headers;

    assign full_headers[$bits(udp_header)-1:0] = reordered_udp_header;

    assign full_headers[$bits(udp_header)+7:$bits(udp_header)] = 8'h40 | 8'(packet_number_length);

    // Produce the DCID and packet number combination in the buffer

    // Put the DCID back into the AXI byte order
    wire [160-1:0] dcid_reodrered = {<<8{s_axis_tuser.quic_dcid}};
    wire [160-1:0] dcid_mask = (1 << (s_axis_tuser.quic_dcid_length*8)) - 1;

    wire [31:0] packet_no_reordered = {<<8{s_axis_tuser.quic_packet_number}};
    wire [31:0] packet_no_aligned = packet_no_reordered >> (3 - packet_number_length)*8;

    localparam DCID_PACKETNUM_SIZE = 160 + 32;
    wire [DCID_PACKETNUM_SIZE-1:0] dcid_and_packet_num = DCID_PACKETNUM_SIZE'(dcid_reodrered & dcid_mask)
        | (DCID_PACKETNUM_SIZE'(packet_no_aligned) << (s_axis_tuser.quic_dcid_length*8));

    assign full_headers[TOTAL_HEADER_BYTES*8-1:$bits(udp_header)+8] = dcid_and_packet_num;

    reg [15:0] total_length_buf;
    wire [15:0] total_length = is_transfer_with_header ? (s_axis_tuser.payload_length + full_headers_length)
        : total_length_buf;

    always_ff @(posedge axis_aclk) begin
        if(!axis_resetn) begin
            total_length_buf <= '0;
        end else begin
            if(s_axis_tvalid && is_transfer_with_header) begin
                total_length_buf <= total_length;
            end
        end
    end

    assign m_axis_tuser = total_length;

    // After the UDP header, which has a fixed length, comes the QUIC header,
    // which may vary in length.


    add_start_buf #(
        .MAX_HEADER_BYTES (TOTAL_HEADER_BYTES),
        .C_AXIS_DATA_WIDTH(C_AXIS_DATA_WIDTH),
        .C_AXIS_USER_WIDTH(C_AXIS_TUSER_WIDTH)
     ) add_start_buf (
        .axis_aclk                  (axis_aclk),
        .axis_resetn                (axis_resetn),
        .is_transfer_with_header    (is_transfer_with_header),
        .s_axis_tvalid              (s_axis_tvalid),
        .s_axis_tlast               (s_axis_tlast),
        .s_axis_tready              (s_axis_tready),
        .s_axis_tkeep               (s_axis_tkeep),
        .s_axis_tdata               (s_axis_tdata),
        .s_axis_headers_to_add      (full_headers),
        .s_axis_headers_to_add_bytes(full_headers_length),
        .m_axis_tvalid              (m_axis_tvalid),
        .m_axis_tlast               (m_axis_tlast),
        .m_axis_tready              (m_axis_tready),
        .m_axis_tdata               (m_axis_tdata),
        .m_axis_tkeep               (m_axis_tkeep)
    );
endmodule
