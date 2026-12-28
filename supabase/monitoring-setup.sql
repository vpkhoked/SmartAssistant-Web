-- SmartAssistant live monitoring schema
-- Run in Supabase SQL Editor after owner-setup.sql. Never store passenger data, OTPs,
-- screenshots, raw OCR text, booking details, or access tokens in these tables.

create extension if not exists pgcrypto;

create table if not exists public.smartassistant_devices (
  device_id uuid primary key,
  device_name text not null check (char_length(device_name) between 1 and 80),
  token_sha256 text not null unique check (token_sha256 ~ '^[0-9a-f]{64}$'),
  approved boolean not null default false,
  created_at timestamptz not null default now(),
  last_seen_at timestamptz,
  revoked_at timestamptz
);

create table if not exists public.smartassistant_device_status (
  device_id uuid primary key references public.smartassistant_devices(device_id) on delete cascade,
  app_version text,
  ocr_running boolean not null default false,
  detected_page text,
  status text not null default 'idle' check (status in ('idle','running','error','stopped')),
  error_code text,
  updated_at timestamptz not null default now()
);

create table if not exists public.smartassistant_device_events (
  id bigint generated always as identity primary key,
  device_id uuid not null references public.smartassistant_devices(device_id) on delete cascade,
  event_type text not null check (event_type in ('heartbeat','ocr_started','ocr_stopped','page_changed','error','app_started')),
  app_version text,
  detected_page text,
  error_code text,
  created_at timestamptz not null default now()
);
create index if not exists smartassistant_events_created_idx
  on public.smartassistant_device_events(created_at desc);
create index if not exists smartassistant_events_device_idx
  on public.smartassistant_device_events(device_id, created_at desc);

alter table public.smartassistant_devices enable row level security;
alter table public.smartassistant_device_status enable row level security;
alter table public.smartassistant_device_events enable row level security;

revoke all on public.smartassistant_devices from anon, authenticated;
revoke all on public.smartassistant_device_status from anon, authenticated;
revoke all on public.smartassistant_device_events from anon, authenticated;
grant select on public.smartassistant_devices to authenticated;
grant select on public.smartassistant_device_status to authenticated;
grant select on public.smartassistant_device_events to authenticated;

drop policy if exists "Owner reads registered devices" on public.smartassistant_devices;
create policy "Owner reads registered devices" on public.smartassistant_devices
for select to authenticated using (
  exists (select 1 from public.dashboard_owners o
    where lower(o.email) = lower((select auth.jwt() ->> 'email')))
);
drop policy if exists "Owner reads device status" on public.smartassistant_device_status;
create policy "Owner reads device status" on public.smartassistant_device_status
for select to authenticated using (
  exists (select 1 from public.dashboard_owners o
    where lower(o.email) = lower((select auth.jwt() ->> 'email')))
);
drop policy if exists "Owner reads device events" on public.smartassistant_device_events;
create policy "Owner reads device events" on public.smartassistant_device_events
for select to authenticated using (
  exists (select 1 from public.dashboard_owners o
    where lower(o.email) = lower((select auth.jwt() ->> 'email')))
);

-- Device onboarding is intentionally owner-operated in SQL Editor for the first release.
-- Generate a random 32-byte token locally, store only its SHA-256 hex digest here,
-- and put the raw token only into the Android app's private device setup.
-- Example insert (replace every placeholder):
-- insert into public.smartassistant_devices(device_id, device_name, token_sha256, approved)
-- values ('DEVICE-UUID', 'My Android phone', '64_CHARACTER_SHA256_HEX', true);
