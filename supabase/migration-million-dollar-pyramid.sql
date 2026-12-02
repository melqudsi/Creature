-- Power the Pyramid: $1,000,000 / 8-stage incremental retune.
-- Run in the Supabase SQL Editor (Dashboard → SQL → New query) AFTER
-- supabase/migration-pyramid-runs.sql (already applied on the live project).
--
-- Idempotent: safe to re-run. Does NOT reset charge, deposits, or world_objects.
-- Existing charge is preserved and stage is recomputed from the new thresholds.
-- charge_cap on the current row is raised to 1000000 so the new CHECKs apply cleanly.

-- ---------------------------------------------------------------------------
-- 1. Drop the old 1000-cap / 5-stage CHECKs (named or system-generated).
-- ---------------------------------------------------------------------------
DO $$
DECLARE
  r record;
BEGIN
  FOR r IN
    SELECT c.conname, pg_get_constraintdef(c.oid) AS def
    FROM pg_constraint c
    JOIN pg_class t ON t.oid = c.conrelid
    JOIN pg_namespace n ON n.oid = t.relnamespace
    WHERE n.nspname = 'public'
      AND t.relname = 'pyramid_runs'
      AND c.contype = 'c'
  LOOP
    IF r.def ~* 'charge_cap'
       OR (r.def ~* 'charge' AND r.def ~* '1000' AND r.def !~* 'charge_cap')
       OR (r.def ~* 'stage' AND r.def ~* 'between')
    THEN
      EXECUTE format('ALTER TABLE public.pyramid_runs DROP CONSTRAINT IF EXISTS %I', r.conname);
    END IF;
  END LOOP;
END $$;

ALTER TABLE public.pyramid_runs DROP CONSTRAINT IF EXISTS pyramid_runs_charge_check;
ALTER TABLE public.pyramid_runs DROP CONSTRAINT IF EXISTS pyramid_runs_charge_cap_check;
ALTER TABLE public.pyramid_runs DROP CONSTRAINT IF EXISTS pyramid_runs_stage_check;

-- ---------------------------------------------------------------------------
-- 2. Widen defaults and existing rows BEFORE adding the new CHECKs.
-- ---------------------------------------------------------------------------
ALTER TABLE public.pyramid_runs
  ALTER COLUMN charge_cap SET DEFAULT 1000000;

UPDATE public.pyramid_runs
SET
  charge_cap = 1000000,
  charge = LEAST(1000000, GREATEST(0, charge)),
  stage = CASE
    WHEN charge < 5000 THEN 1
    WHEN charge < 20000 THEN 2
    WHEN charge < 60000 THEN 3
    WHEN charge < 150000 THEN 4
    WHEN charge < 300000 THEN 5
    WHEN charge < 525000 THEN 6
    WHEN charge < 775000 THEN 7
    ELSE 8
  END,
  updated_at = now()
WHERE charge_cap IS DISTINCT FROM 1000000
   OR stage < 1
   OR stage > 8
   OR charge > 1000000;

ALTER TABLE public.pyramid_runs
  ADD CONSTRAINT pyramid_runs_charge_check
    CHECK (charge >= 0 AND charge <= 1000000),
  ADD CONSTRAINT pyramid_runs_charge_cap_check
    CHECK (charge_cap = 1000000),
  ADD CONSTRAINT pyramid_runs_stage_check
    CHECK (stage BETWEEN 1 AND 8);

-- ---------------------------------------------------------------------------
-- 3. Stage helper (8 stages, Blastoff at 1,000,000).
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public._pyramid_stage_for_charge(p_charge integer)
RETURNS integer
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT CASE
    WHEN p_charge < 5000 THEN 1
    WHEN p_charge < 20000 THEN 2
    WHEN p_charge < 60000 THEN 3
    WHEN p_charge < 150000 THEN 4
    WHEN p_charge < 300000 THEN 5
    WHEN p_charge < 525000 THEN 6
    WHEN p_charge < 775000 THEN 7
    ELSE 8
  END;
$$;

