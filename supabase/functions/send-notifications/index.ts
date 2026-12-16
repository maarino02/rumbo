// Entry point of the send-notifications Edge Function: connects the handler to Supabase
// and to Firebase Cloud Messaging. The logic and its tests live in the other files.
//
// verify_jwt is off for this function (supabase/config.jsonc): the caller is a job of the
// database, not a user, and the handler checks its secret.

import { createClient } from "@supabase/supabase-js";
import { JWT } from "google-auth-library";
import { sendPush } from "./fcm.ts";
import { handleSendNotifications, type Services } from "./handler.ts";

// Local: supabase/functions/.env. Hosted: supabase secrets set.
const config = {
  jobSecret: requireEnv("NOTIFICATIONS_JOB_SECRET"),
  webUrl: Deno.env.get("WEB_URL") ?? null,
};
// The JSON key of a service account that can only send messages.
const serviceAccount = JSON.parse(requireEnv("FCM_SERVICE_ACCOUNT")) as {
  project_id: string;
  client_email: string;
  private_key: string;
};

// The secret key has the role service_role, which here can only call the two functions
// below: it has no privileges on the tables.
const database = createClient(
  requireEnv("SUPABASE_URL"),
  JSON.parse(requireEnv("SUPABASE_SECRET_KEYS")).default as string,
  { auth: { persistSession: false, autoRefreshToken: false } },
);

// Exchanges the key for access tokens that last an hour, and keeps the current one.
const googleAuth = new JWT({
  email: serviceAccount.client_email,
  key: serviceAccount.private_key,
  scopes: ["https://www.googleapis.com/auth/firebase.messaging"],
});

async function getAccessToken(): Promise<string> {
  const { token } = await googleAuth.getAccessToken();
  if (!token) throw new Error("Google did not give an access token");
  return token;
}

const services: Services = {
  async claim() {
    const { data, error } = await database.rpc("claim_notifications");
    if (error) throw new Error(`claim_notifications: ${error.message}`);
    return data;
  },
  send: (installationId, push) =>
    sendPush(fetch, serviceAccount.project_id, getAccessToken, installationId, push),
  async finish(done, goneDevices) {
    const { error } = await database.rpc("finish_notifications", {
      done,
      gone_devices: goneDevices,
    });
    if (error) throw new Error(`finish_notifications: ${error.message}`);
  },
};

Deno.serve((request) => handleSendNotifications(request, services, config));

function requireEnv(name: string): string {
  const value = Deno.env.get(name);
  if (!value) throw new Error(`${name} is not set`);
  return value;
}
