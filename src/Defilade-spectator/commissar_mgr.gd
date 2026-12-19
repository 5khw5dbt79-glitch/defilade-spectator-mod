extends RefCounted
const MODES := ["关","温和","铁血"]
const SHOT := 0
var mode := 0
var incidents := {}
var tagged := {}
var calm := {}
var max_per_match := 2
var min_strength := 24
var cooldown_seconds := 90.0
var used := 0
var next_action := 0.0
var match_id := -1

func _init() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(OS.get_executable_path().get_base_dir().path_join("Defilade-spectator/commissar.cfg"))==OK:
		max_per_match = clampi(int(cfg.get_value("limits","max_per_match",2)),0,10)
		min_strength = maxi(1,int(cfg.get_value("limits","min_strength",24)))
		cooldown_seconds = maxf(10.0,float(cfg.get_value("limits","cooldown_seconds",90.0)))

func protected(m: Variant,c: Variant,u: Node) -> bool:
	return bool(u.get("is_leader")) or c.duty.has(u.get_instance_id()) or m.ace(u.get("record"))

func permitted(org: Dictionary,now: float) -> bool:
	return used<max_per_match and now>=next_action and int(org.get("men",0))>min_strength

func enough_ready(c: Variant,org: Dictionary) -> bool:
	var count := 0
	for id in org.get("people",{}):
		if c.call("_combat_ready",instance_from_id(id)):
			count += 1
			if count>min_strength:
				return true
	return false

func begin_book(id: int) -> void:
	if match_id!=id:
		match_id = id
		used = 0
		next_action = 0.0

func reset() -> void:
	restore()
	mode = 0
	incidents.clear()
	tagged.clear()

func restore(keep: Dictionary = {}) -> void:
	for id in calm.keys():
		if keep.has(id):
			continue
		var u: Variant = instance_from_id(id)
		if is_instance_valid(u) and is_equal_approx(float(u.squad_steady),float(calm[id][1])):
			u.squad_steady = calm[id][0]
		calm.erase(id)

func tick(m: Variant, c: Variant) -> void:
	var keep := {}
	if mode==0 or m.game.get_tree().paused or not m.solo() or not c.auto_enabled:
		restore()
		incidents.clear()
		return
	var team := int(m.home)
	var org: Dictionary = c.chains.get(team,{}).get("formation",{})
	var active := {}
	var now := float(c.t)
	for grp in org.get("groups",[]):
		var chief := int(grp.uid)
		if chief<=0:
			continue
		var officer: Variant = instance_from_id(chief)
		if not is_instance_valid(officer) or not c.call("_combat_ready",officer) or int(officer.team)!=team:
			continue
		for pi in grp.pis:
			var key := "%d_%d" % [team,int(pi)]
			if c.call("_is_field_ordered",team,pi) or float(c.get("_manual").get(key,0.0))>now:
				continue
			for sq in c.platoon_squads(team,pi):
				if not is_instance_valid(sq) or int(sq.team)!=team or sq.player or c.call("_is_med_resting",sq) or sq.cmd!=c.CMD_WITHDRAW:
					continue
				if c.call("_rc_busy_task",sq) in [c.RC_AIR,c.RC_REARM]:
					continue
				var sid: int = sq.get_instance_id()
				var target: Variant = null
				var anchor: Variant = null
				for u in c.call("_members_of",sq):
					if u==officer or not c.call("_combat_ready",u) or u.get("record")==null or bool(u.get("on_hull")):
						continue
					if officer.global_position.distance_squared_to(u.global_position)>1225.0:
						continue
					var uid: int = u.get_instance_id()
					keep[uid] = true
					if anchor==null:
						anchor = u
					if float(u.squad_steady)<1.12:
						calm[u.get_instance_id()] = [u.squad_steady,1.12]
						u.squad_steady = 1.12
					var morale: Variant = m.game.get("surrender")
					if morale!=null and morale.has_method("despair_of") and morale.despair_of(u)>0.0:
						var d: Variant = morale.get("_despair")
						if d is Dictionary:
							d[u.get_instance_id()] = maxf(0.0,float(morale.despair_of(u))-0.15)
					if target==null and mode==2 and not protected(m,c,u):
						target = u
				if anchor==null:
					continue
				var rid := int(target.record.id) if target!=null else -1
				var state: Dictionary = incidents.get(sid,{})
				if state.get("rid",-1)!=rid or now-float(state.get("at",-100.0))>15.0:
					state = {"rid":rid,"at":now,"step":0}
				active[sid] = state
				var p: Dictionary = c.call("_pl",team,pi)
				var order: Dictionary = c.call("_make_order",p,sq,c.CMD_HOLD,anchor.global_position,c.PRIO_PLATOON)
				if not c.call("_commit_squad_command",order):
					continue
				if mode!=2 or target==null or not permitted(org,now):
					active.erase(sid)
					continue
				var label := "督战 · %d排 " % (int(pi)+1)
				if state.step==0:
					m.feed.push(label+"警告，停止撤退","commissar",true,true)
					state.step = 1
				elif state.step==1 and now-float(state.at)>=4.0:
					if m.game.has_method("on_sound"):
						m.game.call("on_sound",officer,officer.global_position,SHOT,false)
					m.feed.push(label+"鸣枪示警","commissar",true,true)
					state.step = 2
					state.at = now
				elif state.step==2 and now-float(state.at)>=5.0 and target.has_method("take_damage"):
					if protected(m,c,target) or not enough_ready(c,org):
						continue
					used += 1
					next_action = now+cooldown_seconds
					state.step = 3
					target.call("take_damage",float(target.hp)+1.0,null)
					if bool(target.get("downed")) or bool(target.get("dead")):
						tagged[rid] = true
						m.feed.push(label+"阵前执法 · "+m.title(target.record),"commissar",true,true)
	for sid in incidents:
		if not active.has(sid) and now-float(incidents[sid].at)<15.0:
			active[sid] = incidents[sid]
	restore(keep)
	incidents = active
