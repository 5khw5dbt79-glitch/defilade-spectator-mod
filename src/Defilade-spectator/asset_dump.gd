extends Node
## Defilade 原版资源提取器 v1（全程只读，只往游戏根目录 asset_dump/ 写）
##
## 阶段：
##   1) boot 后 2 帧：枚举 res:// 全树 -> asset_dump/index.txt
##   2) 紧接着：导出已知 9 个 gdshader 源码 -> asset_dump/shaders/
##   3) 再接着：导出 Assets/models 等目录的场景/网格/材质 -> asset_dump/res/
##   4) 进局后约 6 秒：士兵脚本常量 + 节点树 + 材质参数 + PackedScene 快照
##   5) F9 手动重跑士兵快照
##
## 输出全部落在 Defilade.exe 同目录 asset_dump/，不碰 pck 与任何原文件。

const TAG := "[asset-dump]"
const OUT := "asset_dump"
const MAX_MB := 96          # 单文件读取上限，超过只记路径不 load
const CAP_PER_DIR := 300    # 单目录处理上限
## true = 跳过已完成的全量枚举/文本/车辆导出，只补跑士兵与模型（快）
const SKIP_HEAVY := true

## res:// 里被代码 load 的 shader，路径来自已提取的字符串表
const SHADERS := [
	"res://shaders/stance_ghost.gdshader",
	"res://shaders/stance_ghost_xray.gdshader",
	"res://shaders/bridge_ghost.gdshader",
	"res://shaders/bridge_ghost_xray.gdshader",
	"res://shaders/fpv_vhs.gdshader",
	"res://shaders/thermal_heat.gdshader",
	"res://shaders/thermal_scope.gdshader",
	"res://shaders/tutorial_spotlight.gdshader",
	"res://shaders/ui_guide_glow.gdshader",
]

## 需要真正 load 并落盘的目录（其余目录只进索引，避免拉爆内存）
const MODEL_ROOTS := [
	"res://Assets/models",
	"res://Assets/units UI",
	"res://Assets/defences",
	"res://Assets/Vehicles/lowpoly",
	"res://Assets/technicals",
]

const RES_EXTS := ["scn", "glb", "gltf", "res", "mesh"]

## 包内以纯文本形式存在的文件：直接读原文，保真度 100%
const TEXT_EXTS := [
	"gdshader", "gdshaderinc", "import", "json", "cfg", "txt", "svg", "godot",
	"ps1", "bat", "cmd", "py",
]

## 需要 dump 方法签名的脚本
const SIG_TARGETS := [
	"res://scripts/ai/squad.gd",
	"res://scripts/ai/assault_play.gd",
	"res://scripts/ai/direct_control.gd",
]

## 需要展开常量表的脚本（枚举/字典/数组一律递归展开，不折叠成 Dict[n]）
const PROBE_SCRIPTS := [
	"res://scripts/ai/squad.gd",
	"res://scripts/ai/soldier_brain.gd",
	"res://scripts/ai/field_order.gd",
	"res://scripts/ai/standing_order.gd",
	"res://scripts/ai/assault_play.gd",
	"res://scripts/ai/ammo_orders.gd",
	"res://scripts/ai/ai_scheduler.gd",
	"res://scripts/ai/direct_control.gd",
	"res://scripts/ai/squad_formation.gd",
	"res://scripts/units/soldier.gd",
	"res://scripts/units/soldier_class.gd",
	"res://scripts/ui/command.gd",
]

var _walk_budget := 0
var _game: Node = null
var _soldier_done := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_log("loader attached")
	await get_tree().process_frame
	await get_tree().process_frame
	if not SKIP_HEAVY:
		await _stage_enum()
		await _stage_text()
		await _stage_shaders()
		await _stage_models()
	await _stage_enums()
	await _stage_sigs()
	await _stage_soldier_models()
	await _wait_game()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo and ke.keycode == KEY_F9:
			var g := _get_game()
			if g != null:
				_soldier_done = false
				await _stage_soldier(g)
				get_viewport().set_input_as_handled()


# ------------------------------------------------------------------ 阶段 0 常量枚举

