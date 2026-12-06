extends Node
## Defilade 观战 HUD 探针 v3（安全版）
##
## 相比 v2 的四处增强：
##   1) 只输出脚本自定义属性（PROPERTY_USAGE_SCRIPT_VARIABLE），
##      不再被 CharacterBody3D / RigidBody3D 的引擎原生属性挤占 limit。
##   2) 打印每个节点的直接子节点（找隐藏状态机 / 武器 / 背包组件）。
##   3) 增加载具、掩体系统的节点定位与属性 dump。
##   4) 【新增】后台累计统计行为字段的上升沿次数：跑几分钟后按 F4，
##      能直接看出 throwing / jam_state / plant_on / cover_entry_active
##      这些字段到底会不会翻转——为 0 就说明对应台词池是死代码。
##
## 全程只读，不做 var_to_str，不递归序列化。
## 手动 dump：F4（避开 HUD 占用的 F6~F11）
## 输出：游戏目录 spec_probe3.txt

const OUT_NAME := "spec_probe3.txt"
const TAG := "[spec-probe]"

## 全部路径均取自 spec_api.txt 的真实清单，不猜
const APIS := [
	# 单位
	"res://scripts/units/soldier.gd",
	"res://scripts/units/soldier_pose.gd",
	"res://scripts/units/mg_nest.gd",
	"res://scripts/ai/soldier_brain.gd",
	"res://scripts/ai/squad.gd",
	"res://scripts/ai/cover_system.gd",
	# 载具
	"res://scripts/vehicles/vehicle.gd",
	"res://scripts/vehicles/vehicle_crew.gd",
	"res://scripts/vehicles/troop_bay.gd",
	"res://scripts/vehicles/digger_rig.gd",
	"res://scripts/fx/era_fx.gd",
	# 全局 / 救援 / 战术
	"res://scripts/ai/tactical_map.gd",
	"res://scripts/logistics/repair_jobs.gd",
	# 原版 UI 模块（从 resources.zip 里的 dossier.gdc 字符串表挖到的真实路径）
	"res://scripts/ui/hud_look.gd",
	"res://scripts/ui/hud_size.gd",
	"res://scripts/ui/hull_card.gd",
	"res://scripts/ui/squad_card.gd",
	"res://scripts/ui/bubble_glass.gd",
	"res://scripts/ui/dossier.gd",
	# UI（生语气泡相关）
	"res://scripts/ui/hud.gd",
	"res://scripts/ui/field_radar.gd",
	"res://scripts/ui/rts_radar.gd",
	"res://scripts/fx/radio_chatter.gd",
]

## 需要统计上升沿的行为字段（就是对话管理器实际读取的那批）
const BEHAVE := [
	"throwing", "jam_state", "firing_rpg", "plant_on", "being_dragged",
	"active_drag", "surrendered", "surrender_now", "cuff_now", "cuffed",
	"cover_entry_active", "downed"
]

## 载具状态字段
const VSTATE := [
	"kind", "team", "hp", "retired", "mobility",
	"track_gone", "tracks_dead", "fuel_dry", "era_spent", "armour_multiplier"
]

const SCAN_EVERY := 2.0
const SCAN_CAP := 260

var _done := false
var _timer := 0.0
var _game: Node = null
var _scan_at := 0.0
var _edge := {}      # 字段 -> 累计上升沿次数
var _prev := {}      # uid * 64 + idx -> bool
var _now_on := {}    # 字段 -> 最近一次扫描时为真的单位数


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	print("%s v3 loaded" % TAG)


func _process(delta: float) -> void:
	_timer += delta
	if _game == null:
		_game = _get_game()
	# 统计必须一直跑：首次自动 dump 只是给个基线，真正有价值的累计量
	# 是跑几分钟后按 F9 出来的那份
	if _game != null and _timer - _scan_at >= SCAN_EVERY:
		_scan_at = _timer
		_scan_edges()
	if _done or _timer < 5.0 or _game == null:
		return
	_done = true
	_dump(_game)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo and ke.keycode == KEY_F4:
			var game := _get_game()
			if game != null:
				_dump(game)
				get_viewport().set_input_as_handled()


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


