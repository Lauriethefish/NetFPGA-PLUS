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
import random

from NFTest import *
from scapy.layers.all import Raw
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes

# Only simulation is supported here. This standalone IP must be integrated
# into the QUIC pipeline before it can be tested on hardware.
if isHW():
    raise SystemExit("quic_header_protect is a standalone simulation/IP project")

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
# Testbench uses a fixed key: copy it here.
hp_key = 0xABCDABCDABCDABCDABCDABCDABCDABCD

nftest_barrier()

print("Sending now: ")
random.seed(0)
# Try a range of lengths and extract offsets, up to the data at the very
# end of 2 transfers.
# Beyond the first few transfers, the module is just a passthrough, so there
# shouldn't be a need to test full 1500 MTU packets.
for length in range(16, 256, 1):
    for extract_offset in range(0, min(2*64, length)-16+1):
        
        payload = list(random.randbytes(length))
        pkt = Raw(bytes(payload))

        # Take sample of payload as the sample_extract module should do,
        # and encrypt it with AES-ECB
        sample = bytes(payload[extract_offset:extract_offset+16])
        print(f"Payload sample: {sample.hex()}")
        print(f"Key: {hp_key.to_bytes(16, byteorder='big').hex()}")

        # From cryptography library documentation.
        cipher = Cipher(algorithms.AES128(hp_key.to_bytes(16, byteorder='big')), modes.ECB())


        encryptor = cipher.encryptor()
        ct = list(encryptor.update(sample) + encryptor.finalize())

        # Header protection mask is the first 5 bytes of ciphertext
        exp_mask = ct[:5]
        print(f"Header protection mask: {bytes(exp_mask).hex()}")

        # Construct tuser indicating which offset we need to extract
        tuser_first = exp_mask[0] << 32 | exp_mask[1] << 24 | exp_mask[2] << 16 | exp_mask[3] << 8 | exp_mask[4]


        pkt.time = ((1*(1e-8)) + (1e-6))
        expected = pkt.copy()

        pkt.tuser_preserve=True
        expected.tuser_preserve = True

        pkt.tuser = [extract_offset]
        expected.tuser = [tuser_first]

        pkts_sent.append(pkt)
        pkts_expected.append(expected)

nftest_send_single(pkts_sent)
nftest_expect_single(pkts_expected)

nftest_barrier()
nftest_finish([])
