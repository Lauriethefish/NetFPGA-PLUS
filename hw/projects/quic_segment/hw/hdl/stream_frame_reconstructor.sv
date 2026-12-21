import inter_structs::*;
import stream_frame_structs::stream_frame_header_info;
import quic_conn_structs::*;

module stream_frame_reconstructor #(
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
    output m_axis_tvalid,
    input m_axis_tready,
    output m_axis_tlast
);
    wire is_transfer_with_header;

    quic_early_header_parse summary_header;
    assign m_axis_tuser = is_transfer_with_header ? s_axis_tuser : summary_header;

    // TODO: Find a way to share this with the parser. Can we export
    // constants in a module or shared package?
    localparam MAX_STREAM_FRAME_HEADER_LEN = 8*3 + 1;

    wire [MAX_STREAM_FRAME_HEADER_LEN*8-1:0] header;

    wire [$clog2(MAX_STREAM_FRAME_HEADER_LEN):0] post_stream_id_offset;
    wire [$clog2(MAX_STREAM_FRAME_HEADER_LEN):0] post_stream_offset_offset;
    wire [$clog2(MAX_STREAM_FRAME_HEADER_LEN):0] post_stream_length_offset;

    wire [MAX_STREAM_FRAME_HEADER_LEN*8-1:0] stream_id_varint;
    wire [MAX_STREAM_FRAME_HEADER_LEN*8-1:0] stream_offset_varint;
    wire [MAX_STREAM_FRAME_HEADER_LEN*8-1:0] stream_length_varint;

    wire [7:0] frame_type = {1'b1,
        s_axis_stream_header.has_offset,
        s_axis_stream_header.has_len,
        s_axis_stream_header.is_last};

    assign header = stream_id_varint |
        stream_offset_varint |
        stream_length_varint |
        (MAX_STREAM_FRAME_HEADER_LEN*8)'(frame_type);



    varint_pack #(
        .OUTPUT_WIDTH(MAX_STREAM_FRAME_HEADER_LEN*8)
    ) stream_id_pack (
        .en('1),
        .value             (s_axis_stream_header.stream_id),
        .output_offset     (1),
        .post_output_offset(post_stream_id_offset),
        .packed_varint     (stream_id_varint)
    );

    varint_pack #(
        .OUTPUT_WIDTH(MAX_STREAM_FRAME_HEADER_LEN*8)
    ) stream_offset_pack (
        .en(s_axis_stream_header.has_offset),
        .value             (s_axis_stream_header.offset),
        .output_offset     (post_stream_id_offset),
        .post_output_offset(post_stream_offset_offset),
        .packed_varint     (stream_offset_varint)
    );

    varint_pack #(
        .OUTPUT_WIDTH(MAX_STREAM_FRAME_HEADER_LEN*8)
    ) stream_length_pack (
        .en(s_axis_stream_header.has_len),
        .value             (s_axis_stream_header.length),
        .output_offset     (post_stream_offset_offset),
        .post_output_offset(post_stream_length_offset),
        .packed_varint     (stream_length_varint)
    );

    add_start_buf #(
        .MAX_HEADER_BYTES (MAX_STREAM_FRAME_HEADER_LEN),
        .C_AXIS_DATA_WIDTH(C_AXIS_DATA_WIDTH),
        .C_AXIS_USER_WIDTH(128) // Unused parameter
    ) add_stream_header (
        .axis_aclk                  (axis_aclk),
        .axis_resetn                (axis_resetn),
        .is_transfer_with_header    (is_transfer_with_header),
        .s_axis_tvalid              (s_axis_tvalid),
        .s_axis_tlast               (s_axis_tlast),
        .s_axis_tready              (s_axis_tready),
        .s_axis_tkeep               (s_axis_tkeep),
        .s_axis_tdata               (s_axis_tdata),
        .s_axis_headers_to_add      (header),
        .s_axis_headers_to_add_bytes(8'(post_stream_length_offset)),
        .m_axis_tvalid              (m_axis_tvalid),
        .m_axis_tlast               (m_axis_tlast),
        .m_axis_tready              (m_axis_tready),
        .m_axis_tdata               (m_axis_tdata),
        .m_axis_tkeep               (m_axis_tkeep)
    );
    
    always_ff @(posedge axis_aclk) begin
        if(!axis_resetn) begin
           summary_header <= '0;
        end else begin
            if(s_axis_tvalid && is_transfer_with_header) begin
                summary_header <= s_axis_tuser;
            end
        end
    end
endmodule
