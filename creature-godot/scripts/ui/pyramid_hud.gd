extends Control
## Shared Beacon Charge bar, stage hint, city activity feed, run scoreboard,
## Overdrive indicator, and Blastoff recap.

@onready var _bar: ProgressBar = $ChargeBar
@onready var _label: Label = $ChargeLabel
@onready var _goal: Label = $GoalLabel
@onready var _overdrive: Label = $OverdriveLabel
@onready var _recap: Panel = $RecapPanel
@onready var _recap_body: Label = $RecapPanel/Margin/VBox/RecapBody
@onready var _new_run_btn: Button = $RecapPanel/Margin/VBox/NewRunButton

var _chrome_hidden := false
var _refresh_queued := false
var _in_refresh := false
var _showing_recap := false
var _reset_busy := false
var _milestone: Label
var _stats_btn: Button
var _stats_panel: PanelContainer
var _stats_body: Label
var _feed_box: VBoxContainer
var _feed_lines: Array = []
var _bar_flash_tween: Tween
var _streak := 0
var _streak_until_msec := 0
var _hype_pulse := 0.0
var _bag_pill: Label
var _bag_pulse := 0.0
var _buff_overlay: ColorRect
var _buff_stage := 0
var _buff_busy := false
const FEED_MAX := 4
const FEED_LIFE := 6.5
## Dec 5: minimum HUD text sizes (design units — the short screen side is
## always 720, so 24 ≈ 13 pt on a 390 pt-wide iPhone).
const HUD_FONT_MAIN := 34
const HUD_FONT_GOAL := 30
const HUD_FONT_SMALL := 26


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	if _recap:
		_recap.visible = false
		_recap.z_index = 60
		_style_recap()
	if _new_run_btn:
		_new_run_btn.pressed.connect(_on_new_run_pressed)
		_new_run_btn.focus_mode = Control.FOCUS_NONE
		_new_run_btn.custom_minimum_size.y = 52
	if _bar:
		_bar.min_value = 0
		_bar.max_value = RunDefs.CHARGE_CAP
		_bar.show_percentage = false
		_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_apply_bar_style(Color(0.95, 0.72, 0.18, 0.95))
	for n in [_label, _goal, _overdrive]:
		if n:
			n.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _goal:
		_goal.add_theme_font_size_override("font_size", HUD_FONT_GOAL)
		_goal.add_theme_color_override("font_color", Color(0.95, 0.9, 0.7))
		_goal.add_theme_color_override("font_outline_color", Color(0.05, 0.05, 0.08, 0.9))
		_goal.add_theme_constant_override("outline_size", 6)
		# One line, never wrapped: an autowrapped label shorter than its line
		# height renders nothing at all (the goal vanished in portrait).
		_goal.autowrap_mode = TextServer.AUTOWRAP_OFF
		_goal.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_goal.clip_text = true
		_goal.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if _overdrive:
		_overdrive.add_theme_font_size_override("font_size", HUD_FONT_SMALL)
	if _label:
		_label.add_theme_font_size_override("font_size", HUD_FONT_MAIN)
		_label.add_theme_color_override("font_color", Color(1, 1, 1))
		_label.add_theme_color_override("font_outline_color", Color(0.05, 0.05, 0.08, 0.9))
		_label.add_theme_constant_override("outline_size", 4)
		_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_label.clip_text = true
	_build_milestone()
	_build_stats()
	_build_feed()
	_build_bag_pill()
	_build_buff_modal()
	if RunManager.has_signal("stage_changed") and not RunManager.stage_changed.is_connected(_on_stage_changed):
		RunManager.stage_changed.connect(_on_stage_changed)
	_bind_announce_button()
	_layout_hud()
	resized.connect(_on_hud_resized)
	if get_viewport():
		get_viewport().size_changed.connect(_on_hud_resized)
	RunManager.run_updated.connect(_on_run_updated)
	RunManager.blastoff_started.connect(_on_blastoff)
	RunManager.run_reset.connect(_on_run_reset)
	RunManager.charge_changed.connect(_on_charge_changed)
	if RunManager.has_signal("city_event"):
		RunManager.city_event.connect(_on_city_event)
	if RunManager.has_signal("stunt_landed"):
		RunManager.stunt_landed.connect(_on_stunt_landed)
	GameState.deposit_burst_requested.connect(_on_local_deposit)
	_refresh()


