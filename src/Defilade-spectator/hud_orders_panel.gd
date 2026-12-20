extends RefCounted
## P2-P4 战地任务单面板 + 两步快捷指令环 + 联机权限锁
## 作者：RyanGevin
## 由 spectator_hud.gd 加载并挂载：玩家负责战略任务单与划排布防，AI 指挥链负责战术协同执行。

const MOD_AUTHOR := "RyanGevin"

const STATUS_CN := {
	"pending": "待执行",
	"active": "执行中",
	"blocked": "受阻!",
	"done": "已完成",
	"cancelled": "已取消",
}

var _hud: Node = null
var _root: Control = null
var _wrap: PanelContainer = null
var _auth_btn: Button = null
var _team_btn: Button = null
var _auto_btn: Button = null
var _pl_box: HBoxContainer = null
var _pl_btns: Array = []
var _act_atk_btn: Button = null
var _act_def_btn: Button = null
var _act_rei_btn: Button = null
var _act_psh_btn: Button = null
var _act_rel_btn: Button = null
var _hint_lbl: Label = null
var _rows_box: VBoxContainer = null

var _radial: PanelContainer = null
var _rad_title: Label = null
var _rad_btns: Array = []
var _rad_pos := Vector3.ZERO
var _rad_label := ""

var _team := 0
var _manual_pis: Array = []
var _pick_type := ""
var _msg_text := ""
var _msg_err := false
var _msg_until := 0.0
var _t := 0.0
var _last_ch: Variant = null
var _prev_sig := ""
var _prev_pl_cnt := -1


func build_ui(hud: Node, root: Control, hair_script: Variant) -> PanelContainer:
	_hud = hud
	_root = root
	_wrap = hud.call("_panel", 10.0, 7.0, 348.0, 1) as PanelContainer
	_wrap.visible = true
	_wrap.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(_wrap)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wrap.add_child(col)

	# 顶栏：标题 + 权限/观战锁 + 阵营切换 + 关闭
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 4)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(bar)

	var ttl := Label.new()
	ttl.text = "FIELD ORDERS"
	ttl.tooltip_text = "战地任务单 · by " + MOD_AUTHOR
	ttl.add_theme_font_size_override("font_size", 10)
	ttl.add_theme_color_override("font_color", Color(0.933, 0.808, 0.557, 0.96))
	ttl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(ttl)

	var auth_tag := Label.new()
	auth_tag.text = "by " + MOD_AUTHOR
	auth_tag.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	auth_tag.add_theme_font_size_override("font_size", 8)
	auth_tag.add_theme_color_override("font_color", Color(0.56, 0.64, 0.72, 0.78))
	auth_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(auth_tag)

	_auth_btn = hud.call("_make_chip_btn", "单机", "点击切换【纯观战只读锁】（联机客机固定只读）", false, _toggle_spectate_lock) as Button
	bar.add_child(_auth_btn)

	_team_btn = hud.call("_make_chip_btn", "蓝方", "切换下达任务单的目标阵营（支持2/3阵营）", true, _toggle_team) as Button
	bar.add_child(_team_btn)

	bar.add_child(hud.call("_make_chip_btn", "×", "关闭战地任务面板（可从 U 面板重新打开）", false, _close_panel) as Button)

	if hair_script is Script:
		col.add_child((hair_script as Script).new())

	# 双模式选排行：自动抽调 vs 手动勾选排号
	var pl_row := HBoxContainer.new()
	pl_row.add_theme_constant_override("separation", 3)
	pl_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(pl_row)

	var pl_cap := Label.new()
	pl_cap.text = "兵力:"
	pl_cap.add_theme_font_size_override("font_size", 9)
	pl_cap.add_theme_color_override("font_color", Color(0.56, 0.64, 0.72, 1.0))
	pl_cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pl_row.add_child(pl_cap)

	_auto_btn = hud.call("_make_chip_btn", "自动", "自动抽调空闲/预备/非主攻排", true, _select_auto_mode) as Button
	pl_row.add_child(_auto_btn)

	_pl_box = HBoxContainer.new()
	_pl_box.add_theme_constant_override("separation", 3)
	_pl_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pl_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pl_row.add_child(_pl_box)
	for pi in range(6):
		var pb := hud.call("_make_chip_btn", "%d排" % (pi + 1), "手动指定 %d排 执行新任务（可多选，AI 不会擅自调走）" % (pi + 1), false, _toggle_platoon.bind(pi)) as Button
		if pi >= 4:
			pb.visible = false
		_pl_box.add_child(pb)
		_pl_btns.append(pb)

	# 战术任务按钮行（拆两排防挤爆）
	var act_row := HBoxContainer.new()
	act_row.add_theme_constant_override("separation", 4)
	act_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(act_row)

	_act_atk_btn = hud.call("_make_chip_btn", "进攻占点", "点选后在小地图或3D战场左键指定进攻目标", false, _start_pick.bind("attack")) as Button
	_act_atk_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	act_row.add_child(_act_atk_btn)

	_act_def_btn = hud.call("_make_chip_btn", "重点死守", "点选后在小地图或3D战场左键指定固守筑垒点", false, _start_pick.bind("defend")) as Button
	_act_def_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	act_row.add_child(_act_def_btn)

	_act_rei_btn = hud.call("_make_chip_btn", "派预备队", "优先抽调预备队或非主攻排急援指定坐标", false, _start_pick.bind("reinforce")) as Button
	_act_rei_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	act_row.add_child(_act_rei_btn)

	var act_row2 := HBoxContainer.new()
	act_row2.add_theme_constant_override("separation", 4)
	act_row2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(act_row2)

	_act_psh_btn = hud.call("_make_chip_btn", "全线压上", "提高全连进攻倾向并发起协同推进", false, _issue_push_now) as Button
	_act_psh_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	act_row2.add_child(_act_psh_btn)

	_act_rel_btn = hud.call("_make_chip_btn", "全托管（交回AI）", "取消该方所有玩家任务单，交回连长自主指挥", false, _release_team_orders) as Button
	_act_rel_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	act_row2.add_child(_act_rel_btn)

	# 提示/反馈条
	_hint_lbl = Label.new()
	_hint_lbl.text = "Shift+右键 3D战场 / 右键小地图据点或空地 可唤出快捷指令环"
	_hint_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint_lbl.add_theme_font_size_override("font_size", 9)
	_hint_lbl.add_theme_color_override("font_color", Color(0.56, 0.64, 0.72, 1.0))
	_hint_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_hint_lbl)

	if hair_script is Script:
		col.add_child((hair_script as Script).new())

	_rows_box = VBoxContainer.new()
	_rows_box.add_theme_constant_override("separation", 3)
	_rows_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_rows_box)

	hud.call("_make_draggable", _wrap, "orders")
	_build_radial(root, hair_script)
	_refresh_controls()
	return _wrap


