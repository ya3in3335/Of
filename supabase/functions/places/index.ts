// OUTIFOR — places Edge Function
//
// Searches Google Places for a shop or an address and hands back the name,
// the formatted address, the wilaya, the commune and the coordinates.
//
// The Google key lives here, never in the APK: an APK can be unzipped, and a
// leaked Maps key is billed to the account that owns it. Every request must
// carry the JWT of an ACTIVE user, so the quota cannot be burned by strangers.
//
// Deploy: supabase functions deploy places
// Secrets: GOOGLE_MAPS_API_KEY — a key restricted to the Places API (New).
//          SUPABASE_URL and SUPABASE_ANON_KEY are injected by Supabase.
//
// Without the key the function answers 200 with { configured: false } and the
// app quietly falls back to its OpenStreetMap search.

import { createClient } from "npm:@supabase/supabase-js@2.45.4";

const GOOGLE_KEY = Deno.env.get("GOOGLE_MAPS_API_KEY") ?? "";
const SEARCH_URL = "https://places.googleapis.com/v1/places:searchText";

// One call returns the name, the address and the coordinates together, so a
// chosen result needs no second (billed) Place Details request.
const FIELD_MASK = [
  "places.id",
  "places.displayName",
  "places.formattedAddress",
  "places.shortFormattedAddress",
  "places.location",
  "places.addressComponents",
  "places.primaryTypeDisplayName",
].join(",");

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

type Component = {
  longText?: string;
  shortText?: string;
  types?: string[];
};

/** The first component carrying any of these types. */
function pick(components: Component[], types: string[]): string | null {
  for (const type of types) {
    const hit = components.find((c) => (c.types ?? []).includes(type));
    if (hit?.longText) return hit.longText;
  }
  return null;
}

async function requireActiveUser(authorization: string | null): Promise<void> {
  if (!authorization) {
    throw new Response("unauthorized", { status: 401 });
  }
  const client = createClient(
    Deno.env.get("SUPABASE_URL") ?? "",
    Deno.env.get("SUPABASE_ANON_KEY") ?? "",
    { global: { headers: { Authorization: authorization } } },
  );
  const { data, error } = await client.auth.getUser();
  if (error || !data.user) throw new Response("unauthorized", { status: 401 });

  const { data: profile } = await client
    .from("profiles")
    .select("is_active")
    .eq("id", data.user.id)
    .maybeSingle();
  if (!profile || profile.is_active !== true) {
    throw new Response("forbidden", { status: 403 });
  }
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json(405, { error: "method_not_allowed" });

  try {
    await requireActiveUser(req.headers.get("Authorization"));
  } catch (response) {
    if (response instanceof Response) {
      return json(response.status, { error: await response.text() });
    }
    return json(500, { error: "auth_failed" });
  }

  if (!GOOGLE_KEY) return json(200, { configured: false, results: [] });

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return json(400, { error: "invalid_json" });
  }

  const query = typeof body.q === "string" ? body.q.trim() : "";
  if (query.length < 3) return json(200, { configured: true, results: [] });

  const language = typeof body.lang === "string" && body.lang.length === 2 ? body.lang : "ar";
  const lat = typeof body.lat === "number" ? body.lat : null;
  const lng = typeof body.lng === "number" ? body.lng : null;

  const payload: Record<string, unknown> = {
    textQuery: query,
    languageCode: language,
    regionCode: "DZ",
    // Algeria only: a shop name alone must not match a town abroad.
    includedRegionCodes: ["dz"],
    maxResultCount: 8,
  };
  // Results near the person searching come first, which is what a driver wants.
  if (lat !== null && lng !== null) {
    payload.locationBias = {
      circle: { center: { latitude: lat, longitude: lng }, radius: 50000 },
    };
  }

  let upstream: Response;
  try {
    upstream = await fetch(SEARCH_URL, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "X-Goog-Api-Key": GOOGLE_KEY,
        "X-Goog-FieldMask": FIELD_MASK,
      },
      body: JSON.stringify(payload),
    });
  } catch {
    return json(502, { error: "upstream_unreachable" });
  }

  if (!upstream.ok) {
    const detail = await upstream.text();
    console.error("places upstream", upstream.status, detail.slice(0, 400));
    return json(502, { error: "upstream_error", status: upstream.status });
  }

  const data = await upstream.json();
  const places = Array.isArray(data.places) ? data.places : [];
  const results = places.map((p: Record<string, any>) => {
    const components: Component[] = Array.isArray(p.addressComponents) ? p.addressComponents : [];
    return {
      placeId: p.id ?? null,
      name: p.displayName?.text ?? null,
      address: p.shortFormattedAddress ?? p.formattedAddress ?? null,
      kind: p.primaryTypeDisplayName?.text ?? null,
      lat: p.location?.latitude ?? null,
      lng: p.location?.longitude ?? null,
      wilaya: pick(components, ["administrative_area_level_1"]),
      commune: pick(components, ["locality", "administrative_area_level_2", "sublocality"]),
    };
  }).filter((r: Record<string, unknown>) => r.lat !== null && r.lng !== null);

  return json(200, { configured: true, results });
});
