extends Node
## Power the Pyramid run state. Polls via NetworkService, writes only through
## RPCs, and degrades cleanly if pyramid_runs is not deployed yet.

signal charge_changed(charge: int, previous: int)
signal stage_changed(stage: int, previous: int)
signal stunt_landed(key: String, actor: String, bonus: int)
signal blastoff_started(row: Dictionary)
signal run_reset(row: Dictionary)
signal run_updated(row: Dictionary)
## kind: deposit, stage, stunt, milestone, blastoff
signal city_event(kind: String, text: String)

var available := false
var probed := false
var charge := 0
var stage := 1
var status := "active"
var run_number := 1
var smoker_tier := 1
var stunts_done: Array = []
var stunts_by: Dictionary = {}
var player_upgrades: Dictionary = {}
var deposit_total := 0
var deposit_by_player: Dictionary = {}
var death_by_player: Dictionary = {}
var cargo_next_unix := 0
var overdrive_until_unix := 0
var started_at := ""
var blastoff_at := ""
var last_row: Dictionary = {}

var _busy := false
var _cargo_inflight := false
var _overdrive_cd_until := 0
var _last_blastoff_at := ""
var _seen_stunts: Dictionary = {}
var _local_overdrive_end_msec := 0
var _ingesting := false
var local_mode := false
var _local_notice_shown := false
## True when this client first learned of a run already at Stage 2+.
var joined_existing_run := false
var stage_at_join := 1
var _ingested_run_once := false
var _hot_streak_until_msec := 0
var _hot_streak_stacks := 0


func _ready() -> void:
	# Be playable on frame one (offline / before the first poll). A successful
	# pyramid_runs fetch replaces this with the shared row.
	_begin_local_mode(false)


func is_available() -> bool:
	return available


func is_form_unlocked(form_key: String) -> bool:
	if not available:
		return true
	return stage >= RunDefs.form_unlock_stage(form_key)


func is_blastoff() -> bool:
	return available and status == "blastoff"


func is_overdrive_active() -> bool:
	if _local_overdrive_end_msec > 0 and Time.get_ticks_msec() < _local_overdrive_end_msec:
		return true
	if overdrive_until_unix <= 0:
		return false
	return Time.get_unix_time_from_system() < float(overdrive_until_unix)


func overdrive_remaining() -> float:
	if _local_overdrive_end_msec > 0:
		var left := float(_local_overdrive_end_msec - Time.get_ticks_msec()) / 1000.0
		if left > 0.0:
			return left
	if not is_overdrive_active():
		return 0.0
	return maxf(0.0, float(overdrive_until_unix) - Time.get_unix_time_from_system())


func can_start_overdrive() -> bool:
	if not available or stage < RunDefs.OVERDRIVE_UNLOCK_STAGE or is_blastoff():
		return false
	if is_overdrive_active():
		return false
	return Time.get_unix_time_from_system() >= float(_overdrive_cd_until)


func abduction_cooldown() -> float:
	if is_overdrive_active():
		return RunDefs.OVERDRIVE_ABDUCT_CD
	return RunDefs.ABDUCT_COOLDOWN_SEC


func deposit_multiplier() -> int:
	return RunDefs.OVERDRIVE_DEPOSIT_MULT if is_overdrive_active() else 1


func effective_smoker_interval(player: Node = null) -> float:
	if not available:
		return GameConfig.SMOKER_GEN_INTERVAL_SEC
	var interval := RunDefs.smoker_interval(smoker_tier)
	var rank := pitmaster_bonus(player)
	if rank > 0:
		interval *= (1.0 - RunDefs.PITMASTER_REDUCTION * float(rank))
	if has_buff("pitmaster", player):
		interval *= (1.0 - RunDefs.BUFF_PITMASTER_REDUCTION)
	return interval


func stack_bonus(player: Node = null) -> int:
	# Legacy name: Deep Pockets adds +2 cash carry.
	return 2 if has_buff("deep_pockets", player) else 0


func pitmaster_bonus(player: Node = null) -> int:
	return clampi(int(_upgrades_for(player).get("pitmaster", 0)), 0, 2)


func vault_slot_cap(player: Node = null) -> int:
	return vault_carry_cap(player)


func my_upgrade_rank(kind: String, player: Node = null) -> int:
	return int(_upgrades_for(player).get(kind, 0))


