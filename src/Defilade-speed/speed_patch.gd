extends Node
## Defilade 游戏倍速调节补丁（内置悬浮 UI + 快捷键）
##
## 特点：
##   · 10 个默认倍速档位：0.1x / 0.25x / 0.5x / 0.75x / 1x / 1.5x / 2x / 3x / 4x / 8x
##   · 仅在单人/教程/观战对局内显示并生效；主菜单、回放（沿用游戏自带回放倍速）、
##     联机模式（防止双方时钟不同步）下自动恢复 1x 并隐藏面板
##   · 悬浮条默认位于顶部居中，可拖动位置（自动记住）、可展开/收起全部档位、F4 一键显隐
##   · 快捷键：- 或 [ 减速，= 或 ] 加速，Backspace 恢复 1x，F4 显隐悬浮条
##   · 战术暂停（SPACE）期间同样可以提前切换好下一档倍速
##
## 可选配置：Defilade-speed/speed.cfg（键=值，# 开头为注释）
##   speeds=0.1,0.25,0.5,0.75,1,1.5,2,3,4,8
##   default=1
##   show_bar=1
##   expanded=0

const TAG := "[speed]"
const CFG_REL := "Defilade-speed/speed.cfg"
const USER_PREFS := "user://defilade_retail_speed.cfg"
const DEFAULT_SPEEDS: Array[float] = [0.1, 0.25, 0.5, 0.75, 1.0, 1.5, 2.0, 3.0, 4.0, 8.0]

# Defilade HUD 配色风格（深色半透明底 + 暖琥珀高亮）
const C_BG := Color(0.08, 0.09, 0.11, 0.86)
const C_BG_HOVER := Color(0.16, 0.18, 0.22, 0.94)
const C_RIM := Color(0.32, 0.35, 0.40, 0.75)
const C_ON_BG := Color(0.76, 0.54, 0.16, 0.92)
const C_ON_RIM := Color(0.95, 0.74, 0.30, 0.95)
const C_INK := Color(0.93, 0.93, 0.91, 1.0)
const C_DIM := Color(0.72, 0.74, 0.77, 1.0)
const C_DARK_INK := Color(0.08, 0.08, 0.09, 1.0)

var _cfg := {}
var _speeds: Array[float] = []
var _default_idx := 4
var _idx := 4
var _bar_enabled := true
var _expanded := false
var _in_match := false
var _base_max_phys := 8

var _layer: CanvasLayer = null
var _root_ctrl: Control = null
var _panel: PanelContainer = null
var _tray: PanelContainer = null
var _grip_lbl: Label = null
var _minus_btn: Button = null
var _cur_btn: Button = null
var _plus_btn: Button = null
var _tier_btns: Array[Button] = []

var _dragging := false
var _drag_offset := Vector2.ZERO
var _saved_pos := Vector2(-1.0, -1.0)
var _pos_initialized := false


func _enter_tree() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_base_max_phys = Engine.max_physics_steps_per_frame
	_load_cfg()
	_load_user_prefs()


func _ready() -> void:
	_build_ui()
	_sync_ui()
	print("%s patch loaded (%d tiers, default=%s, hotkeys: -/[ slower, =/] faster, Backspace=1x, F4=toggle bar)" % [
		TAG, _speeds.size(), _fmt_speed(_speeds[_default_idx])])


func _exit_tree() -> void:
	Engine.time_scale = 1.0
	Engine.max_physics_steps_per_frame = _base_max_phys


func _process(_delta: float) -> void:
	var active := _is_controllable_match()
	if active != _in_match:
		_in_match = active
		if _in_match:
			_idx = _default_idx
			_apply_speed()
			_position_panel_if_needed()
		else:
			_reset_engine_speed()
		_sync_ui()
		return

	if not _in_match:
		return

	# 保底：防止外部偶发重置 time_scale（仅在非暂停且非回放/非联机时维持）
	var want := _speeds[_idx]
	if not is_equal_approx(Engine.time_scale, want):
		_apply_speed()


