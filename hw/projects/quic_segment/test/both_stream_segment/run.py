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
from NFTest.QuicCryptoLib import *
from scapy.layers.all import Ether, IP, UDP, Raw
from scapy.layers.quic import *
from scapy.all import *
from cryptography.hazmat.primitives.ciphers.aead import AESGCM

import random

# Only simulation is supported here. This standalone IP must be integrated
# into the QUIC pipeline before it can be tested on hardware.
if isHW():
    raise SystemExit("quic_encrypt is a standalone simulation/IP project")

nftest_init(sim_loop = [], hw_config = [])

nftest_start()

pkts_expected = []
pkts_sent = []
mtu = 1500
jumbo_mtu = 65535

# Segments the payload in a way that should match what the SystemVerilog module
# does.
def segment_payload_to_mtu(payload, headers, pkts_expected):
    pass

random.seed(0)
current_length = 1
while True:
    # Compute random length first, as otherwise if we generate random streamids/
    # offsets across the whole range, most of them will be encoded as 8 bytes
    # long.

    packet_number_length = random.randint(1, 4)
    max_packet_number = 2**(8*packet_number_length) - 1
    packet_number = random.randint(1, max_packet_number)

    streamid_length = 1 << random.randint(0, 3)
    offset_length = 1 << random.randint(0, 3)
    streamid = random.randint(0, 2**(streamid_length*8-2)-1)

    # TODO will assume each starts at 0 for now.
    offset = 0
    type = (packet_number % 8) + 0x08

    pkt = Ether(src=SA, dst=DA)/IP(src=SRC_IP, dst=DST_IP, ttl=TTL, id=1)/UDP(sport=8080, dport=4040)
    pkt = pkt/QUIC_1RTT(DstConnID="ABCDEFGH", PacketNumber=packet_number)
    pkt = pkt/QUIC_STREAM(StreamID=streamid, Offset=offset, Length=current_length, Type=type)

    pkt = pkt/Raw([packet_number % 256] * current_length)
    pkt.time = ((1*(1e-8)) + (1e-6))

    if len(bytes(pkt)) == jumbo_mtu:
        break
    print(f"Packet number: {packet_number}, type: {type:02x}, length: {current_length:04x}, streamID: {streamid:08x}, offset: {offset:08x}")
    print(f"Total len: {len(bytes(pkt))}")

    pkts_sent.append(pkt)

    #to_expect = pkt.copy()
    #to_expect[UDP].chksum = 0
    #to_expect[IP].chksum = 0
    #pkts_expected.append(to_expect)
    current_length += 1

#pkts_sent = pkts_sent[0:7]
#pkts_expected = pkts_expected[0:7]


nftest_send_single(pkts_sent)
nftest_expect_single(pkts_expected)

nftest_barrier()