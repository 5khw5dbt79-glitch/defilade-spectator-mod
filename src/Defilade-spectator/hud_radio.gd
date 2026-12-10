extends RefCounted
## P1 指挥电台流 + 排级战果标签 + 战场态势/工事可视化模块
## 作者：RyanGevin
## 由 spectator_hud.gd 加载并挂载，复用 HudLook 样式。

const MOD_AUTHOR := "RyanGevin"

const MAX_SHOW := 4
const RADIO_MAX_BUF := 24
const ROLE_SUPPRESS := 0
const ROLE_SMOKE := 1
const ROLE_ASSAULT := 2
const ROLE_RESERVE := 3

const TAC_NORMAL := 0
const TAC_ADVANCING := 1
const TAC_SUPPRESSED := 2
const TAC_STALLED := 3
const TAC_ENTRENCHING := 4
const TAC_DEFENDING := 5
const TAC_RETREATING := 6

var _hud: Node = null
var _wrap: PanelContainer = null
var _team_btn: Button = null
var _feed_lbl: RichTextLabel = null
var _pl_lbl: RichTextLabel = null

var _items: Array = []
var _team_filter := -1        # -1=跟随左侧观察 Tab，0=仅蓝，1=仅红，2=双方
var _last_eff_team := 0
var _prev_feed := ""
var _prev_pl := ""


func build_ui(hud: Node, root: Control, hair_script: Variant) -> PanelContainer:
	_hud = hud
	_wrap = hud.call("_panel", 10.0, 7.0, 316.0, 1) as PanelContainer
	_wrap.visible = true
	_wrap.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(_wrap)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wrap.add_child(col)

	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 5)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(bar)

	var dot := ColorRect.new()
	dot.custom_minimum_size = Vector2(6.0, 6.0)
	dot.color = Color(0.40, 0.88, 0.48, 0.95)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(dot)

	var ttl := Label.new()
	ttl.text = "COMMAND RADIO"
	ttl.tooltip_text = "指挥电台 · by " + MOD_AUTHOR
	ttl.add_theme_font_size_override("font_size", 10)
	ttl.add_theme_color_override("font_color", Color(0.95, 0.78, 0.35, 0.96))
	ttl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(ttl)

	var live_lbl := Label.new()
	live_lbl.text = "LIVE · by " + MOD_AUTHOR
	live_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	live_lbl.add_theme_font_size_override("font_size", 8)
	live_lbl.add_theme_color_override("font_color", Color(0.45, 0.86, 0.55, 0.90))
	live_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(live_lbl)

	_team_btn = hud.call("_make_chip_btn", "跟随", "切换指挥电台筛选（跟随/蓝方/红方/全部）", false, _cycle_team_filter) as Button
	bar.add_child(_team_btn)
	bar.add_child(hud.call("_make_chip_btn", "×", "关闭指挥电台面板（可从 U 面板重新打开）", false, _close_panel) as Button)

	if hair_script is Script:
		col.add_child((hair_script as Script).new())

	_feed_lbl = hud.call("_make_rtl", 10) as RichTextLabel
	_feed_lbl.custom_minimum_size = Vector2(296.0, 56.0)
	_feed_lbl.text = "[color=#7b8894]待命中 · 等待连排级战术播报…[/color]"
	col.add_child(_feed_lbl)

	if hair_script is Script:
		col.add_child((hair_script as Script).new())

	_pl_lbl = hud.call("_make_rtl", 9) as RichTextLabel
	_pl_lbl.custom_minimum_size = Vector2(296.0, 18.0)
	_pl_lbl.text = "[color=#7b8894]排级态势同步中…[/color]"
	col.add_child(_pl_lbl)

	hud.call("_make_draggable", _wrap, "radio")
	return _wrap


func _cycle_team_filter() -> void:
	match _team_filter:
		-1:
			_team_filter = 0
		0:
			_team_filter = 1
		1:
			_team_filter = 2
		_:
			_team_filter = -1
	if _team_btn != null and is_instance_valid(_team_btn):
		var lbl := "跟随"
		if _team_filter == 0:
			lbl = "蓝方"
		elif _team_filter == 1:
			lbl = "红方"
		elif _team_filter == 2:
			lbl = "双方"
		_team_btn.text = lbl
	_prev_feed = ""
	_prev_pl = ""


func _close_panel() -> void:
	if _hud != null and is_instance_valid(_hud):
		_hud.call("_set_pane_visible", "radio", false)


