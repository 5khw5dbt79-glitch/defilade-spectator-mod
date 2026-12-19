extends Control
## Defilade 正式版 v0.1.250 独立老兵服役档案 UI（可独立运行，也可与观战 HUD 协同）
## 作者：RyanGevin
## 特性：
##   - 自带独立 CanvasLayer（layer=72），不受 F7 隐藏观战 HUD 影响，且不硬依赖 spectator_hud.gd
##   - 可自由拖动的 4 页档案窗（王牌名册 / 现役老兵 / 阵亡纪念墙 / 战斗日志）+ 实时战绩总览条
##   - 内置独立赛后战报模块（hud_aar_summary.gd），单人纯老兵模式下局末自动弹出并归档
##   - 兼容完整观战模式（共用小地图锚点、镜头跳转、性能监控与选定单位）

const MOD_AUTHOR := "RyanGevin"
const AAR_SCRIPT = preload("res://Defilade-spectator/hud_aar_summary.gd")

var hud: Variant = null
var standalone := false
var host_layer: CanvasLayer = null
var mgr := preload("res://Defilade-spectator/veteran_mgr.gd").new()
var aar: Control = null

var opened := false
var stars := true
var tab := 0
var due := 0
var draw_due := 0
var drawn := false
var last_epoch := -1
var _rank_ins_cls: Script = null
var _ins_tried := false

var panel := PanelContainer.new()
var title_lbl := Label.new()
var stat_lbl := RichTextLabel.new()
var text_box := RichTextLabel.new()
var card := Label.new()
var dock_btn: Button = null
var aar_btn: Button = null
var tab_btns: Array = []
var rate_btn: Button
var boost_btn: Button
var feed_btn: Button
var stars_btn: Button
var mode_btn: Button

var _dragging := false
var _drag_off := Vector2.ZERO
var _user_pos := Vector2(-1.0, -1.0)
var _solo_game: Node = null
var _solo_game_at := 0
var _solo_match_t0 := 0
var _solo_aar_shown := false


func init(h: Variant = null, parent_node: Node = null) -> void:
	hud = h
	standalone = (hud == null)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	host_layer = CanvasLayer.new()
	host_layer.name = "VeteranDossierLayer"
	host_layer.layer = 72
	var attach_to: Node = parent_node
	if attach_to == null and hud != null and is_instance_valid(hud as Object) and hud is Node:
		attach_to = hud as Node
	if attach_to != null:
		attach_to.add_child(host_layer)
	host_layer.add_child(self)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mgr.connect_native()
	add_child(mgr.feed)

	# 独立赛后战报层（挂在同层最高序）
	aar = AAR_SCRIPT.new() as Control
	add_child(aar)
	aar.call("set_veteran_callback", _open_from_aar)

	# 选中单位老兵悬浮卡
	add_child(card)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_theme_font_size_override("font_size", 12)
	card.add_theme_color_override("font_color", Color("#f4efe4"))
	card.add_theme_stylebox_override("normal", _mk_box(Color(0.058, 0.054, 0.048, 0.74), Color(1.0, 1.0, 1.0, 0.14), 6, 10, 5))

	# 纯独立模式右上角轻量唤醒按钮（完整观战模式由 U 面板和 Alt+J 控制）
	if standalone:
		dock_btn = _mk_btn("老兵档案 Alt+J", "打开/关闭独立老兵档案窗口（Alt+K 切换击杀播报过滤）", toggle)
		dock_btn.add_theme_font_size_override("font_size", 11)
		add_child(dock_btn)

	# 可拖动独立老兵档案面板
	add_child(panel)
	panel.visible = false
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var style := _mk_box(Color(0.060, 0.056, 0.050, 0.84), Color(1.0, 1.0, 1.0, 0.17), 8, 12, 10)
	style.shadow_color = Color(0.0, 0.0, 0.0, 0.30)
	style.shadow_size = 14
	style.shadow_offset = Vector2(0.0, 5.0)
	panel.add_theme_stylebox_override("panel", style)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	panel.add_child(col)

	# 可拖动标题栏
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 6)
	bar.mouse_filter = Control.MOUSE_FILTER_STOP
	bar.gui_input.connect(_on_drag_input)
	col.add_child(bar)

	title_lbl.text = "老兵服役档案  ·  by " + MOD_AUTHOR
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.add_theme_font_size_override("font_size", 11)
	title_lbl.add_theme_color_override("font_color", Color(0.933, 0.808, 0.557, 0.96))
	title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(title_lbl)

	aar_btn = _mk_btn("上局战报", "重新打开本局/上局赛后战报", _on_reopen_aar)
	aar_btn.visible = false
	bar.add_child(aar_btn)
	bar.add_child(_mk_btn("×", "关闭老兵档案 (Alt+J)", toggle))

	# 实时兵力统计条
	stat_lbl.bbcode_enabled = true
	stat_lbl.fit_content = true
	stat_lbl.scroll_active = false
	stat_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stat_lbl.add_theme_font_size_override("normal_font_size", 11)
	stat_lbl.add_theme_color_override("default_color", Color(0.84, 0.86, 0.88, 0.92))
	col.add_child(stat_lbl)

	# 4 个标签页
	var trow := HBoxContainer.new()
	trow.add_theme_constant_override("separation", 4)
	col.add_child(trow)
	tab_btns.clear()
	var tab_names := ["王牌名册", "现役老兵", "阵亡纪念墙", "战斗日志"]
	for i in range(tab_names.size()):
		var tb := chip(trow, tab_names[i], choose.bind(i))
		tab_btns.append(tb)

	text_box.bbcode_enabled = true
	text_box.custom_minimum_size = Vector2(430.0, 236.0)
	text_box.add_theme_font_size_override("normal_font_size", 12)
	text_box.add_theme_font_size_override("bold_font_size", 12)
	text_box.meta_clicked.connect(locate)
	col.add_child(text_box)

	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 4)
	col.add_child(row1)
	feed_btn = chip(row1, "播报", cycle_feed)
	stars_btn = chip(row1, "星标", flip_stars)
	chip(row1, "即时战报", _on_live_snapshot)

	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 4)
	col.add_child(row2)
	rate_btn = chip(row2, "经验", cycle_rate)
	boost_btn = chip(row2, "恢复", flip_bonus)
	mode_btn = chip(row2, "督战", cycle_mode)
	mode_btn.tooltip_text = "仅单机本方 AI。铁血档连续撤退会警告、鸣枪、造成伤害。"
	boost_btn.tooltip_text = "仅步兵老兵的压制恢复速率额外提升 5%"
	sync()


