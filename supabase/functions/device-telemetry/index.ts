// SmartAssistant device telemetry endpoint (Supabase Edge Function)
// Deploy with: supabase functions deploy device-telemetry
// Set DEVICE_INGEST_SECRET to the Supabase service-role key using Supabase secrets.
// Do not place the service-role key in the website or Android app.

import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-device-token",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json",
};
const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: cors });

const allowedEvents = new Set(["heartbeat", "ocr_started", "ocr_stopped", "page_changed", "error", "app_started"]);
const allowedStatuses = new Set(["idle", "running", "error", "stopped"]);
const clean = (v: unknown, max: number) =>
  typeof v === "string" ? v.trim().slice(0, max) : null;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json(405, { error: "method_not_allowed" });

  const url = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("DEVICE_INGEST_SECRET");
  if (!url || !serviceKey) return json(500, { error: "server_not_configured" });

  const token = req.headers.get("x-device-token") ?? "";
  if (token.length < 32 || token.length > 256) return json(401, { error: "invalid_device_credentials" });

  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return json(400, { error: "invalid_json" }); }

  const deviceId = clean(body.device_id, 36);
  const appVersion = clean(body.app_version, 32);
  const detectedPage = clean(body.detected_page, 80);
  const errorCode = clean(body.error_code, 64);
  const eventType = clean(body.event_type, 32) ?? "heartbeat";
  const status = clean(body.status, 16) ?? "idle";
  const ocrRunning = body.ocr_running === true;

  if (!deviceId || !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(deviceId))
    return json(400, { error: "invalid_device_id" });
  if (!allowedEvents.has(eventType) || !allowedStatuses.has(status))
    return json(400, { error: "invalid_status_or_event" });
  if (body.ocr_running !== undefined && typeof body.ocr_running !== "boolean")
    return json(400, { error: "invalid_ocr_running" });

  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(token));
  const tokenHash = Array.from(new Uint8Array(digest)).map(b => b.toString(16).padStart(2, "0")).join("");
  const db = createClient(url, serviceKey, { auth: { persistSession: false } });
  const { data: device, error: lookupError } = await db.from("smartassistant_devices")
    .select("device_id,approved,revoked_at").eq("device_id", deviceId)
    .eq("token_sha256", tokenHash).maybeSingle();
  if (lookupError) return json(500, { error: "device_lookup_failed" });
  if (!device || !device.approved || device.revoked_at) return json(401, { error: "device_not_approved" });

  const now = new Date().toISOString();
  const { error: statusError } = await db.from("smartassistant_device_status").upsert({
    device_id: deviceId, app_version: appVersion, ocr_running: ocrRunning,
    detected_page: detectedPage, status, error_code: errorCode, updated_at: now,
  }, { onConflict: "device_id" });
  if (statusError) return json(500, { error: "status_write_failed" });

  const { error: deviceError } = await db.from("smartassistant_devices")
    .update({ last_seen_at: now }).eq("device_id", deviceId);
  if (deviceError) return json(500, { error: "heartbeat_write_failed" });

  const { error: eventError } = await db.from("smartassistant_device_events").insert({
    device_id: deviceId, event_type: eventType, app_version: appVersion,
    detected_page: detectedPage, error_code: errorCode,
  });
  if (eventError) return json(500, { error: "event_write_failed" });
  return json(200, { ok: true, received_at: now });
});
