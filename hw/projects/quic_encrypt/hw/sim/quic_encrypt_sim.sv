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

    wire [C_AXIS_DATA_WIDTH-1:0]   no_header_axis_slice_tdata;
    wire [C_AXIS_DATA_WIDTH/8-1:0] no_header_axis_slice_tkeep;
    wire quic_early_header_parse   no_header_axis_slice_tuser;
    wire                           no_header_axis_slice_tvalid;
    wire                           no_header_axis_slice_tready;
    wire                           no_header_axis_slice_tlast;


    wire [C_AXIS_DATA_WIDTH-1:0]   prot_axis_tdata;
    wire [C_AXIS_DATA_WIDTH/8-1:0] prot_axis_tkeep;
    wire quic_early_header_parse   prot_axis_tuser;
    wire                           prot_axis_tvalid;
    wire                           prot_axis_tready;
    wire                           prot_axis_tlast;

    wire [C_AXIS_DATA_WIDTH-1:0]   prot_axis_buf_tdata;
    wire [C_AXIS_DATA_WIDTH/8-1:0] prot_axis_buf_tkeep;
    wire quic_early_header_parse   prot_axis_buf_tuser;
    wire                           prot_axis_buf_tvalid;
    wire                           prot_axis_buf_tready;
    wire                           prot_axis_buf_tlast;

    wire [C_AXIS_DATA_WIDTH-1:0]   m_axis_preslice_tdata;
    wire [C_AXIS_DATA_WIDTH/8-1:0] m_axis_preslice_tkeep;
    wire [C_AXIS_TUSER_WIDTH-1:0]  m_axis_preslice_tuser;
    wire                           m_axis_preslice_tvalid;
    wire                           m_axis_preslice_tready;
    wire                           m_axis_preslice_tlast;

    wire [C_AXIS_DATA_WIDTH-1:0]   s_axis_slice_tdata;
    wire [C_AXIS_DATA_WIDTH/8-1:0] s_axis_slice_tkeep;
    wire [C_AXIS_TUSER_WIDTH-1:0]  s_axis_slice_tuser;
    wire                           s_axis_slice_tvalid;
    wire                           s_axis_slice_tready;
    wire                           s_axis_slice_tlast;
    
    axis_register_slice_2 in_reg_slice (
        .aclk(axis_aclk),
        .aresetn(axis_resetn),
        .s_axis_tvalid(s_axis_tvalid),
        .s_axis_tready(s_axis_tready),
        .s_axis_tdata (s_axis_tdata),
        .s_axis_tkeep (s_axis_tkeep),
        .s_axis_tlast (s_axis_tlast),
        .s_axis_tuser (s_axis_tuser),
        .m_axis_tvalid(s_axis_slice_tvalid),
        .m_axis_tready(s_axis_slice_tready),
        .m_axis_tdata (s_axis_slice_tdata),
        .m_axis_tkeep (s_axis_slice_tkeep),
        .m_axis_tlast (s_axis_slice_tlast),
        .m_axis_tuser (s_axis_slice_tuser)
    );

    header_extractor #(
        .C_AXIS_DATA_WIDTH (C_AXIS_DATA_WIDTH),
        .C_AXIS_TUSER_WIDTH(C_AXIS_TUSER_WIDTH)
     ) header_extractor (
        .axis_aclk    (axis_aclk),
        .axis_resetn  (axis_resetn),
        .s_axis_tdata (s_axis_slice_tdata),
        .s_axis_tkeep (s_axis_slice_tkeep),
        // Specify destination connection ID length
        .s_axis_tuser (C_AXIS_TUSER_WIDTH'({8'd8, s_axis_slice_tuser[15:0]})),
        .s_axis_tvalid(s_axis_slice_tvalid),
        .s_axis_tready(s_axis_slice_tready),
        .s_axis_tlast (s_axis_slice_tlast),
        .s_axis_hp_mask('0),
        .m_axis_tdata (no_header_axis_tdata),
        .m_axis_tkeep (no_header_axis_tkeep),
        .m_axis_tuser (no_header_axis_tuser),
        .m_axis_tvalid(no_header_axis_tvalid),
        .m_axis_tready(no_header_axis_tready),
        .m_axis_tlast (no_header_axis_tlast)
     );

    axis_register_slice_1 pre_reconstruct_reg_slice (
        .aclk(axis_aclk),
        .aresetn(axis_resetn),
        .s_axis_tvalid(prot_axis_tvalid),
        .s_axis_tready(prot_axis_tready),
        .s_axis_tdata (prot_axis_tdata),
        .s_axis_tkeep (prot_axis_tkeep),
        .s_axis_tlast (prot_axis_tlast),
        .s_axis_tuser (512'(prot_axis_tuser)),
        .m_axis_tvalid(prot_axis_buf_tvalid),
        .m_axis_tready(prot_axis_buf_tready),
        .m_axis_tdata (prot_axis_buf_tdata),
        .m_axis_tkeep (prot_axis_buf_tkeep),
        .m_axis_tlast (prot_axis_buf_tlast),
        .m_axis_tuser (prot_axis_buf_tuser)
    );

    // Break timing paths by adding register slice at output of the header extractor.
    wire [511:0] no_header_axis_slice_tuser_tmp;
    assign no_header_axis_slice_tuser = ($bits(quic_early_header_parse))'(no_header_axis_slice_tuser_tmp);

    axis_register_slice_1 pre_mux_reg_slice (
        .aclk(axis_aclk),
        .aresetn(axis_resetn),
        .s_axis_tvalid(no_header_axis_tvalid),
        .s_axis_tready(no_header_axis_tready),
        .s_axis_tdata (no_header_axis_tdata),
        .s_axis_tkeep (no_header_axis_tkeep),
        .s_axis_tlast (no_header_axis_tlast),
        .s_axis_tuser (512'(no_header_axis_tuser)),
        .m_axis_tvalid(no_header_axis_slice_tvalid),
        .m_axis_tready(no_header_axis_slice_tready),
        .m_axis_tdata (no_header_axis_slice_tdata),
        .m_axis_tkeep (no_header_axis_slice_tkeep),
        .m_axis_tlast (no_header_axis_slice_tlast),
        .m_axis_tuser (no_header_axis_slice_tuser_tmp)
    );

    header_reconstructor #(
        .C_AXIS_DATA_WIDTH (C_AXIS_DATA_WIDTH),
        .C_AXIS_TUSER_WIDTH(C_AXIS_TUSER_WIDTH)
     ) header_reconstructor (
        .axis_aclk    (axis_aclk),
        .axis_resetn  (axis_resetn),
        .s_axis_tdata (prot_axis_buf_tdata),
        .s_axis_tkeep (prot_axis_buf_tkeep),
        .s_axis_tuser (prot_axis_buf_tuser),
        .s_axis_tvalid(prot_axis_buf_tvalid),
        .s_axis_tready(prot_axis_buf_tready),
        .s_axis_tlast (prot_axis_buf_tlast),
        .s_axis_hp_mask('0),
        .m_axis_tdata (m_axis_preslice_tdata),
        .m_axis_tkeep (m_axis_preslice_tkeep),
        .m_axis_tuser (m_axis_preslice_tuser),
        .m_axis_tvalid(m_axis_preslice_tvalid),
        .m_axis_tready(m_axis_preslice_tready),
        .m_axis_tlast (m_axis_preslice_tlast)
    );

    axis_register_slice_2 out_reg_slice (
        .aclk(axis_aclk),
        .aresetn(axis_resetn),
        .s_axis_tvalid(m_axis_preslice_tvalid),
        .s_axis_tready(m_axis_preslice_tready),
        .s_axis_tdata (m_axis_preslice_tdata),
        .s_axis_tkeep (m_axis_preslice_tkeep),
        .s_axis_tlast (m_axis_preslice_tlast),
        .s_axis_tuser (m_axis_preslice_tuser),
        .m_axis_tvalid(m_axis_tvalid),
        .m_axis_tready(m_axis_tready),
        .m_axis_tdata (m_axis_tdata),
        .m_axis_tkeep (m_axis_tkeep),
        .m_axis_tlast (m_axis_tlast),
        .m_axis_tuser (m_axis_tuser)
    );

    wire quic_full_header_parse no_header_axis_slice_tuser_full = '{
        early_parse: no_header_axis_slice_tuser,
        crypto_params: '{
            key: 4,
            packet_protection_iv: no_header_axis_slice_tuser.quic_trunc_packet_number
                ^ 96'd5,
            header_protection: '0 // currently unused
        }
    };

    quic_encrypt_mux #(
        .C_AXIS_DATA_WIDTH (C_AXIS_DATA_WIDTH),
        .NUM_MODULES       (NUM_MODULES),
        .DECRYPT           (DECRYPT)
     ) quic_encrypt_mux (
        .axis_aclk    (axis_aclk),
        .axis_resetn  (axis_resetn),
        .s_axis_tdata (no_header_axis_slice_tdata),
        .s_axis_tkeep (no_header_axis_slice_tkeep),
        .s_axis_tuser (no_header_axis_slice_tuser_full),
        .s_axis_tvalid(no_header_axis_slice_tvalid),
        .s_axis_tready(no_header_axis_slice_tready),
        .s_axis_tlast (no_header_axis_slice_tlast),
        .m_axis_tdata (prot_axis_tdata),
        .m_axis_tkeep (prot_axis_tkeep),
        .m_axis_tuser (prot_axis_tuser),
        .m_axis_tvalid(prot_axis_tvalid),
        .m_axis_tready(prot_axis_tready),
        .m_axis_tlast (prot_axis_tlast)
     );

endmodule
