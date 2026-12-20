extends RefCounted
## P2-P3 玩家意图覆写任务管理层（Player Intent Override）
## 支持「自动抽调」与「手动划片（勾排）」双模式、一键强转进打断、受阻联动与完成归档释放。

const TAC_STALLED := 3
const TAC_ENTRENCHING := 4

var _ch: Node = null
var _net_cls: Script = null
var _split_cls: Script = null
var _replay_cls: Script = null
var _cls_cache: Dictionary = {}
var _ipc_cmd_seq := 0
var orders: Array = []          # [{id, team, type, type_lbl, target_point, pt_name, priority, mode, assigned_platoons, status, status_msg, created_t, hold_stable_t, blocked_notified, archived_at}]
var _pin_map := {}              # "team_pi" -> order_id
var _next_id := 1
var _tick_at := -99.0
var spectate_lock := false      # 用户手动开启"纯观战锁定"开关时禁用命令修改


func setup(chain: Node) -> void:
	_ch = chain
	reset()


func reset() -> void:
	orders.clear()
	_pin_map.clear()
	_next_id = 1
	_tick_at = -99.0
	_ipc_cmd_seq = 0


func _now() -> float:
	if _ch != null and is_instance_valid(_ch):
		var tv: Variant = _ch.get("t")
		if tv != null:
			return float(tv)
	return 0.0


func _resolve_global_script(cls_name: String, fallbacks: Array) -> Script:
	if _cls_cache.is_empty():
		for e in ProjectSettings.get_global_class_list():
			if e is Dictionary:
				var cn := String((e as Dictionary).get("class", ""))
				var cp := String((e as Dictionary).get("path", ""))
				if cn != "" and cp != "":
					_cls_cache[cn] = cp
	var hit := String(_cls_cache.get(cls_name, ""))
	if hit != "" and ResourceLoader.exists(hit):
		var sc0 := load(hit) as Script
		if sc0 != null:
			return sc0
	for fp in fallbacks:
		var ps := String(fp)
		if ResourceLoader.exists(ps):
			var sc1 := load(ps) as Script
			if sc1 != null:
				return sc1
	return null


func _net_script() -> Script:
	if _net_cls == null:
		_net_cls = _resolve_global_script("Net", ["res://scripts/core/net.gd", "res://scripts/misc/net.gd"])
	return _net_cls


func _split_script() -> Script:
	if _split_cls == null:
		_split_cls = _resolve_global_script("SoloSplit", ["res://scripts/core/solo_split.gd"])
	return _split_cls


func _replay_script() -> Script:
	if _replay_cls == null:
		_replay_cls = _resolve_global_script("ReplayPlay", ["res://scripts/core/replay_play.gd"])
	return _replay_cls


func _has_script_method(sc: Script, method_name: String) -> bool:
	if sc == null:
		return false
	for md in sc.get_script_method_list():
		if typeof(md) == TYPE_DICTIONARY and String((md as Dictionary).get("name", "")) == method_name:
			return true
	return false


func is_split_window() -> bool:
	var ss := _split_script()
	if ss == null:
		return false
	if _has_script_method(ss, "joined") and bool(ss.call("joined")):
		return true
	return false


func is_split_child() -> bool:
	var ss := _split_script()
	if ss != null:
		var ic: Variant = ss.get("is_child")
		if ic != null and bool(ic):
			return true
	return OS.get_environment("DEFILADE_BATTLE") != "" and DisplayServer.get_name() == "headless"


func split_nonce() -> String:
	var ss := _split_script()
	if ss != null:
		var inst: Variant = ss.get("i")
		if inst is Object and is_instance_valid(inst as Object):
			var nv: Variant = (inst as Object).get("nonce")
			if nv != null:
				return String(nv)
	return ""


func is_replay_running() -> bool:
	var rp := _replay_script()
	if rp == null:
		return false
	var rv: Variant = rp.get("running")
	var av: Variant = rp.get("active")
	return (rv != null and bool(rv)) or (av != null and bool(av))