func apply_server_row(row: Dictionary) -> void:
	if row.is_empty():
		return
	local_mode = false
	var prev_stage := stage
	var prev_charge := charge
	var prev_status := status
	var prev_run := run_number
	var prev_deposits := deposit_by_player.duplicate()
	var prev_seen := _seen_stunts.duplicate()
	var had_row := not last_row.is_empty()
	_ingest(row)
	available = true
	probed = true
	if not _ingested_run_once:
		_ingested_run_once = true
		if stage >= 2:
			joined_existing_run = true
			stage_at_join = stage
	var new_run := had_row and (
		run_number > prev_run
		or (prev_status == "blastoff" and status != "blastoff")
	)
	if new_run:
		joined_existing_run = false
		stage_at_join = 1
		_ingested_run_once = true
		_seen_stunts.clear()
		for key in stunts_done:
			_seen_stunts[str(key)] = true
		_last_blastoff_at = ""
		_local_overdrive_end_msec = 0
		_overdrive_cd_until = 0
		await _cleanup_after_reset()
		run_reset.emit(last_row)
		run_updated.emit(last_row)
		charge_changed.emit(charge, prev_charge)
		if stage != prev_stage:
			stage_changed.emit(stage, prev_stage)
		return
	for key in stunts_done:
		var k := str(key)
		if prev_seen.has(k):
			continue
		_seen_stunts[k] = true
		if not had_row:
			continue # first load: stunts already landed before we joined; no replayed toasts
		var actor := str(stunts_by.get(k, "Someone"))
		var bonus := RunDefs.stunt_bonus(k, stage)
		var toast := RunDefs.stunt_toast(k, actor)
		if not toast.is_empty():
			GameState.show_toast(toast)
			GameSfx.play("stunt")
		stunt_landed.emit(k, actor, bonus)
	if had_row and charge != prev_charge:
		charge_changed.emit(charge, prev_charge)
	if had_row and stage != prev_stage:
		if stage > prev_stage:
			GameState.show_toast(MemphisLines.stage_up(stage))
			GameSfx.play("stageup")
		stage_changed.emit(stage, prev_stage)
	if had_row:
		_broadcast_run_activity(prev_charge, prev_stage, prev_deposits, prev_status)
	if status == "blastoff" and blastoff_at != _last_blastoff_at:
		_last_blastoff_at = blastoff_at
		# Only a live transition plays the Blastoff FX/SFX. Loading a run that is
		# already in Blastoff (page refresh) just shows the recap via run_updated.
		if had_row and prev_status != "blastoff":
			blastoff_started.emit(last_row)
	run_updated.emit(last_row)
	var me = GameState.player_creature
	if me and is_instance_valid(me) and me.has_method("pop_if_form_locked"):
		me.pop_if_form_locked()


func mark_unavailable() -> void:
	probed = true
	# Keep the loop playable in the editor / before the SQL migration is applied.
	_begin_local_mode()


func request_deposit(amount: int, _consumed_ids: Array = []) -> Dictionary:
	if not available or is_blastoff():
		return {"ok": false, "reason": "unavailable"}
	if amount <= 0:
		return {"ok": false, "reason": "empty"}
	if local_mode:
		return _apply_local_charge(amount, "deposit", _actor_name(), "")
	return await _rpc_charge(amount, "deposit", _actor_name(), "")


func request_stunt(key: String) -> Dictionary:
	if not available or is_blastoff() or key.is_empty():
		return {"ok": false, "reason": "unavailable"}
	if key in stunts_done:
		return {"ok": true, "already_done": true, "applied": 0}
	var bonus := RunDefs.stunt_bonus(key, stage)
	if local_mode:
		return _apply_local_charge(bonus, "stunt", _actor_name(), key)
	return await _rpc_charge(bonus, "stunt", _actor_name(), key)


func request_upgrade(kind: String) -> Dictionary:
	var source := ""
	match kind:
		"carry":
			source = "upgrade_carry"
		"pitmaster":
			source = "upgrade_pitmaster"
		"vault_slots", "vault":
			source = "upgrade_vault"
		"smoker":
			source = "upgrade_smoker"
		_:
			return {"ok": false, "reason": "bad_kind"}
	return await _rpc_charge(0, source, _actor_name(), "")


func request_overdrive() -> Dictionary:
	if not can_start_overdrive():
		return {"ok": false, "reason": "locked"}
	var res: Dictionary = await _rpc_charge(0, "overdrive", _actor_name(), "")
	if bool(res.get("ok", false)):
		_local_overdrive_end_msec = Time.get_ticks_msec() + int(RunDefs.OVERDRIVE_DURATION_SEC * 1000.0)
		_overdrive_cd_until = int(Time.get_unix_time_from_system()) + int(RunDefs.OVERDRIVE_COOLDOWN_SEC)
	return res