func _process(delta: float) -> void:
	if not visible:
		return
	_refresh_overdrive()
	_hype_pulse += delta
	if _goal and RunManager.is_available() and not RunManager.is_blastoff():
		var obj_txt := RunManager.current_objective_text()
		if not obj_txt.is_empty() and _goal.text != obj_txt:
			_goal.text = obj_txt
	_refresh_milestone()
	_tick_feed(delta)
	if _stats_panel and _stats_panel.visible:
		_refresh_stats_panel()
	# Late stages / Overdrive / Blastoff: subtle gold pulse on the fill.
	if _bar and RunManager.is_available() and (RunManager.stage >= 7 or RunManager.is_blastoff()):
		var pulse := 0.5 + 0.5 * sin(_hype_pulse * (4.0 if RunManager.is_overdrive_active() or RunManager.is_blastoff() else 2.2))
		_apply_bar_style(Color(0.95, 0.72, 0.18, 0.95).lerp(Color(1.0, 0.95, 0.55, 1.0), pulse * 0.55))
	_refresh_bag_pill(true)
	if _buff_overlay and not _buff_overlay.visible:
		_maybe_show_pending_buff()
	_set_buff_chrome_hidden(_buff_overlay != null and _buff_overlay.visible)


func consumes_pointer_at(screen_pos: Vector2) -> bool:
	if _recap and _recap.visible and _recap.get_global_rect().has_point(screen_pos):
		return true
	if _stats_btn and _stats_btn.visible and _stats_btn.get_global_rect().has_point(screen_pos):
		return true
	if _stats_panel and _stats_panel.visible and _stats_panel.get_global_rect().has_point(screen_pos):
		return true
	if _buff_overlay and _buff_overlay.visible and _buff_overlay.get_global_rect().has_point(screen_pos):
		return true
	return false


func _on_run_updated(_row: Dictionary) -> void:
	_refresh()


func _on_blastoff(_row: Dictionary) -> void:
	_refresh()
	_show_recap()
	GameSfx.play("blastoff")
	var wm := GameState.world_map
	if wm and is_instance_valid(wm) and wm.has_method("play_blastoff_fx"):
		wm.play_blastoff_fx()


func _on_run_reset(_row: Dictionary) -> void:
	if _recap:
		_recap.visible = false
	if _buff_overlay:
		_buff_overlay.visible = false
	_streak = 0
	_clear_feed()
	if _stats_panel:
		_stats_panel.visible = false
	_apply_bar_style(Color(0.95, 0.72, 0.18, 0.95))
	_refresh()


func _on_charge_changed(charge: int, previous: int) -> void:
	if charge > previous:
		_pulse_charge_bar()
	_refresh()


func _on_city_event(kind: String, text: String) -> void:
	_push_feed(text, kind)


func _on_stunt_landed(_key: String, actor: String, bonus: int) -> void:
	var who := actor if not actor.is_empty() else "Someone"
	_push_feed("%s landed a stunt  +%d" % [who, bonus], "stunt")


func _on_local_deposit(_pos: Vector3, amount: int) -> void:
	var now := Time.get_ticks_msec()
	if now <= _streak_until_msec:
		_streak += 1
	else:
		_streak = 1
	_streak_until_msec = now + 8000
	if _streak >= 2:
		_push_feed("HAUL STREAK x%d  +%d" % [_streak, amount], "deposit")


func _refresh() -> void:
	# Re-entry guard: nothing reached from here may loop back into _refresh.
	if _in_refresh:
		return
	_in_refresh = true
	_refresh_body()
	_in_refresh = false


func _refresh_body() -> void:
	visible = RunManager.is_available()
	if not visible:
		if _recap:
			_recap.visible = false
		if _stats_panel:
			_stats_panel.visible = false
		return
	if _bar:
		_bar.max_value = float(RunDefs.CHARGE_CAP)
		var target := float(RunManager.charge)
		if absf(_bar.value - target) > 0.05:
			var tw := create_tween()
			tw.tween_property(_bar, "value", target, 0.28).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		else:
			_bar.value = target
	if _label:
		var left := RunDefs.dollars_left(RunManager.charge)
		var stage_txt := "Stage %d" % RunManager.stage
		if RunManager.is_blastoff():
			_label.text = "$0  ·  BLASTOFF"
		else:
			_label.text = "%s left  ·  %s" % [RunDefs.format_dollars(left), stage_txt]
		if RunManager.local_mode:
			_label.text += "  (local)"
	_refresh_bag_pill()
	if _goal:
		_goal.text = RunManager.current_objective_text()
	_refresh_milestone()
	if RunManager.is_blastoff() and _recap and not _recap.visible:
		_show_recap()
	_refresh_overdrive()
	if _stats_panel and _stats_panel.visible:
		_refresh_stats_panel()