func _stage_enums() -> void:
	var f := _open_text(OUT + "/enums.txt")
	if f == null:
		return
	f.store_line("=== SCRIPT CONSTANT MAPS  %s ===" % Time.get_datetime_string_from_system())
	for p: String in PROBE_SCRIPTS:
		var gs: Variant = load(p)
		f.store_line("")
		f.store_line("=== %s ===" % p)
		if not (gs is GDScript):
			f.store_line("  MISSING or not GDScript: %s" % str(gs))
			await get_tree().process_frame
			continue
		var g := gs as GDScript
		var cm: Dictionary = g.get_script_constant_map()
		var keys: Array = cm.keys()
		keys.sort()
		f.store_line("  consts=%d  methods=%d  props=%d" % [
			cm.size(), g.get_script_method_list().size(), g.get_script_property_list().size()])
		for k in keys:
			var v: Variant = cm[k]
			if v is Resource:
				f.store_line("  %-22s = <%s %s>" % [String(k), (v as Resource).get_class(), _rp(v as Resource)])
			else:
				f.store_line("  %-22s = %s" % [String(k), _deep(v, 0)])
		_log("enums: %s  consts=%d" % [p, cm.size()])
		await get_tree().process_frame
	f.close()
	_log("enums.txt written")


# ------------------------------------------------------------------ 阶段 0.5 方法签名

func _stage_sigs() -> void:
	var f := _open_text(OUT + "/sigs.txt")
	if f == null:
		return
	f.store_line("=== METHOD SIGNATURES  %s ===" % Time.get_datetime_string_from_system())
	for p: String in SIG_TARGETS:
		var gs: Variant = load(p)
		f.store_line("")
		f.store_line("=== %s ===" % p)
		if not (gs is GDScript):
			f.store_line("  MISSING")
			await get_tree().process_frame
			continue
		var g := gs as GDScript
		f.store_line("--- props ---")
		for pd in g.get_script_property_list():
			var pn := String(pd.get("name", ""))
			if pn == "" or pn == "script":
				continue
			f.store_line("  %-28s %s" % [pn, type_string(int(pd.get("type", 0)))])
		f.store_line("--- methods ---")
		for md in g.get_script_method_list():
			f.store_line("  " + _sig_of(md as Dictionary))
		_log("sigs: %s" % p)
		await get_tree().process_frame
	f.close()
	_log("sigs.txt written")


func _sig_of(md: Dictionary) -> String:
	var ps := PackedStringArray()
	var args: Array = md.get("args", [])
	var defs: Array = md.get("default_args", [])
	var start := args.size() - defs.size()
	for i in args.size():
		var a: Dictionary = args[i]
		var txt := "%s: %s" % [String(a.get("name", "")), type_string(int(a.get("type", 0)))]
		if start >= 0 and i >= start and (i - start) < defs.size():
			txt += " = " + str(defs[i - start])
		ps.append(txt)
	var ret: Dictionary = md.get("return", {})
	return "%s(%s) -> %s" % [String(md.get("name", "")), String(", ").join(ps), type_string(int(ret.get("type", 0)))]


# ------------------------------------------------------------------ 阶段 1 枚举

func _stage_enum() -> void:
	var files: Array[String] = []
	await _walk("res://", files, 0)
	var ext := {}
	for p in files:
		var e := p.get_extension().to_lower()
		if e == "":
			e = "<none>"
		ext[e] = int(ext.get(e, 0)) + 1
	var keys: Array = ext.keys()
	keys.sort()

	var f := _open_text(OUT + "/index.txt")
	if f != null:
		f.store_line("=== res:// TREE  %d files  %s ===" % [files.size(), Time.get_datetime_string_from_system()])
		f.store_line("")
		f.store_line("--- extension counts ---")
		for k in keys:
			f.store_line("  %-10s %d" % [String(k), int(ext[k])])
		f.store_line("")
		f.store_line("--- paths ---")
		for p in files:
			f.store_line(p)
		f.close()
	_log("enum: %d files -> index.txt" % files.size())


