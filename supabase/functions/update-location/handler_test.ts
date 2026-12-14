import { assertEquals } from "@std/assert";
import {
  type EventPlace,
  handleUpdateLocation,
  type LocationUpdate,
  parseUpdate,
  type Services,
  type ShareResult,
} from "./handler.ts";
import type { Point, Route, TravelMode } from "./ors.ts";

const EVENT_ID = "eeeeeeee-0000-0000-0000-000000000001";
const PLACE: Point = { lat: 40.4168, lng: -3.7038 };
const BODY = {
  event_id: EVENT_ID,
  lat: 40.42,
  lng: -3.71,
  accuracy_m: 12,
  travel_mode: "walking",
};

// A fake backend that records every call. Each option sets one answer.
function fakeServices(options: {
  signedIn?: boolean;
  event?: EventPlace;
  route?: Route | null;
  share?: ShareResult | Error;
} = {}) {
  const calls = {
    authorization: [] as string[],
    route: [] as { mode: TravelMode; from: Point; to: Point }[],
    share: [] as { update: LocationUpdate; route: Route | null }[],
  };
  const services: Services = {
    forUser(authorization) {
      calls.authorization.push(authorization);
      return {
        isSignedIn: () => Promise.resolve(options.signedIn ?? true),
        eventPlace: () => Promise.resolve(options.event ?? { found: true, place: PLACE }),
        shareLocation(update, route) {
          calls.share.push({ update, route });
          const share = options.share ?? "shared";
          return share instanceof Error ? Promise.reject(share) : Promise.resolve(share);
        },
      };
    },
    route(mode, from, to) {
      calls.route.push({ mode, from, to });
      return Promise.resolve(
        options.route === undefined ? { distanceM: 1500, etaS: 1100 } : options.route,
      );
    },
  };
  return { services, calls };
}

function post(body: unknown, authorization: string | null = "Bearer user-jwt"): Request {
  const headers = new Headers({ "Content-Type": "application/json" });
  if (authorization !== null) headers.set("Authorization", authorization);
  return new Request("http://localhost/update-location", {
    method: "POST",
    headers,
    body: typeof body === "string" ? body : JSON.stringify(body),
  });
}

// Methods and CORS -------------------------------------------------------------------------

Deno.test("answers the browser preflight with the CORS headers", async () => {
  const { services } = fakeServices();
  const response = await handleUpdateLocation(
    new Request("http://localhost/update-location", { method: "OPTIONS" }),
    services,
  );
  assertEquals(response.status, 204);
  assertEquals(response.headers.get("Access-Control-Allow-Origin"), "*");
  assertEquals(
    response.headers.get("Access-Control-Allow-Headers"),
    "authorization, x-client-info, apikey, content-type",
  );
});

Deno.test("rejects methods other than POST", async () => {
  const { services } = fakeServices();
  const response = await handleUpdateLocation(
    new Request("http://localhost/update-location", { method: "GET" }),
    services,
  );
  assertEquals(response.status, 405);
});

// Authentication ---------------------------------------------------------------------------

Deno.test("without a bearer token, answers 401 and calls nothing", async () => {
  for (const authorization of [null, "sb_publishable_key", "Basic abc"]) {
    const { services, calls } = fakeServices();
    const response = await handleUpdateLocation(post(BODY, authorization), services);
    assertEquals(response.status, 401, `Authorization: ${authorization}`);
    assertEquals(await response.json(), { error: "unauthorized" });
    // Even errors carry the CORS headers, or the browser hides them from the app.
    assertEquals(response.headers.get("Access-Control-Allow-Origin"), "*");
    assertEquals(calls.authorization, []);
  }
});

Deno.test("with a token that is not of a signed-in user, answers 401", async () => {
  const { services, calls } = fakeServices({ signedIn: false });
  const response = await handleUpdateLocation(post(BODY), services);
  assertEquals(response.status, 401);
  assertEquals(calls.route, []);
  assertEquals(calls.share, []);
});

Deno.test("passes the header of the caller to the database calls", async () => {
  const { services, calls } = fakeServices();
  await handleUpdateLocation(post(BODY, "Bearer user-jwt"), services);
  assertEquals(calls.authorization, ["Bearer user-jwt"]);
});

// Body -------------------------------------------------------------------------------------