-- ---------------------------------------------------------------------------
-- 4. add_pyramid_charge: $1,000,000 cap, Stage 5 cargo, Stage 8 Overdrive,
--    and choose_buff (persisted on player_upgrades, keyed by player name).
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.add_pyramid_charge(
  p_amount integer,
  p_source text,
  p_actor_name text,
  p_stunt_key text default null
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  r public.pyramid_runs%rowtype;
  v_stunt text;
  v_applied integer := 0;
  v_new_charge integer;
  v_uid text;
  v_upg jsonb;
  v_rank integer;
  v_blastoff boolean := false;
  v_name text;
  v_buff text;
  v_pick_stage integer;
  v_picks jsonb;
  v_buffs jsonb;
  v_allowed text[] := ARRAY[
    'deep_pockets','magnet_hands','memphis_hustle','double_dip','golden_touch',
    'heavy_lifter','pitmaster','road_runner','hot_streak','turbo_drop'
  ];
BEGIN
  SELECT * INTO r FROM public.pyramid_runs WHERE is_current = true FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'no_run');
  END IF;

  v_stunt := nullif(trim(coalesce(p_stunt_key, '')), '');
  v_name := upper(trim(coalesce(p_actor_name, '')));
  v_uid := coalesce(auth.uid()::text, '');

  IF r.status = 'blastoff' AND p_source IS DISTINCT FROM 'choose_buff' THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'blastoff', 'charge', r.charge, 'stage', r.stage, 'status', r.status);
  END IF;

  IF p_source = 'cargo_spawn' THEN
    IF r.stage < 5 OR (r.cargo_next_unix > 0 AND extract(epoch FROM now())::int < r.cargo_next_unix) THEN
      RETURN jsonb_build_object('ok', true, 'spawn', false, 'charge', r.charge, 'stage', r.stage, 'status', r.status, 'cargo_next_unix', r.cargo_next_unix);
    END IF;
    r.cargo_next_unix := extract(epoch FROM now())::int + 90;
    r.updated_at := now();
    UPDATE public.pyramid_runs SET cargo_next_unix = r.cargo_next_unix, updated_at = r.updated_at WHERE id = r.id;
    RETURN jsonb_build_object('ok', true, 'spawn', true, 'charge', r.charge, 'stage', r.stage, 'status', r.status, 'cargo_next_unix', r.cargo_next_unix);
  END IF;

  IF v_stunt IS NOT NULL AND p_source IS DISTINCT FROM 'choose_buff' AND v_stunt = ANY (r.stunts_done) THEN
    RETURN jsonb_build_object('ok', true, 'already_done', true, 'applied', 0, 'charge', r.charge, 'stage', r.stage, 'status', r.status, 'stunts_done', to_jsonb(r.stunts_done));
  END IF;

  IF p_source = 'choose_buff' THEN
    v_buff := lower(trim(coalesce(v_stunt, '')));
    v_pick_stage := greatest(2, least(8, coalesce(p_amount, r.stage)));
    IF v_name = '' THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'locked', 'charge', r.charge, 'stage', r.stage);
    END IF;
    IF v_buff = '' OR NOT (v_buff = ANY (v_allowed)) THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'bad_buff', 'charge', r.charge, 'stage', r.stage);
    END IF;
    IF v_buff = 'heavy_lifter' AND r.stage < 4 AND v_pick_stage < 4 THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'locked', 'charge', r.charge, 'stage', r.stage);
    END IF;
    v_upg := coalesce(r.player_upgrades -> v_name, jsonb_build_object('name', v_name, 'buffs', '[]'::jsonb, 'picks', '{}'::jsonb));
    v_picks := coalesce(v_upg -> 'picks', '{}'::jsonb);
    IF v_picks ? v_pick_stage::text THEN
      RETURN jsonb_build_object('ok', true, 'already_done', true, 'applied', 0, 'charge', r.charge, 'stage', r.stage, 'player_upgrades', r.player_upgrades);
    END IF;
    v_buffs := coalesce(v_upg -> 'buffs', '[]'::jsonb);
    IF v_buffs @> to_jsonb(v_buff) THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'already', 'charge', r.charge, 'stage', r.stage, 'player_upgrades', r.player_upgrades);
    END IF;
    v_buffs := v_buffs || to_jsonb(v_buff);
    v_picks := v_picks || jsonb_build_object(v_pick_stage::text, v_buff);
    v_upg := v_upg || jsonb_build_object('name', v_name, 'buffs', v_buffs, 'picks', v_picks);
    r.player_upgrades := r.player_upgrades || jsonb_build_object(v_name, v_upg);
    r.updated_at := now();
    UPDATE public.pyramid_runs SET
      player_upgrades = r.player_upgrades,
      updated_at = r.updated_at
    WHERE id = r.id;
    RETURN jsonb_build_object(
      'ok', true, 'applied', 0, 'charge', r.charge, 'stage', r.stage, 'status', r.status,
      'player_upgrades', r.player_upgrades, 'buff', v_buff, 'pick_stage', v_pick_stage
    );

  ELSIF p_source = 'overdrive' THEN
    IF r.stage < 8 THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'locked', 'charge', r.charge, 'stage', r.stage);
    END IF;
    IF r.overdrive_until IS NULL OR r.overdrive_until < now() THEN
      r.overdrive_until := now() + interval '20 seconds';
      r.updated_at := now();
      UPDATE public.pyramid_runs SET overdrive_until = r.overdrive_until, updated_at = r.updated_at WHERE id = r.id;
    END IF;
    RETURN jsonb_build_object('ok', true, 'applied', 0, 'charge', r.charge, 'stage', r.stage, 'status', r.status, 'overdrive_until', r.overdrive_until);

  ELSIF p_source IN ('upgrade_carry', 'upgrade_pitmaster', 'upgrade_vault', 'upgrade_smoker') THEN
    -- Legacy upgrade paths kept so older clients do not 500. New clients use choose_buff.
    IF p_source = 'upgrade_smoker' THEN
      IF r.smoker_tier >= 3 THEN
        RETURN jsonb_build_object('ok', false, 'reason', 'already', 'smoker_tier', r.smoker_tier, 'stage', r.stage);
      END IF;
      IF r.smoker_tier = 1 AND r.stage < 2 THEN
        RETURN jsonb_build_object('ok', false, 'reason', 'locked', 'smoker_tier', r.smoker_tier, 'stage', r.stage);
      END IF;
      IF r.smoker_tier = 2 AND r.stage < 6 THEN
        RETURN jsonb_build_object('ok', false, 'reason', 'locked', 'smoker_tier', r.smoker_tier, 'stage', r.stage);
      END IF;
      r.smoker_tier := r.smoker_tier + 1;
    ELSE
      IF v_uid = '' THEN
        RETURN jsonb_build_object('ok', false, 'reason', 'locked');
      END IF;
      v_upg := coalesce(r.player_upgrades -> v_uid, jsonb_build_object('name', v_name, 'carry', 0, 'pitmaster', 0, 'vault_slots', 0));
      IF p_source = 'upgrade_carry' THEN
        v_rank := coalesce((v_upg ->> 'carry')::int, 0);
        IF v_rank >= 2 OR r.stage < 2 THEN
          RETURN jsonb_build_object('ok', false, 'reason', CASE WHEN v_rank >= 2 THEN 'already' ELSE 'locked' END, 'stage', r.stage);
        END IF;
        v_upg := v_upg || jsonb_build_object('carry', v_rank + 1, 'name', v_name);
      ELSIF p_source = 'upgrade_pitmaster' THEN
        v_rank := coalesce((v_upg ->> 'pitmaster')::int, 0);
        IF v_rank >= 2 OR r.stage < 2 THEN
          RETURN jsonb_build_object('ok', false, 'reason', CASE WHEN v_rank >= 2 THEN 'already' ELSE 'locked' END, 'stage', r.stage);
        END IF;
        v_upg := v_upg || jsonb_build_object('pitmaster', v_rank + 1, 'name', v_name);
      ELSE
        v_rank := coalesce((v_upg ->> 'vault_slots')::int, 0);
        IF v_rank >= 2 OR r.stage < 4 THEN
          RETURN jsonb_build_object('ok', false, 'reason', CASE WHEN v_rank >= 2 THEN 'already' ELSE 'locked' END, 'stage', r.stage);
        END IF;
        v_upg := v_upg || jsonb_build_object('vault_slots', v_rank + 1, 'name', v_name);
      END IF;
      r.player_upgrades := r.player_upgrades || jsonb_build_object(v_uid, v_upg);
    END IF;
    r.updated_at := now();
    UPDATE public.pyramid_runs SET
      smoker_tier = r.smoker_tier,
      player_upgrades = r.player_upgrades,
      updated_at = r.updated_at
    WHERE id = r.id;
    RETURN jsonb_build_object(
      'ok', true, 'applied', 0, 'charge', r.charge, 'stage', r.stage, 'status', r.status,
      'smoker_tier', r.smoker_tier, 'player_upgrades', r.player_upgrades
    );

  ELSIF p_source = 'death' THEN
    IF v_name <> '' THEN
      r.death_by_player := r.death_by_player || jsonb_build_object(
        v_name, coalesce((r.death_by_player ->> v_name)::int, 0) + 1
      );
    END IF;
    r.updated_at := now();
    UPDATE public.pyramid_runs SET death_by_player = r.death_by_player, updated_at = r.updated_at WHERE id = r.id;
    RETURN jsonb_build_object('ok', true, 'applied', 0, 'charge', r.charge, 'stage', r.stage, 'status', r.status, 'death_by_player', r.death_by_player);

  ELSIF p_source = 'admin_grant' THEN
    v_applied := greatest(0, coalesce(p_amount, 0));
    v_new_charge := least(1000000, r.charge + v_applied);
    r.charge := v_new_charge;
    r.stage := public._pyramid_stage_for_charge(r.charge);
    IF r.charge >= 1000000 THEN
      r.status := 'blastoff';
      r.blastoff_at := coalesce(r.blastoff_at, now());
      v_blastoff := true;
    END IF;
    r.updated_at := now();
    UPDATE public.pyramid_runs SET
      charge = r.charge, stage = r.stage, status = r.status,
      blastoff_at = r.blastoff_at, updated_at = r.updated_at
    WHERE id = r.id;
    RETURN jsonb_build_object(
      'ok', true, 'already_done', false, 'applied', v_applied,
      'charge', r.charge, 'stage', r.stage, 'status', r.status, 'blastoff', v_blastoff
    );
  END IF;

  -- deposit / stunt
  v_applied := greatest(0, coalesce(p_amount, 0));
  IF p_source = 'deposit' AND r.overdrive_until IS NOT NULL AND r.overdrive_until > now() THEN
    v_applied := v_applied * 2;
  END IF;
  v_new_charge := least(1000000, r.charge + v_applied);
  r.charge := v_new_charge;
  r.stage := public._pyramid_stage_for_charge(r.charge);

  IF v_stunt IS NOT NULL THEN
    r.stunts_done := array_append(r.stunts_done, v_stunt);
    IF v_name <> '' THEN
      r.stunts_by := r.stunts_by || jsonb_build_object(v_stunt, v_name);
    END IF;
  END IF;

  IF p_source = 'deposit' AND v_name <> '' THEN
    r.deposit_total := r.deposit_total + v_applied;
    r.deposit_by_player := r.deposit_by_player || jsonb_build_object(
      v_name, coalesce((r.deposit_by_player ->> v_name)::int, 0) + v_applied
    );
  END IF;

  IF r.charge >= 1000000 AND r.status = 'active' THEN
    r.status := 'blastoff';
    r.blastoff_at := now();
    v_blastoff := true;
  END IF;

  -- First time the lobby enters Stage 5, make a crate due immediately.
  IF r.stage >= 5 AND r.cargo_next_unix = 0 THEN
    r.cargo_next_unix := extract(epoch FROM now())::int;
  END IF;

  r.updated_at := now();
  UPDATE public.pyramid_runs SET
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
  WHERE id = r.id;

  RETURN jsonb_build_object(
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
END;
$$;

-- ---------------------------------------------------------------------------
-- 5. reset_pyramid_run: fresh $1,000,000 run (does not wipe world_objects;
--    the Godot client wipes and reseeds those after this RPC returns).
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.reset_pyramid_run()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  r public.pyramid_runs%rowtype;
BEGIN
  SELECT * INTO r FROM public.pyramid_runs WHERE is_current = true FOR UPDATE;
  IF NOT FOUND THEN
    INSERT INTO public.pyramid_runs (is_current, charge_cap)
    VALUES (true, 1000000)
    RETURNING * INTO r;
    RETURN row_to_json(r)::jsonb;
  END IF;
  UPDATE public.pyramid_runs SET
    run_number = run_number + 1,
    status = 'active',
    charge = 0,
    charge_cap = 1000000,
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
  WHERE id = r.id
  RETURNING * INTO r;
  RETURN row_to_json(r)::jsonb;
END;
$$;

GRANT EXECUTE ON FUNCTION public._pyramid_stage_for_charge(integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.add_pyramid_charge(integer, text, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.reset_pyramid_run() TO authenticated;