func record_death() -> void:
	if not available or is_blastoff():
		return
	if _actor_name().is_empty():
		return
	_rpc_charge(0, "death", _actor_name(), "")


func request_reset() -> Dictionary:
	var row: Dictionary = await NetworkService.rpc_reset_pyramid_run()
	if row.is_empty() or str(row.get("error", "")) != "":
		return {"ok": false, "row": row}
	_seen_stunts.clear()
	_last_blastoff_at = ""
	_local_overdrive_end_msec = 0
	_overdrive_cd_until = 0
	_hot_streak_until_msec = 0
	_hot_streak_stacks = 0
	if NetworkService.is_online() and NetworkService.has_method("admin_reset_world_objects"):
		await NetworkService.admin_reset_world_objects()
	_clear_local_run_state()
	await apply_server_row(row)
	return {"ok": true, "row": row}


func request_admin_grant(amount: int) -> Dictionary:
	return await _rpc_charge(amount, "admin_grant", _actor_name(), "")


func tick_fedex_cargo() -> void:
	if not available or _cargo_inflight or is_blastoff():
		return
	if stage < RunDefs.CRATE_UNLOCK_STAGE or not NetworkService.is_online():
		return
	var now := int(Time.get_unix_time_from_system())
	if cargo_next_unix > 0 and now < cargo_next_unix:
		return
	if _idle_crate_count() >= RunDefs.CARGO_MAX_IDLE:
		return
	_cargo_inflight = true
	var res: Dictionary = await _rpc_charge(0, "cargo_spawn", _actor_name(), "")
	_cargo_inflight = false
	if not bool(res.get("ok", false)) or not bool(res.get("spawn", false)):
		return
	if _idle_crate_count() >= RunDefs.CARGO_MAX_IDLE:
		return
	var tile := _cargo_drop_tile()
	if tile == Vector2.INF:
		push_warning("RunManager: cargo_spawn token taken but no free pad tile")
		return
	var created: Dictionary = await NetworkService.create_world_object({
		"type": RunDefs.TYPE_CARGO_CRATE,
		"x": tile.x,
		"y": tile.y,
		"state": "idle",
		"owner_name": "cargo:%d" % now,
	})
	var new_id := str(created.get("id", ""))
	if new_id.is_empty():
		push_warning("RunManager: cargo_spawn token taken but crate insert failed")
		return
	# If a race posted a 4th idle crate, this posting client deletes it.
	if _idle_crate_count() >= RunDefs.CARGO_MAX_IDLE:
		# count may not include the just-created row yet (local spawn pending)
		pass
	if _idle_crate_count() + 1 > RunDefs.CARGO_MAX_IDLE:
		# Recount including ourselves: if more than 3 already exist locally, drop ours.
		if _idle_crate_count() >= RunDefs.CARGO_MAX_IDLE:
			NetworkService.delete_world_object(new_id)
			return
	var wm := GameState.world_map
	if wm and is_instance_valid(wm) and wm.has_method("spawn_money_object"):
		wm.spawn_money_object(RunDefs.TYPE_CARGO_CRATE, GameConfig.tile_to_world(tile), "cargo:%d" % now, new_id)


func expire_stale_crates() -> void:
	if not available or not NetworkService.is_online():
		return
	var now := Time.get_unix_time_from_system()
	for obj in GameState.world_objects:
		if not is_instance_valid(obj) or obj.consumed:
			continue
		if str(obj.type_key) != RunDefs.TYPE_CARGO_CRATE:
			continue
		if not obj.is_idle_on_ground():
			continue
		var spawned := _crate_spawn_unix(obj)
		if spawned <= 0:
			continue
		if now - float(spawned) >= RunDefs.CARGO_EXPIRE_SEC:
			var id := str(obj.object_id)
			obj.consume()
			if not id.is_empty():
				NetworkService.delete_world_object(id)