func _build_radial(root: Control, hair_script: Variant) -> void:
	_radial = _hud.call("_panel", 8.0, 6.0, 198.0, 2) as PanelContainer
	_radial.visible = false
	_radial.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(_radial)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_radial.add_child(v)

	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 4)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(h)

	_rad_title = Label.new()
	_rad_title.text = "快捷指令"
	_rad_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rad_title.add_theme_font_size_override("font_size", 10)
	_rad_title.add_theme_color_override("font_color", Color(0.95, 0.78, 0.35, 0.98))
	_rad_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(_rad_title)

	h.add_child(_hud.call("_make_chip_btn", "×", "关闭快捷指令环 (Esc)", false, close_radial) as Button)

	if hair_script is Script:
		v.add_child((hair_script as Script).new())

	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 4)
	g.add_theme_constant_override("v_separation", 4)
	g.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(g)

	_rad_btns.clear()
	var b_atk := _hud.call("_make_chip_btn", "进攻此处", "下达突击占点任务单", false, _on_radial_action.bind("attack")) as Button
	var b_def := _hud.call("_make_chip_btn", "重点死守", "下达驻守筑垒任务单", false, _on_radial_action.bind("defend")) as Button
	var b_rei := _hud.call("_make_chip_btn", "派预备队", "抽调预备队或空闲排急援", false, _on_radial_action.bind("reinforce")) as Button
	var b_rel := _hud.call("_make_chip_btn", "交回托管", "撤回此阵营托管交回AI连长", false, _on_radial_release) as Button
	for b in [b_atk, b_def, b_rei, b_rel]:
		(b as Button).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		g.add_child(b)
		_rad_btns.append(b)


