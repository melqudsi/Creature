extends Control

@onready var name_label: Label = $TopBar/NameLabel
@onready var toast_panel: Panel = $ToastPanel
@onready var toast_label: Label = $ToastPanel/ToastLabel
@onready var menu_button: Button = $MenuButton
@onready var announce_button: Button = $AnnounceButton
@onready var house_button: Button = $ActionBar/HouseButton
@onready var become_button: Button = $ActionBar/BecomeButton
@onready var special_button: Button = $ActionBar/SpecialButton
@onready var pop_button: Button = $ActionBar/PopOutButton
@onready var pickup_button: Button = $ActionBar/PickUpButton
@onready var drop_button: Button = $DropButton
@onready var steal_button: Button = $ActionBar/StealButton
@onready var eat_button: Button = $ActionBar/EatButton
@onready var region_label: Label = $RegionLabel
@onready var move_hint: Label = $MoveHint
@onready var top_bar: Panel = $TopBar

const HELP_TEXT := "You crash-landed in Memphis. Welcome to Earth.\n\nMove: tap or click the ground. Pinch or scroll to zoom.\nCash is scattered around Memphis — The Dump (where you spawn) is a good first stop.\nHaul money to the glowing gold rim around the Pyramid downtown and deposit it on any of the four sides to power the Beacon.\nWhen you're carrying loot, a glowing arrow points to the nearest rim. Pyramid Autopilot walks you there.\n\nStage 1 you're slow on foot — Become a parked car in Downtown, Midtown, or the burbs, or step in front of a moving car: it stops, flashes its hazards, and offers Become this car!\nIf you get wedged, open the menu and tap Unstuck.\nEvery stage makes you faster and grows your bag (Stage 1 bag 3, Stage 2 bag 5, up to 14 at Stage 8); from Stage 2 on, you outrun the cars on foot.\nDrop sets your cash on the ground. It stays there for a few seconds and will not snap back until you walk away and return.\nStages 1–8 unlock new forms (cars, smoker, truck, bus, The Pyramid).\nVaults are heavy — only a Truck or MATA Bus can lift them.\nPark a smoker by houses to cook BBQ.\nRam an ATM with a car for a burst of bags. Become things by standing close and holding Become.\n\nGood luck, have fun, and don't die funny."
const HELP_GOLD := Color(1.0, 0.76, 0.16)

var _last_region := ""
var _move_hint_deadline := 0
## Slice 7: respawn-destination choice (safe house vs The Dump), built in code.
var _respawn_panel: VBoxContainer
var _help_button: Button
var _help_panel: Panel
var _help_label: Label

var _pain_test: Node
var _main: Node
var _admin_panel: Panel
var _worm_spin: SpinBox
var _object_spin: SpinBox
var _profiles_list: VBoxContainer
var _logs_text: TextEdit
var _test_mode_toggle: CheckButton
var _car_crashes_toggle: CheckButton
var _announce_input: LineEdit
var _run_status_label: Label
var _confirm_dimmer: ColorRect
var _admin_dimmer: ColorRect
var _admin_close_btn: Button
var _drop_armed_until := 0
const DROP_CONFIRM_MS := 2500
var _menu_unstuck_btn: Button
## Top-left menu dropdown (Unstuck, Sign Out, MOE-only Admin).
var _menu_panel: PanelContainer
var _menu_admin_btn: Button
## Announcement popup + latest broadcast ({"id", "message"}).
var _announce_panel: PanelContainer
var _announce_label: Label
var _latest_announcement: Dictionary = {}
var _pyramid_hud: Control
var _deposit_button: Button
var _overdrive_button: Button
var _upgrade_buttons: Array[Button] = []
var _smoker_upgrade_button: Button
var _hud_action_accum := 0.0
const HUD_ACTION_INTERVAL := 0.2
var _haul_hint: Button
var _deposit_banner: Button
var _context_hint: Label
var _pyr_arrow: Control
var _pyr_arrow_head: Polygon2D
var _pyr_arrow_label: Label
var _mute_btn: Button

func _ready() -> void:
	theme = preload("res://assets/themes/sc2_theme.tres")
	toast_panel.visible = false
	if toast_label:
		toast_label.autowrap_mode = TextServer.AUTOWRAP_WORD
		toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if region_label:
		region_label.add_theme_color_override("font_outline_color", Color(0.03, 0.04, 0.07, 0.92))
		region_label.add_theme_constant_override("outline_size", 8)
		region_label.add_theme_color_override("font_shadow_color", Color(0.02, 0.03, 0.05, 0.7))
		region_label.add_theme_constant_override("shadow_offset_x", 1)
		region_label.add_theme_constant_override("shadow_offset_y", 1)
	menu_button.focus_mode = Control.FOCUS_NONE
	menu_button.text = ""
	menu_button.icon = _make_hamburger_icon()
	menu_button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	menu_button.expand_icon = true
	menu_button.pressed.connect(_toggle_menu)
	set_process_input(true)
	set_process_unhandled_input(true)
	announce_button.focus_mode = Control.FOCUS_NONE
	announce_button.icon = _make_speaker_icon()
	announce_button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	announce_button.visible = false # appears once an announcement exists
	announce_button.pressed.connect(_show_announcement)
	_build_menu_dropdown()
	_build_announcement_popup()
	_build_help_overlay()
	_build_admin_panel()
	if GameState.has_signal("game_settings_changed"):
		GameState.game_settings_changed.connect(_refresh_car_crashes_toggle)
	_setup_action_buttons()
	_mount_pyramid_hud()
	_build_haul_hint()
	_build_context_hint()
	_build_pyramid_arrow()
	NetworkService.announcement_received.connect(_on_announcement_received)
	GameState.player_stats_changed.connect(_refresh_stats)
	GameState.toast_requested.connect(_show_toast)
	GameState.admin_log_added.connect(_append_log_line)
	GameState.interaction_changed.connect(_on_interaction_changed)
	GameState.form_changed.connect(_on_form_changed)
	GameState.respawn_choice_requested.connect(_on_respawn_choice_requested)
	_build_respawn_choice()
	if region_label:
		region_label.text = ""
		region_label.add_theme_font_size_override("font_size", 22)
	call_deferred("_refresh_stats")
	# Inset the whole HUD away from iPhone notch/rounded corners/home bar in
	# installed-PWA mode. Insets change on rotation (size_changed) and can
	# settle late on iOS launch, so re-apply a few times after startup.
	get_viewport().size_changed.connect(_apply_safe_area)
	_apply_safe_area()
	for delay in [0.5, 1.5, 3.0]:
		get_tree().create_timer(delay).timeout.connect(_apply_safe_area)

func _toggle_menu() -> void:
	GameState.note_player_input()
	_menu_panel.visible = not _menu_panel.visible

