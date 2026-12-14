import { assertEquals } from "@std/assert";
import { fetchRoute, parseRoute, type Point, type TravelMode } from "./ors.ts";

const FROM: Point = { lat: 40.42, lng: -3.71 };
const TO: Point = { lat: 40.4168, lng: -3.7038 };

// A fake fetch that records the request and answers with the given response, or throws.
function fakeFetch(answer: Response | Error) {
  const requests: { url: string; init: RequestInit }[] = [];
  const fetchFn = ((url: string, init: RequestInit) => {
    requests.push({ url, init });
    return answer instanceof Error ? Promise.reject(answer) : Promise.resolve(answer);
  }) as typeof fetch;
  return { fetchFn, requests };
}

function orsAnswer(summary: unknown): Response {
  return Response.json({ routes: [{ summary }] });
}

Deno.test("asks for the profile of each travel mode", async () => {
  const profiles: Record<TravelMode, string> = {
    walking: "foot-walking",
    cycling: "cycling-regular",
    driving: "driving-car",
  };
  for (const [mode, profile] of Object.entries(profiles)) {
    const { fetchFn, requests } = fakeFetch(orsAnswer({ distance: 1, duration: 1 }));
    await fetchRoute(fetchFn, "ors-key", mode as TravelMode, FROM, TO);
    assertEquals(
      requests[0].url,
      `https://api.heigit.org/openrouteservice/v2/directions/${profile}`,
    );
  }
});

Deno.test("sends the key and the coordinates as [longitude, latitude]", async () => {
  const { fetchFn, requests } = fakeFetch(orsAnswer({ distance: 1, duration: 1 }));
  await fetchRoute(fetchFn, "ors-key", "walking", FROM, TO);

  const { init } = requests[0];
  assertEquals(init.method, "POST");
  assertEquals(new Headers(init.headers).get("Authorization"), "ors-key");
  assertEquals(JSON.parse(init.body as string), {
    coordinates: [[-3.71, 40.42], [-3.7038, 40.4168]],
  });
  assertEquals(init.signal instanceof AbortSignal, true);
});

Deno.test("reads distance and duration, rounded to whole metres and seconds", async () => {
  const { fetchFn } = fakeFetch(orsAnswer({ distance: 1499.6, duration: 1100.4 }));
  assertEquals(await fetchRoute(fetchFn, "ors-key", "walking", FROM, TO), {
    distanceM: 1500,
    etaS: 1100,
  });
});

Deno.test("a summary without distance and duration means the attendee is there", () => {
  assertEquals(parseRoute({ routes: [{ summary: {} }] }), { distanceM: 0, etaS: 0 });
});

Deno.test("without a readable summary there is no route", () => {
  const unreadable = [
    null,
    {},
    { routes: [] },
    { routes: [{}] },
    { routes: [{ summary: { distance: "1" } }] },
  ];
  for (const body of unreadable) {
    assertEquals(parseRoute(body), null, JSON.stringify(body));
  }
});

Deno.test("an error answer means no route", async () => {
  for (const status of [400, 403, 404, 429, 500]) {
    const { fetchFn } = fakeFetch(Response.json({ error: { code: 2010 } }, { status }));
    assertEquals(await fetchRoute(fetchFn, "ors-key", "walking", FROM, TO), null, `${status}`);
  }
});

Deno.test("a network failure or a timeout means no route", async () => {
  for (const error of [new TypeError("network"), new DOMException("timed out", "TimeoutError")]) {
    const { fetchFn } = fakeFetch(error);
    assertEquals(await fetchRoute(fetchFn, "ors-key", "walking", FROM, TO), null, error.message);
  }
});
