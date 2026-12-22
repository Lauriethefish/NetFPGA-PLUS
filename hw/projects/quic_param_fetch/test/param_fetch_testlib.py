
# This file implements communication with the QUIC crypto parameter
# AXI-Lite interface, as well as formatting of the expected tuser output.

import socket, struct
from NFTest import *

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

# Generates the tuser value for a given expected key, IV and header protection key.
# The tuser format used by NFTests is an array of integers, and each integer
# is the tuser for one transfer of the packet.
# Only the first integer is checked when comparing packets (since tuser is ignored
# by the datapath except for the first transfer).
def format_tuser(key, iv, hp_key):
    return [key << (iv_size_bits + key_size_bits) | (iv << key_size_bits) | hp_key]

# Generates the tuser value that is used when no connection parameters could
# be retrieved for the given DCID and UDP 4-tuple.
def format_tuser_nomatch():
    return [(1 << (key_size_bits * 2 + iv_size_bits))-1]