## 是否为客户端傀儡（含 SoloSplit 渲染窗口、回放、联机客机）。指挥链和工事管理器严禁在傀儡端写兵/挖壕，防止 NetWorks stroke id 失步。
func is_sim_client_readonly() -> bool:
	if is_split_window() or is_replay_running():
		return true
	var ns := _net_script()
	if ns != null:
		var is_pup := _has_script_method(ns, "puppet") and bool(ns.call("puppet"))
		var role_v: Variant = ns.get("role")
		var role_i := int(role_v) if role_v != null else 0
		if is_pup or role_i == 2:
			return true
	return false


## P4 联机权限隔离：正确区分 SoloSplit 单机双进程（实际为单机）、回放观战与真实联机客机
func authority_info() -> Dictionary:
	if spectate_lock:
		return {"allowed": false, "mode": "spectate", "label": "纯观战锁定（可解锁）"}
	if is_replay_running():
		return {"allowed": false, "mode": "replay", "label": "回放观战 · 只读"}
	var ss := _split_script()
	var split_joined := is_split_window()
	var split_single := ss != null and _has_script_method(ss, "single_player") and bool(ss.call("single_player"))
	if split_joined:
		return {"allowed": true, "mode": "solo_split", "label": "单机双核 · 指挥权"}
	var ns := _net_script()
	if ns != null:
		var is_pup := _has_script_method(ns, "puppet") and bool(ns.call("puppet"))
		var role_v: Variant = ns.get("role")
		var role_i := int(role_v) if role_v != null else 0
		if (is_pup or role_i == 2) and not split_single:
			return {"allowed": false, "mode": "client", "label": "联机客机观战 · 只读"}
		if role_i == 1:
			return {"allowed": true, "mode": "host", "label": "房主指挥权 · 开启"}
	return {"allowed": true, "mode": "solo", "label": "指挥权限 · 玩家"}


func split_cmd_path() -> String:
	var n := split_nonce()
	if n == "":
		return ""
	return "user://solo_split/%s.mod_cmd" % n


func split_state_path() -> String:
	var n := split_nonce()
	if n == "":
		return ""
	return "user://solo_split/%s.mod_state" % n


func queue_split_cmd(payload: Dictionary) -> bool:
	var fp := split_cmd_path()
	if fp == "":
		return false
	var dir_p := ProjectSettings.globalize_path("user://solo_split")
	DirAccess.make_dir_recursive_absolute(dir_p)
	var cmds: Array = []
	if FileAccess.file_exists(fp):
		var rf := FileAccess.open(fp, FileAccess.READ)
		if rf != null:
			var parsed: Variant = JSON.parse_string(rf.get_as_text())
			rf.close()
			if parsed is Dictionary and (parsed as Dictionary).get("cmds") is Array:
				cmds = (parsed as Dictionary)["cmds"] as Array
	_ipc_cmd_seq += 1
	var entry := payload.duplicate(true)
	entry["seq"] = _ipc_cmd_seq
	entry["ms"] = Time.get_ticks_msec()
	cmds.append(entry)
	if cmds.size() > 32:
		cmds = cmds.slice(cmds.size() - 32)
	var wf := FileAccess.open(fp, FileAccess.WRITE)
	if wf == null:
		return false
	wf.store_string(JSON.stringify({"seq": _ipc_cmd_seq, "cmds": cmds}))
	wf.close()
	return true


func export_split_snapshot() -> Dictionary:
	var out_orders: Array = []
	for o_v in orders:
		if not (o_v is Dictionary):
			continue
		var od := o_v as Dictionary
		var tp_v: Variant = od.get("target_point", Vector3.ZERO)
		var tp := tp_v as Vector3 if tp_v is Vector3 else Vector3.ZERO
		out_orders.append({
			"id": int(od.get("id", 0)),
			"team": int(od.get("team", 0)),
			"type": String(od.get("type", "attack")),
			"type_lbl": String(od.get("type_lbl", "任务")),
			"target_point": [tp.x, tp.y, tp.z],
			"pt_name": String(od.get("pt_name", "")),
			"priority": int(od.get("priority", 100)),
			"mode": String(od.get("mode", "auto")),
			"assigned_platoons": (od.get("assigned_platoons", []) as Array).duplicate(),
			"status": String(od.get("status", "active")),
			"status_msg": String(od.get("status_msg", "")),
			"created_t": float(od.get("created_t", 0.0)),
			"hold_stable_t": float(od.get("hold_stable_t", 0.0)),
			"blocked_notified": bool(od.get("blocked_notified", false)),
			"archived_at": float(od.get("archived_at", -1.0)),
		})
	return {
		"orders": out_orders,
		"pin_map": _pin_map.duplicate(true),
		"next_id": _next_id,
		"spectate_lock": spectate_lock,
	}