func _walk(root: String, out: Array[String], depth: int) -> void:
	if depth > 12:
		return
	var d := DirAccess.open(root)
	if d == null:
		return
	var dirs: Array[String] = []
	d.list_dir_begin()
	var nm := d.get_next()
	while nm != "":
		if d.current_is_dir():
			if not nm.begins_with(".") and nm != "addons" and nm != "asset_dump":
				dirs.append(root.path_join(nm))
		else:
			out.append(root.path_join(nm))
		nm = d.get_next()
	d.list_dir_end()
	for sub in dirs:
		await _walk(sub, out, depth + 1)
	_walk_budget += 1
	if _walk_budget % 30 == 0:
		await get_tree().process_frame


# ------------------------------------------------------------------ 阶段 1.5 原文直读

func _stage_text() -> void:
	var files: Array[String] = []
	await _walk("res://", files, 0)
	var ok := 0
	var skip := 0
	for p: String in files:
		var e := p.get_extension().to_lower()
		if not (e in TEXT_EXTS):
			continue
		if p.contains("/.godot/"):
			continue
		var fh := FileAccess.open(p, FileAccess.READ)
		if fh == null:
			skip += 1
			continue
		var txt := fh.get_as_text()
		var sz := fh.get_length()
		fh.close()
		if sz == 0 or txt.contains(String.chr(0)):
			skip += 1
			continue
		_write_text(OUT + "/text/" + p.trim_prefix("res://"), txt)
		ok += 1
		if ok % 50 == 0:
			await get_tree().process_frame
	_log("text: %d exported, %d skipped" % [ok, skip])


# ------------------------------------------------------------------ 阶段 2 shader

func _stage_shaders() -> void:
	var ok := 0
	for p: String in SHADERS:
		var r: Variant = ResourceLoader.load(p)
		if not (r is Shader):
			_log("shader MISSING/not Shader: %s -> %s" % [p, str(r)])
			continue
		var code: String = String((r as Shader).code)
		var dst: String = OUT + "/shaders/" + p.get_file()
		_write_text(dst, code)
		ok += 1
		_log("shader %s  code=%d chars  uniforms=%d" % [p, code.length(), (r as Shader).get_shader_uniform_list().size()])
		await get_tree().process_frame
	_log("shaders: %d/%d exported" % [ok, SHADERS.size()])


# ------------------------------------------------------------------ 阶段 3 资源

func _stage_models() -> void:
	var n := 0
	for root: String in MODEL_ROOTS:
		var files: Array[String] = []
		await _walk(root, files, 0)
		_log("scan %s -> %d entries" % [root, files.size()])
		var per := 0
		for p: String in files:
			if per >= CAP_PER_DIR:
				break
			per += 1
			await _export_one(p)
			n += 1
	_log("models: processed %d entries" % n)


func _export_one(raw: String) -> void:
	var p := raw.trim_suffix(".remap")
	var e := p.get_extension().to_lower()
	if not (e in RES_EXTS):
		return
	var fh := FileAccess.open(p, FileAccess.READ)
	if fh == null:
		return
	var sz := fh.get_length()
	fh.close()
	if sz <= 0 or sz > MAX_MB * 1024 * 1024:
		_log("skip(size %d): %s" % [sz, p])
		return
	var r := ResourceLoader.load(p)
	if r == null:
		_log("load FAILED: %s" % p)
		return
	var dst := OUT + "/res/" + p.trim_prefix("res://")
	var out_path := dst.get_basename()
	if r is PackedScene:
		out_path += ".scn"
	elif r is Material:
		out_path += ".tres"
	else:
		out_path += ".res"
	var err := ResourceSaver.save(r, _abs(out_path))
	if err != OK:
		# 绝对路径不可写时走 user:// 中转再复制
		DirAccess.make_dir_recursive_absolute(_abs(out_path).get_base_dir())
		var tmp := "user://dump_tmp/" + p.get_file()
		DirAccess.make_dir_recursive_absolute("user://dump_tmp")
		var e2 := ResourceSaver.save(r, tmp)
		if e2 == OK:
			DirAccess.copy_absolute(ProjectSettings.globalize_path(tmp), _abs(out_path))
			err = OK
			_log("save(user://) %s -> %s (%d)" % [p, out_path, sz])
	if err != OK:
		_log("save FAILED %s err=%d" % [p, err])
	await get_tree().process_frame


