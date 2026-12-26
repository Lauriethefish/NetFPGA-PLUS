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
    wire [61:0] candidate_pn = (expected_pn & ~(62'(pn_mask))) | 62'(truncated_pn);

    // Implement pipeline for signal push.
    reg [61:0] candidate_pn_pl1;
    reg [31:0] pn_hwin_pl1;
    reg [32:0] pn_win_pl1;
    reg [61:0] expected_pn_pl1;
    reg valid_pl1;

    wire [61:0] full_packet_no_comb = 
        (candidate_pn_pl1 <= expected_pn_pl1 - pn_hwin_pl1) &&
             // Overflow check for the subtraction above.
             (expected_pn_pl1 >= pn_hwin_pl1) &&
             // Overflow check for the addition below.
             (candidate_pn_pl1 < 62'((63'(1) << 62) - pn_win_pl1))
            ? candidate_pn_pl1 + pn_win_pl1

        : (candidate_pn_pl1 > expected_pn_pl1 + pn_hwin_pl1) &&
            // Overflow check for the addition above.
            (expected_pn_pl1 + pn_hwin_pl1 > expected_pn_pl1) &&
            // Overflow check for subtraction below.
            (candidate_pn_pl1 >= pn_win_pl1) 
            
            ? candidate_pn_pl1 - pn_win_pl1
        : candidate_pn_pl1;

    always_ff @(posedge clk) begin
        if(reset) begin
            candidate_pn_pl1 <= '0;
            valid_pl1 <= '0;
            output_valid <= '0;
            full_packet_no <= '0;
        end else begin
            candidate_pn_pl1 <= candidate_pn;
            valid_pl1 <= input_valid;
            pn_hwin_pl1 <= pn_hwin;
            pn_win_pl1 <= pn_win;
            expected_pn_pl1 <= expected_pn;

            full_packet_no <= full_packet_no_comb;
            output_valid <= valid_pl1;
        end
    end
endmodule
