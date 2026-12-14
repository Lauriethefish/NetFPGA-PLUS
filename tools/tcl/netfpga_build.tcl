# Shared Vivado build driver. Definitions return a schema_version=1 Tcl dict.
# Sourcing this file defines procedures only; use nfbuild::run to start a build.
namespace eval nfbuild {}

proc nfbuild::get {value args} {
    set fallback [lindex $args end]
    set keys [lrange $args 0 end-1]
    if {[dict exists $value {*}$keys]} { return [dict get $value {*}$keys] }
    return $fallback
}

proc nfbuild::resolve_path {base relative} {
    return [file normalize [file join $base $relative]]
}

proc nfbuild::remove_duplicates {items} {
    set result {}
    foreach item $items {
        if {$item ni $result} { lappend result $item }
    }
    return $result
}

proc nfbuild::discover_rtl_files {base spec {check_exists true}} {
    set result {}
    # Explicit files are useful for VHDL package order and generated sources.
    foreach file [get $spec files {}] {
        set file [resolve_path $base $file]
        if {$check_exists && ![file isfile $file]} { error "Missing RTL file: $file" }
        lappend result $file
    }
    foreach directory [get $spec directories {}] {
        set directory [resolve_path $base $directory]
        if {![file isdirectory $directory]} {
            if {$check_exists} { error "Missing RTL directory: $directory" }
            continue
        }
        lappend result {*}[lsort [glob -nocomplain -types f -directory $directory \
            *.sv *.v *.vhd *.vhdl]]
    }
    return [remove_duplicates $result]
}

proc nfbuild::load_project_definition {definition} {
    set definition [file normalize $definition]
    if {![file isfile $definition]} { error "Missing project definition: $definition" }
    set config [source $definition]
    foreach key {schema_version name kind rtl} {
        if {![dict exists $config $key]} { error "$definition: missing '$key'" }
    }
    if {[dict get $config schema_version] != 1} { error "$definition: unsupported schema version" }
    set kind [dict get $config kind]
    if {$kind ni {ip device library}} { error "$definition: kind must be ip, device or library" }
    set name [dict get $config name]
    if {![regexp {^[A-Za-z_][A-Za-z0-9_]*$} $name]} { error "Invalid project name: $name" }
    if {$kind ne "library" && [get $config rtl top {}] eq ""} {
        error "$definition: rtl.top is required for $kind"
    }
    set base [file dirname $definition]
    set project [resolve_path $base [get $config project_directory ../..]]
    set hw [resolve_path $project [get $config hardware_directory hw]]
    set context [dict create definition $definition definition_dir $base config $config \
        project_dir $project hw_dir $hw test_dir [file join $project test] \
        repo_root [file normalize $::env(NFPLUS_FOLDER)]]
    if {$kind ne "device"} {
        dict set context vlnv [join [list [get $config package vendor NetFPGA] \
            [get $config package library NetFPGA] $name [get $config package version 1.0]] :]
    }
    return $context
}

# Optional local library definitions supply sources for standalone analysis.
# They are not built here. Make must package every dependency beforehand.
proc nfbuild::load_library_definitions {context} {
    set config [dict get $context config]
    set result {}
    dict for {vlnv file} [get $config library_definitions {}] {
        if {$vlnv ni [get $config dependencies {}]} {
            error "Library $vlnv must also appear in dependencies"
        }
        set library [load_project_definition [resolve_path [dict get $context definition_dir] $file]]
        if {[dict get $library config kind] ne "library" || [dict get $library vlnv] ne $vlnv} {
            error "$file must define library $vlnv"
        }
        dict set result $vlnv $library
    }
    return $result
}

proc nfbuild::run_hook {context key} {
    set script [get [dict get $context config] hooks $key {}]
    if {$script eq ""} { return }
    # The sourced file can read this procedure's local context. It defines and
    # calls its own procedure, whose working variables stay local to that call.
    source [resolve_path [dict get $context definition_dir] $script]
}

proc nfbuild::read_rtl {files {library xil_defaultlib}} {
    foreach source [remove_duplicates $files] {
        switch -- [file extension $source] {
            .sv { read_verilog -sv -library $library $source }
            .v { read_verilog -library $library $source }
            .vhd - .vhdl { read_vhdl -library $library $source }
            default { error "Unsupported RTL source: $source" }
        }
    }
}

