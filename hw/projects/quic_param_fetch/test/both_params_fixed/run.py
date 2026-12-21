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
from scapy.layers.quic import *

# Only simulation is supported here. This standalone IP must be integrated
# into the QUIC pipeline before it can be tested on hardware.
if isHW():
    raise SystemExit("quic_param_fetch is a standalone simulation/IP project")

# Include barriers so that we can pause after AXI-Lite transactions, make sure
# that the connection parameters are present, then continue.
nftest_init(sim_loop = [], hw_config = [], barriers_on_single=True)

nftest_start()

# set parameters
SA = "aa:bb:cc:dd:ee:ff"
DA = "00:ca:fe:00:00:00"
TTL = 64
DST_IP = "192.168.1.1"
SRC_IP = "192.168.0.1"

pkts_expected = []
pkts_sent = []

key_size_bits = 128
iv_size_bits = 12*8
# The tuser format used by NFTests is an array of integers, and each integer
# is the tuser for one transfer of the packet.
# Only the first integer is checked when comparing packets (since tuser is ignored
# by the datapath except for the first transfer).
def format_tuser(key, iv, hp_key):
    return [key << (iv_size_bits + key_size_bits) | (iv << key_size_bits) | hp_key]

print("Sending now: ")
for index, length in enumerate((18, 21, 22, 23, 86, 87, 512, 1458)):
    payload = Raw(bytes((offset + index) % 256 for offset in range(length)))
    pkt = (Ether(src=SA, dst=DA)
           / IP(src=SRC_IP, dst=DST_IP, ttl=TTL, id=index)
           / UDP(sport=8080, dport=4040)
           / QUIC_1RTT(DstConnID="ABCDEFGH", PacketNumber=index)
           / payload)
    pkt.time = ((1*(1e-8)) + (1e-6))
    pkts_sent.append(pkt)

    expected = payload.copy()
    expected.tuser = format_tuser(4, 5, 6) # Fixed parameters currently in use
    expected.tuser_preserve = True
    # Until encryption is implemented, expect the same packet back.
    pkts_expected.append(expected)

nftest_send_single(pkts_sent)
nftest_expect_single(pkts_expected)

nftest_barrier()
nftest_finish([])
