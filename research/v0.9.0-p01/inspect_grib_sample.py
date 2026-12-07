"""Inspect one bounded NOAA temperature subset for P01. Supports only this layout."""

from datetime import datetime, timedelta, timezone
from hashlib import sha256
from pathlib import Path
import argparse
import json
import struct


def uint(data, start, size):
    return int.from_bytes(data[start:start + size], "big")


def inspect(data):
    if not 20 <= len(data) <= 128 * 1024:
        raise ValueError("input is outside the P01 byte limit")
    if data[:4] != b"GRIB" or data[-4:] != b"7777" or data[7] != 2 or uint(data, 8, 8) != len(data):
        raise ValueError("expected one complete GRIB2 message")
    sections = {}
    offset = 16
    while offset < len(data) - 4:
        length = uint(data, offset, 4)
        if length < 5 or offset + length > len(data) - 4:
            raise ValueError("invalid section length")
        number = data[offset + 4]
        if number in sections:
            raise ValueError("expected one field")
        sections[number] = data[offset:offset + length]
        offset += length

    if tuple(sections) != (1, 3, 4, 5, 6, 7) or offset != len(data) - 4:
        raise ValueError("unsupported section layout")
    identification, grid, product, representation, bitmap, packed = sections.values()
    if tuple(map(len, (identification, grid, product, representation, bitmap))) != (21, 72, 34, 21, 6):
        raise ValueError("unexpected template size")
    if data[6] != 0 or uint(grid, 12, 2) or uint(product, 7, 2) or product[9:11] != b"\0\0":
        raise ValueError("expected regular latitude/longitude and instantaneous air temperature")
    if (product[17] != 1 or product[22:24] != bytes((100, 0)) or
            uint(representation, 9, 2) or representation[19] != 8 or bitmap[5] != 255):
        raise ValueError("unsupported forecast time, vertical coordinate or packing")
    if uint(grid, 38, 4) or grid[71] != 64:
        raise ValueError("unsupported angular unit or scan order")

    points = uint(grid, 6, 4)
    nx, ny = uint(grid, 30, 4), uint(grid, 34, 4)
    if nx * ny != points or uint(representation, 5, 4) != points or len(packed) - 5 != points:
        raise ValueError("inconsistent grid or packed values")

    def sign_magnitude(value, width):
        sign_bit = 1 << (width - 1)
        return -(value & (sign_bit - 1)) if value & sign_bit else value

    reference = struct.unpack_from(">f", representation, 11)[0]
    binary = sign_magnitude(uint(representation, 15, 2), 16)
    decimal = sign_magnitude(uint(representation, 17, 2), 16)
    if not -32 <= binary <= 32 or not -12 <= decimal <= 12:
        raise ValueError("unsupported scale")
    values = [(reference + value * 2.0 ** binary) / 10.0 ** decimal for value in packed[5:]]
    if not all(180 <= value <= 340 for value in values):
        raise ValueError("temperature outside the sample envelope")

    init = datetime(uint(identification, 12, 2), *identification[14:19], tzinfo=timezone.utc)
    valid = init + timedelta(hours=uint(product, 18, 4))

    def degrees(offset, geographic_sign=False):
        raw = uint(grid, offset, 4)
        return (sign_magnitude(raw, 32) if geographic_sign else raw) / 1e6

    return {
        "sha256": sha256(data).hexdigest(),
        "bytes": len(data),
        "initialization_utc": init.isoformat(),
        "valid_utc": valid.isoformat(),
        "shape_x_y": [nx, ny],
        "spacing_degrees": [degrees(63), degrees(67)],
        "latitude_south_north": [degrees(46, True), degrees(55, True)],
        "longitude_west_east_0_to_360": [degrees(50), degrees(59)],
        "pressure_pa": uint(product, 24, 4),
        "temperature_kelvin_min_max": [round(min(values), 3), round(max(values), 3)],
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("file", type=Path)
    args = parser.parse_args()
    with args.file.open("rb") as source:
        print(json.dumps(inspect(source.read(128 * 1024 + 1)), indent=2))
