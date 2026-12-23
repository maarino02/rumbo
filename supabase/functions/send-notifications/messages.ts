// The text of each notification, in Spanish like the rest of the interface. It has no
// dates or times: the server does not know the time zone of the person who reads it.

export type PollKind = "date" | "place";

// A row of claim_notifications().
export interface ClaimedNotification {
  id: string;
  event_id: string;
  event_title: string;
  kind:
    | "poll_opened"
    | "poll_closed"
    | "member_joined"
    | "event_changed"
    | "event_cancelled"
    | "event_reminder"
    | "chat_message"
    | "event_repeated";
  // Only for polls.
  poll_kind: PollKind | null;
  has_winner: boolean;
  // Only for member_joined.
  actor_name: string | null;
  // Only for event_changed: one of them, or both.
  date_changed: boolean;
  place_changed: boolean;
  // Seconds until it is of no use, or null if it has no such moment.
  expires_in_s: number | null;
  // Only for event_repeated: the new event. event_id is the old one.
  repeat_id: string | null;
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
    case "event_changed":
      if (notification.date_changed && notification.place_changed) {
        return "Han cambiado la fecha y el sitio";
      }
      return notification.date_changed ? "Ha cambiado la fecha o la hora" : "Ha cambiado el sitio";
    case "event_cancelled":
      return "Se ha cancelado";
    case "event_reminder":
      // Not how long is left: the phone may get it later.
      return "Empieza pronto. Ya puedes compartir tu ubicación";
    case "chat_message":
      // One for all the messages until the chat is opened, and without their text: it
      // would go through the servers of Firebase.
      return "Mensajes nuevos en el chat";
    case "event_repeated":
      // The title is the one of the new event. No date, as in the other texts.
      return "Se repite. ¿Te apuntas?";
    default:
      // A kind added to the database after this version was deployed.
      return "Hay novedades";
  }
}
