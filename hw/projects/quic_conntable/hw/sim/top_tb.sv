import quic_conn_structs::*;
import conntable_interface::*;

module top_tb #(
    parameter real CORE_PERIOD = 2.9
);
    reg clk = 0;
    reg rst = 1;

    always #(CORE_PERIOD / 2) clk = ~clk;

    quic_conn_key                     s_axis_lkup_tdata = 0;
    reg                               s_axis_lkup_tvalid = 0;
    wire                              s_axis_lkup_tready;
    

    wire quic_conn_lookup_result      m_axis_lkup_tdata;
    wire                              m_axis_lkup_tvalid;
    reg                               m_axis_lkup_tready = 0;

    quic_packet_num_update_req        s_axis_pktnum_update_tdata = 0;
    reg                               s_axis_pktnum_update_tvalid = 0;
    wire                              s_axis_pktnum_update_tready;

    reg                 s_axil_awvalid = 0;
	reg  [31:0]         s_axil_awaddr = 0;
	wire                s_axil_awready;
	reg                 s_axil_wvalid = 0;
	reg  [31:0]         s_axil_wdata = 0;
	wire                s_axil_wready;
	reg                 s_axil_bvalid;
	reg    [1:0]        s_axil_bresp;
	reg                 s_axil_bready = 0;
	reg                 s_axil_arvalid = 0;
	reg   [31:0]        s_axil_araddr = 0;
	wire                s_axil_arready;
	wire                s_axil_rvalid;
	wire  [31:0]        s_axil_rdata;
	wire   [1:0]        s_axil_rresp;
	reg                 s_axil_rready = 0;

    // Performs a write to the AXI-Lite interface.
    task axil_write(
        input [31:0] address,
        input [31:0] value);
        @(negedge clk);
        s_axil_awaddr = address;
        s_axil_awvalid = 1;
        s_axil_wvalid = 1;
        s_axil_wdata = value;
        wait (s_axil_wready && s_axil_awready) @(posedge clk);

        @(negedge clk);
        s_axil_wvalid = 0;
        s_axil_awvalid = 0;

        wait(s_axil_bvalid) @(posedge clk);
        s_axil_bready = 1;
        wait(~s_axil_bvalid) @(posedge clk);
    endtask

    // Sends a management request with the given parameters over the AXI-Lite
    // interface, and waits for it to finish.
    task perform_management_req(
        // Address to write to complete the operation: indicates if it is a read or a write
        input [31:0]                             final_addr,
        conntable_interface::connection_params_t params);

	    automatic reg [NUM_WORDS_STORAGE-1:0] [31:0] params_storage = params;

        for(int i = 0; i < NUM_WORDS_STORAGE; i++) begin
            axil_write(i*4, params_storage[NUM_WORDS_STORAGE-i-1]);
        end
        
        axil_write(final_addr, 0);
    endtask

    // As above but specifically for a write request.
    task perform_management_write(conntable_interface::connection_params_t params);
        perform_management_req(TRIGGER_WRITE_ADDRESS, params);
    endtask

    // As above but specifically for a delete request.
    task perform_management_delete(conntable_interface::connection_params_t params);
        perform_management_req(TRIGGER_DELETE_ADDRESS, params);
    endtask

    // Sends a lookup request to the AXI stream.
    task perform_lookup_req(
        input quic_conn_key key);
        @(negedge clk);
        s_axis_lkup_tdata = key;
        s_axis_lkup_tvalid = 1;
        wait (s_axis_lkup_tready) @(posedge clk);
        @(negedge clk);
        s_axis_lkup_tvalid = 0;
    endtask

    // Expects the given result of a lookup on the AXI stream
    task expect_lookup_result(
        input quic_conn_lookup_result res);
        wait (m_axis_lkup_tvalid) @(posedge clk);
        assert(m_axis_lkup_tdata == res) else $error("Lookup data didn't match expected value");
        m_axis_lkup_tready = 1;
        wait (~m_axis_lkup_tvalid) @(posedge clk);
    endtask

    // Sends a packet number update request down the AXI stream.
    task perform_pktnum_update_req(
        input quic_packet_num_update_req req);
        @(negedge clk);
        s_axis_pktnum_update_tdata = req;
        s_axis_pktnum_update_tvalid = 1;
        wait (s_axis_pktnum_update_tready) @(posedge clk);
        @(negedge clk);
        s_axis_pktnum_update_tvalid = 0;
    endtask

    // Example connection used for tests
    connection_params_t test_params = '{
        src_ip: 32'h01020304,
        dst_ip: 32'h05060708,
        src_port: 16'h8080,
        dst_port: 16'h4040,
        packet_no: '1,
        dcid_length: 8,
        dcid: "ABCDEFGH",
        quic_key: 32'h01010101,
        quic_iv: 32'h02020202,
        quic_hp_key: 32'h03030303
    };

    // Second example connection used in the tests
    connection_params_t test_params_2 = '{
        src_ip: 32'hA5A6A7A8,
        dst_ip: 32'hA1A2A3A4,
        src_port: 16'h8888,
        dst_port: 16'h4444,
        packet_no: 32'd2434554,
        dcid_length: 4,
        dcid: "ABCD",
        quic_key:    32'hF1F1F1F1,
        quic_iv:     32'hF2F2F2F2,
        quic_hp_key: 32'hF3F3F3F3
    };

    function quic_conn_value get_conn_value(connection_params_t params, int slotidx);
        return '{
            src_ip: params.src_ip,
            src_port: params.src_port,
            dst_ip: params.dst_ip,
            dst_port: params.dst_port,
            crypto_params: '{
                key: params.quic_key,
                packet_protection_iv: params.quic_iv,
                header_protection: params.quic_hp_key 
            },
            slot_idx: slotidx
        };
    endfunction

    function quic_conn_key get_conn_key(connection_params_t params);
        return '{
            quic_dcid: params.dcid,
            quic_dcid_length_bytes: 5'(params.dcid_length)
        };
    endfunction

    // First connection should use slot 0, and the second added slot 1.
    quic_conn_key test_params_key = get_conn_key(test_params);
    quic_conn_value test_params_value = get_conn_value(test_params, 0);

    quic_conn_key test_params_2_key = get_conn_key(test_params_2);
    quic_conn_value test_params_2_value = get_conn_value(test_params_2, 1);

    // Verifies writing and retrieving a single connection, changing
    // its packet number, and deleting the connection.
    task test_basicusage;
        // Write an initial set of parameters
        $display("Sending management write");
        perform_management_write(test_params);
        $display("Finished");

        $display("Sending lookup req");
        perform_lookup_req(test_params_key);


        // Expect the same parameters back
        $display("Expecting response");
        expect_lookup_result('{
            value: test_params_value,
            most_recent_packet_num: 62'(test_params.packet_no),
            lookup_success: 1
        });
        $display("Finished");

        // Update the packet number
        $display("Updating packet number");
        perform_pktnum_update_req('{
            slot_idx: 0,
            // Example packet number
            packet_num_successfully_decrypted: 62'd35
        });
        $display("Finished");

        // Expect that the packet number has been updated.
        $display("Sending lookup req");
        perform_lookup_req(test_params_key);

        $display("Expecting new packet number");
        expect_lookup_result('{
            value: test_params_value,
            most_recent_packet_num: 62'd35,
            lookup_success: 1
        });
        $display("Finished");

        $display("Deleting the connection");
        perform_management_delete(test_params);

        $display("Sending lookup req");
        perform_lookup_req(test_params_key);

        $display("Expecting nomatch on lookup");
        expect_lookup_result('{
            value: 0,
            most_recent_packet_num: 0,
            lookup_success: 0
        });
    endtask

    // Verifies that with two different connections, the parameters from one connection
    // do not leak to the other.
    task test_twoconnections;
        $display("Writing connection 1");
        perform_management_write(test_params);
        $display("Finished");

        $display("Writing connection 2");
        perform_management_write(test_params_2);
        perform_management_write(test_params_2);
        $display("Finished");

        $display("Sending two read operations back to back");
        perform_lookup_req(test_params_key);
        perform_lookup_req(test_params_2_key);
        $display("Finished");

        $display("Checking the two responses");
        expect_lookup_result('{
            value: test_params_value,
            most_recent_packet_num: 62'(test_params.packet_no),
            lookup_success: 1
        });

        expect_lookup_result('{
            value: test_params_2_value,
            most_recent_packet_num: 62'(test_params_2.packet_no),
            lookup_success: 1
        });

        $display("Finished");
    endtask

    // Hammers packet number change, lookup and creation requests, and makes sure
    // the system does not lock up.
    // TODO: Implement this. For now we have sufficient verification to continue development.
    task test_arbitration;
    endtask

    task do_reset;
        rst = 1;
        repeat (1000) @(negedge clk);
        rst = 0;
    endtask

    initial begin
        $display("reset");
        do_reset();

        $display("RUNNING BASIC USAGE TEST");
        test_basicusage();

        $display("reset");
        do_reset();

        $display("RUNNING TWO CONNECTIONS TEST");
        test_twoconnections();

       


        

        $finish;
    end

    quic_conntable quic_conntable (
        .aclk                       (clk),
        .aresetn                    (~rst),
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
