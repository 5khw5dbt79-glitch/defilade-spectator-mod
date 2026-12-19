extends RefCounted
# v3.1.0 · RyanGevin
const MAP_INTEL = preload("res://Defilade-spectator/map_intel.gd")
const RATES := [1.0,1.5,2.5]
const RANK_ZH := ["列兵","上等兵","下士","中士","上士"]
const AIR_RANK_ZH := ["少尉","中尉","上尉","少校","中校"]
const ACE_TITLE_POOLS := {
	"west": {
		"medic":     ["火线天使", "白衣牛仔", "救命稻草", "死神克星", "急救老爹", "血袋守护者", "仁心大兵"],
		"armor_air": ["铁骑牛仔", "重装骑兵", "云端游侠", "钢铁野马", "低空死神", "轰鸣巨兽", "空中警长"],
		"sniper":    ["鹰眼", "荒野枪手", "冷血牛仔", "死神点名", "绝命扳机", "幽灵神射", "百步穿杨"],
		"heavy_at":  ["开罐器", "拆迁办", "铁锤", "雷霆炮手", "坦克终结者", "烈焰狂徒", "重装火神"],
		"assault":   ["孤狼", "疯狗", "尖刀排长", "老兵不死", "狂战士", "战壕恶魔", "无畏大兵"],
		"recon":     ["夜鹰", "荒野游侠", "丛林幽灵", "顺风耳", "猎豹", "暗夜斥候", "迷雾行者"],
		"engineer":  ["万能扳手", "拆弹老手", "架桥先锋", "铁匠", "阵地管家", "爆破鬼才", "防线基石"],
	},
	"east": {
		"medic":     ["近卫医官", "雪原灯塔", "白衣铁骨", "不死鸟", "战地圣手", "生命之盾", "红星救星"],
		"armor_air": ["钢铁洪流", "红星铁骑", "冻土巨兽", "履带碾压者", "近卫车长", "陆战之王", "苍穹铁翼"],
		"sniper":    ["雪原幽灵", "冷瞳", "静默猎手", "冻土死神", "无声裁决", "冰冷准星", "远距收割"],
		"heavy_at":  ["战争之神", "钢铁粉碎者", "重锤", "炮火覆盖", "破甲先锋", "攻坚之王", "毁灭重炮"],
		"assault":   ["近卫尖兵", "不屈之魂", "破阵先锋", "铁血步兵", "刺刀见红", "百战余生", "苍狼"],
		"recon":     ["敌后尖兵", "雪地夜枭", "幽灵耳目", "暗影斥候", "潜行者", "冰原游侠", "斥候之王"],
		"engineer":  ["工兵之魂", "筑垒大师", "排雷专家", "钢铁工匠", "前线后盾", "工事建筑师", "地雷克星"],
	},
	"rebels": {
		"medic":     ["荒野游医", "提灯大夫", "死里逃生", "救命先生", "战场郎中", "白衣游侠"],
		"armor_air": ["铁皮车神", "废土铁骑", "沙暴战车", "暗夜飞手", "顽铁车长", "游击重甲"],
		"sniper":    ["沙暴猎手", "孤烟冷枪", "岩缝幽灵", "远山鹰眼", "毒蝎射手", "无声火线"],
		"heavy_at":  ["土炮先锋", "钢甲克星", "破铁锤", "伏击炮手", "街巷雷霆", "拆甲老手"],
		"assault":   ["大漠孤狼", "自由斗士", "暗夜突击", "百战老炮", "顽石尖兵", "烈火游侠"],
		"recon":     ["游击耳目", "夜行渡鸦", "荒原斥候", "风沙哨兵", "暗影眼线", "麻雀"],
		"engineer":  ["地道工匠", "埋雷老手", "废墟巧手", "破障铁匠", "陷阱大师", "暗道先锋"],
	},
	"axis": {
		"medic":     ["铁血医官", "暗夜提灯", "渡鸦克星", "止血大师", "血线守护", "抢救先锋", "战地华佗"],
		"armor_air": ["黑骑士", "钢甲骑士", "铁壁", "装甲梦魇", "重甲突击", "铁壳幽灵", "天穹猎手"],
		"sniper":    ["毒蛇之眼", "暗夜狙击", "冷酷准星", "幽冥枪手", "死神瞄具", "一枪入魂", "穿云箭"],
		"heavy_at":  ["穿甲梦魇", "攻城重锤", "坦克杀手", "阵地清道夫", "烈焰风暴", "硝烟主宰", "重炮手"],
		"assault":   ["风暴突击", "收割者", "暗影", "血手", "近战之王", "冲锋在前", "敢死队长"],
		"recon":     ["夜枭", "黑森斥候", "隐身刺客", "无影手", "先知", "暗夜行者", "静默耳目"],
		"engineer":  ["要塞工兵", "铁十字工匠", "爆破专家", "巧手", "防线铁匠", "战地鬼才", "万能修补"],
	},
	"default": {
		"medic":     ["战地圣手", "续命师", "救星", "仁心", "急救王牌"],
		"armor_air": ["钢铁车长", "移动堡垒", "重装先锋", "钢铁壁垒", "云端猎手"],
		"sniper":    ["神枪手", "千里眼", "锁头大师", "幽灵射手", "绝命子弹"],
		"heavy_at":  ["雷霆", "爆破狂徒", "火力压制", "轰炸机", "铁锤"],
		"assault":   ["突击王牌", "无畏者", "孤狼", "老兵不死", "尖刀"],
		"recon":     ["斥候之王", "潜行者", "夜枭", "迷雾行者", "顺风耳"],
		"engineer":  ["工兵之魂", "排雷专家", "铁匠", "防线基石", "巧手"],
	},
}
const FACTION_OVERFLOW_PREFIXES := {
	"west":    ["王牌·", "硬汉·", "传奇·", "老练·", "无畏·"],
	"east":    ["近卫·", "红星·", "铁血·", "不朽·", "血战·"],
	"rebels":  ["游击·", "铁骨·", "荒原·", "顽强·", "暗夜·"],
	"axis":    ["骑士·", "铁甲·", "风暴·", "冷酷·", "绝境·"],
	"default": ["血战·", "铁血·", "传奇·", "王牌·", "老练·"],
}
const FACTION_STYLE_MAP := {
	"USA": "west", "US": "west", "NATO": "west", "UK": "west", "ALLIES": "west", "BLUE": "west",
	"USSR": "east", "RU": "east", "SOVIET": "east", "RED": "east", "WARSAW": "east",
	"REBELS": "rebels", "REBEL": "rebels", "MILITIA": "rebels", "INSURGENT": "rebels",
	"GER": "axis", "DE": "axis", "AXIS": "axis", "WEHRMACHT": "axis",
}
const NICK_ZH := {
	"DOC":"战地医生",
	"TIN-OPENER":"开罐器",
	"LUCKY":"幸运儿",
	"CAT":"九命猫",
	"WARDEN":"典狱长",
	"HAMMER":"铁锤",
	"HAWKEYE":"鹰眼",
	"IRONCLAD":"铁壁",
	"DEADEYE":"神枪手",
	"REAPER":"收割者",
	"THE WOLF":"孤狼",
	"GHOST":"幽灵",
	"HAWK":"猎鹰",
	"SPARROW":"麻雀",
	"THE TEACHER":"教头",
	"THE MECHANIC":"技师",
	"STONE":"磐石",
	"FALCON":"隼",
	"SMOKE":"硝烟",
	"RAVEN":"渡鸦",
	"THE OLD MAN":"老爹",
	"DUST":"尘埃",
	"THE TAILOR":"裁缝",
	"IRON":"生铁",
	"SHADOW":"暗影",
	"THE FOX":"老狐",
	"LANTERN":"提灯",
	"THUNDER":"惊雷",
	"NEEDLE":"钢针",
	"THE BAKER":"面包师",
	"SCORPION":"毒蝎",
	"WINTER":"寒冬",
	"BRIDGE":"铁桥",
	"THE DOCTOR":"大夫",
}
const DEED_RANK_ZH := {
	"PRIVATE":"列兵","PRIVATE FIRST CLASS":"上等兵","CORPORAL":"下士","SERGEANT":"中士","STAFF SERGEANT":"上士",
	"RYADOVOY":"列兵","YEFREYTOR":"上等兵","MLADSHIY SERZHANT":"下士","SERZHANT":"中士","STARSHIY SERZHANT":"上士",
	"SECOND LIEUTENANT":"少尉","FIRST LIEUTENANT":"中尉","CAPTAIN":"上尉","MAJOR":"少校","LIEUTENANT COLONEL":"中校",
	"LEYTENANT":"少尉","STARSHIY LEYTENANT":"中尉","KAPITAN":"上尉","MAYOR":"少校","PODPOLKOVNIK":"中校",
	"RECRUIT":"新兵","FIGHTER":"战士","HARDENED":"老兵","VETERAN":"骨干","CHIEF":"头领",
}
const UNIT_ZH := {
	"SOLDIER":"士兵","RIFLEMAN":"步枪手","GUNNER":"机枪手","LMG":"机枪手","MARKSMAN":"精确射手","SNIPER":"狙击手",
	"MEDIC":"医护兵","SUPPORT":"支援兵","ROCKET":"火箭兵","AT":"反坦兵","DRONE OP":"无人机手","MORTAR NO.1":"迫击炮手",
	"MORTAR NO.2":"迫击炮副手","MEDEVAC":"医疗后送","ENGINEER":"工兵","TANK CREW":"坦克乘员","CREW":"乘员",
	"PORTER":"搬运兵","MANPADS":"防空射手","ATGM GUNNER":"反坦导弹手","ATGM NO.2":"反坦副手","SPOTTER":"观察手","OFFICER":"军官",
}
var game: Node
var book: Node
var net: Variant
var native: Variant
var royale: Variant
var last_aar_idx := 0
var seen_xp := {}
var boosts := {}
var pending := {}
var reserved := {}
var aliases := {}
var waiting := []
var memorial := {}
var roster := {}
var marks := []
var history := []
var rate := 0
var bonus := false
var home := -1
var epoch := -1
var offline := false
var map_info: Dictionary = {}
var discipline := preload("res://Defilade-spectator/commissar_mgr.gd").new()
var feed := preload("res://Defilade-spectator/hud_killfeed.gd").new()

