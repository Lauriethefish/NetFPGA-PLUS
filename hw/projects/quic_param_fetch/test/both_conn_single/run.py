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

import socket, struct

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

# Register offsets for the connection parameters written to AXI
CONN_PARAMS_T_SRC_IP_OFFSET = 0x0
CONN_PARAMS_T_DST_IP_OFFSET = 0x4
CONN_PARAMS_T_SRCDST_PORT_OFFSET = 0x8
CONN_PARAMS_T_DCID_LENGTH_OFFSET = 0xC
CONN_PARAMS_T_DCID_OFFSET = 0x10
CONN_PARAMS_T_QUIC_KEY_OFFSET = CONN_PARAMS_T_DCID_OFFSET + (160//32)*4
CONN_PARAMS_T_QUIC_IV_OFFSET = CONN_PARAMS_T_QUIC_KEY_OFFSET + (key_size_bits//32)*4
CONN_PARAMS_T_QUIC_HP_KEY_OFFSET = CONN_PARAMS_T_QUIC_IV_OFFSET + (iv_size_bits//32)*4

TRIGGER_WRITE_ADDRESS = 0xFF00

# Kindly supplied from https://stackoverflow.com/questions/9590965/convert-an-ip-string-to-a-number-and-vice-versa
def ip2long(ip):
    """
    Convert an IP string to long
    """
    packedIP = socket.inet_aton(ip)
    return struct.unpack("!L", packedIP)[0]

# Generates AXI transactions write write the given connection information into
# the connection storage IP.
def generate_params_write(src_ip, # Source IP address, as a string
                          src_port, # Source port, as an integer
                          dst_ip, # Destination IP address as a string
                          dst_port, # Destination port, as an integer
                          dcid, # Destination connection ID, as a byte array
                          quic_key, # Packet protection key, an integer (128 bit)
                          quic_iv,  # Packet protection IV, an integer (96 bit)
                          quic_hp_key): # Header protection key, an integer (128 bit).
    # Write the connection_params_t format in quic_param_fetch.sv
    nftest_regwrite(CONN_PARAMS_T_SRC_IP_OFFSET, ip2long(src_ip))
    nftest_regwrite(CONN_PARAMS_T_DST_IP_OFFSET, ip2long(dst_ip))
    nftest_regwrite(CONN_PARAMS_T_SRCDST_PORT_OFFSET, (src_port << 16) | dst_port)
    nftest_regwrite(CONN_PARAMS_T_DCID_LENGTH_OFFSET, len(dcid))

    # Extend dcid with 0s out to the full length of 5x 32 bit integers
    dcid = list(dcid)
    while len(dcid) < 20:
        dcid.append(0)

    for i in range(0, 160//32):
        dcid_i = (dcid[4*i] << 24) + (dcid[4*i + 1] << 16) + (dcid[4*i + 2] << 8) + dcid[4*i + 3]
        nftest_regwrite(CONN_PARAMS_T_DCID_OFFSET + i*4, dcid_i)

    for i in range(0, 128//32):
        key_i = (quic_key >> ((128//32 - i - 1)*32)) & 0xFFFFFFFF
        hp_key_i = (quic_hp_key >> ((128//32 - i - 1)*32)) & 0xFFFFFFFF
        nftest_regwrite(CONN_PARAMS_T_QUIC_KEY_OFFSET + i*4, key_i)
        nftest_regwrite(CONN_PARAMS_T_QUIC_HP_KEY_OFFSET + i*4, hp_key_i)

    for i in range(0, 96//32):
        iv_i = (quic_iv >> ((96//32 - i - 1)*32)) & 0xFFFFFFFF
        nftest_regwrite(CONN_PARAMS_T_QUIC_IV_OFFSET + i*4, iv_i)
        print(f"Writing IV at {CONN_PARAMS_T_QUIC_IV_OFFSET + i*4}")

    # Trigger saving of the connection parameters.
    nftest_regwrite(TRIGGER_WRITE_ADDRESS, 0)

print("Sending connection parameters")
generate_params_write(
    src_ip=SRC_IP,
    src_port=8080,
    dst_ip=DST_IP,
    dst_port=4040,
    dcid=bytes("ABCDEFGH", "utf-8"),
    quic_key=0x01010101,
    quic_iv=0x02020202,
    quic_hp_key=0x03030303
)
nftest_barrier()

# The tuser format used by NFTests is an array of integers, and each integer
# is the tuser for one transfer of the packet.
# Only the first integer is checked when comparing packets (since tuser is ignored
# by the datapath except for the first transfer).
def format_tuser(key, iv, hp_key):
    return [key << (iv_size_bits + key_size_bits) | (iv << key_size_bits) | hp_key]

print("Sending now: ")
for index, length in enumerate((18, 21, 22, 23, 86, 87, 512, 1458)):
    packet_no = index
    payload = Raw(bytes((offset + index) % 256 for offset in range(length)))
    pkt = (Ether(src=SA, dst=DA)
           / IP(src=SRC_IP, dst=DST_IP, ttl=TTL, id=index)
           / UDP(sport=8080, dport=4040)
           / QUIC_1RTT(DstConnID="ABCDEFGH", PacketNumber=packet_no)
           / payload)
    pkt.time = ((1*(1e-8)) + (1e-6))
    pkts_sent.append(pkt)

    expected = payload.copy()
    # Ensure the expected crypto parameters are retrieved, noting that the IV
    # is generated from an XOR of the stored IV and the packet number.
    expected.tuser = format_tuser(0x01010101, 0x02020202 ^ packet_no, 0x03030303)
    expected.tuser_preserve = True
    # Until encryption is implemented, expect the same packet back.
    pkts_expected.append(expected)

nftest_send_single(pkts_sent)
nftest_expect_single(pkts_expected)

nftest_barrier()
nftest_finish([])
