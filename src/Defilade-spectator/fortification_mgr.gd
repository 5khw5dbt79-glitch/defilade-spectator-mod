extends RefCounted
## 据点固定工事 + 自主野战紧急筑垒管理器（依托原版 TrenchNet / TrenchBrush / Fortification）
## 由 command_chain.gd 加载并持有，统一挖掘与工事状态判定，避免状态打架。

const TOOL_WIRE := 1
const TOOL_HMG := 25
const TOOL_SANDBAGS := 58
const FORTIFY_COST := 20.0
const TRENCH_NONE := Vector2i(-9999, -9999)
const FW_KIND_FIRE := 0
const FW_STYLE_ZIGZAG := 0
const FW_STYLE_BAYS := 2

const CMD_HOLD := 2
const CMD_FLANK_L := 4
const CMD_FLANK_R := 5
const CMD_WITHDRAW := 8

const ROLE_SUPPRESS := 0
const ROLE_SMOKE := 1
const ROLE_ASSAULT := 2
const ROLE_RESERVE := 3

const PT_FORT_LEN := 13.0
const PT_FORT_MIN_LEN := 4.5
const PT_FORT_COOLDOWN := 45.0
const PT_FORT_MAX_WORKS := 2
const PT_FORT_HOUSE_R := 32.0
const PT_FORT_RESERVE := 120.0

const DIG_OUTER_MAX := 18.0
const FE_COOLDOWN := 55.0
const FE_CLUSTER_R := 28.0
const FE_MAX_OPEN := 4
const FE_HOLD_SEC := 28.0
const FE_MIN_LEN := 4.5

var _ch: Node = null
var _tr_c: Node = null
var _tr_at := -99.0
var _tb_cls: Script = null
var _rs_cls: Script = null
var _digin_cls: Script = null
var _ps_cls: Script = null
var _cls_paths: Dictionary = {}
var _last_stake_why := ""

var _pt_forts := {}          # "team_gx_gz" -> {at, last_t, strokes, house_done, wire_n, sb_n, hmg_n}
var _pt_ordered_sq := {}     # squad sid -> Vector3（据点施工坐标缓存）
var _fe_active := {}         # squad sid -> {sq, team, pi, at, stroke, until, defending}
var _fe_sq_cd := {}          # squad sid -> 上次触发野战筑垒时间
var _fe_sites := {0: [], 1: [], 2: []}
var _tracked_strokes := {}   # stroke sid -> {"fe": bool, "dug": int, "team": int}
var _owed_seen_at := {}      # Vector2i -> 首次见到 owed/done>=1 的时间
var _audit_trench_at := -99.0

var diag := {
	"pt_trench": 0,
	"pt_dug": 0,
	"pt_house": 0,
	"pt_feat": 0,
	"fe_dug": 0,
	"fe_dug_done": 0,
	"fe_skip_trap": 0,
}


func setup(chain: Node) -> void:
	_ch = chain
	reset()


func reset() -> void:
	_tr_c = null
	_tr_at = -99.0
	_pt_forts.clear()
	_pt_ordered_sq.clear()
	_fe_active.clear()
	_fe_sq_cd.clear()
	_fe_sites = {0: [], 1: [], 2: []}
	_tracked_strokes.clear()
	_owed_seen_at.clear()
	_audit_trench_at = -99.0
	diag["pt_trench"] = 0
	diag["pt_dug"] = 0
	diag["pt_house"] = 0
	diag["pt_feat"] = 0
	diag["fe_dug"] = 0
	diag["fe_dug_done"] = 0
	diag["fe_skip_trap"] = 0


func _now() -> float:
	if _ch != null and is_instance_valid(_ch):
		var tv: Variant = _ch.get("t")
		if tv != null:
			return float(tv)
	return 0.0


func _resolve_script(cls_name: String, fallbacks: Array) -> Script:
	if _cls_paths.is_empty():
		for e in ProjectSettings.get_global_class_list():
			if e is Dictionary:
				var cn := String((e as Dictionary).get("class", ""))
				var cp := String((e as Dictionary).get("path", ""))
				if cn != "" and cp != "":
					_cls_paths[cn] = cp
	var cp_hit := String(_cls_paths.get(cls_name, ""))
	if cp_hit != "" and ResourceLoader.exists(cp_hit):
		var sc0 := load(cp_hit) as Script
		if sc0 != null:
			return sc0
	for fp in fallbacks:
		var ps := String(fp)
		if ResourceLoader.exists(ps):
			var sc1 := load(ps) as Script
			if sc1 != null:
				return sc1
	return null


func _tb_script() -> Script:
	if _tb_cls == null:
		_tb_cls = _resolve_script("TrenchBrush", [
			"res://scripts/world/trench_brush.gd",
			"res://scripts/ai/trench_brush.gd",
			"res://scripts/ui/trench_brush.gd",
			"res://scripts/core/trench_brush.gd",
			"res://scripts/logistics/trench_brush.gd",
			"res://scripts/misc/trench_brush.gd",
		])
	return _tb_cls


func _rs_script() -> Script:
	if _rs_cls == null:
		_rs_cls = _resolve_script("RtsSettings", [
			"res://scripts/core/rts_settings.gd",
			"res://scripts/logistics/rts_settings.gd",
			"res://scripts/ai/rts_settings.gd",
			"res://scripts/world/rts_settings.gd",
			"res://scripts/ui/rts_settings.gd",
			"res://scripts/misc/rts_settings.gd",
		])
	return _rs_cls


func _digin_script() -> Script:
	if _digin_cls == null:
		_digin_cls = _resolve_script("DigIn", [
			"res://scripts/world/dig_in.gd",
			"res://scripts/ai/dig_in.gd",
			"res://scripts/logistics/dig_in.gd",
			"res://scripts/core/dig_in.gd",
			"res://scripts/misc/dig_in.gd",
		])
	return _digin_cls