func api(path: String) -> Variant:
	if ResourceLoader.exists(path):
		return load(path)
	return null

func connect_native() -> void:
	net = api("res://scripts/core/net.gd")
	native = api("res://scripts/units/veterancy.gd")
	royale = api("res://scripts/modes/royale.gd")
	print("[v31] net=",net != null," credit=",native != null," royale=",royale != null," solo=",solo())

func solo() -> bool:
	if net == null or not net.has_method("is_client") or not net.has_method("is_host"):
		return false
	return not net.call("is_client") and not net.call("is_host")

func reset_state() -> void:
	restore({})
	discipline.reset()
	seen_xp.clear()
	pending.clear()
	reserved.clear()
	aliases.clear()
	waiting.clear()
	memorial.clear()
	roster.clear()
	marks.clear()
	history.clear()
	feed.rows.clear()
	last_aar_idx = 0
	book = null
	epoch = -1
	rate = 0
	bonus = false
	offline = false
	map_info.clear()

func is_unit_fog_visible(u: Variant, vehicle := false) -> bool:
	if not is_instance_valid(u) or not u is Node3D or not u.is_visible_in_tree() or u.get("visible") != true:
		return false
	return vehicle or u.get("fog_hidden") == false

func allowed(id: int, team: int) -> bool:
	if team == home and home >= 0:
		return true
	if not is_instance_valid(book) or not is_instance_valid(game):
		return false
	var body: Variant = book.bodies.get(id)
	if is_instance_valid(body):
		return is_unit_fog_visible(body)
	return is_unit_fog_visible(book.seats.get(id),true)