func _build_menu_dropdown() -> void:
	_menu_panel = PanelContainer.new()
	_menu_panel.name = "MenuDropdown"
	_menu_panel.visible = false
	_menu_panel.z_index = 80
	_menu_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_menu_panel.offset_left = 12.0
	_menu_panel.offset_top = 70.0
	_menu_panel.offset_right = 196.0
	var menu_style := StyleBoxFlat.new()
	menu_style.bg_color = Color(0.04, 0.06, 0.10, 0.97)
	menu_style.border_color = Color(0.35, 0.55, 0.75, 1)
	menu_style.set_border_width_all(2)
	menu_style.set_corner_radius_all(10)
	menu_style.content_margin_left = 8
	menu_style.content_margin_top = 8
	menu_style.content_margin_right = 8
	menu_style.content_margin_bottom = 8
	_menu_panel.add_theme_stylebox_override("panel", menu_style)
	add_child(_menu_panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	_menu_panel.add_child(vb)
	_menu_unstuck_btn = Button.new()
	_menu_unstuck_btn.text = "Unstuck"
	_menu_unstuck_btn.custom_minimum_size = Vector2(176, 52)
	_menu_unstuck_btn.focus_mode = Control.FOCUS_NONE
	_menu_unstuck_btn.pressed.connect(func() -> void:
		_menu_panel.visible = false
		_on_unstuck_pressed())
	vb.add_child(_menu_unstuck_btn)
	var sign_out := Button.new()
	sign_out.text = "Sign Out"
	sign_out.custom_minimum_size = Vector2(176, 52)
	sign_out.focus_mode = Control.FOCUS_NONE
	sign_out.pressed.connect(func() -> void:
		_menu_panel.visible = false
		_on_exit_pressed())
	vb.add_child(sign_out)
	_menu_admin_btn = Button.new()
	_menu_admin_btn.text = "Admin"
	_menu_admin_btn.custom_minimum_size = Vector2(176, 52)
	_menu_admin_btn.focus_mode = Control.FOCUS_NONE
	_menu_admin_btn.visible = false # MOE only (kept in sync by _refresh_stats)
	_menu_admin_btn.pressed.connect(func() -> void:
		_menu_panel.visible = false
		_toggle_admin_panel())
	vb.add_child(_menu_admin_btn)
	_mute_btn = Button.new()
	_mute_btn.custom_minimum_size = Vector2(176, 52)
	_mute_btn.focus_mode = Control.FOCUS_NONE
	_refresh_mute_button()
	_mute_btn.pressed.connect(func() -> void:
		GameSfx.toggle_muted()
		_refresh_mute_button())
	vb.add_child(_mute_btn)

# ---------------------------------------------------------------------------
# Announcements: popup with OK + a loudspeaker button to re-read the latest.
# ---------------------------------------------------------------------------

func _build_announcement_popup() -> void:
	# PanelContainer so the popup grows to fit the message (fixed wrap width,
	# any height); _center_announcement_panel() re-centers it after layout.
	_announce_panel = PanelContainer.new()
	_announce_panel.name = "AnnouncementPanel"
	_announce_panel.visible = false
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.02, 0.03, 0.045, 0.94)
	style.border_color = HELP_GOLD
	style.set_border_width_all(2)
	style.set_corner_radius_all(12)
	_announce_panel.add_theme_stylebox_override("panel", style)
	add_child(_announce_panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 26)
	margin.add_theme_constant_override("margin_top", 18)
	margin.add_theme_constant_override("margin_right", 26)
	margin.add_theme_constant_override("margin_bottom", 18)
	_announce_panel.add_child(margin)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 14)
	margin.add_child(vb)
	var title := Label.new()
	title.text = "ANNOUNCEMENT"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 24)
	title.modulate = HELP_GOLD
	vb.add_child(title)
	_announce_label = Label.new()
	_announce_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_announce_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_announce_label.custom_minimum_size = Vector2(500, 0)
	_announce_label.add_theme_font_size_override("font_size", 22)
	_announce_label.modulate = Color(1.0, 0.96, 0.82)
	vb.add_child(_announce_label)
	var ok := Button.new()
	ok.text = "OK"
	ok.custom_minimum_size = Vector2(140, 52)
	ok.focus_mode = Control.FOCUS_NONE
	ok.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	ok.pressed.connect(_on_announcement_ok)
	vb.add_child(ok)

## Shrink the popup to its (new) content size, then center it on screen.
## Runs a frame after the text changes so the wrapped-label height is final.
func _center_announcement_panel() -> void:
	if _announce_panel == null or not _announce_panel.visible:
		return
	_announce_panel.reset_size()
	await get_tree().process_frame
	if _announce_panel == null or not _announce_panel.visible:
		return
	_announce_panel.position = (size - _announce_panel.size) * 0.5

func _on_announcement_received(id: String, message: String) -> void:
	var msg := message.strip_edges()
	if id.strip_edges().is_empty() or msg.is_empty():
		_hide_announcement_ui()
		return
	_latest_announcement = {"id": id, "message": msg}
	announce_button.visible = true
	# Auto-pop only when this broadcast hasn't been acknowledged on this device.
	if NetworkService.seen_announcement_id() != id:
		_show_announcement()


func _hide_announcement_ui() -> void:
	_latest_announcement = {}
	if announce_button:
		announce_button.visible = false
	if _announce_panel:
		_announce_panel.visible = false


func _show_announcement() -> void:
	GameState.note_player_input()
	var msg := str(_latest_announcement.get("message", "")).strip_edges()
	# Never open an empty modal; hide the megaphone when there's nothing to show.
	if _latest_announcement.is_empty() or msg.is_empty():
		_hide_announcement_ui()
		return
	_announce_label.text = msg
	_announce_panel.visible = true
	_center_announcement_panel()

func _on_announcement_ok() -> void:
	_announce_panel.visible = false
	if not _latest_announcement.is_empty():
		NetworkService.mark_announcement_seen(str(_latest_announcement.get("id", "")))

## Three-bar menu icon (drawn in code — the theme font may lack ≡/☰ glyphs).
func _make_hamburger_icon() -> ImageTexture:
	# 48x48 icon that fills the 64x64 menu hit target so the bars themselves
	# are easy to tap (the previous 24x24 glyph looked smaller than the button).
	var img := Image.create(48, 48, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var col := Color(0.92, 0.94, 0.98)
	for row in [12, 22, 32]:
		for x in range(6, 42):
			for y in range(row, row + 4):
				img.set_pixel(x, y, col)
	return ImageTexture.create_from_image(img)

## Handheld megaphone icon: rear body + horn + pistol-grip handle, drawn in
## code (the default font has no emoji glyphs).
func _make_speaker_icon() -> ImageTexture:
	var img := Image.create(24, 24, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var col := HELP_GOLD
	# Rear body (rect) + horn (expanding triangle) pointing right; the speaker
	# sits high so the handle fits underneath.
	for x in range(3, 9):
		for y in range(8, 15):
			img.set_pixel(x, y, col)
	for x in range(9, 16):
		var half := 3 + int(float(x - 9) * 0.8)
		for y in range(11 - half, 12 + half):
			img.set_pixel(x, clampi(y, 0, 23), col)
	# Pistol-grip handle hanging below the rear body, slanted slightly forward.
	for i in 8:
		var hx := 5 + int(float(i) * 0.5)
		for w in 3:
			img.set_pixel(clampi(hx + w, 0, 23), clampi(15 + i, 0, 23), col)
	# Sound waves: three dashed arcs off the horn mouth.
	for i in 3:
		var x := 17 + i * 2
		var span := 4 + i * 3
		for y in range(11 - span, 12 + span, 2 + i):
			img.set_pixel(clampi(x, 0, 23), clampi(y, 0, 23), col)
	return ImageTexture.create_from_image(img)

func _build_help_overlay() -> void:
	_help_button = Button.new()
	_help_button.name = "HelpButton"
	_help_button.text = "?"
	_help_button.custom_minimum_size = Vector2(52, 52)
	_help_button.focus_mode = Control.FOCUS_NONE
	_help_button.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_help_button.offset_left = -26.0
	_help_button.offset_top = 12.0
	_help_button.offset_right = 26.0
	_help_button.offset_bottom = 64.0
	_help_button.add_theme_color_override("font_color", HELP_GOLD)
	_help_button.add_theme_color_override("font_hover_color", HELP_GOLD)
	_help_button.add_theme_color_override("font_pressed_color", HELP_GOLD)
	_help_button.add_theme_font_size_override("font_size", 30)
	_style_help_button()
	_help_button.button_down.connect(_show_help_text)
	_help_button.button_up.connect(_hide_help_text)
	add_child(_help_button)

	_help_panel = Panel.new()
	_help_panel.name = "HelpPanel"
	_help_panel.visible = false
	_help_panel.set_anchors_preset(Control.PRESET_CENTER)
	_help_panel.offset_left = -280.0
	_help_panel.offset_top = -130.0
	_help_panel.offset_right = 280.0
	_help_panel.offset_bottom = 130.0
	_help_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.02, 0.03, 0.045, 0.88)
	panel_style.border_color = HELP_GOLD
	panel_style.set_border_width_all(2)
	panel_style.set_corner_radius_all(12)
	_help_panel.add_theme_stylebox_override("panel", panel_style)
	add_child(_help_panel)

	_help_label = Label.new()
	_help_label.text = HELP_TEXT
	_help_label.modulate = Color(1.0, 0.96, 0.82)
	_help_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_help_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_help_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_help_label.add_theme_font_size_override("font_size", 22)
	_help_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_help_label.offset_left = 22.0
	_help_label.offset_top = 18.0
	_help_label.offset_right = -22.0
	_help_label.offset_bottom = -18.0
	_help_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_help_panel.add_child(_help_label)

func _style_help_button() -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.03, 0.035, 0.045, 0.92)
	normal.border_color = HELP_GOLD
	normal.set_border_width_all(2)
	normal.set_corner_radius_all(26)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0.08, 0.07, 0.04, 0.95)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(0.16, 0.11, 0.02, 0.98)
	for state in ["normal", "disabled", "focus"]:
		_help_button.add_theme_stylebox_override(state, normal)
	_help_button.add_theme_stylebox_override("hover", hover)
	_help_button.add_theme_stylebox_override("pressed", pressed)

func _show_help_text() -> void:
	if _help_panel:
		_layout_mobile_chrome()
		_help_panel.visible = true

func _hide_help_text() -> void:
	if _help_panel:
		_help_panel.visible = false

