// Client for the Firebase Cloud Messaging HTTP v1 API: sends one notification to one
// device.

export interface Push {
  // Identifies the notification, so that a repeated one replaces the first.
  id: string;
  eventId: string;
  // The kind of notification, so that the app knows which screen to open.
  kind: string;
  // The new event of a repetition, whose invitation the app asks for.
  repeatId: string | null;
  title: string;
  body: string;
  // Page to open on the web. FCM only takes https, so there is none when testing locally.
  link: string | null;
  // Seconds until it is of no use, or null if the usual limit is enough.
  expiresInS: number | null;
}

// gone: the installation no longer exists and its row can be deleted.
// retry: the service or the credentials failed; the same push may work later.
// rejected: the push itself is wrong; sending it again would fail again.
export type PushResult = "sent" | "gone" | "retry" | "rejected";

export const PUSH_TIMEOUT_MS = 10_000;

// A phone that is off for longer than this does not get the push: the same limit that
// claim_notifications() sets for sending it.
const TIME_TO_LIVE_S = 3600;

// Never throws: one device that fails must not stop the others.
export async function sendPush(
  fetchFn: typeof fetch,
  projectId: string,
  getAccessToken: () => Promise<string>,
  installationId: string,
  push: Push,
): Promise<PushResult> {
  try {
    const response = await fetchFn(
      `https://fcm.googleapis.com/v1/projects/${projectId}/messages:send`,
      {
        method: "POST",
        headers: {
          "Authorization": `Bearer ${await getAccessToken()}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({ message: buildMessage(installationId, push) }),
        signal: AbortSignal.timeout(PUSH_TIMEOUT_MS),
      },
    );
    const answer = await response.text();
    if (response.ok) return "sent";

    const result = resultOfError(response.status, answer);
    // A device that is gone is routine: someone uninstalled the app.
    if (result !== "gone") console.error(`FCM answered ${response.status}: ${answer}`);
    return result;
  } catch (error) {
    console.error(`FCM could not be reached: ${error}`);
    return "retry";
  }
}

export function buildMessage(installationId: string, push: Push) {
  const timeToLive = Math.min(push.expiresInS ?? TIME_TO_LIVE_S, TIME_TO_LIVE_S);
  return {
    fid: installationId,
    notification: { title: push.title, body: push.body },
    // What the app needs to open the event, or its chat.
    // FCM only takes strings in data: a missing value is left out.
    data: {
      event_id: push.eventId,
      kind: push.kind,
      ...(push.repeatId === null ? {} : { repeat_id: push.repeatId }),
    },
    android: {
      priority: "HIGH",
      ttl: `${timeToLive}s`,
      notification: { tag: push.id },
    },
    webpush: {
      headers: { TTL: `${timeToLive}` },
      notification: { tag: push.id },
      ...(push.link === null ? {} : { fcm_options: { link: push.link } }),
    },
  };
}

// Only UNREGISTERED deletes the device. Any other 404, such as a wrong project id, says
// nothing about it: deleting on every 404 would empty the table after a mistake in the
// configuration.
function resultOfError(status: number, answer: string): PushResult {
  if (status === 404 && fcmErrorCode(answer) === "UNREGISTERED") return "gone";
  if (status === 400) return "rejected";
  return "retry";
}

// error.details holds objects of several types; the one of FCM has an errorCode.
function fcmErrorCode(answer: string): string | null {
  try {
    const details = JSON.parse(answer)?.error?.details;
    if (!Array.isArray(details)) return null;
    return details.find((detail) => typeof detail?.errorCode === "string")?.errorCode ?? null;
  } catch {
    return null;
  }
}
