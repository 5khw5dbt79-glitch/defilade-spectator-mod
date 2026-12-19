extends RefCounted
## Defilade 观战对话系统 · 逻辑层（V2 / P2）
##
## 职责：检测战斗事件 → 按性格/家庭/情绪筛台词 → 去重与冷却 → 输出气泡请求
## 不做渲染，不改任何游戏状态，只读取原生字段。
##
## 玩家/HUD 用法：
##   var dlg = load("res://Defilade-spectator/dialogue_manager.gd").new()
##   var reqs = dlg.tick(units, vehicles, delta, game.surrender, game)
##   for r in reqs: hud.show_line(r["unit"], r["text"], r["pool"], r["prio"])

const DATA = preload("res://Defilade-spectator/dialogue_data.gd")
const MAP_INTEL = preload("res://Defilade-spectator/map_intel.gd")

const LINE_COOL := 120.0     # 同句全局冷却
const UNIT_MEM := 8          # 单兵最近 8 句不重复
const TEAM_MEM := 20         # 全队最近 20 句不重复
const TAG_COOL := 60.0       # 同一语义标签的冷却（只作用于日常类）
const UNIT_COOL := 7.0
const SCORE_CAP := 150.0      # 单方票数上限
const LEAD_PROGRESS := 0.30   # 领先方至少拿到上限的 30%（45 票）才开口
const LEAD_DIFF := 0.20       # 票差至少达到上限的 20%（30 票）才开口
const LEAD_COOL := 60.0
const FATIGUE_AT := 180.0
const SPOT_RANGE := 40.0
const MATE_RANGE := 45.0
const LOSS_RANGE := 35.0
const TANK_RANGE := 45.0
# 群体事件同类静音：一发炮弹炸倒一片时，只让第一个人抢到气泡名额
const EVT_SILENT := {
	"BLAST": 5.0, "ROCKET": 5.0, "TANK": 5.0, "AIR": 6.0, "SPOTTED": 6.0,
	"THROW": 4.0, "RPG_FIRE": 4.0, "DEMO": 5.0, "DIG": 6.0, "THROW_SMOKE": 4.0,
	"SUP": 4.5, "FATIGUE": 18.0,
	"CMD_COMPANY": 20.0, "CMD_PLATOON": 12.0, "CMD_SUCCESSION": 10.0
}
# 全图单场只播一次（煽情类，避免第二个兵复读同一句）
const ONCE_POOLS := ["HOME", "LASTWORDS"]
const TPL_RATE := 0.40   # 高频池里 40% 走动态模板
const ROLE_RATE := 0.30  # 职位专属命中率
# 只对日常类做语义冷却；紧急事件不受限，否则炮击后 60 秒不能喊倒地
const TAG_COOL_POOLS := ["IDLE", "TICS", "ENV", "HOME", "FATIGUE"]

var _enabled := true
var _t := 0.0
var _prof := {}
var _said := {}
var _stats := {}
var _sur: Variant = null
var _game: Node = null
var _blasts: Array = []
var _home_at := 25.0
var _env_at := 30.0
var _idle_at := 7.0
var _march_at := 35.0      # 赶路池独立冷却（与 _idle_at 互不抢名额）
var _guard_at := 45.0      # 蹲守池独立冷却
var _dt := 0.16            # 本帧步长，_track 里累计移动/静止时长用
var _over := false
var _over_at := -1.0
var _relief_at := -1.0
var _pair_at := 22.0
var _pair_cool := 0.0
var _pair_done := {}
var _spot_team_at := {}
var _cmd_team := {}
var _co_cmd_at := {}
var _pl_cmd_at := {}
var _veh_team_at := {}
var _conq: Node = null
var _conq_at := -99.0
var _posts_c: Array = []       # 据点节点缓存（capture_post.gd，读 letter 得 A/B/C）
var _posts_at := -99.0
var _lead_cool := -999.0
var _bags := {}
var _bag_last := {}
var _evt_at := {}
var _once_all := {}
var _live_cache: Array = []
var _live_at := -999.0
var _air_at := 60.0
var _drone_on := false       # 手动开关（HUD 里 F11）
var _drone_ok := false       # 实际是否可用：手动开 或 战场检测到
var _drone_chk := 0.0
var _team_c: Dictionary = {}
var _ne_cache: Dictionary = {}
var _mate_cache: Dictionary = {}
var _team_mem: Dictionary = {}
var _live_by_team: Dictionary = {0: [], 1: [], 2: []}
var _pool_index: Dictionary = {}
var _pool_emo_sets: Dictionary = {}
var _top_rank_uid: Dictionary = {}
var _co_uid: Dictionary = {}
var _pl_uid_set: Dictionary = {}   # uid -> plat_idx（排长集合）
var _prev_co_uid: Dictionary = {}
var _prev_pl_uids: Dictionary = {} # team -> {plat_idx: uid}
var _living := 0
var _living_prev := 0
var _chain_ck := false        # command_chain 是否接管军官频道
var _chain_ck_at := -999.0
var _sig_hooked := {}         # unit instance_id -> true（已挂载原版事件信号）
var _sig_queue: Array = []    # 信号回调缓存队列，tick() 内统一出队推动对话
var _map_info: Dictionary = {}
var _map_at := -999.0


func _init() -> void:
	_build_pool_index()


func _build_pool_index() -> void:
	if not _pool_index.is_empty():
		return
	for pool_k in DATA.POOL_META.keys():
		var meta: Dictionary = DATA.POOL_META[pool_k]
		var em_s := String(meta.get("emo", ""))
		if em_s != "":
			var d_em := {}
			for tok in em_s.split(","):
				d_em[tok] = true
			_pool_emo_sets[String(pool_k)] = d_em
	for pool_k in DATA.POOLS.keys():
		var arr: Array = DATA.POOLS[pool_k]
		var idx_arr: Array = []
		for row in arr:
			var r: Array = row
			if r.size() < 3:
				continue
			var es := String(r[2])
			var eset := {}
			if es != "":
				for et in es.split(","):
					eset[et] = true
			var fs := String(r[3]) if r.size() >= 4 else ""
			var fset := {}
			if fs != "" and fs != "ALL":
				for ft in fs.split(","):
					fset[ft] = true
			idx_arr.append({"row": r, "emo": eset, "fam": fset})
		_pool_index[String(pool_k)] = idx_arr


var _ph_re: RegEx = null


## 军官频道是否已被 command_chain.gd 接管
## 它算的指挥链更准（稳定排号、残局合编、chain_rev），这里不再重复推导
func _chain_active() -> bool:
	var ttl := 1.0 if _chain_ck else 0.25
	if _t - _chain_ck_at < ttl:
		return _chain_ck
	_chain_ck_at = _t
	_chain_ck = false
	if _game == null or not is_instance_valid(_game):
		return false
	var tr := _game.get_tree()
	if tr == null or tr.root == null:
		return false
	_chain_ck = tr.root.has_meta("command_chain")
	return _chain_ck


# ------------------------------------------------------------------ 对外接口

func set_enabled(on: bool) -> void:
	_enabled = on


## 外部频道（如 command_chain）代说后同步单兵冷却，防双重播报
func mark_spoken(u: Node) -> void:
	if u != null and is_instance_valid(u):
		_said[u.get_instance_id()] = _t


func reset() -> void:
	_t = 0.0
	_prof.clear()
	_said.clear()
	_stats.clear()
	_blasts.clear()
	_pair_done.clear()
	_spot_team_at.clear()
	_cmd_team.clear()
	_co_cmd_at.clear()
	_pl_cmd_at.clear()
	_veh_team_at.clear()
	_conq = null
	_conq_at = -99.0
	_posts_c.clear()
	_posts_at = -99.0
	_lead_cool = -999.0
	_bags.clear()
	_bag_last.clear()
	_evt_at.clear()
	_once_all.clear()
	_living = 0
	_living_prev = 0
	_live_cache.clear()
	_live_by_team = {0: [], 1: [], 2: []}
	_live_at = -999.0
	_air_at = 60.0
	_drone_ok = _drone_on
	_drone_chk = 0.0
	_chain_ck = false
	_chain_ck_at = -999.0
	_team_c.clear()
	_ne_cache.clear()
	_sig_hooked.clear()
	_sig_queue.clear()
	_map_info.clear()
	_map_at = -999.0
	_mate_cache.clear()
	_team_mem.clear()
	_top_rank_uid.clear()
	_co_uid.clear()
	_pl_uid_set.clear()
	_prev_co_uid.clear()
	_prev_pl_uids.clear()
	_pair_at = 22.0
	_pair_cool = 0.0
	_over = false
	_over_at = -1.0
	_relief_at = -1.0
	_home_at = 25.0
	_env_at = 30.0
	_idle_at = 7.0
	_march_at = 35.0
	_guard_at = 45.0


func stats() -> Dictionary:
	return _stats.duplicate()


func profile_of(u: Node) -> Dictionary:
	if u == null or not is_instance_valid(u):
		return {}
	return _prof.get(u.get_instance_id(), {})


# ------------------------------------------------------------------ 主循环

func tick(units: Array, vehicles: Array, dt: float, sur: Variant, game: Node) -> Array:
	_t += dt
	_dt = dt
	if not _enabled:
		return []
	_sur = sur
	_game = game
	_blasts.clear()
	var out: Array = []
	var alive_side := {}
	_living_prev = _living
	_living = 0
	_live_cache.clear()
	_live_by_team = {0: [], 1: [], 2: []}
	_team_c.clear()
	_ne_cache.clear()
	_mate_cache.clear()
	if _t - _map_at >= 15.0 or _map_info.is_empty():
		_map_info = MAP_INTEL.detect(_game)
		_map_at = _t
	if _t >= _drone_chk:
		_drone_chk = _t + 2.0
		_refresh_drone(units)
	if not _chain_active():
		_refresh_top_ranks(units, out)

	for u in units:
		if u == null or not is_instance_valid(u):
			continue
		var uid: int = u.get_instance_id()
		var p: Dictionary = _prof.get(uid, {})
		if p.is_empty():
			p = _new_profile(uid)
			_prof[uid] = p
		_hook_soldier_signals(u, uid)
		_track(u, p, out)
		if not bool(p.get("dead", false)):
			var side := int(p.get("team", -1))
			alive_side[side] = int(alive_side.get(side, 0)) + 1
			_living += 1
			_live_cache.append(u)
			if side >= 0 and side <= 2:
				if not _live_by_team.has(side):
					_live_by_team[side] = []
				(_live_by_team[side] as Array).append(u)
	_drain_signal_queue(out)
	_live_at = _t

	_resolve_blast(units, vehicles, out)
	_run_pairs(units, vehicles, out)
	_roll_low(units, vehicles, out)
	_roll_lead(units, out)
	_check_end(alive_side, units, out)

	if _prof.size() > 320:
		_gc(units)
	return out


# ------------------------------------------------------------------ 档案

