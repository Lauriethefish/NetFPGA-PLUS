namespace eval ::quic_accel_build {}

# Preserve the legacy crossbar's acceptance/issuing settings, including entries
# for unused ports. Address widths and maps differ between hardware and sim.
proc ::quic_accel_build::create_crossbar {name outputs addresses widths} {
    set properties [list CONFIG.NUM_MI $outputs CONFIG.PROTOCOL AXI4LITE \
        CONFIG.CONNECTIVITY_MODE SASD CONFIG.R_REGISTER 1 CONFIG.S00_SINGLE_THREAD 1]
    for {set i 0} {$i < 16} {incr i} {
        foreach property {WRITE_ACCEPTANCE READ_ACCEPTANCE} {
            lappend properties [format CONFIG.S%02d_%s $i $property] 1
        }
        foreach property {WRITE_ISSUING READ_ISSUING} {
            lappend properties [format CONFIG.M%02d_%s $i $property] 1
        }
    }
    for {set i 0} {$i < $widths} {incr i} {
        lappend properties [format CONFIG.M%02d_A00_ADDR_WIDTH $i] 16
    }
    set i 0
    foreach address $addresses {
        lappend properties [format CONFIG.M%02d_A00_BASE_ADDR $i] $address
        incr i
    }
    nfbuild::create_ip xilinx.com:ip:axi_crossbar $name $properties
}

proc ::quic_accel_build::configure_ips {context} {
    set settings [dict get $context config settings]
    set width [dict get $settings data_width]
    set bytes [expr {$width / 8}]
    set simulation [expr {[dict get $context mode] eq "sim"}]
    set widths [list CONFIG.C_M_AXIS_DATA_WIDTH $width CONFIG.C_S_AXIS_DATA_WIDTH $width]

    nfbuild::create_ip NetFPGA:NetFPGA:udp_checksum_calculator:1.0 udp_checksum_setter_ip {}
    nfbuild::create_ip NetFPGA:NetFPGA:quic_encrypt:1.0 quic_encrypt_ip {}
    set network [concat $widths {CONFIG.C_MAX_PKT_SIZE 1500}]
    if {$simulation} { lappend network CONFIG.C_ENABLE_MAC_TREADY 0 }
    nfbuild::create_ip NetFPGA:NetFPGA:nf_mac_attachment:1.0 nf_mac_attachment_ip $network
    nfbuild::create_ip NetFPGA:NetFPGA:nf_mac_attachment:1.0 nf_mac_attachment_dma_ip \
        [concat $widths {CONFIG.C_ENABLE_MAC_TREADY 1 CONFIG.C_MAX_PKT_SIZE 65536 \
            CONFIG.C_DEFAULT_VALUE_ENABLE 0}]

    set slice [list CONFIG.HAS_TKEEP 1 CONFIG.HAS_TLAST 1 \
        CONFIG.TDATA_NUM_BYTES $bytes CONFIG.TUSER_WIDTH [dict get $settings sideband_width]]
    if {$simulation} {
        nfbuild::create_ip NetFPGA:NetFPGA:barrier:1.0 barrier_ip {CONFIG.NUM_PORTS 4}
        lappend slice CONFIG.REG_CONFIG 12
        create_crossbar axi_crossbar_0 4 {
            0x0000000000200000 0x0000000000210000
            0x0000000000130000 0x0000000000140000
            0x0000000000100000 0x0000000000110000
        } 4
    } else {
        foreach {core instance} {
            nic_output_port_lookup nic_output_port_lookup_ip
            input_arbiter input_arbiter_ip
            output_queues output_queues_ip
        } { nfbuild::create_ip NetFPGA:NetFPGA:$core:1.0 $instance $widths }
        nfbuild::create_ip xilinx:xilinx:xilinx_shell:1.0 xilinx_shell_ip {
            CONFIG.MAX_PKT_LEN 1518 CONFIG.NUM_QUEUE 2048
            CONFIG.NUM_PHYS_FUNC 2 CONFIG.NUM_CMAC_PORT 2
        }
        create_crossbar axi_crossbar_0 1 {0x0000000000000000} 1
        create_crossbar axi_crossbar_1 5 {
            0x0000000000000000 0x0000000000010000 0x0000000000020000
            0x0000000000030000 0x0000000000040000
        } 5
        nfbuild::create_ip xilinx.com:ip:axis_register_slice:1.1 axis_register_slice_cmac \
            [list CONFIG.HAS_TKEEP 1 CONFIG.HAS_TLAST 1 \
                CONFIG.TDATA_NUM_BYTES $bytes CONFIG.TUSER_WIDTH 1]
        set frequency [dict get $settings datapath_freq_mhz]
        nfbuild::create_ip xilinx.com:ip:axi_clock_converter axi_clock_converter_0 [list \
            CONFIG.PROTOCOL AXI4LITE CONFIG.DATA_WIDTH 32 CONFIG.ID_WIDTH 0 \
            CONFIG.AWUSER_WIDTH 0 CONFIG.ARUSER_WIDTH 0 CONFIG.RUSER_WIDTH 0 \
            CONFIG.WUSER_WIDTH 0 CONFIG.BUSER_WIDTH 0 CONFIG.SI_CLK.FREQ_HZ 250000000 \
            CONFIG.MI_CLK.FREQ_HZ [expr {$frequency * 1000000}] CONFIG.ACLK_ASYNC 1 \
            CONFIG.SYNCHRONIZATION_STAGES 3]
        # The selected project uses the existing 250 MHz clock-wizard recipe.
        if {$frequency != 250} { error "quic_accel clock recipe requires 250 MHz" }
        nfbuild::create_ip xilinx.com:ip:clk_wiz clk_wiz_1 {
            CONFIG.PRIM_IN_FREQ 250.000 CONFIG.CLKOUT1_REQUESTED_OUT_FREQ 250.000
            CONFIG.CLKIN1_JITTER_PS 40.0 CONFIG.MMCM_DIVCLK_DIVIDE 1
            CONFIG.MMCM_CLKFBOUT_MULT_F 4.750 CONFIG.MMCM_CLKIN1_PERIOD 4.000
            CONFIG.MMCM_CLKIN2_PERIOD 10.0 CONFIG.MMCM_CLKOUT0_DIVIDE_F 4.750
            CONFIG.CLKOUT1_JITTER 85.152 CONFIG.CLKOUT1_PHASE_ERROR 78.266
        }
    }
    nfbuild::create_ip xilinx.com:ip:axis_register_slice:1.1 axis_register_slice_1 $slice
    nfbuild::create_ip xilinx.com:ip:axis_switch:1.1 axis_switch_0 [list \
        CONFIG.HAS_TKEEP 1 CONFIG.HAS_TLAST 1 CONFIG.NUM_SI 1 CONFIG.ROUTING_MODE 0 \
        CONFIG.TDEST_WIDTH 1 CONFIG.TUSER_WIDTH [dict get $settings sideband_width] \
        CONFIG.TDATA_NUM_BYTES $bytes]
}

::quic_accel_build::configure_ips $context
