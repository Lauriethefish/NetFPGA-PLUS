// Responsible for fetching the parameters for a QUIC connection.
// Takes in QUIC packets, removes their headers/extracts the connection ID,
// fetches the connection parameters from a hardware hash table.
import quic_conn_structs::*;


module quic_param_fetch
#(
    parameter C_AXIS_DATA_WIDTH
)
(
    input axis_aclk,
    input axis_resetn,

    // AXI Lite interface, used for adding/removing sets of cryptographic keys
    // for connections.
    output                        m_axil_awvalid,
	output                 [31:0] m_axil_awaddr,
	input                         m_axil_awready,
	output                        m_axil_wvalid,
	output                 [31:0] m_axil_wdata,
	input                         m_axil_wready,
	input                         m_axil_bvalid,
	input                   [1:0] m_axil_bresp,
	output                        m_axil_bready,
	output                        m_axil_arvalid,
	output                 [31:0] m_axil_araddr,
	input                         m_axil_arready,
	input                         m_axil_rvalid,
	input                  [31:0] m_axil_rdata,
	input                   [1:0] m_axil_rresp,
	output                        m_axil_rready,

    input [C_AXIS_DATA_WIDTH-1:0]     s_axis_tdata,
	input [(C_AXIS_DATA_WIDTH/8)-1:0] s_axis_tkeep,
	input quic_early_header_parse     s_axis_tuser,
	input                             s_axis_tvalid,
	output                            s_axis_tready,
	input                             s_axis_tlast,

    output [C_AXIS_DATA_WIDTH-1:0]     m_axis_tdata,
	output [(C_AXIS_DATA_WIDTH/8)-1:0] m_axis_tkeep,
	output quic_full_header_parse      m_axis_tuser,
	output                             m_axis_tvalid,
	input                              m_axis_tready,
	output                             m_axis_tlast
);

	assign m_axis_tdata  = s_axis_tdata;
	assign m_axis_tkeep  = s_axis_tkeep;

	// Assign temporary parameters.
	assign m_axis_tuser  = '{
		early_parse: s_axis_tuser,
		crypto_params: '{
			key: 4,
			packet_protection_iv: 5,
			header_protection: 6
		}
	};
	assign m_axis_tvalid = s_axis_tvalid;
	assign s_axis_tready = m_axis_tready;
	assign m_axis_tlast  = s_axis_tlast;





endmodule
