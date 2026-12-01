-- Power the Pyramid: shared run meter, stages, stunts, and personal upgrades.
-- Run in the Supabase SQL Editor (Dashboard -> SQL -> New query).
--
-- The Godot client polls public.pyramid_runs every ~1.5s (same cadence as
-- creatures / world_objects) and writes ONLY through the RPCs below so two
-- deposits cannot overwrite each other. See docs/power-the-pyramid-design.md.
--
-- GRACEFUL DEGRADATION: the Godot client works WITHOUT this table. It probes
-- on the first poll; if the table or RPCs are missing it logs a notice once
-- and hides the Pyramid HUD / Deposit / run upgrades (no crashes). The rest
-- of the game keeps working.

create table if not exists public.pyramid_runs (
  id uuid primary key default gen_random_uuid(),
  is_current boolean not null default true,
  run_number integer not null default 1,
  status text not null default 'active'
    check (status in ('active', 'blastoff')),
  charge integer not null default 0 check (charge >= 0 and charge <= 1000),
  charge_cap integer not null default 1000 check (charge_cap = 1000),
  stage integer not null default 1 check (stage between 1 and 5),
  smoker_tier integer not null default 1 check (smoker_tier between 1 and 3),
  stunts_done text[] not null default '{}',
  stunts_by jsonb not null default '{}'::jsonb,
  player_upgrades jsonb not null default '{}'::jsonb,
  deposit_total integer not null default 0,
  deposit_by_player jsonb not null default '{}'::jsonb,
  death_by_player jsonb not null default '{}'::jsonb,
  cargo_next_unix integer not null default 0,
  overdrive_until timestamptz,
  started_at timestamptz not null default now(),
  blastoff_at timestamptz,
  updated_at timestamptz not null default now()
);

create unique index if not exists pyramid_runs_one_current
  on public.pyramid_runs (is_current) where is_current;

alter table public.pyramid_runs enable row level security;

drop policy if exists "pyramid_runs_select" on public.pyramid_runs;
create policy "pyramid_runs_select" on public.pyramid_runs
  for select to authenticated using (true);

drop policy if exists "pyramid_runs_temp_insert" on public.pyramid_runs;
create policy "pyramid_runs_temp_insert" on public.pyramid_runs
  for insert to authenticated with check (true);

drop policy if exists "pyramid_runs_temp_update" on public.pyramid_runs;
create policy "pyramid_runs_temp_update" on public.pyramid_runs
  for update to authenticated using (true) with check (true);

-- TEMPORARY prototype policies (matches world_objects / announcements): any
-- authenticated client may insert/update. The Godot client must only write
-- through the RPCs below. Replace with tighter grants before a public ship.

insert into public.pyramid_runs (is_current)
select true
where not exists (select 1 from public.pyramid_runs where is_current);

create or replace function public._pyramid_stage_for_charge(p_charge integer)
returns integer
language sql
immutable
as $$
  select case
    when p_charge < 80 then 1
    when p_charge < 200 then 2
    when p_charge < 450 then 3
    when p_charge < 750 then 4
    else 5
  end;
$$;

