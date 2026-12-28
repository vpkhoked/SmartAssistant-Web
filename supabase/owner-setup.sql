-- SmartAssistant owner-only dashboard access
-- Run this in Supabase Dashboard -> SQL Editor after your first email OTP sign-in.
-- Replace the email below with the exact email address you used to sign in.
create table if not exists public.dashboard_owners (
  email text primary key,
  created_at timestamptz not null default now()
);
alter table public.dashboard_owners enable row level security;
revoke all on public.dashboard_owners from anon, authenticated;
grant select on public.dashboard_owners to authenticated;
drop policy if exists "Owners can read only their own allowlist row" on public.dashboard_owners;
create policy "Owners can read only their own allowlist row"
on public.dashboard_owners
for select
to authenticated
using (lower(email) = lower((select auth.jwt() ->> 'email')));
-- Owner approval is performed only by the project owner in the SQL Editor:
insert into public.dashboard_owners (email)
values ('REPLACE_WITH_YOUR_LOGIN_EMAIL')
on conflict (email) do nothing;
