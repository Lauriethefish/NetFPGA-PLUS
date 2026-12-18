package quic_conn_structs;
    localparam CRYPTO_PARAM_SIZE=128;
    localparam MAX_QUIC_DCID_LENGTH_BITS=160;

    // Keys used to lookup into the connection table.
    typedef struct packed {
        logic [31:0] src_ip;
        logic [15:0] src_port;
        logic [31:0] dst_ip;
        logic [15:0] dst_port;
        // Stored left-aligned, with bytes outside of quic_dcid_length_bytes
        // set to 0.
        logic [MAX_QUIC_DCID_LENGTH_BITS-1:0] quic_dcid;
        logic [4:0] quic_dcid_length_bytes;
    } quic_conn_key;

    // Cryptographic parameters for a QUIC connection
    typedef struct packed {
        logic [CRYPTO_PARAM_SIZE-1:0] key;
        logic [CRYPTO_PARAM_SIZE-1:0] packet_protection_iv;
        logic [CRYPTO_PARAM_SIZE-1:0] header_protection;
    } quic_crypto_params;

    // Values stored in the connection table.
    typedef struct packed {
        quic_crypto_params crypto_params;
        logic [61:0] most_recent_packet_number;
    } quic_conn_value;

    // Result of looking up in the connection table.
    typedef struct packed {
        quic_crypto_params crypto_params;
        logic [61:0] decoded_packet_number;
    } quic_conn_lookup_result;

endpackage