func _ps_script() -> Script:
	if _ps_cls == null:
		var tr := _trench_net()
		if tr != null:
			var psv: Variant = tr.get("PARAPET_SCRIPT")
			if psv is Script:
				_ps_cls = psv as Script
				return _ps_cls
		_ps_cls = _resolve_script("SandbagParapet", [
			"res://scripts/world/sandbag_parapet.gd",
			"res://scripts/misc/sandbag_parapet.gd",
		])
	return _ps_cls


func _tool_cost(tool_id: int, fallback: float) -> float:
	var rs := _rs_script()
	if rs != null:
		var cv: Variant = rs.call("cost", tool_id)
		if (typeof(cv) == TYPE_INT or typeof(cv) == TYPE_FLOAT) and float(cv) > 0.0:
			return float(cv)
	return fallback


func _trench_net() -> Node:
	var now := _now()
	if _tr_c != null and is_instance_valid(_tr_c):
		return _tr_c
	if now < _tr_at:
		return null
	_tr_at = now + 4.0
	if _ch == null or not is_instance_valid(_ch):
		return null
	var g: Variant = _ch.call("_game")
	if not (g is Node) or not is_instance_valid(g as Object):
		return null
	var tv: Variant = (g as Node).get("trench")
	if tv is Node and is_instance_valid(tv as Object):
		_tr_c = tv as Node
		return _tr_c
	var found: Variant = _ch.call("_find_script_node", g, "trench.gd")
	if found is Node and is_instance_valid(found as Object):
		_tr_c = found as Node
	return _tr_c


## 统一班组施工检测：是否有存活士兵正在执行原版挖掘动作（soldier.digging）
func is_squad_digging(sq: Node) -> bool:
	if _ch == null or not is_instance_valid(sq):
		return false
	var mems: Variant = _ch.call("_members_of", sq)
	if not (mems is Array):
		return false
	var live_v: Variant = _ch.call("_live", mems)
	if not (live_v is Array):
		return false
	for u in (live_v as Array):
		if is_instance_valid(u) and bool((u as Node).get("digging")):
			return true
	return false


## 统一指令保护判定：正在挖壕 / 巩固驻守 / 紧急野战筑垒中的班不被常规推进覆盖
func is_digging_protected(p: Dictionary, sq: Node) -> bool:
	if not is_instance_valid(sq):
		return false
	if is_squad_digging(sq):
		return true
	var sid := sq.get_instance_id()
	if _fe_active.has(sid):
		var rec: Dictionary = _fe_active[sid]
		if _now() < float(rec.get("until", 0.0)) and int(sq.get("cmd")) == CMD_HOLD:
			return true
	if int(sq.get("cmd")) == CMD_HOLD and String(p.get("phase", "")) == "HOLD":
		return true
	return false


func is_field_entrenching_platoon(team: int, pi: int) -> bool:
	var now := _now()
	for sid in _fe_active.keys():
		var rec: Dictionary = _fe_active[sid]
		if int(rec.get("team", -1)) == team and int(rec.get("pi", -1)) == pi:
			if now < float(rec.get("until", 0.0)):
				return true
	return false


func is_field_defending_platoon(team: int, pi: int) -> bool:
	var now := _now()
	for sid in _fe_active.keys():
		var rec: Dictionary = _fe_active[sid]
		if int(rec.get("team", -1)) == team and int(rec.get("pi", -1)) == pi:
			if now < float(rec.get("until", 0.0)) and bool(rec.get("defending", false)):
				return true
	return false


func clear_squad_build_orders(sn: Node, drop_fe: bool = true) -> void:
	if _ch == null or not is_instance_valid(sn):
		return
	var sid := sn.get_instance_id()
	_pt_ordered_sq.erase(sid)
	if drop_fe:
		_fe_active.erase(sid)
	var mems: Variant = _ch.call("_members_of", sn)
	var live_v: Variant = _ch.call("_live", mems) if mems is Array else []
	if live_v is Array:
		for u in (live_v as Array):
			if not is_instance_valid(u):
				continue
			var br: Variant = (u as Node).get("brain")
			if br is Object and is_instance_valid(br as Object):
				if bool((br as Object).get("build_ordered")):
					if int((br as Object).get("stance")) != 0:
						(br as Object).set("stance", 0)
					if (br as Object).has_method("clear_order"):
						(br as Object).call("clear_order", true)


func clear_platoon_build_orders(p: Dictionary) -> void:
	var roles: Dictionary = p.get("roles", {})
	for r in roles.keys():
		var sq: Variant = roles[r]
		if is_instance_valid(sq):
			clear_squad_build_orders(sq as Node, true)


func has_squad_digging_platoon(p: Dictionary) -> bool:
	var roles: Dictionary = p.get("roles", {})
	for r in roles.keys():
		var sq: Variant = roles[r]
		if is_instance_valid(sq) and bool(_ch.call("_has_live", sq)) and is_squad_digging(sq as Node):
			return true
	return false


func nearest_open_work(team: int, center: Vector3, max_r: float) -> Vector3:
	var tr := _trench_net()
	if tr == null or center == Vector3.ZERO:
		return Vector3.INF
	var wv: Variant = tr.get("works")
	if not (wv is Dictionary) or (wv as Dictionary).is_empty() or not tr.has_method("centre_of"):
		return Vector3.INF
	var best_at := Vector3.INF
	var best_d := max_r
	var wd := wv as Dictionary
	for c in wd.keys():
		var ent: Variant = wd[c]
		if not (ent is Dictionary):
			continue
		if int((ent as Dictionary).get("team", -1)) != team:
			continue
		var wp_v: Variant = tr.call("centre_of", c)
		if not (wp_v is Vector3):
			continue
		var wp := wp_v as Vector3
		var d := Vector2(wp.x - center.x, wp.z - center.z).length()
		if d < best_d:
			best_d = d
			best_at = wp
	return best_at


