#
# Copyright (c) 2021 University of Cambridge
# All rights reserved.
#
# This software was developed by the University of Cambridge Computer
# Laboratory under EPSRC EARL Project EP/P025374/1 alongside support
# from Xilinx Inc.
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

#### Change design settings here #######
set design $::env(NF_PROJECT_NAME) 
set top top_sim
set sim_top top_tb
set device $::env(DEVICE)
set board  $::env(BOARD)
set board_name  $::env(BOARD_NAME)

set proj_dir ./project
set public_repo_dir $::env(NFPLUS_FOLDER)/hw/lib/
set projects_dir $::env(NFPLUS_FOLDER)/hw/projects
set project_constraints ./constraints/${board_name}_switch.xdc

set test_name [lindex $argv 0] 
source $::env(NF_DESIGN_DIR)/hw/tcl/$::env(NF_PROJECT_NAME)_defines.tcl

set_param general.maxThreads 8
#####################################
# Design Parameters on NF_DATAPATHs
#####################################
set datapath_width_bit    512
set datapath_width_byte   [expr {${datapath_width_bit}/8}]
#####################################
# Project Settings
#####################################
create_project -name ${design} -force -dir "./${proj_dir}" -part ${device}
set_property board_part ${board} [current_project]
set_property source_mgmt_mode DisplayOnly [current_project]
set_property top ${top} [current_fileset]
puts "Creating User Datapath reference project"
#####################################
# set IP paths
#####################################
create_fileset -constrset -quiet constraints
set ip_repos_list [list $public_repo_dir $projects_dir]
set_property ip_repo_paths ${ip_repos_list} [current_fileset]
 
#####################################
# Project 
#####################################
update_ip_catalog -verbose
# Checksum calculator
create_ip -name udp_checksum_calculator -vendor NetFPGA -library NetFPGA -module_name udp_checksum_setter_ip
set_property generate_synth_checkpoint false [get_files udp_checksum_setter_ip.xci]
reset_target all [get_ips udp_checksum_setter_ip]
generate_target all [get_ips udp_checksum_setter_ip]

# QUIC encryption
create_ip -name quic_encrypt -vendor NetFPGA -library NetFPGA -module_name quic_encrypt_ip
set_property generate_synth_checkpoint false [get_files quic_encrypt_ip.xci]
reset_target all [get_ips quic_encrypt_ip]
generate_target all [get_ips quic_encrypt_ip]

# QUIC segmentation
create_ip -name quic_segment -vendor NetFPGA -library NetFPGA -module_name quic_segment_ip
set_property generate_synth_checkpoint false [get_files quic_segment_ip.xci]
reset_target all [get_ips quic_segment_ip]
generate_target all [get_ips quic_segment_ip]

# QUIC crypto parameter fetching
create_ip -name quic_conntable -vendor NetFPGA -library NetFPGA -module_name quic_conntable_ip
set_property generate_synth_checkpoint false [get_files quic_conntable_ip.xci]
reset_target all [get_ips quic_conntable_ip]
generate_target all [get_ips quic_conntable_ip]


# QUIC header protection
create_ip -name quic_header_protect -vendor NetFPGA -library NetFPGA -module_name quic_header_protect_ip
set_property generate_synth_checkpoint false [get_files quic_header_protect_ip.xci]
reset_target all [get_ips quic_header_protect_ip]
generate_target all [get_ips quic_header_protect_ip]

create_ip -name nf_mac_attachment -vendor NetFPGA -library NetFPGA -module_name nf_mac_attachment_ip
set_property CONFIG.C_M_AXIS_DATA_WIDTH ${datapath_width_bit} [get_ips nf_mac_attachment_ip]
set_property CONFIG.C_S_AXIS_DATA_WIDTH ${datapath_width_bit} [get_ips nf_mac_attachment_ip]
set_property CONFIG.C_MAX_PKT_SIZE 1500 [get_ips nf_mac_attachment_ip]
set_property generate_synth_checkpoint false [get_files nf_mac_attachment_ip.xci]
set_property CONFIG.C_ENABLE_MAC_TREADY 0 [get_ips nf_mac_attachment_ip]
reset_target all [get_ips nf_mac_attachment_ip]
generate_target all [get_ips nf_mac_attachment_ip]