Deno.test("reads a valid body", () => {
  assertEquals(parseUpdate(BODY), {
    eventId: EVENT_ID,
    lat: 40.42,
    lng: -3.71,
    accuracyM: 12,
    travelMode: "walking",
  });
});

Deno.test("accepts the limits of every range", () => {
  for (
    const changes of [{ lat: 90 }, { lat: -90 }, { lng: 180 }, { lng: -180 }, { accuracy_m: 0 }]
  ) {
    assertEquals(parseUpdate({ ...BODY, ...changes }) !== null, true, JSON.stringify(changes));
  }
});

Deno.test("rejects every invalid field", () => {
  const invalid: Record<string, unknown>[] = [
    { event_id: undefined },
    { event_id: "not-a-uuid" },
    { event_id: 42 },
    { lat: 90.0001 },
    { lat: "40.42" },
    { lng: -180.0001 },
    { lng: null },
    { accuracy_m: -1 },
    { travel_mode: "flying" },
    { travel_mode: undefined },
  ];
  for (const changes of invalid) {
    assertEquals(parseUpdate({ ...BODY, ...changes }), null, JSON.stringify(changes));
  }
  assertEquals(parseUpdate(null), null);
  assertEquals(parseUpdate([BODY]), null);
});

Deno.test("with an invalid body, answers 400 before touching the event", async () => {
  for (const body of ["{not json", { ...BODY, lat: 100 }]) {
    const { services, calls } = fakeServices();
    const response = await handleUpdateLocation(post(body), services);
    assertEquals(response.status, 400);
    assertEquals(await response.json(), { error: "invalid_body" });
    assertEquals(calls.route, []);
    assertEquals(calls.share, []);
  }
});

// Sharing ----------------------------------------------------------------------------------

Deno.test("routes from the attendee to the event and saves both", async () => {
  const { services, calls } = fakeServices({ route: { distanceM: 1500, etaS: 1100 } });
  const response = await handleUpdateLocation(post({ ...BODY, travel_mode: "cycling" }), services);

  assertEquals(response.status, 200);
  assertEquals(await response.json(), { distance_m: 1500, eta_s: 1100 });
  assertEquals(calls.route.length, 1);
  assertEquals(calls.route[0].mode, "cycling");
  assertEquals([calls.route[0].from.lat, calls.route[0].from.lng], [40.42, -3.71]);
  assertEquals(calls.route[0].to, PLACE);
  assertEquals(calls.share.length, 1);
  assertEquals(calls.share[0].route, { distanceM: 1500, etaS: 1100 });
  assertEquals(calls.share[0].update.travelMode, "cycling");
});

Deno.test("when the event has no coordinates, saves the position without asking for a route", async () => {
  const { services, calls } = fakeServices({ event: { found: true, place: null } });
  const response = await handleUpdateLocation(post(BODY), services);

  assertEquals(response.status, 200);
  assertEquals(await response.json(), { distance_m: null, eta_s: null });
  assertEquals(calls.route, []);
  assertEquals(calls.share[0].route, null);
});

Deno.test("when the route service fails, still saves the position", async () => {
  const { services, calls } = fakeServices({ route: null });
  const response = await handleUpdateLocation(post(BODY), services);

  assertEquals(response.status, 200);
  assertEquals(await response.json(), { distance_m: null, eta_s: null });
  assertEquals(calls.share.length, 1);
  assertEquals(calls.share[0].route, null);
});

Deno.test("when the caller cannot read the event, answers 403 without spending the route quota", async () => {
  const { services, calls } = fakeServices({ event: { found: false } });
  const response = await handleUpdateLocation(post(BODY), services);

  assertEquals(response.status, 403);
  assertEquals(await response.json(), { error: "cannot_share" });
  assertEquals(calls.route, []);
  assertEquals(calls.share, []);
});

Deno.test("when the policies reject the position, answers 403", async () => {
  const { services } = fakeServices({ share: "cannot_share" });
  const response = await handleUpdateLocation(post(BODY), services);

  assertEquals(response.status, 403);
  assertEquals(await response.json(), { error: "cannot_share" });
});

Deno.test("when the database fails otherwise, answers 500 without details", async () => {
  const { services } = fakeServices({ share: new Error("connection reset") });
  const response = await handleUpdateLocation(post(BODY), services);

  assertEquals(response.status, 500);
  assertEquals(await response.json(), { error: "internal" });
  assertEquals(response.headers.get("Access-Control-Allow-Origin"), "*");
});