func _open() -> FileAccess:
	var dir := OS.get_executable_path().get_base_dir()
	return FileAccess.open(dir.path_join(OUT_NAME), FileAccess.WRITE)


func _script_path(o: Object) -> String:
	if o == null or not is_instance_valid(o):
		return "<none>"
	if not o.has_method("get_script"):
		return "<none>"
	var sc: Variant = o.get_script()
	if sc == null:
		return "<none>"
	return String((sc as Script).resource_path)


# 只输出标量与短引用，绝不做 var_to_str，避免循环引用递归
func _sv(v: Variant) -> String:
	match typeof(v):
		TYPE_NIL:
			return "<null>"
		TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING, TYPE_STRING_NAME:
			return str(v)
		TYPE_VECTOR2, TYPE_VECTOR3:
			return str(v)
		TYPE_OBJECT:
			var o := v as Object
			if o == null:
				return "<null>"
			if not is_instance_valid(o):
				return "<freed>"
			return "<%s %s>" % [o.get_class(), _script_path(o)]
		TYPE_ARRAY:
			return "Array[%d]" % (v as Array).size()
		TYPE_DICTIONARY:
			return "Dict[%d]" % (v as Dictionary).size()
		_:
			var s := str(v)
			if s.length() > 60:
				s = s.substr(0, 60) + "…"
			return s


# 与对话管理器同语义的真值判定
func _tv(v: Variant) -> bool:
	if v == null:
		return false
	var t := typeof(v)
	if t == TYPE_BOOL:
		return bool(v)
	if t == TYPE_INT or t == TYPE_FLOAT:
		return float(v) > 0.0
	if t == TYPE_OBJECT:
		return is_instance_valid(v as Object)
	return false


# ------------------------------------------------------------------ 上升沿统计

func _scan_edges() -> void:
	if _game == null or not is_instance_valid(_game):
		return
	# 每轮重算「当前为真」的数量，累计量只存在 _edge 里
	_now_on.clear()
	var units := _direct_units()
	var n := 0
	for u in units:
		if n >= SCAN_CAP:
			break
		n += 1
		var uid: int = (u as Node).get_instance_id()
		for i in BEHAVE.size():
			var f: String = String(BEHAVE[i])
			var cur := _tv((u as Node).get(f))
			var k: int = uid * 64 + i
			var prev: bool = bool(_prev.get(k, cur))
			if cur and not prev:
				_edge[f] = int(_edge.get(f, 0)) + 1
			_prev[k] = cur
			if cur:
				_now_on[f] = int(_now_on.get(f, 0)) + 1
	# 长局阵亡单位会让 _prev 键无限膨胀，超阈值直接重来（只损失一次跳变）
	if _prev.size() > 40000:
		_prev.clear()


func _direct_units() -> Array:
	var out: Array = []
	if _game == null:
		return out
	for c in _game.get_children():
		if c == null or not is_instance_valid(c):
			continue
		var nm := String(c.name)
		if nm.begins_with("BLUE_") or nm.begins_with("RED_"):
			out.append(c)
	return out


# ------------------------------------------------------------------ 主 dump

