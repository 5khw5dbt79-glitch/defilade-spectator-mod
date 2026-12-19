extends RefCounted
## 只编组原生班和排的指挥关系，不移动士兵、不写原版编制。
const LEVELS := ["未编成", "班", "排", "连", "营", "团"]
var squad_size := 8
var platoon_size := 24
var company_size := 72
var battalion_size := 216
var up_seconds := 5.0
var down_seconds := 15.0
var teams := {}
var weak_since := {}

func _init() -> void:
	var cfg := ConfigFile.new()
	var path := OS.get_executable_path().get_base_dir().path_join("Defilade-spectator/formation.cfg")
	if cfg.load(path) != OK:
		return
	squad_size = clampi(int(cfg.get_value("strength", "squad", 8)), 2, 20)
	platoon_size = clampi(int(cfg.get_value("strength", "platoon", 24)), squad_size + 1, 100)
	company_size = clampi(int(cfg.get_value("strength", "company", 72)), platoon_size * 2, 500)
	battalion_size = clampi(int(cfg.get_value("strength", "battalion", 216)), company_size * 2, 3000)
	up_seconds = clampf(float(cfg.get_value("strength", "up_seconds", 5.0)), 0.0, 120.0)
	down_seconds = clampf(float(cfg.get_value("strength", "down_seconds", 15.0)), 0.0, 180.0)

func reset() -> void:
	teams.clear()
	weak_since.clear()

func pack(team: int, arr: Array, sizes: Dictionary, chain: Node, max_squads: int) -> Dictionary:
	var pl := {}
	var loads := {}
	var fresh := []
	var current: Dictionary = chain.get("_curr_sq_to_pl")
	var origin: Dictionary = chain.get("_orig_sq_to_pl")
	var states: Dictionary = chain.get("platoons")
	var holds: Dictionary = chain.get("_manual")
	var now := float(chain.get("t"))
	var protected := {}
	for key in states:
		var p: Dictionary = states[key]
		if int(p.team) == team and (float(holds.get(key, 0.0)) > now or bool(chain.call("_is_field_ordered",team,int(p.pi)))):
			protected[int(p.pi)] = true
	# 先还原全部旧归属，增援在数组前面也不会挤占旧班名额。
	for sq in arr:
		var sid: int = sq.get_instance_id()
		var pi := int(current.get(sid, -1))
		if pi < 0:
			fresh.append(sq)
			continue
		if not pl.has(pi):
			pl[pi] = []
			loads[pi] = 0
		pl[pi].append(sq)
		loads[pi] += int(sizes[sid])
	for sq in fresh:
		var sid: int = sq.get_instance_id()
		var count := int(sizes[sid])
		var dest := -1
		for idx in pl:
			if protected.has(idx) or pl[idx].size() >= max_squads:
				continue
			if int(loads[idx]) + count <= platoon_size and (dest < 0 or int(loads[idx]) > int(loads[dest])):
				dest = int(idx)
		if dest < 0:
			dest = 0
			while pl.has(dest) or protected.has(dest) or states.has("%d_%d" % [team,dest]):
				dest += 1
			pl[dest] = []
			loads[dest] = 0
		current[sid] = dest
		if not origin.has(sid):
			origin[sid] = dest
		pl[dest].append(sq)
		loads[dest] += count
	# 只允许持续缺编、空闲且没有玩家指令的单班排合并。
	var pending := []
	var keys := pl.keys()
	keys.sort()
	for pi in keys:
		var key := "%d_%d" % [team,pi]
		var bucket: Array = pl[pi]
		if bucket.size() != 1 or protected.has(pi) or bool(bucket[0].get("player")) or str(states.get(key,{}).get("phase","IDLE")) != "IDLE":
			weak_since.erase(key)
			continue
		if not weak_since.has(key):
			weak_since[key] = now
		if now - float(weak_since[key]) < down_seconds:
			continue
		var merged := false
		for dst in pending:
			if pl[dst].size() >= max_squads or int(loads[dst]) + int(loads[pi]) > platoon_size:
				continue
			current[bucket[0].get_instance_id()] = dst
			pl[dst].append(bucket[0])
			loads[dst] += int(loads[pi])
			pl.erase(pi)
			weak_since.erase(key)
			chain.call("_retire_group",team,pi,"合编并入%d排" % (int(dst)+1))
			merged = true
			break
		if not merged:
			pending.append(pi)
	return {"pl":pl,"fresh":not fresh.is_empty()}

func _tier(n: int) -> int:
	if n <= 0:
		return 0
	if n <= squad_size:
		return 1
	if n <= platoon_size:
		return 2
	if n <= company_size:
		return 3
	return 4 if n <= battalion_size else 5