func _input(event: InputEvent) -> void:
	if not _in_match:
		return
	if not (event is InputEventKey):
		return
	var ke := event as InputEventKey
	if not ke.pressed or ke.echo:
		return
	if ke.ctrl_pressed or ke.alt_pressed or ke.meta_pressed:
		return
	# 正在输入框打字时不拦截快捷键
	var vp := get_viewport()
	if vp != null:
		var focus := vp.gui_get_focus_owner()
		if focus is LineEdit or focus is TextEdit:
			return

	match ke.keycode:
		KEY_MINUS, KEY_KP_SUBTRACT, KEY_BRACKETLEFT:
			_step(-1)
			get_viewport().set_input_as_handled()
		KEY_EQUAL, KEY_PLUS, KEY_KP_ADD, KEY_BRACKETRIGHT:
			_step(1)
			get_viewport().set_input_as_handled()
		KEY_BACKSPACE, KEY_KP_0:
			_set_idx(_default_idx)
			get_viewport().set_input_as_handled()
		KEY_F4:
			_bar_enabled = not _bar_enabled
			_sync_ui()
			get_viewport().set_input_as_handled()


# ---------------------------------------------------------------- 状态判定

func _is_controllable_match() -> bool:
	# 1. 联机模式下严禁改本地 time_scale，避免与对方不同步
	if Net.role != Net.Role.OFF:
		return false
	# 2. 回放模式沿用游戏自带回放倍速
	if ReplayPlay.active:
		return false
	var game := _get_game()
	if game == null:
		return false
	# 3. 仍在主菜单或战前配置菜单时隐藏
	for prop in ["tester_menu", "menu", "army_menu", "force_menu", "loadout_menu"]:
		var m = game.get(prop)
		if m != null and is_instance_valid(m) and m is CanvasItem and (m as CanvasItem).visible:
			return false
		if m != null and is_instance_valid(m) and m is CanvasLayer and (m as CanvasLayer).visible:
			return false
	# 4. 对局内必定存在 pause_menu 节点（无论暂停菜单是否展开）
	var pm = game.get("pause_menu")
	if pm == null or not is_instance_valid(pm):
		return false
	return true


func _get_game() -> Node:
	var tree := get_tree()
	if tree == null:
		return null
	var cur := tree.current_scene
	if cur != null and cur.get("pause_menu") != null:
		return cur
	for child in tree.root.get_children():
		if child != null and child.get("pause_menu") != null:
			return child
	return null


func _is_zh() -> bool:
	if TranslationServer.get_locale().begins_with("zh"):
		return true
	var p := get_parent()
	if p != null and p.get_script() != null:
		return String(p.get_script().resource_path).contains("Defilade-zh-CN")
	return false


# ---------------------------------------------------------------- 变速核心

func _step(delta_idx: int) -> void:
	_set_idx(clampi(_idx + delta_idx, 0, _speeds.size() - 1))


func _set_idx(new_idx: int) -> void:
	new_idx = clampi(new_idx, 0, _speeds.size() - 1)
	if new_idx == _idx and is_equal_approx(Engine.time_scale, _speeds[_idx]):
		return
	_idx = new_idx
	if _in_match:
		_apply_speed()
	_sync_ui()


func _apply_speed() -> void:
	var s := _speeds[_idx]
	Engine.time_scale = s
	if s > 1.0:
		Engine.max_physics_steps_per_frame = maxi(_base_max_phys, ceili(s * 2.0) + 2)
	else:
		Engine.max_physics_steps_per_frame = _base_max_phys


func _reset_engine_speed() -> void:
	Engine.time_scale = 1.0
	Engine.max_physics_steps_per_frame = _base_max_phys


func _fmt_speed(v: float) -> String:
	if is_equal_approx(v, roundf(v)):
		return "%d×" % int(roundf(v))
	if is_equal_approx(v * 10.0, roundf(v * 10.0)):
		return "%.1f×" % v
	return "%.2f×" % v


# ---------------------------------------------------------------- 内置悬浮 UI

