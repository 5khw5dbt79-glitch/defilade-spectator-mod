extends Control
## Defilade 正式版 v0.1.250 独立赛后战报模块（AAR Summary）
## 作者：RyanGevin
## 职责：
##   1. 整合战区称号、胜负/票数/战损总览、全场 MVP、2/3 阵营全量精锐榜（含载具乘员与阵亡英雄）
##   2. 汇总本局诞生的地区王牌名单与最高军衔阵亡英雄纪念墙
##   3. 自动归档完整中文纯文本战报至 Spectator/asset_dump/battle_reports.txt，并支持随时重开回看
##   4. 无 spectator_hud 硬依赖，可在完整观战模式与纯老兵档案独立模式下直接运行

const MOD_AUTHOR := "RyanGevin"
const MAP_INTEL = preload("res://Defilade-spectator/map_intel.gd")

const QUOTES := [
	"战火停歇之后，铭记每一个在阵地上倒下的名字。",
	"胜负属于战报，活着回去才属于士兵。",
	"每一寸守住的断墙，都曾有人拿命顶住。",
	"硝烟终会散去，但老兵的呼号会留在战区里。",
	"指挥官划下箭头，士兵用脚步填满每一米。",
	"没有理所当然的胜利，只有撑到最后一刻的防线。",
]

const TEAM_HEX := ["59a8ff", "e86452", "3dd161"]
const TEAM_ZH := ["蓝方", "红方", "叛军"]

var _panel: PanelContainer = null
var _drag_bar: HBoxContainer = null
var _head_lbl: RichTextLabel = null
var _mvp_lbl: RichTextLabel = null
var _cols: Array = []          # [RichTextLabel, ...] 最多 3 队
var _honors_lbl: RichTextLabel = null
var _foot_lbl: RichTextLabel = null
var _save_btn: Button = null
var _vet_btn: Button = null

var _vet_cb: Callable = Callable()
var _last_plain := ""
var _has_report := false
var _saved_once := false
var _dragging := false
var _drag_off := Vector2.ZERO
var _user_pos := Vector2(-1.0, -1.0)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_ui()


func set_veteran_callback(cb: Callable) -> void:
	_vet_cb = cb
	if _vet_btn != null and is_instance_valid(_vet_btn):
		_vet_btn.visible = _vet_cb.is_valid()