## Dec 5 text pass: the "$X to Stage N — Name" line is retired from the main
## HUD (it lives in Stats). The top cluster is money/stage, one short goal
## line and the bag count.
const SHOW_MILESTONE_LINE := false

func _refresh_milestone() -> void:
	if _milestone == null:
		return
	if not SHOW_MILESTONE_LINE or not RunManager.is_available() or RunManager.is_blastoff():
		_milestone.visible = false
		return
	var cue := RunManager.next_milestone_cue() if RunManager.has_method("next_milestone_cue") else ""
	_milestone.visible = not cue.is_empty()
	if not cue.is_empty():
		_milestone.text = cue


func _refresh_overdrive() -> void:
	if not _overdrive:
		return
	if not RunManager.is_available():
		_overdrive.visible = false
		return
	if RunManager.is_overdrive_active():
		_overdrive.visible = true
		_overdrive.text = "OVERDRIVE  %.0fs  —  deposits 2x" % RunManager.overdrive_remaining()
	else:
		_overdrive.visible = false


func _show_recap() -> void:
	if not _recap or _showing_recap:
		return
	_showing_recap = true
	if _buff_overlay:
		_buff_overlay.visible = false
	_set_buff_chrome_hidden(false)
	if _stats_panel:
		_stats_panel.visible = false
	var s: Dictionary = RunManager.blastoff_summary()
	var lines: PackedStringArray = PackedStringArray()
	lines.append("BLASTOFF  —  Run #%d" % int(s.get("run_number", 1)))
	var elapsed := 0
	if RunManager.has_method("run_elapsed_sec"):
		elapsed = RunManager.run_elapsed_sec()
	if elapsed > 0:
		lines.append("Run time  %s" % _fmt_duration(elapsed))
	lines.append("The Pyramid hit $1,000,000. The mothership is here.")
	var ranked: Array = RunManager.contributors_ranked() if RunManager.has_method("contributors_ranked") else []
	if ranked.is_empty():
		lines.append("Contributors: nobody banked charge this run.")
	else:
		lines.append("Top contributors:")
		var i := 0
		for row in ranked:
			i += 1
			if i > 5:
				break
			var crown := "  MVP" if i == 1 else ""
			lines.append("  %d. %s   %s  (%d%%%s)" % [i, str(row["name"]), RunDefs.format_dollars(int(row["charge"])), int(row["pct"]), crown])
	var unlucky := str(s.get("unlucky", ""))
	if not unlucky.is_empty() and int(s.get("unlucky_deaths", 0)) > 0:
		lines.append("Most deaths: %s (%d)" % [unlucky, int(s.get("unlucky_deaths", 0))])
	var stunts: Array = s.get("stunts", [])
	if not stunts.is_empty():
		lines.append("Stunts:")
		for line in stunts:
			lines.append("  • %s" % str(line))
	if _recap_body:
		_recap_body.text = "\n".join(lines)
	_recap.visible = true
	_showing_recap = false


func _on_new_run_pressed() -> void:
	if _reset_busy:
		return
	_reset_busy = true
	var res: Dictionary = await RunManager.request_reset()
	_reset_busy = false
	if bool(res.get("ok", false)):
		GameState.show_toast(MemphisLines.new_run())
	else:
		GameState.show_toast("Couldn't start a new run — try again.")


func _build_milestone() -> void:
	_milestone = Label.new()
	_milestone.name = "MilestoneCue"
	_milestone.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_milestone.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_milestone.add_theme_font_size_override("font_size", HUD_FONT_SMALL)
	_milestone.add_theme_color_override("font_color", Color(1.0, 0.86, 0.35))
	_milestone.add_theme_color_override("font_outline_color", Color(0.04, 0.04, 0.07, 0.95))
	_milestone.add_theme_constant_override("outline_size", 6)
	add_child(_milestone)


func _build_stats() -> void:
	_stats_btn = Button.new()
	_stats_btn.name = "RunStatsButton"
	_stats_btn.text = "Stats"
	_stats_btn.focus_mode = Control.FOCUS_NONE
	_stats_btn.z_index = 12
	_stats_btn.custom_minimum_size = Vector2(80, 52)
	_stats_btn.add_theme_font_size_override("font_size", HUD_FONT_SMALL)
	_style_chip(_stats_btn)
	_stats_btn.pressed.connect(_toggle_stats)
	add_child(_stats_btn)
	_stats_panel = PanelContainer.new()
	_stats_panel.name = "RunStatsPanel"
	_stats_panel.visible = false
	_stats_panel.z_index = 20
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.04, 0.06, 0.10, 0.94)
	st.border_color = Color(0.95, 0.82, 0.35, 0.85)
	st.set_border_width_all(2)
	st.set_corner_radius_all(10)
	st.content_margin_left = 12
	st.content_margin_right = 12
	st.content_margin_top = 10
	st.content_margin_bottom = 10
	_stats_panel.add_theme_stylebox_override("panel", st)
	_stats_body = Label.new()
	_stats_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_stats_body.add_theme_font_size_override("font_size", HUD_FONT_SMALL)
	_stats_body.add_theme_color_override("font_color", Color(0.96, 0.94, 0.88))
	_stats_body.add_theme_color_override("font_outline_color", Color(0.02, 0.03, 0.05, 0.9))
	_stats_body.add_theme_constant_override("outline_size", 3)
	_stats_panel.add_child(_stats_body)
	add_child(_stats_panel)


