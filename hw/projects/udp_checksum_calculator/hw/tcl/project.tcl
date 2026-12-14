dict create \
    schema_version 1 \
    name udp_checksum_calculator \
    kind ip \
    rtl [dict create \
        top udp_set_checksum top_file ../hdl/udp_set_checksum.sv directories {../hdl} \
    ] \
    dependencies {NetFPGA:NetFPGA:quic_common:1.0} \
    library_definitions [dict create \
        NetFPGA:NetFPGA:quic_common:1.0 ../../../../quic_common/project.tcl \
    ] \
    xpm_libraries {XPM_FIFO} \
    package [dict create description {UDP checksum calculator at 100Gbps} infer_parameters false] \
    settings [dict create data_width 512 sideband_width 128] \
    hooks [dict create configure_ips configure_ips.tcl] \
    simulation [dict create \
        top top_tb directories {../sim} defines {SIMULATION=1} timeout 140us \
        parameter_overrides false \
        streams [list [dict create \
            stimulus_ip axis_sim_stim_ip0 recorder_ip axis_sim_record_ip0 file_prefix single \
        ]] \
    ]