func apply_split_snapshot(snap: Dictionary) -> void:
	var new_orders: Array = []
	var ov: Variant = snap.get("orders")
	if ov is Array:
		for d_v in (ov as Array):
			if not (d_v is Dictionary):
				continue
			var d := d_v as Dictionary
			var tp_a: Variant = d.get("target_point")
			var tp := Vector3.ZERO
			if tp_a is Array and (tp_a as Array).size() >= 3:
				tp = Vector3(float((tp_a as Array)[0]), float((tp_a as Array)[1]), float((tp_a as Array)[2]))
			new_orders.append({
				"id": int(d.get("id", 0)),
				"team": int(d.get("team", 0)),
				"type": String(d.get("type", "attack")),
				"type_lbl": String(d.get("type_lbl", "任务")),
				"target_point": tp,
				"pt_name": String(d.get("pt_name", "")),
				"priority": int(d.get("priority", 100)),
				"mode": String(d.get("mode", "auto")),
				"assigned_platoons": (d.get("assigned_platoons", []) as Array).duplicate(),
				"status": String(d.get("status", "active")),
				"status_msg": String(d.get("status_msg", "")),
				"created_t": float(d.get("created_t", 0.0)),
				"hold_stable_t": float(d.get("hold_stable_t", 0.0)),
				"blocked_notified": bool(d.get("blocked_notified", false)),
				"archived_at": float(d.get("archived_at", -1.0)),
			})
	orders = new_orders
	var pm: Variant = snap.get("pin_map")
	if pm is Dictionary:
		_pin_map = (pm as Dictionary).duplicate(true)
	if snap.has("next_id"):
		_next_id = int(snap["next_id"])


func has_authority() -> bool:
	return bool(authority_info().get("allowed", false))


func is_platoon_locked(team: int, pi: int) -> bool:
	return _pin_map.has("%d_%d" % [team, pi])


func order_for_platoon(team: int, pi: int) -> Dictionary:
	var oid := int(_pin_map.get("%d_%d" % [team, pi], 0))
	if oid <= 0:
		return {}
	for o_v in orders:
		if o_v is Dictionary and int((o_v as Dictionary).get("id", 0)) == oid:
			var st := String((o_v as Dictionary).get("status", ""))
			if st == "pending" or st == "active" or st == "blocked":
				return o_v as Dictionary
	return {}


func is_platoon_defending_order(team: int, pi: int) -> bool:
	var od := order_for_platoon(team, pi)
	return not od.is_empty() and String(od.get("type", "")) == "defend"


func _type_label(otype: String) -> String:
	match otype:
		"attack":
			return "进攻"
		"defend":
			return "死守"
		"reinforce":
			return "增援"
		"push":
			return "全线压上"
		_:
			return "任务"


func _platoon_pos(team: int, pi: int) -> Vector3:
	if _ch == null:
		return Vector3.ZERO
	var sqs_v: Variant = _ch.call("platoon_squads", team, pi)
	if not (sqs_v is Array):
		return Vector3.ZERO
	var pv: Variant = _ch.call("_centre_of", sqs_v)
	return pv as Vector3 if pv is Vector3 else Vector3.ZERO


func _platoon_alive_men(team: int, pi: int) -> int:
	if _ch == null:
		return 0
	var sqs_v: Variant = _ch.call("platoon_squads", team, pi)
	if not (sqs_v is Array):
		return 0
	var total := 0
	for sq in (sqs_v as Array):
		if is_instance_valid(sq):
			var mems: Variant = _ch.call("_members_of", sq)
			var lv: Variant = _ch.call("_live", mems) if mems is Array else []
			if lv is Array:
				total += (lv as Array).size()
	return total


