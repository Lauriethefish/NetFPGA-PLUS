import quic_conn_structs::*;


/// Packet transmision datapath.
// Current stages:
// 1. Packet classifier: checks whether packets suitable for offload based upon
// a trailer added by the OS.
// 2. Splitter: offload packets bypass system
// 3. Header extraction
// 4. QUIC parameter fetching. (packet data lies in a buffer while this is carried out)
// 5. QUIC encryption.
// 6. QUIC header protection sample extraction and calculation.
// 7. Header reconstruction
// 8. UDP and IP checksum calculation.
// 9. Merger: merge with packets insuitable to be offloaded.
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
    wire                                   axis_noheader_tuser_enable_segment;

    // Previous stage but sent via an AXI register slice to break timing paths.
    wire [C_AXIS_DATA_WIDTH - 1:0]         axis_noheader_r_tdata;
    wire [((C_AXIS_DATA_WIDTH / 8)) - 1:0] axis_noheader_r_tkeep;
    wire quic_early_header_parse           axis_noheader_r_tuser;
    wire                                   axis_noheader_r_tvalid;
    wire                                   axis_noheader_r_tready;
    wire                                   axis_noheader_r_tlast;
    wire                                   axis_noheader_r_tuser_enable_segment;


    wire [C_AXIS_DATA_WIDTH - 1:0]         axis_segment_tdata;
    wire [((C_AXIS_DATA_WIDTH / 8)) - 1:0] axis_segment_tkeep;
    wire quic_early_header_parse           axis_segment_tuser;
    wire                                   axis_segment_tvalid;
    wire                                   axis_segment_tready;
    wire                                   axis_segment_tlast;

    wire [C_AXIS_DATA_WIDTH - 1:0]         axis_segment_out_tdata;
    wire [((C_AXIS_DATA_WIDTH / 8)) - 1:0] axis_segment_out_tkeep;
    wire quic_early_header_parse           axis_segment_out_tuser;
    wire                                   axis_segment_out_tvalid;
    wire                                   axis_segment_out_tready;
    wire                                   axis_segment_out_tlast;

    wire [C_AXIS_DATA_WIDTH - 1:0]         axis_nosegment_tdata;
    wire [((C_AXIS_DATA_WIDTH / 8)) - 1:0] axis_nosegment_tkeep;
    wire quic_early_header_parse           axis_nosegment_tuser;
    wire                                   axis_nosegment_tvalid;
    wire                                   axis_nosegment_tready;
    wire                                   axis_nosegment_tlast;

    wire [C_AXIS_DATA_WIDTH - 1:0]         axis_segmented_merged_tdata;
    wire [((C_AXIS_DATA_WIDTH / 8)) - 1:0] axis_segmented_merged_tkeep;
    wire quic_early_header_parse           axis_segmented_merged_tuser;
    wire                                   axis_segmented_merged_tvalid;
    wire                                   axis_segmented_merged_tready;
    wire                                   axis_segmented_merged_tlast;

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
    wire quic_hp_only_header_parse         axis_encrypted_tuser;
    wire                                   axis_encrypted_tvalid;
    wire                                   axis_encrypted_tready;
    wire                                   axis_encrypted_tlast;

    // The previous stage with a register slice added.
    wire [C_AXIS_DATA_WIDTH - 1:0]         axis_encrypted_r_tdata;
    wire [((C_AXIS_DATA_WIDTH / 8)) - 1:0] axis_encrypted_r_tkeep;
    wire quic_hp_only_header_parse         axis_encrypted_r_tuser;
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

    wire enable_segment = offload_trailers[1];

    header_extractor #(
        .C_AXIS_DATA_WIDTH (C_AXIS_DATA_WIDTH),
        .C_AXIS_TUSER_WIDTH(1)
     ) header_extractor (
        .axis_aclk    (axis_aclk),
        .axis_resetn  (axis_resetn),
        .s_axis_tdata (axis_offload_tdata),
        .s_axis_tkeep (axis_offload_tkeep),
        .s_axis_tuser_packet_size(axis_offload_tuser[15:0]),
        .s_axis_tuser_dcid_length(dcid_length),
        .s_axis_tuser_generic(enable_segment),
        .s_axis_tvalid(axis_offload_tvalid),
        .s_axis_tready(axis_offload_tready),
        .s_axis_tlast (axis_offload_tlast),
        // Packets received from host are not encrypted or header protected.
        .s_axis_hp_mask('0),
        .m_axis_tdata (axis_noheader_tdata),
        .m_axis_tkeep (axis_noheader_tkeep),
        .m_axis_tuser (axis_noheader_tuser),
        .m_axis_tuser_generic(axis_noheader_tuser_enable_segment),
        .m_axis_tvalid(axis_noheader_tvalid),
        .m_axis_tready(axis_noheader_tready),
        .m_axis_tlast (axis_noheader_tlast)
    );

    wire [511:0] axis_noheader_r_tuser_tmp;
    assign axis_noheader_r_tuser = quic_early_header_parse'(axis_noheader_r_tuser_tmp[$bits(quic_early_header_parse)-1:0]);
    assign axis_noheader_r_tuser_enable_segment = axis_noheader_r_tuser_tmp[$bits(quic_early_header_parse)];

    axis_register_slice_wide post_header_extract_reg_slice (
        .aclk         (axis_aclk),
        .aresetn      (axis_resetn),
        .s_axis_tvalid(axis_noheader_tvalid),
        .s_axis_tdata (axis_noheader_tdata),
        .s_axis_tkeep (axis_noheader_tkeep),
        .s_axis_tuser (512'({axis_noheader_tuser_enable_segment, axis_noheader_tuser})),
        .s_axis_tlast (axis_noheader_tlast),
        .s_axis_tready(axis_noheader_tready),
        .m_axis_tvalid(axis_noheader_r_tvalid),
        .m_axis_tdata (axis_noheader_r_tdata),
        .m_axis_tkeep (axis_noheader_r_tkeep),
        .m_axis_tuser (axis_noheader_r_tuser_tmp),
        .m_axis_tlast (axis_noheader_r_tlast),
        .m_axis_tready(axis_noheader_r_tready)
    );

    axis_switch_wide segment_packet_switch
    (
        .aclk(axis_aclk),
        .aresetn(axis_resetn),
        .s_axis_tdata (axis_noheader_r_tdata),
        .s_axis_tvalid(axis_noheader_r_tvalid),
        .s_axis_tuser (axis_noheader_r_tuser),
        .s_axis_tlast (axis_noheader_r_tlast),
        .s_axis_tkeep (axis_noheader_r_tkeep),
        .s_axis_tready(axis_noheader_r_tready),
        .s_axis_tdest (axis_noheader_r_tuser_enable_segment),

        .m_axis_tdata({ axis_segment_tdata,  axis_nosegment_tdata}),
        .m_axis_tvalid({axis_segment_tvalid, axis_nosegment_tvalid}),
        .m_axis_tuser({ axis_segment_tuser,  axis_nosegment_tuser}),
        .m_axis_tlast({ axis_segment_tlast,  axis_nosegment_tlast}),
        .m_axis_tkeep({ axis_segment_tkeep,  axis_nosegment_tkeep}),
        .m_axis_tready({axis_segment_tready, axis_nosegment_tready})
    );

    /*
    assign axis_segment_tready = '1;
    assign axis_segment_out_tvalid = 0;
    assign axis_segment_out_tdata = 0;
    assign axis_segment_out_tkeep = 0;
    assign axis_segment_out_tuser = 0;
    assign axis_segment_out_tlast = 0;
    */

    quic_segment_top #(
        .C_AXIS_DATA_WIDTH (C_AXIS_DATA_WIDTH)
    ) quic_segment (
        .axis_aclk    (axis_aclk),
        .axis_resetn  (axis_resetn),
        .s_axis_tdata (axis_segment_tdata),
        .s_axis_tkeep (axis_segment_tkeep),
        .s_axis_tuser (axis_segment_tuser),
        .s_axis_tvalid(axis_segment_tvalid),
        .s_axis_tready(axis_segment_tready),
        .s_axis_tlast (axis_segment_tlast),
        .m_axis_tdata (axis_segment_out_tdata),
        .m_axis_tkeep (axis_segment_out_tkeep),
        .m_axis_tuser (axis_segment_out_tuser),
        .m_axis_tvalid(axis_segment_out_tvalid),
        .m_axis_tready(axis_segment_out_tready),
        .m_axis_tlast (axis_segment_out_tlast)
    );

    axis_switch_merge_wide post_segment_packet_switch
    (
        .aclk(axis_aclk),
        .aresetn(axis_resetn),

        .s_axis_tdata({ axis_segment_out_tdata,  axis_nosegment_tdata}),
        .s_axis_tvalid({axis_segment_out_tvalid, axis_nosegment_tvalid}),
        .s_axis_tuser({ axis_segment_out_tuser,  axis_nosegment_tuser}),
        .s_axis_tlast({ axis_segment_out_tlast,  axis_nosegment_tlast}),
        .s_axis_tkeep({ axis_segment_out_tkeep,  axis_nosegment_tkeep}),
        .s_axis_tready({axis_segment_out_tready, axis_nosegment_tready}),
        .s_req_suppress('0),

        .m_axis_tdata (axis_segmented_merged_tdata),
        .m_axis_tvalid(axis_segmented_merged_tvalid),
        .m_axis_tuser (axis_segmented_merged_tuser),
        .m_axis_tlast (axis_segmented_merged_tlast),
        .m_axis_tkeep (axis_segmented_merged_tkeep),
        .m_axis_tready(axis_segmented_merged_tready)
    );
    

    // Small datapath split here:
    // - Store packet data in a buffer.
    // - Send the DCID and its length to the connection table IP to fetch
    // connection parameters.
    wire s_axis_lkup_tready;
    wire s_axis_pkt_buf_tready;
    reg is_first_transfer;
    wire axis_encrypt_tready;
    wire full_packet_no_valid;

    assign axis_segmented_merged_tready = (s_axis_lkup_tready || (!is_first_transfer))
        && s_axis_pkt_buf_tready;

    always_ff @(posedge axis_aclk) begin
        if(~axis_resetn) begin
            is_first_transfer <= 1;
        end else begin
            if(axis_segmented_merged_tready && axis_segmented_merged_tvalid) begin
                is_first_transfer <= axis_segmented_merged_tlast;
            end
        end
    end

    wire quic_conn_key s_axis_lkup_tdata = quic_conn_key'{
        quic_dcid: axis_segmented_merged_tuser.quic_dcid,
        quic_dcid_length_bytes: axis_segmented_merged_tuser.quic_dcid_length
    };

    wire quic_conn_lookup_result m_axis_lkup_tdata;
    wire                         m_axis_lkup_tvalid;
    wire                         m_axis_lkup_tready;

    wire quic_packet_num_update_req s_axis_pktnum_update_tdata;
    wire                            s_axis_pktnum_update_tvalid;
    wire                            s_axis_pktnum_update_tready;

    quic_conntable quic_conntable (
        .aclk                       (axis_aclk),
        .aresetn                    (axis_resetn),
        .s_axis_lkup_tdata          (s_axis_lkup_tdata),
        .s_axis_lkup_tvalid         (axis_segmented_merged_tvalid && is_first_transfer && s_axis_pkt_buf_tready),
        .s_axis_lkup_tready         (s_axis_lkup_tready),
        .m_axis_lkup_tdata          (m_axis_lkup_tdata),
        .m_axis_lkup_tvalid         (m_axis_lkup_tvalid),
        .m_axis_lkup_tready         (m_axis_lkup_tready),

        .s_axis_pktnum_update_tdata (s_axis_pktnum_update_tdata),
        .s_axis_pktnum_update_tvalid(s_axis_pktnum_update_tvalid),
        .s_axis_pktnum_update_tready(s_axis_pktnum_update_tready),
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
        .s_axil_rready              (S_AXI_RREADY)
    );

    // Compute full QUIC packet number and writeback into table.

    wire quic_early_header_parse axis_paramfetch_early_tuser;
    reg post_buffer_is_new_packet;

    always_ff @(posedge axis_aclk) begin
        if(!axis_resetn) begin
            post_buffer_is_new_packet <= 1;
        end else begin
            if(axis_encrypt_tready && (!post_buffer_is_new_packet || full_packet_no_valid) &&
                axis_paramfetch_tvalid) begin
                post_buffer_is_new_packet <= axis_paramfetch_tlast;
            end
        end
    end

    packet_buffer #(
        .C_AXIS_DATA_WIDTH (C_AXIS_DATA_WIDTH),
        .C_AXIS_TUSER_WIDTH($bits(quic_early_header_parse))
     ) packet_buffer (
        .axis_aclk    (axis_aclk),
        .axis_aresetn (axis_resetn),
        .s_axis_tdata (axis_segmented_merged_tdata),
        .s_axis_tkeep (axis_segmented_merged_tkeep),
        .s_axis_tuser (axis_segmented_merged_tuser),
        .s_axis_tvalid(axis_segmented_merged_tvalid &&
            (!is_first_transfer || s_axis_lkup_tready)),
        .s_axis_tlast (axis_segmented_merged_tlast),
        .s_axis_tready(s_axis_pkt_buf_tready),
        .m_axis_tdata (axis_paramfetch_tdata),
        .m_axis_tkeep (axis_paramfetch_tkeep),
        .m_axis_tuser (axis_paramfetch_early_tuser),
        .m_axis_tvalid(axis_paramfetch_tvalid),
        .m_axis_tlast (axis_paramfetch_tlast),
        // Accept from buffer only if have full packet number, assuming this is the first transfer in a packet.
        .m_axis_tready(axis_encrypt_tready && (!post_buffer_is_new_packet || (full_packet_no_valid && s_axis_pktnum_update_tready)))
    );

    // Small FIFO to store packet number before response generated from conntable.
    // TODO: Size appropriately based upon latency of conntable.

    wire [31:0] fifo_trunc_packet_num;
    wire [1:0]  fifo_trunc_packet_num_length;
    xpm_fifo_sync # (
       .FIFO_WRITE_DEPTH    (32),
       // 32 bit truncated packet number, +2 bits indicating the length that was stored.
       .WRITE_DATA_WIDTH    (32+2),
       .READ_DATA_WIDTH     (32+2),
       .PROG_FULL_THRESH    (32 - 5),
       .READ_MODE           ("FWFT"),
       .FIFO_READ_LATENCY   (0)
    ) packet_num_fifo (
       .sleep            (1'b0),
       .rst              (!axis_resetn),
       .wr_clk           (axis_aclk),
       .wr_en            (axis_segmented_merged_tvalid && axis_segmented_merged_tready && is_first_transfer),
       .din              ({
            axis_segmented_merged_tuser.quic_trunc_packet_number,
            axis_segmented_merged_tuser.quic_trunc_packet_number_length
        }),
       .rd_en            (m_axis_lkup_tvalid && m_axis_lkup_tready),
       .dout             ({fifo_trunc_packet_num, fifo_trunc_packet_num_length}),
       .injectsbiterr    (1'b0),
       .injectdbiterr    (1'b0)
    );

    wire [61:0] full_packet_no;
    wire quic_crypto_params post_packet_no_calc_params;
    wire [CONN_SLOTID_SIZE-1:0] post_packet_no_calc_slot_idx;

    wire packet_no_calc_tready;
    assign m_axis_lkup_tready = packet_no_calc_tready;
    quic_packet_number_calc 
    #(
        .C_AXIS_TUSER_WIDTH($bits(m_axis_lkup_tdata.value.crypto_params)+$bits(m_axis_lkup_tdata.value.slot_idx))
    )
    packet_number_calc (
        .clk             (axis_aclk),
        .reset           (~axis_resetn),
        .s_axis_tready                (packet_no_calc_tready),
        .s_axis_tvalid                (m_axis_lkup_tvalid),
        .s_axis_tdata_truncated_pn    (fifo_trunc_packet_num),
        .s_axis_tdata_packet_no_length(fifo_trunc_packet_num_length),
        .s_axis_tdata_largest_pn      (m_axis_lkup_tdata.most_recent_packet_num),
        .s_axis_tuser  ({m_axis_lkup_tdata.value.crypto_params, m_axis_lkup_tdata.value.slot_idx}),
        .m_axis_tdata  (full_packet_no),
        .m_axis_tvalid (full_packet_no_valid),
        .m_axis_tuser  ({post_packet_no_calc_params, post_packet_no_calc_slot_idx}),
        .m_axis_tready (post_buffer_is_new_packet && axis_paramfetch_tvalid
            && axis_encrypt_tready && s_axis_pktnum_update_tready)
    );

    assign s_axis_pktnum_update_tdata = '{
        slot_idx: post_packet_no_calc_slot_idx,
        packet_num_successfully_decrypted: full_packet_no
    };

    assign s_axis_pktnum_update_tvalid = full_packet_no_valid && post_buffer_is_new_packet && axis_paramfetch_tvalid
        && axis_encrypt_tready;

    
    assign axis_paramfetch_tuser = '{
        early_parse: axis_paramfetch_early_tuser,
        crypto_params: '{
            key: post_packet_no_calc_params.key,
            packet_protection_iv: post_packet_no_calc_params.packet_protection_iv
                ^ 96'(full_packet_no),
            header_protection: post_packet_no_calc_params.header_protection
        }
    };

    quic_encrypt_top #(
        .C_AXIS_DATA_WIDTH(C_AXIS_DATA_WIDTH),
        .DECRYPT          (0)
    ) quic_encrypt (
        .axis_aclk    (axis_aclk),
        .axis_resetn  (axis_resetn),
        .s_axis_tdata (axis_paramfetch_tdata),
        .s_axis_tkeep (axis_paramfetch_tkeep),
        .s_axis_tuser (axis_paramfetch_tuser),
        .s_axis_tvalid(axis_paramfetch_tvalid && 
            (!post_buffer_is_new_packet || (full_packet_no_valid
            && s_axis_pktnum_update_tready))),
        .s_axis_tready(axis_encrypt_tready),
        .s_axis_tlast (axis_paramfetch_tlast),
        .m_axis_tdata (axis_encrypted_tdata),
        .m_axis_tkeep (axis_encrypted_tkeep),
        .m_axis_tuser (axis_encrypted_tuser),
        .m_axis_tvalid(axis_encrypted_tvalid),
        .m_axis_tready(axis_encrypted_tready),
        .m_axis_tlast (axis_encrypted_tlast)
    );

    axis_register_slice_post_encry post_encrypt_reg_slice (
        .aclk         (axis_aclk),
        .aresetn      (axis_resetn),
        .s_axis_tvalid(axis_encrypted_tvalid),
        .s_axis_tdata (axis_encrypted_tdata),
        .s_axis_tkeep (axis_encrypted_tkeep),
        .s_axis_tuser (axis_encrypted_tuser),
        .s_axis_tlast (axis_encrypted_tlast),
        .s_axis_tready(axis_encrypted_tready),
        .m_axis_tvalid(axis_encrypted_r_tvalid),
        .m_axis_tdata (axis_encrypted_r_tdata),
        .m_axis_tkeep (axis_encrypted_r_tkeep),
        .m_axis_tuser (axis_encrypted_r_tuser),
        .m_axis_tlast (axis_encrypted_r_tlast),
        .m_axis_tready(axis_encrypted_r_tready)
    );

    quic_hp_sample_extract_top #(
        .C_AXIS_DATA_WIDTH(C_AXIS_DATA_WIDTH),
        .C_AXIS_USER_WIDTH($bits(quic_early_header_parse))
    ) quic_hp_sample_extract_top (
        .axis_clk            (axis_aclk),
        .axis_resetn         (axis_resetn),
        .s_axis_tdata        (axis_encrypted_r_tdata),
        .s_axis_tkeep        (axis_encrypted_r_tkeep),
        .s_axis_tvalid       (axis_encrypted_r_tvalid),
        .s_axis_tready       (axis_encrypted_r_tready),
        .s_axis_hp_key       (axis_encrypted_r_tuser.hp_key),
        .s_axis_tlast        (axis_encrypted_r_tlast),
        // RFC 9000, 5.4.2, header protection sample as though packet number is
        // full length. If it is less than full length, the first few bytes of
        // payload will be skipped.
        .s_axis_sample_offset(3-axis_encrypted_r_tuser.early_parse.quic_trunc_packet_number_length),
        .s_axis_tuser        (axis_encrypted_r_tuser.early_parse),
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
