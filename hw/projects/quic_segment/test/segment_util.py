from scapy.layers.all import Ether, IP, UDP, Raw
from scapy.layers.quic import *


# set parameters
SA = "aa:bb:cc:dd:ee:ff"
DA = "00:ca:fe:00:00:00"
TTL = 64
DST_IP = "192.168.1.1"
SRC_IP = "192.168.0.1"

mtu = 1500

# Segments the payload according to the same strategy as the SystemVerilog
# module, that is:
# - Segments have size of exactly the MTU or less for the last segment.
# - Segments do not store length in their STREAM frame, only offset.
# - 0 offset is not stored.
def segment_payload_to_mtu(
        preQuicHeaders,
        dstConnID,
        initialPacketNumber,
        packetNumberModulus,
        packetNumberLength,
        streamID,
        offset,
        payload,
        type,
        to_expect,
        remove_checksum=True
):
    hasOffset = type & 0x4
    isLastInStream = type & 0x1
    if not hasOffset:
        offset = 0

    
    payload_bytes_sent = 0
    current_packet_no = initialPacketNumber

    pktsnums_sent = []
    while payload_bytes_sent < len(payload):
        # NB all produced packet numbers should be the same length.

        headers = preQuicHeaders.copy()
        headers = headers/QUIC_1RTT(DstConnID=dstConnID, PacketNumber=current_packet_no,
                                    PacketNumberLen=packetNumberLength)
        current_offset = offset + payload_bytes_sent

        # Make temporary header to compute length of headers and therefore
        # determine the payload length.
        segmentType = 0x8 | (0x4 if current_offset != 0 else 0)
        tmp = QUIC_STREAM(StreamID=streamID, Offset=current_offset, Type=segmentType)
        total_headers_len = len(bytes(tmp)) + len(bytes(headers))
        max_payload = mtu - 16 - total_headers_len
        limited_payload = min(len(payload) - payload_bytes_sent, max_payload)

        is_last_segment = limited_payload + payload_bytes_sent == len(payload)

        # Determine whether to send an offset (never send 0 offset), and whether
        # this is the last STREAM frame in the stream.
        segmentType = segmentType | (0x1 if is_last_segment and isLastInStream else 0)

        # This log makes computing the packets take a lot longer
        # Remove as we have some tests that try lengths all the way from 0 to 65535
        #print(f"Segment, packet no.: {current_packet_no:16x}, offset: {current_offset:16x}, type: {segmentType}, payload bytes sent: {payload_bytes_sent}")
        headers = headers/QUIC_STREAM(StreamID=streamID, Offset=current_offset, Type=segmentType)
        pkt = headers/Raw(payload[payload_bytes_sent:(payload_bytes_sent+limited_payload)])
        if remove_checksum:
            pkt[UDP].chksum = 0
            pkt[IP].chksum = 0
        pkt.time = ((1*(1e-8)) + (1e-6))
        to_expect.append(pkt)

        payload_bytes_sent += limited_payload
        pktsnums_sent.append(current_packet_no)
        current_packet_no = (current_packet_no + 1) % packetNumberModulus

    return pktsnums_sent

def generate_packet_to_segment(packet_number, streamid, offset, length, type, pkts_sent, pkts_expected, remove_checksum=True):
    packet_number_modulus = 0
    pkt_number_len = 0

    if packet_number <= 0xFF:
        packet_number_modulus = 0x100
        pkt_number_len = 0
    elif packet_number <= 0xFFFF:
        packet_number_modulus = 0x10000
        pkt_number_len = 1
    elif packet_number <= 0xFFFFFF:
        packet_number_modulus = 0x1000000
        pkt_number_len = 2
    else:
        packet_number_modulus = 0x100000000
        pkt_number_len = 3

    udp_headers = Ether(src=SA, dst=DA)/IP(src=SRC_IP, dst=DST_IP, ttl=TTL, id=1)/UDP(sport=8080, dport=4040)
    pkt = udp_headers.copy()
    dstConnID = "ABCDEFGH"
    pkt = pkt/QUIC_1RTT(DstConnID=dstConnID, PacketNumber=packet_number, PacketNumberLen=pkt_number_len)
    pkt = pkt/QUIC_STREAM(StreamID=streamid, Offset=offset, Length=length, Type=type)

    payload = [packet_number % 256] * length
    pkt = pkt/Raw(payload)
    pkt.time = ((1*(1e-8)) + (1e-6))

    print(f"Packet number: {packet_number}, type: {type:02x}, length: {length:04x}, streamID: {streamid:08x}, offset: {offset:08x}")
    print(f"Total len: {len(bytes(pkt))}")

    pkts_sent.append(pkt)

    pktnums_sent = segment_payload_to_mtu(udp_headers, dstConnID, packet_number, packet_number_modulus, pkt_number_len, streamid, offset, payload, type, pkts_expected, remove_checksum)
    return pktnums_sent