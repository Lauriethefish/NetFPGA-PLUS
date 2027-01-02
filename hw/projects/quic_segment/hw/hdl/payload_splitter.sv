import quic_conn_structs::*;
import inter_structs::*;
import stream_frame_structs::stream_frame_header_info;

module payload_splitter #(
    parameter unsigned C_AXIS_DATA_WIDTH = 512,
    parameter unsigned C_AXIS_TUSER_WIDTH = 128
) (
    input axis_aclk,
    input axis_resetn,

    input [C_AXIS_DATA_WIDTH-1:0] s_axis_tdata,
    input [C_AXIS_DATA_WIDTH/8-1:0] s_axis_tkeep,
    input quic_early_header_parse s_axis_tuser,
    input stream_frame_header_info s_axis_stream_header,
    input s_axis_tvalid,
    output s_axis_tready,
    input s_axis_tlast,

    output [C_AXIS_DATA_WIDTH-1:0] m_axis_tdata,
    output [C_AXIS_DATA_WIDTH/8-1:0] m_axis_tkeep,
    output quic_early_header_parse m_axis_tuser,
    output stream_frame_header_info m_axis_stream_header,
    output m_axis_tvalid,
    input m_axis_tready,
    output m_axis_tlast
);
    wire [7:0] s_axis_tkeep_bytes = $countones(s_axis_tkeep);
    wire [C_AXIS_DATA_WIDTH-1:0] s_axis_tkeep_extended;
    for(genvar i = 0; i < C_AXIS_DATA_WIDTH/8; i++) begin : extend_input_tkeep
        assign s_axis_tkeep_extended[i*8+7:i*8] = {8{s_axis_tkeep[i]}};
    end
    wire [C_AXIS_DATA_WIDTH-1:0] s_axis_tdata_filtered =
        s_axis_tdata & s_axis_tkeep_extended;

    reg ready_for_input_packet;
    reg is_new_input_packet;

    stream_frame_header_info stream_header_reg;
    quic_early_header_parse quic_header_reg;
    reg [15:0] payload_bytes_left_to_send;
    reg sent_all_payload_bytes; // true if the above is 0.
    
    wire [15:0] first_payload_bytes_left_to_send = 16'(s_axis_stream_header.has_len
                        ? s_axis_stream_header.length : (s_axis_tuser.payload_length - s_axis_stream_header.stream_id_and_offset_size - 1));
    reg [15:0] payload_bytes_sent;
    reg [31:0] segment_no;

    localparam unsigned BUFFER_SIZE = C_AXIS_DATA_WIDTH*2;
    localparam unsigned MTU = 1500;

    function logic [4:0] compute_streamoffset_len(logic [61:0] offset);
        return offset == 0 ? 0 : // Do not store 0 stream offsets
            offset < (1 << (8*1-2)) ? 1 :
            offset < (1 << (8*2-2)) ? 2 :
            offset < (1 << (8*4-2)) ? 4 : 8;
    endfunction

    // Compute length of 1-RTT and stream header.
    reg [61:0] stream_offset;
    reg [4:0] stream_offset_length;

    wire [61:0] initial_offset = s_axis_stream_header.has_offset ? s_axis_stream_header.offset : 0;
    wire [4:0] initial_offset_length = compute_streamoffset_len(initial_offset);
    wire [31:0] segment_packet_no = quic_header_reg.quic_trunc_packet_number + segment_no;


    // Do not store the length of each segment: the generated segments will
    // just extend to the end of the datagram.
    // Compute the maximum payload for each segment but not including the length
    // of the offset field. This is the only length in each stream header that varies.

    wire [7:0] segment_stream_header_length_no_offset = s_axis_stream_header.stream_id_size
        + 1;

    wire [2:0] segment_packet_number_len = 3'(s_axis_tuser.quic_trunc_packet_number_length) + 1;

    wire [7:0] quic_headers_len_no_offset = 
        s_axis_tuser.quic_dcid_length + segment_packet_number_len + 1 // 1-RTT fields
        + segment_stream_header_length_no_offset;

    wire [15:0] initial_max_segment_payload_bytes_no_offset = 16'(MTU - quic_headers_len_no_offset - 16 - $bits(udp_header)/8);

    wire [15:0] first_segment_max_segment_payload_bytes = initial_max_segment_payload_bytes_no_offset - initial_offset_length;

    reg [15:0] max_segment_payload_bytes;
    reg [15:0] max_segment_payload_bytes_no_offset;

    reg [15:0] segment_payload_bytes;
    wire is_last_segment = payload_bytes_left_to_send <= max_segment_payload_bytes;
    wire [15:0] next_max_segment_payload_bytes = max_segment_payload_bytes_no_offset - compute_streamoffset_len(stream_offset + segment_payload_bytes);
    wire [15:0] next_payload_bytes_left_to_send = payload_bytes_left_to_send - segment_payload_bytes;


    wire stream_frame_header_info segment_stream_header = '{
        is_valid: '1,
        // Never store 0 offset
        has_offset: stream_offset > 0,
        // Never store length: assume frame goes to the end of the datagram.
        has_len: 0,
        is_last: is_last_segment && stream_header_reg.is_last,
        stream_id: stream_header_reg.stream_id,
        offset: stream_offset,
        length: segment_payload_bytes,
        stream_id_and_offset_size: '0,
        stream_id_size: '0
    };

    wire quic_early_header_parse segment_quic_header = '{
        udpip: quic_header_reg.udpip,
        payload_length: segment_payload_bytes + stream_header_reg.stream_id_size
            + 1 + stream_offset_length,
        order_id: quic_header_reg.order_id,
        quic_dcid: quic_header_reg.quic_dcid,
        quic_dcid_length: quic_header_reg.quic_dcid_length,
        quic_trunc_packet_number: segment_packet_no,
        quic_trunc_packet_number_length: quic_header_reg.quic_trunc_packet_number_length
    };
    assign m_axis_tuser = segment_quic_header;
    assign m_axis_stream_header = segment_stream_header;

    reg [BUFFER_SIZE-1:0] payload_buf;
    reg [7:0] payload_buf_size;
    reg [15:0] bytes_sent_in_segment;
    reg [15:0] bytes_sendable;

    wire [15:0] first_segment_payload_bytes = first_payload_bytes_left_to_send <= first_segment_max_segment_payload_bytes ? first_payload_bytes_left_to_send : first_segment_max_segment_payload_bytes;
    wire [15:0] next_segment_payload_bytes = next_payload_bytes_left_to_send <= next_max_segment_payload_bytes ? next_payload_bytes_left_to_send : next_max_segment_payload_bytes;

    assign m_axis_tdata = payload_buf[C_AXIS_DATA_WIDTH-1:0];

    assign s_axis_tready = (!is_new_input_packet || ready_for_input_packet)
        && (m_axis_tready || payload_buf_size <= C_AXIS_DATA_WIDTH/8)
        // Prevent in-transfer while making the last out-transfer
        && !(m_axis_tready && m_axis_tlast && m_axis_tvalid);

    wire insert_into_output_buf = s_axis_tvalid && s_axis_tready;
    wire take_from_output_buf = m_axis_tvalid && m_axis_tready;
    assign m_axis_tvalid = (payload_buf_size >= C_AXIS_DATA_WIDTH/8) || (m_axis_tlast && (payload_buf_size >= bytes_sendable) && payload_buf_size > 0);

    // m_axis_tlast and m_axis_tvalid_bytes are where the actual segmentation
    // occur.

    wire [7:0] payload_buf_size_after_take = payload_buf_size - take_from_output_buf*(C_AXIS_DATA_WIDTH/8);

    // This is the last transfer in the segment if we can send at most one more transfer of
    // data, or if we have had all the input data and we're about to empty the
    // buffer.
    // TODO: Arguably, second condition should not be necessary, assuming the length of the payload is correct.
    assign m_axis_tlast = bytes_sendable <= C_AXIS_DATA_WIDTH/8
        || (is_last_segment && (payload_buf_size <= C_AXIS_DATA_WIDTH/8) && is_new_input_packet);
    wire [7:0] m_axis_tvalid_bytes = m_axis_tlast ? bytes_sendable : C_AXIS_DATA_WIDTH/8;
    assign m_axis_tkeep = (1 << m_axis_tvalid_bytes) - 1;


    // Buffer incoming data, and shift it out into MTU sized packets.
    // We can afford a couple of bubbles (tready == 0) for each packet but need
    // to average 1 cycle per transfer.

    // Plan is that during a packet we shift out complete blocks of data each
    // cycle and accept new data.
    // At the end of a packet, a partial block of data payload_bytes_sentneeds to be shifted out.
    // If this is the case, we do NOT allow input data as then the input data
    // needs an extra variable shift which can introduce too much delay.
    
    always_ff @(posedge axis_aclk) begin
        if(!axis_resetn) begin
            payload_buf <= '0;
            payload_buf_size <= '0;
            is_new_input_packet <= '1;
            ready_for_input_packet <= '1;
            bytes_sent_in_segment <= '0;
            payload_bytes_left_to_send <= '0;
            payload_bytes_sent <= '0;
            stream_header_reg <= '0;
            stream_offset_length <= '0;
            stream_offset <= '0;
            segment_no <= '0;
            quic_header_reg <= '0;
            max_segment_payload_bytes <= '0;
            max_segment_payload_bytes_no_offset <= '0;
            segment_payload_bytes <= '0;
            bytes_sendable <= 0;
            sent_all_payload_bytes <= '0;
        end else begin
            if(s_axis_tvalid && s_axis_tready) begin
                is_new_input_packet <= s_axis_tlast;

                if(ready_for_input_packet) begin
                    quic_header_reg <= s_axis_tuser;
                    stream_header_reg <= s_axis_stream_header;
                    payload_bytes_left_to_send <= first_payload_bytes_left_to_send;
                    sent_all_payload_bytes <= first_payload_bytes_left_to_send == 0;
                    payload_bytes_sent <= '0;
                    segment_no <= '0;
                    max_segment_payload_bytes <= first_segment_max_segment_payload_bytes;
                    max_segment_payload_bytes_no_offset <= initial_max_segment_payload_bytes_no_offset;
                    segment_payload_bytes <= first_segment_payload_bytes;
                    bytes_sendable <= first_segment_payload_bytes;
                    stream_offset <= initial_offset;
                    stream_offset_length = initial_offset_length;

                    
                    ready_for_input_packet <= '0;
                end
            end

            // Detect the last transfer of the last segment occuring
            // Alternatively, for 0-length packets, permit reset if we have
            // got the headers (so we're not reading the first transfer)
            // and there's nothing left to send.
            if((is_last_segment && m_axis_tvalid && m_axis_tready
            && m_axis_tlast)
            || (is_last_segment && !ready_for_input_packet &&
                sent_all_payload_bytes)) begin
                payload_buf <= '0;
                ready_for_input_packet <= '1;
            end

            // No input transfer when making last output transfer.
            if(m_axis_tlast && m_axis_tvalid && m_axis_tready) begin
                payload_buf <= payload_buf >> m_axis_tvalid_bytes*8;
                payload_buf_size <= payload_buf_size - m_axis_tvalid_bytes;
                stream_offset <= stream_offset + segment_payload_bytes;
                stream_offset_length <= compute_streamoffset_len(stream_offset + segment_payload_bytes);
                max_segment_payload_bytes <= next_max_segment_payload_bytes;
                bytes_sendable <= next_segment_payload_bytes;
                segment_payload_bytes <= next_segment_payload_bytes;
                
                bytes_sent_in_segment <= '0;
                segment_no <= segment_no + 1;
                payload_bytes_left_to_send <= next_payload_bytes_left_to_send;
                sent_all_payload_bytes <= next_payload_bytes_left_to_send == 0;
                payload_bytes_sent <= payload_bytes_sent + segment_payload_bytes;
            end else begin
                payload_buf <= (payload_buf >> (take_from_output_buf ? C_AXIS_DATA_WIDTH : 0))
                    | (insert_into_output_buf ? (s_axis_tdata_filtered << payload_buf_size_after_take*8) : 0);

                payload_buf_size <= payload_buf_size_after_take + insert_into_output_buf*s_axis_tkeep_bytes;
                bytes_sent_in_segment <= bytes_sent_in_segment + take_from_output_buf*(C_AXIS_DATA_WIDTH/8);

                if(!(s_axis_tvalid && s_axis_tready && ready_for_input_packet) && m_axis_tvalid && m_axis_tready) begin
                    bytes_sendable <= bytes_sendable - m_axis_tvalid_bytes;                    
                end
            end
        end
    end
endmodule