func reset() -> void:
	_pick_type = ""
	_manual_pis.clear()
	_msg_text = ""
	_msg_until = 0.0
	_prev_sig = ""
	_prev_pl_cnt = -1
	close_radial()
	_refresh_controls()


func _close_panel() -> void:
	_pick_type = ""
	close_radial()
	if _hud != null and is_instance_valid(_hud):
		_hud.call("_set_pane_visible", "orders", false)


func _orders_mgr() -> Variant:
	if _last_ch == null or not is_instance_valid(_last_ch as Object):
		return null
	if not (_last_ch as Object).has_method("orders_mgr"):
		return null
	return (_last_ch as Object).call("orders_mgr")


func _auth_info() -> Dictionary:
	var mgr: Variant = _orders_mgr()
	if mgr is Object and is_instance_valid(mgr as Object) and (mgr as Object).has_method("authority_info"):
		var v: Variant = (mgr as Object).call("authority_info")
		if v is Dictionary:
			return v as Dictionary
	return {"allowed": true, "mode": "solo", "label": "单机指挥"}


func _set_flash(msg: String, is_err: bool = false, dur: float = 4.0) -> void:
	_msg_text = msg
	_msg_err = is_err
	_msg_until = _t + dur
	_refresh_controls()


func _toggle_spectate_lock() -> void:
	var mgr: Variant = _orders_mgr()
	if not (mgr is Object and is_instance_valid(mgr as Object)):
		return
	var ai := _auth_info()
	var m := String(ai.get("mode", ""))
	if m == "client" or m == "replay":
		_set_flash("%s仅支持只读观战，无修改部队命令权限" % ("回放模式" if m == "replay" else "联机客机"), true)
		return
	var cur := bool((mgr as Object).get("spectate_lock"))
	if (mgr as Object).has_method("set_spectate_lock"):
		(mgr as Object).call("set_spectate_lock", not cur)
	else:
		(mgr as Object).set("spectate_lock", not cur)
	if not cur:
		_pick_type = ""
		close_radial()
		_set_flash("已切换为【纯观战锁】仅展示不干扰AI", false)
	else:
		_set_flash("已解除观战锁，恢复战地任务单权限", false)
	_refresh_controls()


func _team_count() -> int:
	if _hud != null and is_instance_valid(_hud) and _hud.has_method("_team_count"):
		return maxi(int(_hud.call("_team_count")), 2)
	return 2


func _team_label(tm: int) -> String:
	if _hud != null and is_instance_valid(_hud) and _hud.has_method("_team_label"):
		return String(_hud.call("_team_label", tm))
	match tm:
		0:
			return "蓝方"
		1:
			return "红方"
		2:
			return "叛军"
		_:
			return "队%d" % tm


func _team_color(tm: int) -> Color:
	if _hud != null and is_instance_valid(_hud) and _hud.has_method("_team_color"):
		return _hud.call("_team_color", tm) as Color
	match tm:
		0:
			return Color(0.35, 0.66, 0.98, 1.0)
		1:
			return Color(0.92, 0.39, 0.32, 1.0)
		2:
			return Color(0.24, 0.82, 0.38, 1.0)
		_:
			return Color(0.72, 0.82, 0.90, 1.0)


func _toggle_team() -> void:
	_team = (_team + 1) % _team_count()
	_manual_pis.clear()
	_pick_type = ""
	_prev_sig = ""
	_refresh_controls()


func _select_auto_mode() -> void:
	_manual_pis.clear()
	_refresh_controls()


func _toggle_platoon(pi: int) -> void:
	var idx := _manual_pis.find(pi)
	if idx >= 0:
		_manual_pis.remove_at(idx)
	else:
		_manual_pis.append(pi)
		_manual_pis.sort()
	_refresh_controls()


func _start_pick(otype: String) -> void:
	var ai := _auth_info()
	if not bool(ai.get("allowed", false)):
		_set_flash("当前模式 [%s] 为只读，无法下达任务单" % String(ai.get("label", "只读")), true)
		return
	if _pick_type == otype:
		_pick_type = ""
	else:
		_pick_type = otype
		if _hud != null and is_instance_valid(_hud) and _hud.has_method("_cmd_set_pick"):
			_hud.call("_cmd_set_pick", "")
		close_radial()
	_refresh_controls()


