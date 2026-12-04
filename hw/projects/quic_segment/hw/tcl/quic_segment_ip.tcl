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
set top quic_segment
set proj_dir ./project
set top_module_file [file normalize ./hdl/quic_segment.sv]

create_project -name ${top} -force -dir ${proj_dir} -part ${device}
set_property source_mgmt_mode DisplayOnly [current_project]
set_property top ${top} [current_fileset]
read_verilog -sv "$::env(NFPLUS_FOLDER)/hw/lib/common/hdl/inter_structs.sv"
read_verilog -sv ./hdl/header_extractor.sv
read_verilog -sv ${top_module_file}
update_compile_order -fileset sources_1

ipx::package_project -root_dir [file normalize .] -set_current true
set core [ipx::current_core]
set_property name ${top} ${core}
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