func current_objective_text(player: Node = null) -> String:
	if not available:
		return ""
	if is_blastoff():
		return "Blastoff! Tap Start New Run when you're ready."
	var c = player if player != null else GameState.player_creature
	var carrying := 0
	var near_pad := false
	var tiles := -1
	if c and is_instance_valid(c):
		if c.has_method("_deposit_charge"):
			carrying = int(c._deposit_charge())
		if c.has_method("_standing_on_deposit_pad"):
			near_pad = c._standing_on_deposit_pad()
		if c.has_method("pyramid_haul_tiles"):
			tiles = int(c.pyramid_haul_tiles())
	if carrying > 0:
		if near_pad or (c and c.has_method("can_deposit_now") and c.can_deposit_now()):
			return "Step onto the glowing pad to deposit  +%d charge" % (carrying * deposit_multiplier())
		if tiles >= 0:
			if stage < 3:
				return "Follow the arrow to the Pyramid  ·  %d tiles" % tiles
			return "Haul your cash to the Pyramid  ·  %d tiles" % tiles
		return "Haul your cash to the Pyramid drop-off pad"
	match stage:
		1:
			return "Grab cash around Memphis and haul it to the Pyramid"
		2:
			return "Park a smoker by houses to cook BBQ, or smash an ATM"
		3:
			return "Ram ATMs for four cash stacks, then haul them back"
		4:
			return "Vaults are in play — hunt them and haul one to the Pyramid"
		5:
			return "Grab FedEx cargo at the airport and haul it downtown"
		6:
			return "Become a MATA Bus or hit the Zoo — bigger hauls win"
		7:
			return "Tycoon hauls: stack vaults and keep the Pyramid fed"
		_:
			return "Become the Pyramid and fire Overdrive to finish the charge"


func current_goal_text() -> String:
	if not available:
		return ""
	if is_blastoff():
		return "Blastoff! The mothership is coming."
	var next := RunDefs.next_threshold(charge)
	if charge >= RunDefs.CHARGE_CAP:
		return "Beacon full — Blastoff!"
	if next >= RunDefs.CHARGE_CAP:
		return "Power the Pyramid — %s left to Blastoff." % RunDefs.format_dollars(RunDefs.dollars_left(charge))
	return "Stage %d — %s.  %s to Stage %d." % [
		stage, RunDefs.stage_name(stage),
		RunDefs.format_dollars(next - charge), mini(stage + 1, 8)
	]


func contributors_ranked() -> Array:
	var rows: Array = []
	var total := 0
	for n in deposit_by_player.keys():
		var v := int(deposit_by_player[n])
		if v <= 0:
			continue
		total += v
		rows.append({"name": str(n), "charge": v})
	rows.sort_custom(func(a, b): return int(a["charge"]) > int(b["charge"]))
	if total <= 0:
		total = 1
	for row in rows:
		row["pct"] = int(round(100.0 * float(row["charge"]) / float(total)))
	return rows


func run_elapsed_sec() -> int:
	var start_raw := started_at
	if start_raw.is_empty() or start_raw == "<null>" or start_raw == "null":
		start_raw = str(last_row.get("started_at", "")) if not last_row.is_empty() else ""
	var start_u := _ts_to_unix(start_raw)
	if start_u <= 0:
		start_u = _parse_iso_unix(start_raw)
	if start_u <= 0:
		return 0
	var end_src := ""
	if is_blastoff():
		end_src = blastoff_at
		if end_src.is_empty() or end_src == "<null>" or end_src == "null":
			end_src = str(last_row.get("blastoff_at", "")) if not last_row.is_empty() else ""
	var end_u := int(Time.get_unix_time_from_system())
	if not end_src.is_empty():
		var parsed_end := _ts_to_unix(end_src)
		if parsed_end <= 0:
			parsed_end = _parse_iso_unix(end_src)
		if parsed_end > 0:
			end_u = parsed_end
	return maxi(0, end_u - start_u)


func next_milestone_cue() -> String:
	if not available or is_blastoff():
		return ""
	if charge >= RunDefs.CHARGE_CAP:
		return "Beacon full — Blastoff!"
	var next := RunDefs.next_threshold(charge)
	var remain := next - charge
	if next >= RunDefs.CHARGE_CAP:
		return "%s to Blastoff" % RunDefs.format_dollars(remain)
	var nxt_stage := mini(stage + 1, 8)
	return "%s to Stage %d — %s" % [RunDefs.format_dollars(remain), nxt_stage, RunDefs.stage_name(nxt_stage)]


