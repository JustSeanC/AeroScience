import math
import unittest

from atmosphere_probe import Probe, SyntheticPressureField, UnsupportedSample, demo
from xplane_radar_packet import RECORD, decode


class AtmosphereFeasibility(unittest.TestCase):
    def test_pressure_log_vertical_and_exact_time(self):
        field = SyntheticPressureField()
        node = field.sample(24, 179, 1150, 0)
        self.assertAlmostEqual(node.pressure_pa, math.sqrt(100000 * 85000))
        self.assertAlmostEqual(node.environment.temperature_k, 295.5)
        self.assertEqual(field.sample(24, 179, 650, 300).valid_s, 300)

    def test_bilinear_time_interpolation_and_dateline(self):
        field = SyntheticPressureField()
        first = field.sample(24.5, -180, 1820, 150)
        self.assertEqual(first, field.sample(24.5, 180, 1820, 150))
        self.assertAlmostEqual(first.pressure_pa, 85000)
        self.assertAlmostEqual(first.environment.temperature_k, 294.5)
        self.assertAlmostEqual(first.environment.east_ms, 21.5)

    def test_missing_stencil_time_vertical_and_terrain(self):
        field = SyntheticPressureField()
        for args, message in [
            ((24.5, 180, 1500, 310), "outside valid time"),
            ((24.5, 180, 500, 0), "below terrain"),
            ((24.5, 180, 4000, 0), "outside vertical"),
            ((24.5, -170, 1500, 0), "outside longitude"),
        ]:
            with self.subTest(args=args), self.assertRaisesRegex(UnsupportedSample, message):
                field.sample(*args)
        partial = SyntheticPressureField(missing={(1, 1, 0, 0)})
        partial.sample(24.5, 180, 1500, 0)
        with self.assertRaisesRegex(UnsupportedSample, "missing horizontal stencil"):
            partial.sample(24.5, 180, 1500, 150)

    def test_two_independent_probes_are_deterministic(self):
        first, second = demo()
        for probe in (first, second):
            self.assertEqual(probe.status, "surface")
            self.assertGreater(len(probe.readings), 100)
            self.assertEqual(probe.readings[-1].environment.altitude_m, 650)
            self.assertTrue(all(a.environment.pressure_pa < b.environment.pressure_pa
                                for a, b in zip(probe.readings, probe.readings[1:])))
        self.assertLess(first.readings[-1].environment.longitude, -179.9)
        self.assertNotEqual(first.readings[5], second.readings[5])
        self.assertEqual(first.readings, demo()[0].readings)

    def test_pause_preserves_state_and_field_loss_returns_no_sample(self):
        probe = Probe("A", SyntheticPressureField(), 24.5, 180, 2500, 299, 60, 0)
        probe.advance(paused=True)
        self.assertEqual(len(probe.readings), 1)
        probe.advance()
        self.assertEqual(len(probe.readings), 2)
        probe.advance()
        self.assertEqual(len(probe.readings), 2)
        self.assertEqual((probe.status, probe.reason), ("field unavailable", "outside valid time"))
        self.assertNotEqual(probe.readings[-1].temperature_k,
                            probe.readings[-1].environment.environment.temperature_k)


class RadarFeasibility(unittest.TestCase):
    def test_packed_samples_preserve_ratio_and_altitude(self):
        packet = RECORD.pack(b"RADR", 17, -72.5, 34.25, 925, 6525, 0.75, 0.125)
        self.assertEqual(len(packet), 29)
        point = decode(packet)
        self.assertEqual((point.longitude_deg, point.latitude_deg), (-72.5, 34.25))
        self.assertEqual((point.base_msl_m, point.top_msl_m), (925, 6525))
        self.assertEqual((point.cloud_ratio, point.precipitation_ratio), (0.75, 0.125))

    def test_bad_framing_and_values_are_rejected(self):
        packet = RECORD.pack(b"RADR", 0, -72.5, 34.25, 925, 6525, 0.75, 0.125)
        candidates = [packet[:-1], packet * 2, b"UNKN" + packet[4:],
                      RECORD.pack(b"RADR", 0, 181, 34, 925, 6525, 0.75, 0.125),
                      RECORD.pack(b"RADR", 0, 10, 34, 7000, 6500, 0.75, 0.125),
                      RECORD.pack(b"RADR", 0, 10, 34, 925, 6525, 0.75, math.nan)]
        for bad in candidates:
            with self.subTest(packet=bad), self.assertRaises(ValueError):
                decode(bad)


if __name__ == "__main__":
    unittest.main()
