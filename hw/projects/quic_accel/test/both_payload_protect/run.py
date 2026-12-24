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

conn = ('../connections/conn', [])
nftest_init(sim_loop = ['nf0', 'nf1'], hw_config = [conn])

if isHW():
   # reset_counters (triggered by Write only event) for all the modules 
   #nftest_regwrite(NFPLUS_INPUT_ARBITER_0_RESET(), 0x1)
   #nftest_regwrite(NFPLUS_OUTPUT_PORT_LOOKUP_0_RESET(), 0x1)
   #nftest_regwrite(NFPLUS_OUTPUT_QUEUES_0_RESET(), 0x1)
   pass
   # TODO: implement counter reset

pkts_send = []
pkts_expected = []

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

nftest_start()

set_paramfetch_memoffset(0x201000)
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

override_key(key, iv)
nftest_barrier()

generate_testcases(pkts_send, pkts_expected, checksum=True,
                   use_sequential_packet_nums=True)

# Add trailers to all sent packets indicating they are for offload.
def build_trailer(for_encryption_offload=False, dcid_length=8):
   return Padding([*([0x0] * 6), dcid_length, 1 if for_encryption_offload else 0])

for (pkt, expected) in zip(pkts_send, pkts_expected):
   pkt_with_trailer = pkt / build_trailer(for_encryption_offload=True, dcid_length=8)

   nftest_send_dma('nf0', pkt_with_trailer)
   nftest_expect_phy('nf0', expected)

nftest_barrier()


# TODO: for now not testing registers.
#rres1 = nftest_regread_expect(NFPLUS_QUIC_ACCEL_0_NUM_TX(), NUM_PKTS)
#rres2 = nftest_regread_expect(NFPLUS_QUIC_ACCEL_0_NUM_RX(), 0)
#rres3 = nftest_regread_expect(NFPLUS_QUIC_ACCEL_0_NUM_TX_RAW(), NUM_PKTS)
#rres4 = nftest_regread_expect(NFPLUS_QUIC_ACCEL_0_NUM_RX_RAW(), 0)
#rres5 = nftest_regread_expect(NFPLUS_QUIC_ACCEL_0_MAGIC(), 0xffdafafa)
#mres=[rres1, rres2, rres3, rres4, rres5]

nftest_finish([])