# ------------------------------------------------------------------ 阶段 3.5 士兵模型（不依赖进局）

const SOLDIER_MODELS := [
	"res://Assets/models/soldier.glb",
	"res://Assets/models/realistic_soldier.glb",
	"res://Assets/New soldier/Swat.fbx",
	"res://Assets/West/mc_1.gltf",
	"res://Assets/West/ru_1.gltf",
	"res://Assets/West/mc_crew.gltf",
	"res://Assets/West/ru_ratnik.gltf",
	"res://Assets/West/ru_naval.gltf",
]

func _stage_soldier_models() -> void:
	DirAccess.make_dir_recursive_absolute(_abs(OUT + "/soldier"))
	var idx := _open_text(OUT + "/soldier/models.txt")
	for mp: String in SOLDIER_MODELS:
		var r: Variant = ResourceLoader.load(mp)
		if not (r is PackedScene):
			if idx != null:
				idx.store_line("MISSING %s -> %s" % [mp, str(r)])
			_log("soldier model missing: " + mp)
			continue
		var packed := r as PackedScene
		var out := OUT + "/soldier/" + mp.get_file().get_basename()
		DirAccess.make_dir_recursive_absolute(_abs(out).get_base_dir())
		# 优先写文本 .tscn（导出模板的文本 saver 已验证可用），失败回退二进制 .scn
		var err := ResourceSaver.save(packed, _abs(out + ".tscn"))
		if err != OK:
			err = ResourceSaver.save(packed, _abs(out + ".scn"))
		if err != OK:
			var tmp := "user://dump_tmp/" + mp.get_file().get_basename() + ".tscn"
			DirAccess.make_dir_recursive_absolute("user://dump_tmp")
			if ResourceSaver.save(packed, tmp) == OK:
				DirAccess.copy_absolute(ProjectSettings.globalize_path(tmp), _abs(out + ".tscn"))
				err = OK
		_log("soldier model %s -> %s.tscn err=%d" % [mp, out, err])
		# 只 instantiate 不进树：脚本 _ready 不会跑，安全
		var inst: Node = packed.instantiate()
		if inst != null:
			if idx != null:
				idx.store_line("")
				idx.store_line("=== %s  root=%s<%s> ===" % [mp, inst.name, inst.get_class()])
				_dump_inst(inst, idx, 0)
			inst.free()
		await get_tree().process_frame
	if idx != null:
		idx.close()


func _dump_inst(n: Node, f: FileAccess, depth: int) -> void:
	if depth > 6:
		return
	var pad: String = "  ".repeat(depth)
	f.store_line("%s%s <%s>" % [pad, String(n.name), n.get_class()])
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		var mesh := mi.mesh
		f.store_line("%s  mesh=%s surfaces=%d" % [pad, _rp(mesh), 0 if mesh == null else mesh.get_surface_count()])
		if mesh != null:
			for i in mesh.get_surface_count():
				f.store_line("%s  surf[%d] %s" % [pad, i, _mat_text(mi.get_active_material(i))])
	elif n is Skeleton3D:
		var sk := n as Skeleton3D
		f.store_line("%s  bones=%d" % [pad, sk.get_bone_count()])
		var bn := PackedStringArray()
		for i in sk.get_bone_count():
			bn.append(sk.get_bone_name(i))
		f.store_line("%s  bone names: %s" % [pad, String(", ").join(bn)])
	elif n is AnimationPlayer:
		var ap := n as AnimationPlayer
		var list := ap.get_animation_list()
		f.store_line("%s  animations=%d" % [pad, list.size()])
		var names := PackedStringArray()
		for a in list:
			names.append(String(a))
		if names.size() > 30:
			f.store_line("%s  clips(first 30 of %d): %s" % [pad, names.size(), String(", ").join(names.slice(0, 30))])
		else:
			f.store_line("%s  clips: %s" % [pad, String(", ").join(names)])
	for c in n.get_children():
		_dump_inst(c, f, depth + 1)


# ------------------------------------------------------------------ 阶段 4 士兵

