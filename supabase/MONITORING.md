# SmartAssistant live monitoring setup

The public GitHub Pages site is only the owner dashboard. Supabase stores the approved device registry and minimal telemetry. The Android app source stays in the private repository.

## 1. Apply the database schema

In Supabase Dashboard → SQL Editor, run:

1. `owner-setup.sql` (if not already applied and owner email approved).
2. `monitoring-setup.sql`.

The dashboard owner email must already be present in `public.dashboard_owners`.

## 2. Deploy the telemetry Edge Function

Install and authenticate the Supabase CLI, link the project, then run from the repository root:

```sh
supabase link --project-ref somdvroubhrpcdxzqqwi
supabase secrets set DEVICE_INGEST_SECRET='YOUR_SUPABASE_SERVICE_ROLE_KEY'
supabase functions deploy device-telemetry
```

The service-role key is a server-only secret. Never commit it, paste it into the website, or put it in the APK. The function has JWT verification disabled because it authenticates each request with an individual device token and validates the token against the approved device registry.

## 3. Register an Android device

Generate a cryptographically random token of at least 32 bytes on a trusted local machine. Keep the raw token private; the database stores only its SHA-256 digest.

Example using Python locally:

```sh
python -c "import secrets; print(secrets.token_urlsafe(48))"
```

Copy the generated value into a local variable (do not put it in GitHub). In Supabase SQL Editor, insert the device with a new UUID and the digest:

```sql
insert into public.smartassistant_devices
  (device_id, device_name, token_sha256, approved)
values (
  'GENERATE-A-UUID-HERE',
  'My Android phone',
  encode(digest('PASTE_RAW_DEVICE_TOKEN_HERE', 'sha256'), 'hex'),
  true
);
```

Keep the raw token to configure the matching Android installation. Do not share it in chat or commit it. Revoke a device by setting `revoked_at = now(), approved = false` for its row. The ingest endpoint immediately rejects revoked devices.

## 4. Telemetry contract for the Android app

POST JSON to:

`https://somdvroubhrpcdxzqqwi.supabase.co/functions/v1/device-telemetry`

Headers:

- `Content-Type: application/json`
- `x-device-token: <raw per-device token>`

Example payload:

```json
{
  "device_id": "registered-device-uuid",
  "app_version": "0.6.9",
  "ocr_running": true,
  "detected_page": "Page 2",
  "status": "running",
  "event_type": "heartbeat",
  "error_code": null
}
```

Allowed status values: `idle`, `running`, `error`, `stopped`.
Allowed event values: `heartbeat`, `ocr_started`, `ocr_stopped`, `page_changed`, `error`, `app_started`.

Send a heartbeat approximately every 30–60 seconds while the app is active, and when OCR/page/error state changes. Do not send OCR text, screenshots, passenger details, booking data, OTPs, station names, train numbers, or any authentication/session data.

## Current implementation boundary

The owner dashboard now reads the monitoring tables and refreshes every 15 seconds. The database schema and server-side ingestion endpoint are included here, but the Edge Function must be deployed and a device must be registered before any live values appear. The Android app still needs a private-repository integration that stores the device token securely and sends only the payload above.
