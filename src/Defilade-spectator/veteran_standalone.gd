extends Node
## Defilade 正式版 v0.1.250 纯老兵档案 + 赛后战报独立挂载入口
## 作者：RyanGevin
## 用法：通过 Defilade-Veterans.cmd（--veterans-only）或创建 veterans_only.on 单独启动，
## 不加载 spectator_hud.gd 与 command_chain.gd，仅提供：
##   老兵服役档案(Alt+J) / 实时战术击杀播报(Alt+K) / 3D军衔星标 / 9大战区地区王牌称号 / 赛后战报自动归档

var _ui: Control = null


func _ready() -> void:
	var scr := load("res://Defilade-spectator/hud_veteran_ui.gd") as GDScript
	if scr != null and scr.can_instantiate():
		_ui = scr.new() as Control
		if _ui != null:
			_ui.call("init", null, self)
			print("[veteran-standalone] independent veteran dossier & AAR summary ready")