func _build_feed() -> void:
	_feed_box = VBoxContainer.new()
	_feed_box.name = "CityFeed"
	_feed_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_feed_box.z_index = 6
	_feed_box.add_theme_constant_override("separation", 3)
	add_child(_feed_box)



func _on_hud_resized() -> void:
	_layout_hud()
	_refresh()


func _is_narrow() -> bool:
	var vis := get_viewport_rect().size
	var vw := vis.x if vis.x > 1.0 else 1280.0
	var vh := vis.y if vis.y > 1.0 else 720.0
	return vw < 720.0 or vh > vw * 1.15


func _announce_is_visible() -> bool:
	var n := get_parent()
	if n == null:
		return false
	var btn := n.get_node_or_null("AnnounceButton") as CanvasItem
	return btn != null and btn.visible


func _bind_announce_button() -> void:
	var n := get_parent()
	if n == null:
		return
	var btn := n.get_node_or_null("AnnounceButton")
	if btn and not btn.visibility_changed.is_connected(_layout_hud):
		btn.visibility_changed.connect(_layout_hud)


func _layout_hud() -> void:
	var vis := get_viewport_rect().size
	var vw := vis.x if vis.x > 1.0 else (size.x if size.x > 1.0 else 1280.0)
	var vh := vis.y if vis.y > 1.0 else (size.y if size.y > 1.0 else 720.0)
	# canvas_items + expand keeps a wide viewport even in a tall phone window,
	# so detect portrait by aspect, not just width.
	var narrow := vw < 720.0 or vh > vw * 1.15
	# Dec 5: bigger, simpler top cluster — money/stage on the bar, one goal
	# line, the bag count. (Milestone line retired; see SHOW_MILESTONE_LINE.)
	var bar_half := minf(280.0, maxf(150.0, (vw - 28.0) * 0.5))
	if narrow:
		bar_half = minf(300.0, maxf(140.0, (vw - 40.0) * 0.5 - 12.0))
	if _bar:
		_bar.anchor_left = 0.5
		_bar.anchor_right = 0.5
		_bar.offset_left = -bar_half
		_bar.offset_right = bar_half
		_bar.offset_top = 74.0
		_bar.offset_bottom = 120.0
	if _label:
		_label.anchor_left = 0.5
		_label.anchor_right = 0.5
		_label.offset_left = -bar_half
		_label.offset_right = bar_half
		_label.offset_top = 74.0
		_label.offset_bottom = 120.0
	if _milestone:
		_milestone.anchor_left = 0.5
		_milestone.anchor_right = 0.5
		_milestone.offset_left = -bar_half - 20.0
		_milestone.offset_right = bar_half + 20.0
		_milestone.offset_top = 118.0
		_milestone.offset_bottom = 146.0
	if _goal:
		_goal.anchor_left = 0.5
		_goal.anchor_right = 0.5
		_goal.offset_left = -bar_half - 30.0
		_goal.offset_right = bar_half + 30.0
		_goal.offset_top = 124.0
		_goal.offset_bottom = 166.0
	if _bag_pill:
		_bag_pill.anchor_left = 0.5
		_bag_pill.anchor_right = 0.5
		_bag_pill.offset_left = -110.0
		_bag_pill.offset_right = 110.0
		_bag_pill.offset_top = 170.0
		_bag_pill.offset_bottom = 208.0
	if _overdrive:
		_overdrive.anchor_left = 0.5
		_overdrive.anchor_right = 0.5
		_overdrive.offset_left = -240.0
		_overdrive.offset_right = 240.0
		_overdrive.offset_top = 212.0
		_overdrive.offset_bottom = 246.0
	# Stats lives in the top-right header row (same band as the ? button),
	# never under the Beacon bar or in the playfield. If the megaphone is
	# showing, sit just to its left.
	if _stats_btn:
		_stats_btn.anchor_left = 1.0
		_stats_btn.anchor_top = 0.0
		_stats_btn.anchor_right = 1.0
		_stats_btn.anchor_bottom = 0.0
		var slot_w := 80.0
		var gap := 8.0
		var right := 12.0
		if _announce_is_visible():
			right = 12.0 + 52.0 + gap
		_stats_btn.offset_left = -right - slot_w
		_stats_btn.offset_right = -right
		_stats_btn.offset_top = 12.0
		_stats_btn.offset_bottom = 64.0
	if _stats_panel:
		_stats_panel.anchor_left = 1.0
		_stats_panel.anchor_top = 0.0
		_stats_panel.anchor_right = 1.0
		_stats_panel.anchor_bottom = 0.0
		var pw := minf(320.0, maxf(220.0, vw * 0.46))
		# Drop below the Beacon cluster so the panel never covers the bar.
		var cluster_bottom := 250.0 if (_overdrive and _overdrive.visible) else 212.0
		_stats_panel.offset_left = -12.0 - pw
		_stats_panel.offset_right = -12.0
		_stats_panel.offset_top = cluster_bottom
		_stats_panel.offset_bottom = cluster_bottom + 280.0
	if _recap:
		# Keep the recap card fully on-screen in portrait (390px) and desktop.
		var half_w := minf(240.0, maxf(150.0, vw * 0.5 - 12.0))
		var half_h := minf(200.0, maxf(168.0, vh * 0.36))
		_recap.offset_left = -half_w
		_recap.offset_right = half_w
		_recap.offset_top = -half_h
		_recap.offset_bottom = half_h
	# City feed: left column below the menu / charge cluster, never on the bar.
	if _feed_box:
		_feed_box.anchor_left = 0.0
		_feed_box.anchor_top = 0.0
		_feed_box.anchor_right = 0.0
		_feed_box.anchor_bottom = 0.0
		_feed_box.offset_left = 12.0
		_feed_box.offset_top = 280.0
		var feed_w := minf(300.0, maxf(188.0, vw * 0.40))
		if narrow:
			feed_w = minf(240.0, maxf(180.0, vw * 0.36))
		_feed_box.offset_right = 12.0 + feed_w
		_feed_box.offset_bottom = 280.0 + 220.0