func _new_profile(uid: int) -> Dictionary:
	var per: String = String(DATA.PERSONALITIES[uid % DATA.PERSONALITIES.size()])
	var fam: String = String(DATA.FAMILIES[(uid / 7) % DATA.FAMILIES.size()])
	var stagger := float(uid % 8) * 0.25
	return {
		"birth": _t, "per": per, "fam": fam, "init": false,
		"team": -1, "pos": Vector3.ZERO,
		"alive": true, "downed": false, "dead": false,
		"hp": 100.0, "ammo": -1.0, "downs": 0.0, "revives": 0.0,
		"mind": 100.0, "sup": 0.0,
		"home_n": 0, "lastwords_n": 0, "break_n": 0, "revive_n": 0,
		"last_at": -99.0, "pool_at": {}, "tag_at": {}, "spot": false,
		"spot_at": _t - 2.0 + stagger, "veh_at": _t - 2.0 + stagger,
		"fatigue": false, "fatigue_at": FATIGUE_AT + float(uid % 95), "said": {}
	}


func _gc(units: Array) -> void:
	var live := {}
	for u in units:
		if u != null and is_instance_valid(u):
			live[u.get_instance_id()] = true
	var gone: Array = []
	for k in _prof.keys():
		if not live.has(k):
			gone.append(k)
	for k in gone:
		_prof.erase(k)
		_sig_hooked.erase(k)
	if _said.size() > 256:
		var expired: Array = []
		for sk in _said.keys():
			if _t - float(_said[sk]) >= LINE_COOL:
				expired.append(sk)
		for sk in expired:
			_said.erase(sk)


# ------------------------------------------------------------------ 单兵事件

func _track(u: Node, p: Dictionary, out: Array) -> void:
	var hp := _f(u, "hp", 100.0)
	var dead := _b(u, "dead") or _b(u, "retired")
	var downed := _b(u, "downed")
	var mind := _mind(u)
	var sup := _f(u, "suppression", 0.0)
	var ammo := _f(u, "ammo", -1.0)
	var downs := _rec(u, "downs", 0.0)
	var revives := _rec(u, "revives", 0.0)
	if int(p.get("team", -1)) < 0:
		p["team"] = int(_f(u, "team", -1.0))
	if u is Node3D:
		p["pos"] = (u as Node3D).global_position
	var old_hp: float = float(p.get("hp", hp))
	var old_down: bool = bool(p.get("downed", downed))
	var old_dead: bool = bool(p.get("dead", dead))
	var old_mind: float = float(p.get("mind", mind))
	var old_sup: float = float(p.get("sup", sup))
	var old_ammo: float = float(p.get("ammo", ammo))
	var old_downs: float = float(p.get("downs", downs))

	# 首次跟踪只建快照，不判定事件（避免把出生状态误判成受伤/倒地）
	if not bool(p.get("init", false)):
		p["init"] = true
		p["hp"] = hp
		p["downed"] = downed
		p["dead"] = dead
		p["mind"] = mind
		p["sup"] = sup
		p["ammo"] = ammo
		p["downs"] = downs
		p["revives"] = revives
		p["alive"] = not dead
		p["throwing"] = _truthy(u.get("throwing"))
		p["jam"] = _truthy(u.get("jam_state"))
		p["rpg"] = _truthy(u.get("firing_rpg"))
		p["drag"] = _truthy(u.get("being_dragged"))
		p["plant"] = _truthy(u.get("plant_on"))
		p["nades"] = _f(u, "grenades", -1.0)
		p["smk"] = _f(u, "smokes_issued", -1.0)
		p["smk2"] = _f(u, "smokes", -1.0)
		p["sur"] = _truthy(u.get("surrendered")) or _truthy(u.get("surrender_now"))
		p["cuff"] = _truthy(u.get("cuff_now")) or _truthy(u.get("cuffed"))
		p["cover"] = _truthy(u.get("cover_entry_active"))
		p["rescue"] = _truthy(u.get("active_drag"))
		p["dig"] = _truthy(u.get("digging"))
		return

	if hp < old_hp - 1.0 and not dead:
		_blasts.append({"u": u, "d": old_hp - hp})

	# 倒地 / 濒死 / 救援（已由 Soldier.went_down 信号触发时避免重复轮询）
	var sig_down := _t - float(p.get("sig_down_t", -99.0)) < 1.2
	if not sig_down and not old_down and downed and not dead:
		var dc := _f(u, "down_count", 0.0)
		if hp < 15.0 or dc >= 2.0:
			_push(u, p, "LASTWORDS", 1.0, out, true)
		else:
			_push(u, p, "DOWN", 1.0, out, true)
	elif revives > float(p.get("revives", 0.0)) and not dead:
		_push(u, p, "REVIVE", 1.0, out, true)

	# 阵亡 + 目睹者反应（已由 Soldier.died 信号触发时避免重复轮询）
	var sig_dead := _t - float(p.get("sig_dead_t", -99.0)) < 1.2
	if not sig_dead and not old_dead and dead:
		if _truthy(u.get("surrendered")) or _truthy(u.get("cuffed")):
			_push(u, p, "SURRENDER", 1.0, out, true)
			p["sur"] = true
		else:
			_push(u, p, "DEAD", 1.0, out, true)
			_loss_near(u, out)

	# 崩溃 / 回升 / 压制
	if old_mind >= 26.0 and mind < 26.0 and not dead:
		_push(u, p, "BREAK", 1.0, out)
	if old_mind < 75.0 and mind >= 82.0 and not dead:
		_push(u, p, "HOLD", 0.4, out)
	if old_sup < 0.45 and sup >= 0.55 and not dead:
		_push(u, p, "SUP", 0.45, out)

	# 弹药
	if ammo >= 0.0 and old_ammo >= 0.0 and not dead:
		if old_ammo > 0.0 and ammo <= 0.0:
			_push(u, p, "RELOAD", 1.0, out)
		elif ammo > old_ammo + 5.0 and old_ammo >= 0.0:
			_push(u, p, "RELOAD", 0.35, out)

	# 击倒敌人（记录端 downs 增量偶有误计：先过可信度闸门）
	if downs > old_downs and not dead and not downed:
		if _kill_plausible(u):
			_push(u, p, "KILL", 1.0, out)

	# ---------------- 行为检测（读原生动作状态，值跳变即触发） ----------------
	if not dead and not downed:
		# 投掷手雷：动作开始 或 库存减少
		# 烟雾弹是独立计数（smokes_issued），扔烟时不能喊"破片"，否则视觉穿帮
		var thr := _truthy(u.get("throwing"))
		var nade := _f(u, "grenades", -1.0)
		var smk := _f(u, "smokes_issued", -1.0)
		if smk >= 0.0 and smk > float(p.get("smk", smk)):
			p["smoke_at"] = _t
		if smk >= 0.0:
			p["smk"] = smk
		# 第二条判据：烟雾弹余量下降（有的版本记 issued 计数，有的记剩余数）
		var smk2 := _f(u, "smokes", -1.0)
		if smk2 >= 0.0 and float(p.get("smk2", smk2)) - smk2 >= 0.5:
			p["smoke_at"] = _t
		if smk2 >= 0.0:
			p["smk2"] = smk2
		var is_smoke := _t - float(p.get("smoke_at", -99.0)) < 1.5
		var nade_drop := false
		if nade >= 0.0 and float(p.get("nades", nade)) - nade >= 0.5:
			nade_drop = true
		if thr and not bool(p.get("throwing", false)):
			_push(u, p, "THROW_SMOKE" if is_smoke else "THROW", 1.0, out, true)
		elif nade_drop and not is_smoke:
			_push(u, p, "THROW", 0.9, out)
		p["throwing"] = thr
		if nade >= 0.0:
			p["nades"] = nade

		# 卡壳
		var jam := _truthy(u.get("jam_state"))
		if jam and not bool(p.get("jam", false)):
			_push(u, p, "JAM", 1.0, out, true)
		p["jam"] = jam

		# 打火箭筒
		var rpg := _truthy(u.get("firing_rpg"))
		if rpg and not bool(p.get("rpg", false)):
			_push(u, p, "RPG_FIRE", 1.0, out, true)
		p["rpg"] = rpg

		# 放炸药 / 爆破
		var plant := _truthy(u.get("plant_on"))
		if plant and not bool(p.get("plant", false)):
			_push(u, p, "DEMO", 1.0, out, true)
		p["plant"] = plant

		# 挖掩体 / 构筑工事：读原生 digging（字段已核实存在，digging/dig_at/dig_phase）
		var dg := _truthy(u.get("digging"))
		if dg and not bool(p.get("dig", false)):
			_push(u, p, "DIG", 1.0, out, true)
		p["dig"] = dg

		# 投降（活着就放下枪）/ 被上铐
		var sr := _truthy(u.get("surrendered")) or _truthy(u.get("surrender_now"))
		if sr and not bool(p.get("sur", false)):
			_push(u, p, "SURRENDER", 1.0, out, true)
		p["sur"] = sr
		var cf := _truthy(u.get("cuff_now")) or _truthy(u.get("cuffed"))
		if cf and not bool(p.get("cuff", false)):
			_push(u, p, "CUFF", 1.0, out)
		p["cuff"] = cf

		# 切入掩体完成：优先由 Soldier.cover_entry_finished 信号驱动，否则兜底轮询
		var cv := _truthy(u.get("cover_entry_active"))
		var sig_cv := _t - float(p.get("sig_cover_t", -99.0)) < 1.5
		if not sig_cv and bool(p.get("cover", false)) and not cv and randf() < 0.25:
			_push(u, p, "COVER_IN", 1.0, out)
		p["cover"] = cv

		# 拖救者视角：active_drag 起跳（或 drag_target 指向别人），且自己不是被拖的那个
		var rs := not _truthy(u.get("being_dragged")) and _truthy(u.get("active_drag"))
		if not rs:
			var dt: Variant = u.get("drag_target")
			if typeof(dt) == TYPE_OBJECT and dt != null and (dt as Object) != u and is_instance_valid(dt as Object):
				rs = true
		if rs and not bool(p.get("rescue", false)):
			_push(u, p, "TOW_RESCUE", 1.0, out)
		p["rescue"] = rs
	elif downed and not dead:
		# 被拖拽（只在倒地时成立）
		var drag := _truthy(u.get("being_dragged"))
		if drag and not bool(p.get("drag", false)):
			_push(u, p, "TOW", 1.0, out, true)
		p["drag"] = drag

	p["hp"] = hp
	p["downed"] = downed
	p["dead"] = dead
	p["mind"] = mind
	p["sup"] = sup
	p["ammo"] = ammo
	p["downs"] = downs
	# 位移感知：赶路 / 蹲守（只读 Node3D 位置，零反射开销）
	if (u is Node3D) and not dead and not downed:
		var npos: Vector3 = (u as Node3D).global_position
		var lpos: Vector3 = p.get("last_pos", npos)
		if npos.distance_squared_to(lpos) > 0.01:
			p["move_t"] = minf(float(p.get("move_t", 0.0)) + _dt, 90.0)
			p["still_t"] = 0.0
		else:
			p["still_t"] = minf(float(p.get("still_t", 0.0)) + _dt, 90.0)
			p["move_t"] = 0.0
		p["last_pos"] = npos
	else:
		p["move_t"] = 0.0
		p["still_t"] = 0.0

	p["revives"] = revives
	p["alive"] = not dead