func fort_status_at(team: int, center: Vector3) -> Dictionary:
	var out := {"total": 0, "done": 0, "open": 0, "house": false, "feat": 0}
	if center == Vector3.ZERO or team < 0:
		return out
	var pt_key := "%d_%d_%d" % [team, int(round(center.x / 12.0)), int(round(center.z / 12.0))]
	if not _pt_forts.has(pt_key):
		return out
	var rec: Dictionary = _pt_forts[pt_key]
	var strokes: Array = rec.get("strokes", [])
	out["total"] = strokes.size()
	out["house"] = bool(rec.get("house_done", false))
	out["feat"] = int(rec.get("wire_n", 0)) + int(rec.get("sb_n", 0)) + int(rec.get("hmg_n", 0))
	var tr := _trench_net()
	var st_map: Dictionary = {}
	if tr != null:
		var smv: Variant = tr.get("strokes")
		if smv is Dictionary:
			st_map = smv as Dictionary
	var done_cnt := 0
	for sid_v in strokes:
		var sto: Variant = st_map.get(int(sid_v))
		if sto is Object and is_instance_valid(sto as Object):
			var sp_v: Variant = (sto as Object).get("spans")
			var dug_n := int((sto as Object).call("dug_count")) if (sto as Object).has_method("dug_count") else 0
			if sp_v is PackedVector2Array and (sp_v as PackedVector2Array).size() > 0 and dug_n >= (sp_v as PackedVector2Array).size():
				done_cnt += 1
	out["done"] = done_cnt
	out["open"] = maxi(strokes.size() - done_cnt, 0)
	return out


func _fort_front_dir(team: int, at: Vector3, fallback_tgt: Vector3 = Vector3.ZERO) -> Vector2:
	if _ch != null:
		var foe_v: Variant = _ch.call("_nearest_enemy", team, at)
		if foe_v is Vector3 and (foe_v as Vector3) != Vector3.ZERO:
			var dv := Vector2((foe_v as Vector3).x - at.x, (foe_v as Vector3).z - at.z)
			if dv.length_squared() > 1.0:
				return dv.normalized()
	if fallback_tgt != Vector3.ZERO:
		var dt := Vector2(fallback_tgt.x - at.x, fallback_tgt.z - at.z)
		if dt.length_squared() > 1.0:
			return dt.normalized()
	var g: Variant = _ch.call("_game") if _ch != null else null
	var tb := _tb_script()
	if g is Node and tb != null:
		var ar: Variant = (g as Node).get("arena")
		if ar != null:
			var ef: Variant = tb.call("enemy_front", ar, team)
			if ef is Vector2 and (ef as Vector2).length_squared() > 0.01:
				return (ef as Vector2).normalized()
	return Vector2(1.0, 0.0) if team == 0 else (Vector2(-1.0, 0.0) if team == 1 else Vector2(0.0, -1.0))


func _stake_fire_trench(team: int, mid2: Vector2, y_ref: float, f2: Vector2, length_m: float, style: int, tag_k: String, check_r: float = 12.0, min_len: float = FE_MIN_LEN) -> Dictionary:
	_last_stake_why = ""
	var tr := _trench_net()
	var g: Variant = _ch.call("_game") if _ch != null else null
	if tr == null:
		_last_stake_why = "tr_null"
		return {}
	if not (g is Node):
		_last_stake_why = "game_null"
		return {}
	if not tr.has_method("plan_stroke"):
		_last_stake_why = "no_plan_stroke"
		return {}
	var ar: Variant = (g as Node).get("arena")
	var runs: Variant = tr.get("runs")
	if ar == null:
		_last_stake_why = "arena_null"
		return {}
	if runs == null:
		_last_stake_why = "runs_null"
		return {}
	var half := float(ar.get("half")) if ar.get("half") != null else 300.0
	var tb := _tb_script()
	var digin := _digin_script()
	if tb == null:
		_last_stake_why = "tb_null(%d)" % _cls_paths.size()
		return {}
	var across2 := Vector2(-f2.y, f2.x)
	var mid3 := Vector3(mid2.x, y_ref, mid2.y)
	if digin != null and bool(digin.call("trench_near", runs, mid3, check_r)):
		_last_stake_why = "trench_near"
		return {}
	if tr.has_method("section_near") and (tr.call("section_near", mid3, check_r + 2.0) as Vector2i) != TRENCH_NONE:
		_last_stake_why = "section_near"
		return {}
	var raw := PackedVector2Array([
		mid2 - across2 * (length_m * 0.5),
		mid2 + across2 * (length_m * 0.5),
	])
	var _t_lay0 := Time.get_ticks_usec()
	var line_v: Variant = tb.call("lay_planned", raw, style, f2, tag_k, false, false)
	var _t_lay_ms := float(Time.get_ticks_usec() - _t_lay0) / 1000.0
	if not (line_v is PackedVector2Array):
		_last_stake_why = "lay_bad:%s" % type_string(typeof(line_v))
		return {}
	var _t_ok0 := Time.get_ticks_usec()
	var runs_v: Variant = tb.call("ok_stretches", line_v, FW_KIND_FIRE, tr, runs, half)
	var _t_ok_ms := float(Time.get_ticks_usec() - _t_ok0) / 1000.0
	if not (runs_v is Array):
		_last_stake_why = "runs_bad:%s" % type_string(typeof(runs_v))
		return {}
	var best := PackedVector2Array()
	var best_len := 0.0
	for sub_v in (runs_v as Array):
		if not (sub_v is PackedVector2Array):
			continue
		var sl := float(tb.call("length_of", sub_v))
		if sl > best_len:
			best_len = sl
			best = sub_v as PackedVector2Array
	if best_len < min_len:
		_last_stake_why = "short:%.1f/%d" % [best_len, (runs_v as Array).size()]
		return {}
	var _t_ps0 := Time.get_ticks_usec()
	var sid := int(tr.call("plan_stroke", best, FW_KIND_FIRE, f2, team, {"digin": true}))
	var _t_ps_ms := float(Time.get_ticks_usec() - _t_ps0) / 1000.0
	if _t_lay_ms + _t_ok_ms + _t_ps_ms >= 10.0:
		print("[fort-spike] team=%d tag=%s lay=%.1fms ok=%.1fms plan_stroke=%.1fms len=%.1f" % [
			team, tag_k, _t_lay_ms, _t_ok_ms, _t_ps_ms, best_len
		])
	if sid <= 0:
		_last_stake_why = "plan_sid:%d" % sid
		return {}
	var center2: Vector2 = best[best.size() / 2]
	return {
		"sid": sid,
		"len": best_len,
		"mid": Vector3(center2.x, y_ref, center2.y),
	}


