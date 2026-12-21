// Editor-only interfaces for the Vivado-generated simulation IPs.
// Keep these out of Vivado synthesis and simulation source lists.
`timescale 1ns / 1ps
`pragma diagnostic push
`pragma diagnostic ignore=("unused-port", "undriven-port", "unused-parameter")

// Interfaces configured by hw/tcl/quic_segment_sim.tcl for a 512-bit stream.
(* blackbox *)
module quic_segment_axis_sim_stim_ip0 (
    input ACLK,
    input ARESETN,
    output [511:0] M_AXIS_TDATA,
    output [63:0] M_AXIS_TKEEP,
    output [127:0] M_AXIS_TUSER,
    output M_AXIS_TVALID,
    input M_AXIS_TREADY,
    output M_AXIS_TLAST,
    input [31:0] counter,
    output activity_stim,
    output barrier_req,
    input barrier_proceed
);
endmodule

(* blackbox *)
module quic_segment_axis_sim_record_ip0 (
    input axi_aclk,
    input [511:0] s_axis_tdata,
    input [63:0] s_axis_tkeep,
    input [127:0] s_axis_tuser,
    input s_axis_tvalid,
    output s_axis_tready,
    input s_axis_tlast,
    output [31:0] counter,
    output activity_rec
);
endmodule

`pragma diagnostic pop
