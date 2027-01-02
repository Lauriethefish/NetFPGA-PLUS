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
from param_fetch_testlib import *
import sys
import os
from scapy.layers.all import Ether, IP, TCP, UDP
from scapy.all import *
from packet_trailer import *
import segment_util

import random

conn = ('../connections/conn', [])
nftest_init(sim_loop = ['nf0', 'nf1'], hw_config = [conn])


# Set parameters
SA = "aa:bb:cc:dd:ee:ff"
DA = "00:ca:fe:00:00:00"
TTL = 64
DST_IP = "192.168.1.1"
SRC_IP = "192.168.0.1"
SRC_PORT=8080
DST_PORT=4040
DCID="ABCDEFGH"

key = 0x01010101
iv = 0x02020202
hp_key = 0x03030303

pkts_expected = []
pkts_sent = []
jumbo_mtu = 65535

override_key(key, iv, hp_key)

# Generate some basic segmentation testcases
random.seed(0)
current_length = 0
pktnums_sent = []
pkt_num = 0
for i in range(0, 50):
    # Send some smaller packets and some close to jumbo_mtu
    if i == 47:
        current_length = jumbo_mtu - 2000

    # Generate random packets to segment, but this time with sequential packet numbers.
    streamid_length = 1 << random.randint(0, 3)
    offset_length = 1 << random.randint(0, 3)
    streamid = random.randint(0, 2**(streamid_length*8-2)-1)

    offset = random.randint(0, min(2**(offset_length*8-2)-1, 2**62-jumbo_mtu))
    type = ((pkt_num % 8) + 0x08) & 0b1101

    new_pktnums_sent = segment_util.generate_packet_to_segment(pkt_num, streamid, offset, current_length, type, pkts_sent, pkts_expected, remove_checksum=False)
    pktnums_sent = pktnums_sent + new_pktnums_sent

    # Smaller number of packets as tests on full quic_accel take a long time.
    current_length += 100
    pkt_num += len(new_pktnums_sent)

# Protect the resulting packets.
pkts_exp_prot = []
for pkt_exp, i in zip(pkts_expected, pktnums_sent):
    pl_protect = protect_quic_1rtt_payload(pkt_exp, i)
    hp = protect_quic_1rtt_headers(pl_protect)
    pkts_exp_prot.append(hp)

nftest_start()

set_paramfetch_memoffset(0x201000)

generate_delete_conn(
   src_ip=SRC_IP,
   src_port=SRC_PORT,
   dst_ip=DST_IP,
   dst_port=DST_PORT,
   dcid=bytes("ABCDEFGH", "utf-8")
)


generate_params_write(
   src_ip=SRC_IP,
   src_port=SRC_PORT,
   dst_ip=DST_IP,
   dst_port=DST_PORT,
   dcid=bytes("ABCDEFGH", "utf-8"),
   quic_key=key,
   quic_iv=iv,
   quic_hp_key=hp_key
)

nftest_barrier()

i = 0
for pkt in pkts_sent:
   pkt_with_trailer = pkt / build_trailer(for_encryption_offload=True, for_segmentation=True, dcid_length=8)
   # Space packets out over time to simulate backpressure conditions seen on HW.
   pkt_with_trailer.time = ((1*(1e-8)) + (6e-6) + ((1000e-9) * i))
   nftest_send_dma('nf0', pkt_with_trailer)
   i += 1

for hp in pkts_exp_prot:
   nftest_expect_phy('nf0', hp)



nftest_barrier()
nftest_finish([])
