// QUIC encryption pipeline scaffold. Encryption is not implemented yet.
// Preserve the 512-bit AXI-stream interface used by udp_segmentation.
`timescale 1ns / 1ps

// Carries out QUIC payload protection on a packet, using AES-GCM AEAD
module quic_payload_protect #(
    parameter unsigned C_AXIS_DATA_WIDTH = 512,
    parameter unsigned C_AXIS_TUSER_WIDTH = 128,
    parameter DECRYPT=1
) (
    input axis_aclk,
    input axis_resetn,

    input [C_AXIS_DATA_WIDTH-1:0] s_axis_tdata,
    input [C_AXIS_DATA_WIDTH/8-1:0] s_axis_tkeep,
    input [C_AXIS_TUSER_WIDTH-1:0] s_axis_tuser,
    input s_axis_tvalid,
    output s_axis_tready,
    input s_axis_tlast,

    output [C_AXIS_DATA_WIDTH-1:0] m_axis_tdata,
    output [C_AXIS_DATA_WIDTH/8-1:0] m_axis_tkeep,
    // Bit 24 asserted when m_axis_tlast is high to indicate whether the decryption
    // operation successfully verified the tag.
    // Bits 23-16 (packet number for later reordering after muxing) preserved.
    // Bits 15-0 set to full frame length after encryption/decryption.
    output [C_AXIS_TUSER_WIDTH-1:0] m_axis_tuser,
    output m_axis_tvalid,
    output m_axis_tlast
    // Note: This module does not support backpressure.
);
    import inter_structs::*;

    localparam unsigned AES_BLOCK_SIZE=128;

    // Lengths of crypto parameters in bytes.
    localparam unsigned NONCE_LENGTH=12;
    localparam unsigned KEY_LENGTH=16;

    // Constant parameters for now. TODO: Wire these in from cryptographic
    // parameter storage.
    wire [KEY_LENGTH*8-1:0] key = 'd4;
    wire [NONCE_LENGTH*8-1:0] packet_protection_iv = 'd5;

    // Length of the Ether + IP + UDP headers.
    localparam unsigned PRE_QUIC_HEADERS_LEN=42;
    // Destination connection ID length: in the future, this will have to come
    // from tuser as it can vary with each connection.
    localparam unsigned DCID_LENGTH=8;
    wire [7:0] dcid_length = 8'(DCID_LENGTH);

    // 1 byte for flags, 160 bit DCID, max 4 byte packet number
    localparam unsigned MAX_QUIC_HEADERS_LEN=1+20+4;
    localparam unsigned MAX_ALL_QUIC_HEADERS_LEN=
        MAX_QUIC_HEADERS_LEN+PRE_QUIC_HEADERS_LEN;


    // UDP/IP HEADER MODIFICATIONS
    wire [PRE_QUIC_HEADERS_LEN*8-1:0] pre_quic_headers_order_fixed =
        {<<8{s_axis_tdata[PRE_QUIC_HEADERS_LEN*8-1:0]}};

    wire udp_header pre_quic_headers = pre_quic_headers_order_fixed;
    wire udp_header pre_quic_headers_size_updated = '{
        ether: pre_quic_headers.ether,
        ipv4: '{
            version: pre_quic_headers.ipv4.version,
            ihl: pre_quic_headers.ipv4.ihl,
            dscp: pre_quic_headers.ipv4.dscp,
            ecn: pre_quic_headers.ipv4.ecn,
            total_length: pre_quic_headers.ipv4.total_length + (DECRYPT ? -AES_BLOCK_SIZE/8 : AES_BLOCK_SIZE/8),
            identification: pre_quic_headers.ipv4.identification,
            flags: pre_quic_headers.ipv4.flags,
            frag_offset: pre_quic_headers.ipv4.frag_offset,
            ttl: pre_quic_headers.ipv4.ttl,
            protocol: pre_quic_headers.ipv4.protocol,
            // Computed later
            header_checksum: '0,
            src_addr: pre_quic_headers.ipv4.src_addr,
            dst_addr: pre_quic_headers.ipv4.dst_addr 
        },
        src_port: pre_quic_headers.src_port,
        dst_port: pre_quic_headers.dst_port,
        length: pre_quic_headers.length + (DECRYPT ? -AES_BLOCK_SIZE/8 : AES_BLOCK_SIZE/8),
        // Computed later
        checksum: '0
    };

    wire [PRE_QUIC_HEADERS_LEN*8-1:0] pre_quic_headers_size_updated_raw =
        {<<8{pre_quic_headers_size_updated}};

    wire [C_AXIS_DATA_WIDTH-1:0] s_axis_tdata_updated_headers =
        {s_axis_tdata[C_AXIS_DATA_WIDTH-1:PRE_QUIC_HEADERS_LEN*8], pre_quic_headers_size_updated_raw};


    reg [15:0] tuser_packet_size;
    reg [7:0] tuser_packet_number;
    reg is_first_output_transfer;

    reg is_tag_valid;
    reg was_tag_checked;
    assign m_axis_tuser = C_AXIS_TUSER_WIDTH'(is_first_output_transfer ? {tuser_packet_number, tuser_packet_size} : '0)
        | C_AXIS_TUSER_WIDTH'(is_tag_valid << 24);

    reg got_first_transfer_of_headers;
    reg [MAX_ALL_QUIC_HEADERS_LEN*8-1:0] headers_buf;
    reg [MAX_ALL_QUIC_HEADERS_LEN-1:0] headers_keep;

    wire [7:0] first_quic_header_byte = got_first_transfer_of_headers ?
        headers_buf[7:0] :
        s_axis_tdata[PRE_QUIC_HEADERS_LEN*8+7:PRE_QUIC_HEADERS_LEN*8];
    wire [7:0] packet_type = {<<8{first_quic_header_byte}};

    // RFC 9000. 17.3.1.
    wire [2:0] packet_number_length_bytes = 3'((packet_type & 2'b11) + 1);

    localparam PACKET_NUMBER_POS = 8 + DCID_LENGTH*8;
    wire [31:0] packet_number_raw = {<<8{headers_buf[PACKET_NUMBER_POS+31:PACKET_NUMBER_POS]}};
    // Mask out the packet number depending on the length field
    wire [31:0] packet_number = packet_number_length_bytes == 1
        ? packet_number_raw[31:24] : packet_number_length_bytes == 2
        ? packet_number_raw[31:16] : packet_number_length_bytes == 3
        ? packet_number_raw[31:8] : packet_number_raw;


    wire [7:0] true_header_len = 8'(PRE_QUIC_HEADERS_LEN)
        + 8'b1 // flags
        + 8'(packet_number_length_bytes)
        + dcid_length;


    wire [7:0] header_data_left = 8'(true_header_len - got_first_transfer_of_headers * C_AXIS_DATA_WIDTH/8);
    wire is_last_header_transfer = header_data_left < C_AXIS_DATA_WIDTH;

    // Leave enough space for an extra AES buffer's worth of data.
    wire packet_buf_take_block;

    reg got_last_transfer;

    localparam PACKET_BUF_SIZE_BITS = C_AXIS_DATA_WIDTH + AES_BLOCK_SIZE;
    reg [PACKET_BUF_SIZE_BITS-1:0] packet_buf;
    reg [PACKET_BUF_SIZE_BITS/8-1:0] packet_buf_keep;

    // Amount of remaining data we are expecting in the packet
    reg [15:0] packet_buf_amt_rem;
    
    reg [7:0] packet_buf_amt_valid;
    // Amount of data present in the packet buffer after the next transfer
    // is loaded in.
    wire [7:0] packet_buf_amt_valid_after_insertion = packet_buf_amt_valid
                    + (s_axis_tready && s_axis_tvalid)*unsigned'(8'($countones(s_axis_tkeep)));

    // DECRYPTION:
    // Work out how many bytes of this transfer are part of the data and how
    // many are part of the tag.
    // Ensure tag bytes are not passed to the core.
    
    // If have 2 entire transfers, nothing is the tag.
    // If have less than one transfer, the whole block is the tag.
    // Otherwise compute how much is the tag.
    wire [7:0] packet_buf_non_tag_bytes_left = 7'(packet_buf_amt_rem > 2*AES_BLOCK_SIZE/8 ? AES_BLOCK_SIZE/8 :
        (packet_buf_amt_rem > AES_BLOCK_SIZE/8) ?
        packet_buf_amt_rem - AES_BLOCK_SIZE/8 : 0);

    wire [AES_BLOCK_SIZE/8-1:0] packet_buf_contents_tkeep_mask = DECRYPT ? 
        (AES_BLOCK_SIZE/8)'((1 << packet_buf_non_tag_bytes_left) - 1)
        : '1;

    wire [AES_BLOCK_SIZE/8-1:0] packet_buf_contents_tkeep = packet_buf_contents_tkeep_mask &
        packet_buf_keep[AES_BLOCK_SIZE/8-1:0];

    // Buffer for the tag supplied within the packet.
    // May span two transfers of data from the packet buffer (because payload
    // is not guaranteed to be 16 byte aligned.)
    reg [AES_BLOCK_SIZE-1:0] auth_tag_buf;
    wire [AES_BLOCK_SIZE-1:0] auth_tag_buf_reordered = {<<8{auth_tag_buf}};
    reg [7:0] auth_tag_buf_bytes_valid;

    typedef enum logic [3:0] {READING_HEADERS, KEY_LOAD, IV_LOAD, POST_IV_LOAD, PENDING, ADATA_LOAD,
    CONTENTS_LOAD, WAIT_OUTPUT_TAG, RESETTING} e_state;
    e_state state;

    // Ready for more data if:
    // - In early header read state
    // - Enough room for a whole transfer in the buffer
    // - Enough room for a whole transfer after 16 bytes is taken out this cycle
    // by the AES IP.
    assign s_axis_tready = (state == READING_HEADERS
        || (packet_buf_amt_valid <= 16 || (packet_buf_amt_valid <= 32 && packet_buf_take_block)))
        && !got_last_transfer; // prevent next packet from entering until reset.
    
    // Take a block from the packet buffer if:
    // - (There is a whole block to take)
    // - OR (We have received the whole packet data)
    assign packet_buf_take_block =
        (packet_buf_amt_valid >= AES_BLOCK_SIZE/8 || (got_last_transfer && packet_buf_amt_valid > 0))
        && ((state == CONTENTS_LOAD) || (state == WAIT_OUTPUT_TAG));

    // OUTPUT BUFFERING
    // The output is provided in terms of 16 byte blocks
    // We shift these into a larger C_AXIS_DATA_WIDTH buffer before outputting
    // complete transfers.
    localparam OUTPUT_BUF_SIZE = MAX_QUIC_HEADERS_LEN*8 > C_AXIS_DATA_WIDTH+AES_BLOCK_SIZE ?
        MAX_QUIC_HEADERS_LEN*8 : C_AXIS_DATA_WIDTH+AES_BLOCK_SIZE;
    reg [OUTPUT_BUF_SIZE-1:0] m_axis_tdata_buf;
    reg [OUTPUT_BUF_SIZE/8-1:0] m_axis_tkeep_buf;
    wire [OUTPUT_BUF_SIZE-1:0] m_axis_tkeep_buf_expanded;
    generate
        for(genvar i = 0; i < OUTPUT_BUF_SIZE/8; i++) begin : expand_m_axis_tkeep
           assign m_axis_tkeep_buf_expanded[i*8+7:i*8] = {8{m_axis_tkeep_buf[i]}};
        end
    endgenerate

    reg [7:0] m_axis_tdata_data_amt;
    reg [15:0] m_axis_tdata_bytes_left_to_send;

    wire end_of_packet = (m_axis_tdata_data_amt > C_AXIS_DATA_WIDTH/8 ?
        C_AXIS_DATA_WIDTH/8 : m_axis_tdata_data_amt) >= m_axis_tdata_bytes_left_to_send
        && m_axis_tdata_bytes_left_to_send > 0;


    assign m_axis_tdata = m_axis_tdata_buf[C_AXIS_DATA_WIDTH-1:0];
    assign m_axis_tkeep = m_axis_tkeep_buf[C_AXIS_DATA_WIDTH/8-1:0];
    assign m_axis_tlast = end_of_packet;

    assign m_axis_tvalid = ((m_axis_tdata_data_amt >= C_AXIS_DATA_WIDTH/8)
        || (m_axis_tlast && m_axis_tdata_data_amt > 0))
        // In decryption mode, only allow the final transfer if the tag has
        // been checked. Otherwise forbid the transfer.
        && !(DECRYPT && m_axis_tlast && !was_tag_checked);

    // Output from the AES GCM IP
    wire [AES_BLOCK_SIZE-1:0] next_out_block_tdata;
    wire [AES_BLOCK_SIZE/8-1:0] next_out_block_tkeep;

    wire [AES_BLOCK_SIZE-1:0] next_out_block_tdata_reordered = {<<8{next_out_block_tdata}};
    wire [AES_BLOCK_SIZE/8-1:0] next_out_block_tkeep_reordered = {<<1{next_out_block_tkeep}};

    wire [7:0] next_out_block_data_amt = unsigned'(8'($countones(next_out_block_tkeep)));

    always_ff @(posedge axis_aclk) begin
        if(!axis_resetn || state == RESETTING) begin
            m_axis_tdata_buf <= '0;
            m_axis_tkeep_buf <= '0;
            m_axis_tdata_data_amt <= '0;
            is_first_output_transfer <= 1'b1;
            m_axis_tdata_bytes_left_to_send <= '0;
        end else begin
            if(m_axis_tvalid) begin
                is_first_output_transfer <= 1'b0;
            end

            // Trim excess data according to the amount in the buffer
            if(state == IV_LOAD) begin
                m_axis_tdata_buf <= m_axis_tdata_buf & m_axis_tkeep_buf_expanded;
            end else
            if(s_axis_tready && s_axis_tvalid && state == READING_HEADERS) begin
                // Enqueue header data for output.
                // Ensure we update the checksums to 0, and the size to the
                // new payload length, including the tag
                m_axis_tdata_buf <= 
                    got_first_transfer_of_headers ?
                        // Second transfer is part of the QUIC headers, leave these unchanged
                        (headers_buf | (MAX_ALL_QUIC_HEADERS_LEN*8)'(s_axis_tdata << C_AXIS_DATA_WIDTH))
                        : s_axis_tdata_updated_headers;

                if(is_last_header_transfer) begin
                    m_axis_tdata_data_amt <= true_header_len;
                    m_axis_tkeep_buf <= (1 << true_header_len) - 1;
                end
                
                // Work out how much data needs to be sent before the packet
                // is complete. This is the original length plus or minus a 16 byte tag.
                if(!got_first_transfer_of_headers) begin
                    m_axis_tdata_bytes_left_to_send <=
                        s_axis_tuser[15:0]
                        + (DECRYPT ? -AES_BLOCK_SIZE/8 : AES_BLOCK_SIZE/8);
                end
            end

            else if(m_axis_tvalid) begin
                // Shift out old data and insert new data, if there is any
                m_axis_tdata_buf <= (m_axis_tdata_buf >> C_AXIS_DATA_WIDTH)
                    | OUTPUT_BUF_SIZE'(next_out_block_tdata_reordered << (m_axis_tdata_data_amt*8-C_AXIS_DATA_WIDTH));
                m_axis_tkeep_buf <= (m_axis_tkeep_buf >> C_AXIS_DATA_WIDTH/8)
                    | (OUTPUT_BUF_SIZE/8)'(next_out_block_tkeep_reordered << (m_axis_tdata_data_amt-C_AXIS_DATA_WIDTH/8));
                m_axis_tdata_data_amt <= 8'(m_axis_tdata_data_amt > C_AXIS_DATA_WIDTH/8 ? (m_axis_tdata_data_amt - C_AXIS_DATA_WIDTH/8)
                    : 0) + next_out_block_data_amt;
                m_axis_tdata_bytes_left_to_send <= m_axis_tdata_bytes_left_to_send < C_AXIS_DATA_WIDTH/8
                    ? 0 : m_axis_tdata_bytes_left_to_send - C_AXIS_DATA_WIDTH/8;
            end else begin
                m_axis_tdata_buf <= m_axis_tdata_buf | OUTPUT_BUF_SIZE'(next_out_block_tdata_reordered << m_axis_tdata_data_amt*8);
                m_axis_tkeep_buf <= m_axis_tkeep_buf | (OUTPUT_BUF_SIZE/8)'(next_out_block_tkeep_reordered << m_axis_tdata_data_amt);
                m_axis_tdata_data_amt <= m_axis_tdata_data_amt + next_out_block_data_amt;
            end
        end
    end

    // INPUT BUFFERING
    always_ff @(posedge axis_aclk) begin
        if(!axis_resetn || state == RESETTING) begin
            headers_buf <= '0;
            headers_keep <= '0;
            got_first_transfer_of_headers <= '0;
            got_last_transfer <= '0;
            packet_buf <= '0;
            packet_buf_amt_rem <= '0;
            packet_buf_amt_valid <= '0;
            packet_buf_keep <= '0;
            tuser_packet_size <= '0;
            tuser_packet_number <= '0;
            auth_tag_buf <= '0;
            auth_tag_buf_bytes_valid <= '0;
        end else begin
            if(s_axis_tready && s_axis_tvalid) begin
                if(s_axis_tlast) begin
                    got_last_transfer <= 1'b1;
                end

                if(state == READING_HEADERS) begin
                    // Put remaining data into packet buffer
                    if(is_last_header_transfer) begin
                        packet_buf <= s_axis_tdata >> header_data_left*8;
                        packet_buf_keep <= s_axis_tkeep >> header_data_left;
                        packet_buf_amt_valid <= 8'(C_AXIS_DATA_WIDTH/8) - header_data_left;
                        headers_keep <= (1 << (true_header_len - PRE_QUIC_HEADERS_LEN)) - 1;
                    end
                    // Extract packet size from tuser.
                    if(!got_first_transfer_of_headers) begin
                        tuser_packet_size <= s_axis_tuser[15:0] + (DECRYPT ? -AES_BLOCK_SIZE/8 : AES_BLOCK_SIZE/8);
                        packet_buf_amt_rem <= s_axis_tuser[15:0] - 16'(true_header_len);
                        tuser_packet_number <= s_axis_tuser[23:16];
                    end

                    // Erase non-QUIC headers: these aren't used in the associated data.
                    headers_buf <= got_first_transfer_of_headers ?
                        (headers_buf | (MAX_ALL_QUIC_HEADERS_LEN*8)'(s_axis_tdata << PRE_QUIC_HEADERS_LEN*8))
                        : (s_axis_tdata >> PRE_QUIC_HEADERS_LEN*8);

                    got_first_transfer_of_headers <= 1'b1;
                end
            end

            if(state != READING_HEADERS) begin
                // Load the tag data from the last few transfers.
                if(packet_buf_take_block && packet_buf_non_tag_bytes_left < AES_BLOCK_SIZE/8) begin
                    if(auth_tag_buf_bytes_valid == 0) begin
                        auth_tag_buf <= packet_buf[AES_BLOCK_SIZE-1:0] >> packet_buf_non_tag_bytes_left*8;
                        auth_tag_buf_bytes_valid <= AES_BLOCK_SIZE/8 - packet_buf_non_tag_bytes_left;
                    end else begin
                        auth_tag_buf <= auth_tag_buf | (packet_buf[AES_BLOCK_SIZE-1:0] << auth_tag_buf_bytes_valid*8);
                    end
                end 

                // Buffer new data and shift out old data
                // TODO: These ORs aren't really correct: need to OR with tkeep.
                packet_buf <=
                    (packet_buf >> (packet_buf_take_block*AES_BLOCK_SIZE))
                    | (s_axis_tready && s_axis_tvalid)*PACKET_BUF_SIZE_BITS'(s_axis_tdata << (packet_buf_amt_valid*8 - (packet_buf_take_block*AES_BLOCK_SIZE)));

                packet_buf_keep <= (packet_buf_keep
                    >> (packet_buf_take_block*(AES_BLOCK_SIZE/8)))
                    |  (s_axis_tready && s_axis_tvalid)*(PACKET_BUF_SIZE_BITS/8)'(s_axis_tkeep << (packet_buf_amt_valid - (packet_buf_take_block*(AES_BLOCK_SIZE/8))));

                packet_buf_amt_valid <= packet_buf_amt_valid_after_insertion - packet_buf_take_block*(packet_buf_amt_valid >= AES_BLOCK_SIZE/8
                    : AES_BLOCK_SIZE/8 : packet_buf_amt_valid);

                if(packet_buf_take_block) begin
                    packet_buf_amt_rem <= packet_buf_amt_rem - AES_BLOCK_SIZE/8;
                end
            end

            // Shift out header data
            if(state == ADATA_LOAD) begin
                headers_buf <= headers_buf >> AES_BLOCK_SIZE;
                headers_keep <= headers_keep >> AES_BLOCK_SIZE/8;
            end
        end
    end


    // Compute cryptographic parameters
    wire [12*8-1:0] nonce = packet_protection_iv ^ (NONCE_LENGTH*8)'(packet_number);
    // key is constant

    wire aes_gcm_ready;

    // AES authenticated data for QUIC 1-RTT packets is the unprotected 
    // (short) packet header (RFC 9001, 5.3)


    wire [AES_BLOCK_SIZE/8-1:0] data_in_bval_tkeep = {<<1{packet_buf_contents_tkeep}};

    wire [AES_BLOCK_SIZE-1:0] gcm_data_out;
    wire [AES_BLOCK_SIZE-1:0] gcm_tag_out;

    wire [AES_BLOCK_SIZE/8-1:0] gcm_data_out_keep;
    wire [AES_BLOCK_SIZE-1:0] gcm_data_out_keep_expanded;

    generate
        for(genvar i = 0; i < AES_BLOCK_SIZE/8; i++) begin : expand_gcm_data_out_tkeep
           assign gcm_data_out_keep_expanded[i*8+7:i*8] = {8{gcm_data_out_keep[i]}};
        end
    endgenerate

    wire gcm_tag_out_val;

    if(DECRYPT) begin : assign_output_decrypt
        // Authentication tag is used solely for comparison in the case of decryption.
        assign next_out_block_tdata = gcm_data_out & gcm_data_out_keep_expanded;
        assign next_out_block_tkeep = gcm_data_out_keep;
    end else begin : assign_output_encrypt
        assign next_out_block_tdata = gcm_tag_out_val ? gcm_tag_out :
        (gcm_data_out & gcm_data_out_keep_expanded);
        assign next_out_block_tkeep = gcm_tag_out_val ? '1 : gcm_data_out_keep;
    end

    always_ff @(posedge axis_aclk) begin
        if(!axis_resetn || state == RESETTING) begin
            state <= READING_HEADERS;
            is_tag_valid <= 1'b0;
            was_tag_checked <= '0;
        end else begin
            if(state == READING_HEADERS) begin
                if(s_axis_tvalid) begin
                    if(is_last_header_transfer) begin
                        state <= KEY_LOAD;
                    end else begin
                        state <= READING_HEADERS;
                    end                    
                end
            end else if(state == KEY_LOAD) begin
                // Just loaded the key, now load the IV
                state <= IV_LOAD;
            end else if(state == IV_LOAD) begin
                state <= POST_IV_LOAD;
            end else if(state == POST_IV_LOAD) begin
                state <= PENDING;
                // Now waiting for the AES GCM IP to assert aes_gcm_ready_o.
            end else if(state == PENDING) begin
                if(aes_gcm_ready) begin
                    state <= ADATA_LOAD;
                end
            end else if(state == ADATA_LOAD) begin
                if(headers_keep == '0) begin // No more header to insert
                    state <= CONTENTS_LOAD;
                end
            end else if(state == CONTENTS_LOAD) begin 
                // When the next transfer to the AES IP will empty the buffer,
                // OR when decrypting, the next transfer will empty the buffer
                // of payload (but not the tag), start waiting for the tag from 
                // the AES IP.
                if(got_last_transfer && ((!DECRYPT && packet_buf_amt_rem <= AES_BLOCK_SIZE/8)
                || (DECRYPT && packet_buf_amt_rem <= AES_BLOCK_SIZE/8*2))
                    ) begin 
                    state <= WAIT_OUTPUT_TAG;
                end
            end else if(state == WAIT_OUTPUT_TAG) begin
                if(gcm_tag_out_val) begin
                    if(DECRYPT) begin
                        is_tag_valid <= auth_tag_buf_reordered == gcm_tag_out;
                        was_tag_checked <= 1'b1;
                    end
                    state <= RESETTING;
                end
            end
        end
    end

    wire [AES_BLOCK_SIZE-1:0] aes_gcm_aad_in = {<<8{headers_buf[AES_BLOCK_SIZE-1:0]}};
    wire [AES_BLOCK_SIZE-1:0] aes_gcm_data_in = {<<8{packet_buf[AES_BLOCK_SIZE-1:0]}};
    wire [AES_BLOCK_SIZE/8-1:0] aes_gcm_aad_in_v = {<<1{headers_keep[AES_BLOCK_SIZE/8-1:0]}};

    top_aes_gcm aes_gcm (
        .rst_i(!axis_resetn || (state == RESETTING)),
        .clk_i(axis_aclk),
        .aes_gcm_mode_i(0), // Already set by fact this IP is configured for encryption.
        .aes_gcm_enc_dec_i(DECRYPT),
        .aes_gcm_pipe_reset_i(0), // Set in between packets.
        .aes_gcm_key_word_val_i((state == KEY_LOAD) * 4'b0100),
        .aes_gcm_key_word_i({key, 128'b0}),
        .aes_gcm_iv_val_i(state == IV_LOAD),
        .aes_gcm_iv_i(nonce),
        .aes_gcm_icb_start_cnt_i(state == POST_IV_LOAD),
        .aes_gcm_icb_stop_cnt_i(1'b0),
        .aes_gcm_ghash_pkt_val_i(state == ADATA_LOAD || state == CONTENTS_LOAD),
        .aes_gcm_ghash_aad_bval_i(aes_gcm_aad_in_v*(state == ADATA_LOAD)),
        .aes_gcm_ghash_aad_i(aes_gcm_aad_in),
        .aes_gcm_data_in_bval_i(data_in_bval_tkeep*packet_buf_take_block),
        .aes_gcm_data_in_i(aes_gcm_data_in),
        .aes_gcm_ready_o(aes_gcm_ready),
        .aes_gcm_data_out_val_o(),
        .aes_gcm_data_out_bval_o(gcm_data_out_keep),
        .aes_gcm_data_out_o(gcm_data_out),
        .aes_gcm_ghash_tag_val_o(gcm_tag_out_val),
        .aes_gcm_ghash_tag_o(gcm_tag_out),
        // Counter will never overflow in the length of one Ethernet packet.
        .aes_gcm_icb_cnt_overflow_o()
    );
endmodule