func rank_zh(r: Variant) -> String:
	if r == null:
		return "列兵"
	var g := clampi(int(r.grade),0,4)
	if int(r.trade) == 2:
		return AIR_RANK_ZH[g]
	return RANK_ZH[g]

func nick_zh(raw: String) -> String:
	var s := raw.strip_edges()
	if s == "":
		return ""
	var suffix := ""
	var base := s
	var dash := s.rfind("-")
	if dash > 0 and s.substr(dash+1).is_valid_int():
		base = s.substr(0,dash)
		suffix = s.substr(dash)
	var up := base.to_upper()
	if NICK_ZH.has(up):
		return String(NICK_ZH[up]) + suffix
	return s

func deed_zh(raw: String) -> String:
	var s := raw.strip_edges()
	if s == "":
		return "暂无事迹记录"
	if s.begins_with("Promoted to "):
		var rk := s.substr(12).strip_edges().to_upper()
		return "晋升为" + String(DEED_RANK_ZH.get(rk,s.substr(12).strip_edges()))
	if s.begins_with("Put down a "):
		var body := s.substr(11).strip_edges()
		var dist := ""
		var at_i := body.rfind(" at ")
		if at_i > 0 and body.ends_with(" m"):
			dist = "（%sm）" % body.substr(at_i+4,body.length()-at_i-6).strip_edges()
			body = body.substr(0,at_i).strip_edges()
		var zh_u := String(UNIT_ZH.get(body.to_upper(),body))
		return "击倒%s%s" % [zh_u,dist]
	if s.begins_with("Destroyed a "):
		return "摧毁 " + s.substr(12).strip_edges()
	if s.begins_with("Revived "):
		return "救起 " + s.substr(8).strip_edges()
	if s.begins_with("Captured "):
		return "俘获 " + s.substr(9).strip_edges()
	if s.to_lower().contains("made it home"):
		return "安全撤回基地"
	return s

