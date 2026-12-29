
// This module removes the destination connection ID from a fixed offset
// within a QUIC packet.
// This is needed in the first stage of the decryption pipeline, in order
// to look up the connection parameters (a full parse is not yet possible
// at this stage, as to know the packet number length, we have to know the
// header protection mask.)
module early_dcid_lookup
#(
    C_AXIS_DATA_WIDTH=512,
    C_AXIS_TUSER_WIDTH=128,
    // Must be fixed for incoming packets.
    // This can be achieved as the host controls the DCID for incoming packets.
    DCID_LENGTH=8
)
(
    input axis_aclk,
    input axis_aresetn,

    input [C_AXIS_DATA_WIDTH-1:0]   s_axis_tdata,
    (* unused *)
    input [C_AXIS_DATA_WIDTH/8-1:0] s_axis_tkeep,
    (* unused *)
    input [C_AXIS_TUSER_WIDTH-1:0]  s_axis_tuser,
    input                           s_axis_tvalid,
    input                           s_axis_tlast,
    output                          s_axis_tready,

    // Output channel 2: Extracted connection ID.
    output reg [DCID_LENGTH*8-1:0] m_dcid_axis_tdata,
    output reg                     m_dcid_axis_tvalid,
    input                          m_dcid_axis_tready
);
    // Only stall if there is data at the output and downstream isn't ready
    // for it.
    assign s_axis_tready = ~m_dcid_axis_tvalid || m_dcid_axis_tready;

    // DCID follows from the second byte of the QUIC header
    localparam DCID_OFFSET_BYTES = $bits(inter_structs::udp_header)/8 + 1;

    reg is_first_in_packet;

    // Register inputs.
    reg [C_AXIS_DATA_WIDTH-1:0]   buf_axis_tdata;
    wire [DCID_LENGTH*8-1:0]  buf_axis_tdata_dcid_rev = (DCID_LENGTH*8)'(buf_axis_tdata >> DCID_OFFSET_BYTES*8);
    wire [DCID_LENGTH*8-1:0]  buf_axis_tdata_dcid = {<<8{buf_axis_tdata_dcid_rev}};

    reg                           buf_is_first_in_packet;
    reg                           buf_axis_tvalid;

    always_ff @(posedge axis_aclk) begin
        if(!axis_aresetn) begin
            buf_axis_tdata <= 0;
            buf_axis_tvalid <= 0;
            buf_is_first_in_packet <= 0;
            is_first_in_packet <= 1;
            m_dcid_axis_tdata <= 0;
            m_dcid_axis_tvalid <= 0;
        end else begin
            if(s_axis_tready) begin
                m_dcid_axis_tdata <= buf_axis_tdata_dcid;
                m_dcid_axis_tvalid <= buf_axis_tvalid && buf_is_first_in_packet;

                buf_axis_tdata <= s_axis_tdata;
                buf_axis_tvalid <= s_axis_tvalid;
                buf_is_first_in_packet <= is_first_in_packet;
            end

            if(s_axis_tready && s_axis_tvalid) begin
                is_first_in_packet <= s_axis_tlast;
            end
        end 
    end
endmodule