## Shift the full-rect HUD root inward by the browser's safe-area insets
## (notch, rounded corners, home indicator). CSS px are converted to design
## units: the short viewport side always equals 720 design units (see
## project.godot stretch settings), so design = css * 720 / min(vw, vh).
func _apply_safe_area() -> void:
	if OS.has_feature("web"):
		_apply_web_safe_area()
	_layout_mobile_chrome()


func _apply_web_safe_area() -> void:
	if not OS.has_feature("web"):
		return
	var raw: Variant = JavaScriptBridge.eval(
		"window.CreatureNet && window.CreatureNet.getSafeAreaJson ? window.CreatureNet.getSafeAreaJson() : ''", true)
	if typeof(raw) != TYPE_STRING or str(raw).is_empty():
		return
	var parsed: Variant = JSON.parse_string(str(raw))
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var d: Dictionary = parsed
	var short_side: float = minf(float(d.get("vw", 0.0)), float(d.get("vh", 0.0)))
	if short_side <= 0.0:
		return
	var to_design: float = 720.0 / short_side
	offset_left = float(d.get("left", 0.0)) * to_design
	offset_top = float(d.get("top", 0.0)) * to_design
	offset_right = -float(d.get("right", 0.0)) * to_design
	offset_bottom = -float(d.get("bottom", 0.0)) * to_design

func _is_narrow_viewport() -> bool:
	var vis := get_viewport_rect().size
	return vis.x < 720.0 or vis.y > vis.x * 1.15


func _layout_mobile_chrome() -> void:
	# Portrait-first chrome: keep top/bottom controls out of each other and
	# out of the HTML build stamp in the bottom-right corner.
	var vis := get_viewport_rect().size
	var vw := vis.x if vis.x > 1.0 else 1280.0
	var vh := vis.y if vis.y > 1.0 else 720.0
	var narrow := _is_narrow_viewport()
	var right_gutter := 210.0
	var stamp_pad := 48.0 if OS.has_feature("web") else 20.0
	if _help_panel:
		var half_w := minf(320.0, maxf(150.0, vw * 0.5 - 12.0))
		var half_h := minf(380.0, maxf(200.0, 260.0 if narrow else 200.0))
		_help_panel.offset_left = -half_w
		_help_panel.offset_right = half_w
		_help_panel.offset_top = -half_h
		_help_panel.offset_bottom = half_h
	if _help_label:
		_help_label.add_theme_font_size_override("font_size", 16 if narrow else 22)
		_help_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	if toast_panel:
		# Below the Beacon cluster. In portrait, sit to the right of the city feed
		# so the two never overlap.
		toast_panel.offset_top = 176.0
		toast_panel.offset_bottom = 232.0 if narrow else 218.0
		if narrow:
			toast_panel.offset_left = 20.0
			toast_panel.offset_right = minf(260.0, vw * 0.5 - 16.0)
		else:
			var th := minf(230.0, maxf(150.0, vw * 0.5 - 16.0))
			toast_panel.offset_left = -th
			toast_panel.offset_right = th
	if _menu_panel:
		# Portrait: drop below the Beacon cluster so Sign Out doesn't cover the bar.
		_menu_panel.offset_left = 12.0
		_menu_panel.offset_right = 196.0
		_menu_panel.offset_top = 176.0 if narrow else 70.0
	var left_span := minf(200.0, maxf(120.0, vw * 0.5 - 16.0))
	var right_span := minf(200.0, maxf(40.0, vw * 0.5 - right_gutter))
	if _haul_hint:
		_haul_hint.offset_left = -left_span + 10.0
		_haul_hint.offset_right = right_span
		_haul_hint.offset_top = -126.0 if narrow else -118.0
		_haul_hint.offset_bottom = -78.0 if narrow else -70.0
	if _deposit_banner:
		_deposit_banner.offset_left = -minf(200.0, left_span + 16.0)
		_deposit_banner.offset_right = minf(200.0, right_span + 16.0)
		_deposit_banner.offset_top = -184.0 if narrow else -176.0
		_deposit_banner.offset_bottom = -128.0 if narrow else -120.0
	if _context_hint:
		_context_hint.offset_left = -minf(260.0, vw * 0.5 - 16.0)
		_context_hint.offset_right = minf(200.0, maxf(40.0, vw * 0.5 - right_gutter))
		_context_hint.offset_top = -72.0
		_context_hint.offset_bottom = -40.0
	var tap := _min_tap_design()
	if menu_button:
		menu_button.custom_minimum_size = Vector2(tap, tap)
		menu_button.offset_left = 10.0
		menu_button.offset_top = 10.0
		menu_button.offset_right = 10.0 + tap
		menu_button.offset_bottom = 10.0 + tap
	if top_bar:
		# Keep the name plate to the right of the (now scale-aware) hamburger.
		var left := 10.0 + tap + 12.0
		var width := top_bar.offset_right - top_bar.offset_left
		if width < 80.0:
			width = 156.0
		top_bar.offset_left = left
		top_bar.offset_right = left + width
	if _menu_panel:
		# Landscape: sit just under the hamburger, not under a stale 64px slot.
		if not narrow:
			_menu_panel.offset_top = 10.0 + tap + 8.0
	_layout_admin_close()
	# Drop lives on the bottom-left, away from Become (right action bar).
	if drop_button:
		var drop_h := 44.0
		var drop_w := 132.0
		drop_button.custom_minimum_size = Vector2(drop_w, drop_h)
		drop_button.anchor_left = 0.0
		drop_button.anchor_top = 1.0
		drop_button.anchor_right = 0.0
		drop_button.anchor_bottom = 1.0
		# Sit just above the region label (which occupies the last ~42 px).
		drop_button.offset_left = 12.0
		drop_button.offset_right = 12.0 + drop_w
		drop_button.offset_bottom = -48.0
		drop_button.offset_top = -48.0 - drop_h
	var bar := get_node_or_null("ActionBar") as Control
	if bar:
		bar.offset_left = -204.0
		bar.offset_top = -400.0
		bar.offset_right = -16.0
		bar.offset_bottom = -stamp_pad
	if move_hint:
		var hint_half := minf(200.0, maxf(110.0, vw * 0.5 - (100.0 if narrow else 16.0)))
		move_hint.offset_left = -hint_half
		move_hint.offset_right = hint_half
		move_hint.offset_bottom = -12.0 if not OS.has_feature("web") else -16.0
		move_hint.offset_top = move_hint.offset_bottom - 24.0


## Keep the bottom-left region label in sync with where the player is standing.
## Cheap: only touches the label when the region name actually changes.
func _refresh_mute_button() -> void:
	if _mute_btn:
		_mute_btn.text = "SFX: Off" if GameSfx.muted else "SFX: On"


func _process(delta: float) -> void:
	_update_pyramid_arrow()
	_hud_action_accum += delta
	if _hud_action_accum < HUD_ACTION_INTERVAL:
		return
	_hud_action_accum = 0.0
	if not region_label:
		return
	var c = GameState.player_creature
	if not c or not is_instance_valid(c):
		if _last_region != "":
			_last_region = ""
			region_label.text = ""
		return
	var region := GameConfig.region_for_tile(c.grid_pos)
	if region != _last_region:
		_last_region = region
		region_label.text = region
	_update_move_hint(c)
	_update_money_buttons(c)

func _update_move_hint(c: Creature) -> void:
	if not move_hint or not move_hint.visible:
		return
	if c and c.is_moving:
		if _move_hint_deadline == 0:
			_move_hint_deadline = Time.get_ticks_msec() + 4000
	if _move_hint_deadline > 0 and Time.get_ticks_msec() >= _move_hint_deadline:
		move_hint.visible = false

## Show "Pick Up <thing>" when eligible money is in reach and "Drop"/"Combine"
## while carrying. Kept cheap: only touches the buttons when state changes.
func _update_money_buttons(c: Creature) -> void:
	if not pickup_button or not drop_button:
		return
	# Auto-pickup: the Pick Up button is retired.
	if pickup_button.visible:
		pickup_button.visible = false
	var carrying: bool = c.is_carrying()
	if drop_button.visible != carrying:
		drop_button.visible = carrying
	if carrying:
		if Time.get_ticks_msec() < _drop_armed_until:
			if drop_button.text != "Tap again to drop":
				drop_button.text = "Tap again to drop"
		else:
			_drop_armed_until = 0
			var drop_text: String = c.drop_label()
			if drop_button.text != drop_text:
				drop_button.text = drop_text
	else:
		_drop_armed_until = 0
	# Steal appears next to a remote player who's hauling loot we can take.
	var can_steal: bool = c.can_steal_now() and not c.is_dead
	if steal_button.visible != can_steal:
		steal_button.visible = can_steal
	if can_steal:
		var steal_text: String = c.steal_label()
		if steal_button.text != steal_text:
			steal_button.text = steal_text
	# Eat Human appears next to Become Human when an alien stands by an NPC.
	var can_eat: bool = c.has_method("can_eat_human_now") and c.can_eat_human_now()
	if eat_button and eat_button.visible != can_eat:
		eat_button.visible = can_eat
	# House context action: Upgrade House / Take Vault / Rob.
	var act: Dictionary = c.house_action() if c.has_method("house_action") else {}
	if house_button.visible:
		house_button.visible = false
	_update_pyramid_action_buttons(c)
	_update_haul_hint(c)
	_update_context_hint(c)

