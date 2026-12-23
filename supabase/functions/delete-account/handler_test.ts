import { assertEquals } from "@std/assert";
import { handleDeleteAccount, type Services } from "./handler.ts";

const USER_ID = "11111111-1111-1111-1111-111111111111";

// A fake backend that records every call, in order. Each option sets one answer.
function fakeServices(options: {
  userId?: string | null | Error;
  deleteAvatar?: Error;
  deleteUser?: Error;
} = {}) {
  const calls: string[] = [];
  const services: Services = {
    userIdOf(authorization) {
      calls.push(`userIdOf ${authorization}`);
      const userId = options.userId === undefined ? USER_ID : options.userId;
      return userId instanceof Error ? Promise.reject(userId) : Promise.resolve(userId);
    },
    deleteAvatar(userId) {
      calls.push(`deleteAvatar ${userId}`);
      return options.deleteAvatar ? Promise.reject(options.deleteAvatar) : Promise.resolve();
    },
    deleteUser(userId) {
      calls.push(`deleteUser ${userId}`);
      return options.deleteUser ? Promise.reject(options.deleteUser) : Promise.resolve();
    },
  };
  return { services, calls };
}

function post(authorization: string | null = "Bearer user-jwt", body?: unknown): Request {
  const headers = new Headers();
  if (authorization !== null) headers.set("Authorization", authorization);
  return new Request("http://localhost/delete-account", {
    method: "POST",
    headers,
    body: body === undefined ? undefined : JSON.stringify(body),
  });
}

// Methods and CORS -------------------------------------------------------------------------

Deno.test("answers the browser preflight with the CORS headers", async () => {
  const { services, calls } = fakeServices();
  const response = await handleDeleteAccount(
    new Request("http://localhost/delete-account", { method: "OPTIONS" }),
    services,
  );
  assertEquals(response.status, 204);
  assertEquals(response.headers.get("Access-Control-Allow-Origin"), "*");
  assertEquals(response.headers.get("Access-Control-Allow-Methods"), "POST, OPTIONS");
  assertEquals(calls, []);
});

Deno.test("rejects methods other than POST, and deletes nothing", async () => {
  for (const method of ["GET", "DELETE"]) {
    const { services, calls } = fakeServices();
    const response = await handleDeleteAccount(
      new Request("http://localhost/delete-account", {
        method,
        headers: { Authorization: "Bearer user-jwt" },
      }),
      services,
    );
    assertEquals(response.status, 405, method);
    assertEquals(calls, []);
  }
});

// Authentication ---------------------------------------------------------------------------

Deno.test("without a bearer token, answers 401 and calls nothing", async () => {
  for (const authorization of [null, "sb_publishable_key", "Basic abc"]) {
    const { services, calls } = fakeServices();
    const response = await handleDeleteAccount(post(authorization), services);
    assertEquals(response.status, 401, `Authorization: ${authorization}`);
    assertEquals(await response.json(), { error: "unauthorized" });
    // Even errors carry the CORS headers, or the browser hides them from the app.
    assertEquals(response.headers.get("Access-Control-Allow-Origin"), "*");
    assertEquals(calls, []);
  }
});

Deno.test("with a token that is not of a signed-in user, answers 401 and deletes nothing", async () => {
  const { services, calls } = fakeServices({ userId: null });
  const response = await handleDeleteAccount(post(), services);
  assertEquals(response.status, 401);
  assertEquals(calls, ["userIdOf Bearer user-jwt"]);
});

// Deleting ---------------------------------------------------------------------------------

Deno.test("deletes the photo and then the user of the token", async () => {
  const { services, calls } = fakeServices();
  const response = await handleDeleteAccount(post(), services);

  assertEquals(response.status, 204);
  assertEquals(response.headers.get("Access-Control-Allow-Origin"), "*");
  assertEquals(calls, [
    "userIdOf Bearer user-jwt",
    `deleteAvatar ${USER_ID}`,
    `deleteUser ${USER_ID}`,
  ]);
});

Deno.test("ignores an id in the body: only the token says who is deleted", async () => {
  const { services, calls } = fakeServices();
  await handleDeleteAccount(
    post("Bearer user-jwt", { user_id: "22222222-2222-2222-2222-222222222222" }),
    services,
  );
  assertEquals(calls.slice(1), [`deleteAvatar ${USER_ID}`, `deleteUser ${USER_ID}`]);
});

Deno.test("when the photo cannot be deleted, keeps the user and answers 500", async () => {
  const { services, calls } = fakeServices({ deleteAvatar: new Error("storage down") });
  const response = await handleDeleteAccount(post(), services);

  assertEquals(response.status, 500);
  assertEquals(await response.json(), { error: "internal" });
  assertEquals(calls.includes(`deleteUser ${USER_ID}`), false);
});

Deno.test("when the user cannot be deleted, answers 500 without details", async () => {
  const { services } = fakeServices({ deleteUser: new Error("connection reset") });
  const response = await handleDeleteAccount(post(), services);

  assertEquals(response.status, 500);
  assertEquals(await response.json(), { error: "internal" });
  assertEquals(response.headers.get("Access-Control-Allow-Origin"), "*");
});

Deno.test("when checking the token fails, answers 500 and deletes nothing", async () => {
  const { services, calls } = fakeServices({ userId: new Error("auth down") });
  const response = await handleDeleteAccount(post(), services);

  assertEquals(response.status, 500);
  assertEquals(calls, ["userIdOf Bearer user-jwt"]);
});
