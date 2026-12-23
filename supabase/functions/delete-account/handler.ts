// Deletes the account of the caller (ADR-0011): first their profile photo, then the user.
// Deleting the user deletes their data by cascade, and a trigger hands over the events they
// organized. Both steps need the secret key, which is never in the app.
//
// The services are passed in, so the tests run without a network or a database.

export interface Services {
  // The id of the signed-in user the token belongs to, or null if it is not valid or is
  // not of a signed-in user (the anon role).
  userIdOf(authorization: string): Promise<string | null>;
  // Deleting a photo that does not exist is not an error.
  deleteAvatar(userId: string): Promise<void>;
  // Deleting a user who no longer exists is not an error: a retry does no harm.
  deleteUser(userId: string): Promise<void>;
}

// Bearer tokens in a header, never cookies: any origin can call the function, but only
// with a token of its own user. The browser asks first with OPTIONS.
export const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

export async function handleDeleteAccount(
  request: Request,
  services: Services,
): Promise<Response> {
  if (request.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: CORS_HEADERS });
  }
  if (request.method !== "POST") {
    return json(405, { error: "method_not_allowed" });
  }

  const authorization = request.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) {
    return json(401, { error: "unauthorized" });
  }

  try {
    // The id always comes from the token, never from the body: nobody can delete someone
    // else.
    const userId = await services.userIdOf(authorization);
    if (userId === null) {
      return json(401, { error: "unauthorized" });
    }
    // The photo first: if deleting the user fails, the account stays without a photo and
    // can try again. In the other order, the photo of someone who no longer exists could
    // be left in Storage.
    await services.deleteAvatar(userId);
    await services.deleteUser(userId);
    return new Response(null, { status: 204, headers: CORS_HEADERS });
  } catch (error) {
    console.error(`delete-account failed: ${error}`);
    return json(500, { error: "internal" });
  }
}

function json(status: number, body: unknown): Response {
  return Response.json(body, { status, headers: CORS_HEADERS });
}