func _mk_box(bg: Color, border: Color, r: int, px: int, py: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(1)
	s.set_corner_radius_all(r)
	s.content_margin_left = px
	s.content_margin_right = px
	s.content_margin_top = py
	s.content_margin_bottom = py
	return s


func _mk_btn(caption: String, tip: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = caption
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 11)
	b.add_theme_color_override("font_color", Color(0.92, 0.90, 0.85, 0.95))
	b.add_theme_color_override("font_hover_color", Color(0.98, 0.91, 0.70, 1.0))
	b.add_theme_stylebox_override("normal", _mk_box(Color(0.11, 0.105, 0.095, 0.80), Color(1.0, 1.0, 1.0, 0.14), 4, 8, 3))
	b.add_theme_stylebox_override("hover", _mk_box(Color(0.19, 0.175, 0.145, 0.92), Color(0.933, 0.808, 0.557, 0.55), 4, 8, 3))
	b.add_theme_stylebox_override("pressed", _mk_box(Color(0.24, 0.21, 0.16, 0.96), Color(0.933, 0.808, 0.557, 0.80), 4, 8, 3))
	b.pressed.connect(cb)
	return b


func chip(row: Control, caption: String, cb: Callable) -> Button:
	var b: Button = null
	if hud != null and is_instance_valid(hud as Object) and (hud as Object).has_method("_make_chip_btn"):
		b = hud.call("_make_chip_btn", caption, caption, true, cb) as Button
		b.add_theme_font_size_override("font_size", 11)
	else:
		b = _mk_btn(caption, caption, cb)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(b)
	return b


func _on_drag_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var mb := ev as InputEventMouseButton
		if mb.pressed:
			_dragging = true
			_drag_off = get_global_mouse_position() - panel.position
		else:
			_dragging = false
	elif ev is InputEventMouseMotion and _dragging:
		var vp := get_viewport_rect().size
		var np := get_global_mouse_position() - _drag_off
		np.x = clampf(np.x, 6.0, maxf(6.0, vp.x - panel.size.x - 6.0))
		np.y = clampf(np.y, 6.0, maxf(6.0, vp.y - panel.size.y - 6.0))
		panel.position = np
		_user_pos = np


func _exit_tree() -> void:
	mgr.reset_state()


func _open_from_aar() -> void:
	if aar != null and is_instance_valid(aar):
		aar.call("close_report")
	if not opened:
		toggle()


func _on_reopen_aar() -> void:
	if aar != null and is_instance_valid(aar):
		aar.call("reopen")


func _on_live_snapshot() -> void:
	var g := _cur_game()
	if g == null or aar == null or not is_instance_valid(aar):
		return
	var d := _build_standalone_aar_data(g, "实时战况快照")
	aar.call("show_report", d)


func toggle() -> void:
	opened = not opened
	if opened and hud != null and is_instance_valid(hud as Object) and (hud as Object).has_method("_close_pane_menu"):
		hud.call("_close_pane_menu")
	due = 0
	sync()


func choose(index: int) -> void:
	tab = index
	text_box.scroll_to_line(0)
	due = 0
	sync()


func cycle_rate() -> void:
	mgr.rate = (mgr.rate + 1) % 3
	mgr.seen_xp.clear()
	for entry in mgr.roster.values():
		mgr.seen_xp[int(entry[0].id)] = float(entry[0].xp)
	sync()


func cycle_mode() -> void:
	mgr.discipline.restore()
	mgr.discipline.incidents.clear()
	mgr.discipline.mode = (mgr.discipline.mode + 1) % 3
	sync()


func flip_bonus() -> void:
	mgr.bonus = not mgr.bonus
	if not mgr.bonus:
		mgr.restore({})
	sync()


func flip_stars() -> void:
	stars = not stars
	sync()


func cycle_feed() -> void:
	mgr.feed.mode = (mgr.feed.mode + 1) % 4
	sync()


func sync() -> void:
	panel.visible = opened
	for i in range(tab_btns.size()):
		var tb: Button = tab_btns[i]
		if tb != null and is_instance_valid(tb):
			tb.add_theme_color_override("font_color", Color(0.98, 0.88, 0.56, 1.0) if i == tab else Color(0.84, 0.84, 0.80, 0.90))
	if aar_btn != null and is_instance_valid(aar_btn) and aar != null and is_instance_valid(aar):
		aar_btn.visible = bool(aar.call("has_report"))
	feed_btn.text = "播报 · " + mgr.feed.FILTERS[mgr.feed.mode]
	stars_btn.text = "星标 · " + ("开" if stars else "关")
	rate_btn.text = "经验 %.1f×" % mgr.RATES[mgr.rate]
	boost_btn.text = "老兵 " + ("+5%" if mgr.bonus else "原版")
	mode_btn.text = "督战 " + mgr.discipline.MODES[mgr.discipline.mode]
	for b in [mode_btn, boost_btn, rate_btn]:
		b.disabled = not mgr.offline
	if mgr.native == null or mgr.royale == null:
		rate_btn.disabled = true


func _cur_game() -> Node:
	if hud != null and is_instance_valid(hud as Object):
		var hg: Variant = hud.get("_game")
		if hg is Node and is_instance_valid(hg as Node):
			return hg as Node
	if _solo_game != null and is_instance_valid(_solo_game):
		return _solo_game
	var now := Time.get_ticks_msec()
	if now - _solo_game_at < 1000:
		return null
	_solo_game_at = now
	var tr := get_tree()
	if tr == null or tr.root == null:
		return null
	var queue: Array = [tr.root]
	while not queue.is_empty():
		var n: Node = queue.pop_front()
		if n.get("arena") != null and n.get("cfg") != null:
			_solo_game = n
			return n
		for ch in n.get_children():
			queue.append(ch)
	return null


func _input(event: InputEvent) -> void:
	if _cur_game() == null:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.alt_pressed:
		if event.keycode == KEY_J:
			toggle()
		elif event.keycode == KEY_K:
			cycle_feed()
			if hud != null and is_instance_valid(hud as Object):
				var pv: Variant = hud.get("_pane_vis")
				if pv is Dictionary:
					(pv as Dictionary)["feed"] = true
				if (hud as Object).has_method("_apply_pane_vis"):
					hud.call("_apply_pane_vis")
		else:
			return
		get_viewport().set_input_as_handled()


func locate(key: Variant) -> void:
	var item: Array = mgr.roster.get(int(key), [])
	if item.is_empty() or not mgr.is_unit_fog_visible(item[1], item[2]):
		return
	if hud != null and is_instance_valid(hud as Object) and (hud as Object).has_method("_jump_to_unit"):
		hud.call("_jump_to_unit", item[1])
		return
	# 纯独立模式直接平移原版 RTS 相机聚焦目标
	var g := _cur_game()
	var target: Variant = item[1]
	if g != null and target is Node3D and is_instance_valid(target as Node3D):
		var cam_ctl: Variant = g.get("camera")
		var pos := (target as Node3D).global_position
		if cam_ctl != null and is_instance_valid(cam_ctl as Object):
			if (cam_ctl as Object).has_method("focus_on"):
				(cam_ctl as Object).call("focus_on", pos)
				return
			if (cam_ctl as Object).get("target") is Vector3:
				(cam_ctl as Object).set("target", pos)


func dossier() -> void:
	var m_disp := String(mgr.map_info.get("display", ""))
	title_lbl.text = (("老兵服役档案 · %s  ·  by " % m_disp) if m_disp != "" else "老兵服役档案  ·  by ") + MOD_AUTHOR

	var st := mgr.match_stats()
	stat_lbl.text = "[color=#a6b6c4]击倒[/color] [b]%d[/b]  ·  [color=#a6b6c4]毁车[/color] [b]%d[/b]  ·  [color=#a6b6c4]救护[/color] [b]%d[/b]  ·  [color=#eece8e]老兵 %d[/color]  ·  [color=#f2c96b]王牌 %d[/color]  ·  [color=#e88a7a]阵亡 %d[/color]" % [
		int(st.get("downs", 0)), int(st.get("hulls", 0)), int(st.get("revives", 0)),
		int(st.get("vets", 0)), int(st.get("aces", 0)), int(st.get("fallen", 0))
	]

	var lines := PackedStringArray()
	if not mgr.offline:
		lines.append("[color=#8fa3b4]等待单机战局的服役档案（联机模式自动停用）。[/color]")
	elif tab == 2:
		var mvals: Array = mgr.memorial.values()
		for i in range(mvals.size() - 1, -1, -1):
			lines.append("[color=#e8907e]✦[/color]  " + str(mvals[i]).replace("[", "［"))
	elif tab == 3:
		for h in mgr.history:
			var ha := h as Array
			var col := "eece8e" if bool(ha[3]) else "cbd4dc"
			lines.append("[color=#6e7f8d]%s[/color][color=#%s]%s[/color]" % [str(ha[0]), col, str(ha[1]).replace("[", "［")])
	else:
		var cand: Array = []
		for id in mgr.marks:
			var item: Array = mgr.roster.get(id, [])
			if item.is_empty():
				continue
			var r: Variant = item[0]
			if not mgr.is_unit_fog_visible(item[1], item[2]):
				continue
			if tab == 0 and not mgr.ace(r):
				continue
			var sc := int(r.downs) + int(r.hulls) * 4 + int(r.revives) * 2 + int(r.grade) * 2
			cand.append([id, r, sc])
		cand.sort_custom(func(a, b): return int(a[2]) > int(b[2]))
		for row in cand:
			var id_i: int = row[0]
			var r: Variant = row[1]
			var tm := int(r.team)
			var th := "59a8ff" if tm == 0 else ("e86452" if tm == 1 else "3dd161")
			var star := "[color=#eece8e]★[/color] " if mgr.ace(r) else ""
			lines.append("[url=%d][color=#86d8ce][定位][/color][/url] %s[color=#%s]%s[/color] %s  ·  %d倒 %d车 %d救" % [
				id_i, star, th, mgr.rank_zh(r), mgr.display_label(r).replace("[", "［"),
				int(r.downs), int(r.hulls), int(r.revives)
			])
	if lines.is_empty():
		lines.append("[color=#7e93a4]暂无符合条件的记录[/color]")
	var body := "\n".join(lines)
	if text_box.text != body:
		var scroll := text_box.get_v_scroll_bar().value
		text_box.text = body
		text_box.get_v_scroll_bar().set_deferred("value", scroll)


func _build_standalone_aar_data(g: Node, reason_override: String = "") -> Dictionary:
	var n_t := 2
	var cfg: Variant = g.get("cfg")
	if cfg != null and is_instance_valid(cfg as Object):
		var tv: Variant = (cfg as Object).get("teams")
		if (tv is int or tv is float) and int(tv) >= 3:
			n_t = mini(int(tv), 3)
	var win_tm := 0
	var wv: Variant = g.get("winner")
	if (wv is int or wv is float) and int(wv) >= 0 and int(wv) < n_t:
		win_tm = int(wv)
	var wr := reason_override
	if wr == "":
		var wrv: Variant = g.get("win_reason")
		if wrv is String:
			wr = String(wrv).strip_edges()
	var tickets: Array = []
	var sup: Variant = g.get("supply")
	if sup != null and is_instance_valid(sup as Object):
		var cq: Variant = (sup as Object).get("rts_conquest")
		if cq != null and is_instance_valid(cq as Object):
			var tkv: Variant = (cq as Object).get("tickets")
			if tkv is Array or tkv is PackedFloat32Array:
				for i in range(mini(tkv.size(), n_t)):
					tickets.append(int(round(float(tkv[i]))))
	var dur_s := maxi(1, (Time.get_ticks_msec() - _solo_match_t0) / 1000) if _solo_match_t0 > 0 else 1
	return {
		"game": g,
		"vet_mgr": mgr,
		"n_teams": n_t,
		"win_team": win_tm,
		"duration_s": dur_s,
		"win_reason": wr,
		"tickets": tickets,
		"alive_counts": [],
		"lost_men": [],
		"lost_hulls": [],
		"team_labels": ["蓝方", "红方", "叛军"],
		"team_hexes": ["59a8ff", "e86452", "3dd161"],
		"fallback_entries": [],
	}


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	var pm: Variant = hud.get("_perf_mon") if (hud != null and is_instance_valid(hud as Object)) else null
	var st_gap := int(pm.call("stars_gap_ms")) if pm != null else 33
	var kf_gap := int(pm.call("killfeed_gap_ms")) if pm != null else 150
	var showing := stars and mgr.offline and not mgr.marks.is_empty() and is_visible_in_tree()
	if showing and (not drawn or now >= draw_due):
		draw_due = now + st_gap
		drawn = true
		queue_redraw()
	elif not showing and drawn:
		drawn = false
		queue_redraw()
	if now < due:
		return
	due = now + kf_gap
	var g := _cur_game()
	var ch: Variant = hud.call("_chain") if (hud != null and is_instance_valid(hud as Object) and (hud as Object).has_method("_chain")) else null
	if g != null:
		mgr.refresh(g, ch)
	if last_epoch != mgr.epoch:
		last_epoch = mgr.epoch
		_solo_match_t0 = now
		_solo_aar_shown = false
		if aar != null and is_instance_valid(aar):
			aar.call("reset_match")
		if hud != null and is_instance_valid(hud as Object) and (hud as Object).has_method("_apply_pane_vis"):
			hud.call("_apply_pane_vis")
		sync()

	# 纯独立模式局末自动弹出优化版赛后战报
	if standalone and g != null and not _solo_aar_shown and bool(g.get("match_over")):
		_solo_aar_shown = true
		if aar != null and is_instance_valid(aar):
			aar.call("show_report", _build_standalone_aar_data(g))
			sync()

	var frame := get_viewport_rect().size
	if dock_btn != null and is_instance_valid(dock_btn):
		dock_btn.visible = mgr.offline
		dock_btn.position = Vector2(maxf(8.0, frame.x - dock_btn.size.x - 14.0), 12.0)

	if opened:
		if _user_pos.x >= 0.0 and _user_pos.y >= 0.0:
			panel.position = Vector2(
				clampf(_user_pos.x, 6.0, maxf(6.0, frame.x - panel.size.x - 6.0)),
				clampf(_user_pos.y, 6.0, maxf(6.0, frame.y - panel.size.y - 6.0))
			)
		else:
			panel.position = Vector2(maxf(4.0, (frame.x - panel.size.x) * 0.5), maxf(4.0, (frame.y - panel.size.y) * 0.5))
		dossier()

	var kf0 := Time.get_ticks_usec()
	var mini_anchor: Control = null
	var feed_on := true
	if hud != null and is_instance_valid(hud as Object):
		var mw: Variant = hud.get("_mini_wrap")
		if mw is Control:
			mini_anchor = mw as Control
		var pv: Variant = hud.get("_pane_vis")
		if pv is Dictionary:
			feed_on = bool((pv as Dictionary).get("feed", true))
		if not bool(hud.get("_shown")):
			feed_on = false
	mgr.feed.render(frame, mini_anchor, mgr.offline and feed_on)
	if pm != null:
		pm.call("end", "killfeed", kf0)

	card.visible = false
	var u: Variant = hud.get("_sel") if (hud != null and is_instance_valid(hud as Object)) else null
	var dock := Rect2()
	var command: Variant = g.get("command") if (g != null and is_instance_valid(g)) else null
	var dossier_ui: Variant = command.get("_dossier") if is_instance_valid(command) else null
	var native_card: Variant = dossier_ui.get("_card") if is_instance_valid(dossier_ui) else null
	if native_card is Control and native_card.is_visible_in_tree():
		u = dossier_ui.get("_one")
		dock = native_card.get_global_rect()
	if mgr.offline and stars and mgr.is_unit_fog_visible(u):
		var r: Variant = u.get("record")
		if r != null:
			var deed_line := ""
			var dv: Variant = r.get("deeds")
			if dv is Array and not dv.is_empty():
				var ld: Variant = dv.back()
				if ld is Array and ld.size() >= 2:
					deed_line = "\n事迹：%s" % mgr.deed_zh(str(ld[1]))
			card.text = "%s %s  ·  经验 %.1f\n击倒 %d    击毁 %d    救护 %d    俘获 %d%s" % [
				mgr.rank_zh(r), mgr.display_label(r), float(r.xp),
				int(r.downs), int(r.hulls), int(r.revives), int(r.captures), deed_line
			]
			card.position = Vector2(14.0, frame.y - 176.0)
			if dock.has_area():
				card.position = Vector2(clampf(dock.position.x, 4.0, maxf(4.0, frame.x - 340.0)), maxf(5.0, dock.position.y - (74.0 if deed_line != "" else 56.0)))
			card.visible = true


func _ensure_ins() -> void:
	if _ins_tried:
		return
	_ins_tried = true
	if ResourceLoader.exists("res://scripts/ui/rank_insignia.gd"):
		_rank_ins_cls = load("res://scripts/ui/rank_insignia.gd") as Script


func _draw() -> void:
	if not stars or not mgr.offline or not is_visible_in_tree():
		return
	var st_t0 := Time.get_ticks_usec()
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	_ensure_ins()
	var font := ThemeDB.fallback_font
	var shown := {}
	var area := get_viewport_rect().grow(-10)
	for id in mgr.marks:
		var it: Array = mgr.roster[id]
		var u: Variant = it[1]
		if not is_instance_valid(u) or shown.has(u) or not mgr.is_unit_fog_visible(u, it[2]) or bool(u.get("dead")):
			continue
		var pos: Vector3 = u.global_position + Vector3.UP * (3.2 if it[2] else 2.25)
		if cam.is_position_behind(pos):
			continue
		var xy := cam.unproject_position(pos)
		if not area.has_point(xy):
			continue
		shown[u] = true
		var r: Variant = it[0]
		var gr := clampi(int(r.grade), 1, 4)
		var fac := int(r.faction)
		var is_air := int(r.trade) == 2
		var r_tm := int(r.team)
		var tint := Color("#eece8e")
		if r_tm != mgr.home:
			tint = Color("#5ee382") if r_tm == 2 else Color("#ff9389")
		var is_ace := bool(mgr.ace(r))
		var name_txt := String(mgr.title(r)) if is_ace else ""
		if _rank_ins_cls != null:
			var ins_h := 13.0 if is_ace else 11.0
			var iw := float(_rank_ins_cls.call("width", gr, fac, ins_h, is_air))
			if name_txt != "":
				var tw := font.get_string_size(name_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
				var pw := iw + 6.0 + tw + 13.0
				var pr := Rect2(xy.x - pw * 0.5, xy.y - 11.0, pw, 18.0)
				draw_rect(pr, Color(0.055, 0.052, 0.047, 0.74))
				draw_rect(pr, Color(1.0, 1.0, 1.0, 0.12), false, 1.0)
				draw_rect(Rect2(pr.position.x, pr.position.y + 2.0, 2.0, pr.size.y - 4.0), tint)
				_rank_ins_cls.call("draw", self, Vector2(pr.position.x + 6.5 + iw * 0.5, pr.position.y + 9.0), gr, fac, ins_h, 1.0, is_air)
				draw_string(font, Vector2(pr.position.x + 6.5 + iw + 5.0, pr.position.y + 13.0), name_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.955, 0.958, 0.955, 0.96))
			else:
				_rank_ins_cls.call("draw", self, xy, gr, fac, ins_h, 0.95, is_air)
		else:
			var label := "★".repeat(gr)
			if name_txt != "":
				label += " " + name_txt
			draw_string_outline(font, xy - Vector2(80, 0), label, HORIZONTAL_ALIGNMENT_CENTER, 160, 12, 3, Color.BLACK)
			draw_string(font, xy - Vector2(80, 0), label, HORIZONTAL_ALIGNMENT_CENTER, 160, 12, tint)
	var pm_d: Variant = hud.get("_perf_mon") if (hud != null and is_instance_valid(hud as Object)) else null
	if pm_d != null:
		pm_d.call("end", "stars", st_t0)
