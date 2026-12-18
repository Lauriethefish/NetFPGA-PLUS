import quic_conn_structs::*;

module top_tb #(
    parameter real CORE_PERIOD = 2.9
);
    reg clk = 0;
    reg rst = 1;


    wire ready;
    quic_conn_key key = 0;

    reg [1:0] packet_no_length = 0;
    reg [31:0] packet_no = 0;

    quic_conn_value w_value = 0;
    wire quic_conn_lookup_result r_value;
    wire op_complete;
    wire r_value_v;
    wire delete_v;

    reg start_read = 0;
    reg start_write = 0;
    reg start_delete = 0;


    always #(CORE_PERIOD / 2) clk = ~clk;

    initial begin
        repeat (100) @(negedge clk);
        rst = 0;

        @(posedge clk);


        // Store connection parameters.
        // Example connection key.
        key = '{
            src_ip: 32'hABCDABCD,
            src_port: 16'd8080,
            dst_ip: 32'hCDEFCDEF,
            dst_port: 16'd443,
            quic_dcid: 160'hACACACAC,
            quic_dcid_length_bytes: 4
        };
        w_value = '{
            crypto_params: '{
                key: CRYPTO_PARAM_SIZE'('1),
                packet_protection_iv: CRYPTO_PARAM_SIZE'('1),
                header_protection: CRYPTO_PARAM_SIZE'('1)
            },
            most_recent_packet_number: 62'h12FF
        };

        start_write = 1;
        
        @(posedge clk);
        start_write = 0;
        wait (ready);
        @(posedge clk);

        // Read same connection back.
        packet_no = 32'h00;
        packet_no_length = 0;

        start_read = 1;
        @(posedge clk);
        start_read = 0;
        wait (op_complete) @(posedge clk);
        assert(r_value_v) else $error("Expected successful read");
        assert(r_value.crypto_params == w_value.crypto_params)
            else $error("Wrong crypto parameters retrieved");
        // Within the window of +-(1/2 * 256), 1300 is the decode for a packet
        // number of 00.
        assert(r_value.decoded_packet_number == 16'h1300)
            else $error("Wrong packet number decoded");
        wait (ready);


        // Read a different connection, and check this fails
        @(posedge clk);
        key.quic_dcid = 160'hACACACAD; // D instead of C
        start_read = 1;
        @(posedge clk);
        start_read = 0;
        wait (op_complete) @(posedge clk);
        assert(!r_value_v);

        // Add another entry for that connection.
        // Note this entry will have the same hash (because our current
        // hasher doesn't include connection ID)
        @(posedge clk);
        w_value.crypto_params = '0; // Instead of '1
        w_value.most_recent_packet_number = 62'h1234;
        start_write = 1;
        @(posedge clk);
        start_write = 0;
        wait (op_complete) @(posedge clk);

        // Read both entries and check this succeeds
        @(posedge clk);
        packet_no = 32'h35;
        packet_no_length = 0;
        start_read = 1;
        @(posedge clk);
        start_read = 0;
        wait (op_complete) @(posedge clk);
        assert(r_value_v) else $error("Expected successful read");
        assert(r_value.crypto_params == '0)
            else $error("Wrong crypto parameters retrieved, expected '0");
        assert(r_value.decoded_packet_number == 16'h1235)
            else $error("Wrong packet number decoded");

        @(posedge clk);
        key.quic_dcid = 160'hACACACAC; // (first entry DCID)
        // 0x1300 + 0x80 + 1 (half the window size + 1) is 0x1381
        // So packet 0x81 should get extended to 0x1381
        // Without the earlier read for this connection, the most recent packet number will be
        // 0x12FF, causing 0x81 to get extended to 0x1281.
        packet_no = 32'h81;
        packet_no_length = 0;
        start_read = 1;
        @(posedge clk);
        start_read = 0;
        wait (op_complete) @(posedge clk);
        assert(r_value_v) else $error("Expected successful read");
        assert(r_value.crypto_params == ($bits(quic_crypto_params))'('1))
            else $error("Wrong crypto parameters retrieved, expected '1");
        // The packet number should have been updated by the first read.
        // Verify the new decoded packet number reflects this
        assert(r_value.decoded_packet_number == 16'h1381)
            else $error("Wrong packet number decoded");


        // Delete the original entry, and check this succeeds
        @(posedge clk);
        start_delete = 1;
        @(posedge clk);
        start_delete = 0;
        wait (op_complete) @(posedge clk);
        assert(delete_v)
            else $error("Expected successful delete");
        @(posedge clk);
        wait(ready);

        // Delete the same value again, and check that fails
        @(posedge clk);
        start_delete = 1;
        @(posedge clk);
        start_delete = 0;
        wait (op_complete) @(posedge clk);
        assert(!delete_v)
            else $error("Delete succeeded when key wasn't present");
        @(posedge clk);
        wait(ready);

        // Check second entry still accessible! i.e. probe chain not broken
        @(posedge clk);
        key.quic_dcid = 160'hACACACAD; // (second entry DCID)
        start_read = 1;
        @(posedge clk);
        start_read = 0;
        wait (op_complete) @(posedge clk);
        assert(r_value_v)
            else $error("Second key not accessible after colliding key deleted is probe sequence correct?");


        // Delete the second entry, and finally look it up, check this fails
        @(posedge clk);
        key.quic_dcid = 160'hACACACAD; // (second entry DCID)
        start_delete = 1;
        @(posedge clk);
        start_delete = 0;
        wait(op_complete) @(posedge clk);
        assert(delete_v);

        @(posedge clk);
        key.quic_dcid = 160'hACACACAD; // (second entry DCID)
        start_read = 1;
        @(posedge clk);
        start_read = 0;
        wait (op_complete) @(posedge clk);
        assert(!r_value_v)
            else $error("Second key still accessible after delete!");

        repeat (10) @(posedge clk);
        $finish;
    end

    quic_conntable #(
        .NUM_ENTRIES(1024)
     ) quic_conntable (
        .clk             (clk),
        .rst             (rst),
        .key             (key),
        .ready           (ready),
        .packet_no_length(packet_no_length),
        .packet_no       (packet_no),
        .w_value         (w_value),
        .op_complete     (op_complete),
        .r_value         (r_value),
        .r_value_v       (r_value_v),
        .delete_v        (delete_v),
        .start_read      (start_read),
        .start_write     (start_write),
        .start_delete    (start_delete)
    );
endmodule