create or replace function public.add_pyramid_charge(
  p_amount integer,
  p_source text,
  p_actor_name text,
  p_stunt_key text default null
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  r public.pyramid_runs%rowtype;
  v_stunt text;
  v_applied integer := 0;
  v_new_charge integer;
  v_uid text;
  v_upg jsonb;
  v_rank integer;
  v_cost_ok boolean;
  v_blastoff boolean := false;
  v_name text;
begin
  select * into r from public.pyramid_runs where is_current = true for update;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'no_run');
  end if;

  v_stunt := nullif(trim(coalesce(p_stunt_key, '')), '');
  v_name := upper(trim(coalesce(p_actor_name, '')));
  v_uid := coalesce(auth.uid()::text, '');

  if r.status = 'blastoff' then
    return jsonb_build_object('ok', false, 'reason', 'blastoff', 'charge', r.charge, 'stage', r.stage, 'status', r.status);
  end if;

  if p_source = 'cargo_spawn' then
    if r.stage < 3 or (r.cargo_next_unix > 0 and extract(epoch from now())::int < r.cargo_next_unix) then
      return jsonb_build_object('ok', true, 'spawn', false, 'charge', r.charge, 'stage', r.stage, 'status', r.status, 'cargo_next_unix', r.cargo_next_unix);
    end if;
    r.cargo_next_unix := extract(epoch from now())::int + 90;
    r.updated_at := now();
    update public.pyramid_runs set cargo_next_unix = r.cargo_next_unix, updated_at = r.updated_at where id = r.id;
    return jsonb_build_object('ok', true, 'spawn', true, 'charge', r.charge, 'stage', r.stage, 'status', r.status, 'cargo_next_unix', r.cargo_next_unix);
  end if;

  if v_stunt is not null and v_stunt = any (r.stunts_done) then
    return jsonb_build_object('ok', true, 'already_done', true, 'applied', 0, 'charge', r.charge, 'stage', r.stage, 'status', r.status, 'stunts_done', to_jsonb(r.stunts_done));
  end if;

  if p_source = 'overdrive' then
    if r.stage < 5 then
      return jsonb_build_object('ok', false, 'reason', 'locked', 'charge', r.charge, 'stage', r.stage);
    end if;
    if r.overdrive_until is null or r.overdrive_until < now() then
      r.overdrive_until := now() + interval '20 seconds';
      r.updated_at := now();
      update public.pyramid_runs set overdrive_until = r.overdrive_until, updated_at = r.updated_at where id = r.id;
    end if;
    return jsonb_build_object('ok', true, 'applied', 0, 'charge', r.charge, 'stage', r.stage, 'status', r.status, 'overdrive_until', r.overdrive_until);

  elsif p_source in ('upgrade_carry', 'upgrade_pitmaster', 'upgrade_vault', 'upgrade_smoker') then
    if p_source = 'upgrade_smoker' then
      if r.smoker_tier >= 3 then
        return jsonb_build_object('ok', false, 'reason', 'already', 'smoker_tier', r.smoker_tier, 'stage', r.stage);
      end if;
      if r.smoker_tier = 1 and r.stage < 2 then
        return jsonb_build_object('ok', false, 'reason', 'locked', 'smoker_tier', r.smoker_tier, 'stage', r.stage);
      end if;
      if r.smoker_tier = 2 and r.stage < 4 then
        return jsonb_build_object('ok', false, 'reason', 'locked', 'smoker_tier', r.smoker_tier, 'stage', r.stage);
      end if;
      r.smoker_tier := r.smoker_tier + 1;
    else
      if v_uid = '' then
        return jsonb_build_object('ok', false, 'reason', 'locked');
      end if;
      v_upg := coalesce(r.player_upgrades -> v_uid, jsonb_build_object('name', v_name, 'carry', 0, 'pitmaster', 0, 'vault_slots', 0));
      if p_source = 'upgrade_carry' then
        v_rank := coalesce((v_upg ->> 'carry')::int, 0);
        if v_rank >= 2 or r.stage < 2 then
          return jsonb_build_object('ok', false, 'reason', case when v_rank >= 2 then 'already' else 'locked' end, 'stage', r.stage);
        end if;
        v_upg := v_upg || jsonb_build_object('carry', v_rank + 1, 'name', v_name);
      elsif p_source = 'upgrade_pitmaster' then
        v_rank := coalesce((v_upg ->> 'pitmaster')::int, 0);
        if v_rank >= 2 or r.stage < 2 then
          return jsonb_build_object('ok', false, 'reason', case when v_rank >= 2 then 'already' else 'locked' end, 'stage', r.stage);
        end if;
        v_upg := v_upg || jsonb_build_object('pitmaster', v_rank + 1, 'name', v_name);
      else
        v_rank := coalesce((v_upg ->> 'vault_slots')::int, 0);
        if v_rank >= 2 or r.stage < 3 then
          return jsonb_build_object('ok', false, 'reason', case when v_rank >= 2 then 'already' else 'locked' end, 'stage', r.stage);
        end if;
        v_upg := v_upg || jsonb_build_object('vault_slots', v_rank + 1, 'name', v_name);
      end if;
      r.player_upgrades := r.player_upgrades || jsonb_build_object(v_uid, v_upg);
    end if;
    r.updated_at := now();
    update public.pyramid_runs set
      smoker_tier = r.smoker_tier,
      player_upgrades = r.player_upgrades,
      updated_at = r.updated_at
    where id = r.id;
    return jsonb_build_object(
      'ok', true, 'applied', 0, 'charge', r.charge, 'stage', r.stage, 'status', r.status,
      'smoker_tier', r.smoker_tier, 'player_upgrades', r.player_upgrades
    );

  elsif p_source = 'death' then
    if v_name <> '' then
      r.death_by_player := r.death_by_player || jsonb_build_object(
        v_name, coalesce((r.death_by_player ->> v_name)::int, 0) + 1
      );
    end if;
    r.updated_at := now();
    update public.pyramid_runs set death_by_player = r.death_by_player, updated_at = r.updated_at where id = r.id;
    return jsonb_build_object('ok', true, 'applied', 0, 'charge', r.charge, 'stage', r.stage, 'status', r.status, 'death_by_player', r.death_by_player);

  elsif p_source = 'admin_grant' then
    v_applied := greatest(0, coalesce(p_amount, 0));
    v_new_charge := least(1000, r.charge + v_applied);
    r.charge := v_new_charge;
    r.stage := public._pyramid_stage_for_charge(r.charge);
    if r.charge >= 1000 then
      r.status := 'blastoff';
      r.blastoff_at := coalesce(r.blastoff_at, now());
      v_blastoff := true;
    end if;
    r.updated_at := now();
    update public.pyramid_runs set
      charge = r.charge, stage = r.stage, status = r.status,
      blastoff_at = r.blastoff_at, updated_at = r.updated_at
    where id = r.id;
    return jsonb_build_object(
      'ok', true, 'already_done', false, 'applied', v_applied,
      'charge', r.charge, 'stage', r.stage, 'status', r.status, 'blastoff', v_blastoff
    );
  end if;

  -- deposit / stunt
  v_applied := greatest(0, coalesce(p_amount, 0));
  if p_source = 'deposit' and r.overdrive_until is not null and r.overdrive_until > now() then
    v_applied := v_applied * 2;
  end if;
  v_new_charge := least(1000, r.charge + v_applied);
  r.charge := v_new_charge;
  r.stage := public._pyramid_stage_for_charge(r.charge);

  if v_stunt is not null then
    r.stunts_done := array_append(r.stunts_done, v_stunt);
    if v_name <> '' then
      r.stunts_by := r.stunts_by || jsonb_build_object(v_stunt, v_name);
    end if;
  end if;

  if p_source = 'deposit' and v_name <> '' then
    r.deposit_total := r.deposit_total + v_applied;
    r.deposit_by_player := r.deposit_by_player || jsonb_build_object(
      v_name, coalesce((r.deposit_by_player ->> v_name)::int, 0) + v_applied
    );
  end if;

  if r.charge >= 1000 and r.status = 'active' then
    r.status := 'blastoff';
    r.blastoff_at := now();
    v_blastoff := true;
  end if;

  -- First time the lobby enters Stage 3, make a crate due immediately.
  if r.stage >= 3 and r.cargo_next_unix = 0 then
    r.cargo_next_unix := extract(epoch from now())::int;
  end if;

  r.updated_at := now();
  update public.pyramid_runs set
    charge = r.charge,
    stage = r.stage,
    status = r.status,
    stunts_done = r.stunts_done,
    stunts_by = r.stunts_by,
    deposit_total = r.deposit_total,
    deposit_by_player = r.deposit_by_player,
    cargo_next_unix = r.cargo_next_unix,
    blastoff_at = r.blastoff_at,
    updated_at = r.updated_at
  where id = r.id;

  return jsonb_build_object(
    'ok', true,
    'already_done', false,
    'applied', v_applied,
    'charge', r.charge,
    'stage', r.stage,
    'status', r.status,
    'blastoff', v_blastoff,
    'spawn', false,
    'stunts_done', to_jsonb(r.stunts_done),
    'stunts_by', r.stunts_by,
    'smoker_tier', r.smoker_tier,
    'player_upgrades', r.player_upgrades,
    'overdrive_until', r.overdrive_until,
    'deposit_total', r.deposit_total,
    'deposit_by_player', r.deposit_by_player
  );
end;
$$;

create or replace function public.reset_pyramid_run()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  r public.pyramid_runs%rowtype;
begin
  select * into r from public.pyramid_runs where is_current = true for update;
  if not found then
    insert into public.pyramid_runs (is_current) values (true)
    returning * into r;
    return row_to_json(r)::jsonb;
  end if;
  update public.pyramid_runs set
    run_number = run_number + 1,
    status = 'active',
    charge = 0,
    stage = 1,
    smoker_tier = 1,
    stunts_done = '{}',
    stunts_by = '{}'::jsonb,
    player_upgrades = '{}'::jsonb,
    deposit_total = 0,
    deposit_by_player = '{}'::jsonb,
    death_by_player = '{}'::jsonb,
    cargo_next_unix = 0,
    overdrive_until = null,
    started_at = now(),
    blastoff_at = null,
    updated_at = now()
  where id = r.id
  returning * into r;
  return row_to_json(r)::jsonb;
end;
$$;

grant execute on function public._pyramid_stage_for_charge(integer) to authenticated;
grant execute on function public.add_pyramid_charge(integer, text, text, text) to authenticated;
grant execute on function public.reset_pyramid_run() to authenticated;