func _pick_platoons(team: int, target: Vector3, otype: String, manual_pis: Array) -> Dictionary:
	if _ch == null:
		return {"ok": false, "pis": [], "why": "指挥链未就绪"}
	var all_pis_v: Variant = _ch.call("platoon_ids", team)
	if not (all_pis_v is Array) or (all_pis_v as Array).is_empty():
		return {"ok": false, "pis": [], "why": "该阵营无可用编制排"}
	var all_pis := all_pis_v as Array

	# 1. 手动划片模式：精准锁定勾选的排号
	if not manual_pis.is_empty():
		var picked: Array = []
		for pi_v in manual_pis:
			var pi := int(pi_v)
			if all_pis.has(pi) and _platoon_alive_men(team, pi) > 0:
				picked.append(pi)
		if picked.is_empty():
			return {"ok": false, "pis": [], "why": "所选排号已无存活兵力"}
		return {"ok": true, "pis": picked, "why": ""}

	# 2. 全线压上：抽调所有未死守防区的存活排
	if otype == "push":
		var push_pis: Array = []
		for pi_v in all_pis:
			var pi := int(pi_v)
			if _platoon_alive_men(team, pi) <= 0:
				continue
			if is_platoon_defending_order(team, pi):
				continue
			push_pis.append(pi)
		if push_pis.is_empty():
			return {"ok": false, "pis": [], "why": "无可用全线压上兵力"}
		return {"ok": true, "pis": push_pis, "why": ""}

	# 3. 自动抽调模式：预备/空闲排 -> 非主攻排 -> 距离最近的未死守排
	var cands: Array = []
	var main_pi := -1
	var lm_v: Variant = _ch.get("_last_main")
	if lm_v is Dictionary:
		main_pi = int((lm_v as Dictionary).get(team, -1))
	for pi_v in all_pis:
		var pi := int(pi_v)
		if _platoon_alive_men(team, pi) <= 0:
			continue
		if is_platoon_defending_order(team, pi):
			continue
		var p_v: Variant = _ch.call("_pl", team, pi)
		var pd: Dictionary = p_v as Dictionary if p_v is Dictionary else {}
		var ph := String(pd.get("phase", "IDLE"))
		var tac := int(_ch.call("platoon_tactical_state", team, pi))
		var pos := _platoon_pos(team, pi)
		var d := pos.distance_to(target) if (pos != Vector3.ZERO and target != Vector3.ZERO) else 999.0
		var main_effort := bool(_ch.call("is_main_effort",team,pi)) if _ch.has_method("is_main_effort") else pi == main_pi
		var tier := 2
		if ph == "IDLE" and not is_platoon_locked(team, pi):
			tier = 0
		elif not main_effort and (ph == "HOLD" or tac == 5) and not is_platoon_locked(team, pi):
			tier = 1
		elif main_effort:
			tier = 3
		if otype == "reinforce" and tier >= 2:
			continue
		cands.append({"pi": pi, "tier": tier, "dist": d})

	if cands.is_empty():
		if otype == "reinforce":
			_ch.call("_push_radio", team, "连部", "无空闲预备队可自动抽调，请在任务单中手动指定排号", "warn")
			return {"ok": false, "pis": [], "why": "无空闲预备队"}
		# 兜底：所有排都在忙时仍允许攻/防单抽离最近非死守排
		for pi_v2 in all_pis:
			var pi2 := int(pi_v2)
			if _platoon_alive_men(team, pi2) > 0 and not is_platoon_defending_order(team, pi2):
				var p2 := _platoon_pos(team, pi2)
				cands.append({"pi": pi2, "tier": 4, "dist": p2.distance_to(target) if p2 != Vector3.ZERO else 999.0})
	if cands.is_empty():
		return {"ok": false, "pis": [], "why": "全连已在死守或已无可用兵力"}
	cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["tier"]) != int(b["tier"]):
			return int(a["tier"]) < int(b["tier"])
		return float(a["dist"]) < float(b["dist"])
	)
	return {"ok": true, "pis": [int((cands[0] as Dictionary)["pi"])], "why": ""}