func reset() -> void:
	_items.clear()
	_prev_feed = ""
	_prev_pl = ""
	if _feed_lbl != null and is_instance_valid(_feed_lbl):
		_feed_lbl.text = "[color=#7b8894]待命中 · 等待连排级战术播报…[/color]"
	if _pl_lbl != null and is_instance_valid(_pl_lbl):
		_pl_lbl.text = "[color=#7b8894]排级态势同步中…[/color]"


func _kind_col(kind: String) -> String:
	match kind:
		"atk":
			return "f07a5a"
		"warn":
			return "f2b84b"
		"ok":
			return "62d286"
		"fire":
			return "f5c960"
		"bad":
			return "e65545"
		_:
			return "b9d2e6"


func _tac_col(tac: int) -> String:
	match tac:
		TAC_ADVANCING:
			return "f07a5a"
		TAC_SUPPRESSED:
			return "e8a33a"
		TAC_STALLED:
			return "f2784b"
		TAC_ENTRENCHING:
			return "f2c759"
		TAC_DEFENDING:
			return "62d286"
		TAC_RETREATING:
			return "c874e0"
		_:
			return "8fa6b8"


func tick(ch: Variant, tab_team: int) -> void:
	if ch != null and is_instance_valid(ch as Object) and (ch as Object).has_method("drain_radio_feed"):
		var drained: Variant = (ch as Object).call("drain_radio_feed")
		if drained is Array:
			for it in (drained as Array):
				if it is Dictionary:
					_items.append(it)
			while _items.size() > RADIO_MAX_BUF:
				_items.remove_at(0)

	var eff := _team_filter if _team_filter >= 0 else tab_team
	_last_eff_team = eff

	if _wrap == null or not is_instance_valid(_wrap) or not _wrap.visible:
		return

	# 1. 刷新关键电台条（最多 4 条）
	var lines := PackedStringArray()
	for i in range(_items.size() - 1, -1, -1):
		var d := _items[i] as Dictionary
		var tm := int(d.get("team", 0))
		if eff != 2 and tm != eff:
			continue
		var tc := "59a8ff" if tm == 0 else "e86452"
		var mc := _kind_col(String(d.get("kind", "info")))
		var who := String(d.get("who", "连部"))
		var msg := String(d.get("msg", ""))
		lines.append("[color=#%s][%s][/color] [color=#%s]%s[/color]" % [tc, who, mc, msg])
		if lines.size() >= MAX_SHOW:
			break
	var feed_bb := ""
	if lines.is_empty():
		feed_bb = "[color=#7b8894]静默中 · 尚无连排级关键播报[/color]"
	else:
		var rev := PackedStringArray()
		for j in range(lines.size() - 1, -1, -1):
			rev.append(lines[j])
		feed_bb = "\n".join(rev)
	if _feed_lbl != null and feed_bb != _prev_feed:
		_prev_feed = feed_bb
		_feed_lbl.text = feed_bb

	# 2. 刷新排级状态与战果标签
	var pl_bb := ""
	if ch != null and is_instance_valid(ch as Object) and (ch as Object).has_method("platoon_hud_summary"):
		var show_teams := [0, 1] if eff == 2 else [eff]
		var rows := PackedStringArray()
		for tm_i in show_teams:
			var sum_v: Variant = (ch as Object).call("platoon_hud_summary", int(tm_i))
			if not (sum_v is Array):
				continue
			var tcol := "59a8ff" if int(tm_i) == 0 else "e86452"
			for pd_v in (sum_v as Array):
				if not (pd_v is Dictionary):
					continue
				var pd := pd_v as Dictionary
				var pi := int(pd.get("pi", 0))
				var tac := int(pd.get("tac", 0))
				var tlbl := String(pd.get("tac_lbl", "待命"))
				var pt := String(pd.get("pt", ""))
				var loss := int(pd.get("loss_pct", 0))
				var main_tag := "·主" if bool(pd.get("is_main", false)) else ""
				var target_s := ("→" + pt) if pt != "" else "待命"
				rows.append("[color=#%s]%d排%s[/color] [color=#%s][%s][/color] [color=#b9cad8]%s[/color] [color=#7e93a4]损%d%%[/color]" % [
					tcol, pi + 1, main_tag, _tac_col(tac), tlbl, target_s, loss
				])
		if rows.is_empty():
			pl_bb = "[color=#7b8894]等待指挥链完成建制编排…[/color]"
		else:
			pl_bb = "\n".join(rows)
	if _pl_lbl != null and pl_bb != _prev_pl:
		_prev_pl = pl_bb
		_pl_lbl.text = pl_bb


