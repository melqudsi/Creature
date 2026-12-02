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
	if not available or stage < 5 or is_blastoff():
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
	if rank <= 0:
		return interval
	return interval * (1.0 - RunDefs.PITMASTER_REDUCTION * float(rank))


func stack_bonus(player: Node = null) -> int:
	return clampi(int(_upgrades_for(player).get("carry", 0)), 0, 2)


func pitmaster_bonus(player: Node = null) -> int:
	return clampi(int(_upgrades_for(player).get("pitmaster", 0)), 0, 2)


func vault_slot_cap(player: Node = null) -> int:
	return RunDefs.vault_slots_for_rank(int(_upgrades_for(player).get("vault_slots", 0)))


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
	var new_run := had_row and (
		run_number > prev_run
		or (prev_status == "blastoff" and status != "blastoff")
	)
	if new_run:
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
		var actor := str(stunts_by.get(k, "Someone"))
		var bonus := RunDefs.stunt_bonus(k)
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
		if prev_status != "blastoff":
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
	var bonus := RunDefs.stunt_bonus(key)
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
	await apply_server_row(row)
	return {"ok": true, "row": row}


func request_admin_grant(amount: int) -> Dictionary:
	return await _rpc_charge(amount, "admin_grant", _actor_name(), "")


func tick_fedex_cargo() -> void:
	if not available or _cargo_inflight or is_blastoff():
		return
	if stage < 3 or not NetworkService.is_online():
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
			return "Grab cash around Memphis & haul it to the Pyramid"
		2:
			return "Park a smoker by houses to cook BBQ, or smash an ATM"
		3:
			return "Haul FedEx cargo crates from the airport  (+5 each). Autopilot unlocked!"
		4:
			return "Take the city — buses, Big Houses, and bigger hauls"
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
		return "Charge the Beacon to 1000 for Blastoff (%d / 1000)." % charge
	return "Stage %d — %s.  %d / %d to Stage %d." % [
		stage, RunDefs.stage_name(stage), charge, next, mini(stage + 1, 5)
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
		return "%d to Blastoff" % remain
	var nxt_stage := mini(stage + 1, 5)
	return "%d to Stage %d — %s" % [remain, nxt_stage, RunDefs.stage_name(nxt_stage)]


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
		city_event.emit("blastoff", "BLASTOFF — Beacon 1000 / 1000. The mothership is here!")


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
	var crate_ids: Array = []
	for obj in GameState.world_objects:
		if not is_instance_valid(obj) or obj.consumed:
			continue
		if str(obj.type_key) == RunDefs.TYPE_CARGO_CRATE:
			var id := str(obj.object_id)
			obj.consume()
			if not id.is_empty():
				crate_ids.append(id)
			continue
		if obj.has_method("apply_house_state") and int(obj.stored_vaults) > 0:
			var owner := WorldObject.set_owner_segment(obj.owner_name, "vaults:", "vaults:0")
			obj.owner_name = owner
			obj.apply_house_state()
			if not str(obj.object_id).is_empty() and NetworkService.is_online():
				NetworkService.update_world_object(obj.object_id, {"owner_name": owner})
	for id in crate_ids:
		if NetworkService.is_online():
			await NetworkService.delete_world_object(str(id))
	var me = GameState.player_creature
	if me and is_instance_valid(me) and me.has_method("pop_if_form_locked"):
		me.pop_if_form_locked()


func _upgrades_for(_player: Node) -> Dictionary:
	if not available:
		return {}
	var uid := ""
	if NetworkService.has_method("get_user_id"):
		uid = str(NetworkService.get_user_id())
	if uid.is_empty():
		return {}
	var upg = player_upgrades.get(uid, {})
	if typeof(upg) == TYPE_DICTIONARY:
		return upg
	return {}


func _actor_name() -> String:
	var c = GameState.player_creature
	if c and is_instance_valid(c):
		return str(c.creature_name).strip_edges().to_upper()
	return ""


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