func _unpin_platoon(team: int, pi: int) -> void:
	var pk := "%d_%d" % [team, pi]
	var old_id := int(_pin_map.get(pk, 0))
	_pin_map.erase(pk)
	if old_id <= 0:
		return
	for o_v in orders:
		if not (o_v is Dictionary):
			continue
		var od := o_v as Dictionary
		if int(od.get("id", 0)) != old_id:
			continue
		var arr: Array = od.get("assigned_platoons", [])
		arr.erase(pi)
		if arr.is_empty() and String(od.get("status", "")) in ["pending", "active", "blocked"]:
			od["status"] = "cancelled"
			od["status_msg"] = "兵力已改派他处"
			od["archived_at"] = _now()


func set_spectate_lock(on: bool) -> void:
	spectate_lock = on
	if is_split_window():
		queue_split_cmd({"op": "spectate_lock", "on": on})


func create_order(team: int, otype: String, target: Vector3, manual_pis: Array = [], pt_label: String = "") -> Dictionary:
	if not has_authority():
		return {"ok": false, "why": String(authority_info().get("label", "无权下达任务"))}
	if is_split_window():
		var sent := queue_split_cmd({
			"op": "create_order",
			"team": team,
			"type": otype,
			"target": [target.x, target.y, target.z],
			"manual_pis": manual_pis.duplicate(),
			"pt_label": pt_label,
		})
		if sent:
			return {"ok": true, "queued": true, "id": 0, "pis": manual_pis.duplicate(), "assigned_platoons": manual_pis.duplicate(), "type_lbl": _type_label(otype)}
		return {"ok": false, "why": "战局核心通讯通道未就绪，请稍候重试"}
	if _ch == null or not is_instance_valid(_ch):
		return {"ok": false, "why": "指挥链未启用"}
	var res := _pick_platoons(team, target, otype, manual_pis)
	if not bool(res.get("ok", false)):
		return res
	var pis: Array = res["pis"]
	var pt_nm := pt_label
	if pt_nm == "":
		var pv: Variant = _ch.call("_point_of", target)
		pt_nm = String(pv) if pv != null and String(pv) != "" else "坐标(%d,%d)" % [roundi(target.x), roundi(target.z)]
	var mode_s := "manual" if not manual_pis.is_empty() else "auto"
	var now := _now()
	var oid := _next_id
	_next_id += 1
	var ord := {
		"id": oid,
		"team": team,
		"type": otype,
		"type_lbl": _type_label(otype),
		"target_point": target,
		"pt_name": pt_nm,
		"priority": 100,
		"mode": mode_s,
		"assigned_platoons": pis.duplicate(),
		"status": "pending",
		"status_msg": "下达中…",
		"created_t": now,
		"hold_stable_t": 0.0,
		"blocked_notified": false,
		"archived_at": -1.0,
	}
	orders.append(ord)

	# 安全打断并一键强转进：只有 redeploy_platoon_to 真实成功分配兵力才登记任务单
	var ok_pis: Array = []
	var pl_tags := PackedStringArray()
	for pi_v in pis:
		var pi := int(pi_v)
		if bool(_ch.call("redeploy_platoon_to", team, pi, target, otype)):
			_unpin_platoon(team, pi)
			_pin_map["%d_%d" % [team, pi]] = oid
			ok_pis.append(pi)
			pl_tags.append("%d排" % (pi + 1))
	if ok_pis.is_empty():
		orders.pop_back()
		return {"ok": false, "why": "所选排暂无可调度作战班（或全员已阵亡）"}
	ord["assigned_platoons"] = ok_pis.duplicate()
	ord["status"] = "active"
	ord["status_msg"] = "%s 执行中" % "+".join(pl_tags)

	var tm_s := "蓝方" if team == 0 else ("红方" if team == 1 else "叛军")
	if _ch.has_method("_team_label"):
		tm_s = String(_ch.call("_team_label", team))
	_ch.call("_push_radio", team, "+".join(pl_tags),
		"收到「%s %s」，立刻转进执行" % [ord["type_lbl"], pt_nm],
		"atk" if otype != "defend" else "ok")
	_ch.call("_log_raw", "ORDER #%d %s %s %s -> %s (%s)" % [
		oid, tm_s, ord["type_lbl"], pt_nm, "+".join(pl_tags), mode_s])
	return {"ok": true, "id": oid, "pis": ok_pis, "assigned_platoons": ok_pis, "type_lbl": ord["type_lbl"], "order": ord}