func _toggle_stats() -> void:
	GameState.note_player_input()
	if _stats_panel == null:
		return
	_stats_panel.visible = not _stats_panel.visible
	if _stats_panel.visible:
		_refresh_stats_panel()


func _refresh_stats_panel() -> void:
	if _stats_body == null:
		return
	var lines: PackedStringArray = PackedStringArray()
	var elapsed := RunManager.run_elapsed_sec() if RunManager.has_method("run_elapsed_sec") else 0
	var stage_txt := "Blastoff" if RunManager.is_blastoff() else "Stage %d — %s" % [RunManager.stage, RunDefs.stage_name(RunManager.stage)]
	lines.append("Run #%d   %s" % [RunManager.run_number, stage_txt])
	if elapsed > 0:
		lines.append("Time  %s    %s left" % [_fmt_duration(elapsed), RunDefs.format_dollars(RunDefs.dollars_left(RunManager.charge))])
	else:
		lines.append("%s left of $1,000,000" % RunDefs.format_dollars(RunDefs.dollars_left(RunManager.charge)))
	var cue := RunManager.next_milestone_cue() if RunManager.has_method("next_milestone_cue") else ""
	if not cue.is_empty() and not RunManager.is_blastoff():
		lines.append(cue)
	var stg := RunManager.stage if RunManager.is_available() else 1
	var spd := RunDefs.stage_speed_mult(stg)
	var bag_cap := RunManager.cash_carry_cap(GameState.player_creature) if RunManager.is_available() else RunDefs.cash_carry_cap(stg)
	var extras: PackedStringArray = PackedStringArray()
	if RunManager.is_available() and RunManager.has_buff("memphis_hustle"):
		extras.append("+15% Hustle")
	if RunManager.is_available() and RunManager.has_buff("deep_pockets"):
		extras.append("+2 Deep Pockets")
	var extra := ("  (" + ", ".join(extras) + ")") if extras.size() > 0 else ""
	lines.append("On foot  %.1f tiles/s    Bag cap  %d%s" % [spd, bag_cap, extra])
	lines.append(RunDefs.stage_builtin_blurb(stg))
	lines.append("")
	var ranked: Array = RunManager.contributors_ranked() if RunManager.has_method("contributors_ranked") else []
	if ranked.is_empty():
		lines.append("No deposits yet. Be the first.")
	else:
		lines.append("Contributors")
		var i := 0
		for row in ranked:
			i += 1
			if i > 8:
				break
			var crown := "  MVP" if i == 1 else ""
			lines.append("%d.  %s    %s  (%d%%%s)" % [i, str(row["name"]), RunDefs.format_dollars(int(row["charge"])), int(row["pct"]), crown])
	_stats_body.text = "\n".join(lines)


