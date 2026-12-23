import { assertEquals } from "@std/assert";
import type { Push, PushResult } from "./fcm.ts";
import { handleSendNotifications, type Services } from "./handler.ts";
import type { ClaimedNotification } from "./messages.ts";

const CONFIG = { jobSecret: "job-secret", webUrl: "https://rumbo.test" };

function notification(id: string, devices: string[]): ClaimedNotification {
  return {
    id,
    event_id: "e1",
    event_title: "Cena",
    kind: "poll_opened",
    poll_kind: "date",
    has_winner: false,
    actor_name: null,
    date_changed: false,
    place_changed: false,
    expires_in_s: null,
    repeat_id: null,
    devices,
  };
}

// A fake backend that records every call. results has the answer of each device; the ones
// that are not there get the push.
function fakeServices(options: {
  waiting?: ClaimedNotification[] | Error;
  results?: Record<string, PushResult>;
  finish?: Error;
} = {}) {
  const calls = {
    claim: 0,
    send: [] as { device: string; push: Push }[],
    finish: [] as { done: string[]; goneDevices: string[] }[],
  };
  const services: Services = {
    claim() {
      calls.claim++;
      const waiting = options.waiting ?? [];
      return waiting instanceof Error ? Promise.reject(waiting) : Promise.resolve(waiting);
    },
    send(device, push) {
      calls.send.push({ device, push });
      return Promise.resolve(options.results?.[device] ?? "sent");
    },
    finish(done, goneDevices) {
      calls.finish.push({ done, goneDevices });
      return options.finish ? Promise.reject(options.finish) : Promise.resolve();
    },
  };
  return { services, calls };
}

function post(secret: string | null = CONFIG.jobSecret): Request {
  return new Request("http://localhost/send-notifications", {
    method: "POST",
    headers: secret === null ? {} : { "x-job-secret": secret },
  });
}

// Who can call it --------------------------------------------------------------------------

Deno.test("rejects methods other than POST", async () => {
  const { services, calls } = fakeServices();
  const request = new Request("http://localhost/", {
    headers: { "x-job-secret": CONFIG.jobSecret },
  });
  assertEquals((await handleSendNotifications(request, services, CONFIG)).status, 405);
  assertEquals(calls.claim, 0);
});

Deno.test("rejects a missing or wrong secret without taking anything", async () => {
  const { services, calls } = fakeServices({ waiting: [notification("n1", ["phone"])] });
  for (const secret of [null, "", "job-secre", "job-secret-2"]) {
    const response = await handleSendNotifications(post(secret), services, CONFIG);
    assertEquals(response.status, 401, `secret ${secret}`);
  }
  assertEquals(calls.claim, 0);
});

// Sending ----------------------------------------------------------------------------------

Deno.test("sends each notification to every device of its recipient", async () => {
  const { services, calls } = fakeServices({
    waiting: [notification("n1", ["phone", "browser"]), notification("n2", ["tablet"])],
  });
  const response = await handleSendNotifications(post(), services, CONFIG);

  assertEquals(response.status, 200);
  assertEquals(await response.json(), { claimed: 2, done: 2 });
  assertEquals(calls.send.map(({ device, push }) => [device, push.id]), [
    ["phone", "n1"],
    ["browser", "n1"],
    ["tablet", "n2"],
  ]);
  assertEquals(calls.send[0].push, {
    id: "n1",
    eventId: "e1",
    kind: "poll_opened",
    repeatId: null,
    title: "Cena",
    body: "Vota la fecha",
    link: "https://rumbo.test/events/e1",
    expiresInS: null,
  });
  assertEquals(calls.finish, [{ done: ["n1", "n2"], goneDevices: [] }]);
});

Deno.test("a reminder expires when the event starts", async () => {
  const reminder: ClaimedNotification = {
    ...notification("n1", ["phone"]),
    kind: "event_reminder",
    poll_kind: null,
    expires_in_s: 3000,
  };
  const { services, calls } = fakeServices({ waiting: [reminder] });
  await handleSendNotifications(post(), services, CONFIG);
  assertEquals(calls.send[0].push.expiresInS, 3000);
});

