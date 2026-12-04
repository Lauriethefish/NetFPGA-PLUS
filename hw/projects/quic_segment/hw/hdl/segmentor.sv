import inter_structs::*;

typedef struct packed {
    // 0 if the header was not extracted owing to the packet not starting with
    // a stream frame.
    logic is_valid;
    logic has_offset;
    logic has_len;
    logic is_last;
    logic [61:0] stream_id;
    logic [61:0] offset;
    logic [61:0] length;
} stream_frame_header_info;

// Passed as input the payload of a QUIC packet, this module extracts the
// stream frame at the start of the packet, if there is one, realigns the
// remaining data, and transmits the header sideband.
module stream_frame_parser #(
    parameter C_AXIS_DATA_WIDTH = 512,
    parameter C_AXIS_TUSER_WIDTH = 128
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
    output quic_summary_header m_axis_tuser,
    output stream_frame_header_info m_axis_stream_header,
    output m_axis_tvalid,
    input m_axis_tready,
    output m_axis_tlast
);
    reg is_new_packet;

    // RFC 9000: Stream frames have layout:
    // Type field
    // Stream ID
    // Offset
    // Length
    // Data...
    // noting that integers are all variable length which makes parsing
    // pretty annoying.

    wire [7:0] frame_type = s_axis_tdata[7:0];
    wire is_stream_frame = (frame_type & 8'hf8) == 8'h08;
    wire has_offset = frame_type[2];
    wire has_len = frame_type[1];
    wire is_last = frame_type[0];

    // For now, only segment stream frames without any data after them, i.e.
    // has_len is false.

    wire [61:0] stream_id;
    wire [61:0] stream_data_offset;
    wire [61:0] stream_data_length;

    wire [$clog2(C_AXIS_DATA_WIDTH/8)-1:0] post_stream_id_offset;
    wire [$clog2(C_AXIS_DATA_WIDTH/8)-1:0] post_offset_offset;
    wire [$clog2(C_AXIS_DATA_WIDTH/8)-1:0] post_length_offset;

    wire [$clog2(C_AXIS_DATA_WIDTH/8)-1:0] post_offset_parsed_offset;
    wire [$clog2(C_AXIS_DATA_WIDTH/8)-1:0] post_length_parsed_offset;

    assign post_offset_offset = has_offset ? post_offset_parsed_offset : post_stream_id_offset;
    assign post_length_offset = has_len ? post_length_parsed_offset : post_offset_offset;

    wire [C_AXIS_DATA_WIDTH-1:0] s_axis_tdata_payload = s_axis_tdata >> (post_length_offset*8);
    
    reg [C_AXIS_DATA_WIDTH*2-1:0] realign_buf;
    reg [7:0] realign_buf_bytes;


    // One transfer is enough to know if the first frame is a valid stream
    // frame.

    varint_parse #(
        .INPUT_WIDTH(C_AXIS_DATA_WIDTH)
    ) stream_id_parser (
        .in_data           (s_axis_tdata),
        .varint_offset     (0),
        .out_val           (stream_id),
        .post_varint_offset(post_stream_id_offset)
    );

    varint_parse #(
        .INPUT_WIDTH(C_AXIS_DATA_WIDTH)
    ) stream_data_offset_parser (
        .in_data           (s_axis_tdata),
        .varint_offset     (post_stream_id_offset),
        .out_val           (stream_data_offset),
        .post_varint_offset(post_offset_parsed_offset)
    );

    varint_parse #(
        .INPUT_WIDTH(C_AXIS_DATA_WIDTH)
    ) stream_data_len_parser (
        .in_data           (s_axis_tdata),
        .varint_offset     (post_offset_offset),
        .out_val           (stream_data_length),
        .post_varint_offset(post_length_parsed_offset)
    );




    

endmodule
