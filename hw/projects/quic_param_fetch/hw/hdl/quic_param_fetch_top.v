// Verilog wrapper module for quic_param_fetch, as Vivado doesn't allow SystemVerilog
// top files.
module quic_param_fetch_top
#(
    parameter C_AXIS_DATA_WIDTH=512,
    parameter QUIC_EARLY_HEADER_PARSE_SIZE=447,
    parameter QUIC_FULL_HEADER_PARSE_SIZE=799
)
(
    input axi_aclk,
    input axi_resetn,

    input                         s_axil_awvalid,
	input                 [31:0]  s_axil_awaddr,
	output reg                    s_axil_awready,
	input                         s_axil_wvalid,
	input                 [31:0]  s_axil_wdata,
	output reg                    s_axil_wready,
	output reg                    s_axil_bvalid,
	output reg              [1:0] s_axil_bresp,
	input                         s_axil_bready,
	input                         s_axil_arvalid,
	input                  [31:0] s_axil_araddr,
	output reg                    s_axil_arready,
	output reg                    s_axil_rvalid,
	output reg             [31:0] s_axil_rdata,
	output reg              [1:0] s_axil_rresp,
	input                         s_axil_rready,

    input [C_AXIS_DATA_WIDTH-1:0]     s_axis_tdata,
	input [(C_AXIS_DATA_WIDTH/8)-1:0] s_axis_tkeep,
	input [QUIC_EARLY_HEADER_PARSE_SIZE-1:0]     s_axis_tuser,
	input                             s_axis_tvalid,
	output                            s_axis_tready,
	input                             s_axis_tlast,

    output [C_AXIS_DATA_WIDTH-1:0]     m_axis_tdata,
	output [(C_AXIS_DATA_WIDTH/8)-1:0] m_axis_tkeep,
	output [QUIC_FULL_HEADER_PARSE_SIZE-1:0]      m_axis_tuser,
	output                             m_axis_tuser_lookup_success,
	output                             m_axis_tvalid,
	input                              m_axis_tready,
	output                             m_axis_tlast
);
    quic_param_fetch #(
        .C_AXIS_DATA_WIDTH(C_AXIS_DATA_WIDTH)
     ) quic_param_fetch (
        .axi_aclk                   (axi_aclk),
        .axi_resetn                 (axi_resetn),
        .s_axil_awvalid             (s_axil_awvalid),
        .s_axil_awaddr              (s_axil_awaddr),
        .s_axil_awready             (s_axil_awready),
        .s_axil_wvalid              (s_axil_wvalid),
        .s_axil_wdata               (s_axil_wdata),
        .s_axil_wready              (s_axil_wready),
        .s_axil_bvalid              (s_axil_bvalid),
        .s_axil_bresp               (s_axil_bresp),
        .s_axil_bready              (s_axil_bready),
        .s_axil_arvalid             (s_axil_arvalid),
        .s_axil_araddr              (s_axil_araddr),
        .s_axil_arready             (s_axil_arready),
        .s_axil_rvalid              (s_axil_rvalid),
        .s_axil_rdata               (s_axil_rdata),
        .s_axil_rresp               (s_axil_rresp),
        .s_axil_rready              (s_axil_rready),
        .s_axis_tdata               (s_axis_tdata),
        .s_axis_tkeep               (s_axis_tkeep),
        .s_axis_tuser               (s_axis_tuser),
        .s_axis_tvalid              (s_axis_tvalid),
        .s_axis_tready              (s_axis_tready),
        .s_axis_tlast               (s_axis_tlast),
        .m_axis_tdata               (m_axis_tdata),
        .m_axis_tkeep               (m_axis_tkeep),
        .m_axis_tuser               (m_axis_tuser),
        .m_axis_tuser_lookup_success(m_axis_tuser_lookup_success),
        .m_axis_tvalid              (m_axis_tvalid),
        .m_axis_tready              (m_axis_tready),
        .m_axis_tlast               (m_axis_tlast)
    );
endmodule
