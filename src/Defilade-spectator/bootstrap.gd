extends Node

func _init() -> void:
	var dir := OS.get_executable_path().get_base_dir()
	var pack := dir.path_join("Defilade.original.pck")
	if not FileAccess.file_exists(pack):
		pack = dir.get_base_dir().path_join("Defilade.pck")
	if not ProjectSettings.load_resource_pack(pack, false):
		push_error("[spectator] Cannot mount " + pack)
	else:
		print("[spectator] Retail pack mounted: ", pack)

func _is_veterans_only(base: String) -> bool:
	if FileAccess.file_exists(base.path_join("Defilade-spectator/veterans_only.on")):
		return true
	for a in OS.get_cmdline_args():
		if String(a) == "--veterans-only":
			return true
	for ua in OS.get_cmdline_user_args():
		if String(ua) == "--veterans-only":
			return true
	return false

func _is_split_child() -> bool:
	return OS.get_environment("DEFILADE_BATTLE") != "" and DisplayServer.get_name() == "headless"

func _enter_tree() -> void:
	var base := OS.get_executable_path().get_base_dir()
	var list: Array = []
	if _is_split_child():
		# SoloSplit 无头战斗子进程仅挂载指挥链逻辑，不加载 HUD / 倍速 UI / 独立老兵界面
		if FileAccess.file_exists(base.path_join("Defilade-spectator/chain.on")):
			list = ["Defilade-spectator/command_chain.gd"]
	elif _is_veterans_only(base):
		list = ["Defilade-spectator/veteran_standalone.gd"]
	else:
		list = ["Defilade-speed/speed_patch.gd", "Defilade-spectator/spectator_hud.gd", "Defilade-spectator/command_chain.gd"]
	for rel in list:
		if String(rel).ends_with("command_chain.gd") and not FileAccess.file_exists(base.path_join("Defilade-spectator/chain.on")):
			continue
		var script := load("res://" + String(rel)) as GDScript
		if script and script.can_instantiate():
			var child := script.new() as Node
			if child:
				add_child(child)
				print("[bootstrap] ", String(rel).get_file().get_basename(), " attached", " (headless)" if _is_split_child() else "")
		else:
			push_error("[bootstrap] failed loading " + String(rel))
