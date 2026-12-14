dict create \
    schema_version 1 \
    name quic_accel \
    kind device \
    rtl [dict create top top top_file ../hdl/top.v directories {../hdl}] \
    dependencies {
        NetFPGA:NetFPGA:quic_common:1.0
        NetFPGA:NetFPGA:udp_checksum_calculator:1.0
        NetFPGA:NetFPGA:quic_encrypt:1.0
    } \
    library_definitions [dict create \
        NetFPGA:NetFPGA:quic_common:1.0 ../../../../quic_common/project.tcl \
    ] \
    xpm_libraries {XPM_FIFO XPM_CDC} \
    settings [dict create data_width 512 sideband_width 128 datapath_freq_mhz 250] \
    hooks [dict create \
        configure_ips configure_ips.tcl configure_device configure_device.tcl \
    ] \
    hardware [dict create \
        synthesis_run synth implementation_run impl_1 \
        bitstream ../../bitfiles/quic_accel_$::env(BOARD_NAME).bit \
    ] \
    simulation [dict create \
        top top_tb directories {../sim} defines {SIMULATION=1} timeout 200us \
        parameter_overrides false register_transactor true \
        streams [list \
            [dict create stimulus_ip axis_sim_stim_ip0 recorder_ip axis_sim_record_ip0 file_prefix nf_interface_0] \
            [dict create stimulus_ip axis_sim_stim_ip1 recorder_ip axis_sim_record_ip1 file_prefix nf_interface_1] \
            [dict create stimulus_ip axis_sim_stim_ip2 recorder_ip axis_sim_record_ip2 file_prefix dma_0] \
            [dict create stimulus_ip axis_sim_stim_ip3 recorder_ip axis_sim_record_ip3 file_prefix dma_1] \
        ] \
    ]