func _parse_iso_unix(raw: String) -> int:
	var s := raw.strip_edges()
	if s.is_empty():
		return 0
	# Supabase timestamps look like 2026-12-01T18:00:00.123+00:00
	# Prefer Godot's ISO parser on the raw value first.
	var direct := Time.get_unix_time_from_datetime_string(raw.strip_edges())
	if direct > 0:
		return int(direct)
	s = s.replace("T", " ")
	# Timezone starts after the seconds, never in the date (YYYY-MM-DD).
	var tz_at := -1
	for i in range(10, s.length()):
		var ch := s.substr(i, 1)
		if ch == "+" or ch == "Z" or (ch == "-" and i >= 19):
			tz_at = i
			break
	if tz_at > 10:
		s = s.substr(0, tz_at)
	var dot := s.find(".")
	if dot > 10:
		s = s.substr(0, dot)
	s = s.strip_edges()
	if s.is_empty() or s == "<null>" or s == "null":
		return 0
	var iso := s.replace(" ", "T")
	if iso.count(":") == 1:
		iso += ":00"
	return int(Time.get_unix_time_from_datetime_string(iso))


func _broadcast_run_activity(prev_charge: int, prev_stage: int, prev_deposits: Dictionary, prev_status: String) -> void:
	var me := _actor_name()
	for n in deposit_by_player.keys():
		var now_v := int(deposit_by_player[n])
		var then_v := int(prev_deposits.get(n, 0))
		var delta := now_v - then_v
		if delta <= 0:
			continue
		var who := str(n)
		var line := ""
		if who == me:
			if delta >= 8:
				line = "You slammed a vault into the Pyramid  +%d" % delta
			elif delta >= 5:
				line = "You dropped a cargo crate  +%d" % delta
			else:
				line = "You charged the Pyramid  +%d" % delta
		else:
			if delta >= 8:
				line = "VAULT HAUL — %s slammed +%d into the Pyramid!" % [who, delta]
			elif delta >= 5:
				line = "%s dropped a cargo crate  +%d" % [who, delta]
			else:
				line = "+%d  %s charged the Pyramid!" % [delta, who]
		city_event.emit("deposit", line)
	if stage > prev_stage:
		var flavor := {
			2: "STAGE 2 UNLOCKED — BBQ SMOKERS ONLINE!",
			3: "STAGE 3 UNLOCKED — HEAVY HAUL & AUTOPILOT!",
			4: "STAGE 4 UNLOCKED — TAKE THE CITY!",
			5: "STAGE 5 — MOTHERSHIP ONLINE! OVERDRIVE READY!",
		}
		city_event.emit("stage", str(flavor.get(stage, "STAGE %d UNLOCKED!" % stage)))
	for mark in [40, 100, 140, 250, 325, 500, 600, 750, 875, 900]:
		if prev_charge < mark and charge >= mark and charge < RunDefs.CHARGE_CAP:
			var msg := ""
			match mark:
				40:
					msg = "Halfway to Stage 2 — Pitmasters"
				100:
					msg = "100 CHARGE — the Beacon is waking up!"
				140:
					msg = "Halfway to Stage 3 — Heavy Haul"
				250:
					msg = "250 CHARGE — Midtown can feel it"
				325:
					msg = "Halfway to Stage 4 — City Takeover"
				500:
					msg = "500 CHARGE — the Pyramid is humming"
				600:
					msg = "Halfway to Stage 5 — Mothership Online"
				750:
					msg = "750 CHARGE — Overdrive is close"
				875:
					msg = "Halfway to Blastoff — 1000 is in sight"
				900:
					msg = "900 CHARGE — one last haul to Blastoff"
			if not msg.is_empty():
				city_event.emit("milestone", msg)
	if prev_status != "blastoff" and status == "blastoff":
		city_event.emit("blastoff", "BLASTOFF — the Pyramid hit $1,000,000. The mothership is here!")


func blastoff_summary() -> Dictionary:
	var deposits := deposit_by_player.duplicate()
	var deaths := death_by_player.duplicate()
	var mvp := ""
	var mvp_val := -1
	for n in deposits.keys():
		var v := int(deposits[n])
		if v > mvp_val:
			mvp_val = v
			mvp = str(n)
	var unlucky := ""
	var unlucky_val := -1
	for n in deaths.keys():
		var v := int(deaths[n])
		if v > unlucky_val:
			unlucky_val = v
			unlucky = str(n)
	var stunt_lines: Array = []
	for key in RunDefs.all_stunt_keys():
		var k := str(key)
		if k in stunts_done:
			var actor := str(stunts_by.get(k, "Someone"))
			stunt_lines.append(RunDefs.stunt_toast(k, actor))
	return {
		"mvp": mvp,
		"mvp_charge": mvp_val,
		"unlucky": unlucky,
		"unlucky_deaths": unlucky_val,
		"stunts": stunt_lines,
		"deposit_total": deposit_total,
		"run_number": run_number,
	}


