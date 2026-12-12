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

import segment_util
import random

# Only simulation is supported here. This standalone IP must be integrated
# into the QUIC pipeline before it can be tested on hardware.
if isHW():
    raise SystemExit("quic_encrypt is a standalone simulation/IP project")

nftest_init(sim_loop = [], hw_config = [])

nftest_start()

pkts_expected = []
pkts_sent = []

# Packet missing a QUIC header
pkt = Ether(src=SA, dst=DA)/IP(src=SRC_IP, dst=DST_IP, ttl=TTL, id=1)/UDP(sport=8080, dport=4040)
pkt.time = ((1*(1e-8)) + (1e-6))
pkts_sent.append(pkt)

# Packet whose QUIC header isn't long enough
# In this case, it has the byte indicating its length, but nothing else
pkt = pkt.copy()
pkt = pkt/Raw([0b01000000])
pkts_sent.append(pkt)

# Packet missing a byte of its connection ID, so its header won't be long enough.
pkt = Ether(src=SA, dst=DA)/IP(src=SRC_IP, dst=DST_IP, ttl=TTL, id=1)/UDP(sport=8080, dport=4040)
pkt.time = ((1*(1e-8)) + (1e-6))
pkt = pkt/QUIC_1RTT(DstConnID="ABCDEFG", PacketNumber=1)
pkts_sent.append(pkt)

# Packet with valid 1-RTT header but no STREAM header.
pkt = Ether(src=SA, dst=DA)/IP(src=SRC_IP, dst=DST_IP, ttl=TTL, id=1)/UDP(sport=8080, dport=4040)
pkt = pkt/QUIC_1RTT(DstConnID="ABCDEFGH", PacketNumber=1)
pkt.time = ((1*(1e-8)) + (1e-6))
pkts_sent.append(pkt)

# Packet with a valid stream header but no data
pkt_valid_stream = pkt.copy()
pkt_valid_stream = pkt_valid_stream/QUIC_STREAM(StreamID=0x55, Offset=0x02, Length=0x1000, Type=0b1110)
pkts_sent.append(pkt_valid_stream)

# Packet with a valid stream header but not enough data
pkt_valid_stream = pkt.copy()
pkt_valid_stream = pkt_valid_stream/QUIC_STREAM(StreamID=0x55, Offset=0x02, Length=0x1000, Type=0b1110)
pkt_valid_stream = pkt_valid_stream/Raw([0x12] * 0x500)
pkts_sent.append(pkt_valid_stream)

# Packet with a partial stream header
pkt_partial_stream = pkt.copy()
# No complete stream ID
pkt_partial_stream = pkt_partial_stream/Raw([0x08, 0b11000000])
pkts_sent.append(pkt_partial_stream)

# Random junk
random.seed(0)
pkt = Raw(random.randbytes(1024))
pkt.time = ((1*(1e-8)) + (1e-6))
pkts_sent.append(pkt)


# Finally, generate a normal packet to segment
# If this makes it through the pipeline, then it has successfully voided the other, invalid packets.
segment_util.generate_packet_to_segment(0x23, 0x1234, 0, 0x1234, 0x08, pkts_sent, pkts_expected)

nftest_send_single(pkts_sent)
nftest_expect_single(pkts_expected)

nftest_barrier()
nftest_finish([])