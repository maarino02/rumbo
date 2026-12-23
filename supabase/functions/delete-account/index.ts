// Entry point of the delete-account Edge Function: connects the handler to Supabase. The
// logic and its tests live in handler.ts.
//
// verify_jwt is off for this function (supabase/config.jsonc): the platform check only
// understands the legacy JWT keys, so the handler verifies the user with getClaims().

import { createClient } from "@supabase/supabase-js";
import { handleDeleteAccount, type Services } from "./handler.ts";

// The secret key has the role service_role: it can delete users with the Auth admin API
// and objects from Storage. Supabase gives the keys as JSON: {"default": "sb_secret_..."}.
// It is used only for the user of the token, never for an id that comes from the request.
const admin = createClient(
  requireEnv("SUPABASE_URL"),
  JSON.parse(requireEnv("SUPABASE_SECRET_KEYS")).default as string,
  { auth: { persistSession: false, autoRefreshToken: false } },
);

const services: Services = {
  async userIdOf(authorization) {
    const token = authorization.slice("Bearer ".length);
    // Verifies the signature of the token (and that it has not expired) before trusting
    // its claims.
    const { data, error } = await admin.auth.getClaims(token);
    if (error !== null || data?.claims.role !== "authenticated") return null;
    return data.claims.sub ?? null;
  },
  async deleteAvatar(userId) {
    // Removing a path that does not exist succeeds with an empty list.
    const { error } = await admin.storage.from("avatars").remove([`${userId}/avatar`]);
    if (error) throw error;
  },
  async deleteUser(userId) {
    const { error } = await admin.auth.admin.deleteUser(userId);
    // 404: already deleted, by an earlier request that did not get its answer.
    if (error && error.status !== 404) throw error;
  },
};

Deno.serve((request) => handleDeleteAccount(request, services));

function requireEnv(name: string): string {
  const value = Deno.env.get(name);
  if (!value) throw new Error(`${name} is not set`);
  return value;
}
