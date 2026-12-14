namespace eval ::quic_encrypt_build {}
proc ::quic_encrypt_build::configure_ips {context} {
    set settings [dict get $context config settings]
    foreach {name ratio} {
        axis_clock_converter_high_to_low 2:1
        axis_clock_converter_low_to_high 1:2
    } {
        nfbuild::create_ip xilinx.com:ip:axis_clock_converter:1.1 $name [list \
            CONFIG.HAS_TKEEP 1 CONFIG.HAS_TLAST 1 CONFIG.IS_ACLK_ASYNC 0 \
            CONFIG.TDATA_NUM_BYTES [expr {[dict get $settings data_width] / 8}] \
            CONFIG.TUSER_WIDTH [dict get $settings sideband_width] CONFIG.ACLK_RATIO $ratio \
        ] true
    }
}
::quic_encrypt_build::configure_ips $context
