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

# Segments the payload according to the same strategy as the SystemVerilog
# module, that is:
# - Segments have size of exactly the MTU or less for the last segment.
# - Segments do not store length in their STREAM frame, only offset.
# - 0 offset is not stored.
def segment_payload_to_mtu(
        preQuicHeaders,
        dstConnID,
        initialPacketNumber,
        streamID,
        offset,
        payload,
        type,
        to_expect
):
    hasOffset = type & 0x4
    isLastInStream = type & 0x1
    if not hasOffset:
        offset = 0

    
    payload_bytes_sent = 0
    current_packet_no = initialPacketNumber
    while payload_bytes_sent < len(payload):
        headers = preQuicHeaders.copy()
        headers = headers/QUIC_1RTT(DstConnID=dstConnID, PacketNumber=current_packet_no)
        current_offset = offset + payload_bytes_sent

        # Make temporary header to compute length of headers and therefore
        # determine the payload length.
        segmentType = 0x8 | (0x4 if current_offset != 0 else 0)
        tmp = QUIC_STREAM(StreamID=streamID, Offset=current_offset, Type=segmentType)
        total_headers_len = len(bytes(tmp)) + len(bytes(headers))
        max_payload = mtu - total_headers_len
        limited_payload = min(len(payload) - payload_bytes_sent, max_payload)

        is_last_segment = limited_payload + payload_bytes_sent == len(payload)

        # Determine whether to send an offset (never send 0 offset), and whether
        # this is the last STREAM frame in the stream.
        segmentType = segmentType | (0x1 if is_last_segment and isLastInStream else 0)

        print(f"Segment, packet no.: {current_packet_no:16x}, offset: {current_offset:16x}, type: {segmentType}, payload bytes sent: {payload_bytes_sent}")
        headers = headers/QUIC_STREAM(StreamID=streamID, Offset=current_offset, Type=segmentType)
        pkt = headers/Raw(payload[payload_bytes_sent:(payload_bytes_sent+limited_payload)])
        pkt[UDP].chksum = 0
        pkt[IP].chksum = 0
        pkt.time = ((1*(1e-8)) + (1e-6))
        to_expect.append(pkt)

        payload_bytes_sent += limited_payload
        current_packet_no += 1
    

random.seed(0)
current_length = 1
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
    type = (packet_number % 8) + 0x08

    udp_headers = Ether(src=SA, dst=DA)/IP(src=SRC_IP, dst=DST_IP, ttl=TTL, id=1)/UDP(sport=8080, dport=4040)
    pkt = udp_headers.copy()
    dstConnID = "ABCDEFGH"
    pkt = pkt/QUIC_1RTT(DstConnID=dstConnID, PacketNumber=packet_number)
    pkt = pkt/QUIC_STREAM(StreamID=streamid, Offset=offset, Length=current_length, Type=type)

    payload = [packet_number % 256] * current_length
    pkt = pkt/Raw(payload)
    pkt.time = ((1*(1e-8)) + (1e-6))

    if len(bytes(pkt)) >= jumbo_mtu:
        break
    print(f"Packet number: {packet_number}, type: {type:02x}, length: {current_length:04x}, streamID: {streamid:08x}, offset: {offset:08x}")
    print(f"Total len: {len(bytes(pkt))}")

    pkts_sent.append(pkt)
    current_length += 1

    segment_payload_to_mtu(udp_headers, dstConnID, packet_number, streamid, offset, payload, type, pkts_expected)


#pkts_sent = pkts_sent[0:7]
#pkts_expected = pkts_expected[0:7]


nftest_send_single(pkts_sent)
nftest_expect_single(pkts_expected)

nftest_barrier()