func _push_feed(text: String, kind: String = "") -> void:
	if text.strip_edges().is_empty() or _feed_box == null:
		return
	while _feed_lines.size() >= FEED_MAX:
		var old: Dictionary = _feed_lines.pop_front()
		var n: Control = old.get("node")
		if n and is_instance_valid(n):
			n.queue_free()
	var row := PanelContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.04, 0.06, 0.10, 0.82)
	st.set_corner_radius_all(8)
	st.content_margin_left = 8
	st.content_margin_right = 8
	st.content_margin_top = 3
	st.content_margin_bottom = 3
	st.set_border_width_all(1)
	st.border_color = _feed_color(kind)
	row.add_theme_stylebox_override("panel", st)
	var lab := Label.new()
	lab.text = text
	lab.autowrap_mode = TextServer.AUTOWRAP_WORD
	lab.add_theme_font_size_override("font_size", HUD_FONT_SMALL)
	lab.add_theme_color_override("font_color", Color(0.96, 0.95, 0.88))
	lab.add_theme_color_override("font_outline_color", Color(0.02, 0.03, 0.05, 0.95))
	lab.add_theme_constant_override("outline_size", 4)
	lab.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(lab)
	_feed_box.add_child(row)
	_feed_lines.append({"node": row, "age": 0.0})


func _tick_feed(delta: float) -> void:
	var keep: Array = []
	for item in _feed_lines:
		item["age"] = float(item["age"]) + delta
		var n: Control = item.get("node")
		if n and is_instance_valid(n):
			var a := 1.0
			if float(item["age"]) > FEED_LIFE - 1.2:
				a = clampf((FEED_LIFE - float(item["age"])) / 1.2, 0.0, 1.0)
			n.modulate.a = a
		if float(item["age"]) < FEED_LIFE and n and is_instance_valid(n):
			keep.append(item)
		elif n and is_instance_valid(n):
			n.queue_free()
	_feed_lines = keep


func _clear_feed() -> void:
	for item in _feed_lines:
		var n: Control = item.get("node")
		if n and is_instance_valid(n):
			n.queue_free()
	_feed_lines.clear()


func _feed_color(kind: String) -> Color:
	match kind:
		"stage":
			return Color(1.0, 0.82, 0.25, 0.9)
		"milestone":
			return Color(0.55, 0.9, 1.0, 0.9)
		"blastoff":
			return Color(1.0, 0.92, 0.45, 1.0)
		"stunt":
			return Color(1.0, 0.45, 0.7, 0.85)
		_:
			return Color(0.4, 0.85, 0.55, 0.85)


func _pulse_charge_bar() -> void:
	if _bar == null:
		return
	if _bar_flash_tween and _bar_flash_tween.is_running():
		_bar_flash_tween.kill()
	_apply_bar_style(Color(1.0, 0.96, 0.55, 1.0))
	_bar_flash_tween = create_tween()
	_bar_flash_tween.tween_callback(_apply_bar_style.bind(Color(0.95, 0.72, 0.18, 0.95))).set_delay(0.22)


func _apply_bar_style(fill_color: Color) -> void:
	if _bar == null:
		return
	var fill := StyleBoxFlat.new()
	fill.bg_color = fill_color
	fill.set_corner_radius_all(6)
	_bar.add_theme_stylebox_override("fill", fill)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.06, 0.08, 0.12, 0.82)
	bg.set_corner_radius_all(6)
	bg.set_border_width_all(1)
	bg.border_color = Color(0.95, 0.82, 0.35, 0.7)
	_bar.add_theme_stylebox_override("background", bg)


func _style_chip(btn: Button) -> void:
	var n := StyleBoxFlat.new()
	n.bg_color = Color(0.06, 0.08, 0.12, 0.92)
	n.border_color = Color(0.95, 0.82, 0.35, 0.85)
	n.set_border_width_all(1)
	n.set_corner_radius_all(8)
	n.content_margin_left = 10
	n.content_margin_right = 10
	btn.add_theme_stylebox_override("normal", n)
	var h := n.duplicate()
	h.bg_color = Color(0.16, 0.14, 0.08, 0.95)
	btn.add_theme_stylebox_override("hover", h)
	btn.add_theme_stylebox_override("pressed", h)
	btn.add_theme_color_override("font_color", Color(1.0, 0.9, 0.55))


