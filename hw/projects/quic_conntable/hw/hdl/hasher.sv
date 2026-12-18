import quic_conn_structs::quic_conn_key;

module hasher
(
    input quic_conn_key conn_key,
    output [31:0] hash
);

    // TODO: Test some more hash functions and find something with better
    // distribution.
    assign hash = (conn_key.src_ip * 13) ^ (conn_key.dst_ip * 47)
        ^ ((conn_key.src_port << 16) * 11) ^ (conn_key.dst_port * 17);

endmodule