proc nfbuild::configure_fileset {context spec fileset} {
    set base [dict get $context definition_dir]
    set includes {}
    foreach directory [concat [get $spec directories {}] [get $spec include_directories {}]] {
        lappend includes [resolve_path $base $directory]
    }
    set obj [get_filesets $fileset]
    set_property include_dirs [remove_duplicates $includes] $obj
    set_property verilog_define [get $spec defines {}] $obj
}

proc nfbuild::create_vivado_project {context packaged} {
    set config [dict get $context config]
    set name [dict get $config name]
    create_project -name $name -force -dir [dict get $context output_dir] -part $::env(DEVICE)
    try {
        set_property source_mgmt_mode DisplayOnly [current_project]
        set_property board_part $::env(BOARD) [current_project]
        set repos [list [file join [dict get $context repo_root] hw lib] \
            [file join [dict get $context repo_root] hw projects]]
        dict for {vlnv dep} $packaged { lappend repos [dict get $dep hw_dir] }
        set_property ip_repo_paths [remove_duplicates $repos] [current_fileset]
        update_ip_catalog
        set xpm [get $config xpm_libraries {}]
        if {[llength $xpm]} { set_property XPM_LIBRARIES $xpm [current_project] }
        foreach vlnv [get $config dependencies {}] {
            if {![llength [get_ipdefs -quiet $vlnv]]} { error "Dependency not in IP catalog: $vlnv" }
        }
        if {[dict get $config kind] ne "library"} {
            set_property top [dict get $config rtl top] [current_fileset]
        }
    } on error {message options} {
        close_project
        return -options $options $message
    }
}

proc nfbuild::collect_library_sources {libraries} {
    set result {}
    dict for {vlnv library} $libraries {
        lappend result {*}[discover_rtl_files [dict get $library definition_dir] [dict get $library config rtl]]
    }
    return [remove_duplicates $result]
}

proc nfbuild::apply_metadata {context core} {
    set config [dict get $context config]
    set package [get $config package {}]
    foreach {key fallback} [list vendor NetFPGA library NetFPGA version 1.0 \
        description [dict get $config name] display_name [dict get $config name] \
        vendor_display_name NetFPGA company_url http://www.netfpga.org \
        supported_families {{virtexuplus} {Production} {virtexuplushbm} {Production}} \
        taxonomy {{/NetFPGA/Generic}}] {
        set_property $key [get $package $key $fallback] $core
    }
    set_property name [dict get $config name] $core
    if {[llength [get $config xpm_libraries {}]]} {
        set_property xpm_libraries [dict get $config xpm_libraries] $core
    }
}

proc nfbuild::add_subcore_references {context core} {
    foreach type {xilinx_anylanguagesynthesis xilinx_anylanguagebehavioralsimulation} {
        set groups [ipx::get_file_groups -of_objects $core -filter "TYPE == $type"]
        if {![llength $groups]} { set groups [ipx::add_file_group -type $type $type $core] }
        foreach group $groups {
            foreach vlnv [remove_duplicates [get [dict get $context config] dependencies {}]] {
                if {![llength [ipx::get_subcores -of_objects $group $vlnv]]} {
                    ipx::add_subcore $vlnv $group
                }
            }
        }
    }
}

proc nfbuild::package_core {context borrowed} {
    set config [dict get $context config]
    set root [dict get $context hw_dir]
    if {[dict get $config kind] eq "library"} {
        # Explicit file groups preserve all library modules and packages; top
        # inference would discard files that are not reachable from one module.
        lassign [split [dict get $context vlnv] :] vendor library name version
        set core [ipx::create_core $vendor $library $name $version]
        set_property root_directory $root $core
        foreach type {xilinx_anylanguagesynthesis xilinx_anylanguagebehavioralsimulation} {
            set group [ipx::add_file_group -type $type $type $core]
            foreach source [discover_rtl_files [dict get $context definition_dir] [dict get $config rtl]] {
                set item [ipx::add_file [make_relative_path $root $source] $group]
                set types [dict create .sv systemVerilogSource .v verilogSource .vhd vhdlSource .vhdl vhdlSource]
                set_property type [dict get $types [file extension $source]] $item
                set_property library_name [get $config rtl library xil_defaultlib] $item
            }
        }
    } else {
        ipx::package_project -root_dir $root -set_current true
        set core [ipx::current_core]
        # Borrowed library sources were needed to analyze the consumer. Export
        # their dependency instead of packaging independent copies of the files.
        foreach group [ipx::get_file_groups -of_objects $core] {
            foreach item [ipx::get_files -of_objects $group] {
                set source [resolve_path $root [get_property NAME $item]]
                if {$source in $borrowed} { ipx::remove_file [get_property NAME $item] $group }
            }
        }
        if {[get $config package infer_parameters false]} {
            set top_file [resolve_path [dict get $context definition_dir] [dict get $config rtl top_file]]
            if {![file isfile $top_file]} { error "Missing top source: $top_file" }
            ipx::remove_all_hdl_parameter $core
            ipx::add_model_parameters_from_hdl $core -top_level_hdl_file $top_file \
                -top_module_name [dict get $config rtl top]
            ipx::infer_user_parameters $core
        }
    }
    apply_metadata $context $core
    add_subcore_references $context $core
    ipx::check_integrity $core
    if {[dict get $config kind] eq "ip"} { ipx::create_xgui_files $core }
    ipx::update_checksums $core
    ipx::save_core $core
    ipx::unload_core $core
}