create_ip -name nf_mac_attachment -vendor NetFPGA -library NetFPGA -module_name nf_mac_attachment_dma_ip
set_property CONFIG.C_M_AXIS_DATA_WIDTH ${datapath_width_bit} [get_ips nf_mac_attachment_dma_ip]
set_property CONFIG.C_S_AXIS_DATA_WIDTH ${datapath_width_bit} [get_ips nf_mac_attachment_dma_ip]
set_property CONFIG.C_ENABLE_MAC_TREADY 1 [get_ips nf_mac_attachment_dma_ip]
set_property CONFIG.C_MAX_PKT_SIZE 65536 [get_ips nf_mac_attachment_dma_ip]
set_property CONFIG.C_DEFAULT_VALUE_ENABLE 0 [get_ips nf_mac_attachment_dma_ip]
set_property generate_synth_checkpoint false [get_files nf_mac_attachment_dma_ip.xci]
reset_target all [get_ips nf_mac_attachment_dma_ip]
generate_target all [get_ips nf_mac_attachment_dma_ip]

create_ip -name barrier -vendor NetFPGA -library NetFPGA -module_name barrier_ip
set_property CONFIG.NUM_PORTS 4 [get_ips barrier_ip]
reset_target all [get_ips barrier_ip]
generate_target all [get_ips barrier_ip]

create_ip -name axis_sim_record -vendor NetFPGA -library NetFPGA -module_name axis_sim_record_ip0
set_property -dict [list CONFIG.OUTPUT_FILE $::env(NF_DESIGN_DIR)/test/nf_interface_0_log.axi] [get_ips axis_sim_record_ip0]
reset_target all [get_ips axis_sim_record_ip0]
generate_target all [get_ips axis_sim_record_ip0]

create_ip -name axis_sim_record -vendor NetFPGA -library NetFPGA -module_name axis_sim_record_ip1
set_property -dict [list CONFIG.OUTPUT_FILE $::env(NF_DESIGN_DIR)/test/nf_interface_1_log.axi] [get_ips axis_sim_record_ip1]
reset_target all [get_ips axis_sim_record_ip1]
generate_target all [get_ips axis_sim_record_ip1]

create_ip -name axis_sim_record -vendor NetFPGA -library NetFPGA -module_name axis_sim_record_ip2
set_property -dict [list CONFIG.OUTPUT_FILE $::env(NF_DESIGN_DIR)/test/dma_0_log.axi] [get_ips axis_sim_record_ip2]
reset_target all [get_ips axis_sim_record_ip2]
generate_target all [get_ips axis_sim_record_ip2]

create_ip -name axis_sim_record -vendor NetFPGA -library NetFPGA -module_name axis_sim_record_ip3
set_property -dict [list CONFIG.OUTPUT_FILE $::env(NF_DESIGN_DIR)/test/dma_1_log.axi] [get_ips axis_sim_record_ip3]
reset_target all [get_ips axis_sim_record_ip3]
generate_target all [get_ips axis_sim_record_ip3]


create_ip -name axis_sim_stim -vendor NetFPGA -library NetFPGA -module_name axis_sim_stim_ip0
set_property -dict [list CONFIG.input_file $::env(NF_DESIGN_DIR)/test/nf_interface_0_stim.axi] [get_ips axis_sim_stim_ip0]
generate_target all [get_ips axis_sim_stim_ip0]

create_ip -name axis_sim_stim -vendor NetFPGA -library NetFPGA -module_name axis_sim_stim_ip1
set_property -dict [list CONFIG.input_file $::env(NF_DESIGN_DIR)/test/nf_interface_1_stim.axi] [get_ips axis_sim_stim_ip1]
generate_target all [get_ips axis_sim_stim_ip1]