func _hook_soldier_signals(u: Node, uid: int) -> void:
	if _sig_hooked.has(uid):
		return
	_sig_hooked[uid] = true
	if u.has_signal("went_down"):
		var cb_down := Callable(self, "_on_sig_went_down")
		if not u.is_connected("went_down", cb_down):
			u.connect("went_down", cb_down)
	if u.has_signal("died"):
		var cb_died := Callable(self, "_on_sig_died")
		if not u.is_connected("died", cb_died):
			u.connect("died", cb_died)
	if u.has_signal("fired"):
		var cb_fired := Callable(self, "_on_sig_fired")
		if not u.is_connected("fired", cb_fired):
			u.connect("fired", cb_fired)
	if u.has_signal("cover_entry_finished"):
		var cb_cov := Callable(self, "_on_sig_cover_entry").bind(u)
		if not u.is_connected("cover_entry_finished", cb_cov):
			u.connect("cover_entry_finished", cb_cov)


func _on_sig_went_down(who: Variant) -> void:
	if who == null or not is_instance_valid(who as Object) or not (who is Node):
		return
	var u := who as Node
	var p: Dictionary = _prof.get(u.get_instance_id(), {})
	if p.is_empty():
		return
	p["sig_down_t"] = _t
	var hp := _f(u, "hp", 100.0)
	var dc := _f(u, "down_count", 0.0)
	var pool := "LASTWORDS" if (hp < 15.0 or dc >= 2.0) else "DOWN"
	_sig_queue.append({"u": u, "pool": pool, "prio": 1.0, "force": true, "loss_near": false})


func _on_sig_died(who: Variant) -> void:
	if who == null or not is_instance_valid(who as Object) or not (who is Node):
		return
	var u := who as Node
	var p: Dictionary = _prof.get(u.get_instance_id(), {})
	if p.is_empty():
		return
	p["sig_dead_t"] = _t
	if _truthy(u.get("surrendered")) or _truthy(u.get("cuffed")):
		p["sur"] = true
		_sig_queue.append({"u": u, "pool": "SURRENDER", "prio": 1.0, "force": true, "loss_near": false})
	else:
		_sig_queue.append({"u": u, "pool": "DEAD", "prio": 1.0, "force": true, "loss_near": true})


func _on_sig_fired(who: Variant, _from: Variant = null, _to: Variant = null, _hit: Variant = null) -> void:
	if who == null or not is_instance_valid(who as Object) or not (who is Node):
		return
	var p: Dictionary = _prof.get((who as Node).get_instance_id(), {})
	if not p.is_empty():
		p["sig_fire_t"] = _t


func _on_sig_cover_entry(_point: Variant, who: Variant) -> void:
	if who == null or not is_instance_valid(who as Object) or not (who is Node):
		return
	var u := who as Node
	if _b(u, "dead") or _b(u, "downed"):
		return
	var p: Dictionary = _prof.get(u.get_instance_id(), {})
	if p.is_empty():
		return
	p["sig_cover_t"] = _t
	if randf() < 0.25:
		_sig_queue.append({"u": u, "pool": "COVER_IN", "prio": 1.0, "force": false, "loss_near": false})


func _drain_signal_queue(out: Array) -> void:
	if _sig_queue.is_empty():
		return
	var items: Array = _sig_queue.duplicate()
	_sig_queue.clear()
	for ev in items:
		var evd: Dictionary = ev
		var u: Variant = evd.get("u")
		if u == null or not is_instance_valid(u as Object) or not (u is Node):
			continue
		var un := u as Node
		var p: Dictionary = _prof.get(un.get_instance_id(), {})
		if p.is_empty():
			continue
		_push(un, p, String(evd.get("pool", "")), float(evd.get("prio", 1.0)), out, bool(evd.get("force", false)))
		if bool(evd.get("loss_near", false)):
			_loss_near(un, out)


func _kill_plausible(u: Node) -> bool:
	# record.downs 是按命中推算出来的，偶尔会把远处捡的人头也记上。
	# 只认三种情形：60 m 内确有敌人、4 秒内信号记录到开火、或 fired_ms 在 4 秒内。
	if not (u is Node3D):
		return false
	var p_u: Dictionary = _prof.get(u.get_instance_id(), {})
	if _t - float(p_u.get("sig_fire_t", -99.0)) < 4.0:
		return true
	var e := _near_enemy(u)
	if e != null and is_instance_valid(e) and (e is Node3D):
		if (u as Node3D).global_position.distance_to((e as Node3D).global_position) <= 60.0:
			return true
	var fm := 0.0
	var fv: Variant = u.get("fired_ms")
	if typeof(fv) == TYPE_INT or typeof(fv) == TYPE_FLOAT:
		fm = float(fv)
	if fm > 0.0:
		var now := float(Time.get_ticks_msec())
		if now > fm and now - fm < 4000.0:
			return true
	return false


# ------------------------------------------------------------------ 群体：爆炸

func _resolve_blast(units: Array, vehicles: Array, out: Array) -> void:
	if _blasts.size() < 2:
		return
	var maxd := 0.0
	var us: Array = []
	for e in _blasts:
		var dd: float = float(e.get("d", 0.0))
		if dd > maxd:
			maxd = dd
		var uu: Variant = e.get("u", null)
		if uu != null and is_instance_valid(uu as Object):
			us.append(uu)
	# 枪击伤害通常 10-20，爆炸 30+：单次掉血够大才算炸到一片
	if maxd < 12.0:
		return
	var pool := "BLAST"
	if _tank_near(vehicles, us) and randf() < 0.6:
		pool = "TANK"
	elif us.size() >= 3 and randf() < 0.55:
		pool = "AIR"
	elif us.size() <= 2 and randf() < 0.5:
		pool = "ROCKET"
	var n := 0
	for u in us:
		if n >= 3:
			break
		var p: Dictionary = _prof.get((u as Node).get_instance_id(), {})
		if p.is_empty():
			continue
		if _push(u, p, pool, 1.0, out):
			n += 1


func _tank_near(vehicles: Array, arr: Array) -> bool:
	for v in vehicles:
		if v == null or not is_instance_valid(v) or not (v is Node3D):
			continue
		var vn := v as Node
		if _b(vn, "dead") or _b(vn, "dressing") or _f(vn, "hp", 1.0) <= 0.0:
			continue
		var heavy := false
		if vn.has_method("is_tank") and bool(vn.call("is_tank")):
			heavy = true
		elif vn.has_method("is_ifv") and bool(vn.call("is_ifv")):
			heavy = true
		elif vn.has_method("is_apc") and bool(vn.call("is_apc")):
			heavy = true
		elif vn.has_method("is_soft_skin") and not bool(vn.call("is_soft_skin")):
			heavy = true
		if not heavy:
			continue
		var vt := int(_f(vn, "team", -1.0))
		for u in arr:
			if not (u is Node3D):
				continue
			if int(_f(u, "team", -2.0)) == vt:
				continue
			if (v as Node3D).global_position.distance_to((u as Node3D).global_position) < TANK_RANGE:
				return true
	return false


func _loss_near(victim: Node, out: Array) -> void:
	if not (victim is Node3D):
		return
	var vpos := (victim as Node3D).global_position
	var best: Node = null
	var bd := LOSS_RANGE * LOSS_RANGE
	for m in _mates_of(victim):
		if not (m is Node3D):
			continue
		var d2 := (m as Node3D).global_position.distance_squared_to(vpos)
		if d2 < bd:
			bd = d2
			best = m
	if best != null:
		var p: Dictionary = _prof.get(best.get_instance_id(), {})
		if not p.is_empty():
			_push(best, p, "LOSS", 1.0, out)


func _mates_of(u: Node) -> Array:
	var p0: Dictionary = _prof.get(u.get_instance_id(), {})
	var team := int(p0.get("team", -2))
	if team < 0:
		team = int(_f(u, "team", -2.0))
	var side_arr: Array = _live_by_team.get(team, [])
	var out: Array = []
	for m in side_arr:
		if m != u and m != null and is_instance_valid(m):
			var mp: Dictionary = _prof.get((m as Node).get_instance_id(), {})
			if not bool(mp.get("dead", false)) and not bool(mp.get("downed", false)):
				out.append(m)
	return out


# ------------------------------------------------------------------ 低频池