func title(r: Variant) -> String:
	if r == null:
		return "未知"
	var raw_nick := str(aliases.get(int(r.id),str(r.nick)))
	if raw_nick.strip_edges() != "":
		return nick_zh(raw_nick).left(16)
	var name := str(r.last)
	return name.left(16) if name != "" else "#%d" % int(r.id)

func display_label(r: Variant) -> String:
	if r == null:
		return "未知"
	var raw_nick := str(aliases.get(int(r.id),str(r.nick)))
	var surname := str(r.last).strip_edges()
	if raw_nick.strip_edges() != "":
		var zh_n := nick_zh(raw_nick)
		if surname != "" and zh_n != surname:
			return "「%s」%s" % [zh_n,surname]
		return "「%s」" % zh_n
	return surname if surname != "" else "#%d" % int(r.id)

func ace(r: Variant) -> bool:
	return r != null and (int(r.grade)>=3 or int(r.downs)>=5 or int(r.hulls)>=2 or int(r.revives)>=4)

func normalize_faction_style(raw_faction: Variant) -> String:
	if raw_faction is int:
		match int(raw_faction):
			0:
				return "west"
			1:
				return "east"
			2:
				return "rebels"
	var raw_s := str(raw_faction).strip_edges()
	var key := raw_s.to_upper()
	if FACTION_STYLE_MAP.has(key):
		return String(FACTION_STYLE_MAP[key])
	if ACE_TITLE_POOLS.has(raw_s.to_lower()):
		return raw_s.to_lower()
	return "default"

func role_key_of(r: Variant) -> String:
	var role_i := int(r.role)
	if int(r.revives)>=4 or role_i in [3,9]:
		return "medic"
	if int(r.trade)>0 or role_i==11:
		return "armor_air"
	if role_i in [2,16]:
		return "sniper"
	if role_i in [6,17]:
		return "recon"
	if role_i==10:
		return "engineer"
	if role_i in [1,5,7,8,13,14,15] or int(r.hulls)>=2:
		return "heavy_at"
	return "assault"

