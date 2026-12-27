package quic_conn_structs;
    localparam CRYPTO_KEY_SIZE=128;
    localparam CRYPTO_NONCE_SIZE=12*8;
    localparam MAX_QUIC_DCID_LENGTH_BITS=160;

    // A summary of the Ether/UDP/IPv4 headers of a QUIC 1-RTT packet.
    // These are extracted early on and transmitted sideband.
    // The full headers are reconstructed at the end.
    // Totals 33 bytes.
    typedef struct packed {
        logic [6*8-1:0] src_mac;
        logic [6*8-1:0] dst_mac;
        logic [31:0] src_addr;
        logic [31:0] dst_addr;
        logic [15:0] src_port;
        logic [15:0] dst_port;
        logic [5:0] dscp;
        logic [1:0] ecn;
        logic [7:0] ttl;
        logic [15:0] identification;
        // If packets get split between multiple IPs, order_id is used
        // to reconstruct the correct packet order after this process.
    } quic_udpip_summary_header;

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
        logic [CRYPTO_KEY_SIZE-1:0] key;
        logic [CRYPTO_NONCE_SIZE-1:0] packet_protection_iv;
        logic [CRYPTO_KEY_SIZE-1:0] header_protection;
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

    // After the QUIC header is first parsed, we have a truncated packet
    // number, a destination connection ID, and all the UDP information.
    // However we do not know the full packet number (as parsing this requires
    // knowing the most recent packet number.), nor do we know the crypto
    // parameters.
    typedef struct packed {
        logic [15:0] payload_length;
        quic_udpip_summary_header udpip;
        logic [31:0] quic_trunc_packet_number;
        logic [1:0] quic_trunc_packet_number_length;
        logic [160-1:0] quic_dcid;
        logic [4:0] quic_dcid_length;
        logic [7:0] order_id;
    } quic_early_header_parse;


    typedef struct packed {
        quic_early_header_parse early_parse;
        quic_crypto_params crypto_params;
    } quic_full_header_parse;

    typedef struct packed {
        quic_early_header_parse early_parse;
        logic [CRYPTO_KEY_SIZE-1:0] hp_key;
    } quic_hp_only_header_parse;
endpackage