func _setup_action_buttons() -> void:
	become_button.visible = false
	special_button.visible = false
	pop_button.visible = false
	pickup_button.visible = false
	drop_button.visible = false
	steal_button.visible = false
	eat_button.visible = false
	house_button.visible = false
	become_button.focus_mode = Control.FOCUS_NONE
	special_button.focus_mode = Control.FOCUS_NONE
	pop_button.focus_mode = Control.FOCUS_NONE
	pickup_button.focus_mode = Control.FOCUS_NONE
	drop_button.focus_mode = Control.FOCUS_NONE
	steal_button.focus_mode = Control.FOCUS_NONE
	eat_button.focus_mode = Control.FOCUS_NONE
	house_button.focus_mode = Control.FOCUS_NONE
	become_button.pressed.connect(_on_become_pressed)
	special_button.pressed.connect(_on_special_pressed)
	pop_button.pressed.connect(_on_pop_pressed)
	pickup_button.pressed.connect(_on_pickup_pressed)
	drop_button.pressed.connect(_on_drop_pressed)
	steal_button.pressed.connect(_on_steal_pressed)
	eat_button.pressed.connect(_on_eat_pressed)
	house_button.pressed.connect(_on_house_pressed)
	_add_pyramid_action_buttons()

func _player_form() -> String:
	var c = GameState.player_creature
	if c and is_instance_valid(c):
		return c.form_key
	return FormDefs.ALIEN

## "Become <X>" appears only while an alien is standing near a shapeshift target.
func _on_interaction_changed(can_become: bool, form_display: String) -> void:
	var show := can_become and FormDefs.is_alien(_player_form())
	become_button.visible = show
	if show:
		become_button.text = "Become %s" % form_display

## Toggle Pop Out / Special when the player's form changes.
func _on_form_changed(form_key: String) -> void:
	var alien := FormDefs.is_alien(form_key)
	pop_button.visible = not alien
	match form_key:
		FormDefs.ALTIMA:
			special_button.visible = true
			special_button.text = "Speed Burst"
		FormDefs.BBQ_SMOKER:
			special_button.visible = true
			special_button.text = "Smoke Cloud"
		FormDefs.PROPANE, FormDefs.BBQ_GRILL:
			special_button.visible = true
			special_button.text = "Detonate"
		FormDefs.PYRAMID:
			# Illegible alien glyphs — what does it do? Press it and find out.
			special_button.visible = true
			special_button.text = "ΞΘΨΔ"
		FormDefs.HOUSE:
			special_button.visible = false
		FormDefs.MEMPHIS_BEAR:
			special_button.visible = true
			special_button.text = "Climb Tree"
		_:
			special_button.visible = false
	if not alien:
		become_button.visible = false

func _on_become_pressed() -> void:
	var c = GameState.player_creature
	if c and is_instance_valid(c) and c.has_method("begin_shapeshift"):
		c.begin_shapeshift()

func _on_pop_pressed() -> void:
	var c = GameState.player_creature
	if c and is_instance_valid(c) and c.has_method("pop_out"):
		c.pop_out()

func _on_special_pressed() -> void:
	var c = GameState.player_creature
	if c and is_instance_valid(c) and c.has_method("use_special"):
		c.use_special()

func _on_pickup_pressed() -> void:
	var c = GameState.player_creature
	if c and is_instance_valid(c) and c.has_method("pick_up_nearest"):
		c.pick_up_nearest()

func _on_house_pressed() -> void:
	var c = GameState.player_creature
	if c and is_instance_valid(c) and c.has_method("do_house_action"):
		c.do_house_action()

func _on_drop_pressed() -> void:
	var c = GameState.player_creature
	if c == null or not is_instance_valid(c) or not c.has_method("drop_all"):
		return
	GameState.note_player_input()
	var n := int(c.carried_count()) if c.has_method("carried_count") else 1
	# Two or more stacks: require a second tap so Become (across the screen)
	# is never confused with an accidental full drop.
	if n >= 2:
		var now := Time.get_ticks_msec()
		if now > _drop_armed_until:
			_drop_armed_until = now + DROP_CONFIRM_MS
			drop_button.text = "Tap again to drop"
			GameState.show_toast("Tap Drop again to set your cash down")
			return
	_drop_armed_until = 0
	c.drop_all()

func _on_steal_pressed() -> void:
	var c = GameState.player_creature
	if c and is_instance_valid(c) and c.has_method("steal_from_nearest"):
		c.steal_from_nearest()

func _on_eat_pressed() -> void:
	GameState.note_player_input()
	var c = GameState.player_creature
	if c and is_instance_valid(c) and c.has_method("eat_nearest_human"):
		c.eat_nearest_human()


func _mount_pyramid_hud() -> void:
	_pyramid_hud = preload("res://scenes/ui/pyramid_hud.tscn").instantiate()
	add_child(_pyramid_hud)


func _build_haul_hint() -> void:
	_haul_hint = Button.new()
	_haul_hint.name = "HaulHint"
	_haul_hint.visible = false
	_haul_hint.focus_mode = Control.FOCUS_NONE
	_haul_hint.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_haul_hint.offset_left = -180.0
	_haul_hint.offset_top = -118.0
	_haul_hint.offset_right = 180.0
	_haul_hint.offset_bottom = -70.0
	_haul_hint.add_theme_font_size_override("font_size", 16)
	_style_banner_button(_haul_hint, Color(0.12, 0.28, 0.38, 0.92), Color(0.45, 0.92, 1.0), Color(0.92, 0.98, 1.0))
	_haul_hint.pressed.connect(_on_haul_hint_pressed)
	add_child(_haul_hint)
	_deposit_banner = Button.new()
	_deposit_banner.name = "DepositBanner"
	_deposit_banner.visible = false
	_deposit_banner.focus_mode = Control.FOCUS_NONE
	_deposit_banner.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_deposit_banner.offset_left = -200.0
	_deposit_banner.offset_top = -176.0
	_deposit_banner.offset_right = 200.0
	_deposit_banner.offset_bottom = -120.0
	_deposit_banner.add_theme_font_size_override("font_size", 20)
	_style_banner_button(_deposit_banner, Color(0.85, 0.68, 0.12, 0.95), Color(1.0, 0.92, 0.35), Color(0.08, 0.05, 0.0))
	_deposit_banner.pressed.connect(_on_deposit_pressed)
	add_child(_deposit_banner)


func _style_banner_button(btn: Button, fill: Color, border: Color, font_color: Color) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.border_color = border
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	btn.add_theme_stylebox_override("normal", sb)
	var hover := sb.duplicate()
	hover.bg_color = fill.lightened(0.12)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", hover)
	btn.add_theme_color_override("font_color", font_color)
	btn.add_theme_color_override("font_hover_color", font_color)
	btn.add_theme_color_override("font_pressed_color", font_color)


func _update_haul_hint(c: Creature) -> void:
	if _deposit_banner:
		var can_dep := c.has_method("can_deposit_now") and c.can_deposit_now()
		_deposit_banner.visible = can_dep
		if can_dep:
			var lab := "DEPOSIT  —  %s" % c.deposit_label().replace("Deposit ", "")
			if c.has_method("_standing_on_deposit_pad") and c._standing_on_deposit_pad():
				lab = "ON THE RIM  —  %s" % c.deposit_label()
			if _deposit_banner.text != lab:
				_deposit_banner.text = lab
	if not _haul_hint:
		return
	var tiles := c.pyramid_haul_tiles() if c.has_method("pyramid_haul_tiles") else -1
	var bag_full := c.has_method("bag_status") and bool(c.bag_status().get("full", false))
	var show := tiles >= 0 and not (c.has_method("can_deposit_now") and c.can_deposit_now())
	if bag_full:
		show = true
	_haul_hint.visible = show
	if show:
		var lab := "Pyramid Autopilot  ·  %d tiles  ▸" % tiles
		if _haul_hint.text != lab:
			_haul_hint.text = lab


func _on_haul_hint_pressed() -> void:
	GameState.note_player_input()
	var c = GameState.player_creature
	if c and is_instance_valid(c) and c.has_method("go_to_deposit_pad"):
		c.go_to_deposit_pad()
		GameState.show_toast(MemphisLines.heading_autopilot())