func _roll_low(units: Array, vehicles: Array, out: Array) -> void:
	if _t >= _idle_at:
		var crowd := 1.0 + clampf((float(_living) - 40.0) / 120.0, 0.0, 1.2)
		# 日常闲聊让位给 MARCH / GUARD / DIG / IN_COVER：间隔从 6~11s 拉到 14~22s
		_idle_at = _t + randf_range(14.0, 22.0) * crowd
		var who := _random_speaker(units, 35.0)
		if who != null:
			var p: Dictionary = _prof.get(who.get_instance_id(), {})
			if not p.is_empty():
				if randf() < 0.18:
					_push(who, p, "TICS", 1.0, out)
				else:
					# 开口这一瞬间才判定他在哪：贴墙走掩体池，进楼走楼内池，否则走通用池
					_push(who, p, _pick_idle_pool(who), 1.0, out)

	if _t >= _env_at:
		_env_at = _t + randf_range(32.0, 58.0)
		var who2 := _random_speaker(units, 30.0)
		if who2 != null:
			var p2: Dictionary = _prof.get(who2.get_instance_id(), {})
			if not p2.is_empty():
				_push(who2, p2, "ENV", 1.0, out)

	# 无人机相关内容：只在隐藏内容激活时出现（默认无）
	if _drone_ok and _t >= _air_at:
		_air_at = _t + randf_range(95.0, 165.0)
		var who_air := _random_speaker(units, 45.0)
		if who_air != null:
			var p_air: Dictionary = _prof.get(who_air.get_instance_id(), {})
			if not p_air.is_empty() and _in_fight(who_air):
				var dpool := "DRONE_ALERT"
				if randf() < 0.35:
					dpool = "DRONE_TENSE"
				_push(who_air, p_air, dpool, 1.0, out)

	if _t >= _home_at:
		_home_at = _t + randf_range(55.0, 115.0)
		var who3 := _random_speaker(units, 30.0)
		if who3 != null:
			var p3: Dictionary = _prof.get(who3.get_instance_id(), {})
			if not p3.is_empty() and int(p3.get("home_n", 0)) < 2:
				_push(who3, p3, "HOME", 1.0, out)

	# 赶路：连续移动 ≥7s 且附近无敌人；全图 14~22s 只放一句，不会刷屏也不会全图哑巴
	if _t >= _march_at:
		_march_at = _t + randf_range(14.0, 22.0)
		var cand_m := _state_candidates(units, "move_t", 7.0)
		cand_m.shuffle()
		var tries_m := 0
		for cm in cand_m:
			tries_m += 1
			if tries_m > 4:
				break
			var um: Node = cm[0]
			if _in_fight(um):
				continue
			if _push(um, cm[1], "MARCH", 1.0, out):
				cm[1]["move_t"] = 0.0
				break

	# 蹲守：原地静止 ≥15s 且附近无敌人；全图 12~18s 只放一句
	if _t >= _guard_at:
		_guard_at = _t + randf_range(12.0, 18.0)
		var cand_g := _state_candidates(units, "still_t", 15.0)
		cand_g.shuffle()
		var tries_g := 0
		for cg in cand_g:
			tries_g += 1
			if tries_g > 4:
				break
			var ug: Node = cg[0]
			if _in_fight(ug):
				continue
			if _push(ug, cg[1], "GUARD", 1.0, out):
				cg[1]["still_t"] = 0.0
				break

	var spot_cd_ready := {
		0: _t - float(_spot_team_at.get(0, -999.0)) > 55.0,
		1: _t - float(_spot_team_at.get(1, -999.0)) > 55.0,
		2: _t - float(_spot_team_at.get(2, -999.0)) > 55.0
	}
	var veh_cd_ready := {
		0: _t - float(_veh_team_at.get(0, -999.0)) > 60.0,
		1: _t - float(_veh_team_at.get(1, -999.0)) > 60.0,
		2: _t - float(_veh_team_at.get(2, -999.0)) > 60.0
	}
	var has_active_veh := not vehicles.is_empty()
	var chain_on := _chain_active()
	for u in units:
		if u == null or not is_instance_valid(u):
			continue
		var uid: int = u.get_instance_id()
		var p: Dictionary = _prof.get(uid, {})
		if p.is_empty() or bool(p.get("dead", false)) or bool(p.get("downed", false)):
			continue
		var age := _t - float(p.get("birth", _t))
		var tm := int(p.get("team", -9))
		var umind := float(p.get("mind", 70.0))
		# 疲劳：每名士兵错开阈值，避免 180s 一到全队排队抱怨
		if age > float(p.get("fatigue_at", FATIGUE_AT)) and not bool(p.get("fatigue", false)):
			p["fatigue"] = true
			_push(u, p, "FATIGUE", 0.45, out)
		# 首次接敌 / 再次遇敌：每队 55 秒冷却，错峰扫描
		if bool(spot_cd_ready.get(tm, false)) and not bool(p.get("spot", false)) and _t - float(p.get("spot_at", -99.0)) > 2.0:
			p["spot_at"] = _t
			if _spotted(u):
				p["spot"] = true
				if _push(u, p, "SPOTTED", 1.0, out):
					_spot_team_at[tm] = _t
					spot_cd_ready[tm] = false
		# 目击敌方装甲载具：每队 60 秒冷却，跳过残骸与地图装饰车
		if has_active_veh and bool(veh_cd_ready.get(tm, false)) and not bool(p.get("veh_spot", false)) and _t - float(p.get("veh_at", -99.0)) > 2.2:
			p["veh_at"] = _t
			if _enemy_veh_near(u, vehicles, 70.0):
				p["veh_spot"] = true
				if _push(u, p, "TANK", 1.0, out, true):
					_veh_team_at[tm] = _t
					veh_cd_ready[tm] = false
		# 撤退失序：30 m 内同队 ≥2 人崩溃（5 s 节流）
		if umind < 26.0 and _t - float(p.get("ret_at", -99.0)) > 5.0:
			p["ret_at"] = _t
			if _broken_mates(u) >= 2:
				_push(u, p, "RETREAT", 0.35, out)
		# 指挥通讯：连长 / 排长 / 高阶军官分别走专属频道（2 s 节流）
		# command_chain 挂载时整段让位，避免同一个阵亡播两遍继任
		if not chain_on and _t - float(p.get("top_at", -99.0)) > 2.0:
			p["top_at"] = _t
			if int(_co_uid.get(tm, 0)) == uid:
				if _t - float(_co_cmd_at.get(tm, -999.0)) > 75.0 and _in_fight(u):
					if _push(u, p, "CMD_COMPANY", 0.75, out):
						_co_cmd_at[tm] = _t
			elif _pl_uid_set.has(uid):
				if _t - float(_pl_cmd_at.get(tm, -999.0)) > 42.0 and (_in_fight(u) or float(p.get("sup", 0.0)) > 0.35):
					if _push(u, p, "CMD_PLATOON", 0.7, out):
						_pl_cmd_at[tm] = _t
			elif _t - float(_cmd_team.get(tm, -999.0)) > 60.0:
				if int(_top_rank_uid.get(tm, 0)) == uid and _in_fight(u):
					if _push(u, p, "COMMAND", 0.6, out):
						_cmd_team[tm] = _t


func _conq_node() -> Node:
	if _conq != null and is_instance_valid(_conq):
		return _conq
	if _game == null or not is_instance_valid(_game) or _t < _conq_at:
		return null
	_conq_at = _t + 5.0
	var cv: Variant = _game.get("conquest")
	if cv is Node and is_instance_valid(cv as Object):
		_conq = cv as Node
	return _conq


func _tickets() -> Array:
	var cq := _conq_node()
	if cq == null:
		return []
	var v: Variant = cq.get("tickets")
	var tv := typeof(v)
	if tv != TYPE_ARRAY and tv != TYPE_PACKED_INT32_ARRAY and tv != TYPE_PACKED_FLOAT32_ARRAY and tv != TYPE_PACKED_INT64_ARRAY:
		return []
	if v.size() < 2:
		return []
	return [float(v[0]), float(v[1])]


func _roll_lead(units: Array, out: Array) -> void:
	if _over or _t - _lead_cool < LEAD_COOL:
		return
	if _game == null or not is_instance_valid(_game):
		return
	# 优先读 conquest.tickets（每方 150 票）；game.score 只是回合胜场 [1, 0]，
	# 原实现错读 score 导致 LEAD/BEHIND 整场永不触发。
	if _posts().is_empty():
		return
	var arr := _tickets()
	if arr.size() < 2:
		return
	var a := float(arr[0])
	var b := float(arr[1])
	var hi := maxf(a, b)
	# 局还没打到一定进度就不喊，避免开局小票差被当成"要赢了"
	if hi < SCORE_CAP * LEAD_PROGRESS:
		return
	var diff := absf(a - b)
	if diff < SCORE_CAP * LEAD_DIFF:
		return
	_lead_cool = _t
	var lead_team := 0 if a >= b else 1
	var who := _team_speaker(units, lead_team)
	if who != null:
		var pl: Dictionary = _prof.get(who.get_instance_id(), {})
		if not pl.is_empty():
			_push(who, pl, "LEAD", 1.0, out)
	var who2 := _team_speaker(units, 1 - lead_team)
	if who2 != null and randf() < 0.7:
		var pb: Dictionary = _prof.get(who2.get_instance_id(), {})
		if not pb.is_empty():
			_push(who2, pb, "BEHIND", 1.0, out)


func _pick_idle_pool(u: Node) -> String:
	# 只在"某个兵要开口"的那一瞬间算一次，不是每人每帧算
	if _is_indoor_or_high(u):
		return "INDOOR_HIGH"
	if _in_cover(u):
		return "IN_COVER"
	return "IDLE"


func _in_cover(u: Node) -> bool:
	# 真实字段：cover_body / cover_entry_point / run_cover；Brain 上是 cover
	if _truthy(u.get("cover_body")) or _truthy(u.get("cover_entry_point")):
		return true
	var b: Node = u.get_node_or_null("Brain")
	if b != null and _truthy(b.get("cover")):
		return true
	return false


func _is_indoor_or_high(u: Node) -> bool:
	# 士兵脚本没有 indoor/in_building 字段，只能靠"头顶有没有天花板"。
	# 物理空间查询必须在物理帧里做，所以由 HUD 的 _physics_process 轮流探测并缓存，
	# 这里只读结果（拿不到就当作不在室内）。
	if _game == null or not is_instance_valid(_game):
		return false
	if not _game.has_meta("spec_hud"):
		return false
	var h: Variant = _game.get_meta("spec_hud")
	if h == null or not is_instance_valid(h as Object):
		return false
	var hn := h as Node
	if not hn.has_method("is_indoor"):
		return false
	return bool(hn.call("is_indoor", u))


func _state_candidates(units: Array, key: String, min_v: float) -> Array:
	# 只按状态筛人；_in_fight 故意不在这里调（它是 O(N)，放进来就变 O(N²)），
	# 由调用方对洗牌后的前几个候选逐个校验，单次触发最多 4 次
	var out: Array = []
	for u in units:
		if not _can_talk(u):
			continue
		var p: Dictionary = _prof.get(u.get_instance_id(), {})
		if p.is_empty():
			continue
		if float(p.get(key, 0.0)) < min_v:
			continue
		out.append([u, p])
	return out


func _team_speaker(units: Array, team: int) -> Node:
	var pool: Array = []
	for u in (_live_by_team.get(team, []) as Array):
		if not _can_talk(u):
			continue
		var p: Dictionary = _prof.get((u as Node).get_instance_id(), {})
		if float(p.get("mind", 70.0)) < 40.0:
			continue
		pool.append(u)
	if pool.is_empty():
		return null
	return pool[randi() % pool.size()]


func _random_speaker(units: Array, min_mind: float) -> Node:
	var pool: Array = []
	for u in _live_cache:
		if not _can_talk(u):
			continue
		var p: Dictionary = _prof.get((u as Node).get_instance_id(), {})
		if float(p.get("mind", 70.0)) < min_mind:
			continue
		pool.append(u)
	if pool.is_empty():
		return null
	return pool[randi() % pool.size()]


func _spotted(u: Node) -> bool:
	if not (u is Node3D):
		return false
	var p: Dictionary = _prof.get(u.get_instance_id(), {})
	var team := int(p.get("team", -1))
	if team < 0 or team > 2:
		return false
	var up := (u as Node3D).global_position
	var r2 := SPOT_RANGE * SPOT_RANGE
	for tk in _live_by_team.keys():
		if int(tk) == team:
			continue
		for m in (_live_by_team[tk] as Array):
			if not (m is Node3D):
				continue
			if (m as Node3D).global_position.distance_squared_to(up) < r2:
				return true
	return false


func _broken_mates(u: Node) -> int:
	var p0: Dictionary = _prof.get(u.get_instance_id(), {})
	var team := int(p0.get("team", -2))
	if team < 0 or team > 2:
		return 0
	var up: Vector3 = (u as Node3D).global_position if u is Node3D else Vector3.ZERO
	var r2 := 900.0
	var n := 0
	for m in (_live_by_team.get(team, []) as Array):
		if not (m is Node3D) or m == u:
			continue
		var mp: Dictionary = _prof.get((m as Node).get_instance_id(), {})
		if float(mp.get("mind", 100.0)) >= 26.0:
			continue
		if (m as Node3D).global_position.distance_squared_to(up) < r2:
			n += 1
	return n


func _enemy_veh_near(u: Node, vehicles: Array, r: float) -> bool:
	if not (u is Node3D):
		return false
	var p0: Dictionary = _prof.get(u.get_instance_id(), {})
	var tm := int(p0.get("team", -9))
	var up := (u as Node3D).global_position
	var r2 := r * r
	for v in vehicles:
		if v == null or not is_instance_valid(v) or not (v is Node3D):
			continue
		var vn := v as Node
		if _b(vn, "dead") or _b(vn, "dressing") or _f(vn, "hp", 1.0) <= 0.0:
			continue
		if int(_f(vn, "team", -8.0)) == tm:
			continue
		if (v as Node3D).global_position.distance_squared_to(up) < r2:
			return true
	return false


func _in_fight(u: Node) -> bool:
	if not (u is Node3D):
		return false
	var p0: Dictionary = _prof.get(u.get_instance_id(), {})
	var tm := int(p0.get("team", -9))
	if tm < 0 or tm > 2:
		return false
	var up := (u as Node3D).global_position
	var r2 := 6400.0
	for tk in _live_by_team.keys():
		if int(tk) == tm:
			continue
		for m in (_live_by_team[tk] as Array):
			if not (m is Node3D):
				continue
			if (m as Node3D).global_position.distance_squared_to(up) < r2:
				return true
	return false


