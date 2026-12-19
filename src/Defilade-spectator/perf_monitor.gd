extends RefCounted
## HUD 独立性能监测 + 动态降频 + 卡顿现场记录器 + 原版物理/AI 负载归因
## 由 spectator_hud.gd 挂载，低开销热路径记录（无闭包/无每帧分配）

const HITCH_MS_DEFAULT := 80.0
const HITCH_COOLDOWN_S := 2.0
const HITCH_MAX_BYTES := 524288
const TIER_HYSTERESIS_S := 1.8

const MOD_KEYS := ["tick", "scan_full", "scan_fast", "minimap", "stars", "killfeed", "card", "bubble", "chain"]

var _sum_us := {}
var _max_us := {}
var _last_us := {}
var _cnt := {}

var _win_sum_us := {}
var _win_cnt := {}
var _win_max_us := {}

var _ema_dt := 0.0167
var _fps := 60.0
var _tier := 0
var _tier_hold_until := 0.0
var _match_age := 0.0
var _last_hitch_t := -99.0
var _hitch_count := 0
var _hitch_path := ""
var _last_verdict := "均衡"
var _last_mod_ms := 0.0
var _last_phys_ms := 0.0
var _last_native_ms := 0.0
var _last_draw_calls := 0
var _last_phys_objs := 0


func _init() -> void:
	for k in MOD_KEYS:
		_sum_us[k] = 0.0
		_max_us[k] = 0.0
		_last_us[k] = 0.0
		_cnt[k] = 0
		_win_sum_us[k] = 0.0
		_win_max_us[k] = 0.0
		_win_cnt[k] = 0
	var base := OS.get_executable_path().get_base_dir()
	_hitch_path = base.path_join("asset_dump/hitch_log.txt")


func reset_match() -> void:
	_match_age = 0.0
	_tier = 0
	_tier_hold_until = 0.0
	reset_window()


func reset_window() -> void:
	for k in MOD_KEYS:
		_win_sum_us[k] = 0.0
		_win_max_us[k] = 0.0
		_win_cnt[k] = 0


func add_sample(key: String, us: float) -> void:
	if us < 0.0:
		return
	_last_us[key] = us
	_sum_us[key] = float(_sum_us.get(key, 0.0)) + us
	_cnt[key] = int(_cnt.get(key, 0)) + 1
	if us > float(_max_us.get(key, 0.0)):
		_max_us[key] = us
	_win_sum_us[key] = float(_win_sum_us.get(key, 0.0)) + us
	_win_cnt[key] = int(_win_cnt.get(key, 0)) + 1
	if us > float(_win_max_us.get(key, 0.0)):
		_win_max_us[key] = us


func end(key: String, t0_usec: int) -> void:
	add_sample(key, float(Time.get_ticks_usec() - t0_usec))


func tier() -> int:
	return _tier


func fps() -> float:
	return _fps


func verdict() -> String:
	return _last_verdict


func hitch_count() -> int:
	return _hitch_count


func lens_gap() -> float:
	match _tier:
		0:
			return 0.016
		1:
			return 0.032
		2:
			return 0.062
		_:
			return 0.100


func card_gap() -> float:
	match _tier:
		0:
			return 0.05
		1:
			return 0.08
		2:
			return 0.14
		_:
			return 0.25


func ammo_gap() -> float:
	match _tier:
		0:
			return 0.08
		1:
			return 0.14
		2:
			return 0.22
		_:
			return 0.35


func stars_gap_ms() -> int:
	match _tier:
		0:
			return 33
		1:
			return 50
		2:
			return 90
		_:
			return 150


func killfeed_gap_ms() -> int:
	match _tier:
		0:
			return 150
		1:
			return 250
		2:
			return 450
		_:
			return 750


func minimap_gap() -> float:
	match _tier:
		0:
			return 0.16
		1:
			return 0.25
		2:
			return 0.40
		_:
			return 0.70


func bubble_gap() -> float:
	match _tier:
		0:
			return 0.016
		1:
			return 0.025
		2:
			return 0.045
		_:
			return 0.075


func ui_gap(unit_total: int) -> float:
	var base := 0.20
	if unit_total > 130:
		base = 0.45
	elif unit_total > 90:
		base = 0.32
	match _tier:
		0:
			return base
		1:
			return maxf(base, 0.32)
		2:
			return maxf(base, 0.55)
		_:
			return maxf(base, 0.90)