func _dump(game: Node) -> void:
	var f := _open()
	if f == null:
		push_warning("%s cannot open file" % TAG)
		return
	f.store_line("=== DEFILADE SPECTATOR PROBE v3 ===")
	f.store_line("time: %s" % Time.get_datetime_string_from_system())
	f.store_line("locale: %s" % TranslationServer.get_locale())
	f.store_line("uptime: %.1f s" % _timer)
	f.store_line("game: %s <%s> script=%s" % [game.name, game.get_class(), _script_path(game)])
	f.store_line("game children: %d" % game.get_child_count())
	f.flush()

	# 1) 关键节点定位
	var soldier: Node = _find_child_by_prefix(game, "BLUE_")
	var enemy: Node = _find_child_by_prefix(game, "RED_")
	var squad: Node = _find_child_by_prefix(game, "BLUE_Squad")
	var hud: Node = _find_by_script(game, "ui/hud.gd")
	var veh: Node = _find_by_script(game, "vehicles/vehicle.gd")
	var cover: Node = _find_by_script(game, "ai/cover_system.gd")
	f.store_line("")
	f.store_line("=== NODE HITS ===")
	f.store_line("  soldier(BLUE_) = %s" % ("none" if soldier == null else soldier.name))
	f.store_line("  enemy(RED_)   = %s" % ("none" if enemy == null else enemy.name))
	f.store_line("  squad         = %s" % ("none" if squad == null else squad.name))
	f.store_line("  vehicle       = %s" % ("none" if veh == null else veh.name))
	f.store_line("  cover system  = %s" % ("none" if cover == null else cover.name))
	f.store_line("  hud layer     = %s" % ("none" if hud == null else hud.name))
	f.flush()

	# 2) 行为字段上升沿统计（最有价值的一节）
	f.store_line("")
	f.store_line("=== BEHAVIOR EDGE COUNTS (since load) ===")
	f.store_line("  %-22s %-8s %s" % ["field", "edges", "now_on"])
	for bf in BEHAVE:
		var fs: String = String(bf)
		f.store_line("  %-22s %-8d %d" % [fs, int(_edge.get(fs, 0)), int(_now_on.get(fs, 0))])
	f.store_line("  (edges=0 说明该状态在本局从未翻转 -> 对应台词池不会触发)")
	f.flush()

	# 3) 士兵属性（含 cls / record 子对象，用于核实兵种与战绩真实字段）
	if soldier != null:
		f.store_line("")
		_dump_props(f, soldier, "SOLDIER " + str(soldier.name), 400)
		var cls_obj: Variant = soldier.get("cls")
		if cls_obj != null and cls_obj is Object and is_instance_valid(cls_obj as Object):
			f.store_line("")
			_dump_obj_props(f, cls_obj as Object, "CLS of " + str(soldier.name), 80)
		var rec_obj: Variant = soldier.get("record")
		if rec_obj != null and rec_obj is Object and is_instance_valid(rec_obj as Object):
			f.store_line("")
			_dump_obj_props(f, rec_obj as Object, "RECORD of " + str(soldier.name), 80)
		var brain: Node = soldier.get_node_or_null("Brain")
		if brain != null:
			f.store_line("")
			_dump_props(f, brain, "BRAIN of " + str(soldier.name), 300)
	if enemy != null:
		f.store_line("")
		_dump_props(f, enemy, "ENEMY " + str(enemy.name), 400)
	if squad != null:
		f.store_line("")
		_dump_props(f, squad, "SQUAD " + str(squad.name), 200)
		var cl: Variant = squad.call("cohesion_level") if squad.has_method("cohesion_level") else null
		var cp: Variant = squad.call("cohesion_progress") if _has_zero_arg(squad, "cohesion_progress") else null
		f.store_line("    cohesion_level()=%s  cohesion_progress()=%s" % [str(cl), str(cp)])
	if hud != null:
		f.store_line("")
		_dump_props(f, hud, "HUD " + str(hud.name), 200)

	# 4) 载具：属性 + 战场实况取值
	if veh != null:
		f.store_line("")
		_dump_props(f, veh, "VEHICLE " + str(veh.name), 400)
	f.store_line("")
	f.store_line("=== VEHICLE STATE (前 12 辆载具) ===")
	var vs: Array = []
	_collect_by_script(game, "vehicles/vehicle.gd", vs, 40)
	var shown := 0
	for v in vs:
		if shown >= 12:
			break
		if v == null or not is_instance_valid(v):
			continue
		var vn := v as Node
		var lbl := _sv(vn.call("label")) if _has_zero_arg(vn, "label") else "-"
		var line := "  %-24s dead=%s dress=%s lbl=%s" % [
			String(vn.name), str(vn.get("dead")), str(vn.get("dressing")), lbl
		]
		for key in VSTATE:
			var ks: String = String(key)
			line += " %s=%s" % [ks, _sv(vn.get(ks))]
		f.store_line(line)
		shown += 1
	f.store_line("  (已收集上限 %d；存活载具总数可能更多)" % vs.size())
	f.flush()

	# 5) game 自身属性表与相机/据点方法签名
	f.store_line("")
	f.store_line("=== GAME PROPERTY NAMES ===")
	var names := PackedStringArray()
	for p in game.get_property_list():
		var pn: String = str(p.get("name", ""))
		if pn == "" or pn.begins_with("metadata/") or pn == "script":
			continue
		names.append("%s:%s" % [pn, type_string(int(p.get("type", 0)))])
	f.store_line("  " + ", ".join(names))
	f.store_line("")
	f.store_line("=== GAME HAS-METHOD PROBE ===")
	# 这些方法存在的话，可以直接从 game 拿编制表，比遍历子节点稳
	for m in ["get_men", "men", "units", "soldier_list", "spectate", "is_spectate", "vehicles"]:
		f.store_line("  %s -> %s" % [m, str(game.has_method(m))])
	for cm in ["look_at_ground", "follow_camera", "stop_follow_camera", "camera_following", "camera_follow_target"]:
		f.store_line("  sig %s -> %s" % [cm, _method_sig(game, cm)])
	f.flush()

	# 5.5) 原版素材与设计 token
	f.store_line("")
	f.store_line("=== ORIGINAL UI ASSETS ===")
	var fb := ThemeDB.fallback_font
	f.store_line("  ThemeDB.fallback_font = %s" % ("null" if fb == null else fb.resource_path))
	f.store_line("  ThemeDB.fallback_font_size = %d" % ThemeDB.fallback_font_size)
	var dt := ThemeDB.get_default_theme()
	if dt != null:
		var df := dt.default_font
		f.store_line("  default_theme.font = %s  size=%d" % [
			"null" if df == null else df.resource_path, dt.default_font_size])
	_list_assets(f, "res://Assets", 2)
	_list_assets(f, "res://assets", 2)
	f.flush()

	# 5.85) 原版雷达实例的配色真值（rts_radar.gd 有 23 个 COL_*，全是实例属性）
	_dump_radar_colors(f)

	# 5.9) 原版 UI 节点树 + 真实样式参数（运行时读，不碰加密文件）
	_dump_ui_tree(f)

	# 6) 脚本 API
	f.store_line("")
	for path in APIS:
		_dump_api(f, path)

	f.store_line("")
	f.store_line("=== END ===")
	f.close()
	print("%s dumped -> %s" % [TAG, OUT_NAME])