func _begin_local_mode(announce: bool = true) -> void:
	if local_mode:
		if announce and not _local_notice_shown:
			_local_notice_shown = true
			GameState.show_toast("Beacon is running locally until the shared table is online.")
		return
	local_mode = true
	available = true
	charge = 0
	stage = 1
	status = "active"
	run_number = 1
	smoker_tier = 1
	stunts_done = []
	stunts_by = {}
	player_upgrades = {}
	deposit_total = 0
	deposit_by_player = {}
	death_by_player = {}
	if announce and not _local_notice_shown:
		_local_notice_shown = true
		GameState.show_toast("Beacon is running locally until the shared table is online.")
	run_updated.emit({})


func _apply_local_charge(amount: int, source: String, actor_name: String, stunt_key: String) -> Dictionary:
	if is_blastoff() and source != "reset":
		return {"ok": false, "reason": "blastoff"}
	var applied := amount
	if source == "deposit" and is_overdrive_active():
		applied = amount * RunDefs.OVERDRIVE_DEPOSIT_MULT
	var prev_charge := charge
	var prev_stage := stage
	var prev_status := status
	var prev_deposits := deposit_by_player.duplicate()
	charge = mini(RunDefs.CHARGE_CAP, charge + maxi(0, applied))
	stage = RunDefs.stage_for_charge(charge)
	if source == "deposit" and not actor_name.is_empty():
		deposit_total += applied
		deposit_by_player[actor_name] = int(deposit_by_player.get(actor_name, 0)) + applied
	if not stunt_key.is_empty() and stunt_key not in stunts_done:
		stunts_done.append(stunt_key)
		if not actor_name.is_empty():
			stunts_by[stunt_key] = actor_name
	var blastoff := false
	if charge >= RunDefs.CHARGE_CAP and status == "active":
		status = "blastoff"
		blastoff_at = Time.get_datetime_string_from_system(true)
		blastoff = true
		blastoff_started.emit(last_row)
	if charge != prev_charge:
		charge_changed.emit(charge, prev_charge)
	if stage != prev_stage and stage > prev_stage:
		GameState.show_toast(MemphisLines.stage_up(stage))
		GameSfx.play("stageup")
		stage_changed.emit(stage, prev_stage)
	_broadcast_run_activity(prev_charge, prev_stage, prev_deposits, prev_status)
	run_updated.emit(last_row)
	return {"ok": true, "applied": applied, "charge": charge, "stage": stage, "status": status, "blastoff": blastoff, "already_done": false}


func is_local_mode() -> bool:
	return local_mode


func _ingest(row: Dictionary) -> void:
	last_row = row.duplicate(true)
	charge = int(row.get("charge", 0))
	stage = int(row.get("stage", RunDefs.stage_for_charge(charge)))
	status = str(row.get("status", "active"))
	run_number = int(row.get("run_number", 1))
	smoker_tier = clampi(int(row.get("smoker_tier", 1)), 1, 3)
	stunts_done = _as_array(row.get("stunts_done", []))
	stunts_by = _as_dict(row.get("stunts_by", {}))
	player_upgrades = _as_dict(row.get("player_upgrades", {}))
	deposit_total = int(row.get("deposit_total", 0))
	deposit_by_player = _as_dict(row.get("deposit_by_player", {}))
	death_by_player = _as_dict(row.get("death_by_player", {}))
	cargo_next_unix = int(row.get("cargo_next_unix", 0))
	overdrive_until_unix = _ts_to_unix(row.get("overdrive_until", null))
	started_at = str(row.get("started_at", ""))
	blastoff_at = str(row.get("blastoff_at", ""))
	for key in stunts_done:
		_seen_stunts[str(key)] = true


func _rpc_charge(amount: int, source: String, actor_name: String, stunt_key: String) -> Dictionary:
	if not NetworkService.is_online():
		return {"ok": false, "reason": "offline"}
	_busy = true
	var res: Dictionary = await NetworkService.rpc_add_pyramid_charge(amount, source, actor_name, stunt_key)
	_busy = false
	if res.is_empty():
		return {"ok": false, "reason": "empty"}
	if bool(res.get("ok", false)):
		var merged := last_row.duplicate(true)
		for k in res.keys():
			merged[k] = res[k]
		if merged.has("charge") or merged.has("smoker_tier") or merged.has("player_upgrades") or merged.has("spawn"):
			apply_server_row(merged)
	return res


