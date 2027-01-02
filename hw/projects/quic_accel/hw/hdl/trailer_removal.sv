// Removes an 8-byte trailer that is added to all packets sent via the 
// QUIC-accel driver. (which is all packets sent to the smart NIC)
// This trailer provides information on how to offload the packet.
// E.g. whether crypto offload and segmentation offload are needed,
// the destination connection ID length.

// The 8-byte trailer is passed in the upper 64 bits of m_axis_tuser,
// on the first transfer of the output packet.
// The lower 64 bits of m_axis_tuser are preserved.
module trailer_removal
#(
    parameter C_AXIS_DATA_WIDTH=512,
    parameter C_AXIS_TUSER_WIDTH=128,
    parameter TRAILER_SIZE_BYTES=8
)
(
    input axis_aclk,
    input axis_resetn,

    input [C_AXIS_DATA_WIDTH - 1:0]           s_axis_tdata,
    // Recomputed from tuser length sideband, so not needed.
    (* unused *)
    input [((C_AXIS_DATA_WIDTH / 8)) - 1:0]   s_axis_tkeep,
    input [C_AXIS_TUSER_WIDTH-1:0]            s_axis_tuser,
    input                                     s_axis_tvalid,
    output                                    s_axis_tready,
    input                                     s_axis_tlast,

    output reg [C_AXIS_DATA_WIDTH - 1:0]           m_axis_tdata,
    output reg [((C_AXIS_DATA_WIDTH / 8)) - 1:0]   m_axis_tkeep,
    output reg [C_AXIS_TUSER_WIDTH-1:0]            m_axis_tuser,
    output reg                                     m_axis_tvalid,
    input                                          m_axis_tready,
    output reg                                     m_axis_tlast
);
    // Needs to be large enough for 65536 MTU packets (TODO: increase this
    // when we need jumbo frames.)
    localparam MTU=65536;
    localparam FIFO_DEPTH=MTU/(C_AXIS_DATA_WIDTH/8);

    wire [63:0] s_axis_tuser_length_updated = {s_axis_tuser[63:16], 16'(s_axis_tuser[15:0] - TRAILER_SIZE_BYTES)};

    reg is_first_input_transfer;
    reg is_first_output_transfer;

    reg [15:0] bytes_left_1;
    reg [15:0] bytes_left_2;
    reg [15:0] bytes_left_current_packet;

    wire [15:0] bytes_left = is_first_input_transfer ? s_axis_tuser[15:0]
        : bytes_left_current_packet;

    // The most recent two transfers of input tdata.
    reg [C_AXIS_DATA_WIDTH-1:0] tdata_buf_1;
    reg [C_AXIS_DATA_WIDTH-1:0] tdata_buf_2;
    reg tlast_buf_1;
    reg tlast_buf_2;
    reg tvalid_buf_1;
    reg tvalid_buf_2;

    // Work out, from the input buffer pipeline, whether we have the required bytes of trailer data.
    // NB it's possible these 8 bytes span two transfers.

    // Check either the second buffer has a large enough last transfer for what we need,
    // or the combination with the first buffer provides that last transfer.
    wire get_trailer_from_buf_2 = tlast_buf_2 && tvalid_buf_2 && bytes_left_2 >= TRAILER_SIZE_BYTES;
    wire get_trailer_from_comb = tvalid_buf_1 && tvalid_buf_2 && tlast_buf_1 && !tlast_buf_2
        && (bytes_left_1 < TRAILER_SIZE_BYTES);

    wire [TRAILER_SIZE_BYTES*8-1:0] trailer_data = get_trailer_from_buf_2 ? 
        (TRAILER_SIZE_BYTES*8)'((tdata_buf_2 >> (bytes_left_2 - TRAILER_SIZE_BYTES)*8))
        : (tdata_buf_1 << (TRAILER_SIZE_BYTES - bytes_left_1)*8)
            | (tdata_buf_2 >> (C_AXIS_DATA_WIDTH/8-(TRAILER_SIZE_BYTES-bytes_left_1))*8);

    wire trailer_data_valid = get_trailer_from_buf_2 | get_trailer_from_comb;

    // Once the trailer data is valid, add it to the output buffer.

    wire packet_fifo_full;
    wire packet_fifo_empty;
    wire trailer_fifo_empty;

    assign s_axis_tready = ~packet_fifo_full;


    wire [C_AXIS_DATA_WIDTH-1:0]    fifo_out_tdata;
    wire [63:0]                     fifo_out_tuser;
    wire [TRAILER_SIZE_BYTES*8-1:0] fifo_out_trailer;
    wire                            fifo_out_tlast;


    reg [15:0] fifo_out_bytes_left_r;
    wire [15:0] fifo_out_bytes_left = is_first_output_transfer
        ? fifo_out_tuser[15:0] : fifo_out_bytes_left_r;

    wire [C_AXIS_DATA_WIDTH/8-1:0]  fifo_out_tkeep = fifo_out_bytes_left >= C_AXIS_DATA_WIDTH/8 ? 
            '1 : ~((C_AXIS_DATA_WIDTH/8)'('1) << fifo_out_bytes_left);

    wire [C_AXIS_DATA_WIDTH-1:0] fifo_out_tkeep_exp;

    for(genvar i = 0; i < C_AXIS_DATA_WIDTH/8; i++) begin
        assign fifo_out_tkeep_exp[i*8+7:i*8] = {8{fifo_out_tkeep[i]}};
    end

    wire packet_fifo_rd_en = (~m_axis_tvalid || m_axis_tready)
        && ~packet_fifo_empty
        && (~is_first_output_transfer || ~trailer_fifo_empty);

    wire trailer_fifo_rd_en = is_first_output_transfer
        && ~trailer_fifo_empty
        && packet_fifo_rd_en;

    wire input_pipeline_enable = (s_axis_tready && s_axis_tvalid)
        || tlast_buf_1;
    

    xpm_fifo_sync # (
       .FIFO_WRITE_DEPTH    (FIFO_DEPTH),
       .WRITE_DATA_WIDTH    (C_AXIS_DATA_WIDTH+64+1),
       .PROG_FULL_THRESH    (FIFO_DEPTH - 5),
       .READ_MODE           ("FWFT"),
       .FIFO_READ_LATENCY   (0),
       .READ_DATA_WIDTH     (C_AXIS_DATA_WIDTH+64+1)
    ) packet_fifo (
       .sleep            (1'b0),
       .rst              (!axis_resetn),
       .wr_clk           (axis_aclk),
       .wr_en            (s_axis_tvalid && s_axis_tready),
       .din              ({s_axis_tdata, s_axis_tuser_length_updated, s_axis_tlast}),
       .full             (packet_fifo_full),
       .prog_full        (),
       .wr_data_count    (),
       .overflow         (),
       .wr_rst_busy      (),
       .rd_en            (packet_fifo_rd_en),
       .dout             ({fifo_out_tdata, fifo_out_tuser, fifo_out_tlast}),
       .data_valid       (),
       .empty            (packet_fifo_empty),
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

    xpm_fifo_sync # (
       .FIFO_WRITE_DEPTH    (FIFO_DEPTH),
       .WRITE_DATA_WIDTH    (TRAILER_SIZE_BYTES*8),
       .PROG_FULL_THRESH    (FIFO_DEPTH - 5),
       .READ_MODE           ("FWFT"),
       .FIFO_READ_LATENCY   (0),
       .READ_DATA_WIDTH     (TRAILER_SIZE_BYTES*8)
    ) trailer_data_fifo (
       .sleep            (1'b0),
       .rst              (!axis_resetn),
       .wr_clk           (axis_aclk),
       .wr_en            (trailer_data_valid && input_pipeline_enable),
       .din              (trailer_data),
       .full             (),
       .prog_full        (),
       .wr_data_count    (),
       .overflow         (),
       .wr_rst_busy      (),
       .rd_en            (trailer_fifo_rd_en),
       .dout             (fifo_out_trailer),
       .data_valid       (),
       .empty            (trailer_fifo_empty),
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
            is_first_input_transfer <= 1;
            is_first_output_transfer <= 1;
            bytes_left_current_packet <= '0;
            bytes_left_1 <= '0;
            bytes_left_2 <= '0;
            tdata_buf_1 <= '0;
            tdata_buf_2 <= '0;
            tlast_buf_1 <= '0;
            tlast_buf_2 <= '0;
            tvalid_buf_1 <= '0;
            tvalid_buf_2 <= '0;

            fifo_out_bytes_left_r <= '0;
            m_axis_tdata <= '0;
            m_axis_tkeep <= '0;
            m_axis_tvalid <= '0;
            m_axis_tuser <= '0;
            m_axis_tlast <= '0;
        end else begin
            if(s_axis_tvalid && s_axis_tready) begin
                is_first_input_transfer <= s_axis_tlast;

                bytes_left_current_packet <= bytes_left >= C_AXIS_DATA_WIDTH/8
                    ? bytes_left - C_AXIS_DATA_WIDTH/8 : 0;
            end
            if(input_pipeline_enable) begin

                // Move along the input buffer pipeline.
                bytes_left_1 <= bytes_left;
                bytes_left_2 <= bytes_left_1;
                tdata_buf_1 <= s_axis_tdata;
                tdata_buf_2 <= tdata_buf_1;
                tlast_buf_1 <= s_axis_tlast;
                tlast_buf_2 <= tlast_buf_1;
                tvalid_buf_1 <= s_axis_tvalid;
                tvalid_buf_2 <= tvalid_buf_1;
            end

            // Read from the FIFO to produce the next output transfer,
            if(packet_fifo_rd_en) begin
                m_axis_tdata <= fifo_out_tdata & fifo_out_tkeep_exp;
                m_axis_tvalid <= fifo_out_bytes_left > 0;
                m_axis_tkeep <= fifo_out_tkeep;
                m_axis_tlast <= fifo_out_bytes_left <= C_AXIS_DATA_WIDTH/8;
                m_axis_tuser <= {fifo_out_trailer, fifo_out_tuser};
                is_first_output_transfer <= fifo_out_tlast;
                fifo_out_bytes_left_r <= fifo_out_bytes_left >= C_AXIS_DATA_WIDTH/8 ? fifo_out_bytes_left - C_AXIS_DATA_WIDTH/8 : 0;
            end else if(m_axis_tready) begin
                // Once transfer has been read, mark as not valid.
                m_axis_tvalid <= '0;
            end
        end
    end


endmodule
