// Extracts a sample of ciphertext used for header-unprotection.
// This stage occurs before packets have their headers extracted, since
// in order to know the length of the headers, the packet number has to be
// unprotected.

// RFC 9001, 5.4.2 tells us that the header protection sample starts
// 4-bytes after the start of the packet number field.
// The DCID length must be known before this module, which together with the
// format of a 1-RTT packet (RFC 9000, 17.3.1), then tells us the precise offset
// of the sample.

// Because the DCID can be so long, it's possible that the sample spans multiple
// transfers.

// Attaches to the AXI data stream before header removal.
// Then passes
module quic_hp_sample_extract
#(
    parameter C_AXIS_DATA_WIDTH=512,
    parameter C_AXIS_USER_WIDTH=128,
    localparam AES_KEY_SIZE=128,
    // Mask is 5-bytes long per RFC 9001, 5.4.1.
    localparam HP_MASK_SIZE=5*8
)
(
    input axis_clk,
    input axis_resetn,

    input [C_AXIS_DATA_WIDTH-1:0]   s_axis_tdata,
    input [C_AXIS_DATA_WIDTH/8-1:0] s_axis_tkeep,
    input                           s_axis_tvalid,
    output                          s_axis_tready,
    input [AES_KEY_SIZE-1:0]        s_axis_hp_key,
    input                           s_axis_tlast,

    // Offset of the sample to take, in bytes.
    // Note that this 16 byte sample must be taken entirely from the first
    // two transfers of input data.
    // This only needs to be valid on the first transfer of any given packet.
    input [6:0]                     s_axis_sample_offset,
    // Generic tuser, forwarded through this module.
    input [C_AXIS_USER_WIDTH-1:0]   s_axis_tuser,

    output reg [C_AXIS_DATA_WIDTH-1:0]  m_axis_tdata,
    output reg [C_AXIS_DATA_WIDTH-1:0]  m_axis_tkeep,
    output reg [C_AXIS_DATA_WIDTH-1:0]  m_axis_tvalid,
    input                               m_axis_tready,
    output reg [C_AXIS_USER_WIDTH-1:0]  m_axis_tuser,
    output reg [HP_MASK_SIZE-1:0]       m_axis_hp_mask,
    output reg                          m_axis_tlast
);

    reg [6:0] sample_offset_r;


    // Register the first two transfers of input data.
    reg [C_AXIS_DATA_WIDTH*2-1:0] input_buf;
    reg [1:0]                     num_transfers_buffered;

    // Shift right by sample offset to produce the sample.
    reg [AES_KEY_SIZE-1:0] sample;
    reg                    sample_valid;

    reg [AES_KEY_SIZE-1:0] hp_key_r;

    // 0: first transfer, 1 second transfer, 2: some later transfer, i.e.
    // do not buffer any more data.
    reg[1:0] current_transfer_no;

    always_ff @(posedge axis_clk) begin
        if(!axis_resetn) begin
            input_buf <= '0;
            sample <= '0;
        end else begin
            // Buffer input data.
            if(s_axis_tvalid && s_axis_tready) begin
                if(current_transfer_no == 0) begin
                    input_buf[C_AXIS_DATA_WIDTH-1:0] <= s_axis_tdata;
                    num_transfers_buffered <= 1;
                end else if(current_transfer_no == 1) begin
                    input_buf[C_AXIS_DATA_WIDTH*2-1:C_AXIS_DATA_WIDTH] <= s_axis_tdata;
                    num_transfers_buffered <= 2;
                end

                current_transfer_no <= s_axis_tlast ? 0 :
                    current_transfer_no >= 1 ? 2 : 1;
            end

            // Compute sample when have sufficient data.
            if(num_transfers_buffered >= 1) begin// TODO put in correct number based upon data offset.
                sample <= AES_KEY_SIZE'(input_buf >> (sample_offset_r*8));
                sample_valid <= '1;
                // Mark data as consumed, assuming no new data arrives.
                if(!(s_axis_tvalid && s_axis_tready)) begin
                    num_transfers_buffered <= '0;
                end
            end else begin
                // Mark as no longer valid if no new sample this transfer.
                sample_valid <= '0;
            end
        end
    end

    // Pass into AES ECB
    aes_ecb ecb
    (
        .rst_i                 (axis_clk),
        .clk_i                 (~axis_resetn),
        // TODO check
        .aes_mode_i            (),
        // We only process a single block of data per key, so this is sufficient.
        .aes_key_word_val_i    (1),
        .aes_key_word_i        ({hp_key_r, AES_KEY_SIZE'('0)}),
        .aes_pipe_reset_i      (0),
        .aes_plain_text_val_i  (),
        .aes_plain_text_i      (sample),
        .aes_cipher_text_ack_i (),
        .aes_cipher_text_val_o (),
        .aes_cipher_text_o     (),
        .aes_ecb_busy_o        ()
    );


    // XPM FIFO to buffer the data in the meanwhile.

    // Second smaller FIFO to buffer the result of AES ECB: or can we just use
    // backpressure?

    // Return the result

endmodule
