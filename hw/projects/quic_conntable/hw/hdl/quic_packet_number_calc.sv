// SystemVerilog implementation of RFC9000 A.3:
// Sample packet number decoding algorithm.

// Output is returned in the same order as the input.
// Some latency will be incurred in the calculation due to pipelining
// (currently 2 cycles) 
module quic_packet_number_calc(
    input clk,
    // Active low.
    input reset,

    input input_valid,
    input [31:0] truncated_pn,
    input [1:0] packet_no_length,
    input [61:0] largest_pn,
    output reg [61:0] full_packet_no,
    output reg output_valid
);

    // Relies on signal push optimization: do the whole calculation in one go,
    // then buffer it for a small number of clock cycles (currently 2).


    wire [61:0] expected_pn = largest_pn + 1;

    wire [5:0] pn_nbits = (packet_no_length + 1) * 8;
    wire [32:0] pn_win = 1 << pn_nbits;
    wire [31:0] pn_hwin = 32'(pn_win / 2);
    wire [31:0] pn_mask = 32'(pn_win - 1);
    wire [61:0] candidate_pn = (expected_pn & 62'(~pn_mask)) | 62'(truncated_pn);

    wire [61:0] full_packet_no_1 = 
        (candidate_pn <= expected_pn - pn_hwin && 
            // Check that subtracting pn_hwin doesn't underflow
            (expected_pn - pn_hwin) < expected_pn) &&
             (candidate_pn < (63'(1) << 62) - pn_win)

            ? candidate_pn + pn_win
            
        : (candidate_pn > expected_pn + pn_hwin &&
            // Check that adding pn_hwin doesn't overflow.
            (expected_pn + pn_hwin) > expected_pn) && 
            (candidate_pn >= pn_win) 
            
            ? candidate_pn - pn_win
        : candidate_pn;

    // Implement pipeline for signal push.
    reg [61:0] full_packet_no_2;
    reg valid_2;

    always_ff @(posedge clk) begin
        if(reset) begin
            full_packet_no_2 <= '0;
            valid_2 <= '0;
            output_valid <= '0;
            full_packet_no <= '0;
        end else begin
            full_packet_no_2 <= full_packet_no_1;
            valid_2 <= input_valid;

            full_packet_no <= full_packet_no_2;
            output_valid <= valid_2;
        end
    end


endmodule
