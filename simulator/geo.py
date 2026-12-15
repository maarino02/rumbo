"""Distances and positions on the Earth, as pure functions."""

from dataclasses import dataclass
from math import asin, atan2, cos, degrees, radians, sin, sqrt

EARTH_RADIUS_M = 6_371_000


@dataclass(frozen=True)
class Point:
    lat: float
    lng: float


def distance_m(a: Point, b: Point) -> float:
    """Straight-line distance over the surface (haversine formula)."""
    lat_a, lat_b = radians(a.lat), radians(b.lat)
    half_lat = (lat_b - lat_a) / 2
    half_lng = radians(b.lng - a.lng) / 2
    h = sin(half_lat) ** 2 + cos(lat_a) * cos(lat_b) * sin(half_lng) ** 2
    return 2 * EARTH_RADIUS_M * asin(sqrt(h))


def point_at(origin: Point, bearing_deg: float, distance: float) -> Point:
    """The point `distance` metres away from `origin` (bearing: 0 is north, 90 east)."""
    angle = distance / EARTH_RADIUS_M
    bearing = radians(bearing_deg)
    lat = radians(origin.lat)
    new_lat = asin(sin(lat) * cos(angle) + cos(lat) * sin(angle) * cos(bearing))
    new_lng = radians(origin.lng) + atan2(
        sin(bearing) * sin(angle) * cos(lat),
        cos(angle) - sin(lat) * sin(new_lat),
    )
    return Point(degrees(new_lat), degrees(new_lng))


def move_towards(position: Point, destination: Point, metres: float) -> Point:
    """Moves `metres` closer to `destination`, without going past it.

    Interpolates latitude and longitude directly: over a few kilometres the difference
    with the real shortest path is negligible.
    """
    remaining = distance_m(position, destination)
    if metres >= remaining:
        return destination
    fraction = metres / remaining
    return Point(
        position.lat + (destination.lat - position.lat) * fraction,
        position.lng + (destination.lng - position.lng) * fraction,
    )
