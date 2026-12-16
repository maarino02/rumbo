// The text of each notification, in Spanish like the rest of the interface. It has no
// dates or times: the server does not know the time zone of the person who reads it.

export type PollKind = "date" | "place";

// A row of claim_notifications().
export interface ClaimedNotification {
  id: string;
  event_id: string;
  event_title: string;
  kind: "poll_opened" | "poll_closed" | "member_joined";
  // Only for polls.
  poll_kind: PollKind | null;
  has_winner: boolean;
  // Only for member_joined.
  actor_name: string | null;
  // Firebase Installation IDs of the recipient.
  devices: string[];
}

const DECIDED: Record<PollKind, string> = { date: "fecha", place: "sitio" };
const WITH_ARTICLE: Record<PollKind, string> = { date: "la fecha", place: "el sitio" };
const OF_THE: Record<PollKind, string> = { date: "de la fecha", place: "del sitio" };

// The title of the notification is the title of the event; this is the line below it.
export function messageBody(notification: ClaimedNotification): string {
  const pollKind = notification.poll_kind ?? "date";
  switch (notification.kind) {
    case "member_joined":
      return `${notification.actor_name} se ha unido`;
    case "poll_opened":
      return `Vota ${WITH_ARTICLE[pollKind]}`;
    case "poll_closed":
      return notification.has_winner
        ? `Ya hay ${DECIDED[pollKind]}`
        : `La votación ${OF_THE[pollKind]} ha terminado sin votos`;
  }
}
