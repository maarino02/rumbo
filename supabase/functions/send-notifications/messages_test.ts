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