proc nfbuild::make_relative_path {base target} {
    set a [file split [file normalize $base]]
    set b [file split [file normalize $target]]
    while {[llength $a] && [llength $b] && [lindex $a 0] eq [lindex $b 0]} {
        set a [lrange $a 1 end]
        set b [lrange $b 1 end]
    }
    return [file join {*}[concat [lrepeat [llength $a] ..] $b]]
}

proc nfbuild::build_device {context} {
    run_hook $context configure_device
    update_compile_order -fileset sources_1
    set hardware [get [dict get $context config] hardware {}]
    set synth [get $hardware synthesis_run synth_1]
    set impl [get $hardware implementation_run impl_1]
    foreach run [list $synth $impl] {
        launch_runs $run
        wait_on_run $run
        if {![string match {*Complete*} [get_property STATUS [get_runs $run]]]} {
            error "Vivado run did not complete: $run"
        }
    }
    open_run $impl
    set destination [resolve_path [dict get $context definition_dir] \
        [get $hardware bitstream ../../bitfiles/[dict get $context config name].bit]]
    file mkdir [file dirname $destination]
    write_bitstream -force $destination
}

proc nfbuild::run {definition mode {options {}}} {
    set context [load_project_definition $definition]
    set config [dict get $context config]
    set kind [dict get $config kind]
    if {$mode ni {package sim bitstream} || ($mode eq "package" && $kind eq "device") ||
        ($mode eq "bitstream" && $kind ne "device")} {
        error "Mode '$mode' is not supported for kind '$kind'"
    }
    set inherited [get $options project_dir [get [array get ::env] NF_DESIGN_DIR {}]]
    if {$inherited ne "" && [file normalize $inherited] ne [dict get $context project_dir]} {
        error "NF_DESIGN_DIR/options.project_dir disagrees with definition: $inherited"
    }
    set libraries [load_library_definitions $context]
    dict set context mode $mode
    dict set context options $options
    dict set context output_dir [file join [dict get $context hw_dir] project $mode]
    set saved_dir [pwd]
    set saved_env {}
    foreach key {NFPLUS_FOLDER NF_PROJECT_NAME NF_DESIGN_DIR} {
        if {[info exists ::env($key)]} { dict set saved_env $key $::env($key) }
    }
    set ::env(NFPLUS_FOLDER) [dict get $context repo_root]
    set ::env(NF_PROJECT_NAME) [dict get $config name]
    set ::env(NF_DESIGN_DIR) [dict get $context project_dir]
    set opened false
    try {
        run_hook $context generate_sources
        create_vivado_project $context $libraries
        set opened true
        if {$mode eq "sim"} { create_simulation_ips $context }
        run_hook $context configure_ips
        set borrowed [collect_library_sources $libraries]
        set local [discover_rtl_files [dict get $context definition_dir] [dict get $config rtl]]
        foreach source $borrowed {
            if {$source in $local} { error "Library source also listed as project RTL: $source" }
        }
        read_rtl $borrowed [get $config rtl library xil_defaultlib]
        read_rtl $local [get $config rtl library xil_defaultlib]
        configure_fileset $context [dict get $config rtl] sources_1
        if {$mode eq "package"} {
            update_compile_order -fileset sources_1
            package_core $context $borrowed
        } elseif {$mode eq "sim"} {
            simulate $context
        } else {
            build_device $context
        }
    } finally {
        if {$opened} { close_project }
        cd $saved_dir
        foreach key {NFPLUS_FOLDER NF_PROJECT_NAME NF_DESIGN_DIR} {
            unset -nocomplain ::env($key)
            if {[dict exists $saved_env $key]} { set ::env($key) [dict get $saved_env $key] }
        }
    }
    return $context
}

source [file join [file dirname [info script]] netfpga_simulation.tcl]