func _issue_push_now() -> void:
	var ai := _auth_info()
	if not bool(ai.get("allowed", false)):
		_set_flash("当前模式 [%s] 为只读" % String(ai.get("label", "只读")), true)
		return
	_pick_type = ""
	var wpos := Vector3.ZERO
	var pt_lbl := "战线前沿"
	if _hud != null and is_instance_valid(_hud):
		var pts_v: Variant = _hud.get("_points")
		if pts_v is Array:
			for p_v in (pts_v as Array):
				if p_v is Dictionary and int((p_v as Dictionary).get("flag", -1)) != _team:
					wpos = (p_v as Dictionary).get("pos", Vector3.ZERO)
					pt_lbl = "%s点" % String((p_v as Dictionary).get("name", ""))
					break
	_submit_order("push", wpos, pt_lbl)


func _is_team_human() -> bool:
	return _last_ch != null and is_instance_valid(_last_ch as Object) \
		and (_last_ch as Object).has_method("team_has_player_squads") \
		and bool((_last_ch as Object).call("team_has_player_squads", _team))


func _is_team_delegated() -> bool:
	return _last_ch != null and is_instance_valid(_last_ch as Object) \
		and (_last_ch as Object).has_method("is_team_delegated") \
		and bool((_last_ch as Object).call("is_team_delegated", _team))


func _release_team_orders() -> void:
	var mgr: Variant = _orders_mgr()
	if not (mgr is Object and is_instance_valid(mgr as Object)):
		return
	if not bool(_auth_info().get("allowed", false)):
		_set_flash("只读模式下不可变更任务单", true)
		return
	_pick_type = ""
	(mgr as Object).call("release_all", _team)
	_manual_pis.clear()
	if _is_team_human() and _last_ch != null and is_instance_valid(_last_ch as Object) and (_last_ch as Object).has_method("delegate_team_to_ai"):
		var next_on := not _is_team_delegated()
		(_last_ch as Object).call("delegate_team_to_ai", _team, next_on)
		if next_on:
			_set_flash("已将 %s 交由 AI 指挥链托管执行" % _team_label(_team), false)
		else:
			_set_flash("%s 已收回玩家手动控制权" % _team_label(_team), false)
	else:
		_set_flash("%s 已全部交回连长自主指挥" % _team_label(_team), false)
	_refresh_controls()


func _submit_order(otype: String, world_pos: Vector3, pt_label: String = "") -> bool:
	var mgr: Variant = _orders_mgr()
	if not (mgr is Object and is_instance_valid(mgr as Object)):
		_set_flash("指挥链尚未初始化，请稍候", true)
		return false
	var res_v: Variant = (mgr as Object).call("create_order", _team, otype, world_pos, _manual_pis.duplicate(), pt_label)
	if res_v is Dictionary:
		var res := res_v as Dictionary
		if bool(res.get("ok", false)):
			if bool(res.get("queued", false)):
				_set_flash("已发送「%s」指令至战局核心…" % String(res.get("type_lbl", otype)), false)
				_prev_sig = ""
				return true
			var pis: Array = res.get("pis", res.get("assigned_platoons", []))
			var p_str := _fmt_pis(pis)
			_set_flash("已下达 #%d %s (%s)" % [int(res.get("id", 0)), String(res.get("type_lbl", otype)), p_str], false)
			_prev_sig = ""
			return true
		_set_flash(String(res.get("why", "下达任务失败")), true)
	return false


func is_picking() -> bool:
	return _pick_type != ""


func cancel_pick() -> void:
	if _pick_type != "":
		_pick_type = ""
		_refresh_controls()


func handle_pick_world(world_pos: Vector3, pt_label: String = "") -> bool:
	if _pick_type == "":
		return false
	var ot := _pick_type
	_pick_type = ""
	var lbl := pt_label if pt_label != "" else _guess_pt_label(world_pos)
	_submit_order(ot, world_pos, lbl)
	_refresh_controls()
	return true


func can_issue_orders() -> bool:
	return bool(_auth_info().get("allowed", false))


func radial_visible() -> bool:
	return _radial != null and is_instance_valid(_radial) and _radial.visible


