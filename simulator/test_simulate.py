import contextlib
import io
import unittest

from api import ApiError, SimulatorError
from geo import Point, distance_m, point_at
from simulate import PROFILES, Attendee, Profile, join, parse_args, run, stop_sharing

PLACE = Point(40.4200, -3.6887)
WALKER = Profile("Walker", "walker@rumbo.test", "walking", 1, 100, 90)
DRIVER = Profile("Driver", "driver@rumbo.test", "driving", 10, 100, 0)


class FakeApi:
    """Records the calls. `failures` are raised by the next location updates."""

    def __init__(self, place: Point | None = PLACE):
        self.place = place
        self.updates = []
        self.joined = []
        self.stopped = []
        self.failures = []

    def create_user(self, email, password, display_name):
        pass

    def sign_in(self, email, password):
        return f"token of {email}"

    def join_event(self, token, invite_code):
        if invite_code != "good":
            raise ApiError(400, "P0002", "")
        self.joined.append(token)
        return "event-1"

    def event(self, token, event_id):
        return {
            "title": "Dinner",
            "place_lat": self.place and self.place.lat,
            "place_lng": self.place and self.place.lng,
        }

    def update_location(self, token, update):
        self.updates.append((token, update))
        if self.failures:
            raise self.failures.pop(0)
        return {"distance_m": None, "eta_s": None}

    def stop_sharing(self, token, event_id):
        self.stopped.append((token, event_id))


class SimulateTest(unittest.TestCase):
    def setUp(self):
        self.api = FakeApi()
        self.sleeps = []
        output = contextlib.redirect_stdout(io.StringIO())
        output.__enter__()
        self.addCleanup(output.__exit__, None, None, None)

    def attendee(self, profile):
        start = point_at(PLACE, profile.start_bearing_deg, profile.start_distance_m)
        return Attendee(profile, profile.name, start)

    def run_with(self, *profiles, speed=1):
        attendees = [self.attendee(profile) for profile in profiles]
        run(
            self.api,
            "event-1",
            PLACE,
            attendees,
            interval_s=10,
            speed=speed,
            sleep=self.sleep,
        )

    def sleep(self, seconds):
        self.sleeps.append(seconds)
        # Without this limit, a bug that keeps somebody from arriving would hang the test.
        if len(self.sleeps) > 50:
            self.fail("The simulation does not end")

    def distances(self, token):
        return [
            round(distance_m(Point(u["lat"], u["lng"]), PLACE))
            for t, u in self.api.updates
            if t == token
        ]

    def test_shares_from_the_start_to_the_place(self):
        self.run_with(WALKER, speed=4)
        self.assertEqual(self.distances("Walker"), [100, 60, 20, 0])
        self.assertEqual(self.sleeps, [10, 10, 10])

    def test_whoever_arrives_stops_sending_while_the_others_go_on(self):
        self.run_with(DRIVER, WALKER, speed=5)
        self.assertEqual(self.distances("Driver"), [100, 0])
        self.assertEqual(self.distances("Walker"), [100, 50, 0])

    def test_sends_what_the_function_expects(self):
        self.run_with(DRIVER)
        self.assertEqual(
            self.api.updates[-1][1],
            {
                "event_id": "event-1",
                "lat": PLACE.lat,
                "lng": PLACE.lng,
                "accuracy_m": 10,
                "travel_mode": "driving",
            },
        )

    def test_goes_on_after_a_temporary_failure(self):
        self.api.failures = [ApiError(500, "internal", ""), TimeoutError()]
        self.run_with(WALKER, speed=4)
        self.assertEqual(self.distances("Walker"), [100, 60, 20, 0])

    def test_stops_when_the_server_refuses_the_position(self):
        self.api.failures = [ApiError(403, "cannot_share", "")]
        with self.assertRaises(SimulatorError):
            self.run_with(WALKER)
        self.assertEqual(len(self.api.updates), 1)

    def test_everybody_joins_and_starts_at_their_distance(self):
        event_id, destination, attendees = join(self.api, "good")
        self.assertEqual((event_id, destination), ("event-1", PLACE))
        self.assertEqual(len(self.api.joined), len(PROFILES))
        for attendee in attendees:
            self.assertAlmostEqual(
                distance_m(attendee.position, PLACE),
                attendee.profile.start_distance_m,
                delta=1,
            )

    def test_explains_a_wrong_code_and_an_event_without_place(self):
        with self.assertRaisesRegex(SimulatorError, "invitation code"):
            join(self.api, "bad")
        with self.assertRaisesRegex(SimulatorError, "no place"):
            join(FakeApi(place=None), "good")

    def test_stopping_deletes_every_position(self):
        stop_sharing(self.api, "event-1", [self.attendee(WALKER), self.attendee(DRIVER)])
        self.assertEqual(self.api.stopped, [("Walker", "event-1"), ("Driver", "event-1")])

    def test_rejects_an_interval_over_the_route_quota_and_a_speed_of_zero(self):
        for extra in (["--interval", "4"], ["--interval", "nan"], ["--speed", "0"]):
            with (
                self.subTest(extra=extra),
                contextlib.redirect_stderr(io.StringIO()),
                self.assertRaises(SystemExit),
            ):
                parse_args(["--invite", "good", *extra])


if __name__ == "__main__":
    unittest.main()