func _draw_dashed(c: Control, a: Vector2, b: Vector2, col: Color, width: float, dash: float = 6.0, gap: float = 4.0) -> void:
	var dv := b - a
	var dist := dv.length()
	if dist < 2.0:
		return
	var dir := dv / dist
	var cur := 0.0
	while cur < dist:
		var nxt := minf(cur + dash, dist)
		c.draw_line(a + dir * cur, a + dir * nxt, col, width, true)
		cur = nxt + gap


func _draw_arrow_head(c: Control, a: Vector2, b: Vector2, col: Color, sz: float = 5.0) -> void:
	var dv := b - a
	if dv.length_squared() < 4.0:
		return
	var dir := dv.normalized()
	var side := Vector2(-dir.y, dir.x)
	c.draw_colored_polygon(PackedVector2Array([
		b, b - dir * sz + side * (sz * 0.55), b - dir * sz - side * (sz * 0.55)
	]), col)


## 在战术小地图上叠加：突击红实线 / 压制黄虚线 / 烟幕灰虚线 / 预备蓝标 / 据点工事进度
func paint_minimap_tactical(c: Control, frame: Rect2, wb: Rect2, ch: Variant, show_tac: bool, points: Array, hud: Node) -> void:
	if ch == null or not is_instance_valid(ch as Object) or hud == null:
		return
	var font := c.get_theme_default_font()

	if show_tac and (ch as Object).has_method("platoon_tac_lines"):
		var tv: Variant = (ch as Object).call("platoon_tac_lines", -1)
		if tv is Array:
			for ln_v in (tv as Array):
				if not (ln_v is Dictionary):
					continue
				var ln := ln_v as Dictionary
				var role := int(ln.get("role", 0))
				var tac := int(ln.get("tac", 0))
				var p_from := hud.call("_to_map", ln.get("from", Vector3.ZERO), frame, wb) as Vector2
				var p_to := hud.call("_to_map", ln.get("to", Vector3.ZERO), frame, wb) as Vector2
				var dist_px := p_from.distance_to(p_to)
				if role == ROLE_ASSAULT and dist_px > 6.0:
					var w_a := 1.7 if bool(ln.get("is_main", false)) else 1.15
					var acol := Color(0.95, 0.34, 0.28, 0.78 if bool(ln.get("is_main", false)) else 0.50)
					c.draw_line(p_from, p_to, acol, w_a, true)
					_draw_arrow_head(c, p_from, p_to, acol, 4.5)
				elif role == ROLE_SUPPRESS and dist_px > 6.0:
					_draw_dashed(c, p_from, p_to, Color(0.95, 0.76, 0.28, 0.65), 1.1, 5.0, 4.0)
				elif role == ROLE_SMOKE and dist_px > 6.0:
					_draw_dashed(c, p_from, p_to, Color(0.72, 0.78, 0.85, 0.52), 1.0, 4.0, 4.0)
				elif role == ROLE_RESERVE:
					c.draw_rect(Rect2(p_to - Vector2(3.0, 3.0), Vector2(6.0, 6.0)), Color(0.32, 0.68, 0.98, 0.80), false, 1.1)
				if tac == TAC_ENTRENCHING or tac == TAC_DEFENDING:
					c.draw_arc(p_from, 5.5, 0.0, TAU, 10, Color(0.95, 0.78, 0.35, 0.72), 1.0, true)

	# 据点旁显示工事进度（工N / 筑 / 堡）
	if (ch as Object).has_method("fort_status_at") and font != null:
		for p_v in points:
			if not (p_v is Dictionary):
				continue
			var pd := p_v as Dictionary
			var fl := int(pd.get("flag", -1))
			if fl != 0 and fl != 1:
				continue
			var fv: Variant = (ch as Object).call("fort_status_at", fl, pd.get("pos", Vector3.ZERO))
			if not (fv is Dictionary):
				continue
			var fd := fv as Dictionary
			var tot := int(fd.get("total", 0))
			var done := int(fd.get("done", 0))
			var house := bool(fd.get("house", false))
			if tot <= 0 and not house:
				continue
			var sp := hud.call("_to_map", pd.get("pos", Vector3.ZERO), frame, wb) as Vector2
			var f_lbl := ("工%d/%d" % [done, tot]) if tot > 0 else "堡"
			if tot > 0 and house:
				f_lbl += "堡"
			var col_f := Color(0.45, 0.90, 0.56, 0.92) if (tot > 0 and done >= tot) else Color(0.95, 0.78, 0.35, 0.92)
			c.draw_string(font, sp + Vector2(9.0, 11.0), f_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, col_f)