func show_radial(screen_pos: Vector2, world_pos: Vector3, pt_label: String = "") -> void:
	if _radial == null or not is_instance_valid(_radial) or _root == null:
		return
	_rad_pos = world_pos
	_rad_label = pt_label if pt_label != "" else _guess_pt_label(world_pos)
	var ai := _auth_info()
	var can := bool(ai.get("allowed", false))
	var tname := _team_label(_team)
	var hdr := _rad_label if _rad_label != "" else "(%d,%d)" % [int(round(world_pos.x)), int(round(world_pos.z))]
	if _rad_title != null:
		_rad_title.text = "快捷 · %s · %s" % [hdr, tname] if can else "只读 · %s" % String(ai.get("label", "观战"))
	for b in _rad_btns:
		if b is Button:
			(b as Button).disabled = not can
	_radial.visible = true
	_radial.reset_size()
	var rsz := Vector2(maxf(_radial.size.x, 198.0), maxf(_radial.size.y, 82.0))
	var vp := _root.size
	var px := clampf(screen_pos.x + 8.0, 8.0, maxf(vp.x - rsz.x - 8.0, 8.0))
	var py := clampf(screen_pos.y - 12.0, 8.0, maxf(vp.y - rsz.y - 8.0, 8.0))
	_radial.position = Vector2(px, py)


func close_radial() -> void:
	if _radial != null and is_instance_valid(_radial):
		_radial.visible = false


func _on_radial_action(otype: String) -> void:
	var pos := _rad_pos
	var lbl := _rad_label
	close_radial()
	_submit_order(otype, pos, lbl)


func _on_radial_release() -> void:
	close_radial()
	_release_team_orders()


func _guess_pt_label(pos: Vector3) -> String:
	if _hud == null or not is_instance_valid(_hud):
		return ""
	var pts_v: Variant = _hud.get("_points")
	if not (pts_v is Array):
		return ""
	var best_n := ""
	var bd := 36.0
	for p_v in (pts_v as Array):
		if not (p_v is Dictionary):
			continue
		var ppos: Vector3 = (p_v as Dictionary).get("pos", Vector3.ZERO)
		var d := Vector2(ppos.x - pos.x, ppos.z - pos.z).length()
		if d < bd:
			bd = d
			best_n = "%s点" % String((p_v as Dictionary).get("name", ""))
	return best_n


func _on_reinforce_order(oid: int) -> void:
	var mgr: Variant = _orders_mgr()
	if not (mgr is Object and is_instance_valid(mgr as Object)):
		return
	var res_v: Variant = (mgr as Object).call("reinforce_blocked_order", oid)
	if res_v is Dictionary:
		var res := res_v as Dictionary
		if bool(res.get("ok", false)):
			if bool(res.get("queued", false)):
				_set_flash("已向战局核心请求增援 #%d…" % oid, false)
			else:
				var rpis: Array = res.get("pis", [])
				_set_flash("#%d 已增派 %s 驰援" % [oid, _fmt_pis(rpis)], false)
		else:
			_set_flash(String(res.get("why", "暂无可用增援排")), true)
	_prev_sig = ""


func _on_cancel_order(oid: int) -> void:
	var mgr: Variant = _orders_mgr()
	if not (mgr is Object and is_instance_valid(mgr as Object)):
		return
	(mgr as Object).call("cancel_order", oid)
	_set_flash("已取消任务单 #%d，对应排恢复自主" % oid, false)
	_prev_sig = ""


func tick(ch: Variant, _tab_team: int) -> void:
	_last_ch = ch
	_t += 0.25
	var mgr: Variant = _orders_mgr()
	if mgr is Object and is_instance_valid(mgr as Object) and (mgr as Object).has_method("prune_archived"):
		(mgr as Object).call("prune_archived")

	if _wrap == null or not is_instance_valid(_wrap) or not _wrap.visible:
		return

	_refresh_controls()
	_refresh_rows(mgr)


