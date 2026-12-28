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

    output reg [C_AXIS_DATA_WIDTH-1:0]    m_axis_tdata,
    output reg [C_AXIS_DATA_WIDTH/8-1:0]  m_axis_tkeep,
    output reg                            m_axis_tvalid,
    input                                 m_axis_tready,
    output reg [C_AXIS_USER_WIDTH-1:0]    m_axis_tuser,
    output reg [HP_MASK_SIZE-1:0]         m_axis_hp_mask,
    output reg                            m_axis_tlast
);
    // Buffer space, in AXIS transfers, for data while the header protection
    // sample is being computed.
    localparam FIFO_DEPTH=16;

    reg [6:0] sample_offset_r;


    // Register the first two transfers of input data.
    reg [C_AXIS_DATA_WIDTH*2-1:0] input_buf;
    // 0: nothing buffered
    // 1: 1 transfer buffered
    // 2: 2 transfers buffered
    // 3: got 2 transfers in the last cycle, now just waiting for the
    // end of the packet.
    reg [1:0]                     num_transfers_buffered;

    // Shift right by sample offset to produce the sample.
    reg [AES_KEY_SIZE-1:0] sample;
    reg                    sample_valid;
    // Reverse bytes in sample to get in big-endian order, as expected by the
    // AES IP.
    wire [AES_KEY_SIZE-1:0] sample_be = {<<8{sample}};

    reg [AES_KEY_SIZE-1:0] hp_key_r;

    // 0: first transfer, 1 second transfer, 2: some later transfer, i.e.
    // do not buffer any more data.
    reg[1:0] current_transfer_no;
    wire aes_ecb_busy_o;

    // Input buffering/handling.
    always_ff @(posedge axis_clk) begin
        if(!axis_resetn) begin
            input_buf <= '0;
            num_transfers_buffered <= '0;
            sample <= '0;
            sample_valid <= '0;
            sample_offset_r <= '0;
            hp_key_r <= '0;
            current_transfer_no <= '0;
        end else begin
            // Buffer input data.
            if(s_axis_tvalid && s_axis_tready) begin
                if(current_transfer_no == 0) begin
                    hp_key_r <= s_axis_hp_key;
                    sample_offset_r <= s_axis_sample_offset;

                    input_buf[C_AXIS_DATA_WIDTH-1:0] <= s_axis_tdata;
                    num_transfers_buffered <= 1;
                end else if(current_transfer_no == 1) begin
                    input_buf[C_AXIS_DATA_WIDTH*2-1:C_AXIS_DATA_WIDTH] <= s_axis_tdata;
                    num_transfers_buffered <= 2;
                end else if(current_transfer_no == 2) begin
                    num_transfers_buffered <= 3;
                end

                current_transfer_no <= s_axis_tlast ? 0 :
                    current_transfer_no >= 1 ? 2 : 1;
            end

            // Compute sample when get the transfer needed to compute it
            // If on a later transfer, don't send another sample.
            if(~aes_ecb_busy_o) begin
                if(num_transfers_buffered == (sample_offset_r > (C_AXIS_DATA_WIDTH-AES_KEY_SIZE)/8 ? 
                    2 : 1)) begin
                    sample <= AES_KEY_SIZE'(input_buf >> (sample_offset_r*8));
                    sample_valid <= '1;
                    // Mark data as consumed, assuming no new data arrives, which will update
                    // the number of buffered transfers anyway.
                    if(!(s_axis_tvalid && s_axis_tready)) begin
                        num_transfers_buffered <= '0;
                    end
                end else begin
                    // Mark as no longer valid if no new sample this transfer.
                    sample_valid <= '0;
                end
            end
        end
    end

    wire aes_cipher_text_val_o;
    wire aes_cipher_text_ack_i;
    wire [AES_KEY_SIZE-1:0] aes_cipher_text_o;

    reg [AES_KEY_SIZE-1:0] aes_cipher_text_r;
    reg                    aes_cipher_text_val_r;

    // Pass into AES ECB
    aes_ecb ecb
    (
        .clk_i                 (axis_clk),
        .rst_i                 (~axis_resetn),
        // AES_MODE_128_C is 2'b00.
        .aes_mode_i            (2'b00),
        // We only process a single block of data per key, so this is sufficient.
        .aes_key_word_val_i    ('1),
        .aes_key_word_i        ({hp_key_r, AES_KEY_SIZE'('0)}),
        .aes_pipe_reset_i      (0),
        .aes_plain_text_val_i  (sample_valid),
        .aes_plain_text_i      (sample_be),
        .aes_cipher_text_ack_i (aes_cipher_text_ack_i),
        .aes_cipher_text_val_o (aes_cipher_text_val_o),
        .aes_cipher_text_o     (aes_cipher_text_o),
        .aes_ecb_busy_o        (aes_ecb_busy_o)
    );

    // Only accept output from AES ECB where our output buffer is empty.
    // NB this only allows an output every 2 cycles (the output must be cleared)
    // first. A double buffer could bypass this, but since there is only one
    // header sample per packet, halving the throughput is unlikely to cause
    // issues here.
    assign aes_cipher_text_ack_i = ~aes_cipher_text_val_r;

    // XPM FIFO to buffer the data while its first transfer is being protected.
    reg is_first_out_transfer;

    wire fifo_empty;
    wire fifo_full;
    wire [C_AXIS_DATA_WIDTH-1:0]   fifo_tdata;
    wire [C_AXIS_DATA_WIDTH/8-1:0] fifo_tkeep;
    wire [C_AXIS_USER_WIDTH-1:0]   fifo_tuser;
    wire                           fifo_tlast;

    // Initiate a read if there is data to read, the downstream consumer
    // is ready to accept it, and, if this is the first transfer, we have
    // the header protection mask from AES
    wire fifo_rd_en = ~fifo_empty
        && (m_axis_tready || ~m_axis_tvalid)
        && (!is_first_out_transfer || aes_cipher_text_val_r);

    assign s_axis_tready = ~fifo_full && ~aes_ecb_busy_o;

    // Produce registered outputs from the FWFT FIFO.
    always_ff @(posedge axis_clk) begin
        if(!axis_resetn) begin
            is_first_out_transfer <= 1;

            m_axis_tdata <= '0;
            m_axis_tkeep <= '0;
            m_axis_tvalid <= '0;
            m_axis_tuser <= '0;
            m_axis_hp_mask <= '0;
            m_axis_tlast <= '0;
            aes_cipher_text_r <= '0;
            aes_cipher_text_val_r <= '0;
        end else begin
            if(fifo_rd_en) begin
                // QUIC spec is unclear as to whether this is the first or last 5 bytes.
                // But other sources, e.g. blog articles with examples, say it is the first 5.
                if(is_first_out_transfer) begin
                    m_axis_hp_mask <= aes_cipher_text_r[AES_KEY_SIZE-1:AES_KEY_SIZE-HP_MASK_SIZE];
                end

                is_first_out_transfer <= fifo_tlast;
                m_axis_tvalid <= 1;
                m_axis_tdata <= fifo_tdata;
                m_axis_tkeep <= fifo_tkeep;
                m_axis_tuser <= fifo_tuser;
                m_axis_tlast <= fifo_tlast;
            end else if(m_axis_tready) begin
                m_axis_tvalid <= '0;
            end

            // Accept output value from AES, or indicate output value has been
            // consumed.
            if(aes_cipher_text_val_o && aes_cipher_text_ack_i) begin
                aes_cipher_text_r <= aes_cipher_text_o;
                aes_cipher_text_val_r <= 1;
            end else if(fifo_rd_en && is_first_out_transfer) begin
                aes_cipher_text_val_r <= 0;
            end
        end
    end

    xpm_fifo_sync # (
       .FIFO_WRITE_DEPTH    (FIFO_DEPTH),
       .WRITE_DATA_WIDTH    (C_AXIS_DATA_WIDTH+C_AXIS_DATA_WIDTH/8+C_AXIS_USER_WIDTH+1),
       .PROG_FULL_THRESH    (FIFO_DEPTH - 5),
       .READ_MODE           ("FWFT"),
       .FIFO_READ_LATENCY   (0),
       .READ_DATA_WIDTH     (C_AXIS_DATA_WIDTH+C_AXIS_DATA_WIDTH/8+C_AXIS_USER_WIDTH+1)
    ) input_fifo (
       .sleep            (1'b0),
       .rst              (!axis_resetn),
       .wr_clk           (axis_clk),
       .wr_en            (s_axis_tvalid && s_axis_tready),
       .din              ({s_axis_tdata, s_axis_tkeep, s_axis_tuser, s_axis_tlast}),
       .full             (fifo_full),
       .prog_full        (),
       .wr_data_count    (),
       .overflow         (),
       .wr_rst_busy      (),
       .rd_en            (fifo_rd_en),
       .dout             ({fifo_tdata, fifo_tkeep, fifo_tuser, fifo_tlast}),
       .data_valid       (),
       .empty            (fifo_empty),
       .prog_empty       (),
       .rd_data_count    (),
       .underflow        (),
       .rd_rst_busy      (),
       .injectsbiterr    (1'b0),
       .injectdbiterr    (1'b0),
       .sbiterr          (),
       .dbiterr          (),
       .almost_empty     (),
       .almost_full      (),
       .wr_ack           ()
    );
endmodule