func pick_ace_title(unit_id: Variant, role: String, raw_faction: Variant, used_names: Dictionary) -> String:
	var style := normalize_faction_style(raw_faction)
	var faction_dict: Dictionary = ACE_TITLE_POOLS.get(style, ACE_TITLE_POOLS["default"])
	var fac_pool: Array = faction_dict.get(role, ACE_TITLE_POOLS["default"].get(role, ACE_TITLE_POOLS["default"]["assault"]))
	var reg_pool: Array = MAP_INTEL.region_ace_pool(map_info, role)
	var uid_i := absi(int(unit_id))
	var prefer_region := (not reg_pool.is_empty()) and (uid_i % 10 < 7)
	var first_pool: Array = reg_pool if prefer_region else fac_pool
	var second_pool: Array = fac_pool if prefer_region else reg_pool
	for cur_pool_v in [first_pool, second_pool]:
		var cur_pool: Array = cur_pool_v
		if cur_pool.is_empty():
			continue
		var s_idx: int = uid_i % cur_pool.size()
		for offset in range(cur_pool.size()):
			var candidate := String(cur_pool[(s_idx + offset) % cur_pool.size()])
			if not used_names.has(candidate.to_upper()):
				return candidate
	var base_pool: Array = reg_pool if not reg_pool.is_empty() else fac_pool
	if base_pool.is_empty():
		return "老兵"
	var start_idx := uid_i % base_pool.size()
	var prefixes: Array = []
	var reg_pref: Array = MAP_INTEL.region_overflow_prefixes(map_info)
	for rp in reg_pref:
		prefixes.append(rp)
	var fac_pref: Array = FACTION_OVERFLOW_PREFIXES.get(style, FACTION_OVERFLOW_PREFIXES["default"])
	for fp in fac_pref:
		prefixes.append(fp)
	for p_idx in range(prefixes.size()):
		var prefix := String(prefixes[(start_idx + p_idx) % prefixes.size()])
		for offset in range(base_pool.size()):
			var combo := prefix + String(base_pool[(start_idx + offset) % base_pool.size()])
			if not used_names.has(combo.to_upper()):
				return combo
	return String(base_pool[start_idx])

func callsign(r: Variant, used_names: Dictionary = {}) -> String:
	return pick_ace_title(r.id, role_key_of(r), r.faction, used_names)

func reserve_name(r: Variant) -> void:
	if r==null or str(r.nick).strip_edges()=="":
		return
	var id := int(r.id)
	if aliases.has(id):
		return
	var team := int(r.team)
	if not reserved.has(team):
		reserved[team] = {}
	var base := str(r.nick).strip_edges()
	var choice := base
	var n := 1
	while reserved[team].has(choice.to_upper()):
		n += 1
		choice = "%s-%02d" % [base,n]
	reserved[team][choice.to_upper()] = true
	aliases[id] = choice

func assign_names() -> void:
	if waiting.is_empty():
		return
	for rec in book.aar_recs.values():
		reserve_name(rec)
	for r in waiting:
		var tm := int(r.team)
		if not reserved.has(tm):
			reserved[tm] = {}
		r.nick = callsign(r, reserved[tm])
		reserve_name(r)
		r.nick = aliases[int(r.id)]
	waiting.clear()

func tribute(r: Variant, team: int) -> String:
	var side := "叛军" if (int(r.faction)==2 or team==2) else ("蓝方" if team==0 else ("红方" if team==1 else "阵营%d" % team))
	var note := "暂无事迹记录"
	var deeds: Variant = r.get("deeds")
	if deeds is Array and not deeds.is_empty():
		var last: Variant = deeds.back()
		if last is Array and last.size()>=2 and not str(last[1]).strip_edges().is_empty():
			note = deed_zh(str(last[1]))
	var loc := ""
	var mt := String(map_info.get("title", ""))
	if mt != "":
		loc = " · 陨落于「%s」" % mt
	return "%s · %s %s  ·  击倒 %d  击毁 %d%s\n    最后事迹：%s" % [side,rank_zh(r),display_label(r),int(r.downs),int(r.hulls),loc,note]

