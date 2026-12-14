dict create \
    schema_version 1 \
    name quic_segment \
    kind ip \
    rtl [dict create \
        top quic_segment top_file ../hdl/quic_segment.sv \
        files {../hdl/stream_frame_structs.sv} directories {../hdl} \
    ] \
    dependencies {NetFPGA:NetFPGA:quic_common:1.0} \
    library_definitions [dict create \
        NetFPGA:NetFPGA:quic_common:1.0 ../../../../quic_common/project.tcl \
    ] \
    package [dict create description {QUIC packet segmentation} infer_parameters true] \
    settings [dict create data_width 512 sideband_width 128] \
    simulation [dict create \
        top top_tb directories {../sim} defines {SIMULATION=1} timeout 100000us \
        parameter_overrides false \
        streams [list [dict create \
            stimulus_ip quic_segment_axis_sim_stim_ip0 \
            recorder_ip quic_segment_axis_sim_record_ip0 file_prefix single \
        ]] \
    ]