func _build_ui() -> void:
	_layer = CanvasLayer.new()
	_layer.name = "DefiladeSpeedHUD"
	_layer.layer = 65
	_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_layer)

	_root_ctrl = Control.new()
	_root_ctrl.name = "SpeedRoot"
	_root_ctrl.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root_ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_root_ctrl)

	var vbox := VBoxContainer.new()
	vbox.name = "SpeedDock"
	vbox.add_theme_constant_override("separation", 4)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root_ctrl.add_child(vbox)

	# 顶部紧凑条
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", _make_box(C_BG, C_RIM, 6, 6, 3))
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.gui_input.connect(_on_panel_gui_input)
	vbox.add_child(_panel)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 4)
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	_panel.add_child(hbox)

	_grip_lbl = Label.new()
	_grip_lbl.text = "⋮⋮"
	_grip_lbl.add_theme_font_size_override("font_size", 13)
	_grip_lbl.add_theme_color_override("font_color", C_DIM)
	_grip_lbl.mouse_filter = Control.MOUSE_FILTER_PASS
	_grip_lbl.mouse_default_cursor_shape = Control.CURSOR_MOVE
	hbox.add_child(_grip_lbl)

	_minus_btn = _make_btn("−", 26)
	_minus_btn.pressed.connect(func(): _step(-1))
	hbox.add_child(_minus_btn)

	_cur_btn = _make_btn("1× ▾", 68)
	_cur_btn.pressed.connect(_toggle_tray)
	_cur_btn.gui_input.connect(_on_cur_btn_gui_input)
	hbox.add_child(_cur_btn)

	_plus_btn = _make_btn("+", 26)
	_plus_btn.pressed.connect(func(): _step(1))
	hbox.add_child(_plus_btn)

	# 展开的全部档位条
	_tray = PanelContainer.new()
	_tray.add_theme_stylebox_override("panel", _make_box(C_BG, C_RIM, 6, 6, 4))
	_tray.visible = _expanded
	vbox.add_child(_tray)

	var grid := GridContainer.new()
	grid.columns = mini(5, maxi(1, _speeds.size()))
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	_tray.add_child(grid)

	_tier_btns.clear()
	for i in _speeds.size():
		var b := _make_btn(_fmt_speed(_speeds[i]), 48)
		var idx := i
		b.pressed.connect(func(): _set_idx(idx))
		grid.add_child(b)
		_tier_btns.append(b)


func _make_btn(label: String, min_w: int) -> Button:
	var b := Button.new()
	b.text = label
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(min_w, 24)
	b.add_theme_font_size_override("font_size", 13)
	_style_btn(b, false)
	return b


func _style_btn(b: Button, active: bool) -> void:
	if active:
		b.add_theme_stylebox_override("normal", _make_box(C_ON_BG, C_ON_RIM, 4, 6, 2))
		b.add_theme_stylebox_override("hover", _make_box(C_ON_BG.lightened(0.08), C_ON_RIM, 4, 6, 2))
		b.add_theme_stylebox_override("pressed", _make_box(C_ON_BG.darkened(0.1), C_ON_RIM, 4, 6, 2))
		b.add_theme_color_override("font_color", C_DARK_INK)
		b.add_theme_color_override("font_hover_color", C_DARK_INK)
		b.add_theme_color_override("font_pressed_color", C_DARK_INK)
	else:
		b.add_theme_stylebox_override("normal", _make_box(Color(0.13, 0.15, 0.18, 0.90), C_RIM, 4, 6, 2))
		b.add_theme_stylebox_override("hover", _make_box(C_BG_HOVER, C_ON_RIM, 4, 6, 2))
		b.add_theme_stylebox_override("pressed", _make_box(Color(0.22, 0.24, 0.28, 0.95), C_ON_RIM, 4, 6, 2))
		b.add_theme_color_override("font_color", C_INK)
		b.add_theme_color_override("font_hover_color", Color.WHITE)
		b.add_theme_color_override("font_pressed_color", Color.WHITE)


