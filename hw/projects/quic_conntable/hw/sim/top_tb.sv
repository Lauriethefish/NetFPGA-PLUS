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

    task verify_read(
        input quic_conn_key read_key,
        input [31:0] read_packet_no,
        input [1:0] read_packet_no_length,
        input quic_conn_lookup_result exp_result,
        input expect_success
    );
        wait(ready);
        @(posedge clk);
        key = read_key;
        packet_no = read_packet_no;
        packet_no_length = read_packet_no_length;

        start_read = 1;
        @(posedge clk);
        start_read = 0;

        wait(op_complete) @(posedge clk);
        if(!expect_success) begin
            assert(!r_value_v) else $error("Read succeeded when expected failure");
            return;
        end

        assert(r_value_v) else $error("Read failed when expected success");
        assert(r_value == exp_result) else $error("Wrong connection params read");
    endtask

    task perform_write(
        input quic_conn_key write_key,
        input quic_conn_value write_value        
    );
        wait(ready);
        @(posedge clk);
        key = write_key;
        w_value = write_value;
        start_write = 1;
        @(posedge clk);
        start_write = 0;

        wait(op_complete) @(posedge clk);
    endtask

    task verify_delete(
        input quic_conn_key delete_key,
        input expect_success
    );
        wait(ready);
        @(posedge clk);
        key = delete_key;
        start_delete = 1;
        @(posedge clk);
        start_delete = 0;

        wait(op_complete) @(posedge clk);
        assert(!expect_success || delete_v) else $error("Delete failed when it should've succeeded");
        assert(expect_success || !delete_v) else $error("Delete succeeded when it should've failed");
    endtask

    // Example connection key/values set up in initial begin
    // Used throughout the tests.
    quic_conn_key conn1_key;
    quic_conn_value conn1_value;

    quic_conn_key conn2_key;
    quic_conn_value conn2_value;

    task delete_notpresent_fails_test;
        $display("Deleting key not present fails test--");

        verify_delete(conn2_key, 0);
    endtask

    task delete_prevents_later_read_test;
        $display("Delete prevents later read test--");

        perform_write(conn1_key, conn1_value);
        verify_delete(conn1_key, 1);
        verify_read(conn1_key, 0, 0, '0, 0);
    endtask

    task read_returns_stored_test;
        $display("Read returns stored value test--");

        perform_write(conn1_key, conn1_value);
        verify_read(conn1_key, 32'h00, 0, '{
            crypto_params: conn1_value.crypto_params,
            // Within the window of +-(1/2 * 256), 1300 is the decode for a packet
            // number of 00.
            decoded_packet_number: 16'h1300
        }, 1);
    endtask

    // Verifies that the packet ID computation during reads also updates
    // the stored packet ID
    task changes_packet_id_test;
        $display("Changes packet ID test--");

        perform_write(conn1_key, conn1_value);
        verify_read(conn1_key, 32'h00, 0, '{
            crypto_params: conn1_value.crypto_params,
            decoded_packet_number: 16'h1300
        }, 1);

        verify_read(conn1_key, 32'h81, 0, '{
            crypto_params: conn1_value.crypto_params,
                // Verifies the stored packet number is updated by a read.

                // 0x1300 + 0x80 + 1 (half the window size + 1) is 0x1381
                // So packet 0x81 should get extended to 0x1381
                // Without the earlier read for this connection, the most recent packet number will be
                // 0x12FF, causing 0x81 to get extended to 0x1281.
            decoded_packet_number: 16'h1381
        }, 1);
    endtask

    task changes_packet_id_test_nofirstread;
        $display("Changes packet ID test, without the first read--");

        perform_write(conn1_key, conn1_value);

        verify_read(conn1_key, 32'h81, 0, '{
            crypto_params: conn1_value.crypto_params,
                // Without the earlier read for this connection, the most recent packet number will be
                // 0x12FF, causing 0x81 to get extended to 0x1281.
            decoded_packet_number: 16'h1281
        }, 1);
    endtask

    
    // Verifies that two connections with collisive hashes don't overlap with each other
    task collisions_test;
        $display("Collisive hashes test--");

        perform_write(conn1_key, conn1_value);
        verify_read(conn1_key, 32'h00, 0, '{
            crypto_params: conn1_value.crypto_params,
            // Within the window of +-(1/2 * 256), 1300 is the decode for a packet
            // number of 00.
            decoded_packet_number: 16'h1300
        }, 1);

        // Read a different connection, and check this fails
        verify_read(conn2_key, 32'h00, 0, '0, 0);

        // Add another entry for that connection.
        // Note this entry will have the same hash (because our current
        // hasher doesn't include connection ID)
        perform_write(conn2_key, conn2_value);

        // Read both entries and check this succeeds
        verify_read(conn2_key, 32'h35, 0, '{
            crypto_params: conn2_value.crypto_params,
            decoded_packet_number: 16'h1235
        }, 1);

        verify_read(conn1_key, 32'h00, 0, '{
            crypto_params: conn1_value.crypto_params,
            decoded_packet_number: 16'h1300
        }, 1);


        // Delete connection 1
        verify_delete(conn1_key, 1);


        // Check second entry still accessible! i.e. probe chain not broken
        verify_read(conn2_key, 32'h35, 0, '{
            crypto_params: conn2_value.crypto_params,
            decoded_packet_number: 16'h1235
        }, 1);
    endtask

    function quic_conn_key compute_conni_key(int unsigned i);
        automatic quic_conn_key conni_key = conn2_key;
        conni_key.src_port = 16'(i);
        conni_key.quic_dcid = 160'(i);
        return conni_key;
    endfunction

    function quic_conn_value compute_conni_value(int unsigned i);
        automatic quic_conn_value conni_value = conn2_value;
        conni_value.crypto_params.key = i;
        return conni_value;
    endfunction

    // Stores a large number of connections, and checks they can all be
    // retrieved.
    task many_connections_test(
        input int unsigned num_connections
    );
        $display("Many connections test--");

        $display("Writing connections...");
        for(int unsigned i = 0; i < num_connections; i++) begin
            automatic quic_conn_key conni_key = compute_conni_key(i);
            automatic quic_conn_value conni_value = compute_conni_value(i);
            perform_write(conni_key, conni_value);
        end

        $display("Reading connections...");
        for(int unsigned i = 0; i < num_connections; i++) begin
            automatic quic_conn_key conni_key = compute_conni_key(i);
            automatic quic_conn_value conni_value = compute_conni_value(i);
            verify_read(conni_key, 8'h35, 0, '{
                crypto_params: conni_value.crypto_params,
                decoded_packet_number: 62'h1235
            }, 1);
        end
    endtask

    initial begin
        // Set up stock connections for use during tests

        conn1_key = '{
            src_ip: 32'hABCDABCD,
            src_port: 16'd8080,
            dst_ip: 32'hCDEFCDEF,
            dst_port: 16'd443,
            quic_dcid: 160'hACACACAC,
            quic_dcid_length_bytes: 4
        };

        conn1_value = '{
            crypto_params: quic_conn_structs::quic_crypto_params'{
                key: CRYPTO_KEY_SIZE'('1),
                packet_protection_iv: CRYPTO_NONCE_SIZE'('1),
                header_protection: CRYPTO_KEY_SIZE'('1)
            },
            most_recent_packet_number: 62'h12FF
        };
        conn2_key = conn1_key;
        conn2_value = conn1_value;

        conn2_key.quic_dcid = 160'hACACACAD; // D instead of C
        conn2_value.most_recent_packet_number = 62'h1234;

        repeat (100) @(negedge clk);
        rst = 0;

        @(posedge clk);

        begin
            read_returns_stored_test();
            delete_notpresent_fails_test();
            delete_prevents_later_read_test();
            changes_packet_id_test();
            changes_packet_id_test_nofirstread();
            collisions_test();

            many_connections_test(1024 * 100);
        end

        repeat (10) @(posedge clk);
        $finish;
    end

    quic_conntable #(
        .NUM_ENTRIES(1024 * 128)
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
