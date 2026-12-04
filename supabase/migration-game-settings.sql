-- Gameplay settings (key/value) shared across clients.
-- Run in the Supabase SQL Editor (Dashboard -> SQL -> New query).
--
-- The Godot client polls this table every ~20s and applies known keys
-- (currently `car_crashes`). The admin panel writes updates. If this
-- migration has not been applied, the client keeps a local default
-- (car crashes ON, with the more-forgiving impact rules) and the admin
-- toggle only affects that one session.
--
-- GRACEFUL DEGRADATION: missing table is detected on the first poll,
-- logged once, and the feature stays local — no crashes, no failed boots.

create table if not exists public.game_settings (
  key text primary key,
  value jsonb not null,
  updated_at timestamptz not null default now()
);

alter table public.game_settings enable row level security;

drop policy if exists "game_settings_select" on public.game_settings;
create policy "game_settings_select" on public.game_settings
  for select to anon, authenticated using (true);

-- TEMPORARY prototype policy (matches announcements / world_objects): any
-- authenticated (or anon-key) client may write. The game UI only exposes
-- the toggle to the admin (MOE). Tighten before a non-prototype ship.
drop policy if exists "game_settings_temp_insert" on public.game_settings;
create policy "game_settings_temp_insert" on public.game_settings
  for insert to anon, authenticated with check (true);

drop policy if exists "game_settings_temp_update" on public.game_settings;
create policy "game_settings_temp_update" on public.game_settings
  for update to anon, authenticated using (true) with check (true);

grant select, insert, update on public.game_settings to anon, authenticated;

insert into public.game_settings (key, value)
values ('car_crashes', 'true'::jsonb)
on conflict (key) do nothing;