func _dump_radar_colors(f: FileAccess) -> void:
	f.store_line("")
	f.store_line("=== NATIVE RADAR COLORS (rts_radar.gd) ===")
	var root := get_tree().root
	var rd := _find_by_script(root, "rts_radar.gd")
	if rd == null:
		f.store_line("  rts_radar instance: NOT FOUND")
	else:
		var keys: Array = []
		for md in rd.get_property_list():
			if String(md.get("name", "")).begins_with("COL_"):
				keys.append(String(md.get("name")))
		keys.sort()
		f.store_line("  node=%s  cols=%d" % [String(rd.name), keys.size()])
		for k in keys:
			var v: Variant = rd.get(k)
			if v is Color:
				var c := v as Color
				f.store_line("  %-20s %s  rgba(%.3f, %.3f, %.3f, %.3f)" % [
					k, c.to_html(), c.r, c.g, c.b, c.a])
	var fr := _find_by_script(root, "field_radar.gd")
	if fr != null:
		var sc: Variant = fr.get_script()
		if sc is GDScript:
			var cm: Dictionary = (sc as GDScript).get_script_constant_map()
			f.store_line("  field_radar: W=%.0f H=%.0f MARGIN=%.0f" % [
				float(cm.get("W", 0.0)), float(cm.get("H", 0.0)), float(cm.get("MARGIN", 0.0))])


var _ui_n := 0


func _dump_ui_tree(f: FileAccess) -> void:
	if not is_inside_tree():
		return
	f.store_line("")
	f.store_line("=== NATIVE UI TREE (visible controls) ===")
	_ui_n = 0
	var skip := _find_ours(get_tree().root)
	_ui_walk(get_tree().root, f, 0, skip)


func _find_ours(n: Node) -> Node:
	if n == null or not is_instance_valid(n):
		return null
	if _script_path(n).contains("spectator_hud.gd"):
		return n
	for c in n.get_children():
		var r := _find_ours(c)
		if r != null:
			return r
	return null


