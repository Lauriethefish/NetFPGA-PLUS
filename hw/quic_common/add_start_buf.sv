// The opposite of take_start_buf, this module adds a prefix to the AXI
// packets in an AXI stream.
// This is used to add headers back to the packets after the offload has
// processed them.
module add_start_buf
#(
    parameter unsigned MAX_HEADER_BYTES,
    parameter unsigned C_AXIS_DATA_WIDTH,
    parameter unsigned C_AXIS_USER_WIDTH
)
(
    input axis_aclk,
    input axis_resetn,

    output wire is_transfer_with_header, 

    input s_axis_tvalid,
    input s_axis_tlast,
    output s_axis_tready,
    input [C_AXIS_DATA_WIDTH/8-1:0] s_axis_tkeep,
    input [C_AXIS_DATA_WIDTH-1:0] s_axis_tdata,
    // Header data to add, right aligned, and the number of bytes this entails.
    input [MAX_HEADER_BYTES*8-1:0] s_axis_headers_to_add,
    input [7:0] s_axis_headers_to_add_bytes,

    output m_axis_tvalid,
    output m_axis_tlast,
    input m_axis_tready,
    output [C_AXIS_DATA_WIDTH-1:0] m_axis_tdata,
    output [C_AXIS_DATA_WIDTH/8-1:0] m_axis_tkeep
);
    localparam OUTPUT_BUF_SIZE = MAX_HEADER_BYTES*8 > C_AXIS_DATA_WIDTH*2 ?
        MAX_HEADER_BYTES*8 : C_AXIS_DATA_WIDTH*2;

    reg got_headers;
    reg is_new_packet;

    reg [OUTPUT_BUF_SIZE-1:0] output_buf;
    reg [7:0] output_buf_size;

    assign m_axis_tdata = output_buf[C_AXIS_DATA_WIDTH-1:0];
    assign m_axis_tvalid = m_axis_tlast ||
        output_buf_size >= C_AXIS_DATA_WIDTH/8;

    assign m_axis_tlast = is_new_packet && output_buf_size <= C_AXIS_DATA_WIDTH/8
        && got_headers;
    assign m_axis_tkeep = output_buf_size < C_AXIS_DATA_WIDTH/8 ?
        (1 << output_buf_size) - 1 : '1;

    // Ensure previous packet flushed before allowing the next.
    assign s_axis_tready = got_headers && (m_axis_tready || output_buf_size <= C_AXIS_DATA_WIDTH/8)
        && (!is_new_packet || (output_buf_size == 0));

    wire insert_into_output_buf = got_headers && s_axis_tready && s_axis_tvalid;
    wire take_from_output_buf = m_axis_tready && m_axis_tvalid;
    wire [7:0] output_buf_size_after_take = output_buf_size
        - take_from_output_buf*(C_AXIS_DATA_WIDTH/8);

    wire [7:0] s_axis_tkeep_bytes = $countones(s_axis_tkeep);
    wire [C_AXIS_DATA_WIDTH-1:0] s_axis_tkeep_extended;
    for(genvar i = 0; i < C_AXIS_DATA_WIDTH/8; i++) begin : extend_input_tkeep
        assign s_axis_tkeep_extended[i*8+7:i*8] = {8{s_axis_tkeep[i]}};
    end
    wire [C_AXIS_DATA_WIDTH-1:0] s_axis_tdata_filtered =
        s_axis_tdata;

    assign is_transfer_with_header = is_new_packet && !got_headers;

    always_ff @(posedge axis_aclk) begin
        if(!axis_resetn || (m_axis_tready && m_axis_tvalid && m_axis_tlast)) begin
            is_new_packet <= '1;
            got_headers <= '0;
            output_buf <= '0;
            output_buf_size <= '0;
        end else begin
            if(s_axis_tvalid) begin
                if(is_new_packet && !got_headers) begin
                    output_buf <= s_axis_headers_to_add;
                    output_buf_size <= s_axis_headers_to_add_bytes;
                    got_headers <= '1;
                    is_new_packet <= '0;
                end
                if(s_axis_tready) begin
                    is_new_packet <= s_axis_tlast;
                end
            end

            if(got_headers) begin
                output_buf <= OUTPUT_BUF_SIZE'(((OUTPUT_BUF_SIZE+C_AXIS_DATA_WIDTH)'(output_buf) | 
                    insert_into_output_buf*((OUTPUT_BUF_SIZE+C_AXIS_DATA_WIDTH)'(s_axis_tdata_filtered) << (output_buf_size*8)))
                        >> (take_from_output_buf*C_AXIS_DATA_WIDTH));

                output_buf_size <= output_buf_size_after_take
                    + insert_into_output_buf*(s_axis_tkeep_bytes);
            end
        end
    end


endmodule