func _refresh_top_ranks(units: Array, out: Array) -> void:
	_top_rank_uid.clear()
	_co_uid.clear()
	_pl_uid_set.clear()
	# 先探测每方 callsign 是否有区分度（红方实测全 0 时按班节点出现序号分排）
	var cs_vals := {}
	var sq_of_u := {}
	var sq_order := {}
	for m in units:
		if m == null or not is_instance_valid(m):
			continue
		var tm0 := int(_f(m, "team", -3.0))
		var b: Node = m.get_node_or_null("Brain")
		if b != null:
			var sv: Variant = b.get("squad")
			if sv != null and is_instance_valid(sv as Object) and sv is Node:
				var sqn := sv as Node
				sq_of_u[m.get_instance_id()] = sqn
				if not cs_vals.has(tm0):
					cs_vals[tm0] = {}
				(cs_vals[tm0] as Dictionary)[int(_f(sqn, "callsign", -999.0))] = true
				if not sq_order.has(tm0):
					sq_order[tm0] = {}
				var om: Dictionary = sq_order[tm0]
				var sid := sqn.get_instance_id()
				if not om.has(sid):
					om[sid] = om.size()

	var best_g := {}
	var best_co := {}
	var best_pl := {}
	var obj_by_id := {}
	for m in units:
		if m == null or not is_instance_valid(m) or _b(m, "dead") or _b(m, "retired") or _b(m, "surrendered") or _b(m, "cuffed"):
			continue
		var g := int(_rec(m, "grade", 0.0))
		var is_ld := _b(m, "is_leader")
		if not (is_ld or g >= 3):
			continue
		var tm := int(_f(m, "team", -3.0))
		var uid: int = m.get_instance_id()
		obj_by_id[uid] = m
		if not best_g.has(tm) or g > int(best_g[tm]):
			best_g[tm] = g
			_top_rank_uid[tm] = uid
		if is_ld:
			if not best_co.has(tm) or g > int((best_co[tm] as Array)[0]):
				best_co[tm] = [g, uid]
			var sq_idx := 0
			var sqv: Variant = sq_of_u.get(uid, null)
			if sqv != null and is_instance_valid(sqv as Object):
				var sqn2 := sqv as Node
				var use_cs := (cs_vals.get(tm, {}) as Dictionary).size() > 1
				if use_cs:
					sq_idx = maxi(int(_f(sqn2, "callsign", 0.0)), 0)
				else:
					sq_idx = int((sq_order.get(tm, {}) as Dictionary).get(sqn2.get_instance_id(), 0))
			var pi := int(sq_idx / 4)
			if not best_pl.has(tm):
				best_pl[tm] = {}
			var pmap: Dictionary = best_pl[tm]
			if not pmap.has(pi) or g > int((pmap[pi] as Array)[0]):
				pmap[pi] = [g, uid]

	for tm in best_co.keys():
		var co_id := int((best_co[tm] as Array)[1])
		_co_uid[tm] = co_id
	for tm in best_pl.keys():
		var pmap2: Dictionary = best_pl[tm]
		var co_id2 := int(_co_uid.get(tm, 0))
		var cur_pl := {}
		for pi in pmap2.keys():
			var pl_id := int((pmap2[pi] as Array)[1])
			if pl_id != co_id2:
				_pl_uid_set[pl_id] = int(pi)
			cur_pl[pi] = pl_id
		# 继任广播将在下方检测
		best_pl[tm] = cur_pl

	# 指挥官继任检测（开局 12s 后才判定，跳过初始分配）
	if _t > 12.0:
		for tm in _co_uid.keys():
			var new_co := int(_co_uid[tm])
			var old_co := int(_prev_co_uid.get(tm, 0))
			if old_co != 0 and new_co != 0 and new_co != old_co:
				var nu: Variant = obj_by_id.get(new_co, null)
				if nu != null and is_instance_valid(nu as Object):
					var pr := _prof.get(new_co, {}) as Dictionary
					if not pr.is_empty():
						_push(nu as Node, pr, "CMD_SUCCESSION", 1.0, out)
		for tm in best_pl.keys():
			var old_pm: Dictionary = _prev_pl_uids.get(tm, {})
			var new_pm: Dictionary = best_pl[tm]
			for pi in new_pm.keys():
				var new_pl := int(new_pm[pi])
				var old_pl := int(old_pm.get(pi, 0))
				if old_pl != 0 and new_pl != 0 and new_pl != old_pl and new_pl != int(_co_uid.get(tm, 0)):
					var nu2: Variant = obj_by_id.get(new_pl, null)
					if nu2 != null and is_instance_valid(nu2 as Object):
						var pr2 := _prof.get(new_pl, {}) as Dictionary
						if not pr2.is_empty():
							_push(nu2 as Node, pr2, "CMD_SUCCESSION", 0.9, out)

	_prev_co_uid = _co_uid.duplicate()
	_prev_pl_uids = best_pl.duplicate(true)


# ------------------------------------------------------------------ 双人情境对话

func _run_pairs(units: Array, vehicles: Array, out: Array) -> void:
	if _t < _pair_at or _t < _pair_cool:
		return
	_pair_at = _t + randf_range(26.0, 52.0)
	var cand: Array = []
	for tm in _live_by_team.keys():
		var pool_u: Array = []
		for u in (_live_by_team.get(tm, []) as Array):
			if _can_talk(u):
				var pu: Dictionary = _prof.get((u as Node).get_instance_id(), {})
				if not pu.is_empty():
					pool_u.append([u, pu])
		if pool_u.size() < 2:
			continue
		pool_u.shuffle()
		var probes := mini(pool_u.size(), 18)
		for i in probes:
			var a: Node = pool_u[i][0]
			var pa: Dictionary = pool_u[i][1]
			var ap := (a as Node3D).global_position
			var best_j := -1
			var best_d2 := 1600.0
			for j in pool_u.size():
				if j == i:
					continue
				var b0: Node = pool_u[j][0]
				var d2 := ap.distance_squared_to((b0 as Node3D).global_position)
				if d2 < best_d2:
					best_d2 = d2
					best_j = j
			if best_j >= 0:
				cand.append([a, pool_u[best_j][0], pa, pool_u[best_j][1], sqrt(best_d2)])
				if cand.size() >= 18:
					break
		if cand.size() >= 18:
			break
	if cand.is_empty():
		return
	cand.shuffle()
	# 隐藏内容：无人机对话（默认关闭，仅在激活时 30% 命中）
	if _drone_ok and not bool(_pair_done.get("p_drone_1", false)):
		var dl: Array = DATA.DRONE_HIDDEN.get("PAIR", [])
		if not dl.is_empty() and randf() < 0.30:
			var c0: Array = cand[0]
			var dp := {"id": "p_drone_1", "need": "SAME", "r": 26.0, "lines": dl}
			_play_pair("p_drone_1", dp, c0[0], c0[1], c0[2], c0[3], out)
			return
	var pairs_avail: Array = []
	var map_pairs: Array = MAP_INTEL.pairs_for(_map(), _is_three_way())
	var map_avail: Array = []
	for mp in map_pairs:
		var mpid := String((mp as Dictionary).get("id", ""))
		if not bool(_pair_done.get(mpid, false)):
			map_avail.append(mp)
	for pair in DATA.PAIRS:
		var pid := String(pair.get("id", ""))
		if not bool(_pair_done.get(pid, false)):
			pairs_avail.append(pair)
	if map_avail.is_empty() and pairs_avail.is_empty():
		return
	map_avail.shuffle()
	pairs_avail.shuffle()
	# 战区专属双人对话优先（55% 排在最前面），让每张地图更快展现独特氛围
	var ordered: Array = []
	if not map_avail.is_empty() and randf() < 0.55:
		ordered.append_array(map_avail)
		ordered.append_array(pairs_avail)
	else:
		ordered.append_array(pairs_avail)
		ordered.append_array(map_avail)
	for pair in ordered:
		var pid := String(pair.get("id", ""))
		var need := String(pair.get("need", "SAME"))
		var max_r := float(pair.get("r", 26.0))
		for c in cand:
			if float(c[4]) > max_r:
				continue
			var a2: Node = c[0]
			var b2: Node = c[1]
			var pa2: Dictionary = c[2]
			var pb2: Dictionary = c[3]
			if not _pair_ok(pid, a2, b2, pa2, pb2, vehicles):
				continue
			if need == "NEW_VET":
				var ra := String(pa2.get("per", ""))
				var rb := String(pb2.get("per", ""))
				var ok := (ra == "ROOKIE" and rb == "VETERAN") or (ra == "VETERAN" and rb == "ROOKIE")
				if not ok:
					continue
				if ra == "VETERAN":
					var tmp: Node = a2
					a2 = b2
					b2 = tmp
			_play_pair(pid, pair, a2, b2, pa2, pb2, out)
			return


func _pair_ok(pid: String, a: Node, b: Node, pa: Dictionary, pb: Dictionary, vehicles: Array) -> bool:
	if (pid == "p_env_1" or pid == "p_home_5") and String(_map().get("biome", "winter")) != "winter":
		return false
	if pid.begins_with("p_win"):
		return _over
	if pid.begins_with("p_after"):
		return _over or (not _in_fight(a) and _t > 120.0)
	if pid.begins_with("p_retreat"):
		return float(pa.get("mind", 70.0)) < 35.0 or float(pb.get("mind", 70.0)) < 35.0 or _broken_mates(a) >= 1
	if pid == "p_armor_fear":
		return _enemy_veh_near(a, vehicles, 140.0)
	if pid == "p_ammo_low":
		var am := float(pa.get("ammo", -1.0))
		var bm := float(pb.get("ammo", -1.0))
		return (am >= 0.0 and am <= 10.0) or (bm >= 0.0 and bm <= 10.0) or _in_fight(a)
	if pid == "p_medic_1" or pid == "p_tourniquet_1" or pid == "p_creed_1" or pid.begins_with("p_hurt"):
		return float(pa.get("hp", 100.0)) < 85.0 or float(pb.get("hp", 100.0)) < 85.0 or _in_fight(a)
	if pid == "p_trench_1":
		return _in_cover(a) or bool(pa.get("dig", false)) or _in_fight(a)
	if pid.begins_with("p_blast") or pid.begins_with("p_loss") or pid.begins_with("p_spot") \
			or pid == "p_sniper_1" or pid == "p_smoke_1" or pid.begins_with("p_creed_"):
		return _in_fight(a)
	# 日常/想家/环境/新老兵闲聊：交火贴脸且垂危时不闲聊
	if float(pa.get("hp", 100.0)) < 50.0 or float(pb.get("hp", 100.0)) < 50.0:
		return false
	if pid.begins_with("p_home") or pid.begins_with("p_long") or pid.begins_with("p_nv"):
		return not _in_fight(a) and float(pa.get("sup", 0.0)) < 0.3
	return true


func _can_talk(u: Node) -> bool:
	if u == null or not is_instance_valid(u):
		return false
	if not (u is Node3D):
		return false
	var p: Dictionary = _prof.get(u.get_instance_id(), {})
	if not p.is_empty():
		return not bool(p.get("dead", false)) and not bool(p.get("downed", false))
	return not _b(u, "dead") and not _b(u, "downed") and not _b(u, "retired")


