"""Decode the documented RADR record against synthetic packets, without networking."""

from dataclasses import dataclass
from math import isfinite
from struct import Struct


# The published record is packed. Byte order and one-record framing are local
# x64 hypotheses to verify from an authorized capture.
RECORD = Struct("<4sB6f")


@dataclass(frozen=True)
class RadarPoint:
    longitude_deg: float
    latitude_deg: float
    base_msl_m: float
    top_msl_m: float
    cloud_ratio: float
    precipitation_ratio: float


def decode(packet):
    if len(packet) != RECORD.size:
        raise ValueError("unsupported RADR record length")
    tag, _, longitude, latitude, base, top, cloud, precip = RECORD.unpack(packet)
    if tag != b"RADR":
        raise ValueError("wrong radar message type")
    if not all(map(isfinite, (longitude, latitude, base, top, cloud, precip))):
        raise ValueError("non-finite radar field")
    if not -180 <= longitude <= 180 or not -90 <= latitude <= 90:
        raise ValueError("invalid geographic position")
    if base > top or not 0 <= cloud <= 1 or not 0 <= precip <= 1:
        raise ValueError("unsupported radar values")
    return RadarPoint(longitude, latitude, base, top, cloud, precip)
