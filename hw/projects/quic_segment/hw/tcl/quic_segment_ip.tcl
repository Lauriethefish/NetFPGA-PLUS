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

# Package the standalone pass-through scaffold as NetFPGA:NetFPGA:quic_segment.
set device $::env(DEVICE)
set top quic_segment_top
set proj_dir ./project
set top_module_file [file normalize ./hdl/quic_segment_top.v]

set device          $::env(DEVICE)
set ip_name 		{quic_segment}
set lib_name 		{NetFPGA}
set vendor_name 	{NetFPGA}
set ip_display_name 	{quic_segment}
set ip_description 	{QUIC segmentation (STREAM frame splitting)}
set vendor_display_name {NetFPGA}
set vendor_company_url 	{http://www.netfpga.org}
set ip_version 		{1.0}

#####################################
# Design Parameters on NF_DATAPATH
#####################################
set datapath_width_bit    512
set datapath_width_byte   [expr {${datapath_width_bit}/8}]

create_project -name ${top} -force -dir ${proj_dir} -part ${device}
set_property source_mgmt_mode DisplayOnly [current_project]
set_property top ${top} [current_fileset]

create_ip -name axis_register_slice -vendor xilinx.com -library ip -version 1.1 -module_name axis_register_slice_wide

set_property CONFIG.HAS_TKEEP 1 [get_ips axis_register_slice_wide]
set_property CONFIG.HAS_TLAST 1 [get_ips axis_register_slice_wide]
set_property CONFIG.REG_CONFIG 8 [get_ips axis_register_slice_wide]
set_property CONFIG.TDATA_NUM_BYTES ${datapath_width_byte} [get_ips axis_register_slice_wide]
set_property CONFIG.TUSER_WIDTH 653 [get_ips axis_register_slice_wide]

read_verilog -sv "$::env(NFPLUS_FOLDER)/hw/quic_common/varint_pack.sv"
read_verilog -sv "$::env(NFPLUS_FOLDER)/hw/quic_common/varint_parse.sv"

set hw_dir [file normalize [file join [file dirname [info script]] ..]]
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

ipx::package_project -root_dir [file normalize .] -set_current true
set core [ipx::current_core]
set_property name ${ip_name} ${core}
set_property library NetFPGA ${core}
set_property vendor NetFPGA ${core}
set_property vendor_display_name NetFPGA ${core}
set_property company_url http://www.netfpga.org ${core}
set_property supported_families {{virtexuplus} {Production} {virtexuplushbm} {Production}} ${core}
set_property taxonomy {{/NetFPGA/Generic}} ${core}
set_property version 1.0 ${core}
set_property display_name ${top} ${core}
set_property description {QUIC segmentation scaffold (pass-through)} ${core}

ipx::remove_all_hdl_parameter ${core}
ipx::add_model_parameters_from_hdl ${core} -top_level_hdl_file ${top_module_file} -top_module_name ${top}
ipx::infer_user_parameters ${core}
ipx::check_integrity ${core}
write_peripheral ${core}
ipx::create_xgui_files ${core}
ipx::update_checksums ${core}
ipx::save_core ${core}
close_project
exit