func _is_sq_player_locked(sn: Node) -> bool:
	if not is_instance_valid(sn) or not bool(sn.get("player")):
		return false
	if _ch != null and is_instance_valid(_ch) and _ch.has_method("is_team_delegated"):
		var tm := int(sn.get("team"))
		if bool(_ch.call("is_team_delegated", tm)):
			return false
	return true


func _is_sim_readonly() -> bool:
	if _ch != null and is_instance_valid(_ch) and _ch.has_method("is_sim_readonly"):
		return bool(_ch.call("is_sim_readonly"))
	return false


func _order_squad_dig(sn: Node, work_at: Vector3) -> bool:
	if _ch == null or _is_sim_readonly() or not is_instance_valid(sn) or _is_sq_player_locked(sn):
		return false
	var mems: Variant = _ch.call("_members_of", sn)
	var live_v: Variant = _ch.call("_live", mems) if mems is Array else []
	if not (live_v is Array):
		return false
	var any_sent := false
	for u in (live_v as Array):
		if not is_instance_valid(u):
			continue
		if bool((u as Node).get("digging")):
			continue
		var br: Variant = (u as Node).get("brain")
		if br is Object and is_instance_valid(br as Object) and (br as Object).has_method("order_build_at"):
			(br as Object).call("order_build_at", work_at)
			any_sent = true
	return any_sent


# ------------------------------------------------------------------ 1. 据点固定工事（巩固期）

