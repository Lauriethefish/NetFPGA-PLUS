// Editor-only interface declarations for VHDL / Vivado-generated modules.
// Never add this file to the Vivado synthesis or simulation source lists.
// top_aes_gcm mirrors aes-gcm/src/gen_rtl/top_aes_gcm.vhd (AES-128).
`timescale 1ns / 1ps
// These declarations intentionally contain no implementation.
`pragma diagnostic push
`pragma diagnostic ignore=("unused-port", "undriven-port", "unused-parameter")

// Interfaces configured by hw/tcl/quic_encrypt_sim.tcl for a 512-bit stream.
(* blackbox *)
module axis_sim_stim_ip0 (
    input ACLK,
    input ARESETN,
    output [511:0] M_AXIS_TDATA,
    output [63:0] M_AXIS_TKEEP,
    output [127:0] M_AXIS_TUSER,
    output M_AXIS_TVALID,
    input M_AXIS_TREADY,
    output M_AXIS_TLAST,
    input [31:0] counter,
    output activity_stim,
    output barrier_req,
    input barrier_proceed
);
endmodule

module axis_sim_stim_ip1 (
    input ACLK,
    input ARESETN,
    output [511:0] M_AXIS_TDATA,
    output [63:0] M_AXIS_TKEEP,
    output [127:0] M_AXIS_TUSER,
    output M_AXIS_TVALID,
    input M_AXIS_TREADY,
    output M_AXIS_TLAST,
    input [31:0] counter,
    output activity_stim,
    output barrier_req,
    input barrier_proceed
);
endmodule

module axis_sim_stim_ip2 (
    input ACLK,
    input ARESETN,
    output [511:0] M_AXIS_TDATA,
    output [63:0] M_AXIS_TKEEP,
    output [127:0] M_AXIS_TUSER,
    output M_AXIS_TVALID,
    input M_AXIS_TREADY,
    output M_AXIS_TLAST,
    input [31:0] counter,
    output activity_stim,
    output barrier_req,
    input barrier_proceed
);
endmodule


module axis_sim_stim_ip3 (
    input ACLK,
    input ARESETN,
    output [511:0] M_AXIS_TDATA,
    output [63:0] M_AXIS_TKEEP,
    output [127:0] M_AXIS_TUSER,
    output M_AXIS_TVALID,
    input M_AXIS_TREADY,
    output M_AXIS_TLAST,
    input [31:0] counter,
    output activity_stim,
    output barrier_req,
    input barrier_proceed
);
endmodule

(* blackbox *)
module axis_sim_record_ip0 (
    input axi_aclk,
    input [511:0] s_axis_tdata,
    input [63:0] s_axis_tkeep,
    input [127:0] s_axis_tuser,
    input s_axis_tvalid,
    output s_axis_tready,
    input s_axis_tlast,
    output [31:0] counter,
    output activity_rec
);
endmodule

module axis_sim_record_ip1 (
    input axi_aclk,
    input [511:0] s_axis_tdata,
    input [63:0] s_axis_tkeep,
    input [127:0] s_axis_tuser,
    input s_axis_tvalid,
    output s_axis_tready,
    input s_axis_tlast,
    output [31:0] counter,
    output activity_rec
);
endmodule

module axis_sim_record_ip2 (
    input axi_aclk,
    input [511:0] s_axis_tdata,
    input [63:0] s_axis_tkeep,
    input [127:0] s_axis_tuser,
    input s_axis_tvalid,
    output s_axis_tready,
    input s_axis_tlast,
    output [31:0] counter,
    output activity_rec
);
endmodule

module axis_sim_record_ip3 (
    input axi_aclk,
    input [511:0] s_axis_tdata,
    input [63:0] s_axis_tkeep,
    input [127:0] s_axis_tuser,
    input s_axis_tvalid,
    output s_axis_tready,
    input s_axis_tlast,
    output [31:0] counter,
    output activity_rec
);
endmodule

module nf_mac_attachment_ip #(
    // Master AXI Stream Data Width    
    parameter C_M_AXIS_DATA_WIDTH       = 512,
    parameter C_S_AXIS_DATA_WIDTH       = 512,
    parameter C_M_AXIS_TUSER_WIDTH      = 128,
    parameter C_S_AXIS_TUSER_WIDTH      = 128,
    parameter C_S_AXI_DATA_WIDTH        = 32,
    parameter C_S_AXI_ADDR_WIDTH        = 32,
    parameter C_BASEADDR                = 32'h00000000,
    parameter C_DEFAULT_VALUE_ENABLE    = 1,
    parameter C_ENABLE_MAC_TREADY       = 0,
    parameter C_DEFAULT_SRC_PORT        = 0,
    parameter C_DEFAULT_DST_PORT        = 0,
    parameter C_MAX_PKT_SIZE            = 1500
) (
  input                                 clk156,
  input                                 areset_clk156,
  input [511:0]                         m_axis_mac_tdata,
  input [63:0]                          m_axis_mac_tkeep,
  input                                 m_axis_mac_tvalid,
  input                                 m_axis_mac_tuser_err,   // valid frame
  input [C_M_AXIS_TUSER_WIDTH-1:0]      m_axis_mac_tuser,
  input                                 m_axis_mac_tlast,
  output                                m_axis_mac_tready,
  output [511:0]                        s_axis_mac_tdata,
  output [63:0]                         s_axis_mac_tkeep,
  output                                s_axis_mac_tvalid,
  output                                s_axis_mac_tuser_err,   //underrun
  output [C_M_AXIS_TUSER_WIDTH-1:0]     s_axis_mac_tuser,
  output                                s_axis_mac_tlast,
  input                                 s_axis_mac_tready,
  input [7:0]                           interface_number,
  input                                 axis_aclk,
  input                                 axis_aresetn,
  input [C_S_AXIS_DATA_WIDTH-1:0]       s_axis_pipe_tdata, 
  input [(C_S_AXIS_DATA_WIDTH/8)-1:0]   s_axis_pipe_tkeep, 
  input                                 s_axis_pipe_tlast, 
  input [C_S_AXIS_TUSER_WIDTH-1:0]      s_axis_pipe_tuser, 
  input                                 s_axis_pipe_tvalid,
  output                                s_axis_pipe_tready,
  output [C_M_AXIS_DATA_WIDTH-1:0]      m_axis_pipe_tdata, 
  output [(C_M_AXIS_DATA_WIDTH/8)-1:0]  m_axis_pipe_tkeep, 
  output                                m_axis_pipe_tlast, 
  output [C_M_AXIS_TUSER_WIDTH-1:0]     m_axis_pipe_tuser, 
  output                                m_axis_pipe_tvalid,
  input                                 m_axis_pipe_tready,
  input                                     S_AXI_ACLK,
  input                                     S_AXI_ARESETN,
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
  output                                    S_AXI_AWREADY

);
endmodule

module nf_mac_attachment_dma_ip #(
    // Master AXI Stream Data Width    
    parameter C_M_AXIS_DATA_WIDTH       = 512,
    parameter C_S_AXIS_DATA_WIDTH       = 512,
    parameter C_M_AXIS_TUSER_WIDTH      = 128,
    parameter C_S_AXIS_TUSER_WIDTH      = 128,
    parameter C_S_AXI_DATA_WIDTH        = 32,
    parameter C_S_AXI_ADDR_WIDTH        = 32,
    parameter C_BASEADDR                = 32'h00000000,
    parameter C_DEFAULT_VALUE_ENABLE    = 1,
    parameter C_ENABLE_MAC_TREADY       = 0,
    parameter C_DEFAULT_SRC_PORT        = 0,
    parameter C_DEFAULT_DST_PORT        = 0,
    parameter C_MAX_PKT_SIZE            = 1500
) (
  input                                 clk156,
  input                                 areset_clk156,
  input [511:0]                         m_axis_mac_tdata,
  input [63:0]                          m_axis_mac_tkeep,
  input                                 m_axis_mac_tvalid,
  input                                 m_axis_mac_tuser_err,   // valid frame
  input [C_M_AXIS_TUSER_WIDTH-1:0]      m_axis_mac_tuser,
  input                                 m_axis_mac_tlast,
  output                                m_axis_mac_tready,
  output [511:0]                        s_axis_mac_tdata,
  output [63:0]                         s_axis_mac_tkeep,
  output                                s_axis_mac_tvalid,
  output                                s_axis_mac_tuser_err,   //underrun
  output [C_M_AXIS_TUSER_WIDTH-1:0]     s_axis_mac_tuser,
  output                                s_axis_mac_tlast,
  input                                 s_axis_mac_tready,
  input [7:0]                           interface_number,
  input                                 axis_aclk,
  input                                 axis_aresetn,
  input [C_S_AXIS_DATA_WIDTH-1:0]       s_axis_pipe_tdata, 
  input [(C_S_AXIS_DATA_WIDTH/8)-1:0]   s_axis_pipe_tkeep, 
  input                                 s_axis_pipe_tlast, 
  input [C_S_AXIS_TUSER_WIDTH-1:0]      s_axis_pipe_tuser, 
  input                                 s_axis_pipe_tvalid,
  output                                s_axis_pipe_tready,
  output [C_M_AXIS_DATA_WIDTH-1:0]      m_axis_pipe_tdata, 
  output [(C_M_AXIS_DATA_WIDTH/8)-1:0]  m_axis_pipe_tkeep, 
  output                                m_axis_pipe_tlast, 
  output [C_M_AXIS_TUSER_WIDTH-1:0]     m_axis_pipe_tuser, 
  output                                m_axis_pipe_tvalid,
  input                                 m_axis_pipe_tready,
  input                                     S_AXI_ACLK,
  input                                     S_AXI_ARESETN,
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
  output                                    S_AXI_AWREADY

);
endmodule

module axis_register_slice_1(
    input aclk,
    input aresetn,
    input s_axis_tvalid,
    input [511:0] s_axis_tdata,
    input [63:0] s_axis_tkeep,
    input [127:0] s_axis_tuser,
    input s_axis_tlast,
    output s_axis_tready,

    output m_axis_tvalid,
    output [511:0] m_axis_tdata,
    output [63:0] m_axis_tkeep,
    output [127:0] m_axis_tuser,
    output m_axis_tlast,
    input m_axis_tready
);
    
endmodule

module axis_register_slice_wide(
    input aclk,
    input aresetn,
    input s_axis_tvalid,
    input [511:0] s_axis_tdata,
    input [63:0] s_axis_tkeep,
    input [511:0] s_axis_tuser,
    input s_axis_tlast,
    output s_axis_tready,

    output m_axis_tvalid,
    output [511:0] m_axis_tdata,
    output [63:0] m_axis_tkeep,
    output [511:0] m_axis_tuser,
    output m_axis_tlast,
    input m_axis_tready
);
    
endmodule

module axis_switch_0
(
    input aclk,
    input aresetn,
    input [511:0] s_axis_tdata,
    input [63:0] s_axis_tkeep,
    input [127:0] s_axis_tuser,
    input s_axis_tlast,
    input s_axis_tvalid,
    input s_axis_tdest,
    output s_axis_tready,

    output [1:0] m_axis_tvalid,
    output [2*512-1:0] m_axis_tdata,
    output [2*64-1:0] m_axis_tkeep,
    output [2*127-1:0] m_axis_tuser,
    output [1:0] m_axis_tlast,
    input [1:0] m_axis_tready
);

endmodule

module udp_checksum_setter_ip
(
    input axis_aclk,
    input axis_resetn,

    output [511:0] m_axis_tdata,
    output [63:0] m_axis_tkeep,
    output [127:0] m_axis_tuser,
    output m_axis_tvalid,
    input  m_axis_tready,
    output m_axis_tlast,

    input [511:0] s_axis_tdata,
    input [63:0] s_axis_tkeep,
    input [127:0] s_axis_tuser,
    input  s_axis_tvalid,
    output s_axis_tready,
    input  s_axis_tlast
);
endmodule

module axi_crossbar_dp(
    input aclk,
    input aresetn,
    input [31:0]  s_axi_awaddr,
    input [2:0]   s_axi_awprot,
    input         s_axi_awvalid,
    output        s_axi_awready,
    input [31:0]  s_axi_wdata,
    input [3:0]   s_axi_wstrb,
    input         s_axi_wvalid,
    output        s_axi_wready,
    output        s_axi_bresp,
    output        s_axi_bvalid,
    input         s_axi_bready,
    input [31:0]  s_axi_araddr,
    input [2:0]   s_axi_arprot,
    input         s_axi_arvalid,
    output        s_axi_arready,
    output [31:0] s_axi_rdata,
    output [1:0]  s_axi_rresp,
    output        s_axi_rvalid,
    input         s_axi_rready,

    output [2*32-1:0]      m_axi_awaddr,
    output [2*3-1:0]       m_axi_awprot,
    output [1:0]           m_axi_awvalid,
    input  [1:0]           m_axi_awready,
    output [2*32-1:0]      m_axi_wdata,
    output [2*4-1:0]       m_axi_wstrb,
    output [1:0]           m_axi_wvalid,
    input  [1:0]           m_axi_wready,
    input  [2*2-1:0]       m_axi_bresp,
    input  [1:0]           m_axi_bvalid,
    output [1:0]           m_axi_bready,
    output [2*32-1:0]      m_axi_araddr,
    output [2*3-1:0]       m_axi_arprot,
    output [1:0]           m_axi_arvalid,
    input  [1:0]           m_axi_arready,
    input  [2*32-1:0]      m_axi_rdata,
    input  [2*2-1:0]       m_axi_rresp,
    input  [1:0]           m_axi_rvalid,
    output [1:0]           m_axi_rready
);

endmodule
`pragma diagnostic pop