func _structure(team: int, n: int, now: float) -> Dictionary:
	var prev: Dictionary = teams.get(team,{})
	var want := _tier(n)
	var count := ceili(float(n) / company_size)
	var level := int(prev.get("level",0))
	var slots := int(prev.get("slots",0))
	var request := "%d/%d" % [want,count]
	var since := float(prev.get("since",now)) if str(prev.get("request","")) == request else now
	var wait := up_seconds if want > level or count > slots else down_seconds
	if n == 0 or level == 0 or now - since >= wait:
		level = want
		slots = count
	return {"level":level,"label":LEVELS[level],"slots":slots,"request":request,"since":since,"men":n}

func organize(team: int, info: Dictionary, head: int, roster: Dictionary, now: float, chain: Node) -> Dictionary:
	var prev: Dictionary = teams.get(team,{})
	var state := _structure(team, roster.size(), now)
	var old_map: Dictionary = prev.get("by_pi",{})
	var old_groups: Array = prev.get("groups",[])
	var groups := []
	var by_pi := {}
	var ids := info.keys()
	ids.sort()
	var count := mini(int(state.slots),ids.size())
	var per_bn := maxi(2,roundi(float(battalion_size)/company_size))
	var bns := mini(count,ceili(float(count) / per_bn)) if int(state.level) == 5 else mini(count,1)
	for i in count:
		groups.append({"id":i,"bn":floori(float(i)*bns/count),"pis":[],"men":0,"uid":0,"main":-1,"style":""})
	# 连数变化时按完整排均分；其余时候保留归属，增援先补最缺人的连。
	if count > 0:
		var unplaced := []
		for pi in ids:
			var ci := int(old_map.get(pi,-1))
			if old_groups.size() != count or ci < 0 or ci >= count:
				unplaced.append(pi)
			else:
				_attach(groups,by_pi,info,pi,ci)
		for pi in unplaced:
			var dest := 0
			for i in count:
				if int(groups[i].men) < int(groups[dest].men):
					dest = i
			_attach(groups,by_pi,info,pi,dest)
		for grp in groups:
			if not grp.pis.is_empty():
				continue
			var donor: Dictionary = groups[0]
			for other in groups:
				if other.pis.size() > donor.pis.size():
					donor = other
			var moved := int(donor.pis.pop_back())
			donor.men -= int(info[moved].men)
			_attach(groups,by_pi,info,moved,int(grp.id))
	var duty: Dictionary = chain.get("duty")
	var seats := {}
	var people := {}
	for uid in roster:
		var pi := int(roster[uid])
		var ci := int(by_pi[pi])
		people[uid] = {"pi":pi,"ci":ci,"bn":int(groups[ci].bn)}
		if not seats.has(ci):
			seats[ci] = []
		seats[ci].append(uid)
	var level := int(state.level)
	if head != 0 and level > 0:
		duty[head] = str(state.label) + "长"
	for grp in groups:
		var ci := int(grp.id)
		var old: Dictionary = old_groups[ci] if ci < old_groups.size() else {}
		var prior := int(old.get("uid",0))
		var lead := head
		if count > 1:
			lead = 0
			var best := -999
			for raw in seats.get(ci,[]):
				var uid := int(raw)
				if uid == head:
					continue
				var role := str(duty.get(uid,""))
				var score := 50 if role == "班长" else (0 if role == "排长" else 20)
				if uid == prior:
					score += 100
				if score > best:
					best = score
					lead = uid
			if lead != 0:
				duty[lead] = "连长"
		grp.uid = lead
		if grp.pis.has(int(old.get("main",-1))):
			grp.main = int(old.main)
		if prior == lead:
			grp.style = str(old.get("style",""))
		for pi in grp.pis:
			info[pi]["ci"] = ci
	# 团级按营归集，营由所属连长兼领。上级协调共享目标，各连保留自己的主攻排。
	var battalions := {}
	for grp in groups:
		var bn := int(grp.bn)
		if not battalions.has(bn):
			battalions[bn] = {"men":0,"companies":[],"uid":int(grp.uid) if level == 5 else head}
		battalions[bn].men += int(grp.men)
		battalions[bn].companies.append(int(grp.id))
	if level == 5:
		for unit in battalions.values():
			if int(unit.uid) != 0 and int(unit.uid) != head:
				duty[int(unit.uid)] = "营长"
	if level <= 2:
		for pd in info.values():
			if int(pd.uid) != head and int(pd.uid) != 0:
				duty[int(pd.uid)] = "班长"
	state.groups = groups
	state.by_pi = by_pi
	state.people = people
	state.battalions = battalions
	state.head = head
	state.changed = int(prev.get("level",0)) != level or old_groups.size() != count
	teams[team] = state
	return state

func _attach(groups: Array, by_pi: Dictionary, info: Dictionary, pi: int, ci: int) -> void:
	groups[ci].pis.append(pi)
	groups[ci].men += int(info[pi].men)
	by_pi[pi] = ci

func group(team: int, pi: int) -> Dictionary:
	var state: Dictionary = teams.get(team,{})
	var ci := int(state.get("by_pi",{}).get(pi,-1))
	return state.groups[ci] if ci >= 0 else {}