func _ui_walk(n: Node, f: FileAccess, depth: int, skip: Node) -> void:
	if n == null or _ui_n >= 1500 or depth > 12:
		return
	if n == skip:
		return
	if n is CanvasItem and not (n as CanvasItem).visible:
		return
	if n is Control:
		var c := n as Control
		_ui_n += 1
		var line := "%s%s (%s) %.0f,%.0f %dx%d" % [
			"  ".repeat(depth), String(c.name), c.get_class(),
			c.global_position.x, c.global_position.y, int(c.size.x), int(c.size.y)]
		# 面板样式：直接读运行时的 StyleBoxFlat 参数
		var sb: Variant = null
		if c is Panel or c is PanelContainer or c is Button:
			sb = c.get_theme_stylebox("panel" if not (c is Button) else "normal")
		if sb is StyleBoxFlat:
			var sf := sb as StyleBoxFlat
			line += " | bg=%s rim=%s bw=%d/%d/%d/%d rad=%d/%d pad=%.0f,%.0f,%.0f,%.0f" % [
				sf.bg_color.to_html(), sf.border_color.to_html(),
				sf.border_width_left, sf.border_width_top, sf.border_width_right, sf.border_width_bottom,
				sf.corner_radius_top_left, sf.corner_radius_bottom_right,
				sf.content_margin_left, sf.content_margin_top, sf.content_margin_right, sf.content_margin_bottom]
		# 字体：SystemFont 的话 font_names 就是真实字体名
		var fo: Variant = c.get_theme_font("font")
		if fo is SystemFont:
			line += " | sysfont=%s" % str((fo as SystemFont).font_names)
		elif fo is Font and String((fo as Font).resource_path) != "":
			line += " | font=%s" % String((fo as Font).resource_path)
		var fs2 := c.get_theme_font_size("font_size")
		if fs2 > 0:
			line += " | fs=%d" % fs2
		f.store_line(line)
	for ch in n.get_children():
		_ui_walk(ch, f, depth + 1, skip)


func _list_assets(f: FileAccess, root: String, depth: int) -> void:
	var d := DirAccess.open(root)
	if d == null:
		return
	d.list_dir_begin()
	var nm := d.get_next()
	var sub: Array = []
	while nm != "":
		if d.current_is_dir():
			f.store_line("  [D] " + root.path_join(nm))
			sub.append(root.path_join(nm))
		else:
			var low := nm.to_lower()
			if low.ends_with(".ttf") or low.ends_with(".otf") or low.ends_with(".woff2") \
				or low.ends_with(".theme") or low.ends_with(".tres") or low.ends_with(".res"):
				f.store_line("  " + root.path_join(nm))
		nm = d.get_next()
	d.list_dir_end()
	if depth > 1:
		for s2 in sub:
			if String(s2).to_lower().contains("font") or String(s2).to_lower().contains("ui") \
				or String(s2).to_lower().contains("theme") or String(s2).to_lower().contains("gui"):
				_list_assets(f, String(s2), depth - 1)


func _has_zero_arg(o: Object, mname: String) -> bool:
	if o == null or not is_instance_valid(o):
		return false
	for md in o.get_method_list():
		if String(md.get("name", "")) == mname:
			var ar: Variant = md.get("args", [])
			return (ar is Array) and (ar as Array).is_empty()
	return false


func _method_sig(o: Object, mname: String) -> String:
	if o == null or not is_instance_valid(o):
		return "none"
	for md in o.get_method_list():
		if String(md.get("name", "")) == mname:
			var ar: Variant = md.get("args", [])
			var parts := PackedStringArray()
			if ar is Array:
				for a in (ar as Array):
					parts.append("%s:%s" % [String(a.get("name", "")), type_string(int(a.get("type", 0)))])
			return "(%s)" % ", ".join(parts)
	return "missing"


