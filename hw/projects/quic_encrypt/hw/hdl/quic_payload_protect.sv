`timescale 1ns / 1ps

import inter_structs::*;

// Carries out QUIC payload protection on a packet, using AES-GCM AEAD
module quic_payload_protect #(
    parameter unsigned C_AXIS_DATA_WIDTH = 512,
    parameter unsigned C_AXIS_TUSER_WIDTH = 128,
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
        payload_length: header_buf.payload_length + AES_BLOCK_SIZE/8,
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

    wire [MAX_QUIC_HEADERS_LEN-1:0] header_keep_reversed = (1 << header_length) - 1;
    assign quic_1rtt_header_keep = {<<1{header_keep_reversed}};

    assign quic_1rtt_header[MAX_QUIC_HEADERS_LEN*8-1:MAX_QUIC_HEADERS_LEN*8-8]
        = 8'b01000000 | 8'(packet_number_length);

    wire [160-1:0] dcid_masked = ((160'b1 << (header_buf.quic_dcid_length*8)) - 1)
        & header_buf.quic_dcid;

    wire [7:0] packet_number_pos = MAX_QUIC_HEADERS_LEN-2-header_buf.quic_dcid_length-(packet_number_length+1);

    assign quic_1rtt_header[MAX_QUIC_HEADERS_LEN*8-8-1:0] = 
        (MAX_QUIC_HEADERS_LEN'(dcid_masked) << ((MAX_QUIC_HEADERS_LEN-2)*8))
        | (MAX_QUIC_HEADERS_LEN'(header_buf.quic_packet_number) << (packet_number_pos*8));

    reg [MAX_QUIC_HEADERS_LEN*8-1:0] aad_input_buf;
    reg [MAX_QUIC_HEADERS_LEN-1:0] aad_keep_buf;

    wire [AES_BLOCK_SIZE-1:0] aes_gcm_aad_in = aad_input_buf[MAX_QUIC_HEADERS_LEN*8-1:MAX_QUIC_HEADERS_LEN*8-AES_BLOCK_SIZE];
    wire [AES_BLOCK_SIZE/8-1:0] aes_gcm_aad_in_v = aad_input_buf[MAX_QUIC_HEADERS_LEN-1:MAX_QUIC_HEADERS_LEN-AES_BLOCK_SIZE/8];

    wire aes_gcm_ready;

    reg [3:0] block_idx;
    reg [15:0] bytes_sent_to_aes_gcm;
    wire [15:0] remaining_payload_bytes = header_buf.payload_length - bytes_sent_to_aes_gcm;
    wire [AES_BLOCK_SIZE-1:0]   tdata_block = AES_BLOCK_SIZE'(s_axis_tdata >> (block_idx*AES_BLOCK_SIZE));
    wire [AES_BLOCK_SIZE/8-1:0] tkeep_block = (AES_BLOCK_SIZE/8)'(s_axis_tkeep >> (block_idx*AES_BLOCK_SIZE/8));
    wire [AES_BLOCK_SIZE-1:0]   aes_gcm_data_in = {<<8{tdata_block}};
    wire [AES_BLOCK_SIZE/8-1:0] data_in_bval_tkeep = {<<1{tkeep_block}};

    // The last 2 AES_BLOCK_SIZE blocks of payload data
    // Needed to extract the tag for comparison and verification.
    reg [AES_BLOCK_SIZE*2-1:0] last_blocks;
    wire [AES_BLOCK_SIZE-1:0] stored_tag = AES_BLOCK_SIZE'(last_blocks << (header_buf.payload_length % (AES_BLOCK_SIZE/8))*8);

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
    wire [AES_BLOCK_SIZE/8-1:0] gcm_data_out_keep;
    wire [AES_BLOCK_SIZE-1:0] gcm_block_out;
    wire gcm_tag_out_val;
    wire gcm_data_out_val;
    wire [AES_BLOCK_SIZE/8-1:0] gcm_block_keep;
    wire gcm_is_last_block = state == AWAITING_TAG;

    // Only add the tag to the output when we are in decrypt mode.
    wire gcm_block_is_valid = state == LOADING_PAYLOAD ?
        gcm_data_out_val : ((state == AWAITING_TAG) && !DECRYPT) ? gcm_tag_out_val : 0;

    assign gcm_block_out = state == LOADING_PAYLOAD ? gcm_data_out : gcm_tag_out;
    assign gcm_block_keep = state == LOADING_PAYLOAD ? gcm_data_out_keep :
        state == AWAITING_TAG ? '1 : '0;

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
                        bytes_sent_to_aes_gcm <= bytes_sent_to_aes_gcm + AES_BLOCK_SIZE/8;
                        block_idx <= block_idx + 1;
                    end
                end
            end else if(state == AWAITING_TAG) begin
                if(gcm_tag_out_val) begin
                    tag_valid <= stored_tag == gcm_tag_out;
                    state <= AWAITING_FLUSH;
                end
            end else if(state == AWAITING_FLUSH) begin
                if(m_axis_tvalid && m_axis_tlast) begin
                    state <= RESETTING;
                end
            end

            if(state == LOADING_PAYLOAD
                || state == AWAITING_TAG
                || state == AWAITING_FLUSH) begin
                output_buf_num_transfers <= (m_axis_tvalid ? 
                    0 : output_buf_num_transfers) + gcm_block_is_valid;

                if(gcm_block_is_valid) begin
                    output_buf <= ((m_axis_tvalid ?
                        '0 : output_buf) << AES_BLOCK_SIZE) | C_AXIS_DATA_WIDTH'(gcm_block_out);
                    output_keep <= ((m_axis_tvalid ? '0 : output_keep) << AES_BLOCK_SIZE/8)
                        | (C_AXIS_DATA_WIDTH/8)'(gcm_block_keep);
                end

                m_axis_tlast <= m_axis_tlast | (gcm_block_is_valid && gcm_is_last_block);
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