create_ip -name axis_sim_stim -vendor NetFPGA -library NetFPGA -module_name axis_sim_stim_ip2
set_property -dict [list CONFIG.input_file $::env(NF_DESIGN_DIR)/test/dma_0_stim.axi] [get_ips axis_sim_stim_ip2]
generate_target all [get_ips axis_sim_stim_ip2]

create_ip -name axis_sim_stim -vendor NetFPGA -library NetFPGA -module_name axis_sim_stim_ip3
set_property -dict [list CONFIG.input_file $::env(NF_DESIGN_DIR)/test/dma_1_stim.axi] [get_ips axis_sim_stim_ip3]
generate_target all [get_ips axis_sim_stim_ip3]

create_ip -name axi_sim_transactor -vendor NetFPGA -library NetFPGA -module_name axi_sim_transactor_ip
set_property -dict [list CONFIG.STIM_FILE $::env(NF_DESIGN_DIR)/test/reg_stim.axi CONFIG.EXPECT_FILE $::env(NF_DESIGN_DIR)/test/reg_expect.axi CONFIG.LOG_FILE $::env(NF_DESIGN_DIR)/test/reg_stim.log] [get_ips axi_sim_transactor_ip]
reset_target all [get_ips axi_sim_transactor_ip]
generate_target all [get_ips axi_sim_transactor_ip]

# TODO: The tuser widths here are hardcoded

# AXI register slice configured for SLR crossings (although this is the sim build so timing doesn't matter.)
create_ip -name axis_register_slice -vendor xilinx.com -library ip -version 1.1 -module_name axis_register_slice_narrow

set_property CONFIG.HAS_TKEEP 1 [get_ips axis_register_slice_narrow]
set_property CONFIG.HAS_TLAST 1 [get_ips axis_register_slice_narrow]
set_property CONFIG.REG_CONFIG 12 [get_ips axis_register_slice_narrow]
set_property CONFIG.TDATA_NUM_BYTES ${datapath_width_byte} [get_ips axis_register_slice_narrow]
set_property CONFIG.TUSER_WIDTH 128 [get_ips axis_register_slice_narrow]

# AXI register slice configured with standard double-register (skid buffer)
# and 512-bit tuser (in order to fit sideband headers).
create_ip -name axis_register_slice -vendor xilinx.com -library ip -version 1.1 -module_name axis_register_slice_wide

set_property CONFIG.HAS_TKEEP 1 [get_ips axis_register_slice_wide]
set_property CONFIG.HAS_TLAST 1 [get_ips axis_register_slice_wide]
set_property CONFIG.REG_CONFIG 8 [get_ips axis_register_slice_wide]
set_property CONFIG.TDATA_NUM_BYTES ${datapath_width_byte} [get_ips axis_register_slice_wide]
set_property CONFIG.TUSER_WIDTH 512 [get_ips axis_register_slice_wide]

# AXI register slice configured to fit combination of packet headers and
# header protection key after encryption.
create_ip -name axis_register_slice -vendor xilinx.com -library ip -version 1.1 -module_name axis_register_slice_post_encry

set_property CONFIG.HAS_TKEEP 1 [get_ips axis_register_slice_post_encry]
set_property CONFIG.HAS_TLAST 1 [get_ips axis_register_slice_post_encry]
set_property CONFIG.REG_CONFIG 8 [get_ips axis_register_slice_post_encry]
set_property CONFIG.TDATA_NUM_BYTES ${datapath_width_byte} [get_ips axis_register_slice_post_encry]
set_property CONFIG.TUSER_WIDTH 575 [get_ips axis_register_slice_post_encry]