func _style_recap() -> void:
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.03, 0.04, 0.08, 0.96)
	st.border_color = Color(1.0, 0.86, 0.35, 0.95)
	st.set_border_width_all(2)
	st.set_corner_radius_all(14)
	_recap.add_theme_stylebox_override("panel", st)
	if _recap_body:
		_recap_body.add_theme_font_size_override("font_size", 22)
		_recap_body.add_theme_color_override("font_color", Color(0.96, 0.94, 0.86))


func _fmt_duration(sec: int) -> String:
	var s := maxi(0, sec)
	var m := s / 60
	var r := s % 60
	if m >= 60:
		return "%dh %02dm" % [m / 60, m % 60]
	return "%d:%02d" % [m, r]


## Playtest-only: show the recap card with live (or empty) stats, no server write.
func preview_recap_for_playtest() -> void:
	_show_recap()


func hide_recap_for_playtest() -> void:
	if _recap:
		_recap.visible = false


func _build_bag_pill() -> void:
	_bag_pill = Label.new()
	_bag_pill.name = "BagPill"
	_bag_pill.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bag_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bag_pill.add_theme_font_size_override("font_size", HUD_FONT_SMALL + 2)
	_bag_pill.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var bag_sb := StyleBoxFlat.new()
	bag_sb.bg_color = Color(0.04, 0.05, 0.09, 0.72)
	bag_sb.set_corner_radius_all(19)
	bag_sb.content_margin_left = 14
	bag_sb.content_margin_right = 14
	_bag_pill.add_theme_stylebox_override("normal", bag_sb)
	_bag_pill.add_theme_color_override("font_color", Color(0.95, 0.95, 0.9))
	_bag_pill.add_theme_color_override("font_outline_color", Color(0.04, 0.04, 0.07, 0.95))
	_bag_pill.add_theme_constant_override("outline_size", 5)
	_bag_pill.text = "Bag 0/3"
	add_child(_bag_pill)


func _refresh_bag_pill(from_process: bool = false) -> void:
	if _bag_pill == null:
		return
	var c = GameState.player_creature
	if c == null or not is_instance_valid(c) or not c.has_method("bag_status"):
		_bag_pill.visible = false
		return
	var bag: Dictionary = c.bag_status()
	_bag_pill.visible = true
	var full := bool(bag.get("full", false))
	if full:
		_bag_pill.text = "%s  ·  full" % str(bag.get("label", "Bag"))
		if from_process:
			_bag_pulse += 0.08
			var pulse := 0.55 + 0.45 * sin(_bag_pulse * 6.0)
			_bag_pill.add_theme_color_override("font_color", Color(1.0, 0.85, 0.3).lerp(Color(1, 1, 1), pulse))
	else:
		_bag_pill.text = str(bag.get("label", "Bag 0/3"))
		_bag_pill.add_theme_color_override("font_color", Color(0.95, 0.95, 0.9))


func _on_stage_changed(stage: int, previous: int) -> void:
	_refresh_bag_pill()
	if _stats_panel and _stats_panel.visible:
		_refresh_stats_panel()
	if stage > previous and stage >= 2:
		_maybe_show_pending_buff()


func _build_buff_modal() -> void:
	_buff_overlay = ColorRect.new()
	_buff_overlay.name = "BuffModal"
	_buff_overlay.color = Color(0.02, 0.03, 0.06, 0.78)
	_buff_overlay.visible = false
	_buff_overlay.z_index = 80
	_buff_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_buff_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_buff_overlay)


func _maybe_show_pending_buff() -> void:
	if _buff_overlay == null or _buff_overlay.visible or _buff_busy:
		return
	if not RunManager.is_available() or RunManager.is_blastoff():
		return
	if _recap and _recap.visible:
		return
	var pending: Array = RunManager.pending_buff_stages() if RunManager.has_method("pending_buff_stages") else []
	if pending.is_empty():
		return
	_show_buff_modal(int(pending[0]))


