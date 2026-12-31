from scapy.all import *

# Trailer indicates whether packet is suitable for outgoing offload and provides
# parameters to facilitate offloading.
# Parameters:
# - for_encryption_offload: 1 if the packet is suitable for encryption offload.
# - for_segmentation: 1 if the packet is suitable for segmentation.
# - dcid_length: length of destination connection ID in any QUIC packet needing
# offloading. (this length is not encoded into the packets themselves.)
def build_trailer(for_encryption_offload=False, for_segmentation=False, dcid_length=8):
   return Padding([*([0x0] * 6), dcid_length, (1 if for_encryption_offload else 0) | (2 if for_segmentation else 0)])