func _play_pair(pid: String, pair: Dictionary, a: Node, b: Node, pa: Dictionary, pb: Dictionary, out: Array) -> void:
	_pair_done[pid] = true
	_pair_cool = _t + 14.0
	var until := _t + 9.0
	pa["pair_until"] = until
	pb["pair_until"] = until
	var lines: Array = pair.get("lines", [])
	var delay := 0.0
	for row in lines:
		var r: Array = row
		if r.size() < 2:
			continue
		var who := String(r[0])
		var u: Node = a if who != "B" else b
		var mate: Node = b if who != "B" else a
		var txt := _fill(u, String(r[1]))
		if txt.is_empty():
			continue
		out.append({
			"unit": u, "mate": mate, "pair_id": pid, "text": txt, "pool": "PAIR", "prio": 2,
			"id": "pair_" + pid + "_" + str(abs(txt.hash())),
			"per": "", "fam": "", "delay": delay, "no_cool": true
		})
		delay += 2.4
	_stats["PAIR"] = int(_stats.get("PAIR", 0)) + 1


# ------------------------------------------------------------------ 战斗结束

func _check_end(alive_side: Dictionary, units: Array, out: Array) -> void:
	if _game != null and is_instance_valid(_game) and _b(_game, "match_over"):
		_over = true
		return
	var zero := -1
	var winner := -1
	for side in alive_side.keys():
		if int(alive_side[side]) <= 0:
			zero = int(side)
		else:
			winner = int(side)
	if zero < 0 or winner < 0:
		_over = false
		return
	_over = true


# ------------------------------------------------------------------ 选择与输出

func _push(u: Node, p: Dictionary, pool: String, chance: float, out: Array, force: bool = false) -> bool:
	if p.is_empty() or not _enabled:
		return false
	if pool.begins_with("DRONE_") and not _drone_ok:
		return false
	if _t < float(p.get("pair_until", 0.0)):
		return false
	if chance < 1.0 and randf() > chance:
		return false
	var meta: Dictionary = DATA.POOL_META.get(pool, {})
	if meta.is_empty():
		return false
	var cap := int(meta.get("cap", 0))
	var key := pool.to_lower() + "_n"
	if cap > 0 and int(p.get(key, 0)) >= cap:
		return false
	if not force and _t - float(p.get("last_at", -99.0)) < _unit_cool():
		return false
	# 群体合并：同类事件全图静音，把名额让给另一条战线
	# （对强制事件同样生效——一排人同时扔雷/打筒子/放炸药时，全图只留一句）
	var sil := float(EVT_SILENT.get(pool, 0.0))
	if sil > 0.0 and _t - float(_evt_at.get(pool, -999.0)) < sil:
		return false
	var gap := float(meta.get("gap", 0.0))
	var pool_at: Dictionary = p.get("pool_at", {})
	if gap > 0.0 and _t - float(pool_at.get(pool, -99.0)) < gap:
		return false

	# 语义冷却：日常类同一主题 60 秒内不再开第二次
	var tag_at: Dictionary = p.get("tag_at", {})
	if TAG_COOL_POOLS.has(pool):
		if _t - float(tag_at.get(pool, -999.0)) < TAG_COOL:
			return false

	var emo := _emo(float(p.get("mind", 70.0)))
	var em_allow: Variant = _pool_emo_sets.get(pool, null)
	if em_allow is Dictionary and not (em_allow as Dictionary).has(emo):
		return false
	var tkey := int(p.get("team", -9))
	if tkey < -1:
		tkey = int(_f(u, "team", -9.0))
	var mem: Array = p.get("mem", [])
	var tmem: Array = _team_mem.get(tkey, [])
	var said_list: Dictionary = p.get("said", {})
	var line: Array = []
	if randf() < TPL_RATE:
		var cand_tpl := _tpl_pick(pool)
		if not cand_tpl.is_empty() and _line_usable(String(cand_tpl[0]), pool, mem, tmem, said_list):
			line = cand_tpl
	if line.is_empty():
		line = _select_usable(pool, emo, p, u, mem, tmem, said_list)
	if line.is_empty():
		return false
	var lid := String(line[0])

	_said[lid] = _t
	if ONCE_POOLS.has(pool):
		_once_all[lid] = true
	if EVT_SILENT.has(pool):
		_evt_at[pool] = _t
	said_list[lid] = true
	mem.append(lid)
	if mem.size() > UNIT_MEM:
		mem.pop_front()
	p["mem"] = mem
	tmem.append(lid)
	if tmem.size() > TEAM_MEM:
		tmem.pop_front()
	_team_mem[tkey] = tmem
	if TAG_COOL_POOLS.has(pool):
		tag_at[pool] = _t
		p["tag_at"] = tag_at
	# 模板句 id 每次不同，表会膨胀：超过 120 条只保留最近一轮
	if said_list.size() > 120:
		said_list.clear()
		said_list[lid] = true
	p["said"] = said_list
	p["last_at"] = _t
	pool_at[pool] = _t
	p["pool_at"] = pool_at
	if cap > 0:
		p[key] = int(p.get(key, 0)) + 1

	out.append({
		"unit": u, "text": _fill(u, String(line[1])), "pool": pool,
		"prio": int(meta.get("prio", 1)), "id": lid,
		"per": String(p.get("per", "")), "fam": String(p.get("fam", ""))
	})
	_stats[pool] = int(_stats.get(pool, 0)) + 1
	return true


func _line_usable(lid: String, pool: String, mem: Array, tmem: Array, said_list: Dictionary) -> bool:
	if _t - float(_said.get(lid, -999.0)) < LINE_COOL:
		return false
	if ONCE_POOLS.has(pool) and bool(_once_all.get(lid, false)):
		return false
	if mem.has(lid):
		return false
	if tmem.has(lid):
		return false
	if bool(said_list.get(lid, false)):
		return false
	return true


func _map() -> Dictionary:
	if _map_info.is_empty():
		_map_info = MAP_INTEL.detect(_game)
		_map_at = _t
	return _map_info


func map_info() -> Dictionary:
	return _map()


func _select_usable(pool: String, emo: String, p: Dictionary, u: Node, mem: Array, tmem: Array, said_list: Dictionary) -> Array:
	# 隐藏内容池：无人机 / FPV（结构是纯字符串数组）
	if pool == "DRONE_ALERT" or pool == "DRONE_TENSE":
		var dkey := pool.substr(6)
		var darr: Array = DATA.DRONE_HIDDEN.get(dkey, [])
		if darr.is_empty():
			return []
		var dtxt := String(darr[_bag_pick("drone_" + dkey, darr.size())])
		var dr := ["drone_" + dkey + "_" + str(abs(dtxt.hash())), dtxt, "", "ALL"]
		return dr if _line_usable(String(dr[0]), pool, mem, tmem, said_list) else []
	# 地图专属环境 / 气候隔离闲聊与构筑（杜绝沙漠喊雪、秋天喊冻土）
	if pool == "ENV" or pool == "IDLE" or pool == "DIG":
		var mi := _map()
		var bio := String(mi.get("biome", "winter"))
		if pool == "ENV":
			var tenv: Array = MAP_INTEL.terrain_env_for(mi)
			if not tenv.is_empty() and randf() < 0.50:
				var trow: Array = tenv[_bag_pick("tenv_" + String(mi.get("id", "")), tenv.size())]
				if _line_usable(String(trow[0]), pool, mem, tmem, said_list):
					return trow
			var benv: Array = MAP_INTEL.BIOME_ENV.get(bio, [])
			if not benv.is_empty() and randf() < 0.72:
				var brow: Array = benv[_bag_pick("benv_" + bio, benv.size())]
				if _line_usable(String(brow[0]), pool, mem, tmem, said_list):
					return brow
		elif pool == "IDLE" and randf() < 0.32:
			var bidl: Array = MAP_INTEL.BIOME_IDLE.get(bio, [])
			if not bidl.is_empty():
				var irow: Array = bidl[_bag_pick("bidl_" + bio, bidl.size())]
				if _line_usable(String(irow[0]), pool, mem, tmem, said_list):
					return irow
		elif pool == "DIG" and randf() < 0.45:
			var bdig: Array = MAP_INTEL.BIOME_DIG.get(bio, [])
			if not bdig.is_empty():
				var drow: Array = bdig[_bag_pick("bdig_" + bio, bdig.size())]
				if _line_usable(String(drow[0]), pool, mem, tmem, said_list):
					return drow
	# 动态王牌呼号反应 / 三方混战 / 持久拉锯
	if pool == "KILL" and u != null and randf() < 0.30:
		var ace_nm := _ace_name(u, false)
		if ace_nm != "":
			var ak: Array = DATA.DYNAMIC_EXTRA.get("ACE_KILL", [])
			if not ak.is_empty():
				var atxt := String(ak[_bag_pick("dyn_ace_kill", ak.size())])
				var alid := "dyn_ace_" + str(abs(atxt.hash()))
				if _line_usable(alid, pool, mem, tmem, said_list):
					return [alid, atxt, "", "ALL"]
	if (pool == "SPOTTED" or pool == "GUARD" or pool == "IDLE") and _is_three_way() and randf() < 0.18:
		var tw: Array = DATA.DYNAMIC_EXTRA.get("THREE_WAY", [])
		if not tw.is_empty():
			var twtxt := String(tw[_bag_pick("dyn_3way", tw.size())])
			var twlid := "dyn_3way_" + str(abs(twtxt.hash()))
			if _line_usable(twlid, pool, mem, tmem, said_list):
				return [twlid, twtxt, "", "ALL"]
	if (pool == "FATIGUE" or pool == "GUARD" or pool == "HOLD") and _t >= 360.0 and randf() < 0.22:
		var pr: Array = DATA.DYNAMIC_EXTRA.get("PROTRACTED", [])
		if not pr.is_empty():
			var prtxt := String(pr[_bag_pick("dyn_protract", pr.size())])
			var prlid := "dyn_prot_" + str(abs(prtxt.hash()))
			if _line_usable(prlid, pool, mem, tmem, said_list):
				return [prlid, prtxt, "", "ALL"]
	# 地图专属战斗台词（桥头/议会/厂房/板楼/沙原/秋林/商场/战壕）
	if pool == "SPOTTED" or pool == "SUP" or pool == "HOLD" or pool == "MARCH" or pool == "GUARD":
		var tcb: Array = MAP_INTEL.terrain_combat_for(_map(), pool)
		if not tcb.is_empty() and randf() < 0.38:
			var cbrow: Array = tcb[_bag_pick("tcb_" + String(_map().get("id", "")) + "_" + pool, tcb.size())]
			if _line_usable(String(cbrow[0]), pool, mem, tmem, said_list):
				return cbrow
	# 职位专属优先（30%）：若命中句已冷却/重复，继续往下回落到性格或常规池
	if u != null and randf() < ROLE_RATE:
		var rid := _role_id(u)
		if rid != "":
			var rt: Dictionary = DATA.ROLE_LINES.get(pool, {})
			if not rt.is_empty():
				var ra: Array = rt.get(rid, [])
				if not ra.is_empty():
					var rtxt := String(ra[_bag_pick("role_" + pool + "_" + rid, ra.size())])
					var rlid := "role_" + pool + "_" + rid + "_" + str(abs(rtxt.hash()))
					if _line_usable(rlid, pool, mem, tmem, said_list):
						return [rlid, rtxt, "", "ALL"]
	# 性格专属台词优先（55%），若被冷却挡住则回落常规池
	var per := String(p.get("per", ""))
	if per != "" and randf() < 0.55:
		var tbl: Dictionary = DATA.PER_LINES.get(pool, {})
		if not tbl.is_empty():
			var ap: Array = tbl.get(per, [])
			if not ap.is_empty():
				var txt := String(ap[_bag_pick("per_" + pool + "_" + per, ap.size())])
				var plid := "per_" + pool + "_" + str(abs(txt.hash()))
				if _line_usable(plid, pool, mem, tmem, said_list):
					return [plid, txt, "", "ALL"]
	_build_pool_index()
	var idx_arr: Array = _pool_index.get(pool, [])
	if idx_arr.is_empty():
		return []
	var fam := String(p.get("fam", "ALL"))
	var ok: Array = []
	for item_v in idx_arr:
		var item: Dictionary = item_v
		var eset: Dictionary = item["emo"]
		if not eset.is_empty() and not eset.has(emo):
			continue
		var fset: Dictionary = item["fam"]
		if not fset.is_empty() and not fset.has(fam):
			continue
		ok.append(item["row"])
	if ok.is_empty():
		return []
	var tries := mini(ok.size(), 4)
	for _k in tries:
		var pick: Array = ok[_bag_pick(pool + "|" + emo + "|" + fam, ok.size())]
		if _line_usable(String(pick[0]), pool, mem, tmem, said_list):
			return pick
	return []