func _show_buff_modal(stage_n: int) -> void:
	_buff_stage = stage_n
	for ch in _buff_overlay.get_children():
		ch.queue_free()
	var owned: Array = RunManager.my_buffs() if RunManager.has_method("my_buffs") else []
	var offers: Array = RunDefs.offer_buffs(owned, stage_n, RunManager.run_number, RunManager._actor_name() if RunManager.has_method("_actor_name") else "")
	if offers.is_empty():
		_buff_overlay.visible = false
		return

	# Full-screen dim, then a solid card centered in the viewport so the
	# title/cards never sit on top of the HUD countdown or haul hint.
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_buff_overlay.add_child(center)

	var card_w := 358.0
	var vp := get_viewport()
	if vp:
		card_w = clampf(vp.get_visible_rect().size.x - 32.0, 280.0, 420.0)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(card_w, 0)
	var panel_sb := StyleBoxFlat.new()
	panel_sb.bg_color = Color(0.04, 0.05, 0.09, 0.98)
	panel_sb.border_color = Color(0.95, 0.82, 0.35, 0.95)
	panel_sb.set_border_width_all(2)
	panel_sb.set_corner_radius_all(16)
	panel_sb.content_margin_left = 16
	panel_sb.content_margin_right = 16
	panel_sb.content_margin_top = 18
	panel_sb.content_margin_bottom = 16
	panel.add_theme_stylebox_override("panel", panel_sb)
	center.add_child(panel)

	var wrap := VBoxContainer.new()
	wrap.add_theme_constant_override("separation", 12)
	panel.add_child(wrap)

	var title := Label.new()
	if RunManager.has_method("is_join_buff_offer") and RunManager.is_join_buff_offer(stage_n):
		title.text = "Pick a starter buff"
	else:
		title.text = "Stage %d! Pick a buff" % stage_n
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.add_theme_font_size_override("font_size", HUD_FONT_MAIN)
	title.add_theme_color_override("font_color", Color(1.0, 0.9, 0.45))
	title.add_theme_color_override("font_outline_color", Color(0.04, 0.04, 0.07, 0.95))
	title.add_theme_constant_override("outline_size", 6)
	wrap.add_child(title)
	var sub := Label.new()
	sub.text = RunDefs.stage_name(stage_n)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.add_theme_font_size_override("font_size", HUD_FONT_SMALL)
	sub.add_theme_color_override("font_color", Color(0.9, 0.88, 0.8))
	wrap.add_child(sub)
	for id in offers:
		var btn := Button.new()
		btn.focus_mode = Control.FOCUS_NONE
		btn.custom_minimum_size = Vector2(0, 92)
		btn.text = "%s\n%s" % [RunDefs.buff_title(str(id)), RunDefs.buff_effect(str(id))]
		btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		btn.add_theme_font_size_override("font_size", HUD_FONT_SMALL)
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.08, 0.1, 0.16, 1.0)
		sb.border_color = Color(0.95, 0.82, 0.35, 0.9)
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(12)
		sb.content_margin_left = 12
		sb.content_margin_right = 12
		sb.content_margin_top = 10
		sb.content_margin_bottom = 10
		btn.add_theme_stylebox_override("normal", sb)
		var sbh := sb.duplicate()
		sbh.bg_color = Color(0.16, 0.14, 0.08, 1.0)
		btn.add_theme_stylebox_override("hover", sbh)
		btn.add_theme_stylebox_override("pressed", sbh)
		var buff_id := str(id)
		btn.pressed.connect(_on_buff_picked.bind(buff_id, stage_n))
		wrap.add_child(btn)
	_buff_overlay.visible = true



func _on_buff_picked(buff_id: String, stage_n: int) -> void:
	if _buff_busy:
		return
	_buff_busy = true
	var res: Dictionary = await RunManager.request_choose_buff(buff_id, stage_n)
	_buff_busy = false
	if bool(res.get("ok", false)):
		GameState.show_toast("%s — %s" % [RunDefs.buff_title(buff_id), RunDefs.buff_effect(buff_id)])
		_buff_overlay.visible = false
		# If the city skipped ahead, offer the next missed pick.
		_maybe_show_pending_buff()
	else:
		GameState.show_toast("Couldn't take that buff — try another.")


## Hide the HUD chrome under the buff picker; restore it when the picker closes.
## Called every frame from _process, so it must stay cheap and must never call
## _refresh() synchronously: _refresh -> _show_recap -> here -> _refresh was an
## unbounded recursion at Blastoff that froze the web build (build 2026-12-04c).
func _set_buff_chrome_hidden(hidden: bool) -> void:
	var changed := hidden != _chrome_hidden
	_chrome_hidden = hidden
	if hidden:
		for n in [_label, _bar, _milestone, _bag_pill, _overdrive, _feed_box]:
			if n:
				n.visible = false
		return
	if not changed:
		return
	for n in [_label, _bar, _milestone, _bag_pill, _overdrive, _feed_box]:
		if n:
			n.visible = true
	if not _refresh_queued:
		_refresh_queued = true
		call_deferred("_deferred_refresh")


func _deferred_refresh() -> void:
	_refresh_queued = false
	if is_inside_tree():
		_refresh()
