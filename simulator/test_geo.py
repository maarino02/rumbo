import unittest

from geo import Point, distance_m, move_towards, point_at

SOL = Point(40.4169, -3.7035)
PUERTA_DE_ALCALA = Point(40.4200, -3.6887)


class GeoTest(unittest.TestCase):
    def test_distance_of_one_degree(self):
        # One degree of latitude is about 111.2 km everywhere; one of longitude
        # shrinks with the cosine of the latitude: half at 60 degrees.
        self.assertAlmostEqual(distance_m(Point(0, 0), Point(1, 0)), 111_195, delta=1)
        self.assertAlmostEqual(distance_m(Point(60, 0), Point(60, 1)), 55_597, delta=5)

    def test_point_at_is_at_that_distance_and_side(self):
        for bearing in (0, 90, 210, 330):
            with self.subTest(bearing=bearing):
                point = point_at(SOL, bearing, 3000)
                self.assertAlmostEqual(distance_m(SOL, point), 3000, delta=0.1)
        self.assertGreater(point_at(SOL, 0, 3000).lat, SOL.lat)
        self.assertGreater(point_at(SOL, 90, 3000).lng, SOL.lng)

    def test_move_towards_gets_closer_by_that_distance(self):
        before = distance_m(SOL, PUERTA_DE_ALCALA)
        moved = move_towards(SOL, PUERTA_DE_ALCALA, 400)
        self.assertAlmostEqual(distance_m(SOL, moved), 400, delta=0.5)
        self.assertAlmostEqual(distance_m(moved, PUERTA_DE_ALCALA), before - 400, delta=0.5)

    def test_move_towards_stops_at_the_destination(self):
        self.assertEqual(move_towards(SOL, PUERTA_DE_ALCALA, 50_000), PUERTA_DE_ALCALA)
        self.assertEqual(move_towards(SOL, SOL, 10), SOL)


if __name__ == "__main__":
    unittest.main()
