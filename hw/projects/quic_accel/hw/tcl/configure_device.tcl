# Device-specific board constraints and run settings retained from quic_accel.tcl.
namespace eval ::quic_accel_build {}
proc ::quic_accel_build::configure_device {context} {
    set hw_dir [dict get $context hw_dir]
    set public_repo_dir [file join [dict get $context repo_root] hw lib]
    set board_name $::env(BOARD_NAME)
    set datapath_width_bit [dict get $context config settings data_width]
    set project_constraints [file join $public_repo_dir common constraints ${board_name}_general.xdc]
    set_param general.maxThreads 8
    set_param synth.elaboration.rodinMoreOptions "rt::set_parameter max_loop_limit 200000"
    set_param board.repoPaths $::env(BOARD_FILE_PATH)
    create_fileset -constrset -quiet constraints
    if {[string match $board_name "au280"]} {
        set_property verilog_define { {BOARD_AU280} {au280} {__au280__} {__synthesis__} } [current_fileset]
        set board_param "AU280"
    } elseif {[string match $board_name "au250"]} {
        set_property verilog_define { {BOARD_AU250} {__au250__} {__synthesis__} } [current_fileset]
        set board_param "AU250"
    } elseif {[string match $board_name "au200"]} {
        set_property verilog_define { {BOARD_AU200} {__au200__} {__synthesis__} } [current_fileset]
        set board_param "AU200"
    } elseif {[string match $board_name "vcu1525"]} {
        set_property verilog_define { {BOARD_VCU1525} {__au200__} {__synthesis__} } [current_fileset]
        set board_param "VCU1525"
    }
    if {![info exists board_param]} { error "Unsupported quic_accel board: $board_name" }
    set_property generic "C_NF_DATA_WIDTH=${datapath_width_bit} BOARD=\"${board_param}\"" [current_fileset]

    add_files -fileset constraints -norecurse ${project_constraints}
    if {[string match $board_name "au280"]} {
        add_files -fileset constraints -norecurse ${public_repo_dir}/common/constraints/au280_timing.tcl
        add_files -fileset constraints -norecurse ${hw_dir}/constraints/au280_user_timing.tcl
    } elseif {[string match $board_name "au200"]} {
        add_files -fileset constraints -norecurse ${public_repo_dir}/common/constraints/au200_vcu1525_timing.tcl
        add_files -fileset constraints -norecurse ${hw_dir}/constraints/au200_vcu1525_user_timing.tcl
    } elseif {[string match $board_name "vcu1525"]} {
        add_files -fileset constraints -norecurse ${public_repo_dir}/common/constraints/au200_vcu1525_timing.tcl
        add_files -fileset constraints -norecurse ${hw_dir}/constraints/au200_vcu1525_user_timing.tcl
    } else {
        add_files -fileset constraints -norecurse ${public_repo_dir}/common/constraints/au250_timing.tcl
    }
    set_property is_enabled true [get_files ${project_constraints}]
    set_property constrset constraints [get_runs synth_1]
    set_property constrset constraints [get_runs impl_1]

    # Synthesis settings.
    create_run -flow {Vivado Synthesis 2020} synth
    set_property write_incremental_synth_checkpoint true [get_runs synth_1]
    set_property AUTO_INCREMENTAL_CHECKPOINT 1 [get_runs synth_1]
    set_property strategy Flow_AlternateRoutability [get_runs synth_1]
    # Implementation settings.
    create_run impl -parent_run synth -flow {Vivado Implementation 2020}
    set_property strategy Performance_ExplorePostRoutePhysOpt [get_runs impl_1]
    set_property steps.phys_opt_design.is_enabled true [get_runs impl_1]
    set_property STEPS.PHYS_OPT_DESIGN.ARGS.DIRECTIVE ExploreWithHoldFix [get_runs impl_1]
    set_property STEPS.POST_ROUTE_PHYS_OPT_DESIGN.is_enabled true [get_runs impl_1]

    set_property STEPS.POST_ROUTE_PHYS_OPT_DESIGN.ARGS.DIRECTIVE AggressiveExplore [get_runs impl_1]
    set_property SEVERITY {Warning} [get_drc_checks UCIO-1]
}

::quic_accel_build::configure_device $context