func consume() -> void:
	var events: Array = book.aar
	var records: Dictionary = book.aar_recs
	var limit := mini(events.size(),last_aar_idx+96)
	while last_aar_idx < limit:
		var e: Variant = events[last_aar_idx]
		last_aar_idx += 1
		if not e is Array or e.size()<7:
			continue
		var k := int(e[0])
		var id := int(e[2])
		var team := int(e[3])
		if k < 0 or k>5 or (k in [0,2] and e.size()<12):
			continue
		if k==3:
			discipline.tagged.erase(int(e[6]))
			pending.erase(int(e[6]))
		var r: Variant = records.get(id) if k!=2 else null
		var known: bool = game.get("fog")==null or (allowed(id,team) if k!=2 else team==home)
		var by := -1
		var side := team
		var dist := 0
		if k in [0,2]:
			var start := 7 if k==0 else 6
			by = int(e[start])
			side = int(e[start+1])
			dist = roundi(float(e[start+4]))
			if k==0 and id>=0:
				pending[id] = [by,side,dist]
		if k==1:
			if pending.has(id):
				var hit: Array = pending[id]
				by = int(hit[0])
				side = int(hit[1])
				dist = int(hit[2])
				pending.erase(id)
			if known and r!=null and (int(r.grade)>0 or ace(r)):
				memorial[id] = tribute(r,team)
			if discipline.tagged.has(id):
				discipline.tagged.erase(id)
				continue
		elif k==0 and discipline.tagged.has(id):
			continue
		var attacker: Variant = records.get(by) if by>=0 and (game.get("fog")==null or allowed(by,side)) else null
		if not known and attacker==null:
			continue
		var target := "载具" if k==2 else (title(r) if known else "目标")
		var msg := ""
		match k:
			0,1,2:
				if attacker != null:
					msg = title(attacker)+[" 击倒 "," 击倒 → 阵亡 · "," 击毁 "][k]+target
					if dist>0 and (known or (k==2 and side==home and home>=0)):
						msg += "  %dm" % dist
				else:
					msg = target+[" 倒地"," 阵亡"," 被击毁"][k]
			3,4:
				var other: Variant = records.get(int(e[6]))
				var word := "伤员" if k==3 else "敌兵"
				if other!=null and allowed(int(other.id),int(other.team)):
					word = title(other)
				msg = target+(" 救起 " if k==3 else " 俘获 ")+word
			5:
				var pg := clampi(int(e[4]),0,4)
				var rk_lbl: String = AIR_RANK_ZH[pg] if (r!=null and int(r.trade)==2) else RANK_ZH[pg]
				msg = "%s 晋升为%s" % [target,rk_lbl]
		feed.push(msg,str(k),team==home or side==home,ace(attacker) or (known and ace(r)) or k==5)
		var ts_s := ""
		if e.size() >= 2 and (e[1] is float or e[1] is int):
			var sec_i := maxi(0, int(float(e[1])))
			ts_s = "%02d:%02d " % [sec_i / 60, sec_i % 60]
		history.push_front([ts_s, msg, str(k), ace(attacker) or (known and ace(r)) or k == 5])
		if history.size() > 60:
			history.pop_back()

func restore(keep: Dictionary) -> void:
	for key in boosts.keys():
		if keep.has(key):
			continue
		var snapshot: Array = boosts[key]
		var u: Variant = instance_from_id(key)
		if is_instance_valid(u) and is_equal_approx(float(u.steady_rate),float(snapshot[1])):
			u.steady_rate = snapshot[0]
		boosts.erase(key)

func adjust(u: Variant, keep: Dictionary) -> void:
	var key: int = u.get_instance_id()
	keep[key] = true
	var value := float(u.steady_rate)
	if boosts.has(key) and is_equal_approx(value,float(boosts[key][1])):
		return
	boosts[key] = [value,value*1.05]
	u.steady_rate = value*1.05

func credit_delta(r: Variant) -> void:
	var id := int(r.id)
	var xp := float(r.xp)
	var dx := xp-float(seen_xp.get(id,xp))
	seen_xp[id] = xp
	if rate==0 or dx<=0 or native==null or royale==null or not native.has_method("credit"):
		return
	var learn: Array = native.get_script_constant_map().get("LEARN_MUL",[])
	if learn.is_empty() or royale.get("on")==null:
		return
	var factor := float(learn[clampi(int(r.faction),0,learn.size()-1)])
	if bool(royale.get("on")):
		factor *= float(royale.get_script_constant_map().get("XP_K",0.0))
	if factor>0.0:
		native.call("credit",game,r,dx*(float(RATES[rate])-1.0)/factor,"",false)
		seen_xp[id] = float(r.xp)

func visit(r: Variant, u: Variant, vehicle: bool, keep: Dictionary) -> void:
	if r==null or roster.has(int(r.id)):
		return
	var id := int(r.id)
	roster[id] = [r,u,vehicle]
	credit_delta(r)
	if str(r.nick)!="":
		reserve_name(r)
	elif ace(r):
		waiting.append(r)
	if int(r.grade)>0 or ace(r):
		marks.append(id)
		if bonus and not vehicle and int(r.grade)>0 and not u.downed:
			adjust(u,keep)

