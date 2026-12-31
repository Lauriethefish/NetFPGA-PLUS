
`timescale 1ns / 1ps

import quic_conn_structs::*;

module quic_segment_sim #(
    parameter C_AXIS_DATA_WIDTH = 512,
    parameter C_AXIS_TUSER_WIDTH = 128
) (
    input axis_aclk,
    input axis_resetn,

    input [C_AXIS_DATA_WIDTH-1:0] s_axis_tdata,
    input [C_AXIS_DATA_WIDTH/8-1:0] s_axis_tkeep,
    input [C_AXIS_TUSER_WIDTH-1:0] s_axis_tuser,
    input s_axis_tvalid,
    output s_axis_tready,
    input s_axis_tlast,

    output [C_AXIS_DATA_WIDTH-1:0] m_axis_tdata,
    output [C_AXIS_DATA_WIDTH/8-1:0] m_axis_tkeep,
    output [C_AXIS_TUSER_WIDTH-1:0] m_axis_tuser,
    output m_axis_tvalid,
    input m_axis_tready,
    output m_axis_tlast
);

    wire [C_AXIS_DATA_WIDTH-1:0]   no_header_axis_tdata;
    wire [C_AXIS_DATA_WIDTH/8-1:0] no_header_axis_tkeep;
    wire quic_early_header_parse   no_header_axis_tuser;
    wire                           no_header_axis_tvalid;
    wire                           no_header_axis_tready;
    wire                           no_header_axis_tlast;

    wire [C_AXIS_DATA_WIDTH-1:0]   stream_header_axis_tdata;
    wire [C_AXIS_DATA_WIDTH/8-1:0] stream_header_axis_tkeep;
    wire quic_early_header_parse   stream_header_axis_tuser;
    wire                           stream_header_axis_tvalid;
    wire                           stream_header_axis_tready;
    wire                           stream_header_axis_tlast;

    header_extractor #(
        .C_AXIS_DATA_WIDTH (C_AXIS_DATA_WIDTH),
        .C_AXIS_TUSER_WIDTH(0)
    ) header_extractor (
        .axis_aclk    (axis_aclk),
        .axis_resetn  (axis_resetn),
        .s_axis_tdata (s_axis_tdata),
        .s_axis_tkeep (s_axis_tkeep),
        .s_axis_hp_mask('0),
        // Fix 8-byte DCID length
        .s_axis_tuser_packet_size(s_axis_tuser[15:0]),
        .s_axis_tuser_dcid_length(8'd8),
        .s_axis_tuser_generic('0),
        .s_axis_tvalid(s_axis_tvalid),
        .s_axis_tready(s_axis_tready),
        .s_axis_tlast (s_axis_tlast),
        .m_axis_tdata (no_header_axis_tdata),
        .m_axis_tkeep (no_header_axis_tkeep),
        .m_axis_tuser (no_header_axis_tuser),
        .m_axis_tuser_generic(),
        .m_axis_tvalid(no_header_axis_tvalid),
        .m_axis_tready(no_header_axis_tready),
        .m_axis_tlast (no_header_axis_tlast)
    );

    quic_segment #(
        .C_AXIS_DATA_WIDTH (C_AXIS_DATA_WIDTH),
        .C_AXIS_TUSER_WIDTH(C_AXIS_TUSER_WIDTH)
     ) quic_segment (
        .axis_aclk    (axis_aclk),
        .axis_resetn  (axis_resetn),
        .s_axis_tdata (no_header_axis_tdata),
        .s_axis_tkeep (no_header_axis_tkeep),
        .s_axis_tuser (no_header_axis_tuser),
        .s_axis_tvalid(no_header_axis_tvalid),
        .s_axis_tready(no_header_axis_tready),
        .s_axis_tlast (no_header_axis_tlast),
        .m_axis_tdata (stream_header_axis_tdata),
        .m_axis_tkeep (stream_header_axis_tkeep),
        .m_axis_tuser (stream_header_axis_tuser),
        .m_axis_tvalid(stream_header_axis_tvalid),
        .m_axis_tready(stream_header_axis_tready),
        .m_axis_tlast (stream_header_axis_tlast)
    );


    header_reconstructor #(
        .C_AXIS_DATA_WIDTH (C_AXIS_DATA_WIDTH),
        .C_AXIS_TUSER_WIDTH(C_AXIS_TUSER_WIDTH)
     ) header_reconstructor (
        .axis_aclk    (axis_aclk),
        .axis_resetn  (axis_resetn),
        .s_axis_tdata (stream_header_axis_tdata),
        .s_axis_tkeep (stream_header_axis_tkeep),
        .s_axis_hp_mask('0),
        .s_axis_tuser (stream_header_axis_tuser),
        .s_axis_tvalid(stream_header_axis_tvalid),
        .s_axis_tready(stream_header_axis_tready),
        .s_axis_tlast (stream_header_axis_tlast),
        .m_axis_tdata (m_axis_tdata),
        .m_axis_tkeep (m_axis_tkeep),
        .m_axis_tuser (m_axis_tuser),
        .m_axis_tvalid(m_axis_tvalid),
        .m_axis_tready(m_axis_tready),
        .m_axis_tlast (m_axis_tlast)
    );
endmodule
