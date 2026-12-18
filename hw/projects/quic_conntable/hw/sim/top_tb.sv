import quic_conn_structs::*;

module top_tb #(
    parameter real CORE_PERIOD = 2.9
);
    reg clk = 0;
    reg rst = 1;

    always #(CORE_PERIOD / 2) clk = ~clk;

    // Example connection key.
    quic_conn_key key = '{
        src_ip: 32'hABCDABCD,
        src_port: 16'd8080,
        dst_ip: 32'hCDEFCDEF,
        dst_port: 16'd443,
        quic_dcid: 160'hACACACAC,
        quic_dcid_length_bytes: 4
    };

    quic_conn_value w_value = '{
        crypto_params: '{
            key: CRYPTO_PARAM_SIZE'('1),
            packet_protection_iv: CRYPTO_PARAM_SIZE'('1),
            header_protection: CRYPTO_PARAM_SIZE'('1)
        },
        most_recent_packet_number: 62'h1234
    };

    wire quic_conn_lookup_result r_value;

    wire r_value_v;

    reg start_read = 0;
    reg start_write = 0;
    reg [31:0] packet_no_for_read = 32'h35;

    wire ready;

    initial begin
        repeat (100) @(negedge clk);
        rst = 0;

        @(posedge clk);


        // Store connection parameters.
        start_write = 1;
        @(posedge clk);
        start_write = 0;
        wait (ready);
        @(posedge clk);

        // Read same connection back.
        start_read = 1;
        @(posedge clk);
        start_read = 0;

        wait(r_value_v) begin
            @(posedge clk);
        end
        
        assert(r_value.crypto_params == w_value.crypto_params);
        assert(r_value.decoded_packet_number == 16'h1235);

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
        .packet_no_length(0), // 1 byte
        .packet_no       (packet_no_for_read),
        .w_value         (w_value),
        .r_value         (r_value),
        .r_value_v       (r_value_v),
        .start_read      (start_read),
        .start_write     (start_write)
    );
endmodule