func fortify_captured_point(p: Dictionary, center: Vector3, is_tick: bool) -> void:
	if _ch == null or _is_sim_readonly() or center == Vector3.ZERO:
		return
	var team := int(p["team"])
	var owner := int(_ch.call("_post_owner_near", center, 22.0))
	if owner != -9 and owner != team:
		return
	var g: Variant = _ch.call("_game")
	var tr := _trench_net()
	if not (g is Node) or tr == null or not tr.has_method("plan_stroke"):
		return
	var ar: Variant = (g as Node).get("arena")
	if ar == null:
		return
	var now := _now()
	var pt_key := "%d_%d_%d" % [team, int(round(center.x / 12.0)), int(round(center.z / 12.0))]
	if not _pt_forts.has(pt_key):
		_pt_forts[pt_key] = {
			"at": center, "last_t": -999.0, "strokes": [],
			"house_done": false, "wire_n": 0, "sb_n": 0, "hmg_n": 0,
		}
	var rec: Dictionary = _pt_forts[pt_key]
	var urgent := bool(_ch.call("_is_behind", team))
	var strokes: Array = rec["strokes"]
	var f2 := _fort_front_dir(team, center)
	var across2 := Vector2(-f2.y, f2.x)

	# 1) 沙袋外圈 (11.5~18m) 散兵壕
	var max_works := 1 if urgent else PT_FORT_MAX_WORKS
	var cd_need := 12.0 if not is_tick else PT_FORT_COOLDOWN
	if strokes.size() < max_works and (now - float(rec["last_t"])) >= cd_need \
			and not (urgent and bool(_ch.call("_enemy_within", team, center, 28.0))):
		var c2 := Vector2(center.x, center.z)
		var offs := [
			Vector2(0.0, 14.5),
			Vector2(10.5, 11.5),
			Vector2(-10.5, 11.5),
			Vector2(0.0, 20.0),
			Vector2(15.0, 5.0),
			Vector2(-15.0, 5.0),
			Vector2(0.0, -12.0),
		]
		var style := FW_STYLE_ZIGZAG if strokes.is_empty() else FW_STYLE_BAYS
		var staked_ok := false
		for off_i in offs.size():
			var ov: Vector2 = offs[off_i]
			var mid2 := c2 + f2 * ov.y + across2 * ov.x
			var res := _stake_fire_trench(team, mid2, center.y, f2, PT_FORT_LEN, style, "ptfort_%s_%d" % [pt_key, off_i], 12.0, PT_FORT_MIN_LEN)
			if not res.is_empty():
				var sid := int(res["sid"])
				strokes.append(sid)
				_tracked_strokes[sid] = {"fe": false, "dug": 0, "team": team}
				rec["last_t"] = now
				diag["pt_trench"] = int(diag["pt_trench"]) + 1
				var ptnm := String(_ch.call("_point_of", center))
				_ch.call("_log_raw", "FORT trench team=%d %s stroke=%d len=%.1f" % [team, ptnm, sid, float(res["len"])])
				staked_ok = true
				break
		if not staked_ok:
			rec["last_t"] = now - (PT_FORT_COOLDOWN - 10.0)
			var ptnm_f := String(_ch.call("_point_of", center))
			_ch.call("_log_raw", "FORT skip team=%d %s why=%s" % [team, ptnm_f, _last_stake_why])

	if urgent:
		return

	var net: Variant = _ch.call("_supply_net")
	if not (net is Node) or not ((net as Node).has_method("balance") and (net as Node).has_method("spend")):
		return
	var net_n := net as Node
	var bal := float(net_n.call("balance", team))

	# 2) 据点旁己方驻守房屋沙袋筑垒（game.fortify_building）
	if not bool(rec["house_done"]) and bal >= PT_FORT_RESERVE + FORTIFY_COST and (g as Node).has_method("fortify_building"):
		var blds_v: Variant = ar.get("buildings")
		var forts_v: Variant = (g as Node).get("forts")
		if blds_v is Array:
			var best_b: Variant = null
			var best_bd := PT_FORT_HOUSE_R
			for b_v in (blds_v as Array):
				if b_v == null or not is_instance_valid(b_v as Object):
					continue
				var bo := b_v as Object
				if bool(bo.get("fallen")):
					continue
				var rv: Variant = bo.get("rect")
				if not (rv is Rect2):
					continue
				var bc2 := (rv as Rect2).get_center()
				var bpos := Vector3(bc2.x, center.y, bc2.y)
				var d_pt := bpos.distance_to(center)
				if d_pt > PT_FORT_HOUSE_R:
					continue
				var already := false
				if forts_v is Array:
					for fv in (forts_v as Array):
						if fv is Object and is_instance_valid(fv as Object) and (fv as Object).get("building") == b_v:
							already = true
							break
				if already:
					continue
				var manned := false
				var sv_f: Variant = (g as Node).get("soldiers")
				if sv_f is Array:
					for u_v in (sv_f as Array):
						if not (u_v is Node3D) or not is_instance_valid(u_v as Object):
							continue
						var un := u_v as Node
						if int(un.get("team")) != team or bool(un.get("dead")) or bool(un.get("retired")):
							continue
						var upos := (u_v as Node3D).global_position
						if (bo.has_method("contains") and bool(bo.call("contains", upos))) or upos.distance_to(bpos) <= 18.0:
							manned = true
							break
				if manned and d_pt < best_bd:
					best_bd = d_pt
					best_b = b_v
			if best_b != null and bool(net_n.call("spend", team, FORTIFY_COST)):
				(g as Node).call("fortify_building", best_b, team)
				rec["house_done"] = true
				bal -= FORTIFY_COST
				diag["pt_house"] = int(diag["pt_house"]) + 1
				_ch.call("_log_raw", "FORT house team=%d %s" % [team, String(_ch.call("_point_of", center))])

	# 3) 沙袋射孔 / 铁丝网 / 重机枪位升级
	if bal < PT_FORT_RESERVE or strokes.is_empty():
		return
	var st_map_v: Variant = tr.get("strokes")
	if not (st_map_v is Dictionary):
		return
	var st_map := st_map_v as Dictionary
	var tb2 := _tb_script()
	var ps := _ps_script()
	var sb_cost := _tool_cost(TOOL_SANDBAGS, 8.0)
	var wire_cost := _tool_cost(TOOL_WIRE, 6.0)
	var hmg_cost := _tool_cost(TOOL_HMG, 25.0)
	for sid_v in strokes:
		var st_v: Variant = st_map.get(int(sid_v))
		if not (st_v is Object) or not is_instance_valid(st_v as Object):
			continue
		var sto := st_v as Object
		var st_line_v: Variant = sto.get("line")
		var st_arc_v: Variant = sto.get("arc")
		var st_spans_v: Variant = sto.get("spans")
		if not (st_line_v is PackedVector2Array) or not (st_arc_v is PackedFloat32Array) or not (st_spans_v is PackedVector2Array):
			continue
		var st_arc := st_arc_v as PackedFloat32Array
		var st_spans := st_spans_v as PackedVector2Array
		if st_arc.size() < 2 or st_spans.is_empty():
			continue
		var dug_n := int(sto.call("dug_count")) if sto.has_method("dug_count") else 0
		var st_mid2: Vector2 = (st_line_v as PackedVector2Array)[0]
		if tb2 != null:
			var qv: Variant = tb2.call("point_at", st_line_v, st_arc, st_arc[st_arc.size() - 1] * 0.5, 0.0)
			if qv is Vector2:
				st_mid2 = qv as Vector2
		var st_mid3 := Vector3(st_mid2.x, center.y, st_mid2.y)
		if dug_n >= st_spans.size() and int(rec["sb_n"]) < 2 and bal >= PT_FORT_RESERVE + sb_cost \
				and tr.has_method("stake_sandbags") and ps != null:
			var ps_on: Variant = ps.get("enabled")
			if ps_on == null or bool(ps_on):
				var fit_v: Variant = ps.call("fit", g, st_mid3)
				if fit_v is Dictionary and bool((fit_v as Dictionary).get("ok", false)) and bool(net_n.call("spend", team, sb_cost)):
					var sbc := tr.call("stake_sandbags", st_mid3, team) as Vector2i
					if sbc == TRENCH_NONE:
						if net_n.has_method("credit"):
							net_n.call("credit", team, sb_cost)
					else:
						rec["sb_n"] = int(rec["sb_n"]) + 1
						bal -= sb_cost
						diag["pt_feat"] = int(diag["pt_feat"]) + 1
		if int(rec["wire_n"]) < 2 and bal >= PT_FORT_RESERVE + wire_cost \
				and tr.has_method("cell_of") and tr.has_method("can_place_job") and tr.has_method("plan_job"):
			for lat in [-3.8, 3.8]:
				if int(rec["wire_n"]) >= 2 or bal < PT_FORT_RESERVE + wire_cost:
					break
				var wpos := st_mid3 + Vector3(f2.x, 0.0, f2.y) * 4.5 + Vector3(across2.x, 0.0, across2.y) * float(lat)
				var wc := tr.call("cell_of", wpos) as Vector2i
				if bool(tr.call("can_place_job", wc, "wire")) and bool(net_n.call("spend", team, wire_cost)):
					if bool(tr.call("plan_job", wc, "wire", team)):
						rec["wire_n"] = int(rec["wire_n"]) + 1
						bal -= wire_cost
						diag["pt_feat"] = int(diag["pt_feat"]) + 1
					elif net_n.has_method("credit"):
						net_n.call("credit", team, wire_cost)
		if dug_n >= 1 and int(rec["hmg_n"]) < 1 and bal >= PT_FORT_RESERVE + 40.0 + hmg_cost \
				and tr.has_method("cell_of") and tr.has_method("can_place_job") and tr.has_method("plan_job"):
			for hpos in [st_mid3, st_mid3 - Vector3(f2.x, 0.0, f2.y) * 3.0]:
				var hc := tr.call("cell_of", hpos) as Vector2i
				if bool(tr.call("can_place_job", hc, "hmg")) and bool(net_n.call("spend", team, hmg_cost)):
					if bool(tr.call("plan_job", hc, "hmg", team)):
						rec["hmg_n"] = int(rec["hmg_n"]) + 1
						bal -= hmg_cost
						diag["pt_feat"] = int(diag["pt_feat"]) + 1
						break
					elif net_n.has_method("credit"):
						net_n.call("credit", team, hmg_cost)