func _wait_game() -> void:
	var ticks := 0
	while ticks < 900:
		await get_tree().create_timer(1.0).timeout
		ticks += 1
		if _game == null:
			_game = _get_game()
		if _game != null:
			await get_tree().create_timer(6.0).timeout
			await _stage_soldier(_game)
			await _stage_squad_probe(_game)
			return
	_log("game never became available")


func _stage_soldier(game: Node) -> void:
	if _soldier_done or game == null or not is_instance_valid(game):
		return
	var s := _find_soldier(game)
	if s == null:
		_log("soldier not found")
		return
	_soldier_done = true
	_log("soldier snapshot: %s" % s.name)

	# 1) 脚本常量：这里能看到 preload 的模型路径
	var f := _open_text(OUT + "/soldier/consts.txt")
	if f != null:
		var sc: Variant = s.get_script()
		f.store_line("=== soldier.gd consts  %s ===" % s.name)
		if sc is GDScript:
			var cm: Dictionary = (sc as GDScript).get_script_constant_map()
			var keys: Array = cm.keys()
			keys.sort()
			for k in keys:
				var v: Variant = cm[k]
				f.store_line("%s = %s" % [String(k), _sv(v)])
		f.close()

	# 2) 节点树 + mesh 路径 + 材质参数 + 骨骼
	var t := _open_text(OUT + "/soldier/tree.txt")
	if t != null:
		t.store_line("=== soldier tree: %s <%s> ===" % [s.name, s.get_class()])
		t.store_line("script=%s  children=%d" % [_sp(s), s.get_child_count()])
		_walk_nodes(s, t, 0)
		# _body 是真正的骨骼模型实例，单独展开
		var body: Variant = s.get("_body")
		if body is Node and is_instance_valid(body as Node):
			t.store_line("")
			t.store_line("=== _body subtree: %s <%s> ===" % [String((body as Node).name), (body as Node).get_class()])
			_walk_nodes(body as Node, t, 0)
		t.close()

	# 3) 骨骼 pose（bind 之外的运行姿态，便于对齐复刻）
	var sk := _find_skel(s)
	if sk != null:
		var b := _open_text(OUT + "/soldier/bones.txt")
		if b != null:
			b.store_line("=== bones: %d ===" % sk.get_bone_count())
			for i in sk.get_bone_count():
				b.store_line("%-32s parent=%d  rest=%s  pose=%s" % [
					sk.get_bone_name(i), sk.get_bone_parent(i),
					_sv(sk.get_bone_rest(i)), _sv(sk.get_bone_pose(i))])
			b.close()

	# 4) PackedScene 快照：运行时节点树 -> 可离线打开的 .scn
	_own(s, s)
	var ps := PackedScene.new()
	var err := ps.pack(s)
	var scene_path := OUT + "/soldier/soldier_snapshot.tscn"
	if err == OK:
		var e2 := ResourceSaver.save(ps, _abs(scene_path))
		if e2 != OK:
			scene_path = OUT + "/soldier/soldier_snapshot.scn"
			e2 = ResourceSaver.save(ps, _abs(scene_path))
		_log("snapshot pack=OK save=%d -> %s" % [e2, scene_path])
		if e2 != OK:
			_write_text(OUT + "/soldier/snapshot_error.txt", "ResourceSaver.save err=%d\npath=%s\n" % [e2, scene_path])
	else:
		_log("snapshot pack FAILED err=%d" % err)

	# 5) 材质参数汇总：代码 new 出来的材质也能落到文本
	var m := _open_text(OUT + "/soldier/materials.txt")
	if m != null:
		m.store_line("=== materials on soldier ===")
		_collect_mats(s, m)
		m.close()