Deno.test("new messages open the chat", async () => {
  const chat: ClaimedNotification = {
    ...notification("n1", ["phone"]),
    kind: "chat_message",
    poll_kind: null,
  };
  const { services, calls } = fakeServices({ waiting: [chat] });
  await handleSendNotifications(post(), services, CONFIG);
  assertEquals(calls.send[0].push.kind, "chat_message");
  assertEquals(calls.send[0].push.link, "https://rumbo.test/events/e1/chat");
});

Deno.test("a repetition opens the invitation to the new event", async () => {
  const repeated: ClaimedNotification = {
    ...notification("n1", ["phone"]),
    kind: "event_repeated",
    poll_kind: null,
    repeat_id: "e2",
  };
  const { services, calls } = fakeServices({ waiting: [repeated] });
  await handleSendNotifications(post(), services, CONFIG);
  assertEquals(calls.send[0].push.repeatId, "e2");
  assertEquals(calls.send[0].push.link, "https://rumbo.test/join/e2");
});

Deno.test("has no link without an https address", async () => {
  for (const webUrl of [null, "http://localhost:3000"]) {
    const { services, calls } = fakeServices({ waiting: [notification("n1", ["phone"])] });
    await handleSendNotifications(post(), services, { ...CONFIG, webUrl });
    assertEquals(calls.send[0].push.link, null);
  }
});

Deno.test("writes nothing when nothing is waiting", async () => {
  const { services, calls } = fakeServices();
  const response = await handleSendNotifications(post(), services, CONFIG);
  assertEquals(await response.json(), { claimed: 0, done: 0 });
  assertEquals(calls.finish, []);
});

// What counts as done ----------------------------------------------------------------------

Deno.test("is done with someone who has no devices", async () => {
  const { services, calls } = fakeServices({ waiting: [notification("n1", [])] });
  await handleSendNotifications(post(), services, CONFIG);
  assertEquals(calls.finish, [{ done: ["n1"], goneDevices: [] }]);
});

Deno.test("leaves a notification for later when its device can be tried again", async () => {
  const { services, calls } = fakeServices({
    waiting: [notification("n1", ["phone"]), notification("n2", ["tablet"])],
    results: { phone: "retry" },
  });
  const response = await handleSendNotifications(post(), services, CONFIG);
  assertEquals(await response.json(), { claimed: 2, done: 1 });
  assertEquals(calls.finish, [{ done: ["n2"], goneDevices: [] }]);
});

Deno.test("one device is enough: trying again would repeat it there", async () => {
  const { services, calls } = fakeServices({
    waiting: [notification("n1", ["phone", "browser"])],
    results: { browser: "retry" },
  });
  await handleSendNotifications(post(), services, CONFIG);
  assertEquals(calls.finish, [{ done: ["n1"], goneDevices: [] }]);
});

Deno.test("deletes the devices that are gone, and only those", async () => {
  const { services, calls } = fakeServices({
    waiting: [notification("n1", ["old", "browser"]), notification("n2", ["older"])],
    results: { old: "gone", browser: "retry", older: "gone" },
  });
  await handleSendNotifications(post(), services, CONFIG);
  assertEquals(calls.finish, [{ done: ["n2"], goneDevices: ["old", "older"] }]);
});

Deno.test("does not repeat a notification that was rejected", async () => {
  const { services, calls } = fakeServices({
    waiting: [notification("n1", ["phone"])],
    results: { phone: "rejected" },
  });
  await handleSendNotifications(post(), services, CONFIG);
  assertEquals(calls.finish, [{ done: ["n1"], goneDevices: [] }]);
});

// Failures of the database -----------------------------------------------------------------

Deno.test("answers 500 without details when the database fails", async () => {
  for (
    const options of [
      { waiting: new Error("connection refused") },
      { waiting: [notification("n1", ["phone"])], finish: new Error("connection refused") },
    ]
  ) {
    const { services } = fakeServices(options);
    const response = await handleSendNotifications(post(), services, CONFIG);
    assertEquals(response.status, 500);
    assertEquals(await response.json(), { error: "internal" });
  }
});
