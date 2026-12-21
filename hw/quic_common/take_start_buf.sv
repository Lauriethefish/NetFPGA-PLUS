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

    output reg is_new_packet, 

    input s_axis_tvalid,
    input s_axis_tlast,
    output s_axis_tready,
    input [C_AXIS_DATA_WIDTH/8-1:0] s_axis_tkeep,
    input [C_AXIS_DATA_WIDTH-1:0] s_axis_tdata,
    input [15:0] s_axis_tuser_len,
    // Size of the header data to remove.
    // Computed based upon the first transfer in the packet.
    // This first transfer, in s_axis_tdata, is output to buffered_headers
    // immediately for convenience.
    input [7:0] s_axis_headers_size,

    // If set to 1 on the first transfer, the packet will traverse the
    // take_start_buf and exit on the master port.
    // If set to 0, then the packet will be voided.
    input s_axis_headers_valid,

    output m_axis_tvalid,
    output m_axis_tlast,
    input m_axis_tready,
    output [C_AXIS_DATA_WIDTH-1:0] m_axis_tdata,
    output [C_AXIS_DATA_WIDTH/8-1:0] m_axis_tkeep,

    output [MAX_HEADER_BYTES*8-1:0] buffered_headers,
    output reg [7:0] buffered_headers_size
);
    localparam unsigned OUTPUT_BUF_SIZE = C_AXIS_DATA_WIDTH*2;

    wire [7:0] buffered_headers_size_in_transfers =
        (buffered_headers_size / (C_AXIS_DATA_WIDTH/8))
        * (C_AXIS_DATA_WIDTH/8);


    reg [OUTPUT_BUF_SIZE-1:0] output_buf;
    reg [7:0] output_buf_size;
    reg output_buf_flushed;
    reg voiding_packet;

    reg [15:0] s_axis_tuser_len_remaining;
    wire [7:0] s_axis_tuser_len_current_transfer =
        s_axis_tuser_len_remaining >= C_AXIS_DATA_WIDTH/8 ? C_AXIS_DATA_WIDTH/8
            : s_axis_tuser_len_remaining;

    reg [MAX_HEADER_BYTES*8-1:0] buffered_headers_reg;
    
    localparam HEADER_BITS_SUPPLIED_BY_ONE_TRANSFER =
        C_AXIS_DATA_WIDTH <= MAX_HEADER_BYTES*8 ? C_AXIS_DATA_WIDTH : MAX_HEADER_BYTES*8;

    assign buffered_headers[HEADER_BITS_SUPPLIED_BY_ONE_TRANSFER-1:0] = (buffered_headers_size == 0) ? s_axis_tdata
        : buffered_headers_reg[HEADER_BITS_SUPPLIED_BY_ONE_TRANSFER-1:0];

    // If maximum headers are above one transfer worth of data, then assign the
    // remaining data to the buffer.
    generate
        if(MAX_HEADER_BYTES*8 > C_AXIS_DATA_WIDTH) begin : assign_excess_header_data
            assign buffered_headers[MAX_HEADER_BYTES*8-1:HEADER_BITS_SUPPLIED_BY_ONE_TRANSFER] =
                buffered_headers_reg[MAX_HEADER_BYTES*8-1:HEADER_BITS_SUPPLIED_BY_ONE_TRANSFER];
        end
    endgenerate

    reg got_headers_size; // Read the headers size from the parent module, which supplies it to us.
    reg got_all_headers; // Read all the header bytes.
    reg [7:0] headers_size_buf;
    reg [7:0] remaining_headers_size_to_buf;

    assign s_axis_tready = (m_axis_tready || 
        output_buf_size < C_AXIS_DATA_WIDTH/8 || voiding_packet)
            // For new input packets, require that the output has been
            // fully flushed.
            // Note we can't just check the output buf is empty
            // as this doesn't correctly handle 0-length packets.
            && (!is_new_packet || output_buf_flushed)
            && got_headers_size;
    wire insert_into_output_buf = s_axis_tready && s_axis_tvalid;
    wire take_from_output_buf = m_axis_tready && m_axis_tvalid;
    wire [7:0] output_buf_size_after_take = 
        output_buf_size - take_from_output_buf*(C_AXIS_DATA_WIDTH/8);


    assign m_axis_tdata = output_buf[C_AXIS_DATA_WIDTH-1:0];
    assign m_axis_tvalid = (m_axis_tlast ||
        output_buf_size >= C_AXIS_DATA_WIDTH/8) 
        && got_all_headers
        && !voiding_packet;

    assign m_axis_tlast = is_new_packet && output_buf_size <= C_AXIS_DATA_WIDTH/8
        && got_all_headers;

    assign m_axis_tkeep = output_buf_size < C_AXIS_DATA_WIDTH/8 ?
        (1 << output_buf_size) - 1 : '1;

    wire [C_AXIS_DATA_WIDTH-1:0] s_axis_tkeep_extended;
    for(genvar i = 0; i < C_AXIS_DATA_WIDTH/8; i++) begin : extend_input_tkeep
        assign s_axis_tkeep_extended[i*8+7:i*8] = {8{s_axis_tkeep[i]}};
    end
    wire [C_AXIS_DATA_WIDTH-1:0] s_axis_tdata_filtered =
        s_axis_tdata;

    always_ff @(posedge axis_aclk) begin
        if(!axis_resetn || (m_axis_tlast && m_axis_tready && m_axis_tvalid)
            || (voiding_packet && s_axis_tlast && s_axis_tready && s_axis_tvalid)) begin
            buffered_headers_reg <= '0;
            buffered_headers_size <= '0;
            output_buf <= '0;
            output_buf_size <= '0;
            is_new_packet <= '1;
            output_buf_flushed <= '1;
            headers_size_buf <= '0;
            voiding_packet <= '0;
            got_all_headers <= '0;
            remaining_headers_size_to_buf <= '0;
            got_headers_size <= '0;
            s_axis_tuser_len_remaining <= '0;
        end else begin
            if(is_new_packet && s_axis_tvalid && output_buf_flushed) begin
                if(s_axis_headers_valid) begin
                    headers_size_buf <= s_axis_headers_size;
                    remaining_headers_size_to_buf <= s_axis_headers_size;
                end
                s_axis_tuser_len_remaining <= s_axis_tuser_len;
                got_headers_size <= '1;
                voiding_packet <= ~s_axis_headers_valid;
            end

            if(got_all_headers && !voiding_packet) begin
                output_buf <= (output_buf >> (take_from_output_buf*C_AXIS_DATA_WIDTH) |
                    insert_into_output_buf*(OUTPUT_BUF_SIZE'(s_axis_tdata_filtered) << (output_buf_size_after_take*8)));

                output_buf_size <= output_buf_size_after_take
                    + insert_into_output_buf*(s_axis_tuser_len_current_transfer);
            end

            if(s_axis_tready && s_axis_tvalid) begin
                if(is_new_packet) begin
                    output_buf_flushed <= '0;
                end

                if(!voiding_packet && got_headers_size && !got_all_headers) begin
                    // Buffer leftover data in the last headers transfer
                    got_all_headers <= got_all_headers | ((buffered_headers_size + s_axis_tuser_len_current_transfer) >= headers_size_buf);

                    if(s_axis_tuser_len_current_transfer > remaining_headers_size_to_buf) begin
                        output_buf <= s_axis_tdata >> (remaining_headers_size_to_buf*8);
                        output_buf_size <= (s_axis_tuser_len_current_transfer - remaining_headers_size_to_buf);
                    end

                    // Note, the left shift here is always by an integer multiple of the AXI data width.                    
                    buffered_headers_reg <= buffered_headers_reg | (s_axis_tdata_filtered << (buffered_headers_size_in_transfers)*8);
                    buffered_headers_size <= buffered_headers_size + s_axis_tuser_len_current_transfer;
                    remaining_headers_size_to_buf <= headers_size_buf - buffered_headers_size;

                end

                s_axis_tuser_len_remaining <= (s_axis_tuser_len_remaining <= C_AXIS_DATA_WIDTH/8) ? 
                    0 : (s_axis_tuser_len_remaining - C_AXIS_DATA_WIDTH/8);
                is_new_packet <= s_axis_tlast;
            end
        end
    end
endmodule
