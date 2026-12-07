"""Offline field and sonde feasibility experiment. All inputs are synthetic."""

from dataclasses import dataclass, fields
from bisect import bisect_right
from math import cos, degrees, exp, isfinite, log, radians


class UnsupportedSample(ValueError):
    pass


@dataclass(frozen=True)
class Node:
    height_m: float
    temperature_k: float
    specific_humidity: float
    east_ms: float
    north_ms: float
    up_ms: float

    def interpolate(self, other, weight):
        return Node(*(getattr(self, field.name) * (1 - weight) + getattr(other, field.name) * weight
                      for field in fields(self)))


@dataclass(frozen=True)
class Sample:
    source: str
    valid_s: float
    latitude: float
    longitude: float
    altitude_m: float
    pressure_pa: float
    environment: Node


def bracket(axis, value, label):
    if not isfinite(value) or not axis[0] <= value <= axis[-1]:
        raise UnsupportedSample(label)
    low = min(len(axis) - 2, bisect_right(axis, value) - 1)
    return low, (value - axis[low]) / (axis[low + 1] - axis[low])


class SyntheticPressureField:
    """A dateline-crossing, pressure-level fixture with explicit validity and terrain."""

    source = "synthetic:as090-pressure-field:1"
    terrain_m = 650.0
    latitudes = (24.0, 25.0)
    longitudes = (179.0, 181.0)
    valid_times = (0.0, 300.0)
    pressures = (100_000.0, 85_000.0, 70_000.0)

    def __init__(self, missing=()):
        heights = (500.0, 1_800.0, 3_200.0)
        self.nodes = {}
        for t, valid_s in enumerate(self.valid_times):
            for k, height in enumerate(heights):
                for y in range(len(self.latitudes)):
                    for x in range(len(self.longitudes)):
                        key = (t, k, y, x)
                        if key not in missing:
                            self.nodes[key] = Node(
                                height + 20 * y + 10 * x + valid_s / 30,
                                299 - 7 * k + 2 * x + y + valid_s / 150,
                                0.014 - 0.004 * k + 0.001 * x,
                                18 + 2 * k + 3 * x, 4 + y, 0.5 * k,
                            )

    def sample(self, latitude, longitude, altitude_m, valid_s):
        if not isfinite(longitude) or not -180 <= longitude <= 360:
            raise UnsupportedSample("invalid longitude")
        longitude = longitude % 360
        row, dy = bracket(self.latitudes, latitude, "outside latitude coverage")
        column, dx = bracket(self.longitudes, longitude, "outside longitude coverage")
        time, dt = bracket(self.valid_times, valid_s, "outside valid time")
        if altitude_m < self.terrain_m:
            raise UnsupportedSample("below terrain")

        def bilinear(t, k):
            try:
                corners = [self.nodes[t, k, y, x] for y in (row, row + 1) for x in (column, column + 1)]
            except KeyError:
                raise UnsupportedSample("missing horizontal stencil") from None
            south = corners[0].interpolate(corners[1], dx)
            north = corners[2].interpolate(corners[3], dx)
            return south.interpolate(north, dy)

        column_nodes = []
        # Do not require the unused time slice when the query exactly matches a valid time.
        for k in range(len(self.pressures)):
            if dt in (0, 1):
                column_nodes.append(bilinear(time + int(dt), k))
            else:
                column_nodes.append(bilinear(time, k).interpolate(bilinear(time + 1, k), dt))

        heights = tuple(node.height_m for node in column_nodes)
        if any(a >= b for a, b in zip(heights, heights[1:])):
            raise UnsupportedSample("non-monotonic model heights")
        k, dz = bracket(heights, altitude_m, "outside vertical coverage")
        pressure = exp(log(self.pressures[k]) * (1 - dz) + log(self.pressures[k + 1]) * dz)
        east_positive = (longitude + 180) % 360 - 180
        return Sample(self.source, valid_s, latitude, east_positive, altitude_m, pressure,
                      column_nodes[k].interpolate(column_nodes[k + 1], dz))


@dataclass(frozen=True)
class Reading:
    environment: Sample
    temperature_k: float
    specific_humidity: float


class Probe:
    """Illustrative fixed fall speed and first-order sensor lag. No real instrument constants."""

    def __init__(self, probe_id, field, latitude, longitude, altitude_m, valid_s, release_east_ms, release_north_ms):
        self.id = probe_id
        self.field = field
        sample = field.sample(latitude, longitude, altitude_m, valid_s)
        self.release = sample
        self.readings = [Reading(sample, sample.environment.temperature_k, sample.environment.specific_humidity)]
        self.east_ms, self.north_ms = release_east_ms, release_north_ms
        self.status = "active"
        self.reason = None

    def advance(self, paused=False):
        if paused or self.status != "active":
            return
        old = self.readings[-1]
        position = old.environment
        air = position.environment
        fall = 14.0 - air.up_ms
        step = min(1.0, (position.altitude_m - self.field.terrain_m) / fall)
        if step <= 0:
            self.status = "surface"
            return

        decay = exp(-step / 3.0)
        east = air.east_ms * step + (self.east_ms - air.east_ms) * 3.0 * (1 - decay)
        north = air.north_ms * step + (self.north_ms - air.north_ms) * 3.0 * (1 - decay)
        latitude = position.latitude + degrees(north / 6_371_000)
        longitude = position.longitude + degrees(east / (6_371_000 * cos(radians(position.latitude))))
        longitude = (longitude + 180) % 360 - 180
        altitude = max(self.field.terrain_m, position.altitude_m - fall * step)
        try:
            sampled = self.field.sample(latitude, longitude, altitude, position.valid_s + step)
        except UnsupportedSample as error:
            self.status, self.reason = "field unavailable", str(error)
            return

        def lag(previous, current, tau_s):
            return current + (previous - current) * exp(-step / tau_s)

        self.east_ms = air.east_ms + (self.east_ms - air.east_ms) * decay
        self.north_ms = air.north_ms + (self.north_ms - air.north_ms) * decay
        self.readings.append(Reading(sampled,
                                     lag(old.temperature_k, sampled.environment.temperature_k, 2.0),
                                     lag(old.specific_humidity, sampled.environment.specific_humidity, 4.0)))
        if altitude == self.field.terrain_m:
            self.status = "surface"


def demo():
    field = SyntheticPressureField()
    probes = [
        Probe("A", field, 24.35, 179.99, 2_500, 0, 64, 10),
        Probe("B", field, 24.65, -179.99, 2_650, 20, -24, 9),
    ]
    for _ in range(300):
        for probe in probes:
            probe.advance()
    return probes


if __name__ == "__main__":
    for probe in demo():
        last = probe.readings[-1].environment
        print(f"{probe.id} {probe.status}: {len(probe.readings)} samples, "
              f"{last.valid_s - probe.release.valid_s:.2f} s, "
              f"{last.latitude:.5f} {last.longitude:.5f}, {last.altitude_m:.1f} m")
