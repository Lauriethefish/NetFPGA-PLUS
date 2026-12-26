module quic_hp_sample_extract_top
#(
    parameter C_AXIS_DATA_WIDTH=512,
    parameter C_AXIS_USER_WIDTH=128,
    localparam AES_KEY_SIZE=128,
    localparam HP_MASK_SIZE=5*8
)
(
    input axis_clk,
    input axis_resetn,

    input [C_AXIS_DATA_WIDTH-1:0]   s_axis_tdata,
    input [C_AXIS_DATA_WIDTH/8-1:0] s_axis_tkeep,
    input                           s_axis_tvalid,
    output                          s_axis_tready,
    input [AES_KEY_SIZE-1:0]        s_axis_hp_key,
    input                           s_axis_tlast,

    input [6:0]                     s_axis_sample_offset,
    input [C_AXIS_USER_WIDTH-1:0]   s_axis_tuser,

    output reg [C_AXIS_DATA_WIDTH-1:0]    m_axis_tdata,
    output reg [C_AXIS_DATA_WIDTH/8-1:0]  m_axis_tkeep,
    output reg                            m_axis_tvalid,
    input                                 m_axis_tready,
    output reg [C_AXIS_USER_WIDTH-1:0]    m_axis_tuser,
    output reg [HP_MASK_SIZE-1:0]         m_axis_hp_mask,
    output reg                            m_axis_tlast
);

    quic_hp_sample_extract #(
        .C_AXIS_DATA_WIDTH(C_AXIS_DATA_WIDTH),
        .C_AXIS_USER_WIDTH(C_AXIS_USER_WIDTH)
     ) quic_hp_sample_extract (
        .axis_clk            (axis_clk),
        .axis_resetn         (axis_resetn),
        .s_axis_tdata        (s_axis_tdata),
        .s_axis_tkeep        (s_axis_tkeep),
        .s_axis_tvalid       (s_axis_tvalid),
        .s_axis_tready       (s_axis_tready),
        .s_axis_hp_key       (s_axis_hp_key),
        .s_axis_tlast        (s_axis_tlast),
        .s_axis_sample_offset(s_axis_sample_offset),
        .s_axis_tuser        (s_axis_tuser),
        .m_axis_tdata        (m_axis_tdata),
        .m_axis_tkeep        (m_axis_tkeep),
        .m_axis_tvalid       (m_axis_tvalid),
        .m_axis_tready       (m_axis_tready),
        .m_axis_tuser        (m_axis_tuser),
        .m_axis_hp_mask      (m_axis_hp_mask),
        .m_axis_tlast        (m_axis_tlast)
    );
endmodule