func _build_context_hint() -> void:
	_context_hint = Label.new()
	_context_hint.name = "ContextHint"
	_context_hint.visible = false
	_context_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_context_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_context_hint.add_theme_font_size_override("font_size", 16)
	_context_hint.add_theme_color_override("font_color", Color(1.0, 0.92, 0.55))
	_context_hint.add_theme_color_override("font_outline_color", Color(0.04, 0.04, 0.08, 0.95))
	_context_hint.add_theme_constant_override("outline_size", 8)
	_context_hint.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_context_hint.offset_left = -260.0
	_context_hint.offset_right = 260.0
	_context_hint.offset_top = -64.0
	_context_hint.offset_bottom = -28.0
	_context_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_context_hint)


func _update_context_hint(c: Creature) -> void:
	if _context_hint == null:
		return
	if not c or not is_instance_valid(c) or not c.has_method("context_hint"):
		_context_hint.visible = false
		return
	var txt := str(c.context_hint())
	_context_hint.visible = not txt.is_empty()
	if _context_hint.visible and _context_hint.text != txt:
		_context_hint.text = txt


func _build_pyramid_arrow() -> void:
	_pyr_arrow = Control.new()
	_pyr_arrow.name = "PyramidEdgeArrow"
	_pyr_arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pyr_arrow.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pyr_arrow.visible = false
	add_child(_pyr_arrow)
	_pyr_arrow_head = Polygon2D.new()
	_pyr_arrow_head.color = Color(0.35, 0.95, 1.0, 0.95)
	_pyr_arrow_head.polygon = PackedVector2Array([
		Vector2(0, -16), Vector2(12, 10), Vector2(0, 4), Vector2(-12, 10),
	])
	_pyr_arrow.add_child(_pyr_arrow_head)
	_pyr_arrow_label = Label.new()
	_pyr_arrow_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pyr_arrow_label.add_theme_font_size_override("font_size", 15)
	_pyr_arrow_label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.35))
	_pyr_arrow_label.add_theme_color_override("font_outline_color", Color(0.04, 0.05, 0.1, 0.95))
	_pyr_arrow_label.add_theme_constant_override("outline_size", 8)
	_pyr_arrow_label.position = Vector2(-48, 14)
	_pyr_arrow_label.size = Vector2(96, 22)
	_pyr_arrow.add_child(_pyr_arrow_label)


func _update_pyramid_arrow() -> void:
	if _pyr_arrow == null:
		return
	var c = GameState.player_creature
	if c == null or not is_instance_valid(c) or c.is_dead or c.is_spawning:
		_pyr_arrow.visible = false
		return
	var carrying := 0
	if c.has_method("_deposit_charge"):
		carrying = int(c._deposit_charge())
	if carrying <= 0:
		_pyr_arrow.visible = false
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		_pyr_arrow.visible = false
		return
	var rim_tile := MemphisLayout.nearest_deposit_tile(c.grid_pos + Vector2(0.5, 0.5))
	var pad_world := GameConfig.tile_to_world(rim_tile)
	pad_world.y = 0.8
	var vp := get_viewport_rect().size
	# Keep the arrow off HUD buttons: menu / ?, charge bar, announce, action bar.
	var margin := Rect2(88, 150, maxf(8.0, vp.x - 88 - 88), maxf(8.0, vp.y - 150 - 96))
	var behind := cam.is_position_behind(pad_world)
	var screen := cam.unproject_position(pad_world)
	var on_screen := (not behind) and margin.has_point(screen)
	if on_screen:
		_pyr_arrow.visible = false
		return
	var origin := Vector2(vp.x * 0.5, vp.y * 0.55)
	var dest := screen
	if behind:
		dest = origin + (origin - screen)
	var edge := _clamp_to_rect_edge(origin, dest, margin)
	var dir := dest - origin
	if dir.length_squared() < 0.001:
		dir = Vector2(0, -1)
	_pyr_arrow_head.position = edge
	_pyr_arrow_head.rotation = dir.angle() + PI * 0.5
	var tiles := c.pyramid_haul_tiles() if c.has_method("pyramid_haul_tiles") else int(c.grid_pos.distance_to(Vector2(MemphisLayout.DEPOSIT_PAD_TILE)))
	_pyr_arrow_label.text = "%d tiles" % maxi(tiles, 0)
	_pyr_arrow_label.position = edge + Vector2(-48, 16)
	_pyr_arrow.visible = true


func _clamp_to_rect_edge(from: Vector2, to: Vector2, rect: Rect2) -> Vector2:
	# Walk from `from` toward `to` and stop on the inset rect's border.
	var dir := to - from
	if dir.length_squared() < 0.0001:
		return rect.get_center()
	var t := 1.0
	if dir.x > 0.0:
		t = minf(t, (rect.end.x - from.x) / dir.x)
	elif dir.x < 0.0:
		t = minf(t, (rect.position.x - from.x) / dir.x)
	if dir.y > 0.0:
		t = minf(t, (rect.end.y - from.y) / dir.y)
	elif dir.y < 0.0:
		t = minf(t, (rect.position.y - from.y) / dir.y)
	t = clampf(t, 0.0, 1.0)
	return from + dir * t


func _make_action_button(text: String) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.visible = false
	btn.focus_mode = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(188, 56)
	$ActionBar.add_child(btn)
	# Deposit / Overdrive should sit near the other carry actions, above Pop Out.
	$ActionBar.move_child(btn, 0)
	return btn


func _add_pyramid_action_buttons() -> void:
	_deposit_button = _make_action_button("Deposit")
	_deposit_button.pressed.connect(_on_deposit_pressed)
	_overdrive_button = _make_action_button("Overdrive")
	_overdrive_button.pressed.connect(_on_overdrive_pressed)
	_smoker_upgrade_button = _make_action_button("Upgrade Smoker")
	_smoker_upgrade_button.pressed.connect(_on_smoker_upgrade_pressed)
	for i in 3:
		var btn := _make_action_button("Upgrade")
		var idx := i
		btn.pressed.connect(func() -> void: _on_personal_upgrade_pressed(idx))
		_upgrade_buttons.append(btn)


func _update_pyramid_action_buttons(c: Creature) -> void:
	var can_dep := c.has_method("can_deposit_now") and c.can_deposit_now()
	if _deposit_button:
		if _deposit_button.visible != can_dep:
			_deposit_button.visible = can_dep
		if can_dep:
			var lab := c.deposit_label()
			if _deposit_button.text != lab:
				_deposit_button.text = lab
	var can_od := c.has_method("can_overdrive_now") and c.can_overdrive_now()
	if _overdrive_button and _overdrive_button.visible != can_od:
		_overdrive_button.visible = can_od
	var acts: Array = c.personal_upgrade_actions() if c.has_method("personal_upgrade_actions") else []
	for i in _upgrade_buttons.size():
		var btn: Button = _upgrade_buttons[i]
		if i < acts.size():
			var lab := str(acts[i].get("label", "Upgrade"))
			if btn.text != lab:
				btn.text = lab
			btn.visible = true
			btn.set_meta("upgrade_key", str(acts[i].get("key", "")))
		else:
			btn.visible = false
	var smoker: Dictionary = c.smoker_upgrade_action() if c.has_method("smoker_upgrade_action") else {}
	if _smoker_upgrade_button:
		var show_smoker := not smoker.is_empty()
		_smoker_upgrade_button.visible = show_smoker
		if show_smoker:
			var lab := str(smoker.get("label", "Upgrade Smoker"))
			if _smoker_upgrade_button.text != lab:
				_smoker_upgrade_button.text = lab


func _on_deposit_pressed() -> void:
	GameState.note_player_input()
	var c = GameState.player_creature
	if c and is_instance_valid(c) and c.has_method("deposit_carried"):
		c.deposit_carried()


func _on_overdrive_pressed() -> void:
	GameState.note_player_input()
	var c = GameState.player_creature
	if c and is_instance_valid(c) and c.has_method("start_overdrive"):
		c.start_overdrive()


func _on_smoker_upgrade_pressed() -> void:
	GameState.note_player_input()
	var c = GameState.player_creature
	if c and is_instance_valid(c) and c.has_method("do_run_upgrade"):
		c.do_run_upgrade("smoker")


func _on_personal_upgrade_pressed(idx: int) -> void:
	GameState.note_player_input()
	if idx < 0 or idx >= _upgrade_buttons.size():
		return
	var btn: Button = _upgrade_buttons[idx]
	var key := str(btn.get_meta("upgrade_key", ""))
	var c = GameState.player_creature
	if c and is_instance_valid(c) and c.has_method("do_run_upgrade"):
		c.do_run_upgrade(key)


