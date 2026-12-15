"""Moves fake attendees towards an event, to see real-time locations without friends.

Usage: python simulator/simulate.py --invite CODE

Each attendee joins the event with its invitation code and shares their position through
the update-location Edge Function, like the app does. They move in a straight line: only
their position matters, and the distance and arrival time come from the route service.
"""

import argparse
import sys
import time
from collections.abc import Callable
from dataclasses import dataclass
from typing import Any

from api import ApiError, SimulatorError, SupabaseApi, read_local_config
from geo import Point, distance_m, move_towards, point_at

# These accounts only exist in the local stack.
PASSWORD = "rumbo-simulator"
ACCURACY_M = 10
# Three attendees every 5 s are 36 requests a minute: the route service allows 40.
MIN_INTERVAL_S = 5


@dataclass(frozen=True)
class Profile:
    name: str
    email: str
    travel_mode: str
    speed_mps: float
    start_distance_m: float
    start_bearing_deg: float


PROFILES = (
    Profile("Sim Walker", "sim-walker@rumbo.test", "walking", 1.4, 1500, 90),
    Profile("Sim Cyclist", "sim-cyclist@rumbo.test", "cycling", 4.5, 3000, 210),
    Profile("Sim Driver", "sim-driver@rumbo.test", "driving", 8.5, 6000, 330),
)


@dataclass
class Attendee:
    profile: Profile
    token: str
    position: Point


def join(
    api: SupabaseApi, invite_code: str, profiles: tuple[Profile, ...] = PROFILES
) -> tuple[str, Point, list[Attendee]]:
    """Signs everybody in and adds them to the event."""
    tokens = []
    event_id = ""
    for profile in profiles:
        api.create_user(profile.email, PASSWORD, profile.name)
        token = api.sign_in(profile.email, PASSWORD)
        try:
            event_id = api.join_event(token, invite_code)
        except ApiError as error:
            if error.code == "P0002":
                raise SimulatorError("No event has that invitation code") from None
            raise
        tokens.append(token)

    event = api.event(tokens[0], event_id)
    if event["place_lat"] is None:
        raise SimulatorError("The event has no place on the map: choose one in the app")
    destination = Point(event["place_lat"], event["place_lng"])
    print(f"Joined: {event['title']}")
    attendees = [
        Attendee(
            profile,
            token,
            point_at(destination, profile.start_bearing_deg, profile.start_distance_m),
        )
        for profile, token in zip(profiles, tokens, strict=True)
    ]
    return event_id, destination, attendees


def run(
    api: SupabaseApi,
    event_id: str,
    destination: Point,
    attendees: list[Attendee],
    *,
    interval_s: float,
    speed: float,
    sleep: Callable[[float], None] = time.sleep,
) -> None:
    """Shares and moves until everybody has arrived and shared that last position."""
    on_their_way = list(attendees)
    while True:
        for attendee in on_their_way:
            share(api, event_id, destination, attendee)
        on_their_way = [a for a in on_their_way if a.position != destination]
        if not on_their_way:
            return
        sleep(interval_s)
        for attendee in on_their_way:
            metres = attendee.profile.speed_mps * speed * interval_s
            attendee.position = move_towards(attendee.position, destination, metres)


def share(api: SupabaseApi, event_id: str, destination: Point, attendee: Attendee) -> None:
    update = {
        "event_id": event_id,
        "lat": attendee.position.lat,
        "lng": attendee.position.lng,
        "accuracy_m": ACCURACY_M,
        "travel_mode": attendee.profile.travel_mode,
    }
    name = attendee.profile.name
    try:
        route = api.update_location(attendee.token, update)
    except ApiError as error:
        if error.status == 403:
            raise SimulatorError(
                "The server does not accept positions for this event: it must start in "
                "less than an hour, or have ended less than an hour ago"
            ) from None
        if error.status < 500:
            raise
        print(f"{name}: position not shared ({error})")
        return
    except OSError as error:  # No connection or timeout: the next position may work.
        print(f"{name}: position not shared ({error})")
        return
    if attendee.position == destination:
        print(f"{name}: arrived")
    else:
        print(f"{name}: {describe(route, distance_m(attendee.position, destination))}")


def describe(route: dict[str, Any], straight_m: float) -> str:
    if route["eta_s"] is None:
        return f"{straight_m:.0f} m in a straight line, no route"
    return f"{route['distance_m']} m by route, arrives in {route['eta_s'] / 60:.0f} min"


def stop_sharing(api: SupabaseApi, event_id: str, attendees: list[Attendee]) -> None:
    for attendee in attendees:
        api.stop_sharing(attendee.token, event_id)


def parse_args(args: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Move fake attendees towards an event.")
    parser.add_argument("--invite", required=True, help="invitation code of the event")
    parser.add_argument(
        "--interval", type=float, default=10, help="seconds between positions (default: 10)"
    )
    parser.add_argument(
        "--speed", type=float, default=10, help="times faster than real life (default: 10)"
    )
    options = parser.parse_args(args)
    # Written as "not >=" so that nan is rejected too.
    if not options.interval >= MIN_INTERVAL_S:
        parser.error(f"--interval must be at least {MIN_INTERVAL_S} seconds")
    if not options.speed > 0:
        parser.error("--speed must be greater than 0")
    return options


def main() -> int:
    # Event titles can have any character; a redirected output on Windows cannot.
    sys.stdout.reconfigure(encoding="utf-8")
    options = parse_args()
    try:
        api = SupabaseApi(read_local_config())
        event_id, destination, attendees = join(api, options.invite)
        print("Press Ctrl+C to stop and delete their positions")
        try:
            run(
                api,
                event_id,
                destination,
                attendees,
                interval_s=options.interval,
                speed=options.speed,
            )
        except KeyboardInterrupt:
            stop_sharing(api, event_id, attendees)
            print("Stopped: positions deleted")
            return 0
    except (SimulatorError, ApiError, OSError) as error:
        print(f"Error: {error}", file=sys.stderr)
        return 1
    print("Everybody has arrived: positions stay until the location window closes")
    return 0


if __name__ == "__main__":
    sys.exit(main())
