import quic_conn_structs::*;


/// Packet transmision datapath.
// Current stages:
// - Packet classifier: checks whether packets suitable for offload.
// - Splitter: offload packets bypass system
// - Header extraction
// - QUIC parameter fetching
// - QUIC encryption.
// - QUIC header protection sample extraction and calculation.
// - Header reconstruction
// - UDP and IP checksum calculation.
// - Merger: merge with packets insuitable to be offloaded.
module tx_datapath
#(
    //Slave AXI parameters
    parameter C_S_AXI_DATA_WIDTH    = 32,          
    parameter C_S_AXI_ADDR_WIDTH    = 32,          

    // Master AXI Stream Data Width
    parameter C_AXIS_DATA_WIDTH=512,
    parameter C_AXIS_TUSER_WIDTH=128
)
(
    input axis_aclk,
    input axis_resetn,

    // AXI-Lite port: management interface for parameter fetching
    input      [C_S_AXI_ADDR_WIDTH-1 : 0]     S_AXI_AWADDR,
    input                                     S_AXI_AWVALID,
    input      [C_S_AXI_DATA_WIDTH-1 : 0]     S_AXI_WDATA,
    (* unused *)
    input      [C_S_AXI_DATA_WIDTH/8-1 : 0]   S_AXI_WSTRB,
    input                                     S_AXI_WVALID,
    input                                     S_AXI_BREADY,
    input      [C_S_AXI_ADDR_WIDTH-1 : 0]     S_AXI_ARADDR,
    input                                     S_AXI_ARVALID,
    input                                     S_AXI_RREADY,
    output                                    S_AXI_ARREADY,
    output     [C_S_AXI_DATA_WIDTH-1 : 0]     S_AXI_RDATA,
    output     [1 : 0]                        S_AXI_RRESP,
    output                                    S_AXI_RVALID,
    output                                    S_AXI_WREADY,
    output     [1 :0]                         S_AXI_BRESP,
    output                                    S_AXI_BVALID,
    output                                    S_AXI_AWREADY,

    // Input interface from DMA
    input [C_AXIS_DATA_WIDTH - 1:0]           s_axis_dma_tdata,
    input [((C_AXIS_DATA_WIDTH / 8)) - 1:0]   s_axis_dma_tkeep,
    input [C_AXIS_TUSER_WIDTH-1:0]            s_axis_dma_tuser,
    input                                     s_axis_dma_tvalid,
    output                                    s_axis_dma_tready,
    input                                     s_axis_dma_tlast,

    // Output interface to the physical transmission (CMAC)
    output [C_AXIS_DATA_WIDTH - 1:0]           m_axis_phy_tdata,
    output [((C_AXIS_DATA_WIDTH / 8)) - 1:0]   m_axis_phy_tkeep,
    output [C_AXIS_TUSER_WIDTH-1:0]            m_axis_phy_tuser,
    output                                     m_axis_phy_tvalid,
    input                                      m_axis_phy_tready,
    output                                     m_axis_phy_tlast
);

    // Offload input after trailers removed and extracted sideband.
    wire [C_AXIS_DATA_WIDTH - 1:0]         axis_trailerrem_tdata;
    wire [((C_AXIS_DATA_WIDTH / 8)) - 1:0] axis_trailerrem_tkeep;
    wire [C_AXIS_TUSER_WIDTH-1:0]          axis_trailerrem_tuser;
    wire                                   axis_trailerrem_tvalid;
    wire                                   axis_trailerrem_tready;
    wire                                   axis_trailerrem_tlast;

    // Offload input on TX path
    wire [C_AXIS_DATA_WIDTH - 1:0]         axis_offload_tdata;
    wire [((C_AXIS_DATA_WIDTH / 8)) - 1:0] axis_offload_tkeep;
    wire [C_AXIS_TUSER_WIDTH-1:0]          axis_offload_tuser;
    wire                                   axis_offload_tvalid;
    wire                                   axis_offload_tready;
    wire                                   axis_offload_tlast;

    // Packets bypassing the offload
    wire [C_AXIS_DATA_WIDTH - 1:0]         axis_bypass_tdata;
    wire [((C_AXIS_DATA_WIDTH / 8)) - 1:0] axis_bypass_tkeep;
    wire [C_AXIS_TUSER_WIDTH-1:0]          axis_bypass_tuser;
    wire                                   axis_bypass_tvalid;
    wire                                   axis_bypass_tready;
    wire                                   axis_bypass_tlast;

    // Packets after headers have been extracted sideband
    wire [C_AXIS_DATA_WIDTH - 1:0]         axis_noheader_tdata;
    wire [((C_AXIS_DATA_WIDTH / 8)) - 1:0] axis_noheader_tkeep;
    wire quic_early_header_parse           axis_noheader_tuser;
    wire                                   axis_noheader_tvalid;
    wire                                   axis_noheader_tready;
    wire                                   axis_noheader_tlast;

    // Previous stage but sent via an AXI register slice to break timing paths.
    wire [C_AXIS_DATA_WIDTH - 1:0]         axis_noheader_r_tdata;
    wire [((C_AXIS_DATA_WIDTH / 8)) - 1:0] axis_noheader_r_tkeep;
    wire quic_early_header_parse           axis_noheader_r_tuser;
    wire                                   axis_noheader_r_tvalid;
    wire                                   axis_noheader_r_tready;
    wire                                   axis_noheader_r_tlast;

    // Packets once connection parameters have been looked up
    wire [C_AXIS_DATA_WIDTH - 1:0]         axis_paramfetch_tdata;
    wire [((C_AXIS_DATA_WIDTH / 8)) - 1:0] axis_paramfetch_tkeep;
    wire quic_full_header_parse            axis_paramfetch_tuser;
    wire                                   axis_paramfetch_tvalid;
    wire                                   axis_paramfetch_tready;
    wire                                   axis_paramfetch_tlast;

    // Packets after encryption
    wire [C_AXIS_DATA_WIDTH - 1:0]         axis_encrypted_tdata;
    wire [((C_AXIS_DATA_WIDTH / 8)) - 1:0] axis_encrypted_tkeep;
    wire quic_early_header_parse           axis_encrypted_tuser;
    wire                                   axis_encrypted_tvalid;
    wire                                   axis_encrypted_tready;
    wire                                   axis_encrypted_tlast;

    // The previous stage with a register slice added.
    wire [C_AXIS_DATA_WIDTH - 1:0]         axis_encrypted_r_tdata;
    wire [((C_AXIS_DATA_WIDTH / 8)) - 1:0] axis_encrypted_r_tkeep;
    wire quic_early_header_parse           axis_encrypted_r_tuser;
    wire                                   axis_encrypted_r_tvalid;
    wire                                   axis_encrypted_r_tready;
    wire                                   axis_encrypted_r_tlast;

    // The previous stage with the header protection sample extracted
    wire [C_AXIS_DATA_WIDTH - 1:0]         axis_hpsample_tdata;
    wire [((C_AXIS_DATA_WIDTH / 8)) - 1:0] axis_hpsample_tkeep;
    wire quic_early_header_parse           axis_hpsample_tuser;
    wire [5*8-1:0]                         axis_hpsample_hp_mask;
    wire                                   axis_hpsample_tvalid;
    wire                                   axis_hpsample_tready;
    wire                                   axis_hpsample_tlast;

    // After header restoration, pre IP checksum
    wire [C_AXIS_DATA_WIDTH - 1:0]         axis_headersrestored_tdata;
    wire [((C_AXIS_DATA_WIDTH / 8)) - 1:0] axis_headersrestored_tkeep;
    wire [C_AXIS_TUSER_WIDTH-1:0]          axis_headersrestored_tuser;
    wire                                   axis_headersrestored_tvalid;
    wire                                   axis_headersrestored_tready;
    wire                                   axis_headersrestored_tlast;
    
    // After IP checksum, pre UDP checksum
    wire [C_AXIS_DATA_WIDTH - 1:0]         axis_ipchksmd_tdata;
    wire [((C_AXIS_DATA_WIDTH / 8)) - 1:0] axis_ipchksmd_tkeep;
    wire [C_AXIS_TUSER_WIDTH-1:0]          axis_ipchksmd_tuser;
    wire                                   axis_ipchksmd_tvalid;
    wire                                   axis_ipchksmd_tready;
    wire                                   axis_ipchksmd_tlast;

    // Post UDP checksum, before combined with bypass data into output.
    wire [C_AXIS_DATA_WIDTH - 1:0]         axis_udpchksmd_tdata;
    wire [((C_AXIS_DATA_WIDTH / 8)) - 1:0] axis_udpchksmd_tkeep;
    wire [C_AXIS_TUSER_WIDTH-1:0]          axis_udpchksmd_tuser;
    wire                                   axis_udpchksmd_tvalid;
    wire                                   axis_udpchksmd_tready;
    wire                                   axis_udpchksmd_tlast;

    reg is_new_packet;
    reg can_offload_last_from_dma;
    wire can_offload_new_from_dma;

    /// Pipeline, in the order stated above:
    
    trailer_removal #(
        .C_AXIS_DATA_WIDTH (C_AXIS_DATA_WIDTH),
        .C_AXIS_TUSER_WIDTH(C_AXIS_TUSER_WIDTH)
     ) trailer_removal (
        .axis_aclk    (axis_aclk),
        .axis_resetn  (axis_resetn),
        .s_axis_tdata (s_axis_dma_tdata),
        .s_axis_tkeep (s_axis_dma_tkeep),
        .s_axis_tuser (s_axis_dma_tuser),
        .s_axis_tvalid(s_axis_dma_tvalid),
        .s_axis_tready(s_axis_dma_tready),
        .s_axis_tlast (s_axis_dma_tlast),
        .m_axis_tdata (axis_trailerrem_tdata),
        .m_axis_tkeep (axis_trailerrem_tkeep),
        .m_axis_tuser (axis_trailerrem_tuser),
        .m_axis_tvalid(axis_trailerrem_tvalid),
        .m_axis_tready(axis_trailerrem_tready),
        .m_axis_tlast (axis_trailerrem_tlast)
    );

    wire [63:0] trailers_rev = axis_trailerrem_tuser[127:64];
    wire [63:0] trailers = {<<8{trailers_rev}};
    assign can_offload_new_from_dma = trailers[0];

    wire can_offload_from_dma;
    assign can_offload_from_dma = is_new_packet ? can_offload_new_from_dma : can_offload_last_from_dma;
    
    always_ff @(posedge axis_aclk) begin
        if(!axis_resetn) begin
            is_new_packet <= 1'b1;
        end else begin
            if(axis_trailerrem_tvalid && axis_trailerrem_tready) begin
                is_new_packet <= s_axis_dma_tlast;
                can_offload_last_from_dma <= can_offload_from_dma;
            end
        end
    end

    
    axis_switch_0 inc_packet_switch
    (
        .aclk(axis_aclk),
        .aresetn(axis_resetn),
        .s_axis_tdata (axis_trailerrem_tdata),
        .s_axis_tvalid(axis_trailerrem_tvalid),
        .s_axis_tuser (axis_trailerrem_tuser),
        .s_axis_tlast (axis_trailerrem_tlast),
        .s_axis_tkeep (axis_trailerrem_tkeep),
        .s_axis_tready(axis_trailerrem_tready),
        .s_axis_tdest(can_offload_from_dma),

        .m_axis_tdata({ axis_offload_tdata,  axis_bypass_tdata}),
        .m_axis_tvalid({axis_offload_tvalid, axis_bypass_tvalid}),
        .m_axis_tuser({ axis_offload_tuser,  axis_bypass_tuser}),
        .m_axis_tlast({ axis_offload_tlast,  axis_bypass_tlast}),
        .m_axis_tkeep({ axis_offload_tkeep,  axis_bypass_tkeep}),
        .m_axis_tready({axis_offload_tready, axis_bypass_tready})
    );
    
    wire [63:0] offload_trailers_rev = axis_offload_tuser[127:64];
    wire [63:0] offload_trailers = {<<8{offload_trailers_rev}};
    wire [7:0] dcid_length = offload_trailers[15:8];    

    header_extractor #(
        .C_AXIS_DATA_WIDTH (C_AXIS_DATA_WIDTH),
        .C_AXIS_TUSER_WIDTH(C_AXIS_TUSER_WIDTH)
     ) header_extractor (
        .axis_aclk    (axis_aclk),
        .axis_resetn  (axis_resetn),
        .s_axis_tdata (axis_offload_tdata),
        .s_axis_tkeep (axis_offload_tkeep),
        .s_axis_tuser ({(128-8-16)'('0), dcid_length, axis_offload_tuser[15:0]}),
        .s_axis_tvalid(axis_offload_tvalid),
        .s_axis_tready(axis_offload_tready),
        .s_axis_tlast (axis_offload_tlast),
        // Packets received from host are not encrypted or header protected.
        .s_axis_hp_mask('0),
        .m_axis_tdata (axis_noheader_tdata),
        .m_axis_tkeep (axis_noheader_tkeep),
        .m_axis_tuser (axis_noheader_tuser),
        .m_axis_tvalid(axis_noheader_tvalid),
        .m_axis_tready(axis_noheader_tready),
        .m_axis_tlast (axis_noheader_tlast)
    );

    wire [511:0] axis_noheader_r_tuser_tmp;
    assign axis_noheader_r_tuser = quic_early_header_parse'(axis_noheader_r_tuser_tmp);
    axis_register_slice_wide post_header_extract_reg_slice (
        .aclk         (axis_aclk),
        .aresetn      (axis_resetn),
        .s_axis_tvalid(axis_noheader_tvalid),
        .s_axis_tdata (axis_noheader_tdata),
        .s_axis_tkeep (axis_noheader_tkeep),
        .s_axis_tuser (512'(axis_noheader_tuser)),
        .s_axis_tlast (axis_noheader_tlast),
        .s_axis_tready(axis_noheader_tready),
        .m_axis_tvalid(axis_noheader_r_tvalid),
        .m_axis_tdata (axis_noheader_r_tdata),
        .m_axis_tkeep (axis_noheader_r_tkeep),
        .m_axis_tuser (axis_noheader_r_tuser_tmp),
        .m_axis_tlast (axis_noheader_r_tlast),
        .m_axis_tready(axis_noheader_r_tready)
    );

    quic_param_fetch_ip quic_param_fetch (
        .axi_aclk                   (axis_aclk),
        .axi_resetn                 (axis_resetn),
        .s_axil_awvalid             (S_AXI_AWVALID),
        .s_axil_awaddr              (S_AXI_AWADDR),
        .s_axil_awready             (S_AXI_AWREADY),
        .s_axil_wvalid              (S_AXI_WVALID),
        .s_axil_wdata               (S_AXI_WDATA),
        .s_axil_wready              (S_AXI_WREADY),
        .s_axil_bvalid              (S_AXI_BVALID),
        .s_axil_bresp               (S_AXI_BRESP),
        .s_axil_bready              (S_AXI_BREADY),
        .s_axil_arvalid             (S_AXI_ARVALID),
        .s_axil_araddr              (S_AXI_ARADDR),
        .s_axil_arready             (S_AXI_ARREADY),
        .s_axil_rvalid              (S_AXI_RVALID),
        .s_axil_rdata               (S_AXI_RDATA),
        .s_axil_rresp               (S_AXI_RRESP),
        .s_axil_rready              (S_AXI_RREADY),

        .s_axis_tdata               (axis_noheader_r_tdata),
        .s_axis_tkeep               (axis_noheader_r_tkeep),
        .s_axis_tuser               (axis_noheader_r_tuser),
        .s_axis_tvalid              (axis_noheader_r_tvalid),
        .s_axis_tready              (axis_noheader_r_tready),
        .s_axis_tlast               (axis_noheader_r_tlast),
        .m_axis_tdata               (axis_paramfetch_tdata),
        .m_axis_tkeep               (axis_paramfetch_tkeep),
        .m_axis_tuser               (axis_paramfetch_tuser),
        // TODO: Drop packets whose crypto parameter lookup fails!
        // At a minimum, on this outgoing path.
        .m_axis_tuser_lookup_success(),
        .m_axis_tvalid              (axis_paramfetch_tvalid),
        .m_axis_tready              (axis_paramfetch_tready),
        .m_axis_tlast               (axis_paramfetch_tlast)
    );

    quic_encrypt_top #(
        .C_AXIS_DATA_WIDTH(C_AXIS_DATA_WIDTH),
        .DECRYPT          (0)
    ) quic_encrypt (
        .axis_aclk    (axis_aclk),
        .axis_resetn  (axis_resetn),
        .s_axis_tdata (axis_paramfetch_tdata),
        .s_axis_tkeep (axis_paramfetch_tkeep),
        .s_axis_tuser (axis_paramfetch_tuser),
        .s_axis_tvalid(axis_paramfetch_tvalid),
        .s_axis_tready(axis_paramfetch_tready),
        .s_axis_tlast (axis_paramfetch_tlast),
        .m_axis_tdata (axis_encrypted_tdata),
        .m_axis_tkeep (axis_encrypted_tkeep),
        .m_axis_tuser (axis_encrypted_tuser),
        .m_axis_tvalid(axis_encrypted_tvalid),
        .m_axis_tready(axis_encrypted_tready),
        .m_axis_tlast (axis_encrypted_tlast)
    );

    wire [511:0] axis_encrypted_r_tuser_tmp;
    assign axis_encrypted_r_tuser = quic_early_header_parse'(axis_encrypted_r_tuser_tmp);

    axis_register_slice_wide post_encrypt_reg_slice (
        .aclk         (axis_aclk),
        .aresetn      (axis_resetn),
        .s_axis_tvalid(axis_encrypted_tvalid),
        .s_axis_tdata (axis_encrypted_tdata),
        .s_axis_tkeep (axis_encrypted_tkeep),
        .s_axis_tuser (512'(axis_encrypted_tuser)),
        .s_axis_tlast (axis_encrypted_tlast),
        .s_axis_tready(axis_encrypted_tready),
        .m_axis_tvalid(axis_encrypted_r_tvalid),
        .m_axis_tdata (axis_encrypted_r_tdata),
        .m_axis_tkeep (axis_encrypted_r_tkeep),
        .m_axis_tuser (axis_encrypted_r_tuser_tmp),
        .m_axis_tlast (axis_encrypted_r_tlast),
        .m_axis_tready(axis_encrypted_r_tready)
    );

    quic_hp_sample_extract_top #(
        .C_AXIS_DATA_WIDTH(C_AXIS_DATA_WIDTH),
        .C_AXIS_USER_WIDTH($bits(axis_encrypted_r_tuser))
    ) quic_hp_sample_extract_top (
        .axis_clk            (axis_aclk),
        .axis_resetn         (axis_resetn),
        .s_axis_tdata        (axis_encrypted_r_tdata),
        .s_axis_tkeep        (axis_encrypted_r_tkeep),
        .s_axis_tvalid       (axis_encrypted_r_tvalid),
        .s_axis_tready       (axis_encrypted_r_tready),
        // TODO this doesn't make it through the crypto IP.
        // Will need to change it to still output the hp key.
        .s_axis_hp_key       ('1),
        .s_axis_tlast        (axis_encrypted_r_tlast),
        // RFC 9000, 5.4.2, header protection sample as though packet number is
        // full length. If it is less than full length, the first few bytes of
        // payload will be skipped.
        .s_axis_sample_offset(3-axis_encrypted_r_tuser.quic_trunc_packet_number_length),
        .s_axis_tuser        (axis_encrypted_r_tuser),
        .m_axis_tdata        (axis_hpsample_tdata),
        .m_axis_tkeep        (axis_hpsample_tkeep),
        .m_axis_tvalid       (axis_hpsample_tvalid),
        .m_axis_tready       (axis_hpsample_tready),
        .m_axis_tuser        (axis_hpsample_tuser),
        .m_axis_hp_mask      (axis_hpsample_hp_mask),
        .m_axis_tlast        (axis_hpsample_tlast)
    );


    header_reconstructor #(
        .C_AXIS_DATA_WIDTH (C_AXIS_DATA_WIDTH),
        .C_AXIS_TUSER_WIDTH(C_AXIS_TUSER_WIDTH)
    ) header_reconstructor (
        .axis_aclk     (axis_aclk),
        .axis_resetn   (axis_resetn),
        .s_axis_tdata  (axis_hpsample_tdata),
        .s_axis_tkeep  (axis_hpsample_tkeep),
        .s_axis_tuser  (axis_hpsample_tuser),
        .s_axis_tvalid (axis_hpsample_tvalid),
        .s_axis_tready (axis_hpsample_tready),
        .s_axis_tlast  (axis_hpsample_tlast),
        .s_axis_hp_mask(axis_hpsample_hp_mask),
        .m_axis_tdata  (axis_headersrestored_tdata),
        .m_axis_tkeep  (axis_headersrestored_tkeep),
        .m_axis_tuser  (axis_headersrestored_tuser),
        .m_axis_tvalid (axis_headersrestored_tvalid),
        .m_axis_tready (axis_headersrestored_tready),
        .m_axis_tlast  (axis_headersrestored_tlast)
    );
	
    ip_header_calc header_calc
    (
        .axis_aclk(axis_aclk),
        .axis_resetn(axis_resetn),

        .s_axis_tdata (axis_headersrestored_tdata),
        .s_axis_tkeep (axis_headersrestored_tkeep),
        .s_axis_tuser (axis_headersrestored_tuser),
        .s_axis_tvalid(axis_headersrestored_tvalid),
        .s_axis_tready(axis_headersrestored_tready),
        .s_axis_tlast (axis_headersrestored_tlast),

        .m_axis_tdata (axis_ipchksmd_tdata),
        .m_axis_tkeep (axis_ipchksmd_tkeep),
        .m_axis_tuser (axis_ipchksmd_tuser),
        .m_axis_tvalid(axis_ipchksmd_tvalid),
        .m_axis_tready(axis_ipchksmd_tready),
        .m_axis_tlast (axis_ipchksmd_tlast)
    );
    
    udp_checksum_setter_ip
    set_checksum
    (
      .axis_aclk(axis_aclk), 
      .axis_resetn(axis_resetn), 
      
      .s_axis_tdata (axis_ipchksmd_tdata), 
      .s_axis_tkeep (axis_ipchksmd_tkeep), 
      .s_axis_tuser (axis_ipchksmd_tuser), 
      .s_axis_tvalid(axis_ipchksmd_tvalid),
      .s_axis_tready(axis_ipchksmd_tready), 
      .s_axis_tlast (axis_ipchksmd_tlast),

      .m_axis_tdata (axis_udpchksmd_tdata), 
      .m_axis_tkeep (axis_udpchksmd_tkeep), 
      .m_axis_tuser (axis_udpchksmd_tuser), 
      .m_axis_tvalid(axis_udpchksmd_tvalid), 
      .m_axis_tready(axis_udpchksmd_tready), 
      .m_axis_tlast (axis_udpchksmd_tlast)
    );

    axis_switch_merge out_packet_switch
    (
        .aclk(axis_aclk),
        .aresetn(axis_resetn),

        .s_axis_tdata({ axis_udpchksmd_tdata,  axis_bypass_tdata}),
        .s_axis_tvalid({axis_udpchksmd_tvalid, axis_bypass_tvalid}),
        .s_axis_tuser({ axis_udpchksmd_tuser,  {(128-16)'('0), axis_bypass_tuser[15:0]}}),
        .s_axis_tlast({ axis_udpchksmd_tlast,  axis_bypass_tlast}),
        .s_axis_tkeep({ axis_udpchksmd_tkeep,  axis_bypass_tkeep}),
        .s_axis_tready({axis_udpchksmd_tready, axis_bypass_tready}),
        .s_req_suppress('0),

        .m_axis_tdata (m_axis_phy_tdata),
        .m_axis_tvalid(m_axis_phy_tvalid),
        .m_axis_tuser (m_axis_phy_tuser),
        .m_axis_tlast (m_axis_phy_tlast),
        .m_axis_tkeep (m_axis_phy_tkeep),
        .m_axis_tready(m_axis_phy_tready)

    );
endmodule