func _stage_squad_probe(game: Node) -> void:
	var f := _open_text(OUT + "/squad_probe.txt")
	if f == null:
		return
	var arr: Variant = game.get("squads")
	if not (arr is Array) or (arr as Array).is_empty():
		f.store_line("no squads")
		f.close()
		return
	var n := mini(4, (arr as Array).size())
	for i in n:
		var sq: Variant = (arr as Array)[i]
		if not (sq is Node) or not is_instance_valid(sq as Node):
			continue
		var s := sq as Node
		f.store_line("=== squad %d: %s <%s> ===" % [i, String(s.name), s.get_class()])
		for key in ["cmd", "cmd_at", "field_order", "standing", "standing_until", "formation",
				"ammo_auto", "ammo_save", "ammo_rev", "ammo_hold", "callsign", "team", "player",
				"suppressing", "enemy_pinned", "assault", "plan", "flank_side", "flank_stage",
				"leader", "chosen_leader"]:
			f.store_line("  %-14s = %s" % [String(key), _deep(s.get(key), 0)])
		for m in ["cohesion_level", "cohesion_progress"]:
			if s.has_method(m):
				f.store_line("  %s() = %s" % [m, _deep(s.call(m), 0)])
		var members: Variant = s.get("members")
		if members is Array:
			var ma := members as Array
			f.store_line("  members(%d) first_type=%s first=%s" % [
				ma.size(),
				type_string(typeof(ma[0])) if ma.size() > 0 else "-",
				str(ma[0]) if ma.size() > 0 else "-"])
		f.store_line("")
	f.close()
	_log("squad_probe.txt written")


func _collect_mats(n: Node, f: FileAccess) -> void:
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		var mesh := mi.mesh
		if mesh != null:
			for i in mesh.get_surface_count():
				var mat := mi.get_active_material(i)
				var sp: String = OUT + "/soldier/mat_%s_%d" % [String(mi.name).validate_filename(), i]
				f.store_line("-- %s surface[%d] mesh=%s surf=%s" % [
					String(mi.name), i, _rp(mesh), _rp(mesh.surface_get_material(i)),
				])
				f.store_line("   active: %s" % _mat_text(mat))
				if mat != null:
					var e := ResourceSaver.save(mat, sp + ".tres")
					if e != OK:
						e = ResourceSaver.save(mat, sp + ".res")
					f.store_line("   saved: %s (err %d)" % [sp, e])
	for c in n.get_children():
		_collect_mats(c, f)


func _walk_nodes(n: Node, f: FileAccess, depth: int) -> void:
	if depth > 8:
		return
	var line: String = "%s%s <%s> script=%s" % ["  ".repeat(depth), String(n.name), n.get_class(), _sp(n)]
	if n is Node3D:
		var t3 := n as Node3D
		line += " pos=%s" % str(t3.position)
	f.store_line(line)
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		var mesh := mi.mesh
		f.store_line("%s  mesh=%s surfaces=%d" % ["  ".repeat(depth), _rp(mesh), 0 if mesh == null else mesh.get_surface_count()])
		if mesh != null:
			for i in mesh.get_surface_count():
				f.store_line("%s  surf[%d] override=%s" % ["  ".repeat(depth), i, _mat_text(mi.get_active_material(i))])
	elif n is Skeleton3D:
		f.store_line("%s  bones=%d" % ["  ".repeat(depth), (n as Skeleton3D).get_bone_count()])
	elif n is CollisionShape3D:
		f.store_line("%s  shape=%s" % ["  ".repeat(depth), _rp((n as CollisionShape3D).shape)])
	for c in n.get_children():
		_walk_nodes(c, f, depth + 1)


