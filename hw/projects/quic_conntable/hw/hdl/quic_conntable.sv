import quic_conn_structs::*;

package conntable_interface;
    /// The structure below is accessed in 32 bit words to write the parameters,
    /// and finally a special memory address is written to to indicate that
    /// the parameters are complete and should be written into the parameter
    /// storage IP.
    typedef struct packed {
        logic [31:0] src_ip;
        logic [31:0] dst_ip;
        logic [15:0] src_port;
        logic [15:0] dst_port;
        // Current most recently successfully processed packet number.
        logic [63:0] packet_no;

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
endpackage


module quic_conntable
(
    input aclk,
    input aresetn,

    // Main streaming AXI interface used for packet information lookup.

    input  quic_conn_key                 s_axis_lkup_tdata,
    input                                s_axis_lkup_tvalid,
    output                               s_axis_lkup_tready,
    

    output quic_conn_lookup_result       m_axis_lkup_tdata,
    output reg                           m_axis_lkup_tvalid,
    input                                m_axis_lkup_tready,

    input quic_packet_num_update_req     s_axis_pktnum_update_tdata,
    input                                s_axis_pktnum_update_tvalid,
    output                               s_axis_pktnum_update_tready,

    // AXI-Lite interface used for management duties.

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
    // Interface to CAM (Content Addressable Memory) IP.

    localparam KEY_WIDTH=$bits(quic_conn_key);
    localparam RESPONSE_WIDTH=$bits(quic_conn_value);


    localparam S_LKUP_KEY_POS = 0;
    localparam S_LKUP_WIDTH= 8 * ((KEY_WIDTH+7)/8);

    wire [160-1:0] dcid_length_mask = ~(160'('1) >> s_axis_lkup_tdata.quic_dcid_length_bytes*8);
    wire [160-1:0] s_axis_lkup_dcid_masked = s_axis_lkup_tdata.quic_dcid & dcid_length_mask;

    

    reg [S_LKUP_WIDTH-1:0]  cam_s_axis_lkup_tdata_r;
    reg                     cam_s_axis_lkup_tvalid_r;
    wire                    cam_s_axis_lkup_tready;

    localparam M_LKUP_RESP_POS = 0;
    localparam M_LKUP_FLAG_POS = 8 * ((RESPONSE_WIDTH + 7) / 8);
    localparam M_LKUP_KEY_POS = 8 * (1 + (RESPONSE_WIDTH + 7) / 8);
    localparam M_LKUP_WIDTH = 8 * (((KEY_WIDTH + 7) / 8) + 1 + ((RESPONSE_WIDTH + 7) / 8));

    wire                    cam_m_axis_lkup_tvalid;
    wire [M_LKUP_WIDTH-1:0] cam_m_axis_lkup_tdata;
    wire                    cam_m_axis_lkup_tready;

    wire quic_conn_value    cam_m_axis_lkup_value = cam_m_axis_lkup_tdata[$bits(quic_conn_value)-1:M_LKUP_RESP_POS];
    wire                    cam_m_axis_lkup_matchflag = cam_m_axis_lkup_tdata[M_LKUP_FLAG_POS];

    localparam S_HWUI_OP_POS = 0;
    localparam S_HW_UI_KEY_POS = 8;
    localparam S_HWUI_RESP_POS = 8 + 8 * ((KEY_WIDTH+7)/8);
    localparam S_HWUI_WIDTH = S_HWUI_RESP_POS + 8 * ((RESPONSE_WIDTH+7)/8);

    reg [S_HWUI_WIDTH-1:0]  cam_s_axis_hwui_tdata_r;
    reg                     cam_s_axis_hwui_tvalid_r;
    // Unused because we wait for the whole management response to be received before continuing.
    wire                    cam_s_axis_hwui_tready;

    localparam M_HWUI_OP_POS=0;
    localparam M_HWUI_COUNT_POS=8;
    localparam M_HWUI_WIDTH=8 + 16;

    wire [M_HWUI_WIDTH-1:0] cam_m_axis_hwui_tdata;
    wire                    cam_m_axis_hwui_tvalid;
    wire                    cam_m_axis_hwui_tready;

    // TODO: bit errors. Are they enabled?
    cam_0
    cam_0 (
        .rstn              (aresetn),
        .rst_busy          (),
        .key_clk           (aclk),
        .s_axis_lkup_tvalid(cam_s_axis_lkup_tvalid_r),
        .s_axis_lkup_tdata (cam_s_axis_lkup_tdata_r),
        .s_axis_lkup_tready(cam_s_axis_lkup_tready),
        .m_axis_lkup_tvalid(cam_m_axis_lkup_tvalid),
        .m_axis_lkup_tdata (cam_m_axis_lkup_tdata),
        .m_axis_lkup_tready(cam_m_axis_lkup_tready),
        .s_axis_hwui_tvalid(cam_s_axis_hwui_tvalid_r),
        .s_axis_hwui_tdata (cam_s_axis_hwui_tdata_r),
        .s_axis_hwui_tready(cam_s_axis_hwui_tready),
        .m_axis_hwui_tvalid(cam_m_axis_hwui_tvalid),
        .m_axis_hwui_tdata (cam_m_axis_hwui_tdata),
        .m_axis_hwui_tready(cam_m_axis_hwui_tready),

        // Software AXI management interface
        // May provide useful for software debugging.
        // The QUIC connection manager uses its own interface.
        .s_axi_aclk        (aclk),
        .s_axi_aresetn     (aresetn),
        .s_axi_awaddr      ('0),
        .s_axi_awvalid     ('0),
        .s_axi_awready     (),
        .s_axi_wdata       ('0),
        .s_axi_wstrb       ('0),
        .s_axi_wvalid      ('0),
        .s_axi_wready      (),
        .s_axi_bresp       (),
        .s_axi_bvalid      (),
        .s_axi_bready      ('0),
        .s_axi_araddr      ('0),
        .s_axi_arvalid     ('0),
        .s_axi_arready     (),
        .s_axi_rdata       (),
        .s_axi_rvalid      (),
        .s_axi_rready      ('0),
        .s_axi_rresp       (),

        // TODO
        .sbiterr           (),
        .dbiterr           (),
        .debug_status      ()
    );

    // Register file for storing most recently received packet number.

    localparam NUMBER_PKT_NUMS=256;

    reg [NUMBER_PKT_NUMS-1:0][61:0] pktnum_storage;
    reg [CONN_SLOTID_SIZE-1:0] next_free_slotid;

    reg                        pending_man_pktnum_write_valid;
    reg [CONN_SLOTID_SIZE-1:0] pending_man_pktnum_write_addr;
    reg [61:0]                 pending_man_pktnum_write_num;                

    reg                        pending_pktnum_write_valid;
    reg [CONN_SLOTID_SIZE-1:0] pending_pktnum_write_addr;
    reg [61:0]                 pending_pktnum_write_num;
    
    quic_conn_value        cam_m_axis_lkup_tvalue_r;
    reg                    cam_m_axis_lkup_tvalid_r;
    reg                    cam_m_axis_lkup_tmatch_r;

    assign cam_m_axis_lkup_tready = ~cam_m_axis_lkup_tvalid_r;
    assign s_axis_lkup_tready = ~cam_s_axis_lkup_tvalid_r;
    assign s_axis_pktnum_update_tready = ~pending_pktnum_write_valid
        && ~pending_man_pktnum_write_valid;

    // AXI-Lite registers

    import conntable_interface::*;

    reg [31:0] latched_awaddr;
    wire [29:0] latched_awaddr_words = NUM_WORDS_STORAGE - latched_awaddr[31:2] - 1;

	reg [NUM_WORDS_STORAGE-1:0] [31:0] params_storage;
	wire connection_params_t params = connection_params_t'(params_storage);

    // We do not pipeline connection creation or deletion requests,
    // as they are small in number.
    // Such a request is only started if there isn't one ongoing, so we always
    // have space to accept an output from one.
    assign cam_m_axis_hwui_tready = 1;

    always_ff @(posedge aclk) begin
        if(!aresetn) begin
            pktnum_storage <= '0;
            next_free_slotid <= '0;

            m_axis_lkup_tdata <= '0;
            m_axis_lkup_tvalid <= '0;

            s_axil_awready <= 0;
            s_axil_wready <= 0;
            s_axil_bvalid <= 0;
            s_axil_bresp <= 0;
            s_axil_arready <= 0;
            s_axil_rvalid <= 0;
            s_axil_rdata <= 0;
            s_axil_rresp <= 0;
            latched_awaddr <= 0;

            params_storage <= 0;
            pending_man_pktnum_write_addr <= 0;
            pending_man_pktnum_write_valid <= 0;
            pending_man_pktnum_write_num <= 0;

            pending_pktnum_write_addr <= 0;
            pending_pktnum_write_valid <= 0;
            pending_pktnum_write_num <= 0;

            cam_m_axis_lkup_tvalue_r <= 0;
            cam_m_axis_lkup_tvalid_r <= 0;
            cam_m_axis_lkup_tmatch_r <= 0;

            cam_s_axis_hwui_tdata_r <= 0;
            cam_s_axis_hwui_tvalid_r <= 0;
            cam_s_axis_lkup_tdata_r <= 0;
            cam_s_axis_lkup_tvalid_r <= 0;
        end else begin
            // Register output from CAM IP.
            if(cam_m_axis_lkup_tready) begin
                cam_m_axis_lkup_tvalid_r <= cam_m_axis_lkup_tvalid;
                cam_m_axis_lkup_tvalue_r <= cam_m_axis_lkup_value;
                cam_m_axis_lkup_tmatch_r <= cam_m_axis_lkup_matchflag;
            end

            // Provide input from the slave side, triggering a lookup.
            if(s_axis_lkup_tready) begin
                cam_s_axis_lkup_tdata_r <= quic_conn_key'{
                    quic_dcid: s_axis_lkup_dcid_masked,
                    quic_dcid_length_bytes: s_axis_lkup_tdata.quic_dcid_length_bytes
                };
                cam_s_axis_lkup_tvalid_r <= s_axis_lkup_tvalid;
            end

            if(cam_s_axis_lkup_tready && cam_s_axis_lkup_tvalid_r) begin
                cam_s_axis_lkup_tvalid_r <= 0;
            end

            if(cam_s_axis_hwui_tready && cam_s_axis_hwui_tvalid_r) begin
                cam_s_axis_hwui_tvalid_r <= 0;
            end

            // Initiate packet number writes from successfully decrypted packets.
            if(s_axis_pktnum_update_tready) begin
                pending_pktnum_write_valid <= s_axis_pktnum_update_tvalid;
                pending_pktnum_write_addr <= s_axis_pktnum_update_tdata.slot_idx;
                pending_pktnum_write_num <= s_axis_pktnum_update_tdata.packet_num_successfully_decrypted;
            end

            // Initiate packet number writes from management requests.
            if(pending_man_pktnum_write_valid) begin
                pending_pktnum_write_valid <= 1;
                pending_pktnum_write_addr <= pending_man_pktnum_write_addr;
                pending_pktnum_write_num <= pending_man_pktnum_write_num;
                pending_man_pktnum_write_valid <= 0;
            end

            // Lookup packet number and provide output when there is valid
            // data at the CAM output.
            if(pending_pktnum_write_valid) begin
                pktnum_storage[pending_pktnum_write_addr] <= pending_pktnum_write_num;
                pending_pktnum_write_valid <= 0;
            end else if(cam_m_axis_lkup_tvalid_r && ~m_axis_lkup_tvalid) begin
                m_axis_lkup_tvalid <= 1;
                cam_m_axis_lkup_tvalid_r <= 0;

                if(cam_m_axis_lkup_tmatch_r) begin
                    m_axis_lkup_tdata <= quic_conn_structs::quic_conn_lookup_result'{
                        value: cam_m_axis_lkup_value,
                        most_recent_packet_num: pktnum_storage[cam_m_axis_lkup_tvalue_r.slot_idx],
                        lookup_success: 1
                    };
                end else begin
                    m_axis_lkup_tdata <= quic_conn_structs::quic_conn_lookup_result'{
                        value: 0,
                        most_recent_packet_num: 0,
                        lookup_success: 0
                    };
                end
            end

            if(m_axis_lkup_tvalid && m_axis_lkup_tready) begin
                m_axis_lkup_tvalid <= 0;
            end

            // Implement management (AXI-Lite) interface.

            // Generate ready signals for writes: slave is ready to accept a write
			// when there is a valid write address and data on the address/data buses.

			if(s_axil_awvalid && ~s_axil_awready && ~cam_s_axis_hwui_tvalid_r) begin
				s_axil_awready <= 1;
			end else begin
				s_axil_awready <= 0;
			end

			if(s_axil_wvalid && ~s_axil_wready && ~cam_s_axis_hwui_tvalid_r) begin
				s_axil_wready <= 1;
			end else begin
				s_axil_wready <= 0;
			end

			// Buffer write address once it becomes valid, and before we have 
            // declared we are ready for the transaction.
			if(~s_axil_awready && s_axil_awvalid) begin
				latched_awaddr <= s_axil_awaddr;
			end

            if(s_axil_awready && s_axil_awvalid && s_axil_wready && s_axil_wvalid) begin
                // Carry out the ordinary write.
				if(latched_awaddr_words < NUM_WORDS_STORAGE) begin
					// Write completes immediately.
					params_storage[latched_awaddr_words] <= s_axil_wdata;
					s_axil_bvalid <= 1;
					s_axil_bresp <= 2'b0;
				end

                if(latched_awaddr == TRIGGER_WRITE_ADDRESS || latched_awaddr == TRIGGER_DELETE_ADDRESS) begin
                    // Operation type
                    cam_s_axis_hwui_tdata_r[S_HWUI_OP_POS+7:S_HWUI_OP_POS] <= latched_awaddr == TRIGGER_WRITE_ADDRESS
                        ? 8'h00 : 8'h02;
                    // Key
                    cam_s_axis_hwui_tdata_r[S_HW_UI_KEY_POS+$bits(quic_conn_key)-1:S_HW_UI_KEY_POS] <=
                        quic_conn_key'{
                            quic_dcid: params.dcid,
                            quic_dcid_length_bytes: 5'(params.dcid_length)
                        };

                    // Response
                    cam_s_axis_hwui_tdata_r[S_HWUI_RESP_POS+$bits(quic_conn_value)-1:S_HWUI_RESP_POS] <=
                        quic_conn_value'{
                            src_ip: params.src_ip,
                            src_port: params.src_port,
                            dst_ip: params.dst_ip,
                            dst_port: params.dst_port,
                            crypto_params: '{
                                key: params.quic_key,
                                packet_protection_iv: params.quic_iv,
                                header_protection: params.quic_hp_key
                            },
                            slot_idx: next_free_slotid
                        };

                    cam_s_axis_hwui_tvalid_r <= 1;

                    // Write the pending management request, which will take precedence over any other
                    // packet number writes.
                    pending_man_pktnum_write_addr <= next_free_slotid;
                    pending_man_pktnum_write_num <= 62'(params.packet_no);
                    pending_man_pktnum_write_valid <= 1;

                    next_free_slotid <= next_free_slotid + 1;
        
                end
            end else if(s_axil_bready && s_axil_bvalid) begin
                s_axil_bvalid <= '0;
            end
            
            // Indicate completion of write operation.
            if(cam_m_axis_hwui_tvalid) begin
                s_axil_bvalid <= 1;
                s_axil_bresp <= 2'b0;
            end
        end
    end


endmodule