func _make_box(bg: Color, border: Color, radius: int, pad_x: int, pad_y: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


func _toggle_tray() -> void:
	_expanded = not _expanded
	_sync_ui()


func _on_cur_btn_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
			_set_idx(_default_idx)
			get_viewport().set_input_as_handled()


func _on_panel_gui_input(event: InputEvent) -> void:
	var dock: Control = _panel.get_parent()
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_dragging = true
				_drag_offset = mb.global_position - dock.position
			else:
				if _dragging:
					_dragging = false
					_saved_pos = dock.position
					_save_user_prefs()
	elif event is InputEventMouseMotion and _dragging:
		var mm := event as InputEventMouseMotion
		var vp_size := get_viewport().get_visible_rect().size
		var sz := dock.size
		var next := mm.global_position - _drag_offset
		next.x = clampf(next.x, 4.0, maxf(4.0, vp_size.x - sz.x - 4.0))
		next.y = clampf(next.y, 4.0, maxf(4.0, vp_size.y - sz.y - 4.0))
		dock.position = next


func _position_panel_if_needed() -> void:
	if _panel == null or _panel.get_parent() == null:
		return
	var dock: Control = _panel.get_parent()
	var vp := get_viewport()
	if vp == null:
		return
	var vp_size := vp.get_visible_rect().size
	if _saved_pos.x >= 0.0 and _saved_pos.y >= 0.0:
		dock.position = Vector2(
			clampf(_saved_pos.x, 4.0, maxf(4.0, vp_size.x - 160.0)),
			clampf(_saved_pos.y, 4.0, maxf(4.0, vp_size.y - 40.0))
		)
		_pos_initialized = true
	elif not _pos_initialized:
		dock.position = Vector2(maxf(12.0, vp_size.x - 440.0), 12.0)
		_pos_initialized = true


func _sync_ui() -> void:
	if _layer == null:
		return
	_layer.visible = _in_match and _bar_enabled
	if not _layer.visible:
		return
	var zh := _is_zh()
	var cur_str := _fmt_speed(_speeds[_idx])
	var arrow := "▴" if _expanded else "▾"
	_cur_btn.text = "%s %s" % [cur_str, arrow]
	_style_btn(_cur_btn, _idx != _default_idx)
	_minus_btn.disabled = _idx <= 0
	_plus_btn.disabled = _idx >= _speeds.size() - 1
	_tray.visible = _expanded

	if zh:
		_grip_lbl.tooltip_text = "按住拖动位置（F4 隐藏/显示）"
		_minus_btn.tooltip_text = "减速一档（快捷键 - 或 [）"
		_plus_btn.tooltip_text = "加速一档（快捷键 = 或 ]）"
		_cur_btn.tooltip_text = "左键展开全部倍速档位 / 右键恢复 1×（快捷键 Backspace）"
	else:
		_grip_lbl.tooltip_text = "Drag to move (F4 hide/show)"
		_minus_btn.tooltip_text = "Slower (- or [)"
		_plus_btn.tooltip_text = "Faster (= or ])"
		_cur_btn.tooltip_text = "Left-click: all tiers / Right-click: reset 1x (Backspace)"

	for i in _tier_btns.size():
		_style_btn(_tier_btns[i], i == _idx)


# ---------------------------------------------------------------- 配置

func _load_cfg() -> void:
	var path := OS.get_executable_path().get_base_dir().path_join(CFG_REL)
	if FileAccess.file_exists(path):
		var f := FileAccess.open(path, FileAccess.READ)
		if f != null:
			while not f.eof_reached():
				var line := f.get_line().strip_edges()
				if line == "" or line.begins_with("#"):
					continue
				var eq := line.find("=")
				if eq >= 0:
					_cfg[line.substr(0, eq).strip_edges()] = line.substr(eq + 1).strip_edges()

	_speeds.clear()
	var raw_list := String(_cfg.get("speeds", ""))
	if raw_list != "":
		for s in raw_list.split(",", false):
			var v := float(s.strip_edges())
			if v >= 0.05 and v <= 20.0:
				_speeds.append(v)
	if _speeds.is_empty():
		_speeds = DEFAULT_SPEEDS.duplicate()
	_speeds.sort()

	var def_val := float(_cfg.get("default", 1.0))
	_default_idx = 0
	var best_diff := 9999.0
	for i in _speeds.size():
		var d := absf(_speeds[i] - def_val)
		if d < best_diff:
			best_diff = d
			_default_idx = i
	_idx = _default_idx
	_bar_enabled = int(_cfg.get("show_bar", 1)) != 0
	_expanded = int(_cfg.get("expanded", 0)) != 0


func _load_user_prefs() -> void:
	var cf := ConfigFile.new()
	if cf.load(USER_PREFS) == OK:
		var x := float(cf.get_value("ui", "pos_x", -1.0))
		var y := float(cf.get_value("ui", "pos_y", -1.0))
		if x >= 0.0 and y >= 0.0:
			_saved_pos = Vector2(x, y)


func _save_user_prefs() -> void:
	var cf := ConfigFile.new()
	cf.set_value("ui", "pos_x", _saved_pos.x)
	cf.set_value("ui", "pos_y", _saved_pos.y)
	cf.save(USER_PREFS)