func _refresh_controls() -> void:
	if _hud == null or not is_instance_valid(_hud):
		return
	var ai := _auth_info()
	var can := bool(ai.get("allowed", false))
	var mode := String(ai.get("mode", "solo"))
	if _auth_btn != null:
		_auth_btn.text = String(ai.get("label", "单机"))
		var acol := Color(0.95, 0.72, 0.28, 1.0) if not can else Color(-1, 0, 0, 0)
		_hud.call("_style_chip_btn", _auth_btn, mode == "spectate" or mode == "client" or mode == "replay", acol)
	if _team >= _team_count():
		_team = 0
	if _team_btn != null:
		_team_btn.text = _team_label(_team)
		_hud.call("_style_chip_btn", _team_btn, true, _team_color(_team))
	if _auto_btn != null:
		_hud.call("_style_chip_btn", _auto_btn, _manual_pis.is_empty(), Color(-1, 0, 0, 0))

	var pl_cnt := 4
	var pl_sum: Array = []
	if _last_ch != null and is_instance_valid(_last_ch as Object) and (_last_ch as Object).has_method("platoon_hud_summary"):
		var sv: Variant = (_last_ch as Object).call("platoon_hud_summary", _team)
		if sv is Array and not (sv as Array).is_empty():
			pl_sum = sv as Array
			pl_cnt = clampi(pl_sum.size(), 1, _pl_btns.size())
	if pl_cnt != _prev_pl_cnt:
		_prev_pl_cnt = pl_cnt
		for i in range(_pl_btns.size()):
			var b := _pl_btns[i] as Button
			b.visible = i < pl_cnt
	var mgr_now: Variant = _orders_mgr()
	for i in range(_pl_btns.size()):
		var b := _pl_btns[i] as Button
		var locked := false
		if mgr_now is Object and is_instance_valid(mgr_now as Object) and (mgr_now as Object).has_method("is_platoon_locked"):
			locked = bool((mgr_now as Object).call("is_platoon_locked", _team, i))
		var live_s := ""
		var tac_s := ""
		if i < pl_sum.size() and pl_sum[i] is Dictionary:
			var pd := pl_sum[i] as Dictionary
			live_s = " %d人" % int(pd.get("live", 0))
			tac_s = String(pd.get("tac_lbl", ""))
		var bt := "%s%d排" % ["●" if locked else "", i + 1]
		if b.text != bt:
			b.text = bt
		b.tooltip_text = "%d排%s%s%s（点击勾选/取消，手动指定不受AI自动调走）" % [
			i + 1, live_s, (" · " + tac_s) if tac_s != "" else "", " · 任务单锁定" if locked else ""
		]
		var bcol := Color(0.95, 0.78, 0.35, 1.0) if locked and not _manual_pis.has(i) else Color(-1, 0, 0, 0)
		_hud.call("_style_chip_btn", b, _manual_pis.has(i) or locked, bcol)
		b.disabled = not can

	if _act_atk_btn != null:
		_hud.call("_style_chip_btn", _act_atk_btn, _pick_type == "attack", Color(0.94, 0.45, 0.34, 1.0) if _pick_type == "attack" else Color(-1, 0, 0, 0))
		_act_atk_btn.disabled = not can
	if _act_def_btn != null:
		_hud.call("_style_chip_btn", _act_def_btn, _pick_type == "defend", Color(0.38, 0.82, 0.52, 1.0) if _pick_type == "defend" else Color(-1, 0, 0, 0))
		_act_def_btn.disabled = not can
	if _act_rei_btn != null:
		_hud.call("_style_chip_btn", _act_rei_btn, _pick_type == "reinforce", Color(0.95, 0.74, 0.28, 1.0) if _pick_type == "reinforce" else Color(-1, 0, 0, 0))
		_act_rei_btn.disabled = not can
	if _act_psh_btn != null:
		_act_psh_btn.disabled = not can
	if _act_rel_btn != null:
		_act_rel_btn.disabled = not can
		var deleg := _is_team_delegated()
		if _is_team_human() and deleg:
			_act_rel_btn.text = "收回控制权（AI托管中）"
			_act_rel_btn.tooltip_text = "点击收回该阵营的手动控制权"
			_hud.call("_style_chip_btn", _act_rel_btn, true, Color(0.40, 0.84, 0.56, 1.0))
		else:
			_act_rel_btn.text = "全托管（交回AI）"
			_act_rel_btn.tooltip_text = "取消该方任务单，并将玩家方/全连交由 AI 指挥链托管"
			_hud.call("_style_chip_btn", _act_rel_btn, false, Color(-1, 0, 0, 0))

	if _hint_lbl != null:
		if not can:
			_hint_lbl.text = "当前为[%s]，仅只读展示战地任务进度" % String(ai.get("label", "只读"))
			_hint_lbl.add_theme_color_override("font_color", Color(0.92, 0.70, 0.32, 0.95))
		elif _pick_type != "":
			var pcn := "进攻占点" if _pick_type == "attack" else ("重点死守" if _pick_type == "defend" else "派预备队")
			_hint_lbl.text = "【点选目标中 · %s】左键点击小地图或3D地面下达，右键/Esc取消" % pcn
			_hint_lbl.add_theme_color_override("font_color", Color(0.95, 0.78, 0.35, 1.0))
		elif _msg_text != "" and _t < _msg_until:
			_hint_lbl.text = _msg_text
			_hint_lbl.add_theme_color_override("font_color", Color(0.92, 0.44, 0.38, 1.0) if _msg_err else Color(0.45, 0.86, 0.55, 1.0))
		else:
			_hint_lbl.text = "Shift+右键 3D战场 / 右键小地图据点或空地 可唤出快捷指令环"
			_hint_lbl.add_theme_color_override("font_color", Color(0.56, 0.64, 0.72, 1.0))