func _cleanup_after_reset() -> void:
	_hot_streak_until_msec = 0
	_hot_streak_stacks = 0
	_clear_local_run_state()
	var me = GameState.player_creature
	if me and is_instance_valid(me) and me.has_method("pop_if_form_locked"):
		me.pop_if_form_locked()


func _upgrades_for(player: Node = null) -> Dictionary:
	if not available:
		return {}
	var nm := _actor_name_for(player)
	if not nm.is_empty() and player_upgrades.has(nm):
		var by_name = player_upgrades[nm]
		if typeof(by_name) == TYPE_DICTIONARY:
			return by_name
	var uid := ""
	if NetworkService.has_method("get_user_id"):
		uid = str(NetworkService.get_user_id())
	if not uid.is_empty() and player_upgrades.has(uid):
		var by_uid = player_upgrades[uid]
		if typeof(by_uid) == TYPE_DICTIONARY:
			return by_uid
	return {}


func _actor_name() -> String:
	return _actor_name_for(GameState.player_creature)


func _actor_name_for(player: Node) -> String:
	var c = player if player != null else GameState.player_creature
	if c and is_instance_valid(c) and "creature_name" in c:
		return str(c.creature_name).strip_edges().to_upper()
	return ""


func my_buffs(player: Node = null) -> Array:
	var upg := _upgrades_for(player)
	var raw = upg.get("buffs", [])
	return raw if typeof(raw) == TYPE_ARRAY else []


func has_buff(id: String, player: Node = null) -> bool:
	return my_buffs(player).has(id)


func picked_buff_for_stage(stage_n: int, player: Node = null) -> String:
	var upg := _upgrades_for(player)
	var picks = upg.get("picks", {})
	if typeof(picks) != TYPE_DICTIONARY:
		return ""
	return str(picks.get(str(stage_n), "")).strip_edges()


func pending_buff_stages(player: Node = null) -> Array[int]:
	var out: Array[int] = []
	if not available or is_blastoff():
		return out
	for s in range(2, clampi(stage, 1, 8) + 1):
		if picked_buff_for_stage(s, player).is_empty():
			out.append(s)
	return out


func is_join_buff_offer(stage_n: int) -> bool:
	return joined_existing_run and stage_n <= stage_at_join


func cash_carry_cap(player: Node = null) -> int:
	var cap := RunDefs.cash_carry_cap(stage if available else 1)
	if player != null and is_instance_valid(player) and "form_key" in player:
		if str(player.form_key) == FormDefs.KAREN:
			cap += 1
	if has_buff("deep_pockets", player):
		cap += 2
	return cap


func vault_carry_cap(player: Node = null, form_key: String = "") -> int:
	if not RunDefs.vaults_unlocked(stage if available else 1):
		return 0
	var fk := form_key
	if fk.is_empty() and player != null and is_instance_valid(player) and "form_key" in player:
		fk = str(player.form_key)
	var cap := RunDefs.vault_carry_cap(stage if available else 1, fk)
	if has_buff("heavy_lifter", player):
		cap += 1
	return cap


func magnet_mult(player: Node = null) -> float:
	return RunDefs.MAGNET_MULT if has_buff("magnet_hands", player) else 1.0


func move_speed_mult(player: Node = null) -> float:
	return RunDefs.HUSTLE_SPEED_MULT if has_buff("memphis_hustle", player) else 1.0


func deposit_reach_tiles(player: Node = null) -> float:
	var reach := RunDefs.DEPOSIT_REACH_TILES
	if has_buff("turbo_drop", player):
		reach *= RunDefs.TURBO_DROP_MULT
	return reach


func spawn_protect_sec(player: Node = null) -> float:
	return RunDefs.ROAD_RUNNER_PROTECT_SEC if has_buff("road_runner", player) else RunDefs.SPAWN_PROTECT_SEC


func respawn_timer_mult(player: Node = null) -> float:
	return RunDefs.ROAD_RUNNER_TIMER_MULT if has_buff("road_runner", player) else 1.0


func deposit_bonus_mult(player: Node = null) -> float:
	var m := 1.0
	if has_buff("double_dip", player):
		m *= RunDefs.DOUBLE_DIP_MULT
	if has_buff("hot_streak", player) and _hot_streak_stacks > 0:
		m *= 1.0 + minf(RunDefs.HOT_STREAK_MAX, RunDefs.HOT_STREAK_STEP * float(_hot_streak_stacks))
	return m


