# Loaded by netfpga_build.tcl; not a standalone Vivado entry point.
proc nfbuild::create_ip {vlnv instance properties {checkpoint false}} {
    lassign [split $vlnv :] vendor library name version
    set args [list -name $name -vendor $vendor -library $library -module_name $instance]
    if {$version ne ""} { lappend args -version $version }
    ::create_ip {*}$args
    set ip [get_ips $instance]
    if {[llength $properties]} { set_property -dict $properties $ip }
    set_property generate_synth_checkpoint $checkpoint [get_files ${instance}.xci]
    generate_target all $ip
    return $ip
}

proc nfbuild::read_test_parameters {filename} {
    set parameters {}
    if {![file exists $filename]} { return $parameters }
    set fh [open $filename r]
    try { set text [read $fh] } finally { close $fh }
    foreach line [split $text \n] {
        if {$line eq ""} { continue }
        if {![regexp {^[A-Za-z_][A-Za-z0-9_$]*=-?[0-9]+(\.[0-9]+)?([eE][+-]?[0-9]+)?$} $line]} {
            error "Invalid simulation parameter override: $line"
        }
        lappend parameters $line
    }
    return $parameters
}

proc nfbuild::create_simulation_ips {context} {
    set config [dict get $context config]
    set spec [dict get $config simulation]
    set directory [dict get $context test_dir]
    foreach stream [get $spec streams {}] {
        set prefix [dict get $stream file_prefix]
        create_ip NetFPGA:NetFPGA:axis_sim_stim [dict get $stream stimulus_ip] \
            [list CONFIG.input_file [file join $directory ${prefix}_stim.axi]]
        create_ip NetFPGA:NetFPGA:axis_sim_record [dict get $stream recorder_ip] \
            [list CONFIG.OUTPUT_FILE [file join $directory ${prefix}_log.axi]]
    }
    if {[get $spec register_transactor false]} {
        create_ip NetFPGA:NetFPGA:axi_sim_transactor axi_sim_transactor_ip [list \
            CONFIG.STIM_FILE [file join $directory reg_stim.axi] \
            CONFIG.EXPECT_FILE [file join $directory reg_expect.axi] \
            CONFIG.LOG_FILE [file join $directory reg_stim.log]]
    }
}

proc nfbuild::simulate {context} {
    set config [dict get $context config]
    set spec [dict get $config simulation]
    set base [dict get $context definition_dir]
    set files [discover_rtl_files $base $spec]
    if {![llength $files]} { error "No simulation RTL for [dict get $config name]" }
    foreach source $files {
        add_files -fileset sim_1 -norecurse $source
        if {[file extension $source] in {.vhd .vhdl}} {
            set_property file_type VHDL [get_files $source]
        }
    }
    configure_fileset $context $spec sim_1
    set_property top [dict get $spec top] [get_filesets sim_1]
    set_property target_simulator xsim [current_project]
    set_property simulator_language Mixed [current_project]
    set_property runtime {} [get_filesets sim_1]
    set_property top_lib [get $config rtl library xil_defaultlib] [get_filesets sim_1]
    update_compile_order -fileset sources_1
    update_compile_order -fileset sim_1
    # Make owns test generation, including clearing stale overrides and setting
    # NFTEST_SIM_PARAMETERS for Python. Tcl only consumes the prepared file.
    if {[get $spec parameter_overrides false]} {
        set_property generic [read_test_parameters [file join [dict get $context test_dir] sim_parameters.sim]] \
            [get_filesets sim_1]
    }
    launch_simulation -simset sim_1 -mode behavioral
    # A timeout remains until the testbench implements output-aware completion.
    ::run [dict get $spec timeout]
}

proc nfbuild::prepare_aes_gcm {context} {
    set settings [get [dict get $context config] settings {}]
    set python $::env(PYTHON_BNRY)
    set saved_dir [pwd]
    try {
        cd [file join [dict get $context repo_root] aes-gcm config]
        exec $python gcm_config.py --mode [get $settings aes_mode 128] \
            --size [get $settings aes_size L] --pipe [get $settings aes_pipeline 0] \
            >@stdout 2>@stderr
    } finally {
        cd $saved_dir
    }
}