# Simulation only crossbar which connects the two datapaths and the
# MAC attachments.
# Mimicks the memory map of the open-nic-shell
create_ip -name axi_crossbar -vendor xilinx.com -library ip -module_name axi_crossbar_sim
set_property -dict [list \
CONFIG.NUM_MI {6}                            \
CONFIG.PROTOCOL {AXI4LITE}                   \
CONFIG.CONNECTIVITY_MODE {SASD}              \
CONFIG.R_REGISTER {1}                        \
CONFIG.S00_WRITE_ACCEPTANCE {1}              \
CONFIG.S01_WRITE_ACCEPTANCE {1}              \
CONFIG.S02_WRITE_ACCEPTANCE {1}              \
CONFIG.S03_WRITE_ACCEPTANCE {1}              \
CONFIG.S04_WRITE_ACCEPTANCE {1}              \
CONFIG.S05_WRITE_ACCEPTANCE {1}              \
CONFIG.S06_WRITE_ACCEPTANCE {1}              \
CONFIG.S07_WRITE_ACCEPTANCE {1}              \
CONFIG.S08_WRITE_ACCEPTANCE {1}              \
CONFIG.S09_WRITE_ACCEPTANCE {1}              \
CONFIG.S10_WRITE_ACCEPTANCE {1}              \
CONFIG.S11_WRITE_ACCEPTANCE {1}              \
CONFIG.S12_WRITE_ACCEPTANCE {1}              \
CONFIG.S13_WRITE_ACCEPTANCE {1}              \
CONFIG.S14_WRITE_ACCEPTANCE {1}              \
CONFIG.S15_WRITE_ACCEPTANCE {1}              \
CONFIG.S00_READ_ACCEPTANCE {1}               \
CONFIG.S01_READ_ACCEPTANCE {1}               \
CONFIG.S02_READ_ACCEPTANCE {1}               \
CONFIG.S03_READ_ACCEPTANCE {1}               \
CONFIG.S04_READ_ACCEPTANCE {1}               \
CONFIG.S05_READ_ACCEPTANCE {1}               \
CONFIG.S06_READ_ACCEPTANCE {1}               \
CONFIG.S07_READ_ACCEPTANCE {1}               \
CONFIG.S08_READ_ACCEPTANCE {1}               \
CONFIG.S09_READ_ACCEPTANCE {1}               \
CONFIG.S10_READ_ACCEPTANCE {1}               \
CONFIG.S11_READ_ACCEPTANCE {1}               \
CONFIG.S12_READ_ACCEPTANCE {1}               \
CONFIG.S13_READ_ACCEPTANCE {1}               \
CONFIG.S14_READ_ACCEPTANCE {1}               \
CONFIG.S15_READ_ACCEPTANCE {1}               \
CONFIG.M00_WRITE_ISSUING {1}                 \
CONFIG.M01_WRITE_ISSUING {1}                 \
CONFIG.M02_WRITE_ISSUING {1}                 \
CONFIG.M03_WRITE_ISSUING {1}                 \
CONFIG.M04_WRITE_ISSUING {1}                 \
CONFIG.M05_WRITE_ISSUING {1}                 \
CONFIG.M06_WRITE_ISSUING {1}                 \
CONFIG.M07_WRITE_ISSUING {1}                 \
CONFIG.M08_WRITE_ISSUING {1}                 \
CONFIG.M09_WRITE_ISSUING {1}                 \
CONFIG.M10_WRITE_ISSUING {1}                 \
CONFIG.M11_WRITE_ISSUING {1}                 \
CONFIG.M12_WRITE_ISSUING {1}                 \
CONFIG.M13_WRITE_ISSUING {1}                 \
CONFIG.M14_WRITE_ISSUING {1}                 \
CONFIG.M15_WRITE_ISSUING {1}                 \
CONFIG.M00_READ_ISSUING {1}                  \
CONFIG.M01_READ_ISSUING {1}                  \
CONFIG.M02_READ_ISSUING {1}                  \
CONFIG.M03_READ_ISSUING {1}                  \
CONFIG.M04_READ_ISSUING {1}                  \
CONFIG.M05_READ_ISSUING {1}                  \
CONFIG.M06_READ_ISSUING {1}                  \
CONFIG.M07_READ_ISSUING {1}                  \
CONFIG.M08_READ_ISSUING {1}                  \
CONFIG.M09_READ_ISSUING {1}                  \
CONFIG.M10_READ_ISSUING {1}                  \
CONFIG.M11_READ_ISSUING {1}                  \
CONFIG.M12_READ_ISSUING {1}                  \
CONFIG.M13_READ_ISSUING {1}                  \
CONFIG.M14_READ_ISSUING {1}                  \
CONFIG.M15_READ_ISSUING {1}                  \
CONFIG.S00_SINGLE_THREAD {1}                 \
CONFIG.M00_A00_ADDR_WIDTH {16}               \
CONFIG.M01_A00_ADDR_WIDTH {16}               \
CONFIG.M02_A00_ADDR_WIDTH {16}               \
CONFIG.M03_A00_ADDR_WIDTH {16}               \
CONFIG.M04_A00_ADDR_WIDTH {16}               \
CONFIG.M05_A00_ADDR_WIDTH {16}               \
CONFIG.M00_A00_BASE_ADDR {0x0000000000200000}\
CONFIG.M01_A00_BASE_ADDR {0x0000000000210000}\
CONFIG.M02_A00_BASE_ADDR {0x0000000000130000}\
CONFIG.M03_A00_BASE_ADDR {0x0000000000140000}\
CONFIG.M04_A00_BASE_ADDR {0x0000000000100000}\
CONFIG.M05_A00_BASE_ADDR {0x0000000000110000}] [get_ips axi_crossbar_sim]
set_property generate_synth_checkpoint false [get_files axi_crossbar_sim.xci]
reset_target all [get_ips axi_crossbar_sim]
generate_target all [get_ips axi_crossbar_sim]