func assign_point_diggers(p: Dictionary, center: Vector3) -> void:
	if _ch == null or center == Vector3.ZERO:
		return
	var team := int(p["team"])
	var work_at := nearest_open_work(team, center, 28.0)
	if work_at == Vector3.INF:
		return
	var roles: Dictionary = p.get("roles", {})
	var builder: Node = null
	for r_pref in [ROLE_RESERVE, ROLE_SUPPRESS, ROLE_SMOKE]:
		var cand: Variant = roles.get(r_pref)
		if not is_instance_valid(cand) or not bool(_ch.call("_has_live", cand)):
			continue
		var sn := cand as Node
		if bool(_ch.call("_has_engineer", sn)):
			builder = sn
			break
		if builder == null:
			builder = sn
	if builder == null or _is_sq_player_locked(builder):
		return
	var sid := builder.get_instance_id()
	var prev_v: Variant = _pt_ordered_sq.get(sid)
	if prev_v is Vector3 and (prev_v as Vector3).distance_to(work_at) < 2.0:
		return
	if _order_squad_dig(builder, work_at):
		_pt_ordered_sq[sid] = work_at


# ------------------------------------------------------------------ 2. 自主野战紧急筑垒 (STALLED -> ENTRENCHING -> DEFENDING)

func _sq_avg_hp(sq: Node) -> float:
	if _ch == null:
		return 100.0
	var v: Variant = _ch.call("_avg_hp", sq)
	return float(v) if v != null else 100.0


func _threat_bearing(team: int, sq: Node, sq_pos: Vector3, target: Vector3) -> Vector2:
	# 优先取正在压制该班的敌军坐标，确保临时散兵壕正对火力来源而非行军方向
	var pin_v: Variant = sq.get("enemy_pinned")
	if pin_v is Array and not (pin_v as Array).is_empty():
		var best_p := Vector3.ZERO
		var best_d := INF
		for ev in (pin_v as Array):
			if ev is Node3D and is_instance_valid(ev as Object):
				var ep := (ev as Node3D).global_position
				var d := ep.distance_to(sq_pos)
				if d < best_d:
					best_d = d
					best_p = ep
		if best_p != Vector3.ZERO:
			var dv := Vector2(best_p.x - sq_pos.x, best_p.z - sq_pos.z)
			if dv.length_squared() > 1.0:
				return dv.normalized()
	return _fort_front_dir(team, sq_pos, target)


func _foes_behind(team: int, sq_pos: Vector3, fwd2: Vector2) -> int:
	if _ch == null:
		return 0
	var fv: Variant = _ch.call("_foe_pos", team)
	if not (fv is PackedVector3Array):
		return 0
	var rear := 0
	for fp in (fv as PackedVector3Array):
		var v2 := Vector2(fp.x - sq_pos.x, fp.z - sq_pos.z)
		var d := v2.length()
		if d > 1.0 and d <= 90.0 and v2.normalized().dot(fwd2) < -0.35:
			rear += 1
	return rear


func _open_fe_count(team: int) -> int:
	var now := _now()
	var cnt := 0
	for sid in _fe_active.keys():
		var rec: Dictionary = _fe_active[sid]
		if int(rec.get("team", -1)) == team and now < float(rec.get("until", 0.0)):
			cnt += 1
	return cnt


func _near_fe_site(team: int, pos: Vector3) -> bool:
	var now := _now()
	var arr: Array = _fe_sites.get(team, [])
	var kept: Array = []
	var hit := false
	for ent in arr:
		if not (ent is Dictionary) or now - float((ent as Dictionary).get("at_t", 0.0)) > 90.0:
			continue
		kept.append(ent)
		var p3: Vector3 = (ent as Dictionary).get("pos", Vector3.ZERO)
		if p3.distance_to(pos) < FE_CLUSTER_R:
			hit = true
	_fe_sites[team] = kept
	return hit


func _squad_class_trench_spec(sq: Node, role_k: int) -> Dictionary:
	# 工兵班：长双段掩体；机枪/压制班：中等射界位；普通步兵：短距离单段散兵坑
	if _ch != null and bool(_ch.call("_has_engineer", sq)):
		return {"len": 13.0, "style": FW_STYLE_BAYS, "ahead": 2.0}
	if role_k == ROLE_SUPPRESS:
		return {"len": 10.5, "style": FW_STYLE_ZIGZAG, "ahead": 3.0}
	return {"len": 8.5, "style": FW_STYLE_ZIGZAG, "ahead": 1.5}