func _on_reset_pyramid_run_pressed() -> void:
	if not _is_admin_player():
		return
	var res: Dictionary = await RunManager.request_reset()
	GameState.show_toast("Pyramid run reset" if bool(res.get("ok", false)) else "Reset failed")


func _on_grant_charge_pressed(amount: int) -> void:
	if not _is_admin_player():
		return
	var res: Dictionary = await RunManager.request_admin_grant(amount)
	GameState.show_toast("Granted %d charge" % amount if bool(res.get("ok", false)) else "Grant failed")


func _on_force_atm_reseed_pressed() -> void:
	if not _is_admin_player():
		return
	if not NetworkService.is_online():
		GameState.show_toast("Offline — can't force ATM reseed")
		return
	var n: int = await NetworkService.admin_force_atm_reseed()
	GameState.show_toast("ATM reseed due on %d machines" % n)

# ---------------------------------------------------------------------------
# Respawn destination choice (Slice 7): shown after the death countdown when
# the player owns a claimed safe house.
# ---------------------------------------------------------------------------

func _build_respawn_choice() -> void:
	_respawn_panel = VBoxContainer.new()
	_respawn_panel.name = "RespawnChoice"
	_respawn_panel.visible = false
	_respawn_panel.set_anchors_preset(Control.PRESET_CENTER)
	_respawn_panel.offset_left = -130.0
	_respawn_panel.offset_right = 130.0
	_respawn_panel.offset_top = -70.0
	_respawn_panel.offset_bottom = 70.0
	_respawn_panel.add_theme_constant_override("separation", 14)
	var title := Label.new()
	title.text = "RESPAWN AT:"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_respawn_panel.add_child(title)
	var safe_btn := Button.new()
	safe_btn.text = "Safe House"
	safe_btn.custom_minimum_size = Vector2(260, 52)
	safe_btn.focus_mode = Control.FOCUS_NONE
	safe_btn.pressed.connect(func(): _choose_respawn("safe"))
	_respawn_panel.add_child(safe_btn)
	var dump_btn := Button.new()
	dump_btn.text = "The Dump"
	dump_btn.custom_minimum_size = Vector2(260, 52)
	dump_btn.focus_mode = Control.FOCUS_NONE
	dump_btn.pressed.connect(func(): _choose_respawn("dump"))
	_respawn_panel.add_child(dump_btn)
	add_child(_respawn_panel)

func _on_respawn_choice_requested(show: bool) -> void:
	_respawn_panel.visible = show

func _choose_respawn(choice: String) -> void:
	_respawn_panel.visible = false
	var c = GameState.player_creature
	if c and is_instance_valid(c) and c.has_method("choose_respawn"):
		c.choose_respawn(choice)

func bind_pain_test(pain_test: Node) -> void:
	_pain_test = pain_test

func bind_main(main: Node) -> void:
	_main = main

func _on_exit_pressed() -> void:
	GameState.note_player_input()
	if _main and is_instance_valid(_main) and _main.has_method("logout_to_onboarding"):
		_main.logout_to_onboarding()
	elif _main and is_instance_valid(_main):
		_main.get_tree().reload_current_scene()

func consumes_pointer_at(screen_pos: Vector2) -> bool:
	if menu_button and menu_button.get_global_rect().has_point(screen_pos):
		return true
	if announce_button and announce_button.visible and announce_button.get_global_rect().has_point(screen_pos):
		return true
	if _menu_panel and _menu_panel.visible and _menu_panel.get_global_rect().has_point(screen_pos):
		return true
	if _announce_panel and _announce_panel.visible and _announce_panel.get_global_rect().has_point(screen_pos):
		return true
	if _help_button and _help_button.get_global_rect().has_point(screen_pos):
		return true
	if _help_panel and _help_panel.visible and _help_panel.get_global_rect().has_point(screen_pos):
		return true
	if _admin_dimmer and _admin_dimmer.visible and _admin_dimmer.get_global_rect().has_point(screen_pos):
		return true
	if _admin_panel and _admin_panel.visible and _admin_panel.get_global_rect().has_point(screen_pos):
		return true
	for btn in [become_button, special_button, pop_button, pickup_button, drop_button, steal_button, eat_button, house_button, _deposit_button, _overdrive_button, _smoker_upgrade_button]:
		if btn and btn.visible and btn.get_global_rect().has_point(screen_pos):
			return true
	for btn in _upgrade_buttons:
		if btn and btn.visible and btn.get_global_rect().has_point(screen_pos):
			return true
	if _pyramid_hud and _pyramid_hud.has_method("consumes_pointer_at") and _pyramid_hud.consumes_pointer_at(screen_pos):
		return true
	if _haul_hint and _haul_hint.visible and _haul_hint.get_global_rect().has_point(screen_pos):
		return true
	if _deposit_banner and _deposit_banner.visible and _deposit_banner.get_global_rect().has_point(screen_pos):
		return true
	if _respawn_panel and _respawn_panel.visible and _respawn_panel.get_global_rect().has_point(screen_pos):
		return true
	return false