func cancel_order(oid: int) -> void:
	if is_split_window():
		queue_split_cmd({"op": "cancel_order", "oid": oid})
		return
	for o_v in orders:
		if not (o_v is Dictionary):
			continue
		var od := o_v as Dictionary
		if int(od.get("id", 0)) != oid:
			continue
		var st := String(od.get("status", ""))
		if st == "done" or st == "cancelled":
			return
		var tm := int(od.get("team", 0))
		for pi_v in od.get("assigned_platoons", []):
			var pk := "%d_%d" % [tm, int(pi_v)]
			if int(_pin_map.get(pk, 0)) == oid:
				_pin_map.erase(pk)
			if _ch != null:
				_ch.call("release_player_platoon", tm, int(pi_v))
		od["status"] = "cancelled"
		od["status_msg"] = "已撤销，交回自主指挥"
		od["archived_at"] = _now()
		if _ch != null:
			_ch.call("_push_radio", tm, "连部", "任务单 #%d（%s %s）已取消，兵力恢复自主" % [
				oid, String(od.get("type_lbl", "")), String(od.get("pt_name", ""))], "info")
		return


func release_all(team: int = -1) -> void:
	if is_split_window():
		queue_split_cmd({"op": "release_all", "team": team})
		return
	for o_v in orders:
		if not (o_v is Dictionary):
			continue
		var od := o_v as Dictionary
		if team >= 0 and int(od.get("team", -1)) != team:
			continue
		var st := String(od.get("status", ""))
		if st == "pending" or st == "active" or st == "blocked":
			cancel_order(int(od.get("id", 0)))


func reinforce_blocked_order(oid: int) -> Dictionary:
	if is_split_window():
		var sent := queue_split_cmd({"op": "reinforce_blocked", "oid": oid})
		if sent:
			return {"ok": true, "queued": true, "pis": []}
		return {"ok": false, "why": "战局核心通讯通道未就绪"}
	for o_v in orders:
		if not (o_v is Dictionary):
			continue
		var od := o_v as Dictionary
		if int(od.get("id", 0)) == oid:
			var tm := int(od.get("team", 0))
			var tgt: Vector3 = od.get("target_point", Vector3.ZERO)
			var pt_nm := String(od.get("pt_name", ""))
			return create_order(tm, "reinforce", tgt, [], pt_nm)
	return {"ok": false, "why": "任务单不存在"}


func prune_archived() -> void:
	var kept: Array = []
	var arch := []
	for o_v in orders:
		if not (o_v is Dictionary):
			continue
		var st := String((o_v as Dictionary).get("status", ""))
		if st == "done" or st == "cancelled":
			arch.append(o_v)
		else:
			kept.append(o_v)
	if arch.size() > 3:
		arch = arch.slice(arch.size() - 3)
	kept.append_array(arch)
	orders = kept