## 定期巡检原版工事状态（仅权威端）：
## 1. 清理「已挖完(dug==1)但 works 键仍残留」的幽灵黄线（例如前哨站交通壕挖好仍显示未挖）
## 2. 冲刷卡在 owed/done>=1.0 超过 3.5 秒的结算队列，防止挖掘机一直挂机等待
func _audit_trench_works(tr: Node, now: float) -> void:
	if tr == null or _is_sim_readonly() or now < _audit_trench_at:
		return
	_audit_trench_at = now + 2.0
	var wv: Variant = tr.get("works")
	var smv: Variant = tr.get("strokes")
	if not (wv is Dictionary):
		return
	var works_d := wv as Dictionary
	var st_map: Dictionary = smv as Dictionary if smv is Dictionary else {}
	# 1. 清除已挖完但残留黄线的 stroke section 幽灵键
	var cleared_ghost := 0
	if not st_map.is_empty():
		var ghost_keys: Array = []
		for k_v in works_d.keys():
			if not (k_v is Vector2i):
				continue
			var ck := k_v as Vector2i
			if ck.x < 1000000 or ck.x >= 2000000:
				continue
			var st_obj: Variant = st_map.get(ck.x - 1000000)
			if not (st_obj is Object) or not is_instance_valid(st_obj as Object):
				ghost_keys.append(ck)
				continue
			var dug_arr_v: Variant = (st_obj as Object).get("dug")
			if dug_arr_v is PackedByteArray:
				var da := dug_arr_v as PackedByteArray
				if ck.y >= 0 and ck.y < da.size() and da[ck.y] == 1:
					ghost_keys.append(ck)
		for gk_v in ghost_keys:
			var gk := gk_v as Vector2i
			works_d.erase(gk)
			if tr.has_method("_mark_staked"):
				tr.call("_mark_staked", gk, false)
			_owed_seen_at.erase(gk)
			cleared_ghost += 1
		if cleared_ghost > 0 and _ch != null:
			_ch.call("_log_raw", "FORT ghost_cleared=%d (已挖完但残留黄线)" % cleared_ghost)
	# 2. 冲刷卡在 owed 或 done>=1.0 超过 3.5 秒的结算任务（避免挖掘机挂机）
	var need_flush := false
	var live_owed := {}
	for k_v in works_d.keys():
		if not (k_v is Vector2i):
			continue
		var ck := k_v as Vector2i
		var ent_v: Variant = works_d[ck]
		if not (ent_v is Dictionary):
			continue
		var ent := ent_v as Dictionary
		var stuck_done := ent.has("owed") or float(ent.get("done", 0.0)) >= 1.0
		if not stuck_done:
			continue
		live_owed[ck] = true
		if not _owed_seen_at.has(ck):
			_owed_seen_at[ck] = now
		elif now - float(_owed_seen_at[ck]) >= 3.5:
			need_flush = true
	for ok_v in _owed_seen_at.keys():
		if not live_owed.has(ok_v):
			_owed_seen_at.erase(ok_v)
	if not need_flush:
		var qv: Variant = tr.get("_dig_owed")
		if qv is Array and not (qv as Array).is_empty():
			need_flush = true
	if need_flush and tr.has_method("finish_owed"):
		var flushed := bool(tr.call("finish_owed"))
		if flushed and _ch != null:
			_ch.call("_log_raw", "FORT flush_owed=ok (防挖掘机卡结算挂机)")


## 维护中的野战紧急筑垒，并检测「推进受阻 / 远离被遗忘」的班是否转入就地挖壕
func tick_field_entrench() -> void:
	if _is_sim_readonly():
		return
	var now := _now()
	var tr := _trench_net()
	_audit_trench_works(tr, now)
	var st_map: Dictionary = {}
	if tr != null:
		var smv: Variant = tr.get("strokes")
		if smv is Dictionary:
			st_map = smv as Dictionary
	for sid in _fe_active.keys():
		var rec: Dictionary = _fe_active[sid]
		var sq_v: Variant = rec.get("sq")
		if not is_instance_valid(sq_v) or not bool(_ch.call("_has_live", sq_v)):
			_fe_active.erase(sid)
			continue
		var sn := sq_v as Node
		if _is_sq_player_locked(sn) or now >= float(rec.get("until", 0.0)) or int(sn.get("cmd")) == CMD_WITHDRAW:
			clear_squad_build_orders(sn, true)
			continue
		var stroke_id := int(rec.get("stroke", 0))
		if stroke_id > 0 and not bool(rec.get("defending", false)) and st_map.has(stroke_id):
			var sto: Variant = st_map[stroke_id]
			if sto is Object and is_instance_valid(sto as Object):
				var sp_v: Variant = (sto as Object).get("spans")
				var dug_n := int((sto as Object).call("dug_count")) if (sto as Object).has_method("dug_count") else 0
				if sp_v is PackedVector2Array and dug_n >= (sp_v as PackedVector2Array).size():
					rec["defending"] = true
					_fe_active[sid] = rec
	for sid_t in _tracked_strokes.keys():
		if not st_map.has(int(sid_t)):
			continue
		var sto_t: Variant = st_map[int(sid_t)]
		if not (sto_t is Object) or not is_instance_valid(sto_t as Object) or not (sto_t as Object).has_method("dug_count"):
			continue
		var dn := int((sto_t as Object).call("dug_count"))
		var tr_rec: Dictionary = _tracked_strokes[sid_t]
		var prev_dn := int(tr_rec.get("dug", 0))
		if dn > prev_dn:
			var diff := dn - prev_dn
			tr_rec["dug"] = dn
			_tracked_strokes[sid_t] = tr_rec
			var is_fe_t := bool(tr_rec.get("fe", false))
			if is_fe_t:
				diag["fe_dug_done"] = int(diag["fe_dug_done"]) + diff
			else:
				diag["pt_dug"] = int(diag["pt_dug"]) + diff
			if prev_dn == 0 and _ch != null:
				_ch.call("_log_raw", "%s dug team=%d stroke=%d secs=%d" % [
					"FE" if is_fe_t else "FORT", int(tr_rec.get("team", -1)), int(sid_t), dn])


