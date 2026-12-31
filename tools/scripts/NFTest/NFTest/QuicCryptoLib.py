# Functions for generating test cases for QUIC packet encryption
# Including payload protection (currently) and header protection (later).

from scapy.layers.all import Ether, IP, UDP, Raw
from scapy.layers.quic import *
from scapy.all import *
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
import random

# Constant key currently used by encryption module
key_size = 16 # in bytes
nonce_size = 12 # in bytes
key = 4
nonce = 5
hp_key = 0xFFFF_FFFF_FFFF_FFFF_FFFF_FFFF_FFFF_FFFF

# Called to override the key and nonce being used for encryption with another one
# For example, once connection parameters are set up, the key/nonce from the
# correct connection should be used, instead of the default from quic_encrypt
def override_key(ov_key, ov_nonce, ov_hp_key=None):
    global key, nonce, hp_key
    key = ov_key
    nonce = ov_nonce
    if ov_hp_key is not None:
        hp_key = ov_hp_key

# set parameters
SA = "aa:bb:cc:dd:ee:ff"
DA = "00:ca:fe:00:00:00"
TTL = 64
DST_IP = "192.168.1.1"
SRC_IP = "192.168.0.1"

def format_16_byte_chunks(b):
    num_chunks = (len(b)+15)//16
    result = ""
    for i in range(num_chunks):
        upper_limit = min((i+1)*16, len(b))
        chunk = b[i*16:upper_limit]
        result += f"BLOCK {i}: {chunk.hex()}\n"
    return result

# Applies header protection to the given packet, by sampling the ciphertext
def protect_quic_1rtt_headers(packet):
    cipher = Cipher(algorithms.AES128(hp_key.to_bytes(16, byteorder='big')), modes.ECB())
    # Extract the sample of ciphertext

    quic_packet = packet[QUIC]
    pre_quic_headers = packet.copy()
    pre_quic_headers[QUIC].underlayer.remove_payload()

    raw_payload = list(bytes(quic_packet.payload))

    # Sample payload as though packet number is full length
    if quic_packet.PacketNumberLen is None:
        if quic_packet.PacketNumber < 0x100:
            packet_no_length = 1
        elif quic_packet.PacketNumber < 0x10000:
            packet_no_length = 2
        elif quic_packet.PacketNumber < 0x1000000:
            packet_no_length = 3
        else:
            packet_no_length = 4
    else:
        packet_no_length = quic_packet.PacketNumberLen + 1

    sample_start = 4 - packet_no_length
    sample = raw_payload[sample_start:sample_start+16]
    if len(sample) < 16:
        print("Abandoning packet as payload not long enough for HP")
        return None

    print(f"HP sample: {format_16_byte_chunks(bytes(sample))}")

    encryptor = cipher.encryptor()
    ct = list(encryptor.update(bytes(sample)) + encryptor.finalize())
    hp_mask = ct[:5]

    print(f"HP mask: {format_16_byte_chunks(bytes(hp_mask))}")

    # Serialize QUIC portion of the packet.
    dcid_length = len(quic_packet.DstConnID)
    quic_packet_raw = list(bytes(quic_packet))

    hp_packet_type_mask = 0b00011111
    quic_packet_raw[0] ^= hp_mask[0] & hp_packet_type_mask
    for i in range(0, packet_no_length):
        quic_packet_raw[1+dcid_length+i] ^= hp_mask[i+1]

    res = pre_quic_headers / Raw(quic_packet_raw)
    print(f"RAW HP packet:\n{format_16_byte_chunks(bytes(res))}")

    return res
    


