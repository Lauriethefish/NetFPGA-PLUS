// Editor-only interface declarations for VHDL / Vivado-generated modules.
// Never add this file to the Vivado synthesis or simulation source lists.
// top_aes_gcm mirrors aes-gcm/src/gen_rtl/top_aes_gcm.vhd (AES-128).
`timescale 1ns / 1ps
// These declarations intentionally contain no implementation.
`pragma diagnostic push
`pragma diagnostic ignore=("unused-port", "undriven-port", "unused-parameter")



(* blackbox *)
module xpm_fifo_sync #(
    parameter integer CASCADE_HEIGHT = 0,
    parameter DOUT_RESET_VALUE = "0",
    parameter ECC_MODE = "no_ecc",
    parameter FIFO_MEMORY_TYPE = "auto",
    parameter integer FIFO_READ_LATENCY = 1,
    parameter integer FIFO_WRITE_DEPTH = 2048,
    parameter integer FULL_RESET_VALUE = 0,
    parameter integer PROG_EMPTY_THRESH = 10,
    parameter integer PROG_FULL_THRESH = 10,
    parameter integer RD_DATA_COUNT_WIDTH = 1,
    parameter integer READ_DATA_WIDTH = 32,
    parameter READ_MODE = "std",
    parameter integer SIM_ASSERT_CHK = 0,
    parameter USE_ADV_FEATURES = "0707",
    parameter integer WAKEUP_TIME = 0,
    parameter integer WRITE_DATA_WIDTH = 32,
    parameter integer WR_DATA_COUNT_WIDTH = 1
) (
    input sleep,
    input rst,
    input wr_clk,
    input wr_en,
    input [WRITE_DATA_WIDTH-1:0] din,
    input rd_en,
    input injectsbiterr,
    input injectdbiterr,
    output [READ_DATA_WIDTH-1:0] dout,
    output [WR_DATA_COUNT_WIDTH-1:0] wr_data_count,
    output [RD_DATA_COUNT_WIDTH-1:0] rd_data_count,
    output full,
    output almost_full,
    output prog_full,
    output overflow,
    output wr_ack,
    output wr_rst_busy,
    output empty,
    output almost_empty,
    output prog_empty,
    output underflow,
    output data_valid,
    output rd_rst_busy,
    output sbiterr,
    output dbiterr
);
endmodule

module cam_0
#(
    parameter int unsigned DEBUG_FLAGS      = 262210,
    parameter KEY_WIDTH=$bits(quic_conn_structs::quic_conn_key),
    parameter RESPONSE_WIDTH=$bits(quic_conn_structs::quic_conn_value),

    localparam int unsigned S_LKUP_WIDTH = 8 * ((KEY_WIDTH + 7) / 8),
    localparam int unsigned M_LKUP_WIDTH = 8 * (((KEY_WIDTH + 7) / 8) + 1 + ((RESPONSE_WIDTH + 7) / 8)),
    localparam int unsigned S_HWUI_WIDTH = 8 + 8 * ((KEY_WIDTH + 7) / 8) + 8 * ((RESPONSE_WIDTH + 7) / 8),
    localparam int unsigned M_HWUI_WIDTH = 8 + 16
)
(// Reset, synchronized internally to ram_clk and key_clk domains
    input  logic           rstn,
    output logic           rst_busy,
    // AXI4-Stream Clock
    input  logic           key_clk,
    // Lookup Request (AXI4-Stream Slave Interface)
    input  logic                    s_axis_lkup_tvalid,
    input  logic [S_LKUP_WIDTH-1:0]   s_axis_lkup_tdata,
    output logic                    s_axis_lkup_tready,
    // Lookup Response (AXI4-Stream Master Interface)
    output logic                    m_axis_lkup_tvalid,
    output logic [M_LKUP_WIDTH-1:0]   m_axis_lkup_tdata,
    input  logic                    m_axis_lkup_tready,
    // Hardware Update Interface (AXI4-Stream Slave Interface)
    input  logic                    s_axis_hwui_tvalid,
    input  logic [S_HWUI_WIDTH-1:0]   s_axis_hwui_tdata,
    output logic                    s_axis_hwui_tready,
    // Hardware Update Interface (AXI4-Stream Master Interface)
    output logic                    m_axis_hwui_tvalid,
    output logic [M_HWUI_WIDTH-1:0]   m_axis_hwui_tdata,
    input  logic                    m_axis_hwui_tready,
    // AXI4-lite
    // Clock, reset
    input  logic           s_axi_aclk,
    input  logic           s_axi_aresetn,
    // Write address channel
    input  logic [9:0]    s_axi_awaddr,
    input  logic           s_axi_awvalid,
    output logic           s_axi_awready,
    // Write data channel
    input  logic [31:0]    s_axi_wdata,
    input  logic [3:0]     s_axi_wstrb,
    input  logic           s_axi_wvalid,
    output logic           s_axi_wready,
    // Write response535 channel
    output logic [1:0]     s_axi_bresp,
    output logic           s_axi_bvalid,
    input  logic           s_axi_bready,
    // Read address channel
    input  logic [9:0]    s_axi_araddr,
    input  logic           s_axi_arvalid,
    output logic           s_axi_arready,
    // Read data channel
    output logic [31:0]    s_axi_rdata,
    output logic           s_axi_rvalid,
    input  logic           s_axi_rready,
    output logic [1:0]     s_axi_rresp,
    // ECC
    output logic           sbiterr,
    output logic           dbiterr,
    // Debug
    output logic [31:0]    debug_status
);

endmodule
`pragma diagnostic pop