func _refresh_rows(mgr: Variant) -> void:
	if _rows_box == null or not is_instance_valid(_rows_box):
		return
	var can := bool(_auth_info().get("allowed", false))
	var list: Array = []
	if mgr is Object and is_instance_valid(mgr as Object):
		var ov: Variant = (mgr as Object).get("orders")
		if ov is Array:
			for d_v in (ov as Array):
				if d_v is Dictionary and int((d_v as Dictionary).get("team", -1)) == _team:
					list.append(d_v as Dictionary)

	var sig_parts := PackedStringArray([str(can), str(_team)])
	for d in list:
		sig_parts.append("%d:%s:%s:%d" % [
			int(d.get("id", 0)),
			String(d.get("status", "")),
			String(d.get("status_msg", "")),
			(d.get("assigned_platoons", []) as Array).size(),
		])
	var sig := "|".join(sig_parts)
	if sig == _prev_sig:
		return
	_prev_sig = sig

	for c in _rows_box.get_children():
		c.queue_free()

	if list.is_empty():
		var emp := Label.new()
		emp.text = "当前无战地任务单，连长全权自主指挥中"
		emp.add_theme_font_size_override("font_size", 9)
		emp.add_theme_color_override("font_color", Color(0.48, 0.55, 0.62, 1.0))
		emp.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_rows_box.add_child(emp)
		return

	var start_idx := maxi(0, list.size() - 4)
	for i in range(start_idx, list.size()):
		var d := list[i] as Dictionary
		var oid := int(d.get("id", 0))
		var st := String(d.get("status", "pending"))
		var pt := String(d.get("pt_name", ""))
		var tlbl := String(d.get("type_lbl", "任务"))
		var pis: Array = d.get("assigned_platoons", [])
		var smsg := String(d.get("status_msg", ""))
		var st_cn := String(STATUS_CN.get(st, st))

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_rows_box.add_child(row)

		var lbl := Label.new()
		var target_tag := pt if pt != "" else tlbl
		lbl.text = "#%d %s·%s [%s] %s" % [oid, tlbl, target_tag, _fmt_pis(pis), st_cn]
		if smsg != "" and (st == "blocked" or st == "active"):
			lbl.text += " " + smsg
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.clip_text = true
		lbl.add_theme_font_size_override("font_size", 9)
		lbl.add_theme_color_override("font_color", _status_color(st))
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(lbl)

		if can and st == "blocked":
			var rb := _hud.call("_make_chip_btn", "派援", "从预备/其他排抽兵增援此受阻任务", true, _on_reinforce_order.bind(oid)) as Button
			row.add_child(rb)
		if can and (st == "pending" or st == "active" or st == "blocked"):
			var cb := _hud.call("_make_chip_btn", "×", "取消此任务单并释放对应排", false, _on_cancel_order.bind(oid)) as Button
			row.add_child(cb)


func _status_color(st: String) -> Color:
	match st:
		"active":
			return Color(0.55, 0.84, 0.98, 1.0)
		"blocked":
			return Color(0.96, 0.76, 0.28, 1.0)
		"done":
			return Color(0.45, 0.88, 0.56, 1.0)
		"cancelled":
			return Color(0.50, 0.56, 0.62, 0.85)
		_:
			return Color(0.74, 0.80, 0.86, 1.0)