func set_drone(on: bool) -> void:
	_drone_on = on
	_refresh_drone([])


func drone_ready() -> bool:
	return _drone_ok


func _refresh_drone(units: Array = []) -> void:
	# 隐藏内容：默认关闭。仅手动开启，或战场里真的检测到无人机实体/操作员时才允许播报
	if _drone_on:
		_drone_ok = true
		return
	_drone_ok = false
	if _game == null or not is_instance_valid(_game):
		return
	var dr: Variant = _game.get("drones")
	if dr is Array and not (dr as Array).is_empty():
		_drone_ok = true
		return
	for u in units:
		if u != null and is_instance_valid(u) and not _b(u as Node, "dead") and _truthy((u as Node).get("drone_op")):
			_drone_ok = true
			return
	for k in ["_drone_held", "drone_held", "_drone_live", "drone_active", "_drone_out", "_drone_up"]:
		var v: Variant = _game.get(k)
		if typeof(v) == TYPE_BOOL and bool(v):
			_drone_ok = true
			return
		if (typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT) and float(v) > 0.0:
			_drone_ok = true
			return
		if v != null and is_instance_valid(v as Object):
			_drone_ok = true
			return


func _truthy(v: Variant) -> bool:
	if v == null:
		return false
	var t := typeof(v)
	if t == TYPE_BOOL:
		return bool(v)
	if t == TYPE_INT or t == TYPE_FLOAT:
		return float(v) > 0.0
	if t == TYPE_VECTOR3:
		return (v as Vector3).length() > 0.1
	if t == TYPE_OBJECT:
		return is_instance_valid(v as Object)
	return false


func _unit_cool() -> float:
	# 人越多越克制：24 人以下 7 秒，150 人以上 15 秒（用上一帧人数，避免统计中途误读）
	var n := _living_prev
	if n < _living:
		n = _living
	if n <= 24:
		return UNIT_COOL
	var k := clampf((float(n) - 24.0) / 126.0, 0.0, 1.0)
	return UNIT_COOL + k * 8.0


func _bag_pick(key: String, n: int) -> int:
	if n <= 1:
		return 0
	var bag: Array = _bags.get(key, [])
	if bag.is_empty() or bag.size() != n:
		bag = []
		for i in n:
			bag.append(i)
		bag.shuffle()
		# 新一轮首句不得等于上轮末句
		var last := int(_bag_last.get(key, -1))
		if n > 1 and int(bag[0]) == last:
			var f0: Variant = bag.pop_front()
			bag.append(f0)
		_bags[key] = bag
	var idx := int(bag.pop_front())
	_bags[key] = bag
	_bag_last[key] = idx
	return clampi(idx, 0, n - 1)


func _tpl_pick(pool: String) -> Array:
	if pool == "IDLE":
		var a: Array = DATA.IDLE_A
		var bio_t := String(_map().get("biome", "winter"))
		var b: Array = MAP_INTEL.BIOME_IDLE_B.get(bio_t, DATA.IDLE_B)
		var c: Array = DATA.IDLE_C
		if a.is_empty() or b.is_empty() or c.is_empty():
			return []
		var mix := String(a[_bag_pick("mix_a", a.size())]) \
			+ String(b[_bag_pick("mix_b_" + bio_t, b.size())]) \
			+ String(c[_bag_pick("mix_c", c.size())])
		return ["mix_" + str(abs(mix.hash())), mix, "", ""]
	var tbl: Array = DATA.TEMPLATES.get(pool, [])
	if tbl.is_empty():
		return []
	var row: Array = tbl[_bag_pick("tpl_" + pool, tbl.size())]
	if row.is_empty():
		return []
	var raw := String(row[0])
	return ["tpl_" + pool + "_" + str(abs(raw.hash())), raw, "", ""]


func _fill(u: Node, text: String) -> String:
	if not text.contains("{"):
		return text
	var out := text
	if out.contains("{mate}"):
		out = out.replace("{mate}", _mate_name(u))
	if out.contains("{dir}"):
		out = out.replace("{dir}", _dir_word(u))
	if out.contains("{dist}"):
		out = out.replace("{dist}", str(_near_enemy_dist(u)))
	if out.contains("{target}"):
		out = out.replace("{target}", _enemy_word(u))
	if out.contains("{point}"):
		out = out.replace("{point}", _point_word(u))
	if out.contains("{map}") or out.contains("{title}") or out.contains("{landmark}") or out.contains("{weather}"):
		var mi := _map()
		if out.contains("{map}"):
			out = out.replace("{map}", String(mi.get("name", "战区")))
		if out.contains("{title}"):
			out = out.replace("{title}", String(mi.get("title", "前沿阵地")))
		if out.contains("{landmark}"):
			out = out.replace("{landmark}", MAP_INTEL.landmark_of(mi))
		if out.contains("{weather}"):
			out = out.replace("{weather}", MAP_INTEL.weather_word(mi))
	if out.contains("{foe_side}"):
		out = out.replace("{foe_side}", _foe_side_word(u))
	if out.contains("{ace}"):
		out = out.replace("{ace}", _ace_name(u, true))
	if out.contains("{"):
		if _ph_re == null:
			_ph_re = RegEx.new()
			_ph_re.compile("\\{[a-zA-Z0-9_]+\\}")
		out = _ph_re.sub(out, "", true).replace("  ", " ").strip_edges()
	return out


func _is_three_way() -> bool:
	var n_active := 0
	for k in _live_by_team.keys():
		if not (_live_by_team[k] as Array).is_empty():
			n_active += 1
	if n_active >= 3:
		return true
	if _game != null and is_instance_valid(_game):
		var cfg: Variant = _game.get("cfg")
		if cfg != null and is_instance_valid(cfg as Object):
			var tv: Variant = (cfg as Object).get("teams")
			if (tv is int or tv is float) and int(tv) >= 3:
				return true
	return false


func _team_name_zh(tm: int) -> String:
	match tm:
		0:
			return "蓝方"
		1:
			return "红方"
		2:
			return "叛军"
		_:
			return "敌军"


func _foe_side_word(u: Node) -> String:
	var ne := _near_enemy(u)
	if ne != null and is_instance_valid(ne):
		var etm := int(_f(ne, "team", -1.0))
		if etm >= 0:
			return _team_name_zh(etm)
	var my_tm := int(_f(u, "team", -1.0))
	if _is_three_way():
		return "对面"
	if my_tm == 0:
		return "红方"
	if my_tm == 1:
		return "蓝方"
	return "敌军"


func _unit_nick_zh(u: Node) -> String:
	if u == null or not is_instance_valid(u):
		return ""
	var rec: Variant = u.get("record")
	if rec == null or not is_instance_valid(rec as Object):
		return ""
	var raw := String((rec as Object).get("nick")).strip_edges()
	if raw == "":
		return ""
	var hud: Variant = _game.get_meta("spec_hud") if (_game != null and is_instance_valid(_game) and _game.has_meta("spec_hud")) else null
	if hud != null and is_instance_valid(hud as Object):
		var v_ui: Variant = (hud as Object).get("_veterans")
		if v_ui != null and is_instance_valid(v_ui as Object):
			var vm: Variant = (v_ui as Object).get("mgr")
			if vm != null and is_instance_valid(vm as Object) and (vm as Object).has_method("nick_zh"):
				return String((vm as Object).call("nick_zh", raw))
	return raw


func _ace_name(u: Node, allow_fallback: bool = true) -> String:
	var self_n := _unit_nick_zh(u)
	if self_n != "":
		return self_n
	if u != null and is_instance_valid(u) and (u is Node3D):
		var up := (u as Node3D).global_position
		var my_tm := int(_f(u, "team", -9.0))
		var mates: Array = _live_by_team.get(my_tm, [])
		var best_n := ""
		var best_d2 := 2025.0
		for m in mates:
			if m == u or not is_instance_valid(m) or not (m is Node3D):
				continue
			var mn := _unit_nick_zh(m as Node)
			if mn == "":
				continue
			var d2 := (m as Node3D).global_position.distance_squared_to(up)
			if d2 < best_d2:
				best_d2 = d2
				best_n = mn
		if best_n != "":
			return best_n
	return "老兵" if allow_fallback else ""


func _live_units() -> Array:
	if _t - _live_at < 1.0:
		return _live_cache
	# 注意：这里绝对不能清 _team_mem、_sig_hooked 或 _sig_queue。
	# 它们只应由 reset() 清理，否则每秒清空会导致反复重挂信号并丢弃待出队战斗事件。
	_team_c.clear()
	_ne_cache.clear()
	_mate_cache.clear()
	var out: Array = []
	for k in _prof.keys():
		var p: Dictionary = _prof[k]
		if bool(p.get("dead", false)):
			continue
		var m := instance_from_id(k)
		if m == null or not is_instance_valid(m):
			continue
		out.append(m)
	_live_cache = out
	_live_at = _t
	return out


func _near_enemy(u: Node) -> Node:
	if not (u is Node3D):
		return null
	var uid: int = u.get_instance_id()
	var cc: Variant = _ne_cache.get(uid)
	if cc != null:
		var ca: Array = cc
		if _t - float(ca[1]) < 1.2:
			var ce: Variant = ca[0]
			if ce == null:
				return null
			if is_instance_valid(ce as Object):
				return ce as Node
	var p0: Dictionary = _prof.get(uid, {})
	var tm := int(p0.get("team", -9))
	if tm < 0:
		tm = int(_f(u, "team", -9.0))
	var pool_opp: Array = []
	for tk in _live_by_team.keys():
		if int(tk) != tm:
			pool_opp.append_array(_live_by_team[tk] as Array)
	if pool_opp.is_empty():
		pool_opp = _live_units()
	var up := (u as Node3D).global_position
	var best: Node = null
	var bd := INF
	for m in pool_opp:
		if not (m is Node3D):
			continue
		var d2 := (m as Node3D).global_position.distance_squared_to(up)
		if d2 < bd:
			bd = d2
			best = m
	_ne_cache[uid] = [best, _t]
	return best


