// Client for the OpenRouteService directions API: distance and travel time from the
// attendee to the event, for the way they travel.

export type TravelMode = "walking" | "cycling" | "driving";

export interface Point {
  lat: number;
  lng: number;
}

export interface Route {
  distanceM: number;
  etaS: number;
}

// api.openrouteservice.org was switched off on 2026-11-24 (410 Gone): HeiGIT serves all
// its APIs from api.heigit.org now.
const BASE_URL = "https://api.heigit.org/openrouteservice/v2/directions";

const PROFILES: Record<TravelMode, string> = {
  walking: "foot-walking",
  cycling: "cycling-regular",
  driving: "driving-car",
};

// A route request must not keep the attendee waiting: without an answer in time, the
// position is saved without a route.
export const ROUTE_TIMEOUT_MS = 5000;

// Returns null when there is no route: the service failed, timed out, has no road
// near one of the points, or the quota is used up (429 per minute, 403 per day).
// The reason is logged, never thrown: the position is shared anyway.
export async function fetchRoute(
  fetchFn: typeof fetch,
  apiKey: string,
  mode: TravelMode,
  from: Point,
  to: Point,
): Promise<Route | null> {
  try {
    const response = await fetchFn(`${BASE_URL}/${PROFILES[mode]}`, {
      method: "POST",
      headers: {
        "Authorization": apiKey,
        "Content-Type": "application/json",
        "Accept": "application/json",
      },
      // OpenRouteService takes coordinates as [longitude, latitude].
      body: JSON.stringify({
        coordinates: [[from.lng, from.lat], [to.lng, to.lat]],
      }),
      signal: AbortSignal.timeout(ROUTE_TIMEOUT_MS),
    });
    if (!response.ok) {
      console.error(`Route service answered ${response.status}: ${await response.text()}`);
      return null;
    }
    return parseRoute(await response.json());
  } catch (error) {
    console.error(`Route service failed: ${error}`);
    return null;
  }
}

// Reads routes[0].summary. The service leaves distance and duration out when they are
// 0 (the attendee is already there), so a missing value inside a summary counts as 0.
export function parseRoute(body: unknown): Route | null {
  const summary = (body as { routes?: { summary?: unknown }[] } | null)?.routes?.[0]?.summary;
  if (typeof summary !== "object" || summary === null) {
    console.error("Route service answered without a route summary");
    return null;
  }
  const { distance = 0, duration = 0 } = summary as { distance?: unknown; duration?: unknown };
  if (typeof distance !== "number" || typeof duration !== "number") {
    console.error("Route service answered with an unreadable route summary");
    return null;
  }
  return { distanceM: Math.round(distance), etaS: Math.round(duration) };
}
