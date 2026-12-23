import { assertEquals } from "@std/assert";
import { buildMessage, type Push, sendPush } from "./fcm.ts";

const PUSH: Push = {
  id: "n1",
  eventId: "e1",
  kind: "poll_opened",
  repeatId: null,
  title: "Cena",
  body: "Vota la fecha",
  link: "https://rumbo.test/events/e1",
  expiresInS: null,
};

function send(answer: () => Promise<Response>, token = () => Promise.resolve("token")) {
  return sendPush(answer as typeof fetch, "project", token, "device", PUSH);
}

// An error as FCM writes it, with the type of detail that carries its own code.
function fcmError(status: number, errorCode: string) {
  return () =>
    Promise.resolve(Response.json({
      error: {
        code: status,
        details: [
          { "@type": "type.googleapis.com/google.rpc.Help" },
          { "@type": "type.googleapis.com/google.firebase.fcm.v1.FcmError", errorCode },
        ],
      },
    }, { status }));
}

Deno.test("sends the message to the project with the access token", async () => {
  const requests: Request[] = [];
  const fetchFn = ((url: string, init: RequestInit) => {
    requests.push(new Request(url, init));
    return Promise.resolve(Response.json({ name: "projects/project/messages/1" }));
  }) as typeof fetch;

  const result = await sendPush(
    fetchFn,
    "project",
    () => Promise.resolve("token"),
    "device",
    PUSH,
  );

  assertEquals(result, "sent");
  assertEquals(requests.length, 1);
  assertEquals(requests[0].method, "POST");
  assertEquals(
    requests[0].url,
    "https://fcm.googleapis.com/v1/projects/project/messages:send",
  );
  assertEquals(requests[0].headers.get("Authorization"), "Bearer token");
  assertEquals(await requests[0].json(), { message: buildMessage("device", PUSH) });
});

Deno.test("builds a message that expires and replaces a repeated one", () => {
  assertEquals(buildMessage("device", PUSH), {
    fid: "device",
    notification: { title: "Cena", body: "Vota la fecha" },
    data: { event_id: "e1", kind: "poll_opened" },
    android: { priority: "HIGH", ttl: "3600s", notification: { tag: "n1" } },
    webpush: {
      headers: { TTL: "3600" },
      notification: { tag: "n1" },
      fcm_options: { link: "https://rumbo.test/events/e1" },
    },
  });
});

Deno.test("expires earlier when it is of no use after a while", () => {
  for (const [expiresInS, seconds] of [[1500, 1500], [0, 0], [7200, 3600]]) {
    const message = buildMessage("device", { ...PUSH, expiresInS });
    assertEquals(message.android.ttl, `${seconds}s`);
    assertEquals(message.webpush.headers.TTL, `${seconds}`);
  }
});

Deno.test("carries the new event of a repetition", () => {
  const message = buildMessage("device", {
    ...PUSH,
    kind: "event_repeated",
    repeatId: "e2",
  });
  assertEquals(message.data, { event_id: "e1", kind: "event_repeated", repeat_id: "e2" });
});

Deno.test("leaves the link out when there is none", () => {
  const message = buildMessage("device", { ...PUSH, link: null });
  assertEquals("fcm_options" in message.webpush, false);
});

Deno.test("reports a device that is gone", async () => {
  assertEquals(await send(fcmError(404, "UNREGISTERED")), "gone");
});

Deno.test("a 404 about something else does not blame the device", async () => {
  assertEquals(await send(fcmError(404, "OTHER")), "retry");
  assertEquals(
    await send(() => Promise.resolve(new Response("<html>Not found</html>", { status: 404 }))),
    "retry",
  );
});

Deno.test("does not repeat a message that FCM rejects", async () => {
  assertEquals(await send(fcmError(400, "INVALID_ARGUMENT")), "rejected");
});

Deno.test("tries again later after a limit, a failure or bad credentials", async () => {
  for (const status of [401, 403, 429, 500, 503]) {
    assertEquals(await send(fcmError(status, "ANY")), "retry", `status ${status}`);
  }
});

Deno.test("tries again later without a network or an access token", async () => {
  assertEquals(await send(() => Promise.reject(new TypeError("no network"))), "retry");
  assertEquals(
    await send(
      () => Promise.resolve(Response.json({})),
      () => Promise.reject(new Error("invalid_grant")),
    ),
    "retry",
  );
});