## 对已判定为 STALLED 的排做逐班差异化评估：仅合适且安全的班才就地构筑临时阵地
func evaluate_stalled_platoon(p: Dictionary) -> int:
	if _ch == null or _is_sim_readonly():
		return 0
	var team := int(p["team"])
	if bool(_ch.call("_is_behind", team, 10.0)):
		return 0
	var ls_v: Variant = _ch.get("_ls_on")
	if ls_v is Dictionary and bool((ls_v as Dictionary).get(team, false)):
		return 0
	var pi := int(p["pi"])
	var tgt: Vector3 = p.get("target", Vector3.ZERO)
	if tgt == Vector3.ZERO or String(p.get("phase", "")) != "GO":
		return 0
	if bool(p.get("capturing", false)):
		return 0
	if _open_fe_count(team) >= FE_MAX_OPEN:
		return 0
	var tr := _trench_net()
	if tr == null:
		return 0

	var now := _now()
	var roles: Dictionary = p.get("roles", {})
	var started := 0
	for r in [ROLE_ASSAULT, ROLE_SUPPRESS, ROLE_RESERVE, ROLE_SMOKE]:
		if _open_fe_count(team) + started >= FE_MAX_OPEN:
			break
		var sq_v: Variant = roles.get(r)
		if not is_instance_valid(sq_v) or not bool(_ch.call("_has_live", sq_v)):
			continue
		var sn := sq_v as Node
		if _is_sq_player_locked(sn):
			continue
		var rc_t := int(_ch.call("_rc_busy_task", sn))
		if rc_t == 1 or rc_t == 5 or rc_t == 14:
			continue
		var cm := int(sn.get("cmd"))
		# 正在侧翼包抄 / 撤退 / 拖救 / 已挖壕 的班不强行按回原地挖坑
		if cm == CMD_FLANK_L or cm == CMD_FLANK_R or cm == CMD_WITHDRAW:
			continue
		if bool(_ch.call("_rescuing", sn)) or is_digging_protected(p, sn):
			continue
		var sid := sn.get_instance_id()
		if _fe_active.has(sid):
			continue
		if now - float(_fe_sq_cd.get(sid, -999.0)) < FE_COOLDOWN:
			continue
		var pos_v: Variant = _ch.call("_node_pos", sn)
		if not (pos_v is Vector3) or (pos_v as Vector3) == Vector3.ZERO:
			continue
		var sq_pos := pos_v as Vector3
		# 离据点圈过近或突击近点(<45m)或 CQB 接脸时不原地拿铲子，避免停在点外不动
		var min_fe_r := 45.0 if int(r) == ROLE_ASSAULT else 22.0
		if sq_pos.distance_to(tgt) <= min_fe_r or bool(_ch.call("_enemy_within", team, sq_pos, 16.0)):
			continue
		if _near_fe_site(team, sq_pos):
			continue

		var mems: Variant = _ch.call("_members_of", sn)
		var live_v: Variant = _ch.call("_live", mems) if mems is Array else []
		var live_n := (live_v as Array).size() if live_v is Array else 0
		var avg_hp := _sq_avg_hp(sn)
		var fwd2 := _threat_bearing(team, sn, sq_pos, tgt)

		# 残余兵力班（<=2人或残血）或遭双面夹击时：不强挖，仅双面夹击才撤离，否则不强锁 CMD_HOLD
		var rear_foes := _foes_behind(team, sq_pos, fwd2)
		if (rear_foes >= 2 and live_n <= 3) or live_n <= 2 or avg_hp < 32.0:
			diag["fe_skip_trap"] = int(diag["fe_skip_trap"]) + 1
			if rear_foes >= 2:
				_ch.call("_commit_squad_command", _ch.call("_make_order", p, sn, CMD_WITHDRAW, sq_pos, 2, -1, -1, 6.0))
			_fe_sq_cd[sid] = now
			continue

		var spec := _squad_class_trench_spec(sn, int(r))
		var across2 := Vector2(-fwd2.y, fwd2.x)
		var ah := float(spec["ahead"])
		var try_mids := [
			Vector2(sq_pos.x, sq_pos.z) + fwd2 * ah,
			Vector2(sq_pos.x, sq_pos.z) + fwd2 * maxf(ah - 2.0, 2.5) + across2 * 6.5,
			Vector2(sq_pos.x, sq_pos.z) + fwd2 * maxf(ah - 2.0, 2.5) - across2 * 6.5,
			Vector2(sq_pos.x, sq_pos.z) - fwd2 * 3.0,
		]
		var res := {}
		var whys := PackedStringArray()
		for mid2 in try_mids:
			res = _stake_fire_trench(team, mid2, sq_pos.y, fwd2, float(spec["len"]), int(spec["style"]), "fe_%d_%d_%d" % [team, sid, int(now)], 10.0, FE_MIN_LEN)
			if not res.is_empty():
				break
			whys.append(_last_stake_why)
		if res.is_empty():
			# 地形不让挖时只记冷却继续原战术任务，不再强行锁死 CMD_HOLD 10 秒造成原地罚站
			_fe_sq_cd[sid] = now
			_ch.call("_log_raw", "FE skip_terrain team=%d %d排 squad=%s why=%s" % [team, pi + 1, String(sn.name), ",".join(whys)])
			continue

		var work_mid: Vector3 = res["mid"]
		var fe_sid := int(res["sid"])
		_fe_active[sid] = {
			"sq": sn, "team": team, "pi": pi,
			"at": work_mid, "stroke": fe_sid,
			"until": now + FE_HOLD_SEC, "defending": false,
		}
		_tracked_strokes[fe_sid] = {"fe": true, "dug": 0, "team": team}
		_fe_sq_cd[sid] = now
		var s_arr: Array = _fe_sites.get(team, [])
		s_arr.append({"pos": work_mid, "at_t": now})
		_fe_sites[team] = s_arr
		_ch.call("_commit_squad_command", _ch.call("_make_order", p, sn, CMD_HOLD, work_mid, 2, 2, -1, FE_HOLD_SEC))
		_order_squad_dig(sn, work_mid)
		diag["fe_dug"] = int(diag["fe_dug"]) + 1
		started += 1
		_ch.call("_log_raw", "FE entrench team=%d %d排 squad=%s stroke=%d len=%.1f" % [
			team, pi + 1, String(sn.name), fe_sid, float(res["len"])])
	return started
