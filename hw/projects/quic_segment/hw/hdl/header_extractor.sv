`timescale 1ns / 1ps

import inter_structs::*;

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
    // Includes:
    // [15:0]: packet size
    // [23:16]: destination connection ID length
    input [C_AXIS_TUSER_WIDTH-1:0] s_axis_tuser,
    input s_axis_tvalid,
    output s_axis_tready,
    input s_axis_tlast,

    output [C_AXIS_DATA_WIDTH-1:0] m_axis_tdata,
    output [C_AXIS_DATA_WIDTH/8-1:0] m_axis_tkeep,
    output quic_summary_header m_axis_tuser,
    output m_axis_tvalid,
    input m_axis_tready,
    output m_axis_tlast,

    // Anything that's not a 1-RTT QUIC packet will be sent down this bypass
    // path instead.
    output [C_AXIS_DATA_WIDTH-1:0]   m_axis_bypass_tdata,
    output [C_AXIS_DATA_WIDTH/8-1:0] m_axis_bypass_tkeep,
    output [C_AXIS_TUSER_WIDTH-1:0]  m_axis_bypass_tuser,
    output                           m_axis_bypass_tvalid,
    input                            m_axis_bypass_tready,
    output                           m_axis_bypass_tlast
);
    // Maximum length of QUIC 1-RTT headers in bytes.
    localparam MAX_QUIC_HEADER_BYTES=1+20+4;
    // Maximum length of Ether+UDP+IPv4+QUIC headers in bytes.
    localparam TOTAL_HEADER_BYTES=$bits(udp_header)/8+1+20+4;
    
    wire [7:0] s_axis_tkeep_bytes = $countones(s_axis_tkeep);
    wire [C_AXIS_DATA_WIDTH:0] s_axis_tkeep_extended;
    for(genvar i = 0; i < C_AXIS_DATA_WIDTH/8; i++) begin : extend_input_tkeep
        assign s_axis_tkeep_extended[i*8+7:i*8] = {8{s_axis_tkeep[i]}};
    end
    wire [C_AXIS_DATA_WIDTH-1:0] s_axis_tdata_filtered =
        s_axis_tdata & s_axis_tkeep_extended;

    reg is_new_packet;
    reg sent_headers;

    // Whether the current packet is being redirected down the bypass path.
    reg bypass_enable;

    reg [TOTAL_HEADER_BYTES*8-1:0] headers_buf;
    reg [7:0] headers_buf_num_bytes;
    reg got_any_header_transfer;

    reg [C_AXIS_DATA_WIDTH*2-1:0] payload_buf;
    reg [7:0] payload_buf_num_bytes;
    wire shift_out_payload = m_axis_tready && m_axis_tvalid;
    wire shift_in_payload = s_axis_tready && s_axis_tvalid && !bypass_enable;

    assign m_axis_tdata = payload_buf[C_AXIS_DATA_WIDTH-1:0];
    assign m_axis_tkeep = (1 << (payload_buf_num_bytes > C_AXIS_DATA_WIDTH/8 ?
        C_AXIS_DATA_WIDTH/8 : payload_buf_num_bytes)) - 1;

    assign m_axis_tvalid = (payload_buf_num_bytes >= C_AXIS_DATA_WIDTH/8
        || m_axis_tlast) && !bypass_enable;
    // Once have received the final input transfer, and there's only 1 full
    // transfer to send, then this is the last transfer.
    assign m_axis_tlast = (payload_buf_num_bytes <= C_AXIS_DATA_WIDTH/8)
        && is_new_packet && got_any_header_transfer;

    assign s_axis_tready = is_new_packet ? m_axis_tlast :
        m_axis_tready || (payload_buf_num_bytes <= C_AXIS_DATA_WIDTH/8);
    
    wire [TOTAL_HEADER_BYTES*8-1:0] headers_rev = {<<8{headers_buf}};
    wire udp_header udp_header = headers_rev[TOTAL_HEADER_BYTES*8-1:TOTAL_HEADER_BYTES*8-$bits(udp_header)];
    wire ether_header ether_header = udp_header.ether;
    wire ipv4_header ipv4_header = udp_header.ipv4;

    wire [MAX_QUIC_HEADER_BYTES*8-1:0] quic_headers = 
        headers_rev[TOTAL_HEADER_BYTES*8-$bits(udp_header)-1:0];

    // 1-RTT packet layoutayload_buf_num_bytes > 0
    wire [7:0] quic_packet_type = quic_headers[MAX_QUIC_HEADER_BYTES*8-1:MAX_QUIC_HEADER_BYTES*8-8];
    wire [2:0] quic_packet_number_length_bytes = 3'((quic_packet_type & 2'b11) + 1);
    reg [7:0] dcid_length_buf;
    wire [7:0] quic_dcid_length_bytes = is_new_packet ? s_axis_tuser[23:16] : dcid_length_buf;

    wire [MAX_QUIC_HEADER_BYTES*8-1:0] quic_headers_post_dcid = 
        quic_headers << (1 + quic_dcid_length_bytes)*8;

    wire [31:0] max_length_packet_number = quic_headers_post_dcid[MAX_QUIC_HEADER_BYTES*8-1:MAX_QUIC_HEADER_BYTES*8-32];
    wire [31:0] quic_packet_number = quic_packet_number_length_bytes == 1 ? max_length_packet_number[7:0]
        : quic_packet_number_length_bytes == 2 ? max_length_packet_number[15:0]
        : quic_packet_number_length_bytes == 3 ? max_length_packet_number[23:0]
        : max_length_packet_number;

    wire [7:0] full_headers_len = 8'($bits(udp_header)/8
        + 1 + quic_dcid_length_bytes + max_length_packet_number);

    wire quic_summary_header summary_header = '{
        src_mac: ether_header.src_addr,
        dst_mac: ether_header.dst_addr,
        src_addr: ipv4_header.src_addr,
        dst_addr: ipv4_header.dst_addr,
        src_port: udp_header.src_port,
        dst_port: udp_header.dst_port,
        dscp: ipv4_header.dscp,
        ecn: ipv4_header.ecn,
        ttl: ipv4_header.ttl,
        payload_length: 16'(udp_header.length - $bits(udp_header)/8 
            - 1 - quic_dcid_length_bytes - quic_packet_number_length_bytes),
        order_id: 0 // Assigned later in the pipeline
    };
    assign m_axis_tuser = sent_headers ? '0 : summary_header;

    wire packet_invalid = (is_new_packet && got_any_header_transfer &&
        headers_buf_num_bytes < full_headers_len)
        || (got_any_header_transfer && quic_packet_type[7]);

    wire bypass_fifo_empty;
    assign m_axis_bypass_tvalid = !bypass_fifo_empty && bypass_enable;

    xpm_fifo_sync # (
       .FIFO_WRITE_DEPTH    (2), // Enough for the headers to be buffered
       .WRITE_DATA_WIDTH    (C_AXIS_DATA_WIDTH+C_AXIS_DATA_WIDTH/8+C_AXIS_TUSER_WIDTH+1),
       .PROG_FULL_THRESH    (2),
       .READ_MODE           ("FWFT"),
       .FIFO_READ_LATENCY   (0),
       .READ_DATA_WIDTH     (C_AXIS_DATA_WIDTH+C_AXIS_DATA_WIDTH/8+C_AXIS_TUSER_WIDTH+1)
    ) bypass_fifo (
       .sleep            (1'b0),
       .rst              (!axis_resetn),
       .wr_clk           (axis_aclk),
        // Write into the bypass if we haven't got the full header yet,
        // or if the payload is being routed around this IP.
       .wr_en            (s_axis_tready && s_axis_tvalid && (bypass_enable || !got_any_header_transfer || 
            (headers_buf_num_bytes < full_headers_len))),
       .din              ({s_axis_tdata, s_axis_tkeep, s_axis_tuser, s_axis_tlast}),
       .full             (),
       .prog_full        (),
       .wr_data_count    (),
       .overflow         (),
       .wr_rst_busy      (),
       .rd_en            (m_axis_bypass_tvalid && m_axis_bypass_tready),
       .dout             ({m_axis_bypass_tdata, m_axis_bypass_tkeep, m_axis_bypass_tuser, m_axis_bypass_tlast}),
       .data_valid       (),
       .empty            (bypass_fifo_empty),
       .prog_empty       (),
       .rd_data_count    (),
       .underflow        (),
       .rd_rst_busy      (),
       .injectsbiterr    (1'b0),
       .injectdbiterr    (1'b0),
       .sbiterr          (),
       .dbiterr          (),
       .almost_empty     (),
       .almost_full      (),
       .wr_ack           ()
    );

    always_ff @(posedge axis_aclk) begin
        // Hard reset when AXI reset found, or when an invalid packet
        // has completed its bypass of the system.
        if(!axis_resetn || (bypass_enable && bypass_fifo_empty)) begin
            is_new_packet <= '1;
            headers_buf <= '0;
            headers_buf_num_bytes <= '0;
            payload_buf <= '0;
            payload_buf_num_bytes <= '0;
            dcid_length_buf <= '0;
            sent_headers <= '0;
            bypass_enable <= '0;
            got_any_header_transfer <= '0;
        end else begin
            if(s_axis_tready && s_axis_tvalid) begin
                if(headers_buf_num_bytes < full_headers_len) begin
                    dcid_length_buf <= quic_dcid_length_bytes;
                    got_any_header_transfer <= '1;

                    // Buffer next transfer of headers
                    if(headers_buf_num_bytes > 0) begin
                        headers_buf <= headers_buf | s_axis_tdata_filtered << C_AXIS_DATA_WIDTH;
                    end else begin
                        headers_buf <= s_axis_tdata_filtered;
                    end
                    headers_buf_num_bytes <= headers_buf_num_bytes + s_axis_tkeep_bytes;

                    // If have excess data, put it in the payload buffer
                    if(headers_buf_num_bytes + s_axis_tkeep_bytes > full_headers_len) begin
                        payload_buf <= s_axis_tdata_filtered >> (headers_buf_num_bytes + s_axis_tkeep_bytes - full_headers_len)*8;
                        payload_buf_num_bytes <= headers_buf_num_bytes + s_axis_tkeep_bytes - full_headers_len;
                    end
                end
                is_new_packet <= s_axis_tlast;
            end
            

            // Insufficient header data supplied: this packet is not valid
            if(packet_invalid) begin
                bypass_enable <= '1;
            end

            if(headers_buf_num_bytes >= full_headers_len) begin
                payload_buf <= (payload_buf |
                (shift_in_payload ? (s_axis_tdata_filtered << payload_buf_num_bytes*8) : 0))
                >> shift_out_payload*C_AXIS_DATA_WIDTH;

                payload_buf_num_bytes <= 8'(payload_buf_num_bytes
                    + shift_in_payload*(s_axis_tkeep_bytes)
                    - shift_out_payload*(C_AXIS_DATA_WIDTH/8));

                if(shift_out_payload) begin
                    sent_headers <= '1;
                end
            end
        end
    end
endmodule
