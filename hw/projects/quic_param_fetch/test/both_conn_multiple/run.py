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


# More sophisticated test for the parameter fetch with a larger number of connections.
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
# Connection i has source port SRC_PORT_START+i
SRC_PORT_START=8080
DST_PORT=4040
DCID="ABCDEFGH"
NUM_CONNECTIONS=512

pkts_expected = []
pkts_sent = []
set_paramfetch_memoffset(0x0)

print("Sending connection parameters")

# Connection i has key key_start + i, IV iv_start + i, etc...
key_start = 0x11111111_11111111_11111111_11111111
iv_start = 0x22222222_22222222_22222222
hp_key_start = 0x33333333_33333333_33333333_33333333

# Generate simulated AXI traffic to add each connection, and a simulated packet
# from that connection.
for i in range(1,NUM_CONNECTIONS):
    SRC_PORT = SRC_PORT_START+i
    key = key_start + i
    iv = iv_start + i
    hp_key = hp_key_start + i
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

    packet_no = 0
    # Test a range of arbitrary lengths up to ~1000, although it's unlikely packet
    # length would be a failure point in this IP, it doesn't touch payload, so don't need
    # perfect coverage of this.
    length = i * 2 + 64
    payload = Raw(bytes((offset + i) % 256 for offset in range(length)))

    pkt = (Ether(src=SA, dst=DA)
            / IP(src=SRC_IP, dst=DST_IP, ttl=TTL, id=i)
            / UDP(sport=SRC_PORT, dport=DST_PORT)
            / QUIC_1RTT(DstConnID=DCID, PacketNumber=packet_no)
            / payload)
    pkt.time = ((1*(1e-8)) + (1e-6))
    pkts_sent.append(pkt)

    expected = payload.copy()
    expected.tuser = format_tuser(key, iv ^ packet_no, hp_key)

    expected.tuser_preserve = True
    pkts_expected.append(expected)

# Ensure all connection parameters have been added via AXI-Lite
nftest_barrier()

# ...before sending packets using those parameters.
nftest_send_single(pkts_sent)
nftest_expect_single(pkts_expected)

nftest_barrier()
nftest_finish([])