// Responsible for fetching the parameters for a QUIC connection.
// Takes in QUIC packets, removes their headers/extracts the connection ID,
// fetches the connection parameters from a hardware hash table.
import quic_conn_structs::*;


module quic_param_fetch
#(
    parameter C_AXIS_DATA_WIDTH
)
(
	// Note: AXI stream and AXI Lite are expected to share the same clock.
    input axi_aclk,
    input axi_resetn,

    // AXI Lite interface, used for adding/removing sets of cryptographic keys
    // for connections.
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

	/// AXI Lite interface for writing crypto parameters.
	///
	/// The structure below is accessed in 32 bit words to write the parameters,
	/// and finally a special memory address is written to to indicate that
	/// the parameters are complete and should be written into the parameter
	/// storage IP.
	typedef struct packed {
		logic [31:0] src_ip;
		logic [31:0] dst_ip;
		logic [15:0] src_port;
		logic [15:0] dst_port;
		logic [31:0] dcid_length;
		logic [160-1:0] dcid;

		logic [127:0] quic_key;
		logic [12*8-1:0] quic_iv;
		logic [127:0] quic_hp_key;
	} connection_params_t;

	// Writing to this address saves the connection into storage.
	localparam TRIGGER_WRITE_ADDRESS = 16'hFF00;

	localparam NUM_WORDS_STORAGE = $bits(connection_params_t)/32;

	reg [NUM_WORDS_STORAGE-1:0] [31:0] params_storage;
	wire connection_params_t params = connection_params_t'(params_storage);

	// 1 if we are currently writing connection parameters to storage.
	// This prevents another set of connection parameters from starting a write
	// until that first write is complete.
	reg writing_connection_params;

	reg start_writing_connection_params;

	reg [31:0] latched_awaddr;
	wire [29:0] latched_awaddr_words = NUM_WORDS_STORAGE - latched_awaddr[31:2] - 1;
	wire table_op_complete;

	always_ff @(posedge axi_aclk) begin
		if(!axi_resetn) begin
			params_storage <= '0;
			writing_connection_params <= '0;
			start_writing_connection_params <= '0;

			s_axil_awready <= '0;
			s_axil_bvalid <= '0;

			s_axil_wready <= '0;
			s_axil_bresp <= '0;
			s_axil_awready <= '0;
			s_axil_arready <= '0;
			s_axil_rvalid <= '0;
			s_axil_rdata <= '0;
			s_axil_rresp <= '0;
			latched_awaddr <= '0;
		end else begin
			// Simulate writing of connection parameters in a single clock cycle for now.
			if(start_writing_connection_params) begin
				start_writing_connection_params <= '0;
			end

			if(table_op_complete) begin
				writing_connection_params <= '0;
			end

			// Generate ready signals for writes: slave is ready to accept a write
			// when there is a valid write address and data on the address/data buses.

			if(s_axil_awvalid && ~s_axil_awready && !writing_connection_params) begin
				s_axil_awready <= 1;
			end else begin
				s_axil_awready <= 0;
			end

			if(s_axil_wvalid && ~s_axil_wready && !writing_connection_params) begin
				s_axil_wready <= 1;
			end else begin
				s_axil_wready <= 0;
			end

			// Buffer write address once it becomes valid, and before we have
			// declared we are ready for the transaction.
			if(~s_axil_awready && s_axil_awvalid) begin
				latched_awaddr <= s_axil_awaddr;
			end

			if(s_axil_awready && s_axil_awvalid && s_axil_wready && s_axil_wvalid
				&& ~s_axil_bvalid) begin
				// Indicate a successful write response
				s_axil_bvalid <= 1;
				s_axil_bresp <= 2'b0;

				// Carry out the ordinary write.
				if(latched_awaddr_words < NUM_WORDS_STORAGE) begin
					params_storage[latched_awaddr_words] <= s_axil_wdata;
				end

				if(latched_awaddr == TRIGGER_WRITE_ADDRESS) begin
					writing_connection_params <= '1;
					start_writing_connection_params <= '1;
				end
			end else if(s_axil_bready && s_axil_bvalid) begin
				// Clear the response once the master is ready.
				s_axil_bvalid <= '0;
			end
		end
	end

	/// Connection parameters storage.
	wire quic_conn_key table_key = '{
		src_ip: params.src_ip,
		src_port: params.src_port,
		dst_ip: params.dst_ip,
		dst_port: params.dst_port,
		quic_dcid: params.dcid,
		quic_dcid_length_bytes: 5'(params.dcid_length)
	};
	wire quic_conn_lookup_result table_r_value;
	wire quic_conn_value table_w_value = '{
		crypto_params: '{
			key: params.quic_key,
			packet_protection_iv: params.quic_iv,
			header_protection: params.quic_hp_key
		},
		most_recent_packet_number: 0
	};
	wire table_r_value_v;
	wire table_delete_v;
	wire table_ready;

	quic_conntable_top #(
		.NUM_ENTRIES(1024)
	 ) quic_conntable_top (
		.clk             (axi_aclk),
		.rst             (!axi_resetn),
		.ready           (table_ready),
		.key             (table_key),
		.packet_no_length('0),
		.packet_no       ('0),
		.w_value         (table_w_value),
		.r_value         (table_r_value),
		.op_complete     (table_op_complete),
		.r_value_v       (table_r_value_v),
		.delete_v        (table_delete_v),
		.start_read      (0),
		.start_write     (start_writing_connection_params),
		.start_delete    (0)
	);
endmodule