# Crossbar used within the datapath to connect the debug registers with
# the connection parameters IP.
create_ip -name axi_crossbar -vendor xilinx.com -library ip -module_name axi_crossbar_dp
set_property -dict [list \
CONFIG.NUM_MI {3}                            \
CONFIG.PROTOCOL {AXI4LITE}                   \
CONFIG.CONNECTIVITY_MODE {SASD}              \
CONFIG.R_REGISTER {1}                        \
CONFIG.S00_WRITE_ACCEPTANCE {1}              \
CONFIG.S01_WRITE_ACCEPTANCE {1}              \
CONFIG.S02_WRITE_ACCEPTANCE {1}              \
CONFIG.S03_WRITE_ACCEPTANCE {1}              \
CONFIG.S04_WRITE_ACCEPTANCE {1}              \
CONFIG.S05_WRITE_ACCEPTANCE {1}              \
CONFIG.S06_WRITE_ACCEPTANCE {1}              \
CONFIG.S07_WRITE_ACCEPTANCE {1}              \
CONFIG.S08_WRITE_ACCEPTANCE {1}              \
CONFIG.S09_WRITE_ACCEPTANCE {1}              \
CONFIG.S10_WRITE_ACCEPTANCE {1}              \
CONFIG.S11_WRITE_ACCEPTANCE {1}              \
CONFIG.S12_WRITE_ACCEPTANCE {1}              \
CONFIG.S13_WRITE_ACCEPTANCE {1}              \
CONFIG.S14_WRITE_ACCEPTANCE {1}              \
CONFIG.S15_WRITE_ACCEPTANCE {1}              \
CONFIG.S00_READ_ACCEPTANCE {1}               \
CONFIG.S01_READ_ACCEPTANCE {1}               \
CONFIG.S02_READ_ACCEPTANCE {1}               \
CONFIG.S03_READ_ACCEPTANCE {1}               \
CONFIG.S04_READ_ACCEPTANCE {1}               \
CONFIG.S05_READ_ACCEPTANCE {1}               \
CONFIG.S06_READ_ACCEPTANCE {1}               \
CONFIG.S07_READ_ACCEPTANCE {1}               \
CONFIG.S08_READ_ACCEPTANCE {1}               \
CONFIG.S09_READ_ACCEPTANCE {1}               \
CONFIG.S10_READ_ACCEPTANCE {1}               \
CONFIG.S11_READ_ACCEPTANCE {1}               \
CONFIG.S12_READ_ACCEPTANCE {1}               \
CONFIG.S13_READ_ACCEPTANCE {1}               \
CONFIG.S14_READ_ACCEPTANCE {1}               \
CONFIG.S15_READ_ACCEPTANCE {1}               \
CONFIG.M00_WRITE_ISSUING {1}                 \
CONFIG.M01_WRITE_ISSUING {1}                 \
CONFIG.M02_WRITE_ISSUING {1}                 \
CONFIG.M03_WRITE_ISSUING {1}                 \
CONFIG.M04_WRITE_ISSUING {1}                 \
CONFIG.M05_WRITE_ISSUING {1}                 \
CONFIG.M06_WRITE_ISSUING {1}                 \
CONFIG.M07_WRITE_ISSUING {1}                 \
CONFIG.M08_WRITE_ISSUING {1}                 \
CONFIG.M09_WRITE_ISSUING {1}                 \
CONFIG.M10_WRITE_ISSUING {1}                 \
CONFIG.M11_WRITE_ISSUING {1}                 \
CONFIG.M12_WRITE_ISSUING {1}                 \
CONFIG.M13_WRITE_ISSUING {1}                 \
CONFIG.M14_WRITE_ISSUING {1}                 \
CONFIG.M15_WRITE_ISSUING {1}                 \
CONFIG.M00_READ_ISSUING {1}                  \
CONFIG.M01_READ_ISSUING {1}                  \
CONFIG.M02_READ_ISSUING {1}                  \
CONFIG.M03_READ_ISSUING {1}                  \
CONFIG.M04_READ_ISSUING {1}                  \
CONFIG.M05_READ_ISSUING {1}                  \
CONFIG.M06_READ_ISSUING {1}                  \
CONFIG.M07_READ_ISSUING {1}                  \
CONFIG.M08_READ_ISSUING {1}                  \
CONFIG.M09_READ_ISSUING {1}                  \
CONFIG.M10_READ_ISSUING {1}                  \
CONFIG.M11_READ_ISSUING {1}                  \
CONFIG.M12_READ_ISSUING {1}                  \
CONFIG.M13_READ_ISSUING {1}                  \
CONFIG.M14_READ_ISSUING {1}                  \
CONFIG.M15_READ_ISSUING {1}                  \
CONFIG.S00_SINGLE_THREAD {1}                 \
CONFIG.M00_A00_ADDR_WIDTH {12}               \
CONFIG.M01_A00_ADDR_WIDTH {12}               \
CONFIG.M02_A00_ADDR_WIDTH {12}               \
CONFIG.M00_A00_BASE_ADDR {0x0000000000000000}\
CONFIG.M01_A00_BASE_ADDR {0x0000000000001000}\
CONFIG.M02_A00_BASE_ADDR {0x0000000000002000}] [get_ips axi_crossbar_dp]
set_property generate_synth_checkpoint false [get_files axi_crossbar_dp.xci]
reset_target all [get_ips axi_crossbar_dp]
generate_target all [get_ips axi_crossbar_dp]



