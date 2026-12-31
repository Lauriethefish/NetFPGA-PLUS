import inter_structs::*;
import stream_frame_structs::*;
import quic_conn_structs::*;

// Passed as input the payload of a QUIC packet, this module extracts the
// stream frame at the start of the packet, if there is one, realigns the
// remaining data, and transmits the header sideband.
// This makes use of take_start_buf.
module stream_frame_parser #(
    parameter C_AXIS_DATA_WIDTH = 512,
    parameter C_AXIS_TUSER_WIDTH = 128
) (
    input axis_aclk,
    input axis_resetn,

    input [C_AXIS_DATA_WIDTH-1:0] s_axis_tdata,
    input [C_AXIS_DATA_WIDTH/8-1:0] s_axis_tkeep,
    input quic_early_header_parse s_axis_tuser,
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
    wire is_new_packet;
    quic_early_header_parse summary_header;
    assign m_axis_tuser = summary_header;

    // 3 variable-length integers, plus the frame type. See RFC9000 19.8.
    localparam MAX_STREAM_FRAME_HEADER_LEN = 8*3 + 1;

    wire [MAX_STREAM_FRAME_HEADER_LEN*8-1:0] buffered_headers;

    // RFC 9000: Stream frames have layout:
    // Type field
    // Stream ID
    // Offset
    // Length
    // Data...
    // noting that integers are all variable length which makes parsing
    // annoying.

    wire [7:0] frame_type = buffered_headers[7:0];
    wire is_stream_frame = (frame_type & 8'hf8) == 8'h8;
    wire has_offset = frame_type[2];
    wire has_len = frame_type[1];
    wire is_last = frame_type[0];

    // For now, only segment stream frames without any data after them, i.e.
    // has_len is false.

    wire [61:0] stream_id;
    wire [61:0] stream_data_offset;
    wire [61:0] stream_data_length;

    wire [$clog2(MAX_STREAM_FRAME_HEADER_LEN)-1:0] post_stream_id_offset;
    wire [$clog2(MAX_STREAM_FRAME_HEADER_LEN)-1:0] post_offset_offset;
    // This is also the size of the header.    
    wire [$clog2(MAX_STREAM_FRAME_HEADER_LEN)-1:0] post_length_offset;

    wire [$clog2(MAX_STREAM_FRAME_HEADER_LEN)-1:0] post_offset_parsed_offset;
    wire [$clog2(MAX_STREAM_FRAME_HEADER_LEN)-1:0] post_length_parsed_offset;

    wire have_enough_payload_bytes =
        post_length_offset <= s_axis_tuser.payload_length;

    wire length_matches = !has_len || ((stream_data_length + post_length_offset)
        == s_axis_tuser.payload_length);

    wire is_valid_for_segmentation = length_matches && have_enough_payload_bytes
        && is_stream_frame;

    assign post_offset_offset = has_offset ? post_offset_parsed_offset : post_stream_id_offset;
    assign post_length_offset = has_len ? post_length_parsed_offset : post_offset_offset;

    assign m_axis_stream_header = '{
        is_valid: '1, // TODO
        has_offset: has_offset,
        has_len: has_len,
        is_last: is_last,
        stream_id: stream_id,

        offset: has_offset ? stream_data_offset : 'hdeadbeef,
        length: has_len ? stream_data_length : 'hdeadbeef,
        stream_id_size: post_stream_id_offset - 1,
        stream_id_and_offset_size: post_offset_offset - 1
    };

    wire [3*64-1:0] stream_id_input = buffered_headers[MAX_STREAM_FRAME_HEADER_LEN*8-1:8];
    wire [3*64-1:0] stream_id_output;

    wire [2*64-1:0] stream_offset_input;
    wire [2*64-1:0] stream_offset_output;
    assign stream_offset_input = stream_id_output[2*64-1:0];

    wire [1*64-1:0] stream_data_len_input;
    assign stream_data_len_input = has_offset ? stream_offset_output[1*64-1:0] : stream_id_output[1*64-1:0];

    varint_parse #(
        .INPUT_WIDTH(3*64),
        .OFFSETS_WIDTH($clog2(MAX_STREAM_FRAME_HEADER_LEN))
    ) stream_id_parser (
        .in_data           (stream_id_input),
        .shifted_payload(stream_id_output),
        .varint_offset     (1), // After the frame type
        .out_val           (stream_id),
        .post_varint_offset(post_stream_id_offset)
    );

    varint_parse #(
        .INPUT_WIDTH(2*64),
        .OFFSETS_WIDTH($clog2(MAX_STREAM_FRAME_HEADER_LEN))
    ) stream_data_offset_parser (
        .in_data           (stream_offset_input),
        .shifted_payload(stream_offset_output),
        .varint_offset     (post_stream_id_offset),
        .out_val           (stream_data_offset),
        .post_varint_offset(post_offset_parsed_offset)
    );

    varint_parse #(
        .INPUT_WIDTH(1*64),
        .OFFSETS_WIDTH($clog2(MAX_STREAM_FRAME_HEADER_LEN))
    ) stream_data_len_parser (
        .in_data           (stream_data_len_input),
        .shifted_payload(),
        .varint_offset     (post_offset_offset),
        .out_val           (stream_data_length),
        .post_varint_offset(post_length_parsed_offset)
    );

    take_start_buf #(
        .MAX_HEADER_BYTES (MAX_STREAM_FRAME_HEADER_LEN),
        .C_AXIS_DATA_WIDTH(C_AXIS_DATA_WIDTH)
    ) take_start_buf (
        .axis_aclk            (axis_aclk),
        .axis_resetn          (axis_resetn),
        .is_new_packet        (is_new_packet),
        .s_axis_tvalid        (s_axis_tvalid),
        .s_axis_tlast         (s_axis_tlast),
        .s_axis_tready        (s_axis_tready),
        .s_axis_tkeep         (s_axis_tkeep),
        .s_axis_tdata         (s_axis_tdata),
        .s_axis_headers_size  (8'(post_length_offset)),
        .s_axis_tuser_len     (s_axis_tuser.payload_length),
        .s_axis_headers_valid (is_valid_for_segmentation),
        .m_axis_tvalid        (m_axis_tvalid),
        .m_axis_tlast         (m_axis_tlast),
        .m_axis_tready        (m_axis_tready),
        .m_axis_tdata         (m_axis_tdata),
        .m_axis_tkeep         (m_axis_tkeep),
        .buffered_headers     (buffered_headers),
        .buffered_headers_size()
    );

    always_ff @(posedge axis_aclk) begin
        if(!axis_resetn) begin
           summary_header <= '0; 
        end else begin
            if(s_axis_tvalid && s_axis_tready && is_new_packet) begin
                summary_header <= s_axis_tuser;
            end
        end
    end
endmodule