# Protects the payload of the QUIC 1-RTT packet `packet`
# (may have other layers on top, which are ignored)
# Returns the packet with protected payload
def protect_quic_1rtt_payload(packet, packet_no, invalid_tag=False):
    key_bytes = key.to_bytes(key_size, 'big')

    gcm = AESGCM(key_bytes)
    quic_packet = packet[QUIC]
    parent_layers = packet.copy()
    parent_layers[QUIC].underlayer.remove_payload()

    quic_headers = quic_packet.copy()
    quic_headers.remove_payload()
    raw_headers = bytes(quic_headers)
    raw_payload = bytes(quic_packet.payload)
    
    packet_nonce = nonce ^ packet_no
    packet_nonce_bytes = packet_nonce.to_bytes(12, 'big')
    aead_payload = gcm.encrypt(packet_nonce_bytes, raw_payload, raw_headers)

    # Insert new garbage tag at the end.
    # In theory this could be the correct tag but in practice it never will be,
    # there is a 1/2^128 chance this is the case.
    if invalid_tag:
        aead_payload = list(aead_payload)
        aead_payload = aead_payload[:-16]
        # Use 0, 1, 2, 3, ... so it is identifiable in the waveform.
        aead_payload.extend([i for i in range(0, 16)])
        aead_payload = bytearray(aead_payload)

    print(f"Associated data:\n{format_16_byte_chunks(raw_headers)}")
    print(f"Nonce bytes: {packet_nonce_bytes.hex()}")
    print(f"Key bytes: {key_bytes.hex()}")
    print(f"Parent layers: {parent_layers}")
    print(f"QUIC headers: {quic_headers}")

    print(f"Original payload:\n{format_16_byte_chunks(raw_payload)}")
    print(f"AEAD payload:\n{format_16_byte_chunks(aead_payload)}, length: {len(aead_payload)}")
    res = parent_layers / quic_headers / Raw(aead_payload)
    print(f"RAW output packet:\n{format_16_byte_chunks(bytes(res))}")
    return res
mtu = 1500
# Some other edge-case payload lengths to try
# NB -1 is interpreted as maximum payload length according to MTU
# ETC for -2 which is (max payload length - 1)
extra_lengths = [0, 1, 2, 3, 4, 5, -1, -2, -3, -4, -5]

# Generates the testcases for QUIC packet encryption
# Expected packets will have a checksum of 0 unless `checksum` is set.
# If `decryption`` is set, then the expected packets will be the decrypted ones, instead of the encrypted ones.
# If `insert_invalid_tags` is set, then some packets will have invalid authentication tags.
# If `use_sequential_packet_nums` is set, then packet numbers will be sequential
# instead of random
# If `protect_headers` is set, then header protection will be applied to the encrypted packets.
def generate_testcases(pkts_sent, pkts_expected, checksum=False, num_random_lengths=800,
    decryption=False, insert_invalid_tags=False, use_sequential_packet_nums=False, protect_headers=False,
    space_packets=False,
    only_random=False):
    # Shrink MTU to account for 
    for i in range(0, num_random_lengths+(len(extra_lengths) if not only_random else 0)):
        random.seed(i)
        if use_sequential_packet_nums:
            packet_no = i
        else:
            packet_no = random.randint(0, 2**32-1)
        pkt = Ether(src=SA, dst=DA)/IP(src=SRC_IP, dst=DST_IP, ttl=TTL, id=1)/UDP(sport=8080, dport=4040)
        pkt = pkt/QUIC_1RTT(DstConnID="ABCDEFGH", PacketNumber=packet_no)
        headers_len = len(bytes(pkt))
        # Account for AEAD tag when computing maximum allowed number of bytes.
        max_payload_len = mtu - 16 - headers_len

        if i >= num_random_lengths:
            j = i - num_random_lengths
            if extra_lengths[j] >= 0:
                payload_len = extra_lengths[j]
            else:
                payload_len = max_payload_len + extra_lengths[j] + 1
        else:
            payload_len = random.randint(1, max_payload_len)
        payload = random.randbytes(payload_len)
        pkt = pkt/Raw(payload)

        print(f"Pre protection: {pkt}")

        make_tag_invalid = insert_invalid_tags and random.randint(1, 5) == 1

        pkt_protected = protect_quic_1rtt_payload(pkt, packet_no, invalid_tag=make_tag_invalid)
        if protect_headers:
            pkt_protected = protect_quic_1rtt_headers(pkt_protected)
            if pkt_protected is None:
                continue

        if decryption:
            to_send = pkt_protected
            to_expect = pkt
        else:
            to_send = pkt
            to_expect = pkt_protected

        if not checksum:
            to_expect[UDP].chksum = 0
            to_expect[IP].chksum = 0
        print(f"Post protection: {pkt_protected}")

        to_send.time = ((1*(1e-8)) + (6e-6) + (((250e-9) * i) if space_packets else 0))
        pkts_sent.append(to_send)
        if not make_tag_invalid:
            pkts_expected.append(to_expect)

# Dumps all the encryption testing packets into a PCAP file
def dump_packets_to_send(path, **kwargs):
    to_send = []
    generate_testcases(to_send, [], **kwargs)

    wrpcapng(path, to_send)