func _dump_obj_props(f: FileAccess, o: Object, label: String, limit: int) -> void:
	if o == null or not is_instance_valid(o):
		f.store_line("--- %s <freed>" % label)
		return
	f.store_line("--- %s <%s> script=%s" % [label, o.get_class(), _script_path(o)])
	var count := 0
	for p in o.get_property_list():
		var usage := int(p.get("usage", 0))
		if not (usage & PROPERTY_USAGE_SCRIPT_VARIABLE):
			continue
		var pn: String = str(p.get("name", ""))
		if pn == "" or pn == "script":
			continue
		if count >= limit:
			f.store_line("    ... (truncated at %d)" % limit)
			break
		count += 1
		f.store_line("    %-30s %-12s = %s" % [pn, type_string(typeof(o.get(pn))), _sv(o.get(pn))])
	f.flush()


func _dump_props(f: FileAccess, n: Node, label: String, limit: int) -> void:
	if n == null or not is_instance_valid(n):
		f.store_line("--- %s <freed>" % label)
		return
	f.store_line("--- %s <%s> script=%s" % [label, n.get_class(), _script_path(n)])
	f.store_line("    groups: %s" % str(n.get_groups()))
	var kids := PackedStringArray()
	for c in n.get_children():
		if c == null or not is_instance_valid(c):
			continue
		kids.append("%s<%s>" % [String(c.name), c.get_class()])
	f.store_line("    children(%d): %s" % [kids.size(), ", ".join(kids)])
	var count := 0
	var skipped := 0
	for p in n.get_property_list():
		# 只保留脚本自定义变量，滤掉 Transform/Collision/Physics 等引擎原生属性
		var usage := int(p.get("usage", 0))
		if not (usage & PROPERTY_USAGE_SCRIPT_VARIABLE):
			skipped += 1
			continue
		var pn: String = str(p.get("name", ""))
		if pn == "" or pn == "script":
			continue
		if count >= limit:
			f.store_line("    ... (truncated at %d)" % limit)
			break
		count += 1
		var v: Variant = n.get(pn)
		f.store_line("    %-30s %-12s = %s" % [pn, type_string(typeof(v)), _sv(v)])
	f.store_line("    (#script vars=%d, engine props skipped=%d)" % [count, skipped])
	f.flush()


func _dump_api(f: FileAccess, path: String) -> void:
	f.store_line("=== API %s ===" % path)
	var res: Variant = load(path)
	if res == null:
		f.store_line("  MISSING")
		f.flush()
		return
	if not (res is GDScript):
		f.store_line("  not a GDScript: %s" % str(res))
		f.flush()
		return
	var gs := res as GDScript
	var props := PackedStringArray()
	for p in gs.get_script_property_list():
		props.append("%s:%s" % [str(p.get("name", "")), type_string(int(p.get("type", 0)))])
	f.store_line("  props(%d): %s" % [props.size(), ", ".join(props)])
	var ms := PackedStringArray()
	for m in gs.get_script_method_list():
		ms.append(str(m.get("name", "")))
	f.store_line("  methods(%d): %s" % [ms.size(), ", ".join(ms)])
	var ss := PackedStringArray()
	for s in gs.get_script_signal_list():
		ss.append(str(s.get("name", "")))
	f.store_line("  signals: %s" % ", ".join(ss))
	var consts := gs.get_script_constant_map()
	var ck := consts.keys()
	ck.sort()
	var cs := PackedStringArray()
	for k in ck:
		cs.append("%s=%s" % [str(k), _sv(consts[k])])
	f.store_line("  consts: %s" % ", ".join(cs))
	f.flush()


# ------------------------------------------------------------------ 查找工具

func _find_child_by_prefix(n: Node, prefix: String) -> Node:
	for c in n.get_children():
		if String(c.name).begins_with(prefix):
			return c
	return null


func _find_by_script(n: Node, needle: String) -> Node:
	if _script_path(n).contains(needle):
		return n
	for c in n.get_children():
		var r := _find_by_script(c, needle)
		if r != null:
			return r
	return null


func _find_by_group(n: Node, grp: String) -> Node:
	if n.is_in_group(grp):
		return n
	for c in n.get_children():
		var r := _find_by_group(c, grp)
		if r != null:
			return r
	return null


func _collect_by_script(n: Node, needle: String, out: Array, cap: int) -> void:
	if out.size() >= cap:
		return
	if _script_path(n).contains(needle):
		out.append(n)
		return
	for c in n.get_children():
		if out.size() >= cap:
			return
		_collect_by_script(c, needle, out, cap)