func _make_style(bg: Color, border: Color, radius: int, pad_x: int, pad_y: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(1)
	s.set_corner_radius_all(radius)
	s.content_margin_left = pad_x
	s.content_margin_right = pad_x
	s.content_margin_top = pad_y
	s.content_margin_bottom = pad_y
	return s


func _make_btn(caption: String, tip: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = caption
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 11)
	b.add_theme_color_override("font_color", Color(0.92, 0.90, 0.84, 0.96))
	b.add_theme_color_override("font_hover_color", Color(0.98, 0.92, 0.72, 1.0))
	b.add_theme_stylebox_override("normal", _make_style(Color(0.12, 0.115, 0.105, 0.78), Color(1.0, 1.0, 1.0, 0.16), 4, 8, 3))
	b.add_theme_stylebox_override("hover", _make_style(Color(0.20, 0.185, 0.155, 0.90), Color(0.933, 0.808, 0.557, 0.55), 4, 8, 3))
	b.add_theme_stylebox_override("pressed", _make_style(Color(0.24, 0.21, 0.16, 0.95), Color(0.933, 0.808, 0.557, 0.80), 4, 8, 3))
	b.pressed.connect(cb)
	return b


func _make_rtl(fs: int, fit: bool = true) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = fit
	r.scroll_active = not fit
	r.selection_enabled = false
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.add_theme_font_size_override("normal_font_size", fs)
	r.add_theme_font_size_override("bold_font_size", fs)
	r.add_theme_color_override("default_color", Color(0.92, 0.91, 0.88, 0.95))
	return r


func _make_sep() -> ColorRect:
	var sep := ColorRect.new()
	sep.custom_minimum_size = Vector2(0.0, 1.0)
	sep.color = Color(1.0, 1.0, 1.0, 0.11)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return sep


func _build_ui() -> void:
	_panel = PanelContainer.new()
	_panel.visible = false
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var st := _make_style(Color(0.062, 0.058, 0.052, 0.88), Color(1.0, 1.0, 1.0, 0.18), 8, 16, 12)
	st.shadow_color = Color(0.0, 0.0, 0.0, 0.38)
	st.shadow_size = 18
	st.shadow_offset = Vector2(0.0, 6.0)
	_panel.add_theme_stylebox_override("panel", st)
	add_child(_panel)

	var root_col := VBoxContainer.new()
	root_col.add_theme_constant_override("separation", 8)
	root_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(root_col)

	# 顶部拖拽栏
	_drag_bar = HBoxContainer.new()
	_drag_bar.add_theme_constant_override("separation", 6)
	_drag_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	_drag_bar.gui_input.connect(_on_drag_input)
	root_col.add_child(_drag_bar)

	var bar_lbl := Label.new()
	bar_lbl.text = "战局结算战报  ·  AFTER-ACTION REPORT  ·  by " + MOD_AUTHOR
	bar_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar_lbl.add_theme_font_size_override("font_size", 10)
	bar_lbl.add_theme_color_override("font_color", Color(0.933, 0.808, 0.557, 0.92))
	bar_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_drag_bar.add_child(bar_lbl)

	_vet_btn = _make_btn("老兵档案 Alt+J", "打开独立老兵服役档案窗口", _on_open_vet)
	_vet_btn.visible = _vet_cb.is_valid()
	_drag_bar.add_child(_vet_btn)
	_save_btn = _make_btn("存档战报", "将本局完整战报写入 Spectator/asset_dump/battle_reports.txt", _on_save_clicked)
	_drag_bar.add_child(_save_btn)
	_drag_bar.add_child(_make_btn("×", "关闭赛后战报 (Space / Esc)", close_report))

	root_col.add_child(_make_sep())

	_head_lbl = _make_rtl(12, true)
	root_col.add_child(_head_lbl)

	# MVP 专属高亮卡
	var mvp_box := PanelContainer.new()
	mvp_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mst := _make_style(Color(0.115, 0.100, 0.072, 0.72), Color(0.933, 0.808, 0.557, 0.40), 6, 12, 7)
	mst.border_width_left = 3
	mvp_box.add_theme_stylebox_override("panel", mst)
	root_col.add_child(mvp_box)
	_mvp_lbl = _make_rtl(11, true)
	mvp_box.add_child(_mvp_lbl)

	# 分阵营精锐榜（最多 3 队）
	var trow := HBoxContainer.new()
	trow.add_theme_constant_override("separation", 14)
	trow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_col.add_child(trow)
	_cols.clear()
	for i in range(3):
		var col_box := PanelContainer.new()
		col_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var cst := _make_style(Color(0.085, 0.080, 0.072, 0.58), Color(1.0, 1.0, 1.0, 0.10), 6, 10, 8)
		cst.border_width_left = 2
		cst.border_color = Color("#" + TEAM_HEX[i])
		col_box.add_theme_stylebox_override("panel", cst)
		trow.add_child(col_box)
		var rtl := _make_rtl(10, true)
		rtl.custom_minimum_size = Vector2(235.0, 0.0)
		col_box.add_child(rtl)
		_cols.append([col_box, rtl])

	root_col.add_child(_make_sep())

	_honors_lbl = _make_rtl(10, true)
	root_col.add_child(_honors_lbl)

	_foot_lbl = _make_rtl(10, true)
	root_col.add_child(_foot_lbl)


func _on_drag_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var mb := ev as InputEventMouseButton
		if mb.pressed:
			_dragging = true
			_drag_off = get_global_mouse_position() - _panel.position
		else:
			_dragging = false
	elif ev is InputEventMouseMotion and _dragging:
		var vp := get_viewport_rect().size
		var np := get_global_mouse_position() - _drag_off
		np.x = clampf(np.x, 8.0, maxf(8.0, vp.x - _panel.size.x - 8.0))
		np.y = clampf(np.y, 8.0, maxf(8.0, vp.y - _panel.size.y - 8.0))
		_panel.position = np
		_user_pos = np


func _on_open_vet() -> void:
	if _vet_cb.is_valid():
		_vet_cb.call()


func _on_save_clicked() -> void:
	if _last_plain == "":
		return
	var ok := _write_archive(_last_plain)
	if _save_btn != null and is_instance_valid(_save_btn):
		_save_btn.text = "已归档 ✓" if ok else "写入失败"


func is_open() -> bool:
	return _panel != null and is_instance_valid(_panel) and _panel.visible


func has_report() -> bool:
	return _has_report


func close_report() -> void:
	if _panel != null and is_instance_valid(_panel):
		_panel.visible = false


func reopen() -> bool:
	if not _has_report or _panel == null or not is_instance_valid(_panel):
		return false
	_panel.visible = true
	_recenter()
	return true


func reset_match() -> void:
	close_report()
	_saved_once = false


func _input(ev: InputEvent) -> void:
	if not is_open():
		return
	if ev is InputEventKey:
		var ke := ev as InputEventKey
		if ke.pressed and not ke.echo and (ke.keycode == KEY_SPACE or ke.keycode == KEY_ESCAPE):
			close_report()
			get_viewport().set_input_as_handled()


func _recenter() -> void:
	if _panel == null or not is_instance_valid(_panel):
		return
	_panel.reset_size()
	var vp := get_viewport_rect().size
	if _user_pos.x >= 0.0 and _user_pos.y >= 0.0:
		_panel.position = Vector2(
			clampf(_user_pos.x, 8.0, maxf(8.0, vp.x - _panel.size.x - 8.0)),
			clampf(_user_pos.y, 8.0, maxf(8.0, vp.y - _panel.size.y - 8.0))
		)
	else:
		var sw := maxf(_panel.size.x, _panel.get_combined_minimum_size().x)
		var sh := maxf(_panel.size.y, _panel.get_combined_minimum_size().y)
		_panel.position = Vector2(maxf((vp.x - sw) * 0.5, 8.0), maxf((vp.y - sh) * 0.5, 8.0))


func _team_name(tm: int, labels: Array) -> String:
	if tm >= 0 and tm < labels.size() and String(labels[tm]) != "":
		return String(labels[tm])
	return TEAM_ZH[clampi(tm, 0, TEAM_ZH.size() - 1)]


func _team_hex(tm: int, hexes: Array) -> String:
	if tm >= 0 and tm < hexes.size() and String(hexes[tm]) != "":
		return String(hexes[tm])
	return TEAM_HEX[clampi(tm, 0, TEAM_HEX.size() - 1)]


## 生成并展示赛后战报
## data 键：
##   game, vet_mgr, n_teams, win_team, duration_s, win_reason,
##   tickets(Array), alive_counts(Array), lost_men(Array), lost_hulls(Array),
##   team_labels(Array), team_hexes(Array), fallback_entries(Array)
func show_report(data: Dictionary) -> void:
	if _panel == null or not is_instance_valid(_panel):
		return
	var g: Variant = data.get("game", null)
	var vm: Variant = data.get("vet_mgr", null)
	var n_t := clampi(int(data.get("n_teams", 2)), 2, 3)
	var win_tm := clampi(int(data.get("win_team", 0)), 0, n_t - 1)
	var dur := maxi(1, int(data.get("duration_s", 1)))
	var mins := dur / 60
	var secs := dur % 60
	var reason := String(data.get("win_reason", "")).strip_edges()
	var labels: Array = data.get("team_labels", [])
	var hexes: Array = data.get("team_hexes", [])
	var tickets: Array = data.get("tickets", [])
	var alive_c: Array = data.get("alive_counts", [])
	var lost_men: Array = data.get("lost_men", [])
	var lost_hulls: Array = data.get("lost_hulls", [])

	var mi: Dictionary = {}
	if vm != null and is_instance_valid(vm as Object):
		var vmi: Variant = (vm as Object).get("map_info")
		if vmi is Dictionary and not (vmi as Dictionary).is_empty():
			mi = vmi as Dictionary
	if mi.is_empty():
		mi = MAP_INTEL.detect(g as Node)
	var map_disp := String(mi.get("display", "未知战区 ·「前沿阵地」"))
	var map_tag := String(mi.get("tag", ""))

	# 1. 合并全量战绩（优先 VeteranBook.aar_recs，涵括阵亡英雄与载具乘员）
	var entries: Array = []
	var stats: Dictionary = {}
	if vm != null and is_instance_valid(vm as Object) and (vm as Object).has_method("collect_aar_entries"):
		entries = (vm as Object).call("collect_aar_entries")
		stats = (vm as Object).call("match_stats")
	if entries.is_empty():
		var fb: Variant = data.get("fallback_entries", [])
		if fb is Array:
			entries = fb as Array

	# 统计每方总击倒/毁车/幸存/老兵/王牌
	var by_tm: Dictionary = {}
	for ti in range(n_t):
		by_tm[ti] = []
	var downs_sum: Array = []
	var hulls_sum: Array = []
	var aces_list: Array = []
	for ti in range(n_t):
		downs_sum.append(0)
		hulls_sum.append(0)
	for ev in entries:
		if not (ev is Dictionary):
			continue
		var d := ev as Dictionary
		var tm := int(d.get("team", -1))
		if tm < 0 or tm >= n_t:
			continue
		(by_tm[tm] as Array).append(d)
		downs_sum[tm] = int(downs_sum[tm]) + int(d.get("downs", 0))
		hulls_sum[tm] = int(hulls_sum[tm]) + int(d.get("hulls", 0))
		if bool(d.get("is_ace", false)):
			aces_list.append(d)

	for ti in range(n_t):
		(by_tm[ti] as Array).sort_custom(func(a, b): return int(a.get("score", 0)) > int(b.get("score", 0)))
	aces_list.sort_custom(func(a, b): return int(a.get("score", 0)) > int(b.get("score", 0)))

	# 2. 顶部战区与胜负总览
	var win_col := _team_hex(win_tm, hexes)
	var win_name := _team_name(win_tm, labels)
	var tk_parts := PackedStringArray()
	var sv_parts := PackedStringArray()
	var kd_parts := PackedStringArray()
	var hl_parts := PackedStringArray()
	for ti in range(n_t):
		var hc := _team_hex(ti, hexes)
		if ti < tickets.size():
			tk_parts.append("[color=#%s]%d[/color]" % [hc, int(tickets[ti])])
		var sv_v := int(alive_c[ti]) if ti < alive_c.size() else 0
		if sv_v == 0 and stats.has("by_team") and (stats["by_team"] as Dictionary).has(ti):
			sv_v = int(((stats["by_team"] as Dictionary)[ti] as Dictionary).get("alive", 0))
		sv_parts.append("[color=#%s]%d[/color]" % [hc, sv_v])
		kd_parts.append("[color=#%s]%d[/color]" % [hc, int(downs_sum[ti])])
		var hl_v := int(hulls_sum[ti])
		if hl_v == 0 and ti < lost_hulls.size():
			hl_v = int(lost_hulls[ti])
		hl_parts.append("[color=#%s]%d[/color]" % [hc, hl_v])

	var meta_parts := PackedStringArray()
	meta_parts.append("时长 %02d:%02d" % [mins, secs])
	if reason != "":
		meta_parts.append(reason)
	if not tk_parts.is_empty():
		meta_parts.append("终局胜利点 " + " : ".join(tk_parts))
	meta_parts.append("击倒 " + " : ".join(kd_parts))
	meta_parts.append("摧毁载具 " + " : ".join(hl_parts))
	meta_parts.append("幸存 " + " : ".join(sv_parts))
	if not stats.is_empty():
		meta_parts.append("现役老兵 %d · 王牌 %d · 阵亡英雄 %d" % [
			int(stats.get("vets", 0)), int(stats.get("aces", 0)), int(stats.get("fallen", 0))
		])

	_head_lbl.text = "[center][color=#eece8e][b]%s[/b][/color]  [color=#8fa3b4][%s][/color]\n[b][font_size=16]战局结束 · [color=#%s]%s 获胜[/color][/font_size][/b]\n[color=#a8b8c4]%s[/color][/center]" % [
		map_disp, map_tag, win_col, win_name, "   ·   ".join(meta_parts)
	]

	# 3. 全场 MVP（综合评分最高者，含阵亡追授）
	var mvp: Dictionary = {}
	for ev in entries:
		if not (ev is Dictionary):
			continue
		var d := ev as Dictionary
		if int(d.get("score", 0)) <= 0:
			continue
		if mvp.is_empty() or int(d.get("score", 0)) > int(mvp.get("score", 0)):
			mvp = d
	if not mvp.is_empty():
		var mtm := int(mvp.get("team", 0))
		var mhex := _team_hex(mtm, hexes)
		var mside := _team_name(mtm, labels)
		var status_s := "[color=#62d286]幸存[/color]" if bool(mvp.get("alive", true)) else "[color=#e87868]阵亡追授 ✝[/color]"
		var deed_s := String(mvp.get("deed", ""))
		var deed_line := ("\n[color=#b8b0a0]高光事迹：%s[/color]" % deed_s.replace("[", "［")) if deed_s != "" else ""
		_mvp_lbl.text = "[color=#eece8e][b]★ 全场 MVP[/b][/color]   [color=#%s][b]%s[/b][/color]  %s [b]%s[/b]  %s\n[color=#d8d2c6]击倒 [b]%d[/b]   ·   摧毁载具 [b]%d[/b]   ·   救护 [b]%d[/b]   ·   俘获 [b]%d[/b][/color]%s" % [
			mhex, mside, String(mvp.get("rank", "列兵")), String(mvp.get("label", "")).replace("[", "［"),
			status_s, int(mvp.get("downs", 0)), int(mvp.get("hulls", 0)),
			int(mvp.get("revives", 0)), int(mvp.get("captures", 0)), deed_line
		]
	else:
		_mvp_lbl.text = "[color=#eece8e][b]★ 全场 MVP[/b][/color]   [color=#8fa3b4]本局暂无有效战斗记录[/color]"

	# 4. 分阵营精锐榜 TOP 6
	for ti in range(3):
		var pair: Array = _cols[ti]
		var box: PanelContainer = pair[0]
		var rtl: RichTextLabel = pair[1]
		if ti >= n_t:
			box.visible = false
			continue
		box.visible = true
		var hc := _team_hex(ti, hexes)
		var tnm := _team_name(ti, labels)
		var arr: Array = by_tm.get(ti, [])
		var lm_s := ""
		if ti < lost_men.size() and int(lost_men[ti]) > 0:
			lm_s = "  [color=#7e93a4]损%d兵[/color]" % int(lost_men[ti])
		var lines := PackedStringArray()
		lines.append("[color=#%s][b]%s 精锐 TOP 6[/b][/color]%s" % [hc, tnm, lm_s])
		lines.append("[color=#6e7f8d]    倒  车  救  姓名 / 军衔[/color]")
		var cnt := mini(arr.size(), 6)
		for idx in range(cnt):
			var r: Dictionary = arr[idx]
			var dead_mark := " [color=#d46a5e]✝[/color]" if not bool(r.get("alive", true)) else ""
			var ace_star := "[color=#eece8e]★[/color]" if bool(r.get("is_ace", false)) else ""
			lines.append("[color=#7e93a4]%d.[/color] [b]%2d[/b]  %2d  %2d  %s[color=#%s]%s[/color] [color=#8896a2]%s[/color]%s" % [
				idx + 1, int(r.get("downs", 0)), int(r.get("hulls", 0)), int(r.get("revives", 0)),
				ace_star, hc, String(r.get("label", "")).replace("[", "［").left(14),
				String(r.get("rank", "")), dead_mark
			])
		if cnt == 0:
			lines.append("[color=#5b6b7a]暂无战斗数据[/color]")
		rtl.text = "\n".join(lines)

	# 5. 本局王牌榜 & 阵亡英雄纪念区
	var h_lines := PackedStringArray()
	if not aces_list.is_empty():
		var tags := PackedStringArray()
		for i in range(mini(aces_list.size(), 8)):
			var a: Dictionary = aces_list[i]
			var ah := _team_hex(int(a.get("team", 0)), hexes)
			tags.append("[color=#%s]%s[/color]" % [ah, String(a.get("label", "")).replace("[", "［")])
		h_lines.append("[color=#eece8e][b]本局王牌[/b][/color]  " + "  ·  ".join(tags))
	var fallen_lines: Array = []
	if vm != null and is_instance_valid(vm as Object):
		var mem: Variant = (vm as Object).get("memorial")
		if mem is Dictionary and not (mem as Dictionary).is_empty():
			for ml in (mem as Dictionary).values():
				fallen_lines.append(String(ml))
	if not fallen_lines.is_empty():
		h_lines.append("[color=#e8907e][b]阵亡英雄纪念[/b][/color]")
		var fcnt := mini(fallen_lines.size(), 4)
		for fi in range(fcnt):
			var fl := String(fallen_lines[fallen_lines.size() - 1 - fi]).replace("\n    ", "  |  ").replace("[", "［")
			h_lines.append("  [color=#b8b0a6]✦ %s[/color]" % fl)
	if h_lines.is_empty():
		h_lines.append("[color=#6e7f8d]本局未产生王牌或阵亡老兵档案。[/color]")
	_honors_lbl.text = "\n".join(h_lines)

	var q := String(QUOTES[randi() % QUOTES.size()])
	_foot_lbl.text = "[center][color=#9ab0c0]「%s」[/color]\n[color=#5e6f7c]可拖动顶栏移动  ·  已自动归档至 asset_dump/battle_reports.txt  ·  Space / Esc 关闭[/color][/center]" % q

	_panel.custom_minimum_size = Vector2(780.0 if n_t >= 3 else 600.0, 0.0)
	_last_plain = _build_plain_report(map_disp, map_tag, win_name, mins, secs, reason, by_tm, n_t, labels, mvp, fallen_lines)
	_has_report = true
	if not _saved_once:
		_saved_once = true
		_write_archive(_last_plain)
	if _save_btn != null and is_instance_valid(_save_btn):
		_save_btn.text = "存档战报"
	_panel.visible = true
	_recenter()


func _build_plain_report(map_disp: String, map_tag: String, win_name: String, mins: int, secs: int,
		reason: String, by_tm: Dictionary, n_t: int, labels: Array, mvp: Dictionary, fallen_lines: Array) -> String:
	var dt := Time.get_datetime_string_from_system(false, true)
	var out := PackedStringArray()
	out.append("============================================================")
	out.append("[%s] %s (%s)" % [dt, map_disp, map_tag])
	out.append("结果：%s 获胜 | 时长：%02d:%02d%s" % [win_name, mins, secs, (" | " + reason) if reason != "" else ""])
	if not mvp.is_empty():
		out.append("全场 MVP：[%s] %s %s (击倒:%d 毁车:%d 救护:%d 俘获:%d %s)" % [
			_team_name(int(mvp.get("team", 0)), labels),
			String(mvp.get("rank", "")), String(mvp.get("label", "")),
			int(mvp.get("downs", 0)), int(mvp.get("hulls", 0)),
			int(mvp.get("revives", 0)), int(mvp.get("captures", 0)),
			"幸存" if bool(mvp.get("alive", true)) else "阵亡追授"
		])
	for ti in range(n_t):
		out.append("-- %s 精锐 TOP 6 --" % _team_name(ti, labels))
		var arr: Array = by_tm.get(ti, [])
		for i in range(mini(arr.size(), 6)):
			var r: Dictionary = arr[i]
			out.append("  %d. %s %s  击倒:%d 毁车:%d 救护:%d%s" % [
				i + 1, String(r.get("rank", "")), String(r.get("label", "")),
				int(r.get("downs", 0)), int(r.get("hulls", 0)), int(r.get("revives", 0)),
				" [阵亡]" if not bool(r.get("alive", true)) else ""
			])
	if not fallen_lines.is_empty():
		out.append("-- 阵亡英雄纪念 --")
		for fl in fallen_lines:
			out.append("  * " + String(fl).replace("\n    ", " | "))
	return "\n".join(out)


func _write_archive(txt: String) -> bool:
	var dir := OS.get_executable_path().get_base_dir().path_join("asset_dump")
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var path := dir.path_join("battle_reports.txt")
	var f := FileAccess.open(path, FileAccess.READ_WRITE if FileAccess.file_exists(path) else FileAccess.WRITE)
	if f == null:
		return false
	f.seek_end()
	f.store_line(txt)
	f.store_line("")
	f.close()
	return true
