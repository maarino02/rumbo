// Sends the notifications that are waiting in the database (ADR-0005). A scheduled job
// calls it, never the app: it does not act for a user, so the caller proves who it is
// with a secret of its own.
//
// The services are passed in, so the tests run without a network or a database.

import type { Push, PushResult } from "./fcm.ts";
import { type ClaimedNotification, messageBody } from "./messages.ts";

export interface Services {
  // Takes the waiting notifications: nobody else gets them for five minutes.
  claim(): Promise<ClaimedNotification[]>;
  send(installationId: string, push: Push): Promise<PushResult>;
  // done: notifications that need no other try. The rest are taken again later.
  finish(done: string[], goneDevices: string[]): Promise<void>;
}

export interface Config {
  jobSecret: string;
  // Address of the web app, without a trailing slash.
  webUrl: string | null;
}

export async function handleSendNotifications(
  request: Request,
  services: Services,
  config: Config,
): Promise<Response> {
  if (request.method !== "POST") {
    return Response.json({ error: "method_not_allowed" }, { status: 405 });
  }
  if (!(await isSameSecret(request.headers.get("x-job-secret") ?? "", config.jobSecret))) {
    return Response.json({ error: "unauthorized" }, { status: 401 });
  }

  try {
    const notifications = await services.claim();
    const outcomes = await Promise.all(
      notifications.map((notification) => deliver(notification, services, config.webUrl)),
    );
    const done = outcomes.filter((outcome) => outcome.done).map((outcome) => outcome.id);
    if (notifications.length > 0) {
      await services.finish(done, outcomes.flatMap((outcome) => outcome.goneDevices));
    }
    return Response.json({ claimed: notifications.length, done: done.length });
  } catch (error) {
    console.error(`send-notifications failed: ${error}`);
    return Response.json({ error: "internal" }, { status: 500 });
  }
}

// The page of the app that a notification opens: the chat for new messages, the invitation
// to the new event for a repetition, and the event for the rest.
function pathOf(notification: ClaimedNotification): string {
  const event = `/events/${notification.event_id}`;
  switch (notification.kind) {
    case "chat_message":
      return `${event}/chat`;
    case "event_repeated":
      // The recipient is not a member of the new event: the app asks for its invitation.
      return `/join/${notification.repeat_id}`;
    default:
      return event;
  }
}

// Sends a notification to every device of its recipient. It is done when one device got
// it, or when none is worth another try. If one got it and another failed, trying again
// would repeat it on the first.
async function deliver(
  notification: ClaimedNotification,
  services: Services,
  webUrl: string | null,
): Promise<{ id: string; done: boolean; goneDevices: string[] }> {
  const push: Push = {
    id: notification.id,
    eventId: notification.event_id,
    kind: notification.kind,
    repeatId: notification.repeat_id,
    title: notification.event_title,
    body: messageBody(notification),
    link: webUrl?.startsWith("https://") ? `${webUrl}${pathOf(notification)}` : null,
    expiresInS: notification.expires_in_s,
  };
  const results = await Promise.all(
    notification.devices.map((device) => services.send(device, push)),
  );
  return {
    id: notification.id,
    done: results.includes("sent") || !results.includes("retry"),
    goneDevices: notification.devices.filter((_, i) => results[i] === "gone"),
  };
}

// Compares digests instead of the secrets: how long it takes says nothing about how many
// characters were right.
async function isSameSecret(given: string, expected: string): Promise<boolean> {
  const [a, b] = await Promise.all([digest(given), digest(expected)]);
  return a.every((byte, i) => byte === b[i]);
}

async function digest(text: string): Promise<Uint8Array> {
  const bytes = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return new Uint8Array(bytes);
}
