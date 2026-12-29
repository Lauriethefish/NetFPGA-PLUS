// SystemVerilog implementation of RFC9000 A.3:
// Sample packet number decoding algorithm.

// Output is returned in the same order as the input.
// Some latency will be incurred in the calculation due to pipelining
// (currently 2 cycles) 
module quic_packet_number_calc
#(
    C_AXIS_TUSER_WIDTH=8
)
(
    input clk,
    // Active high.
    input reset,

    input                          s_axis_tvalid,
    input [31:0]                   s_axis_tdata_truncated_pn,
    input [1:0]                    s_axis_tdata_packet_no_length,
    input [61:0]                   s_axis_tdata_largest_pn,
    input [C_AXIS_TUSER_WIDTH-1:0] s_axis_tuser,
    output                         s_axis_tready,

    output reg [61:0]                   m_axis_tdata,
    output reg                          m_axis_tvalid,
    output reg [C_AXIS_TUSER_WIDTH-1:0] m_axis_tuser,
    input                               m_axis_tready
);

    assign s_axis_tready = m_axis_tready || !m_axis_tvalid;

    wire [61:0] expected_pn = s_axis_tdata_largest_pn + 1;

    wire [5:0] pn_nbits = (s_axis_tdata_packet_no_length + 1) * 8;
    wire [32:0] pn_win = 1 << pn_nbits;
    wire [31:0] pn_hwin = 32'(pn_win / 2);
    wire [31:0] pn_mask = 32'(pn_win - 1);
    wire [61:0] candidate_pn = (expected_pn & ~(62'(pn_mask))) | 62'(s_axis_tdata_truncated_pn);

    // Implement pipeline for signal push.
    reg [61:0] candidate_pn_pl1;
    reg [31:0] pn_hwin_pl1;
    reg [32:0] pn_win_pl1;
    reg [61:0] expected_pn_pl1;
    reg [C_AXIS_TUSER_WIDTH-1:0] tuser_pl1;
    reg valid_pl1;

    wire [61:0] full_packet_no_comb = 
        (candidate_pn_pl1 <= expected_pn_pl1 - pn_hwin_pl1) &&
             // Overflow check for the subtraction above.
             (expected_pn_pl1 >= pn_hwin_pl1) &&
             // Overflow m <= valid_pcheck for the addition below.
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
            m_axis_tvalid <= '0;
            m_axis_tdata <= '0;
            m_axis_tuser <= '0;
            tuser_pl1 <= '0;
            pn_hwin_pl1 <= '0;
            pn_win_pl1 <= '0;
            expected_pn_pl1 <= '0;
        end else begin
            if(s_axis_tready) begin
                candidate_pn_pl1 <= candidate_pn;
                valid_pl1 <= s_axis_tvalid;
                pn_hwin_pl1 <= pn_hwin;
                pn_win_pl1 <= pn_win;
                expected_pn_pl1 <= expected_pn;
                tuser_pl1 <= s_axis_tuser;

                m_axis_tdata <= full_packet_no_comb;
                m_axis_tvalid <= valid_pl1;
                m_axis_tuser <= tuser_pl1;
            end
        end
    end
endmodule
