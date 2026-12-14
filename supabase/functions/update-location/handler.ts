// Saves the position of an attendee on their way, with the distance and arrival time to
// the event. The database decides who can share and when: everything runs with the JWT
// of the caller, so the policies of live_locations apply (ADR-0002). This function only
// adds what the app cannot do on its own: asking the route service, whose key must never
// be in the app.
//
// The services are passed in, so the tests run without a network or a database.

import type { Point, Route, TravelMode } from "./ors.ts";

export interface LocationUpdate {
  eventId: string;
  lat: number;
  lng: number;
  accuracyM: number;
  travelMode: TravelMode;
}

// not_found also covers events the caller cannot read: the answer must not reveal
// whether an event exists.
export type EventPlace = { found: false } | { found: true; place: Point | null };

export type ShareResult = "shared" | "cannot_share";

// Calls made with the JWT of the caller.
export interface UserServices {
  // Whether the token is a valid JWT of a signed-in user (not the anon role).
  isSignedIn(): Promise<boolean>;
  eventPlace(eventId: string): Promise<EventPlace>;
  // cannot_share when the policies reject the row (42501). Other errors are thrown.
  shareLocation(update: LocationUpdate, route: Route | null): Promise<ShareResult>;
}

export interface Services {
  forUser(authorization: string): UserServices;
  route(mode: TravelMode, from: Point, to: Point): Promise<Route | null>;
}

// Bearer tokens in a header, never cookies: any origin can call the function, but
// only with a token of its own user. The browser asks first with OPTIONS.
export const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const TRAVEL_MODES: readonly string[] = ["walking", "cycling", "driving"];

export async function handleUpdateLocation(
  request: Request,
  services: Services,
): Promise<Response> {
  if (request.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: CORS_HEADERS });
  }
  if (request.method !== "POST") {
    return json(405, { error: "method_not_allowed" });
  }

  const authorization = request.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) {
    return json(401, { error: "unauthorized" });
  }
  const user = services.forUser(authorization);
  if (!(await user.isSignedIn())) {
    return json(401, { error: "unauthorized" });
  }

  const update = parseUpdate(await readJson(request));
  if (update === null) {
    return json(400, { error: "invalid_body" });
  }

  try {
    // Reading the event first keeps non-members from spending the route quota.
    const event = await user.eventPlace(update.eventId);
    if (!event.found) {
      return json(403, { error: "cannot_share" });
    }

    const route = event.place === null
      ? null
      : await services.route(update.travelMode, update, event.place);

    if ((await user.shareLocation(update, route)) === "cannot_share") {
      return json(403, { error: "cannot_share" });
    }
    return json(200, {
      distance_m: route?.distanceM ?? null,
      eta_s: route?.etaS ?? null,
    });
  } catch (error) {
    console.error(`update-location failed: ${error}`);
    return json(500, { error: "internal" });
  }
}

// The same ranges as the CHECK constraints of live_locations, so a bad body gets a 400
// here instead of a database error.
export function parseUpdate(body: unknown): LocationUpdate | null {
  if (typeof body !== "object" || body === null) return null;
  const { event_id, lat, lng, accuracy_m, travel_mode } = body as Record<string, unknown>;
  if (typeof event_id !== "string" || !UUID.test(event_id)) return null;
  if (!isNumberIn(lat, -90, 90) || !isNumberIn(lng, -180, 180)) return null;
  if (!isNumberIn(accuracy_m, 0, Number.MAX_VALUE)) return null;
  if (typeof travel_mode !== "string" || !TRAVEL_MODES.includes(travel_mode)) return null;
  return {
    eventId: event_id,
    lat,
    lng,
    accuracyM: accuracy_m,
    travelMode: travel_mode as TravelMode,
  };
}

function isNumberIn(value: unknown, min: number, max: number): value is number {
  return typeof value === "number" && Number.isFinite(value) && value >= min && value <= max;
}

async function readJson(request: Request): Promise<unknown> {
  try {
    return await request.json();
  } catch {
    return null;
  }
}

function json(status: number, body: unknown): Response {
  return Response.json(body, { status, headers: CORS_HEADERS });
}
