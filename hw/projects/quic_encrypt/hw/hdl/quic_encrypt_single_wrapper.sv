import quic_conn_structs::*;

module quic_encrypt_single_wrapper #(
    parameter C_AXIS_DATA_WIDTH = 512,
    parameter DECRYPT = 0
) (
    input axis_aclk,
    input axis_resetn,

    input [C_AXIS_DATA_WIDTH-1:0] s_axis_tdata,
    input [C_AXIS_DATA_WIDTH/8-1:0] s_axis_tkeep,
    input quic_full_header_parse s_axis_tuser,
    input s_axis_tvalid,
    output s_axis_tready,
    input s_axis_tlast,

    output [C_AXIS_DATA_WIDTH-1:0] m_axis_tdata,
    output [C_AXIS_DATA_WIDTH/8-1:0] m_axis_tkeep,
    output quic_hp_only_header_parse m_axis_tuser,
    output m_axis_tuser_voiding,
    output m_axis_tvalid,
    input m_axis_tready,
    output m_axis_tlast
);

    wire [C_AXIS_DATA_WIDTH-1:0]   post_encry_tdata;
    wire [C_AXIS_DATA_WIDTH/8-1:0] post_encry_tkeep;
    wire quic_hp_only_header_parse post_encry_tuser;
    wire                           post_encry_tuser_voiding;
    wire                           post_encry_tvalid;
    wire                           post_encry_tready;
    wire                           post_encry_tlast;
    wire [$bits(quic_hp_only_header_parse)+1-1:0] post_encry_tuser_agglom = {post_encry_tuser_voiding, post_encry_tuser};

    quic_encrypt_single #(
        .C_AXIS_DATA_WIDTH (C_AXIS_DATA_WIDTH),
        .DECRYPT           (DECRYPT)
     ) quic_encrypt_single (
        .axis_aclk           (axis_aclk),
        .axis_resetn         (axis_resetn),
        .s_axis_tdata        (s_axis_tdata),
        .s_axis_tkeep        (s_axis_tkeep),
        .s_axis_tuser        (s_axis_tuser),
        .s_axis_tvalid       (s_axis_tvalid),
        .s_axis_tready       (s_axis_tready),
        .s_axis_tlast        (s_axis_tlast),
        .m_axis_tdata        (post_encry_tdata),
        .m_axis_tkeep        (post_encry_tkeep),
        .m_axis_tuser        (post_encry_tuser),
        .m_axis_tuser_voiding(post_encry_tuser_voiding),
        .m_axis_tvalid       (post_encry_tvalid),
        .m_axis_tready       (post_encry_tready),
        .m_axis_tlast        (post_encry_tlast)
    );

    wire [$bits(quic_hp_only_header_parse)+1-1:0] post_out_reg_slice_tuser;
    assign m_axis_tuser_voiding = post_out_reg_slice_tuser[$bits(quic_hp_only_header_parse)];
    assign m_axis_tuser = ($bits(quic_hp_only_header_parse))'(post_out_reg_slice_tuser);

    axis_register_slice_hp_key_only out_reg_slice (
        .aclk(axis_aclk),
        .aresetn(axis_resetn),
        .s_axis_tvalid(post_encry_tvalid),
        .s_axis_tready(post_encry_tready),
        .s_axis_tdata (post_encry_tdata),
        .s_axis_tkeep (post_encry_tkeep),
        .s_axis_tlast (post_encry_tlast),
        .s_axis_tuser (post_encry_tuser_agglom),
        .m_axis_tvalid(m_axis_tvalid),
        .m_axis_tready(m_axis_tready),
        .m_axis_tdata (m_axis_tdata),
        .m_axis_tkeep (m_axis_tkeep),
        .m_axis_tlast (m_axis_tlast),
        .m_axis_tuser (post_out_reg_slice_tuser)
    );

endmodule
