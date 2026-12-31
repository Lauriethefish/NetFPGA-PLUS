import quic_conn_structs::*;

module quic_encrypt_sim #(
    parameter C_AXIS_DATA_WIDTH = 512,
    parameter C_AXIS_TUSER_WIDTH = 128,
    parameter NUM_MODULES=2,
    parameter DECRYPT=0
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


    wire [C_AXIS_DATA_WIDTH-1:0]   prot_axis_tdata;
    wire [C_AXIS_DATA_WIDTH/8-1:0] prot_axis_tkeep;
    wire quic_hp_only_header_parse prot_axis_tuser;
    wire                           prot_axis_tvalid;
    wire                           prot_axis_tready;
    wire                           prot_axis_tlast;


    header_extractor #(
        .C_AXIS_DATA_WIDTH (C_AXIS_DATA_WIDTH),
        .C_AXIS_TUSER_WIDTH(0)
     ) header_extractor (
        .axis_aclk    (axis_aclk),
        .axis_resetn  (axis_resetn),
        .s_axis_tdata (s_axis_tdata),
        .s_axis_tkeep (s_axis_tkeep),
        // Specify destination connection ID length
        .s_axis_tuser_packet_size(s_axis_tuser[15:0]),
        .s_axis_tuser_dcid_length(8'd8),
        .s_axis_tuser_generic('0),
        .s_axis_tvalid(s_axis_tvalid),
        .s_axis_tready(s_axis_tready),
        .s_axis_tlast (s_axis_tlast),
        .s_axis_hp_mask('0),
        .m_axis_tdata (no_header_axis_tdata),
        .m_axis_tkeep (no_header_axis_tkeep),
        .m_axis_tuser (no_header_axis_tuser),
        .m_axis_tvalid(no_header_axis_tvalid),
        .m_axis_tuser_generic(),
        .m_axis_tready(no_header_axis_tready),
        .m_axis_tlast (no_header_axis_tlast)
     );

    header_reconstructor #(
        .C_AXIS_DATA_WIDTH (C_AXIS_DATA_WIDTH),
        .C_AXIS_TUSER_WIDTH(C_AXIS_TUSER_WIDTH)
     ) header_reconstructor (
        .axis_aclk    (axis_aclk),
        .axis_resetn  (axis_resetn),
        .s_axis_tdata (prot_axis_tdata),
        .s_axis_tkeep (prot_axis_tkeep),
        .s_axis_tuser (prot_axis_tuser.early_parse),
        .s_axis_tvalid(prot_axis_tvalid),
        .s_axis_tready(prot_axis_tready),
        .s_axis_tlast (prot_axis_tlast),
        .s_axis_hp_mask('0),
        .m_axis_tdata (m_axis_tdata),
        .m_axis_tkeep (m_axis_tkeep),
        .m_axis_tuser (m_axis_tuser),
        .m_axis_tvalid(m_axis_tvalid),
        .m_axis_tready(m_axis_tready),
        .m_axis_tlast (m_axis_tlast)
    );

    wire quic_full_header_parse no_header_axis_tuser_full = '{
        early_parse: no_header_axis_tuser,
        crypto_params: '{
            key: 4,
            packet_protection_iv: no_header_axis_tuser.quic_trunc_packet_number
                ^ 96'd5,
            header_protection: 'hdeadbeef // currently unused, put a recognizable value
        }
    };

    quic_encrypt_mux #(
        .C_AXIS_DATA_WIDTH (C_AXIS_DATA_WIDTH),
        .NUM_MODULES       (NUM_MODULES),
        .DECRYPT           (DECRYPT)
     ) quic_encrypt_mux (
        .axis_aclk    (axis_aclk),
        .axis_resetn  (axis_resetn),
        .s_axis_tdata (no_header_axis_tdata),
        .s_axis_tkeep (no_header_axis_tkeep),
        .s_axis_tuser (no_header_axis_tuser_full),
        .s_axis_tvalid(no_header_axis_tvalid),
        .s_axis_tready(no_header_axis_tready),
        .s_axis_tlast (no_header_axis_tlast),
        .m_axis_tdata (prot_axis_tdata),
        .m_axis_tkeep (prot_axis_tkeep),
        .m_axis_tuser (prot_axis_tuser),
        .m_axis_tvalid(prot_axis_tvalid),
        .m_axis_tready(prot_axis_tready),
        .m_axis_tlast (prot_axis_tlast)
     );

endmodule
