import { assertEquals } from "@std/assert";
import { type ClaimedNotification, messageBody } from "./messages.ts";

function bodyOf(values: Partial<ClaimedNotification>): string {
  return messageBody({
    id: "n1",
    event_id: "e1",
    event_title: "Cena",
    kind: "poll_opened",
    poll_kind: null,
    has_winner: false,
    actor_name: null,
    date_changed: false,
    place_changed: false,
    expires_in_s: null,
    repeat_id: null,
    devices: [],
    ...values,
  });
}

Deno.test("says who joined", () => {
  assertEquals(bodyOf({ kind: "member_joined", actor_name: "Luis" }), "Luis se ha unido");
});

Deno.test("asks to vote in a new poll", () => {
  assertEquals(bodyOf({ kind: "poll_opened", poll_kind: "date" }), "Vota la fecha");
  assertEquals(bodyOf({ kind: "poll_opened", poll_kind: "place" }), "Vota el sitio");
});

Deno.test("says that a poll has a result", () => {
  const closed = { kind: "poll_closed", has_winner: true } as const;
  assertEquals(bodyOf({ ...closed, poll_kind: "date" }), "Ya hay fecha");
  assertEquals(bodyOf({ ...closed, poll_kind: "place" }), "Ya hay sitio");
});

Deno.test("says that a poll ended without votes", () => {
  const closed = { kind: "poll_closed", has_winner: false } as const;
  assertEquals(
    bodyOf({ ...closed, poll_kind: "date" }),
    "La votación de la fecha ha terminado sin votos",
  );
  assertEquals(
    bodyOf({ ...closed, poll_kind: "place" }),
    "La votación del sitio ha terminado sin votos",
  );
});

Deno.test("says what changed in the event", () => {
  const kind = "event_changed";
  assertEquals(bodyOf({ kind, date_changed: true }), "Ha cambiado la fecha o la hora");
  assertEquals(bodyOf({ kind, place_changed: true }), "Ha cambiado el sitio");
  assertEquals(
    bodyOf({ kind, date_changed: true, place_changed: true }),
    "Han cambiado la fecha y el sitio",
  );
});

Deno.test("says that the event was cancelled", () => {
  assertEquals(bodyOf({ kind: "event_cancelled" }), "Se ha cancelado");
});

Deno.test("reminds without saying how long is left", () => {
  assertEquals(
    bodyOf({ kind: "event_reminder", expires_in_s: 3000 }),
    "Empieza pronto. Ya puedes compartir tu ubicación",
  );
});

Deno.test("tells about new messages without their text", () => {
  assertEquals(bodyOf({ kind: "chat_message" }), "Mensajes nuevos en el chat");
});

Deno.test("invites to the repetition without saying when", () => {
  assertEquals(
    bodyOf({ kind: "event_repeated", repeat_id: "e2" }),
    "Se repite. ¿Te apuntas?",
  );
});

Deno.test("still says something about a kind it does not know", () => {
  const kind = "added_later" as ClaimedNotification["kind"];
  assertEquals(bodyOf({ kind }), "Hay novedades");
});