func _fmt_pis(pis: Array) -> String:
	if pis.is_empty():
		return "全连"
	var parts := PackedStringArray()
	for p in pis:
		parts.append("%d" % (int(p) + 1))
	return ",".join(parts) + "排"


## 在小地图叠加玩家任务单目标锚点与状态标记
func paint_minimap_orders(c: Control, frame: Rect2, wb: Rect2, ch: Variant, hud: Node) -> void:
	if ch == null or not is_instance_valid(ch as Object) or hud == null:
		return
	if not (ch as Object).has_method("orders_mgr"):
		return
	var mgr: Variant = (ch as Object).call("orders_mgr")
	if not (mgr is Object and is_instance_valid(mgr as Object)):
		return
	var ov: Variant = (mgr as Object).get("orders")
	if not (ov is Array):
		return
	var font := c.get_theme_default_font()
	for d_v in (ov as Array):
		if not (d_v is Dictionary):
			continue
		var d := d_v as Dictionary
		var st := String(d.get("status", ""))
		if st == "cancelled" or String(d.get("type", "")) == "push":
			continue
		var wp: Vector3 = d.get("target_point", Vector3.ZERO)
		var sp := hud.call("_to_map", wp, frame, wb) as Vector2
		var col := _status_color(st)
		var r := 6.5 if st == "blocked" else 5.5
		c.draw_arc(sp, r, 0.0, TAU, 14, col, 1.5, true)
		c.draw_line(sp - Vector2(3.5, 0.0), sp + Vector2(3.5, 0.0), col, 1.2)
		c.draw_line(sp - Vector2(0.0, 3.5), sp + Vector2(0.0, 3.5), col, 1.2)
		if font != null:
			var t_ch := _team_label(int(d.get("team", 0))).substr(0, 1)
			var tag := "%s#%d%s" % [t_ch, int(d.get("id", 0)), "!" if st == "blocked" else ""]
			c.draw_string(font, sp + Vector2(7.0, -4.0), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, col)


## 在3D战场画面叠加玩家任务单悬浮标签
func paint_world_orders(c: Control, cam: Camera3D, ch: Variant) -> void:
	if ch == null or not is_instance_valid(ch as Object) or cam == null:
		return
	if not (ch as Object).has_method("orders_mgr"):
		return
	var mgr: Variant = (ch as Object).call("orders_mgr")
	if not (mgr is Object and is_instance_valid(mgr as Object)):
		return
	var ov: Variant = (mgr as Object).get("orders")
	if not (ov is Array):
		return
	var font := c.get_theme_default_font()
	if font == null:
		return
	var vs := c.size
	for d_v in (ov as Array):
		if not (d_v is Dictionary):
			continue
		var d := d_v as Dictionary
		var st := String(d.get("status", ""))
		if st == "cancelled" or String(d.get("type", "")) == "push":
			continue
		var wp: Vector3 = d.get("target_point", Vector3.ZERO) + Vector3(0.0, 4.0, 0.0)
		if cam.is_position_behind(wp):
			continue
		var sp := cam.unproject_position(wp)
		if sp.x < -30.0 or sp.y < -20.0 or sp.x > vs.x + 30.0 or sp.y > vs.y + 20.0:
			continue
		var col := _status_color(st)
		var tm_o := int(d.get("team", 0))
		var t_lbl_o := _team_label(tm_o)
		var txt := "%s #%d · %s · %s" % [t_lbl_o, int(d.get("id", 0)), String(d.get("type_lbl", "任务")), String(STATUS_CN.get(st, st))]
		var tw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
		var rr := Rect2(sp + Vector2(-tw * 0.5 - 9.0, -9.0), Vector2(tw + 18.0, 18.0))
		# 对齐原版世界胶囊：轻烟熏底 + 微弱白边 + 左侧 2.5px 阵营竖色条
		c.draw_rect(rr, Color(0.055, 0.052, 0.047, 0.76))
		c.draw_rect(rr, Color(1.0, 1.0, 1.0, 0.14), false, 1.0)
		c.draw_rect(Rect2(rr.position.x, rr.position.y + 2.0, 2.5, rr.size.y - 4.0), _team_color(tm_o))
		c.draw_string(font, rr.position + Vector2(9.0, 13.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, col)
