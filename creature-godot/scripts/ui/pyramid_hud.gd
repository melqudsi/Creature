extends Control
## Shared Beacon Charge bar, stage hint, Overdrive indicator, and Blastoff recap.

@onready var _bar: ProgressBar = $ChargeBar
@onready var _label: Label = $ChargeLabel
@onready var _goal: Label = $GoalLabel
@onready var _overdrive: Label = $OverdriveLabel
@onready var _recap: Panel = $RecapPanel
@onready var _recap_body: Label = $RecapPanel/Margin/VBox/RecapBody
@onready var _new_run_btn: Button = $RecapPanel/Margin/VBox/NewRunButton

var _reset_busy := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	if _recap:
		_recap.visible = false
	if _new_run_btn:
		_new_run_btn.pressed.connect(_on_new_run_pressed)
		_new_run_btn.focus_mode = Control.FOCUS_NONE
	if _bar:
		_bar.min_value = 0
		_bar.max_value = RunDefs.CHARGE_CAP
		_bar.show_percentage = false
		_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for n in [_label, _goal, _overdrive]:
		if n:
			n.mouse_filter = Control.MOUSE_FILTER_IGNORE
	RunManager.run_updated.connect(_on_run_updated)
	RunManager.blastoff_started.connect(_on_blastoff)
	RunManager.run_reset.connect(_on_run_reset)
	_refresh()


func _process(_delta: float) -> void:
	if not visible:
		return
	_refresh_overdrive()


func consumes_pointer_at(screen_pos: Vector2) -> bool:
	if _recap and _recap.visible and _recap.get_global_rect().has_point(screen_pos):
		return true
	return false


func _on_run_updated(_row: Dictionary) -> void:
	_refresh()


func _on_blastoff(_row: Dictionary) -> void:
	_refresh()
	_show_recap()
	var wm := GameState.world_map
	if wm and is_instance_valid(wm) and wm.has_method("play_blastoff_fx"):
		wm.play_blastoff_fx()


func _on_run_reset(_row: Dictionary) -> void:
	if _recap:
		_recap.visible = false
	_refresh()


func _refresh() -> void:
	visible = RunManager.is_available()
	if not visible:
		if _recap:
			_recap.visible = false
		return
	if _bar:
		_bar.value = RunManager.charge
	if _label:
		var stage_txt := "Stage %d — %s" % [RunManager.stage, RunDefs.stage_name(RunManager.stage)]
		if RunManager.is_blastoff():
			stage_txt = "Blastoff"
		_label.text = "Beacon Charge  %d / %d    %s" % [RunManager.charge, RunDefs.CHARGE_CAP, stage_txt]
	if _goal:
		var next := RunDefs.next_threshold(RunManager.charge)
		if RunManager.is_blastoff():
			_goal.text = "The mothership is here. Start a new run when you're ready."
		elif next >= RunDefs.CHARGE_CAP:
			_goal.text = "Next unlock at 1000 — Blastoff"
		else:
			_goal.text = "Next unlock at %d — Stage %d %s" % [
				next, mini(RunManager.stage + 1, 5), RunDefs.stage_name(mini(RunManager.stage + 1, 5))
			]
	if RunManager.is_blastoff() and _recap and not _recap.visible:
		_show_recap()
	_refresh_overdrive()


func _refresh_overdrive() -> void:
	if not _overdrive:
		return
	if not RunManager.is_available():
		_overdrive.visible = false
		return
	if RunManager.is_overdrive_active():
		_overdrive.visible = true
		_overdrive.text = "OVERDRIVE  %.0fs  —  deposits 2×" % RunManager.overdrive_remaining()
	else:
		_overdrive.visible = false


func _show_recap() -> void:
	if not _recap:
		return
	var s: Dictionary = RunManager.blastoff_summary()
	var lines: PackedStringArray = PackedStringArray()
	lines.append("BLASTOFF — Run #%d" % int(s.get("run_number", 1)))
	lines.append("Beacon charged to 1000. The mothership is here.")
	var mvp := str(s.get("mvp", ""))
	if not mvp.is_empty() and int(s.get("mvp_charge", 0)) > 0:
		lines.append("Most charge deposited: %s (%d)" % [mvp, int(s.get("mvp_charge", 0))])
	else:
		lines.append("Most charge deposited: nobody this run.")
	var unlucky := str(s.get("unlucky", ""))
	if not unlucky.is_empty() and int(s.get("unlucky_deaths", 0)) > 0:
		lines.append("Most deaths: %s (%d)" % [unlucky, int(s.get("unlucky_deaths", 0))])
	else:
		lines.append("Most deaths: nobody died. Suspicious.")
	var stunts: Array = s.get("stunts", [])
	if stunts.is_empty():
		lines.append("Stunts: none landed this run.")
	else:
		lines.append("Stunts:")
		for line in stunts:
			lines.append("  • %s" % str(line))
	if _recap_body:
		_recap_body.text = "\n".join(lines)
	_recap.visible = true


func _on_new_run_pressed() -> void:
	if _reset_busy:
		return
	_reset_busy = true
	var res: Dictionary = await RunManager.request_reset()
	_reset_busy = false
	if bool(res.get("ok", false)):
		GameState.show_toast("New run — power the Pyramid again.")
	else:
		GameState.show_toast("Couldn't start a new run — try again.")
