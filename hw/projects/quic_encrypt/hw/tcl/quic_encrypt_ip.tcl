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
set top quic_encrypt
set proj_dir ./synth
set proj_dir ./project
set public_repo_dir $::env(NFPLUS_FOLDER)/hw/lib/
set repo_dir ./ip_repo

set device          $::env(DEVICE)
set ip_name 		{quic_encrypt}
set lib_name 		{NetFPGA}
set vendor_name 	{NetFPGA}
set ip_display_name 	{quic_encrypt}
set ip_description 	{QUIC encryption pipeline scaffold (pass-through)}
set vendor_display_name {NetFPGA}
set vendor_company_url 	{http://www.netfpga.org}
set ip_version 		{1.0}

set test_name [lindex $argv 0]
#####################################
# Project Settings
#####################################
create_project -name ${ip_name} -force -dir "./${proj_dir}" -part ${device}
# Enable FIFO and reset-synchronizer macros for synthesis and IP packaging.
set_property XPM_LIBRARIES {XPM_FIFO XPM_CDC} [current_project]
set_property source_mgmt_mode DisplayOnly [current_project]
set_property top ${top} [current_fileset]
puts "Creating QUIC encryption setting IP"
#####################################
# set IP paths
#####################################
create_fileset -constrset -quiet constraints
set ip_repos_list [list $public_repo_dir]
set_property ip_repo_paths ${ip_repos_list} [current_fileset]
#####################################
# Design Parameters on NF_DATAPATH
#####################################
set datapath_width_bit    512
set datapath_width_byte   [expr {${datapath_width_bit}/8}]
update_ip_catalog

create_ip -name axis_register_slice -vendor xilinx.com -library ip -version 1.1 -module_name axis_register_slice_1

set_property CONFIG.HAS_TKEEP 1 [get_ips axis_register_slice_1]
set_property CONFIG.HAS_TLAST 1 [get_ips axis_register_slice_1]
set_property CONFIG.REG_CONFIG 8 [get_ips axis_register_slice_1]
set_property CONFIG.TDATA_NUM_BYTES ${datapath_width_byte} [get_ips axis_register_slice_1]
set_property CONFIG.TUSER_WIDTH 512 [get_ips axis_register_slice_1]

create_ip -name axis_register_slice -vendor xilinx.com -library ip -version 1.1 -module_name axis_register_slice_2

set_property CONFIG.HAS_TKEEP 1 [get_ips axis_register_slice_2]
set_property CONFIG.HAS_TLAST 1 [get_ips axis_register_slice_2]
set_property CONFIG.REG_CONFIG 8 [get_ips axis_register_slice_2]
set_property CONFIG.TDATA_NUM_BYTES ${datapath_width_byte} [get_ips axis_register_slice_2]
set_property CONFIG.TUSER_WIDTH 128 [get_ips axis_register_slice_2]

# Clock converters used by the quic_encrypt wrapper.
foreach {clock_converter_name clock_converter_ratio clock_converter_tuser_width} {
    axis_clock_converter_high_to_low 2:1 1024
    axis_clock_converter_low_to_high 1:2 512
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
    ${aes_gcm_src}/gen_rtl/aes_round.vhd \
    ${aes_gcm_src}/gen_rtl/aes_kexp.vhd \
    ${aes_gcm_src}/gen_rtl/aes_ecb.vhd \
    ${aes_gcm_src}/gcm_pkg.vhd \
    ${aes_gcm_src}/aes_icb.vhd \
    ${aes_gcm_src}/gcm_gctr.vhd \
    ${aes_gcm_src}/ghash_gfmul.vhd \
    ${aes_gcm_src}/gcm_ghash.vhd \
    ${aes_gcm_src}/aes_enc_dec_ctrl.vhd \
    ${aes_gcm_src}/aes_gcm.vhd \
    ${aes_gcm_src}/gen_rtl/top_aes_gcm.vhd]

# Reference the existing package so standalone builds have the dependency too.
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
set top_module_file "$hw_dir/hdl/quic_encrypt.sv"
set top_module_name quic_encrypt

foreach rtl_dir [list [file join $hw_dir hdl]] {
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

# The sources span several directories; do not rely on root inference or copy
# shared RTL into this package. Keep component.xml in this project's hw folder.
ipx::package_project -root_dir [file normalize .] -set_current true
set_property xpm_libraries {XPM_FIFO XPM_CDC} [ipx::current_core]

set_property name 			${ip_name} [ipx::current_core]
set_property library 			${lib_name} [ipx::current_core]
set_property vendor_display_name 	${vendor_display_name} [ipx::current_core]
set_property company_url 		${vendor_company_url} [ipx::current_core]
set_property vendor 			${vendor_name} [ipx::current_core]
set_property supported_families {{virtexuplus} {Production} {virtexuplushbm} {Production}} [ipx::current_core]
set_property taxonomy 			{{/NetFPGA/Generic}} [ipx::current_core]
set_property version 			${ip_version} [ipx::current_core]
set_property display_name 		${ip_display_name} [ipx::current_core]
set_property description 		${ip_description} [ipx::current_core]

# Auto Generate Parameters
ipx::remove_all_hdl_parameter [ipx::current_core]
ipx::add_model_parameters_from_hdl [ipx::current_core] -top_level_hdl_file $top_module_file -top_module_name $top_module_name
ipx::infer_user_parameters [ipx::current_core]

# Write IP Core xml to File system
ipx::check_integrity [ipx::current_core]
write_peripheral [ipx::current_core]

# Generate GUI Configuration Files
ipx::create_xgui_files [ipx::current_core]
ipx::update_checksums [ipx::current_core]
ipx::save_core [ipx::current_core]

close_project
exit