func _build_admin_panel() -> void:
	_admin_dimmer = ColorRect.new()
	_admin_dimmer.name = "AdminDimmer"
	_admin_dimmer.color = Color(0, 0, 0, 0.45)
	_admin_dimmer.visible = false
	_admin_dimmer.z_index = 89
	_admin_dimmer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_admin_dimmer.mouse_filter = Control.MOUSE_FILTER_STOP
	_admin_dimmer.gui_input.connect(_on_admin_dimmer_input)
	add_child(_admin_dimmer)

	_admin_panel = Panel.new()
	_admin_panel.name = "AdminPanel"
	_admin_panel.visible = false
	_admin_panel.z_index = 90
	_admin_panel.anchor_left = 0.03
	_admin_panel.anchor_top = 0.05
	_admin_panel.anchor_right = 0.97
	_admin_panel.anchor_bottom = 0.96
	_admin_panel.offset_left = 0
	_admin_panel.offset_top = 0
	_admin_panel.offset_right = 0
	_admin_panel.offset_bottom = 0
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.07, 0.09, 0.13, 0.97)
	panel_style.border_color = Color(0.35, 0.55, 0.75, 1)
	panel_style.set_border_width_all(2)
	panel_style.set_corner_radius_all(12)
	_admin_panel.add_theme_stylebox_override("panel", panel_style)
	add_child(_admin_panel)

	# Content is a padded VBox whose header row owns the X — never a
	# full-rect sibling that can eat clicks meant for the close button.
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	_admin_panel.add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_child(root)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	root.add_child(header)

	var title := Label.new()
	title.text = "ADMIN"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(0.95, 0.85, 0.4))
	header.add_child(title)

	# Close button is a direct child of the panel (top-right), not a header
	# sibling buried under the scroll/confirm dimmer — see _layout_admin_close.

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)

	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	scroll.add_child(body)

	# --- Gameplay toggles ---
	body.add_child(_admin_section("Gameplay"))
	_car_crashes_toggle = CheckButton.new()
	_car_crashes_toggle.text = "Car crashes (off = bumps only)"
	_car_crashes_toggle.button_pressed = GameState.car_crashes_enabled
	_car_crashes_toggle.toggled.connect(_on_car_crashes_toggled)
	_car_crashes_toggle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_car_crashes_toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(_car_crashes_toggle)
	_test_mode_toggle = CheckButton.new()
	_test_mode_toggle.text = "Test mode (tap to teleport)"
	_test_mode_toggle.button_pressed = GameState.admin_test_mode
	_test_mode_toggle.toggled.connect(_on_test_mode_toggled)
	_test_mode_toggle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_test_mode_toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(_test_mode_toggle)

	# --- World ---
	body.add_child(_admin_section("World"))
	var money_row := HBoxContainer.new()
	money_row.add_theme_constant_override("separation", 8)
	body.add_child(money_row)
	money_row.add_child(_admin_btn("Remove all money", func() -> void:
		_confirm_action("Remove all money?", "This deletes every loose cash stack, bag, and vault in the live world.", _on_remove_all_money_pressed)))
	money_row.add_child(_admin_btn("Spawn 20 stacks", _on_spawn_stacks_pressed))
	body.add_child(_admin_btn("Reset ALL world objects", func() -> void:
		_confirm_action("Reset world objects?", "Wipes and reseeds every shared object (cars, cash, ATMs…). The current Pyramid run is not reset.", _on_reset_objects_pressed)))
	body.add_child(_admin_btn("Force ATM reseed due", _on_force_atm_reseed_pressed))

	# --- Run ---
	body.add_child(_admin_section("Run"))
	_run_status_label = Label.new()
	_run_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_run_status_label.add_theme_font_size_override("font_size", 14)
	body.add_child(_run_status_label)
	var pyramid_row := HBoxContainer.new()
	pyramid_row.add_theme_constant_override("separation", 8)
	body.add_child(pyramid_row)
	pyramid_row.add_child(_admin_btn("Reset Pyramid Run", func() -> void:
		_confirm_action("Start a new Pyramid run?", "This zeroes charge, returns everyone to Stage 1, and reseeds world objects. There is no undo.", _on_reset_pyramid_run_pressed)))
	pyramid_row.add_child(_admin_btn("Grant 80 charge", func() -> void: _on_grant_charge_pressed(80)))
	var grant_row := HBoxContainer.new()
	grant_row.add_theme_constant_override("separation", 8)
	body.add_child(grant_row)
	grant_row.add_child(_admin_btn("Grant 200 charge", func() -> void: _on_grant_charge_pressed(200)))

	# --- Broadcast ---
	body.add_child(_admin_section("Broadcast"))
	var announce_row := HBoxContainer.new()
	announce_row.add_theme_constant_override("separation", 8)
	body.add_child(announce_row)
	_announce_input = LineEdit.new()
	_announce_input.placeholder_text = "Announcement message"
	_announce_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_announce_input.custom_minimum_size = Vector2(0, 44)
	announce_row.add_child(_announce_input)
	announce_row.add_child(_admin_btn("Send", _on_broadcast_pressed, false))

	# --- Players ---
	body.add_child(_admin_section("Players"))
	var players_row := HBoxContainer.new()
	players_row.add_theme_constant_override("separation", 8)
	body.add_child(players_row)
	players_row.add_child(_admin_btn("Refresh profiles", _refresh_profiles))
	players_row.add_child(_admin_btn("Clear session / reload", func() -> void:
		_confirm_action("Clear session and reload?", "Signs this client out of the saved session and reloads the game.", _clear_session_and_reload)))
	var profile_scroll := ScrollContainer.new()
	profile_scroll.custom_minimum_size = Vector2(0, 160)
	profile_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(profile_scroll)
	_profiles_list = VBoxContainer.new()
	_profiles_list.add_theme_constant_override("separation", 4)
	_profiles_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	profile_scroll.add_child(_profiles_list)

	# --- Debug ---
	body.add_child(_admin_section("Debug"))
	var worm_row := _make_spin_row("Worms", 0, 100, 100)
	body.add_child(worm_row)
	_worm_spin = worm_row.get_node("Spin") as SpinBox
	var object_row := _make_spin_row("Objects", 0, 250, 250)
	body.add_child(object_row)
	_object_spin = object_row.get_node("Spin") as SpinBox
	body.add_child(_admin_btn("Start pain test", _on_pain_test_pressed))
	var logs_title := Label.new()
	logs_title.text = "Logs"
	logs_title.add_theme_color_override("font_color", Color(0.75, 0.8, 0.88))
	body.add_child(logs_title)
	_logs_text = TextEdit.new()
	_logs_text.editable = false
	_logs_text.wrap_mode = TextEdit.LINE_WRAPPING_NONE
	_logs_text.custom_minimum_size = Vector2(0, 140)
	_logs_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_logs_text.scroll_fit_content_height = false
	body.add_child(_logs_text)
	_refresh_logs()
	_refresh_car_crashes_toggle()
	_refresh_run_status()

	_confirm_dimmer = ColorRect.new()
	_confirm_dimmer.name = "AdminConfirm"
	_confirm_dimmer.color = Color(0, 0, 0, 0.62)
	_confirm_dimmer.visible = false
	_confirm_dimmer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_confirm_dimmer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_confirm_dimmer.z_index = 20
	_admin_panel.add_child(_confirm_dimmer)

	_admin_close_btn = Button.new()
	_admin_close_btn.name = "AdminClose"
	_admin_close_btn.text = "X"
	_admin_close_btn.focus_mode = Control.FOCUS_NONE
	_admin_close_btn.z_index = 40
	_admin_close_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	_admin_close_btn.pressed.connect(_close_admin_panel)
	_admin_panel.add_child(_admin_close_btn)
	_layout_admin_close()


func _admin_section(title: String) -> Label:
	var lab := Label.new()
	lab.text = title.to_upper()
	lab.add_theme_font_size_override("font_size", 15)
	lab.add_theme_color_override("font_color", Color(0.7, 0.86, 1.0))
	return lab


func _admin_btn(text: String, cb: Callable, expand: bool = true) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = Vector2(0, 46)
	btn.focus_mode = Control.FOCUS_NONE
	if expand:
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.pressed.connect(cb)
	return btn


func _confirm_action(title: String, body: String, cb: Callable) -> void:
	for ch in _confirm_dimmer.get_children():
		ch.queue_free()
	var card := PanelContainer.new()
	card.set_anchors_preset(Control.PRESET_CENTER)
	card.offset_left = -160
	card.offset_top = -140
	card.offset_right = 160
	card.offset_bottom = 140
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.1, 0.12, 0.16, 1)
	style.border_color = Color(0.95, 0.76, 0.25)
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.content_margin_left = 16
	style.content_margin_right = 16
	style.content_margin_top = 16
	style.content_margin_bottom = 16
	card.add_theme_stylebox_override("panel", style)
	_confirm_dimmer.add_child(card)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	card.add_child(vb)
	var tlab := Label.new()
	tlab.text = title
	tlab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tlab.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tlab.add_theme_font_size_override("font_size", 18)
	vb.add_child(tlab)
	var blab := Label.new()
	blab.text = body
	blab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	blab.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(blab)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	vb.add_child(row)
	var cancel := _admin_btn("Cancel", func() -> void: _set_confirm_visible(false))
	var ok := _admin_btn("Confirm", func() -> void:
		_set_confirm_visible(false)
		cb.call())
	row.add_child(cancel)
	row.add_child(ok)
	_set_confirm_visible(true)


func _refresh_car_crashes_toggle() -> void:
	if _car_crashes_toggle:
		_car_crashes_toggle.set_pressed_no_signal(GameState.car_crashes_enabled)


func _refresh_run_status() -> void:
	if _run_status_label == null:
		return
	if not RunManager.is_available():
		_run_status_label.text = "Pyramid run: (unavailable)"
		return
	_run_status_label.text = "Run #%d  ·  Stage %d  ·  %s / %s  ·  %s" % [
		RunManager.run_number,
		RunManager.stage,
		RunDefs.format_dollars(RunManager.charge),
		RunDefs.format_dollars(RunDefs.CHARGE_CAP),
		RunManager.status,
	]


func _on_car_crashes_toggled(enabled: bool) -> void:
	if not _is_admin_player():
		_refresh_car_crashes_toggle()
		return
	var synced := await NetworkService.set_car_crashes_setting(enabled)
	if synced:
		GameState.show_toast("Car crashes %s (synced)" % ("ON" if enabled else "OFF"))
	else:
		GameState.show_toast("Car crashes %s (this session only — run migration-game-settings.sql to sync)" % ("ON" if enabled else "OFF"))


func _on_unstuck_pressed() -> void:
	GameState.note_player_input()
	var c = GameState.player_creature
	if c and is_instance_valid(c) and c.has_method("request_unstuck"):
		c.request_unstuck()
	else:
		GameState.show_toast("Can't Unstuck right now.")


func _make_spin_row(label_text: String, min_value: float, max_value: float, value: float) -> HBoxContainer:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = label_text
	label.custom_minimum_size = Vector2(100, 0)
	row.add_child(label)
	var spin := SpinBox.new()
	spin.name = "Spin"
	spin.min_value = min_value
	spin.max_value = max_value
	spin.step = 1
	spin.value = value
	spin.custom_minimum_size = Vector2(100, 0)
	row.add_child(spin)
	return row

func _is_admin_player() -> bool:
	var c = GameState.player_creature
	return c != null and c.creature_name.to_upper() == "MOE"

func _set_confirm_visible(on: bool) -> void:
	if not _confirm_dimmer:
		return
	_confirm_dimmer.visible = on
	_confirm_dimmer.mouse_filter = Control.MOUSE_FILTER_STOP if on else Control.MOUSE_FILTER_IGNORE


## At least 48 *client* pixels, converted into HUD design units.
## Stretch mode maps the short window side to 720, so get_visible_rect() is
## already in design units and cannot be used as the pixel size.
func _min_tap_design() -> float:
	var win := DisplayServer.window_get_size()
	var short_px := float(mini(win.x, win.y))
	if short_px <= 1.0:
		return 90.0
	return maxf(64.0, ceilf(48.0 * 720.0 / short_px))


