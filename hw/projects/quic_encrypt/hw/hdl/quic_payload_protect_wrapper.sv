`timescale 1ns / 1ps

import inter_structs::*;

module quic_payload_protect #(
    parameter unsigned C_AXIS_DATA_WIDTH = 512,
    parameter unsigned C_AXIS_TUSER_WIDTH = 128,
    parameter DECRYPT=1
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
    // Bit 24 asserted when m_axis_tlast is high to indicate whether the decryption
    // operation successfully verified the tag.
    // Bits 23-16 (packet number for later reordering after muxing) preserved.
    // Bits 15-0 set to full frame length after encryption/decryption.
    output [C_AXIS_TUSER_WIDTH-1:0] m_axis_tuser,
    output m_axis_tvalid,
    output m_axis_tlast
);

    wire [C_AXIS_DATA_WIDTH-1:0]   no_header_axis_tdata;
    wire [C_AXIS_DATA_WIDTH/8-1:0] no_header_axis_tkeep;
    wire quic_summary_header       no_header_axis_tuser;
    wire                           no_header_axis_tvalid;
    wire                           no_header_axis_tready;
    wire                           no_header_axis_tlast;

    wire [C_AXIS_DATA_WIDTH-1:0]   prot_no_header_axis_tdata;
    wire [C_AXIS_DATA_WIDTH/8-1:0] prot_no_header_axis_tkeep;
    wire quic_summary_header       prot_no_header_axis_tuser;
    wire                           prot_no_header_axis_tvalid;
    wire                           prot_no_header_axis_tready;
    wire                           prot_no_header_axis_tlast;

    header_extractor #(
        .C_AXIS_DATA_WIDTH (C_AXIS_DATA_WIDTH),
        .C_AXIS_TUSER_WIDTH(C_AXIS_TUSER_WIDTH)
     ) header_extractor (
        .axis_aclk    (axis_aclk),
        .axis_resetn  (axis_resetn),
        .s_axis_tdata (s_axis_tdata),
        .s_axis_tkeep (s_axis_tkeep),
        .s_axis_tuser (s_axis_tuser),
        .s_axis_tvalid(s_axis_tvalid),
        .s_axis_tready(s_axis_tready),
        .s_axis_tlast (s_axis_tlast),
        .m_axis_tdata (no_header_axis_tdata),
        .m_axis_tkeep (no_header_axis_tkeep),
        .m_axis_tuser (no_header_axis_tuser),
        .m_axis_tvalid(no_header_axis_tvalid),
        .m_axis_tready(no_header_axis_tready),
        .m_axis_tlast (no_header_axis_tlast)
    );

    // Insert a small fifo


    header_reconstructor #(
        .C_AXIS_DATA_WIDTH (C_AXIS_DATA_WIDTH),
        .C_AXIS_TUSER_WIDTH(C_AXIS_TUSER_WIDTH)
     ) header_reconstructor (
        .axis_aclk    (axis_aclk),
        .axis_resetn  (axis_resetn),
        .s_axis_tdata (prot_no_header_axis_tdata),
        .s_axis_tkeep (prot_no_header_axis_tkeep),
        .s_axis_tuser (prot_no_header_axis_tuser),
        .s_axis_tvalid(prot_no_header_axis_tvalid),
        .s_axis_tready(prot_no_header_axis_tready),
        .s_axis_tlast (prot_no_header_axis_tlast),
        .m_axis_tdata (m_axis_tdata),
        .m_axis_tkeep (m_axis_tkeep),
        .m_axis_tuser (m_axis_tuser),
        .m_axis_tvalid(m_axis_tvalid),
        .m_axis_tready('1),
        .m_axis_tlast (m_axis_tlast)
    );




endmodule