create_ip -name axis_switch -vendor xilinx.com -library ip -version 1.1 -module_name axis_switch_0
set_property -dict [list \
  CONFIG.HAS_TKEEP {1} \
  CONFIG.HAS_TLAST {1} \
  CONFIG.NUM_SI {1} \
  CONFIG.ROUTING_MODE {0} \
  CONFIG.TDEST_WIDTH {1} \
  CONFIG.TUSER_WIDTH {128} \
] [get_ips axis_switch_0]
set_property CONFIG.TDATA_NUM_BYTES ${datapath_width_byte} [get_ips axis_switch_0]

create_ip -name axis_switch -vendor xilinx.com -library ip -version 1.1 -module_name axis_switch_wide
set_property -dict [list \
  CONFIG.HAS_TKEEP {1} \
  CONFIG.HAS_TLAST {1} \
  CONFIG.NUM_SI {1} \
  CONFIG.ROUTING_MODE {0} \
  CONFIG.TDEST_WIDTH {1} \
  CONFIG.TUSER_WIDTH {447} \
] [get_ips axis_switch_wide]
set_property CONFIG.TDATA_NUM_BYTES ${datapath_width_byte} [get_ips axis_switch_wide]

create_ip -name axis_switch -vendor xilinx.com -library ip -version 1.1 -module_name axis_switch_merge
set_property -dict [list \
  CONFIG.ARB_ON_TLAST {1} \
  CONFIG.HAS_TKEEP {1} \
  CONFIG.HAS_TLAST {1} \
  CONFIG.TUSER_WIDTH {128} \
] [get_ips axis_switch_merge]
set_property CONFIG.TDATA_NUM_BYTES ${datapath_width_byte} [get_ips axis_switch_merge]