## 在 3D 视口画布叠画连排战术连线与据点工事标签
func paint_world_tactical(c: Control, cam: Camera3D, ch: Variant, show_tac: bool, points: Array) -> void:
	if cam == null or ch == null or not is_instance_valid(ch as Object):
		return
	var vs := c.size
	var font := c.get_theme_default_font()

	if show_tac and (ch as Object).has_method("platoon_tac_lines"):
		var tv: Variant = (ch as Object).call("platoon_tac_lines", _last_eff_team)
		if tv is Array:
			for ln_v in (tv as Array):
				if not (ln_v is Dictionary):
					continue
				var ln := ln_v as Dictionary
				var role := int(ln.get("role", 0))
				var wp0: Vector3 = ln.get("from", Vector3.ZERO) + Vector3(0.0, 0.8, 0.0)
				var wp1: Vector3 = ln.get("to", Vector3.ZERO) + Vector3(0.0, 0.8, 0.0)
				if cam.is_position_behind(wp0) or cam.is_position_behind(wp1):
					continue
				var sp0 := cam.unproject_position(wp0)
				var sp1 := cam.unproject_position(wp1)
				if sp0.distance_to(sp1) < 18.0:
					continue
				if role == ROLE_ASSAULT:
					var w3 := 2.0 if bool(ln.get("is_main", false)) else 1.3
					var c3 := Color(0.95, 0.36, 0.28, 0.58 if bool(ln.get("is_main", false)) else 0.36)
					c.draw_line(sp0, sp1, c3, w3, true)
					_draw_arrow_head(c, sp0, sp1, c3, 7.0)
				elif role == ROLE_SUPPRESS:
					_draw_dashed(c, sp0, sp1, Color(0.95, 0.78, 0.30, 0.45), 1.2, 8.0, 6.0)
				elif role == ROLE_SMOKE:
					_draw_dashed(c, sp0, sp1, Color(0.70, 0.76, 0.84, 0.38), 1.1, 6.0, 6.0)
				elif role == ROLE_RESERVE:
					c.draw_rect(Rect2(sp1 - Vector2(5.0, 5.0), Vector2(10.0, 10.0)), Color(0.36, 0.72, 0.98, 0.60), false, 1.3)
					if font != null:
						c.draw_string(font, sp1 + Vector2(8.0, 4.0), "备", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(0.36, 0.72, 0.98, 0.75))

	if font != null and (ch as Object).has_method("fort_status_at"):
		for p_v in points:
			if not (p_v is Dictionary):
				continue
			var pd := p_v as Dictionary
			var fl := int(pd.get("flag", -1))
			if fl != 0 and fl != 1:
				continue
			var wpos: Vector3 = pd.get("pos", Vector3.ZERO)
			if cam.is_position_behind(wpos):
				continue
			var fv: Variant = (ch as Object).call("fort_status_at", fl, wpos)
			if not (fv is Dictionary):
				continue
			var fd := fv as Dictionary
			var tot := int(fd.get("total", 0))
			var done := int(fd.get("done", 0))
			var house := bool(fd.get("house", false))
			if tot <= 0 and not house:
				continue
			var sp := cam.unproject_position(wpos + Vector3(0.0, 1.2, 0.0))
			if sp.x < 10.0 or sp.y < 10.0 or sp.x > vs.x - 10.0 or sp.y > vs.y - 10.0:
				continue
			var tag := "工事 %d/%d" % [done, tot] if tot > 0 else "建筑加固"
			if tot > 0 and house:
				tag += "+屋"
			var tw := font.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
			var r := Rect2(sp + Vector2(-tw * 0.5 - 4.0, 14.0), Vector2(tw + 8.0, 14.0))
			var c_fg := Color(0.45, 0.92, 0.56, 0.95) if (tot > 0 and done >= tot) else Color(0.95, 0.78, 0.35, 0.95)
			c.draw_rect(r, Color(0.05, 0.06, 0.08, 0.78))
			c.draw_rect(r, Color(c_fg.r, c_fg.g, c_fg.b, 0.65), false, 1.0)
			c.draw_string(font, r.position + Vector2(4.0, 11.0), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, c_fg)