func note_hot_streak() -> void:
	if not has_buff("hot_streak"):
		return
	var now := Time.get_ticks_msec()
	if now <= _hot_streak_until_msec:
		_hot_streak_stacks = mini(_hot_streak_stacks + 1, 5)
	else:
		_hot_streak_stacks = 1
	_hot_streak_until_msec = now + int(RunDefs.HOT_STREAK_WINDOW_SEC * 1000.0)


func request_choose_buff(buff_id: String, pick_stage: int) -> Dictionary:
	if buff_id.is_empty() or pick_stage < 2:
		return {"ok": false, "reason": "bad"}
	if local_mode or not NetworkService.is_online():
		return _apply_local_buff(buff_id, pick_stage)
	return await _rpc_charge(pick_stage, "choose_buff", _actor_name(), buff_id)


func _apply_local_buff(buff_id: String, pick_stage: int) -> Dictionary:
	var nm := _actor_name()
	if nm.is_empty():
		return {"ok": false, "reason": "locked"}
	var upg: Dictionary = _upgrades_for().duplicate(true)
	var buffs: Array = upg.get("buffs", [])
	if typeof(buffs) != TYPE_ARRAY:
		buffs = []
	if buffs.has(buff_id):
		return {"ok": false, "reason": "already"}
	var picks: Dictionary = upg.get("picks", {})
	if typeof(picks) != TYPE_DICTIONARY:
		picks = {}
	if not str(picks.get(str(pick_stage), "")).is_empty():
		return {"ok": true, "already_done": true}
	buffs.append(buff_id)
	picks[str(pick_stage)] = buff_id
	upg["name"] = nm
	upg["buffs"] = buffs
	upg["picks"] = picks
	player_upgrades[nm] = upg
	run_updated.emit(last_row)
	return {"ok": true, "buff": buff_id, "pick_stage": pick_stage}


func _clear_local_run_state() -> void:
	var me = GameState.player_creature
	if me and is_instance_valid(me) and me.has_method("clear_carried_local"):
		me.clear_carried_local()
	var wm := GameState.world_map
	if wm and is_instance_valid(wm) and wm.has_method("restore_retired_scenery"):
		wm.restore_retired_scenery()


func _idle_crate_count() -> int:
	var n := 0
	for obj in GameState.world_objects:
		if not is_instance_valid(obj) or obj.consumed:
			continue
		if str(obj.type_key) == RunDefs.TYPE_CARGO_CRATE and obj.is_idle_on_ground():
			n += 1
	return n


func _crate_spawn_unix(obj: Node) -> int:
	var tag := str(obj.owner_name)
	if tag.begins_with("cargo:"):
		return int(tag.substr(6))
	return 0


func _cargo_drop_tile() -> Vector2:
	var preferred := Vector2(MemphisLayout.FEDEX_DROP_PAD)
	if not GameState.blocked_tiles.has(MemphisLayout.FEDEX_DROP_PAD) 			and not MemphisLayout.is_road(MemphisLayout.FEDEX_DROP_PAD):
		return preferred
	var hub := Vector2(MemphisLayout.FEDEX_HUB)
	var candidates: Array[Vector2] = []
	var r := int(RunDefs.CARGO_SPAWN_RADIUS)
	for dx in range(-r, r + 1):
		for dy in range(-r, r + 1):
			if dx == 0 and dy == 0:
				continue
			var t := Vector2i(int(hub.x) + dx, int(hub.y) + dy)
			if Vector2(t).distance_to(hub) > RunDefs.CARGO_SPAWN_RADIUS + 0.01:
				continue
			if MemphisLayout.is_road(t):
				continue
			if MemphisLayout.AIRPORT_RUNWAY.has_point(t):
				continue
			if GameState.blocked_tiles.has(t):
				continue
			candidates.append(Vector2(t))
	if candidates.is_empty():
		return Vector2.INF
	candidates.shuffle()
	return GameState.free_drop_tile(candidates[0])


func _as_array(v) -> Array:
	if typeof(v) == TYPE_ARRAY:
		return v
	return []


func _as_dict(v) -> Dictionary:
	if typeof(v) == TYPE_DICTIONARY:
		return v
	return {}


func _ts_to_unix(v) -> int:
	if v == null:
		return 0
	var s := str(v).strip_edges()
	if s.is_empty() or s == "<null>" or s == "null":
		return 0
	var parsed := Time.get_unix_time_from_datetime_string(s)
	if parsed > 0:
		return int(parsed)
	return 0
