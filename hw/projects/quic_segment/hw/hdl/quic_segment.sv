// QUIC segmentation
`timescale 1ns / 1ps

import quic_conn_structs::*;
import stream_frame_structs::*;

module quic_segment #(
    parameter C_AXIS_DATA_WIDTH = 512,
    parameter C_AXIS_TUSER_WIDTH = 128
) (
    input axis_aclk,
    input axis_resetn,

    input [C_AXIS_DATA_WIDTH-1:0]    s_axis_tdata,
    input [C_AXIS_DATA_WIDTH/8-1:0]  s_axis_tkeep,
    input quic_early_header_parse    s_axis_tuser,
    input                            s_axis_tvalid,
    output                           s_axis_tready,
    input                            s_axis_tlast,

    output [C_AXIS_DATA_WIDTH-1:0]   m_axis_tdata,
    output [C_AXIS_DATA_WIDTH/8-1:0] m_axis_tkeep,
    output quic_early_header_parse   m_axis_tuser,
    output                           m_axis_tvalid,
    input                            m_axis_tready,
    output                           m_axis_tlast
);
    wire [C_AXIS_DATA_WIDTH-1:0]   pre_segment_axis_tdata;
    wire [C_AXIS_DATA_WIDTH/8-1:0] pre_segment_axis_tkeep;
    wire quic_early_header_parse   pre_segment_axis_tuser;
    wire stream_frame_header_info  pre_segment_axis_stream_header;
    wire                           pre_segment_axis_tvalid;
    wire                           pre_segment_axis_tready;
    wire                           pre_segment_axis_tlast;

    wire [C_AXIS_DATA_WIDTH-1:0]   pre_segment_axis_r_tdata;
    wire [C_AXIS_DATA_WIDTH/8-1:0] pre_segment_axis_r_tkeep;
    wire quic_early_header_parse   pre_segment_axis_r_tuser;
    wire stream_frame_header_info  pre_segment_axis_r_stream_header;
    wire                           pre_segment_axis_r_tvalid;
    wire                           pre_segment_axis_r_tready;
    wire                           pre_segment_axis_r_tlast;

    wire [C_AXIS_DATA_WIDTH-1:0]   post_segment_axis_tdata;
    wire [C_AXIS_DATA_WIDTH/8-1:0] post_segment_axis_tkeep;
    wire quic_early_header_parse   post_segment_axis_tuser;
    wire stream_frame_header_info  post_segment_axis_stream_header;
    wire                           post_segment_axis_tvalid;
    wire                           post_segment_axis_tready;
    wire                           post_segment_axis_tlast;

    wire [C_AXIS_DATA_WIDTH-1:0]   post_segment_axis_r_tdata;
    wire [C_AXIS_DATA_WIDTH/8-1:0] post_segment_axis_r_tkeep;
    wire quic_early_header_parse   post_segment_axis_r_tuser;
    wire stream_frame_header_info  post_segment_axis_r_stream_header;
    wire                           post_segment_axis_r_tvalid;
    wire                           post_segment_axis_r_tready;
    wire                           post_segment_axis_r_tlast;


    stream_frame_parser #(
        .C_AXIS_DATA_WIDTH (C_AXIS_DATA_WIDTH),
        .C_AXIS_TUSER_WIDTH(C_AXIS_TUSER_WIDTH)
     ) stream_frame_parser (
        .axis_aclk           (axis_aclk),
        .axis_resetn         (axis_resetn),
        .s_axis_tdata        (s_axis_tdata),
        .s_axis_tkeep        (s_axis_tkeep),
        .s_axis_tuser        (s_axis_tuser),
        .s_axis_tvalid       (s_axis_tvalid),
        .s_axis_tready       (s_axis_tready),
        .s_axis_tlast        (s_axis_tlast),
        .m_axis_tdata        (pre_segment_axis_tdata),
        .m_axis_tkeep        (pre_segment_axis_tkeep),
        .m_axis_tuser        (pre_segment_axis_tuser),
        .m_axis_stream_header(pre_segment_axis_stream_header),
        .m_axis_tvalid       (pre_segment_axis_tvalid),
        .m_axis_tready       (pre_segment_axis_tready),
        .m_axis_tlast        (pre_segment_axis_tlast)
    );

    // Break timing paths with register slices.
    axis_register_slice_wide post_stream_frame_parse_slice (
        .aclk         (axis_aclk),
        .aresetn      (axis_resetn),
        .s_axis_tvalid( pre_segment_axis_tvalid),
        .s_axis_tdata ( pre_segment_axis_tdata),
        .s_axis_tkeep ( pre_segment_axis_tkeep),
        .s_axis_tuser ({pre_segment_axis_tuser,
                        pre_segment_axis_stream_header}),
        .s_axis_tlast ( pre_segment_axis_tlast),
        .s_axis_tready( pre_segment_axis_tready),
        .m_axis_tvalid( pre_segment_axis_r_tvalid),
        .m_axis_tdata ( pre_segment_axis_r_tdata),
        .m_axis_tkeep ( pre_segment_axis_r_tkeep),
        .m_axis_tuser ({pre_segment_axis_r_tuser,
                        pre_segment_axis_r_stream_header}),
        .m_axis_tlast ( pre_segment_axis_r_tlast),
        .m_axis_tready( pre_segment_axis_r_tready)
    );

    payload_splitter #(
        .C_AXIS_DATA_WIDTH (C_AXIS_DATA_WIDTH),
        .C_AXIS_TUSER_WIDTH(C_AXIS_TUSER_WIDTH)
     ) payload_splitter (
        .axis_aclk           (axis_aclk),
        .axis_resetn         (axis_resetn),
        .s_axis_tdata        (pre_segment_axis_r_tdata),
        .s_axis_tkeep        (pre_segment_axis_r_tkeep),
        .s_axis_tuser        (pre_segment_axis_r_tuser),
        .s_axis_stream_header(pre_segment_axis_r_stream_header),
        .s_axis_tvalid       (pre_segment_axis_r_tvalid),
        .s_axis_tready       (pre_segment_axis_r_tready),
        .s_axis_tlast        (pre_segment_axis_r_tlast),
        .m_axis_tdata        (post_segment_axis_tdata),
        .m_axis_tkeep        (post_segment_axis_tkeep),
        .m_axis_tuser        (post_segment_axis_tuser),
        .m_axis_stream_header(post_segment_axis_stream_header),
        .m_axis_tvalid       (post_segment_axis_tvalid),
        .m_axis_tready       (post_segment_axis_tready),
        .m_axis_tlast        (post_segment_axis_tlast)
    );

    axis_register_slice_wide post_segment_reg_slice (
        .aclk         (axis_aclk),
        .aresetn      (axis_resetn),
        .s_axis_tvalid( post_segment_axis_tvalid),
        .s_axis_tdata ( post_segment_axis_tdata),
        .s_axis_tkeep ( post_segment_axis_tkeep),
        .s_axis_tuser ({post_segment_axis_tuser,
                        post_segment_axis_stream_header}),
        .s_axis_tlast ( post_segment_axis_tlast),
        .s_axis_tready( post_segment_axis_tready),
        .m_axis_tvalid( post_segment_axis_r_tvalid),
        .m_axis_tdata ( post_segment_axis_r_tdata),
        .m_axis_tkeep ( post_segment_axis_r_tkeep),
        .m_axis_tuser ({post_segment_axis_r_tuser,
                        post_segment_axis_r_stream_header}),
        .m_axis_tlast ( post_segment_axis_r_tlast),
        .m_axis_tready( post_segment_axis_r_tready)
    );

    stream_frame_reconstructor #(
        .C_AXIS_DATA_WIDTH (C_AXIS_DATA_WIDTH),
        .C_AXIS_TUSER_WIDTH(C_AXIS_TUSER_WIDTH)
     ) stream_frame_reconstructor (
        .axis_aclk           (axis_aclk),
        .axis_resetn         (axis_resetn),
        .s_axis_tdata        (post_segment_axis_r_tdata),
        .s_axis_tkeep        (post_segment_axis_r_tkeep),
        .s_axis_tuser        (post_segment_axis_r_tuser),
        .s_axis_stream_header(post_segment_axis_r_stream_header),
        .s_axis_tvalid       (post_segment_axis_r_tvalid),
        .s_axis_tready       (post_segment_axis_r_tready),
        .s_axis_tlast        (post_segment_axis_r_tlast),
        .m_axis_tdata        (m_axis_tdata),
        .m_axis_tkeep        (m_axis_tkeep),
        .m_axis_tuser        (m_axis_tuser),
        .m_axis_tvalid       (m_axis_tvalid),
        .m_axis_tready       (m_axis_tready),
        .m_axis_tlast        (m_axis_tlast)
    );
endmodule
