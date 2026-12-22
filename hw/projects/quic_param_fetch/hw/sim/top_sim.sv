// Single-stream simulation harness, following udp_segmentation.
`timescale 1ns / 1ps

import quic_conn_structs::*;

module top_sim (
    input axis_aclk,
    input axis_resetn
);
    localparam C_AXIS_DATA_WIDTH = 512;
    localparam C_AXIS_TUSER_WIDTH=128;

    wire [C_AXIS_DATA_WIDTH-1:0]    axis_i_tdata,  axis_noheader_tdata, axis_o_tdata;
    wire [C_AXIS_DATA_WIDTH/8-1:0]  axis_i_tkeep,  axis_noheader_tkeep, axis_o_tkeep;
    wire [C_AXIS_TUSER_WIDTH-1:0]   axis_i_tuser;
    wire                            axis_i_tvalid, axis_noheader_tvalid,axis_o_tvalid;
    wire                            axis_i_tready, axis_noheader_tready,axis_o_tready;
    wire                            axis_i_tlast,  axis_noheader_tlast ,axis_o_tlast;

    wire quic_early_header_parse axis_noheader_tuser;
    wire quic_full_header_parse  axis_o_tuser;
    wire                         axis_o_tuser_lookup_success;

    wire [31:0] packet_count;
    wire barrier_req;

    wire [31:0]   S00_AXI_araddr;
    wire [2:0]    S00_AXI_arprot /*= 3'b010*/;
    wire          S00_AXI_arready;
    wire          S00_AXI_arvalid;
    wire [31:0]   S00_AXI_awaddr;
    wire [2:0]    S00_AXI_awprot /*= 3'b010*/;
    wire          S00_AXI_awready;
    wire          S00_AXI_awvalid;
    wire          S00_AXI_bready;
    wire [1:0]    S00_AXI_bresp;
    wire          S00_AXI_bvalid;
    wire [31:0]   S00_AXI_rdata;
    wire          S00_AXI_rready;
    wire [1:0]    S00_AXI_rresp;
    wire          S00_AXI_rvalid;
    wire [31:0]   S00_AXI_wdata;
    wire          S00_AXI_wready;
    wire [3:0]    S00_AXI_wstrb;
    wire          S00_AXI_wvalid;

    wire activity_trans_sim, activity_trans_log;
    wire barrier_proceed, barrier_req_trans, barrier_req0;
    wire activity_rec0;
    wire activity_stim0;

    quic_param_fetch #(
        .C_AXIS_DATA_WIDTH(512)
     ) quic_param_fetch (
        .axi_aclk     (axis_aclk),
        .axi_resetn   (axis_resetn),

        .s_axil_awvalid(S00_AXI_awvalid),
        .s_axil_awaddr (S00_AXI_awaddr),
        .s_axil_awready(S00_AXI_awready),
        .s_axil_wvalid (S00_AXI_wvalid),
        .s_axil_wdata  (S00_AXI_wdata),
        .s_axil_wready (S00_AXI_wready),
        .s_axil_bvalid (S00_AXI_bvalid),
        .s_axil_bresp  (S00_AXI_bresp),
        .s_axil_bready (S00_AXI_bready),
        .s_axil_arvalid(S00_AXI_arvalid),
        .s_axil_araddr (S00_AXI_araddr),
        .s_axil_arready(S00_AXI_arready),
        .s_axil_rvalid (S00_AXI_rvalid),
        .s_axil_rdata  (S00_AXI_rdata),
        .s_axil_rresp  (S00_AXI_rresp),
        .s_axil_rready (S00_AXI_rready),

        .s_axis_tdata  (axis_noheader_tdata),
        .s_axis_tkeep  (axis_noheader_tkeep),
        .s_axis_tuser  (axis_noheader_tuser),
        .s_axis_tvalid (axis_noheader_tvalid),
        .s_axis_tready (axis_noheader_tready),
        .s_axis_tlast  (axis_noheader_tlast),

        .m_axis_tdata               (axis_o_tdata),
        .m_axis_tkeep               (axis_o_tkeep),
        .m_axis_tuser               (axis_o_tuser),
        .m_axis_tuser_lookup_success(axis_o_tuser_lookup_success),
        .m_axis_tvalid              (axis_o_tvalid),
        .m_axis_tready              (axis_o_tready),
        .m_axis_tlast               (axis_o_tlast)
    );

    header_extractor #(
        .C_AXIS_DATA_WIDTH (C_AXIS_DATA_WIDTH),
        .C_AXIS_TUSER_WIDTH(C_AXIS_TUSER_WIDTH)
    ) header_extractor (
        .axis_aclk    (axis_aclk),
        .axis_resetn  (axis_resetn),
        .s_axis_tdata (axis_i_tdata),
        .s_axis_tkeep (axis_i_tkeep),
        .s_axis_tuser ({(C_AXIS_TUSER_WIDTH-16-8)'('0), 8'd8, axis_i_tuser[15:0]}),
        .s_axis_tvalid(axis_i_tvalid),
        .s_axis_tready(axis_i_tready),
        .s_axis_tlast (axis_i_tlast),
        .m_axis_tdata (axis_noheader_tdata),
        .m_axis_tkeep (axis_noheader_tkeep),
        .m_axis_tuser (axis_noheader_tuser),
        .m_axis_tvalid(axis_noheader_tvalid),
        .m_axis_tready(axis_noheader_tready),
        .m_axis_tlast (axis_noheader_tlast)
    );

    axis_sim_stim_ip0 stimulus (
        .ACLK(axis_aclk),
        .ARESETN(axis_resetn),
        .M_AXIS_TDATA(axis_i_tdata),
        .M_AXIS_TKEEP(axis_i_tkeep),
        .M_AXIS_TUSER(axis_i_tuser),
        .M_AXIS_TVALID(axis_i_tvalid),
        .M_AXIS_TREADY(axis_i_tready),
        .M_AXIS_TLAST(axis_i_tlast),
        .counter(packet_count),
        .activity_stim(activity_stim0),
        .barrier_req(barrier_req0),
        .barrier_proceed(barrier_proceed)
    );

    axis_sim_record_ip0 recorder (
        .axi_aclk(axis_aclk),
        .s_axis_tdata(axis_o_tdata),
        .s_axis_tkeep(axis_o_tkeep),
        // Use 0xFFFF.... to indicate crypto parameter lookup failure.
        .s_axis_tuser(axis_o_tuser_lookup_success ? axis_o_tuser.crypto_params : '1),
        .s_axis_tvalid(axis_o_tvalid),
        .s_axis_tready(axis_o_tready),
        .s_axis_tlast(axis_o_tlast),
        .counter(packet_count),
        .activity_rec(activity_rec0)
    );

    axi_sim_transactor_ip axi_sim_transactor_i (
		.axi_aclk      (axis_aclk),
		.axi_resetn    (axis_resetn),
		//AXI Write address channel
		.M_AXI_AWADDR  (S00_AXI_awaddr),
		.M_AXI_AWVALID (S00_AXI_awvalid),
		.M_AXI_AWREADY (S00_AXI_awready),
		// AXI Write data channel
		.M_AXI_WDATA   (S00_AXI_wdata),
		.M_AXI_WSTRB   (S00_AXI_wstrb),
		.M_AXI_WVALID  (S00_AXI_wvalid),
		.M_AXI_WREADY  (S00_AXI_wready),
		//AXI Write response channel
		.M_AXI_BRESP   (S00_AXI_bresp),
		.M_AXI_BVALID  (S00_AXI_bvalid),
		.M_AXI_BREADY  (S00_AXI_bready),
		//AXI Read address channel
		.M_AXI_ARADDR  (S00_AXI_araddr),
		.M_AXI_ARVALID (S00_AXI_arvalid),
		.M_AXI_ARREADY (S00_AXI_arready),
		//AXI Read data & response channel
		.M_AXI_RDATA   (S00_AXI_rdata),
		.M_AXI_RRESP   (S00_AXI_rresp),
		.M_AXI_RVALID  (S00_AXI_rvalid),
		.M_AXI_RREADY  (S00_AXI_rready),
	
		.activity_trans_sim (activity_trans_sim),
		.activity_trans_log (activity_trans_log),
		.barrier_req_trans (barrier_req_trans),
		.barrier_proceed (barrier_proceed)
	);

	barrier_ip barrier_i (
		.activity_stim ({activity_stim0}), 
		.activity_rec ({activity_rec0}),
		.activity_trans_sim (activity_trans_sim),
		.activity_trans_log (activity_trans_log),
		.barrier_req ({barrier_req0}), 
		.barrier_req_trans (barrier_req_trans),
		.barrier_proceed (barrier_proceed)
	);
endmodule
