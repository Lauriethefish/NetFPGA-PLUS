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
import segment_util

# Only simulation is supported here. This standalone IP must be integrated
# into the QUIC pipeline before it can be tested on hardware.
if isHW():
    raise SystemExit("quic_segment is a standalone simulation/IP project")

nftest_init(sim_loop = [], hw_config = [])

nftest_start()

pkts_expected = []
pkts_sent = []
jumbo_mtu = 65535

random.seed(0)
current_length = 0
for i in range(0, 5000):
    # Send some smaller packets and some close to jumbo_mtu
    if i == 4000:
        current_length = jumbo_mtu - 2000

    # Compute random length first, as otherwise if we generate random streamids/
    # offsets across the whole range, most of them will be encoded as 8 bytes
    # long.

    packet_number_length = random.randint(1, 4)
    max_packet_number = 2**(8*packet_number_length) - 1
    packet_number = random.randint(1, max_packet_number)

    streamid_length = 1 << random.randint(0, 3)
    offset_length = 1 << random.randint(0, 3)
    streamid = random.randint(0, 2**(streamid_length*8-2)-1)

    offset = random.randint(0, min(2**(offset_length*8-2)-1, 2**62-jumbo_mtu))
    # NB do not include STREAM frames where the length is explicitly set:
    # These are currently not supported by the segmentor.
    type = ((packet_number % 8) + 0x08) & 0b1101

    segment_util.generate_packet_to_segment(packet_number, streamid, offset, current_length, type, pkts_sent, pkts_expected)

    current_length += 1


nftest_send_single(pkts_sent)
nftest_expect_single(pkts_expected)

nftest_barrier()