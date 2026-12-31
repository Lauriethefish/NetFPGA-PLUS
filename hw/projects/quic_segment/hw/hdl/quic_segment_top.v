

module quic_segment_top #(
    parameter C_AXIS_DATA_WIDTH = 512
) (
    input axis_aclk,
    input axis_resetn,

    input [C_AXIS_DATA_WIDTH-1:0]    s_axis_tdata,
    input [C_AXIS_DATA_WIDTH/8-1:0]  s_axis_tkeep,
    input [447-1:0]                  s_axis_tuser,
    input                            s_axis_tvalid,
    output                           s_axis_tready,
    input                            s_axis_tlast,

    output [C_AXIS_DATA_WIDTH-1:0]   m_axis_tdata,
    output [C_AXIS_DATA_WIDTH/8-1:0] m_axis_tkeep,
    output [447-1:0]                 m_axis_tuser,
    output                           m_axis_tvalid,
    input                            m_axis_tready,
    output                           m_axis_tlast
);

    quic_segment #(
        .C_AXIS_DATA_WIDTH (C_AXIS_DATA_WIDTH)
     ) quic_segment (
        .axis_aclk    (axis_aclk),
        .axis_resetn  (axis_resetn),
        .s_axis_tdata (s_axis_tdata),
        .s_axis_tkeep (s_axis_tkeep),
        .s_axis_tuser (s_axis_tuser),
        .s_axis_tvalid(s_axis_tvalid),
        .s_axis_tready(s_axis_tready),
        .s_axis_tlast (s_axis_tlast),
        .m_axis_tdata (m_axis_tdata),
        .m_axis_tkeep (m_axis_tkeep),
        .m_axis_tuser (m_axis_tuser),
        .m_axis_tvalid(m_axis_tvalid),
        .m_axis_tready(m_axis_tready),
        .m_axis_tlast (m_axis_tlast)
    );
endmodule
