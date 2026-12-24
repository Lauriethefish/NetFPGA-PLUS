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
set design quic_param_fetch
set proj_dir ./synth
set top top_sim
set sim_top top_tb
set board  $::env(BOARD)
set board_name  $::env(BOARD_NAME)
set proj_dir ./project
set public_repo_dir $::env(NFPLUS_FOLDER)/hw/lib/
set projects_dir $::env(NFPLUS_FOLDER)/hw/projects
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
puts "Creating QUIC parameter fetching IP (sim)"
#####################################
# set IP paths
#####################################
create_fileset -constrset -quiet constraints
set ip_repos_list [list $public_repo_dir $projects_dir]
set_property ip_repo_paths ${ip_repos_list} [current_fileset]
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
# Output tuser consists of the header protection key and payload key (each 128 bits), and the IV (12 bytes, 96 bits).
set_property CONFIG.C_S_AXIS_TUSER_WIDTH 352 [get_ips axis_sim_record_ip0]
reset_target all [get_ips axis_sim_record_ip0]
generate_target all [get_ips axis_sim_record_ip0]

create_ip -name axi_sim_transactor -vendor NetFPGA -library NetFPGA -module_name axi_sim_transactor_ip
set_property -dict [list CONFIG.STIM_FILE $::env(NF_DESIGN_DIR)/test/reg_stim.axi CONFIG.EXPECT_FILE $::env(NF_DESIGN_DIR)/test/reg_expect.axi CONFIG.LOG_FILE $::env(NF_DESIGN_DIR)/test/reg_stim.log] [get_ips axi_sim_transactor_ip]
reset_target all [get_ips axi_sim_transactor_ip]
generate_target all [get_ips axi_sim_transactor_ip]

create_ip -name barrier -vendor NetFPGA -library NetFPGA -module_name barrier_ip
set_property CONFIG.NUM_PORTS 1 [get_ips barrier_ip]
reset_target all [get_ips barrier_ip]
generate_target all [get_ips barrier_ip]

create_ip -name quic_conntable -vendor NetFPGA -library NetFPGA -module_name quic_conntable_ip
reset_target all [get_ips quic_conntable_ip]
generate_target all [get_ips quic_conntable_ip]


#####################################
# Project Structure & IP Build
#####################################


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
reorder_files -before /home/lf540/NetFPGA-PLUS/hw/quic_common/header_extractor.sv /home/lf540/NetFPGA-PLUS/hw/projects/quic_param_fetch/test/project/quic_param_fetch.srcs/sources_1/ip/quic_conntable_ip/quic_conntable_ip.xci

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
set env(PYTHONPATH) ".:$::env(NFPLUS_FOLDER)/tools/scripts/:$::env(NFPLUS_FOLDER)/tools/scripts/NFTest:$::env(NF_DESIGN_DIR)/test"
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

launch_simulation -simset sim_1 -mode behavioral
run 1000us
