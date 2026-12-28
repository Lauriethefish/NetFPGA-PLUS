// Buffers the contents of a packet.
// All output signals are registered.

module packet_buffer
#(
    C_AXIS_DATA_WIDTH=512,
    C_AXIS_TUSER_WIDTH=128
)
(
    input axis_aclk,
    input axis_aresetn,

    input [C_AXIS_DATA_WIDTH-1:0]   s_axis_tdata,
    input [C_AXIS_DATA_WIDTH/8-1:0] s_axis_tkeep,
    input [C_AXIS_TUSER_WIDTH-1:0]  s_axis_tuser,
    input                           s_axis_tvalid,
    input                           s_axis_tlast,
    output                          s_axis_tready,

    output reg [C_AXIS_DATA_WIDTH-1:0]   m_axis_tdata,
    output reg [C_AXIS_DATA_WIDTH/8-1:0] m_axis_tkeep,
    output reg [C_AXIS_TUSER_WIDTH-1:0]  m_axis_tuser,
    output reg                           m_axis_tvalid,
    output reg                           m_axis_tlast,
    input                                m_axis_tready
);

    // Sufficient for 1500 MTU packets.
    localparam FIFO_DEPTH=32;

    wire fifo_full;
    wire fifo_empty;
    wire fifo_rd_en;
    wire fifo_wr_en;

    wire [C_AXIS_DATA_WIDTH-1:0]   fifo_tdata;
    wire [C_AXIS_DATA_WIDTH/8-1:0] fifo_tkeep;
    wire [C_AXIS_TUSER_WIDTH-1:0]  fifo_tuser;
    wire                           fifo_tlast;

    assign fifo_wr_en = ~fifo_full && s_axis_tvalid;
    assign fifo_rd_en = ~fifo_empty && (m_axis_tready || ~m_axis_tvalid);

    assign s_axis_tready = ~fifo_full;

    always_ff @(posedge axis_aclk) begin
        if(!axis_aresetn) begin
            m_axis_tdata <= 0;
            m_axis_tkeep <= 0;
            m_axis_tuser <= 0;
            m_axis_tvalid <= 0;
            m_axis_tlast <= 0;
        end else begin
            if(fifo_rd_en) begin
                m_axis_tdata <= fifo_tdata;
                m_axis_tkeep <= fifo_tkeep;
                m_axis_tuser <= fifo_tuser;
                m_axis_tlast <= fifo_tlast;
                m_axis_tvalid <= 1;
            end else if(m_axis_tready) begin
                m_axis_tvalid <= 0;
            end
        end
    end

    xpm_fifo_sync # (
       .FIFO_WRITE_DEPTH    (FIFO_DEPTH),
       .WRITE_DATA_WIDTH    (C_AXIS_DATA_WIDTH+C_AXIS_DATA_WIDTH/8+C_AXIS_TUSER_WIDTH+1),
        .READ_DATA_WIDTH    (C_AXIS_DATA_WIDTH+C_AXIS_DATA_WIDTH/8+C_AXIS_TUSER_WIDTH+1),
       .PROG_FULL_THRESH    (FIFO_DEPTH - 5),
       .READ_MODE           ("FWFT"),
       .FIFO_READ_LATENCY   (0)
    ) packet_fifo (
       .sleep            (1'b0),
       .rst              (!axis_aresetn),
       .wr_clk           (axis_aclk),
       .wr_en            (fifo_wr_en),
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
