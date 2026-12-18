import quic_conn_structs::quic_conn_key;

module hasher
(
    input quic_conn_key conn_key,
    output [31:0] hash
);

    // TODO: Test some more hash functions and find something with better
    // distribution.
    assign hash = (conn_key.src_ip * 53939) ^ (conn_key.dst_ip * 48119)
        ^ (32'(conn_key.src_port) * 68483) ^ (32'(conn_key.dst_port) * 83983);

endmodule