func step_frame(raw_dt: float, now_t: float, force_perf: bool, paused: bool, unit_counts: Vector4i, chain_ms: float = 0.0) -> void:
	if raw_dt <= 0.0:
		return
	var clamped_dt := minf(raw_dt, 0.5)
	_match_age += clamped_dt
	_ema_dt = lerpf(_ema_dt, clamped_dt, 0.10)
	var eng_fps := float(Engine.get_frames_per_second())
	var dt_fps := 1.0 / maxf(_ema_dt, 0.001)
	_fps = eng_fps if eng_fps > 1.0 else dt_fps

	# 动态降频（带迟滞防抖）
	var want_tier := 0
	if _fps < 22.0:
		want_tier = 3
	elif _fps < 35.0:
		want_tier = 2
	elif _fps < 50.0:
		want_tier = 1
	if force_perf and want_tier < 2:
		want_tier = 2
	if want_tier > _tier:
		_tier = want_tier
		_tier_hold_until = now_t + TIER_HYSTERESIS_S
	elif want_tier < _tier and now_t >= _tier_hold_until:
		_tier = want_tier
		_tier_hold_until = now_t + TIER_HYSTERESIS_S

	if chain_ms > 0.0:
		add_sample("chain", chain_ms * 1000.0)

	# 采样原版物理/渲染/AI 负载
	var proc_ms := float(Performance.get_monitor(Performance.TIME_PROCESS)) * 1000.0
	var phys_ms := float(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)) * 1000.0
	var mod_frame_ms := _estimate_mod_frame_ms()
	var native_other_ms := maxf(0.0, proc_ms - mod_frame_ms)
	_last_mod_ms = mod_frame_ms
	_last_phys_ms = phys_ms
	_last_native_ms = native_other_ms
	_last_draw_calls = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	_last_phys_objs = int(Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS))

	var chain_now_ms := float(_last_us.get("chain", 0.0)) / 1000.0
	if chain_now_ms >= 20.0:
		_last_verdict = "指挥链尖峰"
	elif mod_frame_ms >= 6.0 and mod_frame_ms >= (phys_ms + native_other_ms) * 0.45:
		_last_verdict = "HUD偏重"
	elif phys_ms >= maxf(8.0, native_other_ms * 0.9):
		_last_verdict = "原版物理"
	elif native_other_ms >= 14.0:
		_last_verdict = "原版AI/脚本"
	elif _last_draw_calls > 1800:
		_last_verdict = "渲染批次"
	else:
		_last_verdict = "均衡"

	# 卡顿现场记录器（忽略开局前 3 秒加载、暂停与后台切窗 >1.5s）
	var frame_ms := raw_dt * 1000.0
	if not paused and _match_age > 3.0 and frame_ms >= HITCH_MS_DEFAULT and raw_dt < 1.5 and (now_t - _last_hitch_t) >= HITCH_COOLDOWN_S:
		_last_hitch_t = now_t
		_hitch_count += 1
		_record_hitch(frame_ms, proc_ms, phys_ms, mod_frame_ms, native_other_ms, unit_counts)

	# 每次短帧清掉瞬时 last_us，避免下一帧误计入上一帧的模块
	for k in MOD_KEYS:
		_last_us[k] = 0.0


func _estimate_mod_frame_ms() -> float:
	var tot_us := 0.0
	for k in ["minimap", "stars", "killfeed", "card", "bubble", "chain", "scan_full", "scan_fast"]:
		tot_us += float(_last_us.get(k, 0.0))
	# tick 已包含部分子项，仅在无独立子项时兜底
	var tick_us := float(_last_us.get("tick", 0.0))
	return maxf(tot_us, tick_us) / 1000.0