## P3 闭环tick：检查完成稳固 / 推进受阻 / 兵力耗尽 / 自动释放控制权
func tick(now: float) -> void:
	if _ch == null or not is_instance_valid(_ch) or now < _tick_at:
		return
	var dt := clampf(now - _tick_at, 0.5, 2.0) if _tick_at > 0.0 else 1.0
	_tick_at = now + 1.0

	var changed := false
	for o_v in orders:
		if not (o_v is Dictionary):
			continue
		var od := o_v as Dictionary
		var st := String(od.get("status", ""))
		if st == "done" or st == "cancelled":
			if float(od.get("archived_at", -1.0)) > 0.0 and now - float(od["archived_at"]) > 45.0:
				changed = true
			continue
		var tm := int(od.get("team", 0))
		var oid := int(od.get("id", 0))
		var otype := String(od.get("type", "attack"))
		var tgt: Vector3 = od.get("target_point", Vector3.ZERO)
		var pis: Array = od.get("assigned_platoons", [])

		var live_pis: Array = []
		var any_stalled := false
		var stall_pi := -1
		var min_d := INF
		var any_holding := false
		for pi_v in pis:
			var pi := int(pi_v)
			if _platoon_alive_men(tm, pi) <= 0:
				var pk := "%d_%d" % [tm, pi]
				if int(_pin_map.get(pk, 0)) == oid:
					_pin_map.erase(pk)
				continue
			live_pis.append(pi)
			var tac := int(_ch.call("platoon_tactical_state", tm, pi))
			if tac == TAC_STALLED or tac == TAC_ENTRENCHING:
				any_stalled = true
				stall_pi = pi
			var p_v: Variant = _ch.call("_pl", tm, pi)
			if p_v is Dictionary and String((p_v as Dictionary).get("phase", "")) == "HOLD":
				any_holding = true
			var pp := _platoon_pos(tm, pi)
			if pp != Vector3.ZERO and tgt != Vector3.ZERO:
				min_d = minf(min_d, pp.distance_to(tgt))

		od["assigned_platoons"] = live_pis
		if live_pis.is_empty():
			od["status"] = "blocked"
			od["status_msg"] = "配属排已减员耗尽"
			continue

		var owner := int(_ch.call("_post_owner_near", tgt, 24.0))
		var is_flag := (owner != -9)
		var near_ok := min_d <= 26.0
		var enemy_near := bool(_ch.call("_enemy_within", tm, tgt, 26.0))
		var held_now := (owner == tm) if is_flag else (near_ok and not enemy_near)

		if otype != "defend" and held_now and (any_holding or min_d <= 28.0):
			od["hold_stable_t"] = float(od.get("hold_stable_t", 0.0)) + dt
			od["status"] = "active"
			od["status_msg"] = "已控点稳固 %.0f/10s" % minf(float(od["hold_stable_t"]), 10.0)
			if float(od["hold_stable_t"]) >= 10.0:
				od["status"] = "done"
				od["status_msg"] = "已完成并交还兵力"
				od["archived_at"] = now
				for pi2 in live_pis:
					var pk2 := "%d_%d" % [tm, int(pi2)]
					if int(_pin_map.get(pk2, 0)) == oid:
						_pin_map.erase(pk2)
					_ch.call("release_player_platoon", tm, int(pi2))
				_ch.call("_push_radio", tm, "连部", "任务 #%d（%s %s）已完成，兵力归建自主" % [
					oid, String(od.get("type_lbl", "")), String(od.get("pt_name", ""))], "ok")
				changed = true
			continue
		else:
			od["hold_stable_t"] = 0.0

		if any_stalled or (now - float(od.get("created_t", now)) > 55.0 and min_d > 38.0 and otype != "defend"):
			if st != "blocked":
				od["status"] = "blocked"
				od["status_msg"] = ("%d排推进受阻（就地筑垒）" % (stall_pi + 1)) if stall_pi >= 0 else "推进超时受阻"
				if not bool(od.get("blocked_notified", false)):
					od["blocked_notified"] = true
					var wwho := ("%d排" % (stall_pi + 1)) if stall_pi >= 0 else "连部"
					_ch.call("_push_radio", tm, wwho, "执行「%s %s」受阻，已就地构筑临时阵地，请指示" % [
						String(od.get("type_lbl", "")), String(od.get("pt_name", ""))], "warn")
		else:
			od["status"] = "active"
			if otype == "defend":
				od["status_msg"] = "重点死守防区中" if held_now else "开赴防区布防中"
			else:
				od["status_msg"] = "执行推进中（距目标 %.0fm）" % min_d if min_d < 900.0 else "执行中"

	if changed:
		prune_archived()
