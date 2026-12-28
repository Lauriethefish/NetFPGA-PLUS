// Top module for exported IP: must use bit vectors for input/output instead
// of structs as using packed structs for this purpose is not supported
// by Vivado. (specifically, module top files must be Verilog, not SystemVerilog)

// See quic_conntable.sv for port documentations.

module quic_conntable_top
(
    input aclk,
    input aresetn,

    input  [165-1:0]                     s_axis_lkup_tdata,
    input                                s_axis_lkup_tvalid,
    output                               s_axis_lkup_tready,
    

    output [543-1:0]                     m_axis_lkup_tdata,
    output reg                           m_axis_lkup_tvalid,
    input                                m_axis_lkup_tready,

    input [94-1:0]                       s_axis_pktnum_update_tdata,
    input                                s_axis_pktnum_update_tvalid,
    output                               s_axis_pktnum_update_tready,


    input                                s_axil_awvalid,
	input                 [31:0]         s_axil_awaddr,
	output reg                           s_axil_awready,
	input                                s_axil_wvalid,
	input                 [31:0]         s_axil_wdata,
	output reg                           s_axil_wready,
	output reg                           s_axil_bvalid,
	output reg              [1:0]        s_axil_bresp,
	input                                s_axil_bready,
	input                                s_axil_arvalid,
	input                  [31:0]        s_axil_araddr,
	output reg                           s_axil_arready,
	output reg                           s_axil_rvalid,
	output reg             [31:0]        s_axil_rdata,
	output reg              [1:0]        s_axil_rresp,
	input                                s_axil_rready
);

    quic_conntable quic_conntable (
        .aclk                       (aclk),
        .aresetn                    (aresetn),
        .s_axis_lkup_tdata          (s_axis_lkup_tdata),
        .s_axis_lkup_tvalid         (s_axis_lkup_tvalid),
        .s_axis_lkup_tready         (s_axis_lkup_tready),
        .m_axis_lkup_tdata          (m_axis_lkup_tdata),
        .m_axis_lkup_tvalid         (m_axis_lkup_tvalid),
        .m_axis_lkup_tready         (m_axis_lkup_tready),
        .s_axis_pktnum_update_tdata (s_axis_pktnum_update_tdata),
        .s_axis_pktnum_update_tvalid(s_axis_pktnum_update_tvalid),
        .s_axis_pktnum_update_tready(s_axis_pktnum_update_tready),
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
        .s_axil_rready              (s_axil_rready)
    );

endmodule
