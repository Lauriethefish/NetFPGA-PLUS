#!/usr/bin/env python3

#
# Copyright (c) 2015 University of Cambridge
# Copyright (c) 2015 Neelakandan Manihatty Bojan, Georgina Kalogeridou
# All rights reserved.
#
# This software was developed by Stanford University and the University of Cambridge Computer Laboratory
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
# Author:
#        Modified by Neelakandan Manihatty Bojan, Georgina Kalogeridou

import logging
logging.getLogger("scapy.runtime").setLevel(logging.ERROR)

from NFTest import *
from scapy.layers.all import Ether, IP, UDP, Raw

# Only simulation is supported here. This standalone IP must be integrated
# into the QUIC pipeline before it can be tested on hardware.
if isHW():
    raise SystemExit("quic_segment is a standalone simulation/IP project")

nftest_init(sim_loop = [], hw_config = [])
nftest_set_sim_parameters(CORE_PERIOD=2.9)

nftest_start()

# set parameters
SA = "aa:bb:cc:dd:ee:ff"
DA = "00:ca:fe:00:00:00"
TTL = 64
DST_IP = "192.168.1.1"
SRC_IP = "192.168.0.1"

pkts_expected = []
pkts_sent = []

print("Sending now: ")
# Exercise single beats, exact beat boundaries and multi-beat packets.
# Ethernet/IP/UDP headers occupy 42 bytes.
for index, length in enumerate((18, 21, 22, 23, 86, 87, 512, 1458)):
    pkt = (Ether(src=SA, dst=DA)
           / IP(src=SRC_IP, dst=DST_IP, ttl=TTL, id=index)
           / UDP(sport=8080, dport=4040)
           / Raw(bytes((offset + index) % 256 for offset in range(length))))
    pkt.time = index * 0.00001
    pkts_sent.append(pkt)
    # The blank segmentation scaffold forwards each packet unchanged.
    pkts_expected.append(pkt.copy())

nftest_send_single(pkts_sent)
nftest_expect_single(pkts_expected)

nftest_barrier()
nftest_finish([])