func _record_hitch(frame_ms: float, proc_ms: float, phys_ms: float, mod_ms: float, native_ms: float, counts: Vector4i) -> void:
	var pairs := int(Performance.get_monitor(Performance.PHYSICS_3D_COLLISION_PAIRS))
	var nodes := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var orphans := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var mem_mb := float(Performance.get_monitor(Performance.MEMORY_STATIC)) / 1048576.0
	var tag := "[%s]" % _last_verdict
	var ts := Time.get_time_string_from_system()
	var line := "%s #%d %s frame=%.1fms fps=%.0f tier=T%d | mod=%.2fms (tick=%.2f scanF=%.2f scan=%.2f map=%.2f stars=%.2f feed=%.2f card=%.2f bub=%.2f chain=%.2f) | native_phys=%.2fms native_other=%.2fms proc=%.2fms | draw=%d phys_obj=%d pairs=%d nodes=%d orphan=%d mem=%.1fMB | units b=%d r=%d g=%d v=%d" % [
		ts, _hitch_count, tag, frame_ms, _fps, _tier, mod_ms,
		float(_last_us.get("tick", 0.0)) / 1000.0,
		float(_last_us.get("scan_full", 0.0)) / 1000.0,
		float(_last_us.get("scan_fast", 0.0)) / 1000.0,
		float(_last_us.get("minimap", 0.0)) / 1000.0,
		float(_last_us.get("stars", 0.0)) / 1000.0,
		float(_last_us.get("killfeed", 0.0)) / 1000.0,
		float(_last_us.get("card", 0.0)) / 1000.0,
		float(_last_us.get("bubble", 0.0)) / 1000.0,
		float(_last_us.get("chain", 0.0)) / 1000.0,
		phys_ms, native_ms, proc_ms,
		_last_draw_calls, _last_phys_objs, pairs, nodes, orphans, mem_mb,
		counts.x, counts.y, counts.z, counts.w,
	]
	print("[perf-hitch] " + line)
	_append_hitch_file(line)


func _append_hitch_file(line: String) -> void:
	var dir_path := _hitch_path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir_path):
		DirAccess.make_dir_recursive_absolute(dir_path)
	if FileAccess.file_exists(_hitch_path):
		var rf := FileAccess.open(_hitch_path, FileAccess.READ)
		if rf != null:
			var sz := rf.get_length()
			if sz > HITCH_MAX_BYTES:
				var keep := rf.get_as_text().right(HITCH_MAX_BYTES / 2)
				rf.close()
				var wf := FileAccess.open(_hitch_path, FileAccess.WRITE)
				if wf != null:
					wf.store_line("--- rotated ---")
					wf.store_string(keep)
					wf.store_line(line)
					wf.close()
				return
			rf.close()
		var af := FileAccess.open(_hitch_path, FileAccess.READ_WRITE)
		if af != null:
			af.seek_end()
			af.store_line(line)
			af.close()
			return
	var nf := FileAccess.open(_hitch_path, FileAccess.WRITE)
	if nf != null:
		nf.store_line(line)
		nf.close()


func status_chip() -> String:
	return "FPS %.0f · T%d · %s" % [_fps, _tier, _last_verdict]


func write_report(f: FileAccess, counts: Vector4i) -> void:
	var proc_ms := float(Performance.get_monitor(Performance.TIME_PROCESS)) * 1000.0
	var phys_ms := float(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)) * 1000.0
	var pairs := int(Performance.get_monitor(Performance.PHYSICS_3D_COLLISION_PAIRS))
	var nodes := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var orphans := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var mem_mb := float(Performance.get_monitor(Performance.MEMORY_STATIC)) / 1048576.0
	var tot_budget := maxf(proc_ms + phys_ms, 0.001)
	var mod_pct := clampf(_last_mod_ms / tot_budget * 100.0, 0.0, 100.0)
	var phys_pct := clampf(phys_ms / tot_budget * 100.0, 0.0, 100.0)
	var other_pct := maxf(0.0, 100.0 - mod_pct - phys_pct)

	f.store_line("--- HUD PERF MODULES ---")
	f.store_line("fps=%.1f tier=T%d hitches=%d verdict=%s units(b=%d r=%d g=%d v=%d)" % [
		_fps, _tier, _hitch_count, _last_verdict, counts.x, counts.y, counts.z, counts.w
	])
	for k in MOD_KEYS:
		var c := int(_win_cnt.get(k, 0))
		var avg_ms := float(_win_sum_us.get(k, 0.0)) / (1000.0 * float(maxi(c, 1)))
		var max_ms := float(_win_max_us.get(k, 0.0)) / 1000.0
		f.store_line("  %-10s avg=%.3fms max=%.3fms n=%d" % [k, avg_ms, max_ms, c])
	f.store_line("--- NATIVE VS MOD LOAD ---")
	f.store_line("proc=%.2fms phys=%.2fms mod_est=%.2fms (mod=%.1f%% phys=%.1f%% native_ai_other=%.1f%%)" % [
		proc_ms, phys_ms, _last_mod_ms, mod_pct, phys_pct, other_pct
	])
	f.store_line("draw_calls=%d phys_active_3d=%d collision_pairs=%d nodes=%d orphans=%d mem=%.1fMB" % [
		_last_draw_calls, _last_phys_objs, pairs, nodes, orphans, mem_mb
	])
	reset_window()
