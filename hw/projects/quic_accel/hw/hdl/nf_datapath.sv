`timescale 1ns / 1ps
//-
// Copyright (c) 2015 Noa Zilberman
// Copyright (c) 2021 Yuta Tokusashi
// All rights reserved.
//
// This software was developed by Stanford University and the University of Cambridge Computer Laboratory 
// under National Science Foundation under Grant No. CNS-0855268,
// the University of Cambridge Computer Laboratory under EPSRC INTERNET Project EP/H040536/1 and
// by the University of Cambridge Computer Laboratory under DARPA/AFRL contract FA8750-11-C-0249 ("MRC2"), 
// as part of the DARPA MRC research programme,
// and by the University of Cambridge Computer Laboratory under EPSRC EARL Project
// EP/P025374/1 alongside support from Xilinx Inc.
//
//  File:
//        nf_datapath.v
//
//  Module:
//        nf_datapath
//
//  Author: Noa Zilberman
//
//  Description:
//        NetFPGA user data path wrapper, wrapping input arbiter, output port lookup and output queues
//
//
// @NETFPGA_LICENSE_HEADER_START@
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//  http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.
//
// @NETFPGA_LICENSE_HEADER_END@
//
module nf_datapath #(
    //Slave AXI parameters
    parameter C_S_AXI_DATA_WIDTH    = 32,          
    parameter C_S_AXI_ADDR_WIDTH    = 32,          

    // Master AXI Stream Data Width
    parameter C_AXIS_DATA_WIDTH=512,
    parameter C_AXIS_TUSER_WIDTH=128
) (
    //Datapath clock
    input                                     axis_aclk,
    input                                     axis_resetn,
    //Registers clock
    input                                     axi_aclk,
    input                                     axi_resetn,

    // Slave AXI Port
    input      [C_S_AXI_ADDR_WIDTH-1 : 0]     S_AXI_AWADDR,
    input                                     S_AXI_AWVALID,
    input      [C_S_AXI_DATA_WIDTH-1 : 0]     S_AXI_WDATA,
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

    
    // Interface to and from DMA
    input [C_AXIS_DATA_WIDTH - 1:0]           s_axis_dma_tdata,
    input [((C_AXIS_DATA_WIDTH / 8)) - 1:0]   s_axis_dma_tkeep,
    input [C_AXIS_TUSER_WIDTH-1:0]            s_axis_dma_tuser,
    input                                     s_axis_dma_tvalid,
    output                                    s_axis_dma_tready,
    input                                     s_axis_dma_tlast,


    output [C_AXIS_DATA_WIDTH - 1:0]           m_axis_dma_tdata,
    output [((C_AXIS_DATA_WIDTH / 8)) - 1:0]   m_axis_dma_tkeep,
    output [C_AXIS_TUSER_WIDTH-1:0]            m_axis_dma_tuser,
    output                                     m_axis_dma_tvalid,
    input                                      m_axis_dma_tready,
    output                                     m_axis_dma_tlast,

    // Interface to and from Ethernet (CMAC)
    input [C_AXIS_DATA_WIDTH - 1:0]           s_axis_phy_tdata_raw,
    input [((C_AXIS_DATA_WIDTH / 8)) - 1:0]   s_axis_phy_tkeep_raw,
    input [C_AXIS_TUSER_WIDTH-1:0]            s_axis_phy_tuser_raw,
    input                                     s_axis_phy_tvalid_raw,
    output                                    s_axis_phy_tready_raw,
    input                                     s_axis_phy_tlast_raw,


    output [C_AXIS_DATA_WIDTH - 1:0]           m_axis_phy_tdata_raw,
    output [((C_AXIS_DATA_WIDTH / 8)) - 1:0]   m_axis_phy_tkeep_raw,
    output [C_AXIS_TUSER_WIDTH-1:0]            m_axis_phy_tuser_raw,
    output                                     m_axis_phy_tvalid_raw,
    input                                      m_axis_phy_tready_raw,
    output                                     m_axis_phy_tlast_raw
    );

    wire [31:0]   M_DBG_AXI_ARADDR , M_TX_DP_AXI_ARADDR ;
    wire          M_DBG_AXI_ARREADY, M_TX_DP_AXI_ARREADY;
    wire          M_DBG_AXI_ARVALID, M_TX_DP_AXI_ARVALID;
    wire [31:0]   M_DBG_AXI_AWADDR , M_TX_DP_AXI_AWADDR ;
    wire          M_DBG_AXI_AWREADY, M_TX_DP_AXI_AWREADY;
    wire          M_DBG_AXI_AWVALID, M_TX_DP_AXI_AWVALID;
    wire          M_DBG_AXI_BREADY , M_TX_DP_AXI_BREADY ;
    wire [1:0]    M_DBG_AXI_BRESP  , M_TX_DP_AXI_BRESP  ;
    wire          M_DBG_AXI_BVALID , M_TX_DP_AXI_BVALID ; 
    wire [31:0]   M_DBG_AXI_RDATA  , M_TX_DP_AXI_RDATA  ;
    wire          M_DBG_AXI_RREADY , M_TX_DP_AXI_RREADY ; 
    wire [1:0]    M_DBG_AXI_RRESP  , M_TX_DP_AXI_RRESP  ;
    wire          M_DBG_AXI_RVALID , M_TX_DP_AXI_RVALID ; 
    wire [31:0]   M_DBG_AXI_WDATA  , M_TX_DP_AXI_WDATA  ;
    wire          M_DBG_AXI_WREADY , M_TX_DP_AXI_WREADY ; 
    wire [3:0]    M_DBG_AXI_WSTRB  , M_TX_DP_AXI_WSTRB  ;
    wire          M_DBG_AXI_WVALID , M_TX_DP_AXI_WVALID ; 

    wire [31:0]   M_RX_DP_AXI_ARADDR ;
    wire          M_RX_DP_AXI_ARREADY;
    wire          M_RX_DP_AXI_ARVALID;
    wire [31:0]   M_RX_DP_AXI_AWADDR ;
    wire          M_RX_DP_AXI_AWREADY;
    wire          M_RX_DP_AXI_AWVALID;
    wire          M_RX_DP_AXI_BREADY ;
    wire [1:0]    M_RX_DP_AXI_BRESP  ;
    wire          M_RX_DP_AXI_BVALID ; 
    wire [31:0]   M_RX_DP_AXI_RDATA  ;
    wire          M_RX_DP_AXI_RREADY ; 
    wire [1:0]    M_RX_DP_AXI_RRESP  ;
    wire          M_RX_DP_AXI_RVALID ; 
    wire [31:0]   M_RX_DP_AXI_WDATA  ;
    wire          M_RX_DP_AXI_WREADY ; 
    wire [3:0]    M_RX_DP_AXI_WSTRB  ;
    wire          M_RX_DP_AXI_WVALID ; 

    // Physical interfaces after applying additional register slices
    wire [C_AXIS_DATA_WIDTH - 1:0]         s_axis_phy_tdata;
    wire [((C_AXIS_DATA_WIDTH / 8)) - 1:0] s_axis_phy_tkeep;
    wire [C_AXIS_TUSER_WIDTH-1:0]          s_axis_phy_tuser;
    wire                                   s_axis_phy_tvalid;
    wire                                   s_axis_phy_tready;
    wire                                   s_axis_phy_tlast;

    wire [C_AXIS_DATA_WIDTH - 1:0]         m_axis_phy_tdata;
    wire [((C_AXIS_DATA_WIDTH / 8)) - 1:0] m_axis_phy_tkeep;
    wire [C_AXIS_TUSER_WIDTH-1:0]          m_axis_phy_tuser;
    wire                                   m_axis_phy_tvalid;
    wire                                   m_axis_phy_tready;
    wire                                   m_axis_phy_tlast;

    /// Register slices on input and output
    // Use: Break long timing paths, and also provide enough pipeline stages
    // for data to make it all the way across the FPGA (noting that the CMAC
    // is in SLR0, and the DMA is in SLR2.). The register slice used is specifically
    // configured for AXI crossings.

    axis_register_slice_narrow out_reg_slice (
        .aclk(axis_aclk),
        .aresetn(axis_resetn),
        .m_axis_tvalid(s_axis_phy_tvalid),
        .m_axis_tready(s_axis_phy_tready),
        .m_axis_tdata (s_axis_phy_tdata),
        .m_axis_tkeep (s_axis_phy_tkeep),
        .m_axis_tlast (s_axis_phy_tlast),
        .m_axis_tuser (s_axis_phy_tuser),
        .s_axis_tvalid(s_axis_phy_tvalid_raw),
        .s_axis_tready(s_axis_phy_tready_raw),
        .s_axis_tdata (s_axis_phy_tdata_raw),
        .s_axis_tkeep (s_axis_phy_tkeep_raw),
        .s_axis_tlast (s_axis_phy_tlast_raw),
        .s_axis_tuser (s_axis_phy_tuser_raw)
    );

    axis_register_slice_narrow in_reg_slice (
        .aclk(axis_aclk),
        .aresetn(axis_resetn),
        .m_axis_tvalid(m_axis_phy_tvalid_raw),
        .m_axis_tready(m_axis_phy_tready_raw),
        .m_axis_tdata (m_axis_phy_tdata_raw),
        .m_axis_tkeep (m_axis_phy_tkeep_raw),
        .m_axis_tlast (m_axis_phy_tlast_raw),
        .m_axis_tuser (m_axis_phy_tuser_raw),
        .s_axis_tvalid(m_axis_phy_tvalid),
        .s_axis_tready(m_axis_phy_tready),
        .s_axis_tdata (m_axis_phy_tdata),
        .s_axis_tkeep (m_axis_phy_tkeep),
        .s_axis_tlast (m_axis_phy_tlast),
        .s_axis_tuser (m_axis_phy_tuser)
    );

    /// RX datapath: currently no processingm_axis_phy_tdata

    axi_crossbar_dp u_interconnect(
		.aclk          (axi_aclk),
		.aresetn       (axi_resetn),
        // Address width for datapath is only 16 bits, so remove more significant
        // bits to give base address of 0.
		.s_axi_awaddr  ({16'b0, S_AXI_AWADDR[15:0]}),
        .s_axi_araddr  ({16'b0, S_AXI_ARADDR[15:0]}),
		.s_axi_awprot  (3'b010),
		.s_axi_awvalid (S_AXI_AWVALID),
		.s_axi_awready (S_AXI_AWREADY),
		.s_axi_wdata   (S_AXI_WDATA  ),
		.s_axi_wstrb   (S_AXI_WSTRB),
		.s_axi_wvalid  (S_AXI_WVALID ),
		.s_axi_wready  (S_AXI_WREADY ),
		.s_axi_bresp   (S_AXI_BRESP  ),
		.s_axi_bvalid  (S_AXI_BVALID ),
		.s_axi_bready  (S_AXI_BREADY ),
		.s_axi_arprot  (3'b010),
		.s_axi_arvalid (S_AXI_ARVALID ),
		.s_axi_arready (S_AXI_ARREADY ),
		.s_axi_rdata   (S_AXI_RDATA   ),
		.s_axi_rresp   (S_AXI_RRESP   ),
		.s_axi_rvalid  (S_AXI_RVALID  ),
		.s_axi_rready  (S_AXI_RREADY  ),
		.m_axi_awprot  (),
		.m_axi_awaddr  ({M_RX_DP_AXI_AWADDR ,      M_TX_DP_AXI_AWADDR ,      M_DBG_AXI_AWADDR}),
		.m_axi_awvalid ({M_RX_DP_AXI_AWVALID,      M_TX_DP_AXI_AWVALID,      M_DBG_AXI_AWVALID}),
		.m_axi_awready ({M_RX_DP_AXI_AWREADY,      M_TX_DP_AXI_AWREADY,      M_DBG_AXI_AWREADY}),
		.m_axi_wdata   ({M_RX_DP_AXI_WDATA,        M_TX_DP_AXI_WDATA  ,      M_DBG_AXI_WDATA  }),
		.m_axi_wstrb   ({M_RX_DP_AXI_WSTRB,        M_TX_DP_AXI_WSTRB  ,      M_DBG_AXI_WSTRB  }),
		.m_axi_wvalid  ({M_RX_DP_AXI_WVALID,       M_TX_DP_AXI_WVALID ,      M_DBG_AXI_WVALID }),
		.m_axi_wready  ({M_RX_DP_AXI_WREADY,       M_TX_DP_AXI_WREADY ,      M_DBG_AXI_WREADY }),
		.m_axi_bresp   ({M_RX_DP_AXI_BRESP,        M_TX_DP_AXI_BRESP  ,      M_DBG_AXI_BRESP  }),
		.m_axi_bvalid  ({M_RX_DP_AXI_BVALID,       M_TX_DP_AXI_BVALID ,      M_DBG_AXI_BVALID }),
		.m_axi_bready  ({M_RX_DP_AXI_BREADY,       M_TX_DP_AXI_BREADY ,      M_DBG_AXI_BREADY }),
		.m_axi_araddr  ({M_RX_DP_AXI_ARADDR,       M_TX_DP_AXI_ARADDR ,      M_DBG_AXI_ARADDR }),
		.m_axi_arvalid ({M_RX_DP_AXI_ARVALID,      M_TX_DP_AXI_ARVALID,      M_DBG_AXI_ARVALID}),
		.m_axi_arready ({M_RX_DP_AXI_ARREADY,      M_TX_DP_AXI_ARREADY,      M_DBG_AXI_ARREADY}),
		.m_axi_rdata   ({M_RX_DP_AXI_RDATA,        M_TX_DP_AXI_RDATA  ,      M_DBG_AXI_RDATA  }),
		.m_axi_rresp   ({M_RX_DP_AXI_RRESP,        M_TX_DP_AXI_RRESP  ,      M_DBG_AXI_RRESP  }),
		.m_axi_rvalid  ({M_RX_DP_AXI_RVALID,       M_TX_DP_AXI_RVALID ,      M_DBG_AXI_RVALID }),
		.m_axi_rready  ({M_RX_DP_AXI_RREADY,       M_TX_DP_AXI_RREADY ,      M_DBG_AXI_RREADY }),
		.m_axi_arprot  ()
	);
    

    /// TX datapath:
    tx_datapath #(
        .C_S_AXI_DATA_WIDTH(C_S_AXI_DATA_WIDTH),
        .C_S_AXI_ADDR_WIDTH(C_S_AXI_ADDR_WIDTH),
        .C_AXIS_DATA_WIDTH (C_AXIS_DATA_WIDTH),
        .C_AXIS_TUSER_WIDTH(C_AXIS_TUSER_WIDTH)
     ) tx_datapath (
        .axis_aclk            (axis_aclk),
        .axis_resetn          (axis_resetn),
        // Address width for this AXI interface is only 12, so remove more sig
        // -nificant bits to bring the base address back to 0.
        .S_AXI_AWADDR         ({20'b0, M_TX_DP_AXI_AWADDR[11:0]}),
        .S_AXI_ARADDR         ({20'b0, M_TX_DP_AXI_ARADDR[11:0]}),
        .S_AXI_AWVALID        (M_TX_DP_AXI_AWVALID),
        .S_AXI_WDATA          (M_TX_DP_AXI_WDATA),
        .S_AXI_WSTRB          (M_TX_DP_AXI_WSTRB),
        .S_AXI_WVALID         (M_TX_DP_AXI_WVALID),
        .S_AXI_BREADY         (M_TX_DP_AXI_BREADY),
        .S_AXI_ARVALID        (M_TX_DP_AXI_ARVALID),
        .S_AXI_RREADY         (M_TX_DP_AXI_RREADY),
        .S_AXI_ARREADY        (M_TX_DP_AXI_ARREADY),
        .S_AXI_RDATA          (M_TX_DP_AXI_RDATA),
        .S_AXI_RRESP          (M_TX_DP_AXI_RRESP),
        .S_AXI_RVALID         (M_TX_DP_AXI_RVALID),
        .S_AXI_WREADY         (M_TX_DP_AXI_WREADY),
        .S_AXI_BRESP          (M_TX_DP_AXI_BRESP),
        .S_AXI_BVALID         (M_TX_DP_AXI_BVALID),
        .S_AXI_AWREADY        (M_TX_DP_AXI_AWREADY),
        .s_axis_dma_tdata     (s_axis_dma_tdata),
        .s_axis_dma_tkeep     (s_axis_dma_tkeep),
        .s_axis_dma_tuser     (s_axis_dma_tuser),
        .s_axis_dma_tvalid    (s_axis_dma_tvalid),
        .s_axis_dma_tready    (s_axis_dma_tready),
        .s_axis_dma_tlast     (s_axis_dma_tlast),
        .m_axis_phy_tdata     (m_axis_phy_tdata),
        .m_axis_phy_tkeep     (m_axis_phy_tkeep),
        .m_axis_phy_tuser     (m_axis_phy_tuser),
        .m_axis_phy_tvalid    (m_axis_phy_tvalid),
        .m_axis_phy_tready    (m_axis_phy_tready),
        .m_axis_phy_tlast     (m_axis_phy_tlast)
    );

    wire [31:0] reg_read_values[22];

    /// RX datapath:
    rx_datapath #(
        .C_S_AXI_DATA_WIDTH    (C_S_AXI_DATA_WIDTH),
        .C_S_AXI_ADDR_WIDTH    (C_S_AXI_ADDR_WIDTH),
        .C_AXIS_DATA_WIDTH     (C_AXIS_DATA_WIDTH),
        .C_AXIS_TUSER_WIDTH    (C_AXIS_TUSER_WIDTH)
    ) rx_datapath (
        .axis_aclk        (axis_aclk),
        .axis_resetn      (axis_resetn),
        // Address width for this AXI interface is only 12, so remove more sig
        // -nificant bits to bring the base address back to 0.
        .S_AXI_AWADDR         ({20'b0, M_RX_DP_AXI_AWADDR[11:0]}),
        .S_AXI_ARADDR         ({20'b0, M_RX_DP_AXI_ARADDR[11:0]}),
        .S_AXI_AWVALID    (M_RX_DP_AXI_AWVALID),
        .S_AXI_WDATA      (M_RX_DP_AXI_WDATA),
        .S_AXI_WSTRB      (M_RX_DP_AXI_WSTRB),
        .S_AXI_WVALID     (M_RX_DP_AXI_WVALID),
        .S_AXI_BREADY     (M_RX_DP_AXI_BREADY),
        .S_AXI_ARVALID    (M_RX_DP_AXI_ARVALID),
        .S_AXI_RREADY     (M_RX_DP_AXI_RREADY),
        .S_AXI_ARREADY    (M_RX_DP_AXI_ARREADY),
        .S_AXI_RDATA      (M_RX_DP_AXI_RDATA),
        .S_AXI_RRESP      (M_RX_DP_AXI_RRESP),
        .S_AXI_RVALID     (M_RX_DP_AXI_RVALID),
        .S_AXI_WREADY     (M_RX_DP_AXI_WREADY),
        .S_AXI_BRESP      (M_RX_DP_AXI_BRESP),
        .S_AXI_BVALID     (M_RX_DP_AXI_BVALID),
        .S_AXI_AWREADY    (M_RX_DP_AXI_AWREADY),
        .s_axis_phy_tdata (s_axis_phy_tdata),
        .s_axis_phy_tkeep (s_axis_phy_tkeep),
        .s_axis_phy_tuser (s_axis_phy_tuser),
        .s_axis_phy_tvalid(s_axis_phy_tvalid),
        .s_axis_phy_tready(s_axis_phy_tready),
        .s_axis_phy_tlast (s_axis_phy_tlast),
        .m_axis_dma_tdata (m_axis_dma_tdata),
        .m_axis_dma_tkeep (m_axis_dma_tkeep),
        .m_axis_dma_tuser (m_axis_dma_tuser),
        .m_axis_dma_tvalid(m_axis_dma_tvalid),
        .m_axis_dma_tready(m_axis_dma_tready),
        .m_axis_dma_tlast (m_axis_dma_tlast),

        .axis_offload_count(reg_read_values[3]),
        .m_axis_dcid_count(reg_read_values[4]),
        .s_axis_lkup_count(reg_read_values[5]),
        .m_axis_lkup_count(reg_read_values[6]),
        .s_axis_pktnum_update_count(reg_read_values[7]),
        .s_axis_sample_extract_count(reg_read_values[8]),
        .m_axis_sample_extract_count(reg_read_values[9]),
        .m_axis_buf_count(reg_read_values[10]),
        .m_axis_header_extract_count(reg_read_values[11]),
        .m_axis_header_extract_r_count(reg_read_values[12]),
        .m_axis_bypass_count(reg_read_values[13]),
        .m_axis_offload_res_count(reg_read_values[14]),
        .s_axis_encrypt_count(reg_read_values[15]),
        .axis_encrypted_count(reg_read_values[16]),
        .axis_encrypted_lookup_count(reg_read_values[17]),
        .axis_encrypted_output_count(reg_read_values[18]),
        .axis_encrypted_r_count(reg_read_values[19]),
        .axis_pn_update_tready_count(reg_read_values[20])
    );


    /// Debugging registers

    reg [31:0] num_packets_rx_raw;
    reg [31:0] num_packets_tx_raw;
    reg [31:0] s_axis_dma_tready_count;

    always_ff @(posedge axis_aclk) begin
        if(!axis_resetn) begin
            num_packets_rx_raw <= 0;
            num_packets_tx_raw <= 0;
            s_axis_dma_tready_count <= 0;
        end else begin
            if(s_axis_phy_tvalid_raw && s_axis_phy_tready_raw && s_axis_phy_tlast_raw) begin
                num_packets_rx_raw <= num_packets_rx_raw + 1;
            end

            if(m_axis_phy_tvalid_raw && m_axis_phy_tready_raw && m_axis_phy_tlast_raw) begin
                num_packets_tx_raw <= num_packets_tx_raw + 1;
            end

            if(s_axis_dma_tready) begin
                s_axis_dma_tready_count <= s_axis_dma_tready_count + 1;
            end
        end
    end

    // Debug value to check the memory map is correct.
    assign reg_read_values[0] = 32'hffdafafa; // 0x0
    assign reg_read_values[1] = num_packets_tx_raw; // 0x4
    assign reg_read_values[2] = num_packets_rx_raw; // 0x8
    assign reg_read_values[21] = s_axis_dma_tready_count;

    axil_register_bank 
    #(
        .NUM_REGISTERS(22)
    )
    axil_regs
    (
        // General ports
        .clk(axis_aclk),
        .resetn(axis_resetn),

        .reg_read_values(reg_read_values),
        .reg_write_values(),
        .reg_is_writing(),

        .S_AXI_ACLK(axi_aclk),
        .S_AXI_ARESETN(axi_resetn),
        .S_AXI_AWADDR (M_DBG_AXI_AWADDR),
        .S_AXI_AWVALID(M_DBG_AXI_AWVALID),
        .S_AXI_WDATA  (M_DBG_AXI_WDATA),
        .S_AXI_WSTRB  (M_DBG_AXI_WSTRB),
        .S_AXI_WVALID (M_DBG_AXI_WVALID),
        .S_AXI_BREADY (M_DBG_AXI_BREADY),
        .S_AXI_ARADDR (M_DBG_AXI_ARADDR),
        .S_AXI_ARVALID(M_DBG_AXI_ARVALID),
        .S_AXI_RREADY (M_DBG_AXI_RREADY),
        .S_AXI_ARREADY(M_DBG_AXI_ARREADY),
        .S_AXI_RDATA  (M_DBG_AXI_RDATA),
        .S_AXI_RRESP  (M_DBG_AXI_RRESP),
        .S_AXI_RVALID (M_DBG_AXI_RVALID),
        .S_AXI_WREADY (M_DBG_AXI_WREADY),
        .S_AXI_BRESP  (M_DBG_AXI_BRESP),
        .S_AXI_BVALID (M_DBG_AXI_BVALID),
        .S_AXI_AWREADY(M_DBG_AXI_AWREADY)
    );
    
endmodule