func _layout_admin_close() -> void:
	if not _admin_close_btn:
		return
	var tap := _min_tap_design()
	_admin_close_btn.custom_minimum_size = Vector2(tap, tap)
	_admin_close_btn.anchor_left = 1.0
	_admin_close_btn.anchor_top = 0.0
	_admin_close_btn.anchor_right = 1.0
	_admin_close_btn.anchor_bottom = 0.0
	_admin_close_btn.offset_left = -10.0 - tap
	_admin_close_btn.offset_top = 8.0
	_admin_close_btn.offset_right = -10.0
	_admin_close_btn.offset_bottom = 8.0 + tap


func _close_admin_panel() -> void:
	_set_confirm_visible(false)
	if _admin_panel:
		_admin_panel.visible = false
	if _admin_dimmer:
		_admin_dimmer.visible = false


func _on_admin_dimmer_input(event: InputEvent) -> void:
	var tap := false
	if event is InputEventMouseButton:
		tap = event.pressed and event.button_index == MOUSE_BUTTON_LEFT
	elif event is InputEventScreenTouch:
		tap = event.pressed
	if not tap:
		return
	if _confirm_dimmer and _confirm_dimmer.visible:
		return
	_close_admin_panel()


func _input(event: InputEvent) -> void:
	# Close the admin sheet even if a full-rect child would swallow the X or
	# a LineEdit would eat Escape before _unhandled_input.
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		if _handle_cancel():
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_cancel"):
		if _handle_cancel():
			get_viewport().set_input_as_handled()
		return
	if not _admin_panel or not _admin_panel.visible:
		return
	if _confirm_dimmer and _confirm_dimmer.visible:
		return
	var tap := false
	var pos := Vector2.ZERO
	if event is InputEventMouseButton:
		tap = event.pressed and event.button_index == MOUSE_BUTTON_LEFT
		pos = event.position
	elif event is InputEventScreenTouch:
		tap = event.pressed
		pos = event.position
	if not tap or _admin_close_btn == null:
		return
	if _admin_close_btn.get_global_rect().grow(8.0).has_point(pos):
		_close_admin_panel()
		get_viewport().set_input_as_handled()


func _handle_cancel() -> bool:
	if _confirm_dimmer and _confirm_dimmer.visible:
		_set_confirm_visible(false)
		return true
	if _admin_panel and _admin_panel.visible:
		_close_admin_panel()
		return true
	if _menu_panel and _menu_panel.visible:
		_menu_panel.visible = false
		return true
	return false


func _unhandled_input(event: InputEvent) -> void:
	var cancel := event.is_action_pressed("ui_cancel")
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		cancel = true
	if not cancel:
		return
	if _handle_cancel():
		get_viewport().set_input_as_handled()


func _toggle_admin_panel() -> void:
	# Guard: only MOE may open the admin panel, even if the button was somehow hit.
	if not _is_admin_player():
		_close_admin_panel()
		return
	if _admin_panel.visible:
		_close_admin_panel()
		return
	_admin_panel.visible = true
	if _admin_dimmer:
		_admin_dimmer.visible = true
	_refresh_profiles()
	_refresh_logs()
	_refresh_car_crashes_toggle()
	_refresh_run_status()

func _on_remove_all_money_pressed() -> void:
	if not NetworkService.is_online():
		GameState.show_toast("Offline — can't touch shared money")
		return
	var n: int = await NetworkService.admin_delete_all_money()
	GameState.show_toast("Removed %d money objects" % n)

func _on_spawn_stacks_pressed() -> void:
	if not NetworkService.is_online():
		GameState.show_toast("Offline — can't spawn shared money")
		return
	var created: Array = await NetworkService.admin_spawn_money_stacks(20)
	GameState.show_toast("Spawned %d money stacks" % created.size())

func _on_test_mode_toggled(enabled: bool) -> void:
	if not _is_admin_player():
		GameState.admin_test_mode = false
		if _test_mode_toggle:
			_test_mode_toggle.button_pressed = false
		return
	GameState.admin_test_mode = enabled
	GameState.show_toast("Test mode: tap to teleport" if enabled else "Test mode off")

func _on_reset_objects_pressed() -> void:
	if not NetworkService.is_online():
		GameState.show_toast("Offline — can't reset shared objects")
		return
	var ok: bool = await NetworkService.admin_reset_world_objects()
	GameState.show_toast("World objects reset" if ok else "Reset failed — see logs")

func _on_broadcast_pressed() -> void:
	if not _is_admin_player():
		return
	var msg := _announce_input.text.strip_edges()
	if msg.is_empty():
		GameState.show_toast("Type an announcement first")
		return
	if not NetworkService.is_online():
		GameState.show_toast("Offline — can't broadcast")
		return
	var ok: bool = await NetworkService.create_announcement(msg)
	GameState.show_toast("Announcement broadcast!" if ok else "Broadcast failed — see logs")
	if ok:
		_announce_input.text = ""

func _clear_session_and_reload() -> void:
	NetworkService.clear_saved_session()
	GameState.player_data.clear()
	GameState.player_creature = null
	get_tree().reload_current_scene()

func _on_pain_test_pressed() -> void:
	if _pain_test and _pain_test.has_method("start"):
		if _pain_test.is_active():
			GameState.show_toast("Pain test already running")
			return
		_pain_test.start(int(_worm_spin.value), int(_object_spin.value))

func _refresh_profiles() -> void:
	if not _profiles_list:
		return
	for ch in _profiles_list.get_children():
		ch.queue_free()
	var rows := await NetworkService.fetch_all_creatures()
	if rows.is_empty():
		var empty := Label.new()
		empty.text = "No profiles found"
		_profiles_list.add_child(empty)
		return
	for row in rows:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		_add_profile_row(row)

func _add_profile_row(row: Dictionary) -> void:
	var creature_id := str(row.get("id", ""))
	var profile_name := str(row.get("name", "Creature"))
	var item := HBoxContainer.new()
	var label := Label.new()
	label.text = "%s  -  %s" % [profile_name, _format_last_login(str(row.get("last_active", "")))]
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	item.add_child(label)
	var delete_btn := Button.new()
	delete_btn.text = "delete"
	delete_btn.pressed.connect(func():
		_confirm_action("Delete profile %s?" % profile_name, "This cannot be undone.", func() -> void: _delete_profile(creature_id, profile_name)))
	item.add_child(delete_btn)
	_profiles_list.add_child(item)

## Supabase `last_active` (ISO 8601 UTC) → "YYYY-MM-DD HH:MM" in device-local
## time for the admin profile list.
func _format_last_login(iso: String) -> String:
	if iso.is_empty() or iso == "<null>":
		return "never"
	# Trim fractional seconds / timezone suffix; Supabase stores UTC.
	var trimmed := iso
	for sep in [".", "+", "Z"]:
		var idx := trimmed.find(sep)
		if idx >= 0:
			trimmed = trimmed.substr(0, idx)
	var unix := Time.get_unix_time_from_datetime_string(trimmed)
	if unix <= 0:
		return iso
	unix += int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	var stamp := Time.get_datetime_string_from_unix_time(unix).replace("T", " ")
	return stamp.substr(0, 16) # drop the seconds

func _delete_profile(creature_id: String, profile_name: String) -> void:
	var ok := await NetworkService.delete_creature_profile(creature_id)
	if ok:
		GameState.show_toast("Deleted profile %s" % profile_name)
	else:
		GameState.show_toast("Could not delete %s - check logs" % profile_name)
	_refresh_profiles()

func _refresh_logs() -> void:
	if not _logs_text:
		return
	var text := ""
	for line in GameState.admin_logs:
		text += line + "\n"
	_logs_text.text = text

func _append_log_line(line: String) -> void:
	if not _logs_text:
		return
	_logs_text.text += line + "\n"
	_logs_text.set_caret_line(_logs_text.get_line_count())

func _refresh_stats() -> void:
	var c = GameState.player_creature
	if not c:
		if _menu_admin_btn:
			_menu_admin_btn.visible = false
		return
	name_label.text = c.creature_name
	if top_bar and name_label:
		var fs := name_label.get_theme_font_size("font_size")
		var font := name_label.get_theme_font("font")
		if font:
			var text_w := font.get_string_size(
				name_label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			top_bar.offset_right = top_bar.offset_left + clampf(text_w + 24.0, 120.0, 180.0)
	# Admin lives in the menu dropdown now — MOE only.
	if _menu_admin_btn:
		_menu_admin_btn.visible = _is_admin_player()
	if not _is_admin_player() and _admin_panel and _admin_panel.visible:
		_admin_panel.visible = false

func _show_toast(msg: String) -> void:
	toast_label.text = msg
	toast_panel.visible = true
	var tween := create_tween()
	tween.tween_interval(4.0)
	tween.tween_callback(func(): toast_panel.visible = false)