func _near_enemy_dist(u: Node) -> int:
	var e := _near_enemy(u)
	if e == null or not (u is Node3D):
		return 0
	var d := (e as Node3D).global_position.distance_to((u as Node3D).global_position)
	return int(clampf(roundf(d), 5.0, 400.0))


func _dir_word(u: Node) -> String:
	if not (u is Node3D):
		return "正前方"
	var e := _near_enemy(u)
	if e == null or not (e is Node3D):
		return "正前方"
	var tm := int(_f(u, "team", 0.0))
	var fwd := _advance_dir(tm)
	var d: Vector3 = (e as Node3D).global_position - (u as Node3D).global_position
	d.y = 0.0
	if d.length() < 0.5:
		return "正前方"
	d = d.normalized()
	var fd := fwd.dot(d)
	var sd := fwd.x * d.z - fwd.z * d.x
	if fd > 0.72:
		return "正前方"
	if fd < -0.6:
		return "正后方"
	if fd > 0.0:
		return "右前方" if sd > 0.0 else "左前方"
	return "右翼" if sd > 0.0 else "左翼"


func _team_centre(team: int) -> Vector3:
	var cc: Variant = _team_c.get(team)
	if cc != null:
		var ca: Array = cc
		if _t - float(ca[1]) < 1.2:
			return ca[0]
	var sum := Vector3.ZERO
	var n := 0
	for m in (_live_by_team.get(team, []) as Array):
		if not (m is Node3D):
			continue
		sum += (m as Node3D).global_position
		n += 1
	if n == 0:
		return Vector3.ZERO
	var v: Vector3 = sum / float(n)
	_team_c[team] = [v, _t]
	return v


func _advance_dir(team: int) -> Vector3:
	# 我方中心指向敌方中心：进攻方与防守方都能得到正确的"前"
	var me := _team_centre(team)
	var them := Vector3.ZERO
	var best_d2 := INF
	for tk in _live_by_team.keys():
		if int(tk) == team:
			continue
		var tc := _team_centre(int(tk))
		if tc == Vector3.ZERO:
			continue
		var d2 := tc.distance_squared_to(me)
		if d2 < best_d2:
			best_d2 = d2
			them = tc
	if them == Vector3.ZERO:
		return Vector3(1.0, 0.0, 0.0)
	var d := them - me
	d.y = 0.0
	if d.length() < 1.0:
		return Vector3(1.0, 0.0, 0.0)
	return d.normalized()


func _point_word(u: Node) -> String:
	# 最近的据点字母（capture_post.gd 的 letter），让台词锚定到 A/B/C
	if not (u is Node3D):
		return "前面"
	var ps := _posts()
	if ps.is_empty():
		return "前面"
	var up: Vector3 = (u as Node3D).global_position
	var best := ""
	var bd := 1e9
	for p in ps:
		if p == null or not is_instance_valid(p) or not (p is Node3D):
			continue
		var lt: Variant = (p as Node).get("letter")
		var ls := ""
		if lt is String or lt is StringName:
			ls = String(lt).strip_edges()
		if ls == "":
			continue
		var d := (p as Node3D).global_position.distance_squared_to(up)
		if d < bd:
			bd = d
			best = ls
	if best == "":
		return "前面"
	if best.length() > 2:
		best = best.substr(0, 2)
	return best + "点"


func _posts() -> Array:
	if _t - _posts_at < 10.0:
		return _posts_c
	_posts_at = _t
	_posts_c.clear()
	if not is_instance_valid(_game):
		return _posts_c
	var hud: Variant = _game.get_meta("spec_hud") if _game.has_meta("spec_hud") else null
	if is_instance_valid(hud) and hud.has_method("indexed_nodes"):
		_posts_c.append_array(hud.call("indexed_nodes", _game, "capture_post.gd", 256))
	else:
		_collect_posts(_game, _posts_c)
	return _posts_c


func _collect_posts(n: Node, out: Array) -> void:
	if n == null or not is_instance_valid(n):
		return
	if _script_path(n).contains("world/capture_post.gd"):
		out.append(n)
		return
	for c in n.get_children():
		if out.size() >= 12:
			return
		_collect_posts(c, out)


func _script_path(n: Node) -> String:
	if n == null or not is_instance_valid(n):
		return ""
	var sc: Variant = n.get_script()
	if sc == null:
		return ""
	return String((sc as Script).resource_path)


func _mate_name(u: Node) -> String:
	if not (u is Node3D):
		return "兄弟"
	var uid: int = u.get_instance_id()
	var mc: Variant = _mate_cache.get(uid)
	if mc != null:
		var ma: Array = mc
		if _t - float(ma[1]) < 1.2:
			return String(ma[0])
	var p0: Dictionary = _prof.get(uid, {})
	var tm := int(p0.get("team", -9))
	if tm < 0:
		tm = int(_f(u, "team", -9.0))
	var up := (u as Node3D).global_position
	var best: Node = null
	var bd := MATE_RANGE * MATE_RANGE
	for m in (_live_by_team.get(tm, []) as Array):
		if m == u or not (m is Node3D):
			continue
		var d2 := (m as Node3D).global_position.distance_squared_to(up)
		if d2 < bd:
			bd = d2
			best = m
	if best == null:
		_mate_cache[uid] = ["兄弟", _t]
		return "兄弟"
	var nm := _human_name(best)
	if nm == "":
		nm = "兄弟"
	if nm.length() > 14:
		nm = nm.substr(0, 14)
	_mate_cache[uid] = [nm, _t]
	return nm


func _human_name(u: Node) -> String:
	# 喊队友优先用真实姓/名（last/first），其次才看 spec_name/nick，绝不喊节点代号 BLUE_xx / RED_xx
	for k in ["last", "first", "surname"]:
		var s := _rec_str(u, k, "").strip_edges()
		if s != "":
			return s
	var rn := _rec_str(u, "name", "").strip_edges()
	if rn != "" and not rn.begins_with("BLUE_") and not rn.begins_with("RED_"):
		return rn
	if u.has_meta("spec_name"):
		var sn := String(u.get_meta("spec_name")).strip_edges()
		if sn != "" and not sn.begins_with("BLUE_") and not sn.begins_with("RED_"):
			return sn
	var nk := _rec_str(u, "nick", "").strip_edges()
	if nk != "" and not nk.begins_with("BLUE_") and not nk.begins_with("RED_"):
		return nk
	return ""


func _cls_text(u: Node) -> String:
	var t := _rec_str(u, "trade", "")
	var r := _rec_str(u, "role", "")
	var g := _rec_str(u, "cls", "")
	var bits := [t, r, g]
	var cv: Variant = u.get("cls")
	if cv is String or cv is StringName:
		bits.append(String(cv))
	elif cv is Object and is_instance_valid(cv as Object):
		var co := cv as Object
		for k in ["id", "key", "kind", "name", "word", "code", "role", "trade", "resource_name", "resource_path"]:
			var v: Variant = co.get(k)
			if v is String or v is StringName:
				var s := String(v)
				if s != "":
					bits.append(s)
	return "|".join(bits).to_lower()


func _unit_role_tag(u: Node) -> String:
	if u == null or not is_instance_valid(u):
		return ""
	var all := _cls_text(u)
	if all.contains("sniper") or all.contains("marksman") or all.contains("狙") or all.contains("精确"):
		return "SNIPER"
	if all.contains("machine") or all.contains("gunner") or all.contains("lmg") or all.contains("pkm") or all.contains("mg") or all.contains("机枪") or _truthy(u.get("_pkm_gun")):
		return "MG"
	if all.contains("medic") or all.contains("medevac") or all.contains("医") or _truthy(u.get("aid")):
		return "MEDIC"
	if all.contains("scout") or all.contains("recon") or all.contains("侦") or _truthy(u.get("recon_team")):
		return "SCOUT"
	if all.contains("anti") or all.contains("atgm") or all.contains("rpg") or all.contains("rocket") or all.contains("manpad") or all.contains("反坦克") or all.contains("爆破") or _truthy(u.get("atgm_team")) or _truthy(u.get("_rpg")) or _f(u, "rockets", 0.0) > 0.0:
		return "AT"
	if all.contains("engineer") or all.contains("sapper") or all.contains("工兵") or all.contains("mortar") or _truthy(u.get("mortar_team")):
		return "ENGINEER"
	if all.contains("assault") or all.contains("突击") or all.contains("smg") or all.contains("冲锋"):
		return "ASSAULT"
	if all.contains("rifle") or all.contains("步枪") or all.contains("步兵"):
		return "RIFLE"
	return ""


func _enemy_word(u: Node) -> String:
	var e := _near_enemy(u)
	if e == null:
		return "步兵"
	match _unit_role_tag(e):
		"MG":		return "机枪手"
		"SNIPER":	return "狙击手"
		"SCOUT":	return "侦察兵"
		"MEDIC":	return "医护兵"
		"AT":		return "反坦克手"
		"ENGINEER":	return "工兵"
		_:			return "步兵"


func _role_id(u: Node) -> String:
	if u == null or not is_instance_valid(u):
		return ""
	if _b(u, "is_leader"):
		return "LEADER"
	return _unit_role_tag(u)


func _rec_str(u: Node, key: String, def: String) -> String:
	if u == null or not is_instance_valid(u):
		return def
	var rec: Variant = u.get("record")
	if rec == null or not is_instance_valid(rec as Object):
		return def
	var v: Variant = (rec as Object).get(key)
	if typeof(v) == TYPE_STRING:
		return String(v)
	return def


func _emo(mind: float) -> String:
	var list: Array = DATA.EMOTIONS
	for e in list:
		var d: Dictionary = e
		if mind >= float(d.get("min", 0)) and mind <= float(d.get("max", 100)):
			return String(d.get("id", "CALM"))
	return "CALM"


# ------------------------------------------------------------------ 读原生字段

func _f(u: Node, key: String, def: float) -> float:
	if u == null or not is_instance_valid(u):
		return def
	var v: Variant = u.get(key)
	if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
		return float(v)
	return def


func _b(u: Node, key: String) -> bool:
	if u == null or not is_instance_valid(u):
		return false
	var v: Variant = u.get(key)
	if v is bool:
		return bool(v)
	return false


func _rec(u: Node, key: String, def: float) -> float:
	if u == null or not is_instance_valid(u):
		return def
	var r: Variant = u.get("record")
	if r == null or not is_instance_valid(r as Object):
		return def
	var v: Variant = (r as Object).get(key)
	if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
		return float(v)
	return def


func _mind(u: Node) -> float:
	if _sur != null and is_instance_valid(_sur as Object):
		var so := _sur as Object
		if so.has_method("despair_of"):
			var d: Variant = so.call("despair_of", u)
			if typeof(d) == TYPE_FLOAT or typeof(d) == TYPE_INT:
				return clampf((1.0 - float(d) / 8.0) * 100.0, 0.0, 100.0)
	return 70.0
