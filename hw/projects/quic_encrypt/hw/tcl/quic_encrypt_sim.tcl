#
# Copyright (c) 2015 Noa Zilberman
# Modified by Salvator Galea, Laurie Fay.
# All rights reserved.
#
# This software was developed by
# Stanford University and the University of Cambridge Computer Laboratory
# under National Science Foundation under Grant No. CNS-0855268,
# the University of Cambridge Computer Laboratory under EPSRC INTERNET Project EP/H040536/1 and
# by the University of Cambridge Computer Laboratory under DARPA/AFRL contract FA8750-11-C-0249 ("MRC2"), 
# as part of the DARPA MRC research programme,
# and by the University of Cambridge Computer Laboratory under EPSRC EARL Project
# EP/P025374/1 alongside support from Xilinx Inc.
#
# @NETFPGA_LICENSE_HEADER_START@
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#  http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
#
# @NETFPGA_LICENSE_HEADER_END@
#

# Vivado Launch Script
#### Change design settings here #######
set device          $::env(DEVICE)
set design quic_encrypt
set proj_dir ./synth
set top top_sim
set sim_top top_tb
set board  $::env(BOARD)
set board_name  $::env(BOARD_NAME)
set proj_dir ./project
set repo_dir ./ip_repo
set project_constraints ./constraints/${board_name}_switch.xdc

set test_name [lindex $argv 0]
#####################################
# Project Settings
#####################################
create_project -name ${design} -force -dir "./${proj_dir}" -part ${device}
# Enable FIFO and reset-synchronizer simulation models.
set_property XPM_LIBRARIES {XPM_FIFO XPM_CDC} [current_project]
set_property board_part ${board} [current_project]
set_property source_mgmt_mode DisplayOnly [current_project]
set_property top ${top} [current_fileset]
puts "Creating QUIC encryption IP (sim)"
#####################################
# set IP paths
#####################################
create_fileset -constrset -quiet constraints
set_property ip_repo_paths $::env(NFPLUS_FOLDER)/hw/lib  [current_fileset]
update_ip_catalog -verbose
#####################################
# Design Parameters on NF_DATAPATH
#####################################
set datapath_width_bit    512
set datapath_width_byte   [expr {${datapath_width_bit}/8}]

create_ip -name axis_sim_stim -vendor NetFPGA -library NetFPGA -module_name axis_sim_stim_ip0
set_property -dict [list CONFIG.input_file $::env(NF_DESIGN_DIR)/test/single_stim.axi] [get_ips axis_sim_stim_ip0]
generate_target all [get_ips axis_sim_stim_ip0]

create_ip -name axis_sim_record -vendor NetFPGA -library NetFPGA -module_name axis_sim_record_ip0
set_property -dict [list CONFIG.OUTPUT_FILE $::env(NF_DESIGN_DIR)/test/single_log.axi] [get_ips axis_sim_record_ip0]
reset_target all [get_ips axis_sim_record_ip0]
generate_target all [get_ips axis_sim_record_ip0]


create_ip -name axis_register_slice -vendor xilinx.com -library ip -version 1.1 -module_name axis_register_slice_full_parse

set_property CONFIG.HAS_TKEEP 1 [get_ips axis_register_slice_full_parse]
set_property CONFIG.HAS_TLAST 1 [get_ips axis_register_slice_full_parse]
set_property CONFIG.REG_CONFIG 8 [get_ips axis_register_slice_full_parse]
set_property CONFIG.TDATA_NUM_BYTES ${datapath_width_byte} [get_ips axis_register_slice_full_parse]
set_property CONFIG.TUSER_WIDTH 1024 [get_ips axis_register_slice_full_parse]

create_ip -name axis_register_slice -vendor xilinx.com -library ip -version 1.1 -module_name axis_register_slice_hp_key_only

set_property CONFIG.HAS_TKEEP 1 [get_ips axis_register_slice_hp_key_only]
set_property CONFIG.HAS_TLAST 1 [get_ips axis_register_slice_hp_key_only]
set_property CONFIG.REG_CONFIG 8 [get_ips axis_register_slice_hp_key_only]
set_property CONFIG.TDATA_NUM_BYTES ${datapath_width_byte} [get_ips axis_register_slice_hp_key_only]
# TODO: This is hard coded. Any way around this?
# 1 + $bits(quic_hp_only_header_parse)
set_property CONFIG.TUSER_WIDTH 576 [get_ips axis_register_slice_hp_key_only]

# Clock converters used by the quic_encrypt wrapper.
foreach {clock_converter_name clock_converter_ratio clock_converter_tuser_width} {
    axis_clock_converter_high_to_low 2:1 1024
    axis_clock_converter_low_to_high 1:2 576
} {
    # Currently hardcoding TUSER width to ensure it is wide enough for the header information.
    # In the future, may wish to somehow automatically determine the header width here.
    create_ip -name axis_clock_converter -vendor xilinx.com -library ip -version 1.1 -module_name ${clock_converter_name}
    set_property -dict [list \
        CONFIG.HAS_TKEEP {1} \
        CONFIG.HAS_TLAST {1} \
        CONFIG.IS_ACLK_ASYNC {1} \
        CONFIG.TDATA_NUM_BYTES ${datapath_width_byte} \
        CONFIG.TUSER_WIDTH ${clock_converter_tuser_width} \
        CONFIG.ACLK_RATIO ${clock_converter_ratio} \
    ] [get_ips ${clock_converter_name}]
    generate_target all [get_ips ${clock_converter_name}]
}

