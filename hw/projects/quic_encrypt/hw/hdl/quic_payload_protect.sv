`timescale 1ns / 1ps

import inter_structs::*;

// Carries out QUIC payload protection on a packet, using AES-GCM AEAD
module quic_payload_protect #(
    parameter unsigned C_AXIS_DATA_WIDTH = 512,
    parameter DECRYPT=0
) (
    input axis_aclk,
    input axis_resetn,

    input [C_AXIS_DATA_WIDTH-1:0]   s_axis_tdata,
    input [C_AXIS_DATA_WIDTH/8-1:0] s_axis_tkeep,
    input quic_summary_header       s_axis_tuser,
    input                           s_axis_tvalid,
    output                          s_axis_tready,
    input                           s_axis_tlast,

    output [C_AXIS_DATA_WIDTH-1:0]       m_axis_tdata,
    output [C_AXIS_DATA_WIDTH/8-1:0]     m_axis_tkeep,
    output quic_summary_header           m_axis_tuser,
    output                               m_axis_tuser_tag_valid,
    output                               m_axis_tvalid,
    output reg                           m_axis_tlast
    // Note: This module does not support backpressure.
);
    localparam unsigned AES_BLOCK_SIZE=128;

    // Lengths of crypto parameters in bytes.
    localparam unsigned NONCE_LENGTH=12;
    localparam unsigned KEY_LENGTH=16;

    localparam unsigned AES_BLOCKS_PER_TRANSFER = C_AXIS_DATA_WIDTH/AES_BLOCK_SIZE;

    // Constant parameters for now. TODO: Wire these in from cryptographic
    // parameter storage.
    wire [KEY_LENGTH*8-1:0] key = 'd4;
    wire [NONCE_LENGTH*8-1:0] packet_protection_iv = 'd5;

    quic_summary_header header_buf;
    wire [NONCE_LENGTH*8-1:0] packet_nonce = packet_protection_iv 
        ^ (NONCE_LENGTH*8)'(header_buf.quic_packet_number);


    wire [7:0] payload_len_mod_blocksize = 8'(header_buf.payload_length % (AES_BLOCK_SIZE/8));

    wire quic_summary_header modified_header = '{
        src_mac: header_buf.src_mac,
        dst_mac: header_buf.dst_mac,
        src_addr: header_buf.src_addr,
        dst_addr: header_buf.dst_addr,
        src_port: header_buf.src_port,
        dst_port: header_buf.dst_port,
        dscp: header_buf.dscp,
        ecn: header_buf.ecn,
        ttl: header_buf.ttl,
        // Include AES tag
        payload_length: header_buf.payload_length + (DECRYPT ? -AES_BLOCK_SIZE/8 : AES_BLOCK_SIZE/8),
        identification: header_buf.identification,
        order_id: header_buf.order_id,
        quic_packet_number: header_buf.quic_packet_number,
        quic_dcid: header_buf.quic_dcid,
        quic_dcid_length: header_buf.quic_dcid_length
    };
    assign m_axis_tuser = modified_header;

    
    // 1 byte for flags, 160 bit DCID, max 4 byte packet number
    localparam unsigned MAX_QUIC_HEADERS_LEN=1+20+4;
    

    //// Reconstruct the QUIC 1-RTT header to use as the AAD

    wire [MAX_QUIC_HEADERS_LEN*8-1:0] quic_1rtt_header;
    wire [MAX_QUIC_HEADERS_LEN-1:0] quic_1rtt_header_keep;


    wire [1:0] packet_number_length =
        header_buf.quic_packet_number <= 8'hff ? 0 :
        header_buf.quic_packet_number <= 16'hffff ? 1 :
        header_buf.quic_packet_number <= 24'hffffff ? 2 : 3;
    wire [7:0] header_length = 2 + packet_number_length + header_buf.quic_dcid_length;

    assign quic_1rtt_header_keep = (MAX_QUIC_HEADERS_LEN)'('1) 
        << (MAX_QUIC_HEADERS_LEN - header_length);

    assign quic_1rtt_header[MAX_QUIC_HEADERS_LEN*8-1:MAX_QUIC_HEADERS_LEN*8-8]
        = 8'b01000000 | 8'(packet_number_length);

    wire [160-1:0] dcid_mask = 160'('1) << ((20 - header_buf.quic_dcid_length)*8);
    wire [160-1:0] dcid_masked = dcid_mask & header_buf.quic_dcid;
    wire [MAX_QUIC_HEADERS_LEN*8-8-1:0] dcid_masked_shifted =
        (MAX_QUIC_HEADERS_LEN*8-8)'(dcid_masked) << ((MAX_QUIC_HEADERS_LEN-1-20)*8);

    wire [7:0] packet_number_pos = MAX_QUIC_HEADERS_LEN-1-header_buf.quic_dcid_length-(packet_number_length+1);

    assign quic_1rtt_header[MAX_QUIC_HEADERS_LEN*8-8-1:0] =
        dcid_masked_shifted
        | (MAX_QUIC_HEADERS_LEN*8-8)'(header_buf.quic_packet_number) << (packet_number_pos*8);

    reg [MAX_QUIC_HEADERS_LEN*8-1:0] aad_input_buf;
    reg [MAX_QUIC_HEADERS_LEN-1:0] aad_keep_buf;

    wire [AES_BLOCK_SIZE-1:0] aes_gcm_aad_in = aad_input_buf[MAX_QUIC_HEADERS_LEN*8-1:MAX_QUIC_HEADERS_LEN*8-AES_BLOCK_SIZE];
    wire [AES_BLOCK_SIZE/8-1:0] aes_gcm_aad_in_v = aad_keep_buf[MAX_QUIC_HEADERS_LEN-1:MAX_QUIC_HEADERS_LEN-AES_BLOCK_SIZE/8];

    wire aes_gcm_ready;

    reg [3:0] block_idx;
    reg [15:0] bytes_sent_to_aes_gcm;
    wire [15:0] remaining_payload_bytes = header_buf.payload_length - bytes_sent_to_aes_gcm;
    wire [15:0] remaining_payload_bytes_without_tag = 
        remaining_payload_bytes - DECRYPT*(AES_BLOCK_SIZE/8);

    wire [7:0] keep_bytes_next_block =
        8'(remaining_payload_bytes_without_tag > AES_BLOCK_SIZE/8 ? AES_BLOCK_SIZE/8 : remaining_payload_bytes_without_tag);

    wire [AES_BLOCK_SIZE/8-1:0] next_block_tkeep = (1 << keep_bytes_next_block) - 1;

    wire [AES_BLOCK_SIZE-1:0]   tdata_block = AES_BLOCK_SIZE'(s_axis_tdata >> (block_idx*AES_BLOCK_SIZE));
    wire [AES_BLOCK_SIZE/8-1:0] tkeep_block = next_block_tkeep;
    wire [AES_BLOCK_SIZE-1:0]   aes_gcm_data_in = {<<8{tdata_block}};
    wire [AES_BLOCK_SIZE/8-1:0] data_in_bval_tkeep = {<<1{tkeep_block}};

    // The last 2 AES_BLOCK_SIZE blocks of payload data
    // Needed to extract the tag for comparison and verification.
    reg [AES_BLOCK_SIZE*2-1:0] last_blocks;
    wire [AES_BLOCK_SIZE-1:0] stored_tag = 
        payload_len_mod_blocksize == 0 ? AES_BLOCK_SIZE'(last_blocks) :
    AES_BLOCK_SIZE'((last_blocks << (payload_len_mod_blocksize*8)) >> AES_BLOCK_SIZE);

    wire is_last_block = block_idx == AES_BLOCKS_PER_TRANSFER - 1
        || tkeep_block == 0; // Will only occur on last transfer

    typedef enum logic [3:0] {STARTING_PACKET,
        LOADING_KEY,
        LOADING_IV,
        POST_IV_LOAD,
        PENDING_READY,
        LOADING_AD,
        LOADING_PAYLOAD,
        AWAITING_TAG,
        FIRST_TAG_TRANSFER,
        SECOND_TAG_TRANSFER,
        AWAITING_FLUSH,
        RESETTING} e_state;
    
    e_state state;
    assign s_axis_tready = is_last_block && state == LOADING_PAYLOAD;

    reg [C_AXIS_DATA_WIDTH-1:0] output_buf;
    reg [C_AXIS_DATA_WIDTH/8-1:0] output_keep;
    wire [C_AXIS_DATA_WIDTH-1:0] output_buf_reversed = {<<8{output_buf}};
    wire [C_AXIS_DATA_WIDTH/8-1:0] output_keep_reversed = {<<1{output_keep}};

    reg [3:0] output_buf_num_transfers;
    reg tag_valid;
    if(DECRYPT) begin : tag_valid_decrypting
        assign m_axis_tuser_tag_valid = m_axis_tlast && tag_valid;
    end else begin : tag_valid_encrypting
        assign m_axis_tuser_tag_valid = 1;
    end
    
    assign m_axis_tdata = output_buf_reversed >> (AES_BLOCKS_PER_TRANSFER-output_buf_num_transfers)*AES_BLOCK_SIZE;
    assign m_axis_tkeep = output_keep_reversed >> (AES_BLOCKS_PER_TRANSFER-output_buf_num_transfers)*(AES_BLOCK_SIZE/8);

    if(DECRYPT) begin : decrypt_output_tvalid
        // Require that the tag is known before the last output transfer
        // when decrypting.
        assign m_axis_tvalid = (!m_axis_tlast || state == AWAITING_FLUSH)
            && ((output_buf_num_transfers == AES_BLOCKS_PER_TRANSFER) | m_axis_tlast)
            && state != RESETTING;
    end else begin : encrypt_output_tvalid
        assign m_axis_tvalid = (output_buf_num_transfers == AES_BLOCKS_PER_TRANSFER
            | m_axis_tlast) && state != RESETTING;
    end

    wire [AES_BLOCK_SIZE-1:0] gcm_data_out;
    wire [AES_BLOCK_SIZE-1:0] gcm_tag_out;


    reg [AES_BLOCK_SIZE-1:0] gcm_tag;
    
    // The packet payload may well not be a multiple of 16 bytes, so the output
    // tag needs to be shifted into position.
    wire [AES_BLOCK_SIZE-1:0] gcm_tag_out_overlap = 
        gcm_tag >> (payload_len_mod_blocksize*8);

    reg [AES_BLOCK_SIZE-1:0] last_payload_transfer;

    wire [AES_BLOCK_SIZE-1:0] gcm_tag_out_remainder = gcm_tag << (((AES_BLOCK_SIZE/8 - payload_len_mod_blocksize) % (AES_BLOCK_SIZE/8))*8);


    wire [AES_BLOCK_SIZE/8-1:0] gcm_data_out_keep;
    wire [AES_BLOCK_SIZE-1:0] gcm_data_out_keep_extended;
    for(genvar i = 0; i < AES_BLOCK_SIZE/8; i++) begin : extend_gcm_data_out_keep
        assign gcm_data_out_keep_extended[8*(i+1)-1:8*i] = {8{gcm_data_out_keep[i]}};
    end

    wire [AES_BLOCK_SIZE-1:0] gcm_block_out;
    wire gcm_tag_out_val;
    wire gcm_data_out_val;
    wire [AES_BLOCK_SIZE/8-1:0] gcm_block_keep;
    wire gcm_is_last_block;

    // Decryption only
    reg [15:0] output_bytes_received_from_aes;
    wire [15:0] output_bytes_remaining_from_aes =
        header_buf.payload_length - output_bytes_received_from_aes - AES_BLOCK_SIZE/8;


    // Only add the tag to the output when we are in decrypt mode.
    wire gcm_block_is_valid;

    if(DECRYPT) begin : output_forward_after_decrypt
        assign gcm_block_is_valid = gcm_data_out_val;
        assign gcm_block_out = gcm_data_out;
        assign gcm_block_keep = gcm_data_out_keep;
        assign gcm_is_last_block = output_bytes_remaining_from_aes <= AES_BLOCK_SIZE/8;
    end else begin : output_align_tag_after_encrypt
        assign gcm_block_is_valid = (state == LOADING_PAYLOAD || state == AWAITING_TAG)
            ? (gcm_data_out_val && gcm_data_out_keep == '1)
            : (state == FIRST_TAG_TRANSFER || state == SECOND_TAG_TRANSFER);

        assign gcm_block_out = state == FIRST_TAG_TRANSFER ? 
            gcm_tag_out_overlap | last_payload_transfer :
            state == SECOND_TAG_TRANSFER ?
            gcm_tag_out_remainder : (state == LOADING_PAYLOAD || state == AWAITING_TAG)
            ? gcm_data_out : 0;

        wire [AES_BLOCK_SIZE/8-1:0] second_tag_transfer_keep = payload_len_mod_blocksize == 0 ? '1 : ((1 << payload_len_mod_blocksize) - 1);
        wire [AES_BLOCK_SIZE/8-1:0] second_tag_transfer_keep_rev = {<<1{second_tag_transfer_keep}};

        assign gcm_block_keep = state == FIRST_TAG_TRANSFER ?
            '1 : state == SECOND_TAG_TRANSFER ? second_tag_transfer_keep_rev
            : (state == LOADING_PAYLOAD || state == AWAITING_TAG) ? '1 : '0;

        assign gcm_is_last_block = state == SECOND_TAG_TRANSFER;
    end

    always_ff @(posedge axis_aclk) begin
        if(!axis_resetn || state == RESETTING) begin
            state <= STARTING_PACKET;
            aad_input_buf <= '0;
            aad_keep_buf <= '0;
            block_idx <= '0;
            m_axis_tlast <= '0;
            output_buf_num_transfers <= '0;
            output_buf <= '0;
            header_buf <= '0;
            
            output_keep <= '0;
            tag_valid <= '0;
            bytes_sent_to_aes_gcm <= '0;
            last_blocks <= '0;
            gcm_tag <= '0;
            last_payload_transfer <= '0;
            output_bytes_received_from_aes <= '0;
        end else begin
            if(state == STARTING_PACKET) begin
                if(s_axis_tvalid) begin
                    state <= LOADING_KEY;
                    header_buf <= s_axis_tuser;
                end
            end else if(state == LOADING_KEY) begin
                state <= LOADING_IV;
                // Buffer the 1RTT header in order to later pass it as
                // associated data.
                aad_input_buf <= quic_1rtt_header;
                aad_keep_buf <= quic_1rtt_header_keep;
            end else if(state == LOADING_IV) begin
                state <= POST_IV_LOAD;
            end else if(state == POST_IV_LOAD) begin
                state <= PENDING_READY;
            end else if(state == PENDING_READY) begin 
                if(aes_gcm_ready) begin
                    state <= LOADING_AD;
                end
            end else if(state == LOADING_AD) begin
                aad_keep_buf <= aad_keep_buf << AES_BLOCK_SIZE/8;
                aad_input_buf <= aad_input_buf << AES_BLOCK_SIZE;

                // If nothing else in the headers left to send after this cycle,
                // then move onto the payload
                if(aad_keep_buf << AES_BLOCK_SIZE/8 == 0) begin
                    state <= LOADING_PAYLOAD;
                end
            end else if(state == LOADING_PAYLOAD) begin
                if(s_axis_tvalid) begin
                    if(remaining_payload_bytes <= AES_BLOCK_SIZE*2/8-1) begin
                        last_blocks <= (last_blocks << AES_BLOCK_SIZE) | (AES_BLOCK_SIZE*2)'(aes_gcm_data_in);
                    end

                    if(is_last_block) begin
                        block_idx <= '0;
                        if(s_axis_tlast) begin
                            state <= AWAITING_TAG;
                        end
                    end else begin
                        block_idx <= block_idx + 1;
                    end
                    bytes_sent_to_aes_gcm <= bytes_sent_to_aes_gcm + keep_bytes_next_block;
                end
            end else if(state == AWAITING_TAG) begin
                if(gcm_tag_out_val) begin
                    if(DECRYPT) begin
                        tag_valid <= stored_tag == gcm_tag_out;
                        state <= AWAITING_FLUSH;
                    end else begin
                        gcm_tag <= gcm_tag_out;
                        if(payload_len_mod_blocksize == 0) begin
                            state <= SECOND_TAG_TRANSFER;
                        end else begin
                            // If payload_len_mod_blocksize is not 0, we need
                            // to combine part of the tag with the last ciphertext
                            // transfer in order to produce a complete block.
                            state <= FIRST_TAG_TRANSFER;
                        end
                    end
                end
            end else if(state == FIRST_TAG_TRANSFER) begin
                state <= SECOND_TAG_TRANSFER;
            end else if(state == SECOND_TAG_TRANSFER) begin
                state <= AWAITING_FLUSH;
            end else if(state == AWAITING_FLUSH) begin
                if(m_axis_tvalid && m_axis_tlast) begin
                    state <= RESETTING;
                end
            end

            if(state == LOADING_PAYLOAD
                || state == AWAITING_TAG
                || state == FIRST_TAG_TRANSFER
                || state == SECOND_TAG_TRANSFER
                || state == AWAITING_FLUSH) begin
                output_buf_num_transfers <= (m_axis_tvalid ? 
                    0 : output_buf_num_transfers) + gcm_block_is_valid;

                // Record final transfer of payload in order to later combine with tag.
                if(gcm_data_out_val && gcm_data_out_keep != '1) begin
                    last_payload_transfer <= gcm_data_out & gcm_data_out_keep_extended;
                end

                if(gcm_data_out_val) begin
                    output_bytes_received_from_aes <= output_bytes_received_from_aes + AES_BLOCK_SIZE/8;
                end

                if(gcm_block_is_valid) begin
                    output_buf <= ((m_axis_tvalid ?
                        '0 : output_buf) << AES_BLOCK_SIZE) | C_AXIS_DATA_WIDTH'(gcm_block_out);
                    output_keep <= ((m_axis_tvalid ? '0 : output_keep) << AES_BLOCK_SIZE/8)
                        | (C_AXIS_DATA_WIDTH/8)'(gcm_block_keep);
                end
                

                m_axis_tlast <= m_axis_tlast | (gcm_block_is_valid && gcm_is_last_block)
                    // Handle 0 length packet, which never has any plaintext generated so won't meet the above condition.
                    | (DECRYPT && header_buf.payload_length == AES_BLOCK_SIZE/8);
            end
        end
    end

    top_aes_gcm aes_gcm (
        .rst_i(!axis_resetn || (state == RESETTING)),
        .clk_i(axis_aclk),
        .aes_gcm_mode_i(0), // Already set by fact this IP is configured for encryption.
        .aes_gcm_enc_dec_i(DECRYPT),
        .aes_gcm_pipe_reset_i(0), // Set in between packets.
        .aes_gcm_key_word_val_i((state == LOADING_KEY) * 4'b0100),
        .aes_gcm_key_word_i({key, 128'b0}),
        .aes_gcm_iv_val_i(state == LOADING_IV),
        .aes_gcm_iv_i(packet_nonce),
        .aes_gcm_icb_start_cnt_i(state == POST_IV_LOAD),
        .aes_gcm_icb_stop_cnt_i(1'b0),
        .aes_gcm_ghash_pkt_val_i(state == LOADING_AD || state == LOADING_PAYLOAD),
        .aes_gcm_ghash_aad_bval_i(aes_gcm_aad_in_v*(state == LOADING_AD)),
        .aes_gcm_ghash_aad_i(aes_gcm_aad_in),
        .aes_gcm_data_in_bval_i(data_in_bval_tkeep*(s_axis_tvalid && state == LOADING_PAYLOAD)),
        .aes_gcm_data_in_i(aes_gcm_data_in),
        .aes_gcm_ready_o(aes_gcm_ready),
        .aes_gcm_data_out_val_o(gcm_data_out_val),
        .aes_gcm_data_out_bval_o(gcm_data_out_keep),
        .aes_gcm_data_out_o(gcm_data_out),
        .aes_gcm_ghash_tag_val_o(gcm_tag_out_val),
        .aes_gcm_ghash_tag_o(gcm_tag_out),
        // Counter will never overflow in the length of one Ethernet packet.
        .aes_gcm_icb_cnt_overflow_o()
    );
endmodule
