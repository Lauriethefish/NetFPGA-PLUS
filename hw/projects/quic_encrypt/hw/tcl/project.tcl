# Shared-driver definition. Make prepares tests and packages dependencies first.
dict create \
    schema_version 1 \
    name quic_encrypt \
    kind ip \
    rtl [dict create \
        top quic_encrypt \
        top_file ../hdl/quic_encrypt.sv \
        directories {../hdl} \
        files {
            ../../../../../aes-gcm/src/aes_pkg.vhd
            ../../../../../aes-gcm/src/aes_func.vhd
            ../../../../../aes-gcm/src/aes_last_round.vhd
            ../../../../../aes-gcm/src/gen_rtl/aes_round.vhd
            ../../../../../aes-gcm/src/gen_rtl/aes_kexp.vhd
            ../../../../../aes-gcm/src/gen_rtl/aes_ecb.vhd
            ../../../../../aes-gcm/src/gcm_pkg.vhd
            ../../../../../aes-gcm/src/aes_icb.vhd
            ../../../../../aes-gcm/src/gcm_gctr.vhd
            ../../../../../aes-gcm/src/ghash_gfmul.vhd
            ../../../../../aes-gcm/src/gcm_ghash.vhd
            ../../../../../aes-gcm/src/aes_enc_dec_ctrl.vhd
            ../../../../../aes-gcm/src/aes_gcm.vhd
            ../../../../../aes-gcm/src/gen_rtl/top_aes_gcm.vhd
        } \
    ] \
    dependencies {NetFPGA:NetFPGA:quic_common:1.0} \
    library_definitions [dict create \
        NetFPGA:NetFPGA:quic_common:1.0 ../../../../quic_common/project.tcl \
    ] \
    xpm_libraries {XPM_FIFO XPM_CDC} \
    package [dict create \
        description {QUIC packet encryption and decryption} \
        infer_parameters true \
    ] \
    settings [dict create \
        data_width 512 sideband_width 512 aes_mode 128 aes_size L aes_pipeline 0 \
    ] \
    hooks [dict create \
        generate_sources generate_sources.tcl \
        configure_ips configure_ips.tcl \
    ] \
    simulation [dict create \
        top top_tb directories {../sim} defines {SIMULATION=1} timeout 1000us \
        parameter_overrides true \
        streams [list [dict create \
            stimulus_ip axis_sim_stim_ip0 recorder_ip axis_sim_record_ip0 file_prefix single \
        ]] \
    ]