func _find_skel(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n as Skeleton3D
	for c in n.get_children():
		var r := _find_skel(c)
		if r != null:
			return r
	return null


func _own(n: Node, root: Node) -> void:
	for c in n.get_children():
		if c.owner == null:
			c.owner = root
		_own(c, root)


# ------------------------------------------------------------------ 工具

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


func _find_prefix(n: Node, prefix: String) -> Node:
	for c in n.get_children():
		if String(c.name).begins_with(prefix):
			return c
	return null


func _find_soldier(game: Node) -> Node:
	var arr: Variant = game.get("soldiers")
	if arr is Array and (arr as Array).size() > 0:
		var o: Variant = (arr as Array)[0]
		if o is Node and is_instance_valid(o as Node):
			return o as Node
	var re := RegEx.new()
	re.compile("^(BLUE|RED)_\\d+$")
	for c in game.get_children():
		if re.search(String(c.name)) != null:
			return c
	return _find_prefix(game, "BLUE_")


func _sv(v: Variant) -> String:
	match typeof(v):
		TYPE_NIL:
			return "<null>"
		TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING, TYPE_STRING_NAME, TYPE_VECTOR2, TYPE_VECTOR3:
			return str(v)
		TYPE_OBJECT:
			var o := v as Object
			if o == null:
				return "<null>"
			if not is_instance_valid(o):
				return "<freed>"
			if o is Resource:
				return "<%s path=%s>" % [o.get_class(), _rp(o as Resource)]
			return "<%s %s>" % [o.get_class(), _sp(o as Node)]
		TYPE_ARRAY:
			return "Array[%d]" % (v as Array).size()
		TYPE_DICTIONARY:
			return "Dict[%d]" % (v as Dictionary).size()
		_:
			var s := str(v)
			return s.substr(0, 80) if s.length() > 80 else s


## 递归展开字典/数组：常量表里的枚举不能折叠成 Dict[n]
func _deep(v: Variant, depth: int) -> String:
	if depth > 5:
		return "…"
	match typeof(v):
		TYPE_DICTIONARY:
			var d := v as Dictionary
			var ps := PackedStringArray()
			for k in d.keys():
				ps.append("%s=%s" % [str(k), _deep(d[k], depth + 1)])
			return "{" + String(", ").join(ps) + "}"
		TYPE_ARRAY:
			var a := v as Array
			var qs := PackedStringArray()
			for i in a:
				qs.append(_deep(i, depth + 1))
			return "[" + String(", ").join(qs) + "]"
		TYPE_OBJECT:
			return _sv(v)
		_:
			return str(v)


func _mat_text(m: Material) -> String:
	if m == null:
		return "<null>"
	var s: String = "<%s%s>" % [m.get_class(), "" if m.resource_path == "" else " path=" + m.resource_path]
	if m is StandardMaterial3D:
		var sm := m as StandardMaterial3D
		s += " albedo=%s metal=%.2f rough=%.2f spec=%.2f" % [
			sm.albedo_color.to_html(), sm.metallic, sm.roughness, sm.metallic_specular]
		if sm.albedo_texture != null:
			s += " tex=%s" % _rp(sm.albedo_texture)
		if sm.normal_texture != null:
			s += " nrm=%s" % _rp(sm.normal_texture)
		if sm.transparency != 0:
			s += " transp=%d" % sm.transparency
		if sm.cull_mode != 0:
			s += " cull=%d" % sm.cull_mode
	elif m is ShaderMaterial:
		var shm := m as ShaderMaterial
		s += " shader=%s" % ("<null>" if shm.shader == null else _rp(shm.shader))
		for p in shm.get_property_list():
			var pn := String(p.get("name", ""))
			if pn.begins_with("shader_parameter/"):
				s += " %s=%s" % [pn.trim_prefix("shader_parameter/"), _sv(shm.get(pn))]
	return s


func _rp(r: Resource) -> String:
	if r == null:
		return "<null>"
	return "<none>" if r.resource_path == "" else r.resource_path


func _sp(o: Object) -> String:
	if o == null or not is_instance_valid(o):
		return "<none>"
	if not o.has_method("get_script"):
		return "<none>"
	var sc: Variant = o.get_script()
	if sc == null:
		return "<none>"
	return String((sc as Script).resource_path)


func _abs(rel: String) -> String:
	return OS.get_executable_path().get_base_dir().path_join(rel)


func _open_text(rel: String) -> FileAccess:
	var a := _abs(rel)
	DirAccess.make_dir_recursive_absolute(a.get_base_dir())
	var f := FileAccess.open(a, FileAccess.WRITE)
	if f == null:
		_log("cannot open " + rel)
	return f


func _write_text(rel: String, txt: String) -> void:
	var f := _open_text(rel)
	if f != null:
		f.store_string(txt)
		f.close()


func _log(msg: String) -> void:
	print("%s %s" % [TAG, msg])
	var a := _abs(OUT + "/log.txt")
	DirAccess.make_dir_recursive_absolute(a.get_base_dir())
	var f := FileAccess.open(a, FileAccess.READ_WRITE)
	if f == null:
		f = FileAccess.open(a, FileAccess.WRITE)
	if f != null:
		f.seek_end()
		f.store_line("%s  %s" % [Time.get_time_string_from_system(), msg])
		f.close()