create_ip -name axis_switch -vendor xilinx.com -library ip -version 1.1 -module_name axis_switch_merge_wide
set_property -dict [list \
  CONFIG.ARB_ON_TLAST {1} \
  CONFIG.HAS_TKEEP {1} \
  CONFIG.HAS_TLAST {1} \
  CONFIG.TUSER_WIDTH {447} \
] [get_ips axis_switch_merge_wide]
set_property CONFIG.TDATA_NUM_BYTES ${datapath_width_byte} [get_ips axis_switch_merge_wide]

create_ip -name axis_broadcaster -vendor xilinx.com -library ip -version 1.1 -module_name axis_broadcaster_rx_post_encry
set_property -dict [list \
  CONFIG.HAS_TKEEP {1} \
  CONFIG.HAS_TLAST {1} \
  CONFIG.M_TDATA_NUM_BYTES {64} \
  CONFIG.M_TUSER_WIDTH {575} \
  CONFIG.S_TDATA_NUM_BYTES {64} \
  CONFIG.S_TUSER_WIDTH {575} \
] [get_ips axis_broadcaster_rx_post_encry]


puts [get_files]

read_verilog -sv "$::env(NFPLUS_FOLDER)/hw/quic_common/quic_conn_structs.sv"
read_verilog -sv "$::env(NFPLUS_FOLDER)/hw/quic_common/quic_1rtt_header_gen.sv"
read_verilog -sv "$::env(NFPLUS_FOLDER)/hw/quic_common/header_reconstructor.sv"
read_verilog -sv "$::env(NFPLUS_FOLDER)/hw/quic_common/header_extractor.sv"
read_verilog -sv "$::env(NFPLUS_FOLDER)/hw/quic_common/take_start_buf.sv"
read_verilog -sv "$::env(NFPLUS_FOLDER)/hw/quic_common/add_start_buf.sv"
read_verilog -sv "$::env(NFPLUS_FOLDER)/hw/quic_common/ip_header_calc.sv"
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

unset env(PYTHONPATH)
unset env(PYTHONHOME)
set env(PYTHONPATH) ".:$::env(NFPLUS_FOLDER)/tools/scripts/:$::env(NFPLUS_FOLDER)/tools/scripts/NFTest:$::env(NFPLUS_FOLDER)/hw/projects/quic_param_fetch/test:$::env(NFPLUS_FOLDER)/hw/projects/quic_segment/test"
set output [exec $::env(PYTHON_BNRY) $::env(NF_DESIGN_DIR)/test/${test_name}/run.py]
puts $output

launch_simulation -simset sim_1 -mode behavioral
run 300us

