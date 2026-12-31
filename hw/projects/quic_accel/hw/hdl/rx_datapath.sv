import quic_conn_structs::*;
import inter_structs::*;

// Incoming packets go through the following processing stages:
// TODO: Verify checksum when packet received.
// TODO: Dropping packets not matching params but matching DCID.

// 1. Packet classification, to check whether they are QUIC 1-RTT.
// 2. DCID extraction.
// 3. Connection parameter lookup.
// 4. Header protection mask computation
// 5. Header extraction.
// 6. Packet unprotection.
// 7. Header reconstruction.
module rx_datapath
#(
    // Slave AXI parameters
    parameter C_S_AXI_DATA_WIDTH    = 32,          
    parameter C_S_AXI_ADDR_WIDTH    = 32,          

    // Master AXI Stream Data Width
    parameter C_AXIS_DATA_WIDTH=512,
    parameter C_AXIS_TUSER_WIDTH=128,

    parameter QUIC_DCID_LENGTH_BYTES=8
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

    output reg [31:0] axis_offload_count,
    output reg [31:0] m_axis_dcid_count,
    output reg [31:0] s_axis_lkup_count,
    output reg [31:0] m_axis_lkup_count,
    output reg [31:0] s_axis_pktnum_update_count,
    output reg [31:0] s_axis_sample_extract_count,
    output reg [31:0] m_axis_sample_extract_count,
    output reg [31:0] m_axis_buf_count,
    output reg [31:0] m_axis_header_extract_count,
    output reg [31:0] m_axis_header_extract_r_count,
    output reg [31:0] m_axis_bypass_count,
    output reg [31:0] m_axis_offload_res_count,
    output reg [31:0] s_axis_encrypt_count,
    output reg [31:0] axis_encrypted_count,
    output reg [31:0] axis_encrypted_output_count,
    output reg [31:0] axis_encrypted_lookup_count,
    output reg [31:0] axis_encrypted_r_count,
    output reg [31:0] axis_pn_update_tready_count,


    // Input interface from physical reception (CMAC)
    input [C_AXIS_DATA_WIDTH - 1:0]           s_axis_phy_tdata,
    input [((C_AXIS_DATA_WIDTH / 8)) - 1:0]   s_axis_phy_tkeep,
    input [C_AXIS_TUSER_WIDTH-1:0]            s_axis_phy_tuser,
    input                                     s_axis_phy_tvalid,
    output                                    s_axis_phy_tready,
    input                                     s_axis_phy_tlast,

    // Output interface to the DMA
    output [C_AXIS_DATA_WIDTH - 1:0]           m_axis_dma_tdata,
    output [((C_AXIS_DATA_WIDTH / 8)) - 1:0]   m_axis_dma_tkeep,
    output [C_AXIS_TUSER_WIDTH-1:0]            m_axis_dma_tuser,
    output                                     m_axis_dma_tvalid,
    input                                      m_axis_dma_tready,
    output                                     m_axis_dma_tlast
);

    wire [C_AXIS_DATA_WIDTH-1:0]   axis_offload_tdata;
    wire [C_AXIS_DATA_WIDTH/8-1:0] axis_offload_tkeep;
    wire                           axis_offload_tvalid;
    wire                           axis_offload_tready;
    wire                           axis_offload_tlast;
    wire [C_AXIS_TUSER_WIDTH-1:0]  axis_offload_tuser;

    wire s_axis_dcidlookup_tready;
    wire s_axis_buffer_tready;
    wire s_axis_dcidlookup_tvalid;
    wire s_axis_buffer_tvalid;

    wire [QUIC_DCID_LENGTH_BYTES*8-1:0] m_dcid_axis_tdata;
    wire                                m_dcid_axis_tvalid;
    wire                                m_dcid_axis_tready;

    wire quic_conn_key                  s_axis_lkup_tdata;
    wire                                s_axis_lkup_tvalid;
    wire                                s_axis_lkup_tready;

    wire quic_conn_lookup_result          m_axis_lkup_tdata;
    wire                                  m_axis_lkup_tvalid;
    wire                                  m_axis_lkup_tready;

    wire quic_packet_num_update_req       s_axis_pktnum_update_tdata;
    wire                                  s_axis_pktnum_update_tvalid;
    wire                                  s_axis_pktnum_update_tready;

    wire [C_AXIS_DATA_WIDTH-1:0]                                  s_axis_sample_extract_tdata;
    wire [C_AXIS_DATA_WIDTH/8-1:0]                                s_axis_sample_extract_tkeep;
    wire                                                          s_axis_sample_extract_tvalid;
    wire                                                          s_axis_sample_extract_tready;
    wire                                                          s_axis_sample_extract_tlast;
    wire [C_AXIS_TUSER_WIDTH-1:0]                                 s_axis_sample_extract_tuser;

    wire [C_AXIS_DATA_WIDTH-1:0]                                  m_axis_sample_extract_tdata;
    wire [C_AXIS_DATA_WIDTH/8-1:0]                                m_axis_sample_extract_tkeep;
    wire [5*8-1:0]                                                m_axis_sample_extract_hp_mask;
    wire                                                          m_axis_sample_extract_tvalid;
    wire                                                          m_axis_sample_extract_tready;
    wire                                                          m_axis_sample_extract_tlast;
    wire [C_AXIS_TUSER_WIDTH-1:0]                                 m_axis_sample_extract_tuser;

    wire [C_AXIS_DATA_WIDTH-1:0]   m_axis_buf_tdata;
    wire [C_AXIS_DATA_WIDTH/8-1:0] m_axis_buf_tkeep;
    wire                           m_axis_buf_tvalid;
    wire                           m_axis_buf_tready;
    wire                           m_axis_buf_tlast;
    wire [C_AXIS_TUSER_WIDTH-1:0]  m_axis_buf_tuser;

    wire [C_AXIS_DATA_WIDTH-1:0]                                  m_axis_header_extract_tdata;
    wire [C_AXIS_DATA_WIDTH/8-1:0]                                m_axis_header_extract_tkeep;
    wire                                                          m_axis_header_extract_tvalid;
    wire                                                          m_axis_header_extract_tready;
    wire                                                          m_axis_header_extract_tlast;
    wire quic_early_header_parse                                  m_axis_header_extract_tuser;

    wire [C_AXIS_DATA_WIDTH-1:0]                                  m_axis_header_extract_r_tdata;
    wire [C_AXIS_DATA_WIDTH/8-1:0]                                m_axis_header_extract_r_tkeep;
    wire                                                          m_axis_header_extract_r_tvalid;
    wire                                                          m_axis_header_extract_r_tready;
    wire                                                          m_axis_header_extract_r_tlast;
    wire quic_early_header_parse                                  m_axis_header_extract_r_tuser;

    wire [C_AXIS_DATA_WIDTH-1:0]   axis_bypass_tdata;
    wire [C_AXIS_DATA_WIDTH/8-1:0] axis_bypass_tkeep;
    wire                           axis_bypass_tvalid;
    wire                           axis_bypass_tready;
    wire                           axis_bypass_tlast;
    wire [C_AXIS_TUSER_WIDTH-1:0]  axis_bypass_tuser;

    wire [C_AXIS_DATA_WIDTH-1:0]   axis_offload_res_tdata;
    wire [C_AXIS_DATA_WIDTH/8-1:0] axis_offload_res_tkeep;
    wire                           axis_offload_res_tvalid;
    wire                           axis_offload_res_tready;
    wire                           axis_offload_res_tlast;
    wire [C_AXIS_TUSER_WIDTH-1:0]  axis_offload_res_tuser;


    // First pipeline stage: check whether packets plausible for offload.
    // (i.e. UDP)
    // incoming_filter is a combinational module, so buffer its output for
    // the duration of each packet.

    reg  is_new_phy_packet;
    wire is_offloadable_comb;
    reg  is_offloadable_r;
    wire can_offload_from_phy;
    assign can_offload_from_phy = is_new_phy_packet ? is_offloadable_comb : is_offloadable_r;

    incoming_filter #(
        .C_AXIS_DATA_WIDTH     (C_AXIS_DATA_WIDTH),
        .C_AXIS_TUSER_WIDTH    (C_AXIS_TUSER_WIDTH),
        .QUIC_DCID_LENGTH_BYTES(QUIC_DCID_LENGTH_BYTES)
     ) incoming_filter (
        .s_axis_tdata  (s_axis_phy_tdata),
        .s_axis_tuser  (s_axis_phy_tuser),
        .is_offloadable(is_offloadable_comb)
    );

    always_ff @(posedge axis_aclk) begin
        if(!axis_resetn) begin
            is_new_phy_packet <= 1;
            is_offloadable_r <= 0;
        end else begin
            if(s_axis_phy_tready && s_axis_phy_tvalid) begin
                if(is_new_phy_packet) begin
                    is_offloadable_r <= is_offloadable_comb;
                end

                is_new_phy_packet <= s_axis_phy_tlast;
            end
        end
    end

    // Pass to AXI packet switch to bypass the datapath.
    axis_switch_0 inc_packet_switch
    (
        .aclk(axis_aclk),
        .aresetn(axis_resetn),
        .s_axis_tdata (s_axis_phy_tdata),
        .s_axis_tvalid(s_axis_phy_tvalid),
        .s_axis_tuser (s_axis_phy_tuser),
        .s_axis_tlast (s_axis_phy_tlast),
        .s_axis_tkeep (s_axis_phy_tkeep),
        .s_axis_tready(s_axis_phy_tready),
        .s_axis_tdest (can_offload_from_phy),

        .m_axis_tdata({ axis_offload_tdata,  axis_bypass_tdata}),
        .m_axis_tvalid({axis_offload_tvalid, axis_bypass_tvalid}),
        .m_axis_tuser({ axis_offload_tuser,  axis_bypass_tuser}),
        .m_axis_tlast({ axis_offload_tlast,  axis_bypass_tlast}),
        .m_axis_tkeep({ axis_offload_tkeep,  axis_bypass_tkeep}),
        .m_axis_tready({axis_offload_tready, axis_bypass_tready})
    );

    // Stage 2: early DCID extraction

    // Handle split of AXI stream into DCID lookup and packet buffer.
    // TODO: AXI violation.
    assign s_axis_buffer_tvalid = axis_offload_tvalid && s_axis_dcidlookup_tready;
    assign s_axis_dcidlookup_tvalid = axis_offload_tvalid && s_axis_buffer_tready;
    assign axis_offload_tready = s_axis_dcidlookup_tready && s_axis_buffer_tready;


    early_dcid_lookup #(
        .C_AXIS_DATA_WIDTH (C_AXIS_DATA_WIDTH),
        .C_AXIS_TUSER_WIDTH(C_AXIS_TUSER_WIDTH),
        .DCID_LENGTH       (QUIC_DCID_LENGTH_BYTES)
     ) early_dcid_lookup (
        .axis_aclk         (axis_aclk),
        .axis_aresetn      (axis_resetn),
        .s_axis_tdata      (axis_offload_tdata),
        .s_axis_tkeep      (axis_offload_tkeep),
        .s_axis_tuser      (axis_offload_tuser),
        .s_axis_tvalid     (s_axis_dcidlookup_tvalid),
        .s_axis_tlast      (axis_offload_tlast),
        .s_axis_tready     (s_axis_dcidlookup_tready),
        .m_dcid_axis_tdata (m_dcid_axis_tdata),
        .m_dcid_axis_tvalid(m_dcid_axis_tvalid),
        .m_dcid_axis_tready(m_dcid_axis_tready)
    );

    packet_buffer #(
        .C_AXIS_DATA_WIDTH (C_AXIS_DATA_WIDTH),
        .C_AXIS_TUSER_WIDTH(C_AXIS_TUSER_WIDTH)
     ) packet_buffer (
        .axis_aclk    (axis_aclk),
        .axis_aresetn (axis_resetn),
        .s_axis_tdata (axis_offload_tdata),
        .s_axis_tkeep (axis_offload_tkeep),
        .s_axis_tuser (axis_offload_tuser),
        .s_axis_tvalid(s_axis_buffer_tvalid),
        .s_axis_tlast (axis_offload_tlast),
        .s_axis_tready(s_axis_buffer_tready),
        .m_axis_tdata (m_axis_buf_tdata),
        .m_axis_tkeep (m_axis_buf_tkeep),
        .m_axis_tuser (m_axis_buf_tuser),
        .m_axis_tvalid(m_axis_buf_tvalid),
        .m_axis_tlast (m_axis_buf_tlast),
        .m_axis_tready(m_axis_buf_tready)
    );

    // Stage 3: connection parameter lookup
    localparam DCID_SHIFT_OFFSET_BITS=(20-QUIC_DCID_LENGTH_BYTES)*8;

    wire [160-1:0] s_axis_lkup_tdata_dcid = {m_dcid_axis_tdata, DCID_SHIFT_OFFSET_BITS'('0)};
    assign s_axis_lkup_tdata = '{
        quic_dcid: s_axis_lkup_tdata_dcid,
        quic_dcid_length_bytes: QUIC_DCID_LENGTH_BYTES
    };

    assign s_axis_lkup_tvalid = m_dcid_axis_tvalid;
    assign m_dcid_axis_tready = s_axis_lkup_tready;

    quic_conntable quic_conntable (
        .aclk                       (axis_aclk),
        .aresetn                    (axis_resetn),
        .s_axis_lkup_tdata          (s_axis_lkup_tdata),
        .s_axis_lkup_tvalid         (s_axis_lkup_tvalid),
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

    // Stage 4: header protection sampling

    // At this stage: the output from the buffer and the connection parameters
    // post lookup move in lockstep.

    wire [6:0] s_axis_sample_offset = $bits(udp_header)/8
        +1
        +QUIC_DCID_LENGTH_BYTES
        +4;

    reg is_first_transfer_from_buf;

    always_ff @(posedge axis_aclk) begin
        if(!axis_resetn) begin
            is_first_transfer_from_buf <= 1;
        end else begin
            if(m_axis_buf_tready && m_axis_buf_tvalid) begin
                is_first_transfer_from_buf <= m_axis_buf_tlast;
            end
        end
    end

    assign s_axis_sample_extract_tdata = m_axis_buf_tdata;
    assign s_axis_sample_extract_tuser = m_axis_buf_tuser;
    assign s_axis_sample_extract_tkeep = m_axis_buf_tkeep;
    assign s_axis_sample_extract_tlast = m_axis_buf_tlast;
    assign s_axis_sample_extract_tvalid = (m_axis_lkup_tvalid || !is_first_transfer_from_buf) && m_axis_buf_tvalid;
    assign m_axis_buf_tready = s_axis_sample_extract_tready && (m_axis_lkup_tvalid || !is_first_transfer_from_buf);
    assign m_axis_lkup_tready = s_axis_sample_extract_tready && m_axis_buf_tvalid && is_first_transfer_from_buf;

    quic_hp_sample_extract #(
        .C_AXIS_DATA_WIDTH(C_AXIS_DATA_WIDTH),
        .C_AXIS_USER_WIDTH(C_AXIS_TUSER_WIDTH)
     ) quic_hp_sample_extract (
        .axis_clk            (axis_aclk),
        .axis_resetn         (axis_resetn),
        .s_axis_tdata        (s_axis_sample_extract_tdata),
        .s_axis_tkeep        (s_axis_sample_extract_tkeep),
        .s_axis_tvalid       (s_axis_sample_extract_tvalid),
        .s_axis_tready       (s_axis_sample_extract_tready),
        .s_axis_hp_key       (m_axis_lkup_tdata.value.crypto_params.header_protection),
        .s_axis_tlast        (s_axis_sample_extract_tlast),
        .s_axis_sample_offset(s_axis_sample_offset),
        .s_axis_tuser        (s_axis_sample_extract_tuser),
        .m_axis_tdata        (m_axis_sample_extract_tdata),
        .m_axis_tkeep        (m_axis_sample_extract_tkeep),
        .m_axis_tvalid       (m_axis_sample_extract_tvalid),
        .m_axis_tready       (m_axis_sample_extract_tready),
        .m_axis_tuser        (m_axis_sample_extract_tuser),
        .m_axis_hp_mask      (m_axis_sample_extract_hp_mask),
        .m_axis_tlast        (m_axis_sample_extract_tlast)
    );

    // At this stage: the parameter lookup result is stored in a FIFO
    // until it is needed later upon payload protection.
    wire quic_conn_lookup_result fifo_lkup_tdata;
    wire fifo_rd_en;

    xpm_fifo_sync # (
       .FIFO_WRITE_DEPTH    (16),
       // 32 bit truncated packet number, +2 bits indicating the length that was stored.
       .WRITE_DATA_WIDTH    ($bits(m_axis_lkup_tdata)),
       .READ_DATA_WIDTH     ($bits(m_axis_lkup_tdata)),
       .READ_MODE           ("FWFT"),
       .FIFO_READ_LATENCY   (0)
    ) packet_num_fifo (
       .sleep            (1'b0),
       .rst              (!axis_resetn),
       .wr_clk           (axis_aclk),
       .wr_en            (m_axis_lkup_tready && m_axis_lkup_tvalid),
       .din              (m_axis_lkup_tdata),
       .rd_en            (fifo_rd_en),
       .dout             (fifo_lkup_tdata),
       .injectsbiterr    (1'b0),
       .injectdbiterr    (1'b0)
    );


    // Stage 5: header removal.


    header_extractor #(
        .C_AXIS_DATA_WIDTH (C_AXIS_DATA_WIDTH),
        .C_AXIS_TUSER_WIDTH(0)
     ) header_extractor (
        .axis_aclk     (axis_aclk),
        .axis_resetn   (axis_resetn),
        .s_axis_tdata  (m_axis_sample_extract_tdata),
        .s_axis_tkeep  (m_axis_sample_extract_tkeep),
        .s_axis_tuser_packet_size(m_axis_sample_extract_tuser[15:0]),
        .s_axis_tuser_dcid_length(8'(QUIC_DCID_LENGTH_BYTES)),
        .s_axis_tuser_generic('0),
        .s_axis_hp_mask(m_axis_sample_extract_hp_mask),
        .s_axis_tvalid (m_axis_sample_extract_tvalid),
        .s_axis_tready (m_axis_sample_extract_tready),
        .s_axis_tlast  (m_axis_sample_extract_tlast),
        .m_axis_tdata  (m_axis_header_extract_tdata),
        .m_axis_tkeep  (m_axis_header_extract_tkeep),
        .m_axis_tuser  (m_axis_header_extract_tuser),
        .m_axis_tuser_generic(),
        .m_axis_tvalid (m_axis_header_extract_tvalid),
        .m_axis_tready (m_axis_header_extract_tready),
        .m_axis_tlast  (m_axis_header_extract_tlast)
    );


    // Then apply an AXI register slice to break critical timing paths

    wire [511:0] m_axis_header_extract_r_tuser_tmp;
    assign m_axis_header_extract_r_tuser = quic_early_header_parse'(m_axis_header_extract_r_tuser_tmp);
    axis_register_slice_wide post_header_extract_reg_slice (
        .aclk         (axis_aclk),
        .aresetn      (axis_resetn),
        .s_axis_tvalid(m_axis_header_extract_tvalid),
        .s_axis_tdata (m_axis_header_extract_tdata),
        .s_axis_tkeep (m_axis_header_extract_tkeep),
        .s_axis_tuser (512'(m_axis_header_extract_tuser)),
        .s_axis_tlast (m_axis_header_extract_tlast),
        .s_axis_tready(m_axis_header_extract_tready),
        .m_axis_tvalid(m_axis_header_extract_r_tvalid),
        .m_axis_tdata (m_axis_header_extract_r_tdata),
        .m_axis_tkeep (m_axis_header_extract_r_tkeep),
        .m_axis_tuser (m_axis_header_extract_r_tuser_tmp),
        .m_axis_tlast (m_axis_header_extract_r_tlast),
        .m_axis_tready(m_axis_header_extract_r_tready)
    );

    // Stage 6: packet number calculation.

    // Pass crypto parameters and payload sideband while we compute the packet number.

    wire [C_AXIS_DATA_WIDTH
        +C_AXIS_DATA_WIDTH/8
        +$bits(quic_early_header_parse)
        +$bits(quic_conn_lookup_result)+1-1:0] packet_num_calc_s_tuser
        = {m_axis_header_extract_r_tdata, m_axis_header_extract_r_tkeep, m_axis_header_extract_r_tuser, fifo_lkup_tdata, m_axis_header_extract_r_tlast};

    wire [C_AXIS_DATA_WIDTH
            +C_AXIS_DATA_WIDTH/8
            +$bits(quic_early_header_parse)
            +$bits(quic_conn_lookup_result)+1-1:0] packet_num_calc_m_tuser;

    wire [C_AXIS_DATA_WIDTH-1:0]   s_axis_encrypt_tdata;
    wire [C_AXIS_DATA_WIDTH/8-1:0] s_axis_encrypt_tkeep;
    wire                           s_axis_encrypt_tvalid;
    wire                           s_axis_encrypt_tready;
    wire                           s_axis_encrypt_tlast;
    wire quic_full_header_parse    s_axis_encrypt_tuser;

    wire quic_early_header_parse post_packetnum_calc_tuser;
    wire quic_conn_lookup_result post_packetnum_calc_lookup_res;
    wire packet_num_calc_tvalid;
    wire [61:0] packet_num_calc_pn;
    wire packet_num_calc_tready;

    assign {s_axis_encrypt_tdata,
        s_axis_encrypt_tkeep,
        post_packetnum_calc_tuser,
        post_packetnum_calc_lookup_res,
        s_axis_encrypt_tlast} = packet_num_calc_m_tuser;

    assign packet_num_calc_tready = s_axis_encrypt_tready;
    assign s_axis_encrypt_tvalid = packet_num_calc_tvalid;
    
    assign s_axis_encrypt_tuser = '{
        early_parse: post_packetnum_calc_tuser,
        crypto_params: '{
            key: post_packetnum_calc_lookup_res.value.crypto_params.key,
            packet_protection_iv: post_packetnum_calc_lookup_res.value.crypto_params.packet_protection_iv ^ 
                CRYPTO_NONCE_SIZE'(packet_num_calc_pn),
            // Track packet number for later in order to writeback after successful decryption.
            header_protection: CRYPTO_KEY_SIZE'({post_packetnum_calc_lookup_res.value.slot_idx, packet_num_calc_pn})
        }
    };

    reg m_axis_header_extract_r_is_new_packet;
    always_ff @(posedge axis_aclk) begin
        if(!axis_resetn) begin
            m_axis_header_extract_r_is_new_packet <= 1;
        end else begin
            if(m_axis_header_extract_r_tvalid && m_axis_header_extract_r_tready) begin
                m_axis_header_extract_r_is_new_packet <= m_axis_header_extract_r_tlast;
            end
        end
    end

    assign fifo_rd_en = m_axis_header_extract_r_tvalid && m_axis_header_extract_r_tready && m_axis_header_extract_r_is_new_packet;

    quic_packet_number_calc #(
        .C_AXIS_TUSER_WIDTH($bits(packet_num_calc_s_tuser))
    ) quic_packet_number_calc (
        .clk                          (axis_aclk),
        .reset                        (~axis_resetn),
        .s_axis_tvalid                (m_axis_header_extract_r_tvalid),
        .s_axis_tdata_truncated_pn    (m_axis_header_extract_r_tuser.quic_trunc_packet_number),
        .s_axis_tdata_packet_no_length(m_axis_header_extract_r_tuser.quic_trunc_packet_number_length),
        .s_axis_tdata_largest_pn      (fifo_lkup_tdata.most_recent_packet_num),
        .s_axis_tuser                 (packet_num_calc_s_tuser),
        .s_axis_tready                (m_axis_header_extract_r_tready),
        .m_axis_tdata                 (packet_num_calc_pn),
        .m_axis_tvalid                (packet_num_calc_tvalid),
        .m_axis_tuser                 (packet_num_calc_m_tuser),
        .m_axis_tready                (packet_num_calc_tready)
    );

    // Stage 7: payload unprotection.

    wire [C_AXIS_DATA_WIDTH - 1:0]         axis_encrypted_tdata;
    wire [((C_AXIS_DATA_WIDTH / 8)) - 1:0] axis_encrypted_tkeep;
    wire quic_hp_only_header_parse         axis_encrypted_tuser;
    wire                                   axis_encrypted_tvalid;
    wire                                   axis_encrypted_tready;
    wire                                   axis_encrypted_tlast;

    quic_encrypt_top #(
        .C_AXIS_DATA_WIDTH             (C_AXIS_DATA_WIDTH),
        .DECRYPT                       (1)
     ) quic_encrypt_top (
        .axis_aclk    (axis_aclk),
        .axis_resetn  (axis_resetn),
        .s_axis_tdata (s_axis_encrypt_tdata),
        .s_axis_tkeep (s_axis_encrypt_tkeep),
        .s_axis_tuser (s_axis_encrypt_tuser),
        .s_axis_tvalid(s_axis_encrypt_tvalid),
        .s_axis_tready(s_axis_encrypt_tready),
        .s_axis_tlast (s_axis_encrypt_tlast),
        .m_axis_tdata (axis_encrypted_tdata),
        .m_axis_tkeep (axis_encrypted_tkeep),
        .m_axis_tuser (axis_encrypted_tuser),
        .m_axis_tvalid(axis_encrypted_tvalid),
        .m_axis_tready(axis_encrypted_tready),
        .m_axis_tlast (axis_encrypted_tlast)
    );

    wire [C_AXIS_DATA_WIDTH - 1:0]         axis_encrypted_lookup_tdata;
    wire [((C_AXIS_DATA_WIDTH / 8)) - 1:0] axis_encrypted_lookup_tkeep;
    wire quic_hp_only_header_parse         axis_encrypted_lookup_tuser;
    wire                                   axis_encrypted_lookup_tvalid;
    wire                                   axis_encrypted_lookup_tready;
    wire                                   axis_encrypted_lookup_tlast;

    wire [C_AXIS_DATA_WIDTH - 1:0]         axis_encrypted_output_tdata;
    wire [((C_AXIS_DATA_WIDTH / 8)) - 1:0] axis_encrypted_output_tkeep;
    wire quic_hp_only_header_parse         axis_encrypted_output_tuser;
    wire                                   axis_encrypted_output_tvalid;
    wire                                   axis_encrypted_output_tready;
    wire                                   axis_encrypted_output_tlast;

    axis_broadcaster_rx_post_encry post_encry_broadcast
    (
        .aclk(axis_aclk),
        .aresetn(axis_resetn),
        .s_axis_tdata (axis_encrypted_tdata),
        .s_axis_tvalid(axis_encrypted_tvalid),
        .s_axis_tuser (axis_encrypted_tuser),
        .s_axis_tlast (axis_encrypted_tlast),
        .s_axis_tkeep (axis_encrypted_tkeep),
        .s_axis_tready(axis_encrypted_tready),

        .m_axis_tdata({ axis_encrypted_output_tdata,  axis_encrypted_lookup_tdata}),
        .m_axis_tvalid({axis_encrypted_output_tvalid, axis_encrypted_lookup_tvalid}),
        .m_axis_tuser({ axis_encrypted_output_tuser,  axis_encrypted_lookup_tuser}),
        .m_axis_tlast({ axis_encrypted_output_tlast,  axis_encrypted_lookup_tlast}),
        .m_axis_tkeep({ axis_encrypted_output_tkeep,  axis_encrypted_lookup_tkeep}),
        .m_axis_tready({axis_encrypted_output_tready, axis_encrypted_lookup_tready})
    );

    // Pass the packet numbers of successfully decrypted packets
    // back to the lookup IP, to help with parsing future packets.

    reg encrypted_is_new_packet;

    always_ff @(posedge axis_aclk) begin
        if(!axis_resetn) begin
            encrypted_is_new_packet <= 1;
        end else begin
            if(axis_encrypted_lookup_tready && axis_encrypted_lookup_tvalid) begin
                encrypted_is_new_packet <= axis_encrypted_tlast;
            end
        end
    end
    
    // Only produce packet number updates on the first transfer of each packet.
    assign s_axis_pktnum_update_tdata = quic_packet_num_update_req'(axis_encrypted_lookup_tuser.hp_key);
    assign s_axis_pktnum_update_tvalid = axis_encrypted_lookup_tvalid && encrypted_is_new_packet;
    assign axis_encrypted_lookup_tready = s_axis_pktnum_update_tready || !encrypted_is_new_packet;

    

    // Stage 8: header reconstruction.

    wire [C_AXIS_DATA_WIDTH - 1:0]         axis_encrypted_r_tdata;
    wire [((C_AXIS_DATA_WIDTH / 8)) - 1:0] axis_encrypted_r_tkeep;
    wire quic_early_header_parse           axis_encrypted_r_tuser;
    wire                                   axis_encrypted_r_tvalid;
    wire                                   axis_encrypted_r_tready;
    wire                                   axis_encrypted_r_tlast;

    // Register the result of encryption.
    wire [511:0] axis_encrypted_r_tuser_tmp;
    assign axis_encrypted_r_tuser = quic_early_header_parse'(axis_encrypted_r_tuser_tmp);
    axis_register_slice_wide post_encry_reg_slice (
        .aclk         (axis_aclk),
        .aresetn      (axis_resetn),
        .s_axis_tvalid(axis_encrypted_output_tvalid),
        .s_axis_tdata (axis_encrypted_output_tdata),
        .s_axis_tkeep (axis_encrypted_output_tkeep),
        .s_axis_tuser (512'(axis_encrypted_output_tuser.early_parse)),
        .s_axis_tlast (axis_encrypted_output_tlast),
        .s_axis_tready(axis_encrypted_output_tready),
        .m_axis_tvalid(axis_encrypted_r_tvalid),
        .m_axis_tdata (axis_encrypted_r_tdata),
        .m_axis_tkeep (axis_encrypted_r_tkeep),
        .m_axis_tuser (axis_encrypted_r_tuser_tmp),
        .m_axis_tlast (axis_encrypted_r_tlast),
        .m_axis_tready(axis_encrypted_r_tready)
    );

    header_reconstructor #(
        .C_AXIS_DATA_WIDTH (C_AXIS_DATA_WIDTH),
        .C_AXIS_TUSER_WIDTH(C_AXIS_TUSER_WIDTH)
     ) header_reconstructor (
        .axis_aclk     (axis_aclk),
        .axis_resetn   (axis_resetn),
        .s_axis_tdata  (axis_encrypted_r_tdata),
        .s_axis_tkeep  (axis_encrypted_r_tkeep),
        .s_axis_tuser  (axis_encrypted_r_tuser),
        .s_axis_hp_mask('0), // Pass non-header-protected packets back to the host
        .s_axis_tvalid (axis_encrypted_r_tvalid),
        .s_axis_tready (axis_encrypted_r_tready),
        .s_axis_tlast  (axis_encrypted_r_tlast),
        .m_axis_tdata  (axis_offload_res_tdata),
        .m_axis_tkeep  (axis_offload_res_tkeep),
        .m_axis_tuser  (axis_offload_res_tuser),
        .m_axis_tvalid (axis_offload_res_tvalid),
        .m_axis_tready (axis_offload_res_tready),
        .m_axis_tlast  (axis_offload_res_tlast)
    );

    // Merge the bypass and output packet streams.
    // Then off go to the packets to the DMA

    axis_switch_merge out_packet_switch
    (
        .aclk(axis_aclk),
        .aresetn(axis_resetn),

        .s_axis_tdata({ axis_offload_res_tdata,  axis_bypass_tdata}),
        .s_axis_tvalid({axis_offload_res_tvalid, axis_bypass_tvalid}),
        .s_axis_tuser({ axis_offload_res_tuser,  {(128-16)'('0), axis_bypass_tuser[15:0]}}),
        .s_axis_tlast({ axis_offload_res_tlast,  axis_bypass_tlast}),
        .s_axis_tkeep({ axis_offload_res_tkeep,  axis_bypass_tkeep}),
        .s_axis_tready({axis_offload_res_tready, axis_bypass_tready}),
        .s_req_suppress('0),

        .m_axis_tdata (m_axis_dma_tdata),
        .m_axis_tvalid(m_axis_dma_tvalid),
        .m_axis_tuser (m_axis_dma_tuser),
        .m_axis_tlast (m_axis_dma_tlast),
        .m_axis_tkeep (m_axis_dma_tkeep),
        .m_axis_tready(m_axis_dma_tready)

    );

    always_ff @(posedge axis_aclk) begin
        if(!axis_resetn) begin
            axis_offload_count <= 0;
            m_axis_dcid_count <= 0;
            s_axis_lkup_count <= 0;
            m_axis_lkup_count <= 0;
            s_axis_pktnum_update_count <= 0;
            s_axis_sample_extract_count <= 0;
            m_axis_sample_extract_count <= 0;
            m_axis_buf_count <= 0;
            m_axis_header_extract_count <= 0;
            m_axis_header_extract_r_count <= 0;
            m_axis_bypass_count <= 0;
            m_axis_offload_res_count <= 0;
            s_axis_encrypt_count <= 0;
            axis_encrypted_count <= 0;
            axis_encrypted_lookup_count <= 0;
            axis_encrypted_output_count <= 0;
            axis_encrypted_r_count <= 0;
            axis_pn_update_tready_count <= 0;
        end else begin
            if(axis_offload_tvalid && axis_offload_tready && axis_offload_tlast) begin
                axis_offload_count <= axis_offload_count + 1;
            end

            if(m_dcid_axis_tvalid && m_dcid_axis_tready) begin
                m_axis_dcid_count <= m_axis_dcid_count + 1;
            end

            if(s_axis_lkup_tvalid && s_axis_lkup_tready) begin
                s_axis_lkup_count <= s_axis_lkup_count + 1;
            end

            if(m_axis_lkup_tvalid && m_axis_lkup_tready) begin
                m_axis_lkup_count <= m_axis_lkup_count + 1;
            end

            if(s_axis_pktnum_update_tvalid && s_axis_pktnum_update_tready) begin
                s_axis_pktnum_update_count <= s_axis_pktnum_update_count + 1;
            end

            if(s_axis_sample_extract_tvalid && s_axis_sample_extract_tready && s_axis_sample_extract_tlast) begin
                s_axis_sample_extract_count <= s_axis_sample_extract_count + 1;
            end

            if(m_axis_sample_extract_tvalid && m_axis_sample_extract_tready && m_axis_sample_extract_tlast) begin
                m_axis_sample_extract_count <= m_axis_sample_extract_count + 1;
            end

            if(m_axis_buf_tvalid && m_axis_buf_tready && m_axis_buf_tlast) begin
                m_axis_buf_count <= m_axis_buf_count + 1;
            end

            if(m_axis_header_extract_tvalid && m_axis_header_extract_tready && m_axis_header_extract_tlast) begin
                m_axis_header_extract_count <= m_axis_header_extract_count + 1;
            end

            if(m_axis_header_extract_r_tvalid && m_axis_header_extract_r_tready && m_axis_header_extract_r_tlast) begin
                m_axis_header_extract_r_count <= m_axis_header_extract_r_count + 1;
            end

            if(axis_bypass_tvalid && axis_bypass_tready && axis_bypass_tlast) begin
                m_axis_bypass_count <= m_axis_bypass_count + 1;
            end

            if(axis_offload_res_tvalid && axis_offload_res_tready && axis_offload_res_tlast) begin
                m_axis_offload_res_count <= m_axis_offload_res_count + 1;
            end

            if(s_axis_encrypt_tvalid && s_axis_encrypt_tready && s_axis_encrypt_tlast) begin
                s_axis_encrypt_count <= s_axis_encrypt_count + 1;
            end

            if(axis_encrypted_tvalid && axis_encrypted_tready && axis_encrypted_tlast) begin
                axis_encrypted_count <= axis_encrypted_count + 1;
            end

            if(axis_encrypted_lookup_tvalid && axis_encrypted_lookup_tready && axis_encrypted_lookup_tlast) begin
                axis_encrypted_lookup_count <= axis_encrypted_lookup_count + 1;
            end

            if(axis_encrypted_output_tvalid && axis_encrypted_output_tready && axis_encrypted_output_tlast) begin
                axis_encrypted_output_count <= axis_encrypted_output_count + 1;
            end

            if(axis_encrypted_r_tvalid && axis_encrypted_r_tready && axis_encrypted_r_tlast) begin
                axis_encrypted_r_count <= axis_encrypted_r_count + 1;
            end

            if(s_axis_pktnum_update_tready) begin
                axis_pn_update_tready_count <= axis_pn_update_tready_count + 1;
            end
        end
    end
endmodule
