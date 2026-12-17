
`timescale 1ns / 1ps

import inter_structs::*;

module quic_encrypt_single #(
    parameter C_AXIS_DATA_WIDTH = 512,
    parameter C_AXIS_TUSER_WIDTH = 128,
    parameter DECRYPT = 0
) (
    input axis_aclk,
    input axis_resetn,

    input [C_AXIS_DATA_WIDTH-1:0] s_axis_tdata,
    input [C_AXIS_DATA_WIDTH/8-1:0] s_axis_tkeep,
    input quic_summary_header s_axis_tuser,
    input s_axis_tvalid,
    output s_axis_tready,
    input s_axis_tlast,

    output [C_AXIS_DATA_WIDTH-1:0] m_axis_tdata,
    output [C_AXIS_DATA_WIDTH/8-1:0] m_axis_tkeep,
    output quic_summary_header m_axis_tuser,
    output m_axis_tuser_voiding,
    output m_axis_tvalid,
    input m_axis_tready,
    output m_axis_tlast
);
    localparam ETHER_MTU=1500;
    localparam unsigned FIFO_DEPTH = 1 << $clog2(ETHER_MTU/(C_AXIS_DATA_WIDTH/8) + 1);

    // AEAD operations run at a lower clock speed as the AES GCM IP is only
    // so fast.
    wire aead_clk;
    BUFGCE_DIV #(.BUFGCE_DIVIDE(2)) divider (
        .I(axis_aclk),
        .CE(1'b1),
        .CLR(1'b0),
        .O(aead_clk)
    );
    wire aead_resetp;
    wire aead_resetn = ~aead_resetp;
    xpm_cdc_sync_rst #(.DEST_SYNC_FF(4)) reset_slow_sync (
        .src_rst(~axis_resetn),
        .dest_clk(aead_clk),
        .dest_rst(aead_resetp)
    );

    wire [C_AXIS_DATA_WIDTH-1:0]   in_buf_tdata;
    wire [C_AXIS_DATA_WIDTH/8-1:0] in_buf_tkeep;
    wire quic_summary_header       in_buf_tuser;
    wire                           in_buf_tlast;
    wire                           in_buf_tready;
    wire                           in_buf_tvalid;

    wire [C_AXIS_DATA_WIDTH-1:0]   aead_tdata;
    wire [C_AXIS_DATA_WIDTH/8-1:0] aead_tkeep;
    wire quic_summary_header       aead_tuser;
    wire                           aead_tlast;
    wire                           aead_tready;
    wire                           aead_tvalid;

    wire [C_AXIS_DATA_WIDTH-1:0]   post_aead_tdata;
    wire [C_AXIS_DATA_WIDTH/8-1:0] post_aead_tkeep;
    wire quic_summary_header       post_aead_tuser;
    wire                           post_aead_tuser_tag_valid;
    wire                           post_aead_tlast;
    wire                           post_aead_tvalid;

    wire [C_AXIS_DATA_WIDTH-1:0]   out_buf_tdata;
    wire [C_AXIS_DATA_WIDTH/8-1:0] out_buf_tkeep;
    wire quic_summary_header       out_buf_tuser;
    wire                           out_buf_tlast;
    wire                           out_buf_tvalid;

    wire out_fifo_empty;

    // Input buffer for one packet

    reg input_is_new_packet;

    wire in_fifo_full;
    wire in_fifo_empty;

    // Do not say we are ready for a new packet until the existing one has been
    // cleared from the queue.
    // TODO: In the future it might make sense to have a threshold for the queue
    // instead of waiting for it to be completely empty.
    assign s_axis_tready = !in_fifo_full && !(input_is_new_packet
        && !in_fifo_empty);

    reg is_new_packet_from_buf;
    wire out_fifo_prog_full;
    // Don't write data from a new packet into the AES IP unless that output
    // buffer from the last packet has been cleared. The output of this IP
    // has no backpressure, so we must be careful not to overwhelm the buffer.
    assign in_buf_tvalid = ~in_fifo_empty && (!is_new_packet_from_buf || !out_fifo_prog_full);

    xpm_fifo_sync # (
       .FIFO_WRITE_DEPTH    (FIFO_DEPTH),
       .WRITE_DATA_WIDTH    (C_AXIS_DATA_WIDTH+C_AXIS_DATA_WIDTH/8+$bits(quic_summary_header)+1),
       .PROG_FULL_THRESH    (FIFO_DEPTH - 5),
       .READ_MODE           ("FWFT"),
       .FIFO_READ_LATENCY   (0),
       .READ_DATA_WIDTH     (C_AXIS_DATA_WIDTH+C_AXIS_DATA_WIDTH/8+$bits(quic_summary_header)+1)
    ) input_fifo (
       .sleep            (1'b0),
       .rst              (!axis_resetn),
       .wr_clk           (axis_aclk),
       .wr_en            (s_axis_tvalid && s_axis_tready),
       .din              ({s_axis_tdata, s_axis_tkeep, s_axis_tuser, s_axis_tlast}),
       .full             (in_fifo_full), /* Should never happen, if it does happen, panic? */
       .prog_full        (), // TODO: maybe track with an AXI-Lite register?
       .wr_data_count    (),
       .overflow         (),
       .wr_rst_busy      (),
       .rd_en            (in_buf_tvalid && in_buf_tready),
       .dout             ({in_buf_tdata, in_buf_tkeep, in_buf_tuser, in_buf_tlast}),
       .data_valid       (),
       .empty            (in_fifo_empty),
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

    always_ff @(posedge axis_aclk) begin
        if(!axis_resetn) begin
            input_is_new_packet <= 1'b1;
            is_new_packet_from_buf <= 1'b1;
        end else begin
            if(in_buf_tready && in_buf_tvalid) begin
                is_new_packet_from_buf <= in_buf_tlast;
            end

            if(s_axis_tready && s_axis_tvalid) begin
                input_is_new_packet <= s_axis_tlast;
            end
        end
    end

    wire [511:0] post_h2l_tuser;
    assign aead_tuser = ($bits(quic_summary_header))'(post_h2l_tuser);

    axis_clock_converter_high_to_low high_to_low(
        .s_axis_aclk   (axis_aclk),
        .s_axis_aresetn(axis_resetn),
        .s_axis_tdata  (in_buf_tdata),
        .s_axis_tready (in_buf_tready),
        .s_axis_tkeep  (in_buf_tkeep),
        .s_axis_tuser  (512'(in_buf_tuser)),
        .s_axis_tvalid (in_buf_tvalid),
        .s_axis_tlast  (in_buf_tlast),

        .m_axis_aclk(aead_clk),
        .m_axis_aresetn(aead_resetn),
        .m_axis_tdata(aead_tdata),
        .m_axis_tready(aead_tready),
        .m_axis_tkeep(aead_tkeep),
        .m_axis_tuser(post_h2l_tuser),
        .m_axis_tvalid(aead_tvalid),
        .m_axis_tlast(aead_tlast)
    );

    quic_payload_protect #(
        .C_AXIS_DATA_WIDTH (C_AXIS_DATA_WIDTH),
        .DECRYPT(DECRYPT)
     ) quic_payload_protect (
        .axis_aclk             (aead_clk),
        .axis_resetn           (aead_resetn),
        .s_axis_tdata          (aead_tdata),
        .s_axis_tkeep          (aead_tkeep),
        .s_axis_tuser          (aead_tuser),
        .s_axis_tvalid         (aead_tvalid),
        .s_axis_tready         (aead_tready),
        .s_axis_tlast          (aead_tlast),
        .m_axis_tdata          (post_aead_tdata),
        .m_axis_tkeep          (post_aead_tkeep),
        .m_axis_tuser          (post_aead_tuser),
        .m_axis_tuser_tag_valid(post_aead_tuser_tag_valid),
        .m_axis_tvalid         (post_aead_tvalid),
        .m_axis_tlast          (post_aead_tlast)
    );

    wire out_buf_tag_match;

    wire [511:0] post_l2h_tuser;
    assign out_buf_tuser = post_l2h_tuser[$bits(quic_summary_header)-1:0];
    assign out_buf_tag_match = post_l2h_tuser[$bits(quic_summary_header)];

    axis_clock_converter_low_to_high low_to_high (
        .s_axis_aclk    (aead_clk),
        .s_axis_aresetn (aead_resetn),
        .s_axis_tdata   (post_aead_tdata),
        .s_axis_tready  (),
        .s_axis_tkeep   (post_aead_tkeep),
        .s_axis_tuser   ({post_aead_tuser_tag_valid, post_aead_tuser}),
        .s_axis_tvalid  (post_aead_tvalid),
        .s_axis_tlast   (post_aead_tlast),

        .m_axis_aclk   (axis_aclk),
        .m_axis_aresetn(axis_resetn),
        .m_axis_tdata  (out_buf_tdata),
        // Always must have space in the output buffer
        .m_axis_tready ('1),
        .m_axis_tkeep  (out_buf_tkeep),
        .m_axis_tuser  (post_l2h_tuser),
        .m_axis_tvalid (out_buf_tvalid),
        .m_axis_tlast  (out_buf_tlast)
    );

    // Output buffer is twice as long, to incorporate one packet and the next
    // packet which is currently being AES encrypted.
    // If we only have space for one packet, we can't empty the input buffer
    // until the output buffer is completely empty (because the AES has no
    // backpressure), and the output buffer may not be emptied for a while,
    // because packets are read strictly in order from each encryption IP.

    // Use a shift register to track the `out_buf_tag_match` values that come
    // out of the payload protection IP.
    reg [7:0] tag_match_values_amt;
    reg [FIFO_DEPTH*2-1:0] tag_match_values_bits;

    reg output_is_new_packet;
    reg allowing_current_packet;
    reg voiding_current_packet;

    wire out_fifo_rd_en = (m_axis_tvalid && m_axis_tready) || (voiding_current_packet
        && !output_is_new_packet);
    assign m_axis_tvalid = ~out_fifo_empty && (allowing_current_packet
        // Allow the voided packet to transfer through: it is discarded by the
        // parent module.
        || voiding_current_packet);

    // Attempt to check the tag match when coming to the end of the
    // previous packet, or alternatively when the current transfer is one
    // for a new packet, and we haven't checked the tag match already.
    // This may happen if the tag match value isn't available upon the first
    // transfer (common: the tag match is only known at the end of decryption)
    wire take_tag_match_value = (m_axis_tlast || output_is_new_packet) &&
        !allowing_current_packet &&
        !voiding_current_packet && tag_match_values_amt > 0;

    always_ff @(posedge axis_aclk) begin
        if(!axis_resetn) begin
            tag_match_values_amt <= '0;
            tag_match_values_bits <= '0;

            output_is_new_packet <= 1'b1;
            allowing_current_packet <= '0;
            voiding_current_packet <= '0;
        end else begin
            // If have a tag match value for the next packet, take it.
            if(take_tag_match_value) begin
                allowing_current_packet <= tag_match_values_bits[0];
                voiding_current_packet <= ~tag_match_values_bits[0];
            end else if(out_fifo_rd_en && m_axis_tlast) begin
                // Clear the allow/void status for the next packet no matter what
                allowing_current_packet <= '0;
                voiding_current_packet <= '0;
            end

            if(out_fifo_rd_en) begin
                output_is_new_packet <= m_axis_tlast;
            end

            tag_match_values_bits <= 
                ((tag_match_values_bits |
                    ((out_buf_tag_match && out_buf_tvalid && out_buf_tlast) << tag_match_values_amt))
                    >> 1*take_tag_match_value);
            tag_match_values_amt <= tag_match_values_amt + 1*(out_buf_tlast && out_buf_tvalid)  - 1*take_tag_match_value;
        end
    end

    wire [C_AXIS_DATA_WIDTH/8-1:0] output_fifo_tkeep;
    wire quic_summary_header       output_fifo_tuser;
    assign m_axis_tuser = output_fifo_tuser;
    assign m_axis_tuser_voiding = voiding_current_packet;
    assign m_axis_tkeep = voiding_current_packet ? '0 : output_fifo_tkeep;

    // For decryption, track when the next transfer is the first one of a packet.
    // Track whether we have heard the next packet is valid.
    // If we have heard it is invalid, then void the packet.
    xpm_fifo_sync # (
       .FIFO_WRITE_DEPTH    (FIFO_DEPTH*2),
       .WRITE_DATA_WIDTH    (C_AXIS_DATA_WIDTH+C_AXIS_DATA_WIDTH/8+$bits(quic_summary_header)+1),
       .PROG_FULL_THRESH    (FIFO_DEPTH),
       .READ_MODE           ("FWFT"),
       .FIFO_READ_LATENCY   (0),
       .READ_DATA_WIDTH     (C_AXIS_DATA_WIDTH+C_AXIS_DATA_WIDTH/8+$bits(quic_summary_header)+1)
    ) output_fifo (
       .sleep            (1'b0),
       .rst              (!axis_resetn),
       .wr_clk           (axis_aclk),
       .wr_en            (out_buf_tvalid && out_buf_tvalid),
       .din              ({out_buf_tdata, out_buf_tkeep, out_buf_tuser, out_buf_tlast}),
       .full             (),
       .prog_full        (out_fifo_prog_full),
       .wr_data_count    (),
       .overflow         (),
       .wr_rst_busy      (),
       .rd_en            (out_fifo_rd_en),
       .dout             ({m_axis_tdata, output_fifo_tkeep, output_fifo_tuser, m_axis_tlast}),
       .data_valid       (),
       .empty            (out_fifo_empty),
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
