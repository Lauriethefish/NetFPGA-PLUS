namespace eval ::udp_checksum_build {}
proc ::udp_checksum_build::configure_ips {context} {
    # This attachment belongs to the legacy standalone test harness, not the IP.
    if {[dict get $context mode] ne "sim"} { return }
    set width [dict get $context config settings data_width]
    nfbuild::create_ip NetFPGA:NetFPGA:nf_mac_attachment:1.0 nf_mac_attachment_ip \
        [list CONFIG.C_M_AXIS_DATA_WIDTH $width CONFIG.C_S_AXIS_DATA_WIDTH $width]
}
::udp_checksum_build::configure_ips $context