#####################################
# Project Structure & IP Build
#####################################

# AES-GCM packages, supporting RTL, and the generated core.
set aes_gcm_src $::env(NFPLUS_FOLDER)/aes-gcm/src
read_vhdl [list \
    ${aes_gcm_src}/aes_pkg.vhd \
    ${aes_gcm_src}/aes_func.vhd \
    ${aes_gcm_src}/aes_last_round.vhd \
    ${aes_gcm_src}/gen_rtl_large/aes_round.vhd \
    ${aes_gcm_src}/gen_rtl_large/aes_kexp.vhd \
    ${aes_gcm_src}/gen_rtl_large/aes_ecb.vhd \
    ${aes_gcm_src}/gcm_pkg.vhd \
    ${aes_gcm_src}/aes_icb.vhd \
    ${aes_gcm_src}/gcm_gctr.vhd \
    ${aes_gcm_src}/ghash_gfmul.vhd \
    ${aes_gcm_src}/gcm_ghash.vhd \
    ${aes_gcm_src}/aes_enc_dec_ctrl.vhd \
    ${aes_gcm_src}/aes_gcm.vhd \
    ${aes_gcm_src}/gen_rtl_large/top_aes_gcm.vhd]

read_verilog -sv "$::env(NFPLUS_FOLDER)/hw/quic_common/inter_structs.sv"
read_verilog -sv "$::env(NFPLUS_FOLDER)/hw/quic_common/quic_conn_structs.sv"
read_verilog -sv "$::env(NFPLUS_FOLDER)/hw/quic_common/quic_1rtt_header_gen.sv"
read_verilog -sv "$::env(NFPLUS_FOLDER)/hw/quic_common/header_reconstructor.sv"
read_verilog -sv "$::env(NFPLUS_FOLDER)/hw/quic_common/header_extractor.sv"
read_verilog -sv "$::env(NFPLUS_FOLDER)/hw/quic_common/take_start_buf.sv"
read_verilog -sv "$::env(NFPLUS_FOLDER)/hw/quic_common/add_start_buf.sv"
# Discover local production RTL relative to this script. Shared dependencies
# remain explicit; simulation wrappers live separately under hw/sim.
set hw_dir [file normalize [file join [file dirname [info script]] ..]]
foreach rtl_dir [list [file join $hw_dir hdl] [file join $hw_dir sim]] {
    foreach rtl_file [lsort [glob -nocomplain -types f -directory $rtl_dir *.sv *.v *.vhd *.vhdl]] {
        switch -- [file extension $rtl_file] {
            .sv { read_verilog -sv $rtl_file }
            .v { read_verilog $rtl_file }
            .vhd - .vhdl { read_vhdl $rtl_file }
        }
    }
}

update_compile_order -fileset sources_1
update_compile_order -fileset sim_1

set_property top ${sim_top} [get_filesets sim_1]
set_property include_dirs ${proj_dir} [get_filesets sim_1]
set_property simulator_language Mixed [current_project]
set_property verilog_define { {SIMULATION=1} } [get_filesets sim_1]
set_property -name xsim.more_options -value {-testplusarg TESTNAME=basic_test} -objects [get_filesets sim_1]
set_property runtime {} [get_filesets sim_1]
set_property target_simulator xsim [current_project]
set_property compxlib.compiled_library_dir {} [current_project]
set_property top_lib xil_defaultlib [get_filesets sim_1]
update_compile_order -fileset sim_1

unset -nocomplain env(PYTHONPATH)
unset -nocomplain env(PYTHONHOME)
set env(PYTHONPATH) ".:$::env(NFPLUS_FOLDER)/tools/scripts/:$::env(NFPLUS_FOLDER)/tools/scripts/NFTest"
# run.py is a child process: return elaboration settings through a file rather
# than attempting to change the parent Vivado process's environment.
set sim_parameters_file [file normalize "$::env(NF_DESIGN_DIR)/test/sim_parameters.sim"]
set env(NFTEST_SIM_PARAMETERS) $sim_parameters_file
# Never inherit an override from a previous test that used this working tree.
file delete -force $sim_parameters_file
set saved_dir [pwd]
cd $::env(NF_DESIGN_DIR)/test
set output [exec $::env(PYTHON_BNRY) $::env(NF_DESIGN_DIR)/test/${test_name}/run.py]
cd $saved_dir
puts $output

# Parameters are configured by nftest_set_sim_parameters() in run.py. Treat
# each line as data, not Tcl code, and apply overrides before elaboration.
set sim_parameters [list]
if {[file exists $sim_parameters_file]} {
    set parameter_file [open $sim_parameters_file r]
    set parameter_text [read $parameter_file]
    close $parameter_file
    foreach line [split $parameter_text "\n"] {
        if {$line eq ""} { continue }
        if {![regexp {^[A-Za-z_][A-Za-z0-9_$]*=-?[0-9]+(\.[0-9]+)?([eE][+-]?[0-9]+)?$} $line]} {
            error "Invalid simulation parameter override: $line"
        }
        lappend sim_parameters $line
    }
}
set_property generic $sim_parameters [get_filesets sim_1]
puts "Simulation parameter overrides: $sim_parameters"

launch_simulation -simset sim_1 -mode behavioral
run 1000us
