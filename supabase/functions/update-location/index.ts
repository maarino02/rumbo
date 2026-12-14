// Entry point of the update-location Edge Function: connects the handler to Supabase
// and to the route service. The logic and its tests live in handler.ts and ors.ts.
//
// verify_jwt is off for this function (supabase/config.jsonc): the platform check only
// understands the legacy JWT keys, so the handler verifies the user with getClaims().

import { createClient } from "@supabase/supabase-js";
import { handleUpdateLocation, type Services } from "./handler.ts";
import { fetchRoute } from "./ors.ts";

const supabaseUrl = requireEnv("SUPABASE_URL");
// Supabase gives the publishable keys as JSON: {"default": "sb_publishable_..."}.
// Only the publishable key: with the JWT of the user it has their privileges and no
// more, and the policies apply.
const publishableKey = JSON.parse(requireEnv("SUPABASE_PUBLISHABLE_KEYS")).default as string;
// Local: supabase/functions/.env. Hosted: supabase secrets set ORS_API_KEY=...
const orsApiKey = Deno.env.get("ORS_API_KEY");
if (!orsApiKey) {
  console.error("ORS_API_KEY is not set: positions are saved without a route");
}

const services: Services = {
  forUser(authorization) {
    const token = authorization.slice("Bearer ".length);
    const client = createClient(supabaseUrl, publishableKey, {
      global: { headers: { Authorization: authorization } },
      auth: { persistSession: false, autoRefreshToken: false },
    });
    return {
      async isSignedIn() {
        const { data, error } = await client.auth.getClaims(token);
        return error === null && data?.claims.role === "authenticated";
      },
      async eventPlace(eventId) {
        const { data, error } = await client
          .from("events")
          .select("place_lat, place_lng")
          .eq("id", eventId)
          .maybeSingle();
        if (error) throw error;
        if (data === null) return { found: false };
        const place = data.place_lat === null
          ? null
          : { lat: data.place_lat as number, lng: data.place_lng as number };
        return { found: true, place };
      },
      async shareLocation(update, route) {
        const { error } = await client.rpc("share_location", {
          eid: update.eventId,
          lat: update.lat,
          lng: update.lng,
          accuracy_m: update.accuracyM,
          travel_mode: update.travelMode,
          distance_m: route?.distanceM ?? null,
          eta_s: route?.etaS ?? null,
        });
        // 42501: outside the window, not a member, or answered "not going".
        if (error?.code === "42501") return "cannot_share";
        if (error) throw error;
        return "shared";
      },
    };
  },
  route: (mode, from, to) =>
    orsApiKey ? fetchRoute(fetch, orsApiKey, mode, from, to) : Promise.resolve(null),
};

Deno.serve((request) => handleUpdateLocation(request, services));

function requireEnv(name: string): string {
  const value = Deno.env.get(name);
  if (!value) throw new Error(`${name} is not set`);
  return value;
}
