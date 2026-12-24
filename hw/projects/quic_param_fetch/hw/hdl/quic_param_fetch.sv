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
	// Asserted only if the provided connection in s_axis_tuser existed.
	output                             m_axis_tuser_lookup_success,
	output                             m_axis_tvalid,
	input                              m_axis_tready,
	output                             m_axis_tlast
);
	// Whether connection storage is ready for a request.
	wire table_ready;
	wire quic_conn_lookup_result table_r_value;

	wire table_r_value_v;
	wire table_delete_v;
	wire start_reading_connection_params;
	wire table_op_complete;

	/// FIFO to hold packets while their connection parameters are being looked
	/// up.
	/// Packet lookup begins when the first transfer of a packet enters the FIFO.
	/// By the time the next packet needs to enter the FIFO, the lookup will
	/// generally have completed, except for very short packets.

	localparam FIFO_DEPTH=16;

	// Set to 1 when the management interface (AXI-Lite) has
	// an outstanding transaction (write or delete).
	// Management takes priority over outgoing packets.
	reg awaiting_management_req;

	// 1 whenever a management request is ongoing that uses the connection params.
	reg conn_params_in_use;
	
	reg is_first_in_transfer;
	reg is_first_out_transfer;

	wire fifo_empty;
	wire fifo_full;

	wire params_fifo_empty;

	assign m_axis_tvalid = ~fifo_empty && (~params_fifo_empty || ~is_first_out_transfer);
	assign s_axis_tready =	~fifo_full && ((table_ready && !awaiting_management_req)
		|| !is_first_in_transfer);
	assign start_reading_connection_params = is_first_in_transfer
		&& s_axis_tvalid && s_axis_tready;

	wire quic_early_header_parse m_axis_tuser_early;

	wire quic_crypto_params crypto_params_fifo_out;
	assign m_axis_tuser = '{
		early_parse: m_axis_tuser_early,
		crypto_params: crypto_params_fifo_out
	};

	wire quic_crypto_params read_crypto_params = '{
		key: table_r_value.crypto_params.key,
		packet_protection_iv: table_r_value.crypto_params.packet_protection_iv
			^ 96'(table_r_value.decoded_packet_number),
		header_protection: table_r_value.crypto_params.header_protection
	};

	// Stores packet data while that packet's connection parameters are being
	// looked up.
	xpm_fifo_sync # (
       .FIFO_WRITE_DEPTH    (FIFO_DEPTH),
       .WRITE_DATA_WIDTH    (C_AXIS_DATA_WIDTH+C_AXIS_DATA_WIDTH/8+$bits(quic_early_header_parse)+1),
       .PROG_FULL_THRESH    (),
       .READ_MODE           ("FWFT"),
       .FIFO_READ_LATENCY   (0),
       .READ_DATA_WIDTH     (C_AXIS_DATA_WIDTH+C_AXIS_DATA_WIDTH/8+$bits(quic_early_header_parse)+1)
    ) input_fifo (
       .sleep            (1'b0),
       .rst              (!axi_resetn),
       .wr_clk           (axi_aclk),
       .wr_en            (s_axis_tvalid && s_axis_tready),
       .din              ({s_axis_tdata, s_axis_tkeep, s_axis_tuser, s_axis_tlast}),
       .full             (fifo_full),
       .prog_full        (),
       .wr_data_count    (),
       .overflow         (),
       .wr_rst_busy      (),
       .rd_en            (m_axis_tvalid && m_axis_tready),
       .dout             ({m_axis_tdata, m_axis_tkeep, m_axis_tuser_early, m_axis_tlast}),
       .data_valid       (),
       .empty            (fifo_empty),
       .prog_empty       (),
       .rd_data_count    (),
       .underflow        (),
       .rd_rst_busy      (),
       .injectsbiterr    (1'b0),
       .injectdbiterr    (1'b0),
       .sbiterr          (),
       .dbiterr          (),
       .almost_empty     (),
       .almost_full      (),
       .wr_ack           ()
    );

	// Stores crypto parameters that have been looked up, before they are
	// sent to the AXI-Stream master.
	xpm_fifo_sync # (
       .FIFO_WRITE_DEPTH    (FIFO_DEPTH),
       .WRITE_DATA_WIDTH    ($bits(quic_crypto_params)+1),
       .PROG_FULL_THRESH    (),
       .READ_MODE           ("FWFT"),
       .FIFO_READ_LATENCY   (0),
       .READ_DATA_WIDTH     ($bits(quic_crypto_params)+1)
	) completed_paramfetch_fifo (
       .sleep            (1'b0),
       .rst              (!axi_resetn),
       .wr_clk           (axi_aclk),
	   // Write whenever a non-management request completes, i.e. a read
	   // for connection parameters.
       .wr_en            (table_op_complete && ~conn_params_in_use),
       .din              ({table_r_value_v, read_crypto_params}),
       .full             (),
       .prog_full        (),
       .wr_data_count    (),
       .overflow         (),
       .wr_rst_busy      (),
	   // Read whenever outputting a new packet.
       .rd_en            (m_axis_tvalid && m_axis_tready && is_first_out_transfer),
       .dout             ({m_axis_tuser_lookup_success, crypto_params_fifo_out}),
       .data_valid       (),
       .empty            (params_fifo_empty),
       .prog_empty       (),
       .rd_data_count    (),
       .underflow        (),
       .rd_rst_busy      (),
       .injectsbiterr    (1'b0),
       .injectdbiterr    (1'b0),
       .sbiterr          (),
       .dbiterr          (),
       .almost_empty     (),
       .almost_full      (),
       .wr_ack           ()
    );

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
	localparam TRIGGER_WRITE_ADDRESS = 16'h0F00;
	// Writing to this address deletes a connection from storage.
	// Note that only the src/dst IP/port, DCID length and DCID need to be
	// written before this operation.
	localparam TRIGGER_DELETE_ADDRESS = 16'h0F04;

	localparam NUM_WORDS_STORAGE = $bits(connection_params_t)/32;

	reg [NUM_WORDS_STORAGE-1:0] [31:0] params_storage;
	wire connection_params_t params = connection_params_t'(params_storage);

	reg start_man_request;
	typedef enum { WRITE, DELETE } pending_man_req_type;
	pending_man_req_type pending_man_req;

	reg [31:0] latched_awaddr;
	wire [29:0] latched_awaddr_words = NUM_WORDS_STORAGE - latched_awaddr[31:2] - 1;

	always_ff @(posedge axi_aclk) begin
		if(!axi_resetn) begin
			params_storage <= '0;
			start_man_request <= '0;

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

			is_first_in_transfer <= '1;
			is_first_out_transfer <= '1;
			awaiting_management_req <= '0;
			pending_man_req <= WRITE;

			conn_params_in_use <= '0;
		end else begin
			/// AXI Lite interface for management

			// Begin table write once table is ready.
			if(awaiting_management_req && table_ready) begin
				start_man_request <= 1'b1;
				awaiting_management_req <= '0;
			end

			if(start_man_request) begin
				start_man_request <= '0;
			end

			if(table_op_complete && conn_params_in_use) begin
				conn_params_in_use <= '0;
				// Indicate a successful write response
				s_axil_bvalid <= 1;
				s_axil_bresp <= 2'b0;
			end

			// Generate ready signals for writes: slave is ready to accept a write
			// when there is a valid write address and data on the address/data buses.

			if(s_axil_awvalid && ~s_axil_awready && !conn_params_in_use) begin
				s_axil_awready <= 1;
			end else begin
				s_axil_awready <= 0;
			end

			if(s_axil_wvalid && ~s_axil_wready && !conn_params_in_use) begin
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
				&& ~conn_params_in_use) begin
				// Carry out the ordinary write.
				if(latched_awaddr_words < NUM_WORDS_STORAGE) begin
					// Write completes immediately.
					params_storage[latched_awaddr_words] <= s_axil_wdata;
					s_axil_bvalid <= 1;
					s_axil_bresp <= 2'b0;
				end

				// Finish writing the connection parameters, i.e. trigger a write into the parameter
				// storage.
				if(latched_awaddr == TRIGGER_WRITE_ADDRESS) begin
					// Prevent further reads from trying to use the parameters table.
					awaiting_management_req <= '1;
					// Indicate that we are not ready for more writes until this operation has completed.
					conn_params_in_use <= '1;
					pending_man_req <= WRITE;
				end

				if(latched_awaddr == TRIGGER_DELETE_ADDRESS) begin
					awaiting_management_req <= '1;
					conn_params_in_use <= '1;
					pending_man_req <= DELETE;
				end
			end else if(s_axil_bready && s_axil_bvalid) begin
				// Clear the response once the master is ready.
				s_axil_bvalid <= '0;
			end

			/// AXI Stream interface: input side
			if(m_axis_tvalid && m_axis_tready) begin
				is_first_out_transfer <= m_axis_tlast;
			end

			if(s_axis_tvalid && s_axis_tready) begin
				is_first_in_transfer <= s_axis_tlast;
			end
		end
	end

	wire [160-1:0] dcid_mask_rev = 160'((161'd1 << s_axis_tuser.quic_dcid_length*8) - 1);
	wire [160-1:0] dcid_mask = {<<1{dcid_mask_rev}};

	/// Connection parameters storage.
	wire quic_conn_key table_key = 
	start_man_request ? '{
		src_ip: params.src_ip,
		src_port: params.src_port,
		dst_ip: params.dst_ip,
		dst_port: params.dst_port,
		quic_dcid: params.dcid,
		quic_dcid_length_bytes: 5'(params.dcid_length)
	} : start_reading_connection_params ? '{
		src_ip: s_axis_tuser.udpip.src_addr,
		src_port: s_axis_tuser.udpip.src_port,
		dst_ip: s_axis_tuser.udpip.dst_addr,
		dst_port: s_axis_tuser.udpip.dst_port,
		// Mask out the DCID so that only the portion within its length is non-zero
		quic_dcid: s_axis_tuser.quic_dcid & dcid_mask,
		quic_dcid_length_bytes: s_axis_tuser.quic_dcid_length
	} : '0;
	wire quic_conn_value table_w_value = '{
		crypto_params: '{
			key: params.quic_key,
			packet_protection_iv: params.quic_iv,
			header_protection: params.quic_hp_key
		},
		most_recent_packet_number: 0
	};

	quic_conntable_top #(
		.NUM_ENTRIES(1024)
	 ) quic_conntable_top (
		.clk             (axi_aclk),
		.rst             (!axi_resetn),
		.ready           (table_ready),
		.key             (table_key),
		.packet_no_length(s_axis_tuser.quic_trunc_packet_number_length),
		.packet_no       (s_axis_tuser.quic_trunc_packet_number),
		.w_value         (table_w_value),
		.r_value         (table_r_value),
		.op_complete     (table_op_complete),
		.r_value_v       (table_r_value_v),
		.delete_v        (table_delete_v),
		.start_read      (start_reading_connection_params),
		.start_write     (start_man_request && pending_man_req == WRITE),
		.start_delete    (start_man_request && pending_man_req == DELETE)
	);
endmodule
