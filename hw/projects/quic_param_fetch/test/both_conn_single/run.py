#!/usr/bin/env python3

#
# Copyright (c) 2026 University of Cambridge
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
#        Laurie Fay.

# Simple test for the parameter fetch with only a single connection.
# Additionally verifies that packets not matching that connection do not
# receive its parameters.

import logging
logging.getLogger("scapy.runtime").setLevel(logging.ERROR)

from param_fetch_testlib import *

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
SRC_PORT=8080
DST_PORT=4040
DCID="ABCDEFGH"

pkts_expected = []
pkts_sent = []

print("Sending connection parameters")

key = 0x01010101
iv = 0x02020202
hp_key = 0x03030303

set_paramfetch_memoffset(0x0)
generate_params_write(
    src_ip=SRC_IP,
    src_port=SRC_PORT,
    dst_ip=DST_IP,
    dst_port=DST_PORT,
    dcid=bytes(DCID, "utf-8"),
    quic_key=key,
    quic_iv=iv,
    quic_hp_key=hp_key
)
nftest_barrier()

print("Sending now: ")
for index, length in enumerate((18, 21, 22, 23, 86, 87, 512, 1458)):
    packet_no = index
    payload = Raw(bytes((offset + index) % 256 for offset in range(length)))
    simulate_nomatch = (index % 2) == 0

    pkt = (Ether(src=SA, dst=DA)
           / IP(src=SRC_IP, dst=DST_IP, ttl=TTL, id=index)
           / UDP(sport=SRC_PORT, dport=DST_PORT+1 if simulate_nomatch else DST_PORT)
           / QUIC_1RTT(DstConnID=DCID, PacketNumber=packet_no)
           / payload)
    pkt.time = ((1*(1e-8)) + (1e-6))
    pkts_sent.append(pkt)

    expected = payload.copy()
    # Ensure the expected crypto parameters are retrieved, noting that the IV
    # is generated from an XOR of the stored IV and the packet number.
    if simulate_nomatch:
        expected.tuser = format_tuser_nomatch()
    else:
        expected.tuser = format_tuser(key, iv ^ packet_no, hp_key)

    expected.tuser_preserve = True
    pkts_expected.append(expected)

nftest_send_single(pkts_sent)
nftest_expect_single(pkts_expected)

nftest_barrier()
nftest_finish([])
