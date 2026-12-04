// When processing packets, it is often necessary to remove a certain number
// of bytes from the beginning (the header), and to realign the rest of the 
// packet data into a normal AXI stream.
// take_start_buf is a generic abstraction to facilitate this.
module take_start_buf
#(
    parameter unsigned MAX_HEADER_BYTES,
    parameter unsigned C_AXIS_DATA_WIDTH
)
(
    input axis_aclk,
    input axis_resetn,

    input s_axis_tvalid,
    output s_axis_tready,
    input [C_AXIS_DATA_WIDTH/8-1:0] s_axis_tkeep,
    input [C_AXIS_DATA_WIDTH-1:0] s_axis_tdata,
    // Size of the header data to remove.
    // Computed based upon the first transfer in the packet.
    input [7:0] s_axis_headers_size,

    output m_axis_tvalid,
    input m_axis_tready,
    output [C_AXIS_DATA_WIDTH-1:0] m_axis_tdata,

    output reg [MAX_HEADER_BYTES*8-1:0] buffered_headers,
    output reg [$clog2(MAX_HEADER_BYTES)-1:0] buffered_headers_size
);
    reg is_new_packet;
    reg [C_AXIS_DATA_WIDTH*2-1:0] output_buf;
    reg [$clog2(C_AXIS_DATA_WIDTH*2/8)-1:0] output_buf_size;
    wire insert_into_output_buf;
    wire take_from_output_buf;

    reg [7:0] headers_size_buf;
    wire [7:0] headers_size = is_new_packet ? s_axis_headers_size : headers_size_buf;

    wire [7:0] s_axis_tkeep_bytes = $countones(s_axis_tkeep);
    wire [C_AXIS_DATA_WIDTH:0] s_axis_tkeep_extended;
    for(genvar i = 0; i < C_AXIS_DATA_WIDTH/8; i++) begin : extend_input_tkeep
        assign s_axis_tkeep_extended[i*8+7:i*8] = {8{s_axis_tkeep[i]}};
    end
    wire [C_AXIS_DATA_WIDTH-1:0] s_axis_tdata_filtered =
        s_axis_tdata & s_axis_tkeep_extended;

    always_ff @(posedge axis_aclk) begin
        if(!axis_resetn) begin
            buffered_headers <= '0;
            buffered_headers_size <= '0;
            is_new_packet <= '1;
            headers_size_buf <= '0;
        end else begin
            if(s_axis_tready && s_axis_tvalid) begin
                if(is_new_packet) begin
                    headers_size_buf <= s_axis_headers_size;
                end

                if(buffered_headers_size < headers_size) begin
                    buffered_headers <= buffered_headers | (s_axis_tdata_filtered << buffered_headers_size*8);
                    buffered_headers_size <= buffered_headers_size + s_axis_tkeep_bytes;
                    // Buffer leftover data in the last headers transfer
                    if(headers_size + s_axis_tkeep_bytes
                        > buffered_headers_size) begin
                        output_buf <= s_axis_tdata >> (headers_size + s_axis_tkeep_bytes - buffered_headers_size)*8;
                        output_buf_size <= (headers_size + s_axis_tkeep_bytes - buffered_headers_size);
                    end
                end
            end

            if(buffered_headers_size >= headers_size) begin
                output_buf <= (output_buf |
                    (insert_into_output_buf ? (s_axis_tdata_filtered << output_buf_size*8) : 0))
                    >> take_from_output_buf*C_AXIS_DATA_WIDTH;

                output_buf_size <= 8'(output_buf_size
                    + insert_into_output_buf*(s_axis_tkeep_bytes)
                    - take_from_output_buf*(C_AXIS_DATA_WIDTH/8));
            end 
        end
    end
endmodule
