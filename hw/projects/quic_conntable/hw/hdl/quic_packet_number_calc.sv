// SystemVerilog implementation of RFC9000 A.3:
// Sample packet number decoding algorithm.
// This is a combinational module: the outputs are not registered.
module quic_packet_number_calc(
    input [31:0] truncated_pn,
    input [1:0] packet_no_length,
    input [61:0] largest_pn,
    output [61:0] full_packet_no
);

    wire [61:0] expected_pn = largest_pn + 1;

    wire [5:0] pn_nbits = (packet_no_length + 1) * 8;
    wire [32:0] pn_win = 1 << pn_nbits;
    wire [31:0] pn_hwin = 32'(pn_win / 2);
    wire [31:0] pn_mask = 32'(pn_win - 1);

    wire [61:0] candidate_pn = (expected_pn & 62'(~pn_mask)) | 62'(truncated_pn);
    
    assign full_packet_no = 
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

endmodule