func refresh(g: Node, chain: Variant) -> void:
	game = g
	var b: Node = g.get_node_or_null("VeteranBook") if is_instance_valid(g) else null
	if b==null or not solo() or bool(g.get("_menu_backdrop")) or not b.get("aar") is Array:
		if epoch>=0:
			reset_state()
		return
	if epoch!=b.get_instance_id() or b.aar.size()<last_aar_idx:
		reset_state()
		book = b
		epoch = b.get_instance_id()
		map_info = MAP_INTEL.detect(g)
		discipline.begin_book(epoch)
	elif map_info.is_empty():
		map_info = MAP_INTEL.detect(g)
	offline = true
	home = int(g.player_team) if g.get("player_team")!=null else -1
	roster.clear()
	marks.clear()
	var keep := {}
	for u in b.bodies.values():
		if is_instance_valid(u) and not u.dead and not u.retired:
			visit(u.record,u,false,keep)
	var hulls := {}
	for v in b.seats.values():
		if not is_instance_valid(v) or hulls.has(v) or v.dead:
			continue
		hulls[v] = true
		if is_instance_valid(v.crew):
			for r in v.crew.records:
				visit(r,v,true,keep)
		if is_instance_valid(v.heli):
			for r in v.heli.aircrew:
				visit(r,v,true,keep)
	assign_names()
	restore(keep)
	consume()
	if is_instance_valid(chain):
		discipline.tick(self,chain)


func match_stats() -> Dictionary:
	var out := {
		"downs": 0, "hulls": 0, "revives": 0, "vets": 0, "aces": 0, "fallen": memorial.size(),
		"by_team": {},
	}
	if not is_instance_valid(book) or not (book.get("aar_recs") is Dictionary):
		return out
	var recs: Dictionary = book.aar_recs
	for rv in recs.values():
		if rv == null or not is_instance_valid(rv as Object):
			continue
		var tm := int(rv.team)
		if not out["by_team"].has(tm):
			out["by_team"][tm] = {"downs": 0, "hulls": 0, "revives": 0, "vets": 0, "aces": 0, "fallen": 0, "alive": 0}
		var tb: Dictionary = out["by_team"][tm]
		var d := int(rv.downs)
		var h := int(rv.hulls)
		var rev := int(rv.revives)
		var alive: bool = roster.has(int(rv.id))
		out["downs"] = int(out["downs"]) + d
		out["hulls"] = int(out["hulls"]) + h
		out["revives"] = int(out["revives"]) + rev
		tb["downs"] = int(tb["downs"]) + d
		tb["hulls"] = int(tb["hulls"]) + h
		tb["revives"] = int(tb["revives"]) + rev
		if alive:
			tb["alive"] = int(tb["alive"]) + 1
			if int(rv.grade) > 0:
				out["vets"] = int(out["vets"]) + 1
				tb["vets"] = int(tb["vets"]) + 1
			if ace(rv):
				out["aces"] = int(out["aces"]) + 1
				tb["aces"] = int(tb["aces"]) + 1
		elif memorial.has(int(rv.id)):
			tb["fallen"] = int(tb["fallen"]) + 1
	return out


func collect_aar_entries() -> Array:
	var out: Array = []
	if not is_instance_valid(book) or not (book.get("aar_recs") is Dictionary):
		return out
	var recs: Dictionary = book.aar_recs
	for rv in recs.values():
		if rv == null or not is_instance_valid(rv as Object):
			continue
		var id := int(rv.id)
		var d := int(rv.downs)
		var h := int(rv.hulls)
		var rev := int(rv.revives)
		var cap := int(rv.captures)
		var gr := int(rv.grade)
		var is_ace := ace(rv)
		var alive := roster.has(id)
		var score := d + h * 4 + rev * 2 + cap * 2 + gr * 2
		var last_deed := ""
		var dv: Variant = rv.get("deeds")
		if dv is Array and not (dv as Array).is_empty():
			var ld: Variant = (dv as Array).back()
			if ld is Array and (ld as Array).size() >= 2:
				last_deed = deed_zh(str((ld as Array)[1]))
		out.append({
			"id": id,
			"team": int(rv.team),
			"faction": int(rv.faction),
			"rank": rank_zh(rv),
			"grade": gr,
			"label": display_label(rv),
			"nick": title(rv),
			"is_ace": is_ace,
			"alive": alive,
			"downs": d,
			"hulls": h,
			"revives": rev,
			"captures": cap,
			"xp": float(rv.xp),
			"score": score,
			"deed": last_deed,
		})
	return out
