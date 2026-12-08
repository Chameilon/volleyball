class_name MatchSim
extends RefCounted
## Authoritative Stage 2 match simulation: serve, reception, set, attack, block, dig, rally scoring, rotation.
## Structural twin of tools/rally_ref.py (the Python version was run for 960 rallies; this port is NOT yet run).
## Engine-agnostic: no nodes. Presentation reads state and listens to signals.
##
## Coordinates (m): x along court (net at 0), z across, y up. Team 0 = HOME (x<0), team 1 = AWAY (x>0).
## Outcomes come from trajectories meeting players and lines. The RNG is used only for execution error whose
## size derives from skill, difficulty and the quality of the previous contact; it never selects outcomes.

signal contact_made(team: int, player: SimPlayer, kind: String)
signal point_scored(winner: int, reason: String)
signal block_touched
signal net_touched
signal serve_fired(team: int)
signal control_changed(player: SimPlayer)

const NET_BOTTOM := Court.NET_HEIGHT - 1.0
const POINTS_TO_WIN := 25
const POINT_PAUSE := 1.5

const FORMATION := {
	1: Vector2(-6.5, 3.2), 2: Vector2(-2.2, 3.2), 3: Vector2(-2.2, 0.0),
	4: Vector2(-2.2, -3.2), 5: Vector2(-6.5, -3.2), 6: Vector2(-6.5, 0.0),
}
## Net attack/set anchors by zone, HOME frame.
const ANCHOR := {2: Vector2(-1.0, 3.6), 3: Vector2(-1.0, 0.0), 4: Vector2(-1.0, -3.6)}
const SETTER_SPOT := Vector2(-1.0, 1.8)
const SERVE_SPOT := Vector2(-10.0, 3.2)

var rng := RandomNumberGenerator.new()
var players: Array = [[], []]
var score: Array = [0, 0]
var serving := 0
var t := 0.0
var phase := "pre_serve"  # pre_serve | rally | point | match_over
var phase_t := 0.0

var ball_p := Vector3(0.0, 1.3, 0.0)
var ball_v := Vector3.ZERO
var in_play := false
var contacts: Array = [0, 0]
var last_team := -1
var last_player: SimPlayer = null
var last_kind := ""
var rally_contacts := 0

var set_target_team := -1
var set_target_player: SimPlayer = null
var set_target_xz := Vector2.ZERO
var set_q := 1.0

var traj_id := 0
var plan_id: Array = [-1, -1]
var plan: Array = [{}, {}]

var stats: Dictionary = {}

# Hybrid control (user = team `user_team`)
var user_team := 0
var controlled: SimPlayer = null
var input_vec := Vector2.ZERO
var assist := true
var user_target_zone := -1  # -1 = AI chooses; else opponent zone 1..6
var user_jump_serve := false
var want_tip := false
var attempt_until := -1.0
var attempt_dive := false
var last_point_reason := ""


func setup(home: Array, away: Array, seed_value: int = 1, first_server: int = 0) -> void:
	rng.seed = seed_value
	players = [home, away]
	serving = first_server
	score = [0, 0]
	t = 0.0
	_new_rally()
	if user_team >= 0:
		_set_controlled(_find_zone(user_team, 4))


# ------------------------------------------------------------------ small helpers
func _side(team: int) -> float:
	return -1.0 if team == 0 else 1.0


func _mirror(team: int, v: Vector2) -> Vector2:
	return v if team == 0 else Vector2(-v.x, -v.y)


func _formation(team: int, zone: int) -> Vector2:
	return _mirror(team, FORMATION[zone])


func _anchor(team: int, zone: int) -> Vector2:
	return _mirror(team, ANCHOR[zone])


func _noise(sigma: float) -> float:
	return rng.randfn(0.0, maxf(sigma, 0.0001))


func _count(key: String) -> void:
	stats[key] = int(stats.get(key, 0)) + 1


func server() -> SimPlayer:
	return _find_zone(serving, 1)


func _find_zone(team: int, zone: int) -> SimPlayer:
	for q: SimPlayer in players[team]:
		if q.zone == zone:
			return q
	return null


func _any_hitter(team: int) -> bool:
	for q: SimPlayer in players[team]:
		if q.is_hitter():
			return true
	return false


func _set_controlled(q: SimPlayer) -> void:
	if q == controlled:
		return
	controlled = q
	control_changed.emit(q)


func cycle_controlled() -> void:
	var arr: Array = players[user_team]
	var i := arr.find(controlled)
	_set_controlled(arr[(i + 1) % arr.size()])


func next_n(team: int) -> int:
	return contacts[team] if last_team == team else 0


func team_mode(team: int) -> String:
	var on_side := ball_p.x * _side(team) > 0.0
	if last_team == team:
		return "building" if on_side else "defending"
	if on_side:
		return "receiving"
	if last_kind in ["serve", "attack", "free"]:
		return "receiving"
	return "defending"


# ------------------------------------------------------------------ rally lifecycle
func _new_rally() -> void:
	phase = "pre_serve"
	phase_t = 0.0
	in_play = false
	contacts = [0, 0]
	last_team = -1
	last_player = null
	last_kind = ""
	set_target_player = null
	set_target_team = -1
	rally_contacts = 0
	want_tip = false
	for team in 2:
		for q: SimPlayer in players[team]:
			q.pos = _formation(team, q.zone)
			q.vel = Vector2.ZERO
			q.target = q.pos
			q.react_until = 0.0
			q.block_until = 0.0
	var sv := server()
	sv.pos = _mirror(serving, SERVE_SPOT)
	sv.target = sv.pos
	ball_p = Vector3(sv.pos.x, 1.3, sv.pos.y)
	ball_v = Vector3.ZERO
	traj_id += 1
	plan_id = [-1, -1]
	plan = [{}, {}]
	if serving == user_team and user_team >= 0:
		_set_controlled(sv)


func serve(target: Variant = null, jump: Variant = null) -> void:
	var sv := server()
	var team := serving
	var opp := 1 - team
	var use_jump: bool = (sv.skills.serve_power >= 0.6) if jump == null else bool(jump)
	var tgt: Vector2 = _pick_serve_target(opp) if target == null else target
	var start := Vector3(sv.pos.x, 3.3 if use_jump else 2.6, sv.pos.y)
	var acc := sv.skills.serve_acc
	var sigma := 0.35 + (1.0 - acc) * (2.4 if use_jump else 1.6)
	var noisy := Vector2(tgt.x + _noise(sigma), tgt.y + _noise(sigma))
	var sol := BallPhysics.solve_clearing(start, noisy, 0.05 if use_jump else 0.12)
	if sol.is_empty():
		sol = BallPhysics.solve_clearing(start, _mirror(opp, Vector2(-4.5, 0.0)))
	var v := _perturb(sol["velocity"], acc, 0.035 if use_jump else 0.02)
	_set_ball(start, v, team, sv, "serve")
	_count("serves")
	phase = "rally"
	contacts = [0, 0]
	contacts[team] = 1
	rally_contacts = 1
	for q: SimPlayer in players[opp]:
		q.react_until += 0.18  # float/jump flight is hard to read
	serve_fired.emit(team)


func _pick_serve_target(recv: int) -> Vector2:
	var best_score := -INF
	var best := Vector2.ZERO
	for zone in [1, 2, 3, 4, 5, 6]:
		var f: Vector2 = FORMATION[zone]
		var c := _mirror(recv, f)
		var nearest: SimPlayer = null
		var nd := INF
		for q: SimPlayer in players[recv]:
			var d := q.pos.distance_to(c)
			if d < nd:
				nd = d
				nearest = q
		var sc := (1.0 - nearest.skills.reception) + (0.25 if absf(f.x) > 5.0 else 0.0)
		if sc > best_score:
			best_score = sc
			best = Vector2(c.x * 1.25, c.y * 1.2)
	return Vector2(clampf(best.x, -8.4, 8.4), clampf(best.y, -3.9, 3.9))


func _perturb(v: Vector3, skill: float, rel: float) -> Vector3:
	var f := 1.0 + _noise((1.0 - skill) * rel * 2.0)
	var ang := _noise((1.0 - skill) * deg_to_rad(1.6))
	return Vector3(v.x * f, v.y * f * cos(ang), v.z * f)


func _set_ball(pos: Vector3, v: Vector3, team: int, player: SimPlayer, kind: String) -> void:
	ball_p = pos
	ball_v = v
	last_team = team
	last_player = player
	last_kind = kind
	in_play = true
	traj_id += 1
	for team_i in 2:
		for q: SimPlayer in players[team_i]:
			q.react_until = t + q.profile.reaction_time_s
	contact_made.emit(team, player, kind)


# ------------------------------------------------------------------ planning and AI movement
func contact_window(n: int, p: SimPlayer) -> Vector2:
	if n == 0:
		return Vector2(0.3, 1.25)
	if n == 1:
		return Vector2(1.4, 2.4)
	return Vector2(1.4, p.hit_max() if p.is_hitter() else 2.4)


func make_plan(team: int) -> Dictionary:
	var n := next_n(team)
	if n >= 3:
		return {}
	var h := 1.0
	if n == 1:
		h = 2.1
	elif n >= 2:
		h = 3.0 if _any_hitter(team) else 2.1
	var res := BallPhysics.trace_to_height(ball_p, ball_v, h)
	var ixz: Vector2 = res["pos"]
	var best: SimPlayer = null
	var best_tr := INF
	for q: SimPlayer in players[team]:
		if q == last_player and last_team == team and last_kind != "block":
			continue
		if n >= 2 and not q.is_hitter() and _any_hitter(team) and not (set_target_player == q):
			continue
		var d := q.pos.distance_to(ixz)
		var tr := maxf(0.0, d - 0.85) / q.profile.max_speed + maxf(0.0, q.react_until - t)
		if n == 1 and q.role == "Setter":
			tr -= 0.5
		if n >= 2 and set_target_player == q:
			tr -= 0.6
		if tr < best_tr:
			best_tr = tr
			best = q
	if best == null:
		return {}
	return {"n": n, "who": best, "ix": ixz.x, "iz": ixz.y, "tb": res["time"]}


func compute_targets(team: int) -> Dictionary:
	var s := _side(team)
	var mode := team_mode(team)
	var tg := {}
	var pl: Dictionary = {}
	if mode == "receiving" or mode == "building":
		if plan_id[team] != traj_id:
			plan[team] = make_plan(team)
			plan_id[team] = traj_id
		pl = plan[team]
	for q: SimPlayer in players[team]:
		if not pl.is_empty() and q == pl["who"]:
			tg[q] = Vector2(pl["ix"], pl["iz"])
			continue
		var f := _formation(team, q.zone)
		if mode == "receiving":
			if q.role == "Setter":
				tg[q] = _mirror(team, SETTER_SPOT)
			elif q.is_hitter():
				tg[q] = _mirror(team, Vector2(-3.0, ANCHOR[q.zone].y))
			else:
				tg[q] = f
		elif mode == "building":
			var n := next_n(team)
			if q.role == "Setter" and n <= 1:
				tg[q] = _mirror(team, SETTER_SPOT)
			elif q.is_hitter():
				tg[q] = _anchor(team, q.zone) if n >= 1 else _mirror(team, Vector2(-3.0, ANCHOR[q.zone].y))
			else:
				tg[q] = f
		else:
			var zr := _read_hitter_z(team)
			if q.is_front():
				tg[q] = Vector2(s * 0.5, _block_z(team, q, zr))
			else:
				var shift := clampf(-0.2 * zr, -0.8, 0.8)
				tg[q] = Vector2(f.x * 0.82, clampf(f.y + shift, -4.2, 4.2))
	return tg


func _read_hitter_z(team: int) -> float:
	var opp := 1 - team
	if set_target_player != null and set_target_team == opp:
		return set_target_xz.y + 0.3 * sin(t * 7.0)  # imperfect read
	return 0.0


func _block_z(team: int, q: SimPlayer, zr: float) -> float:
	var front: Array = []
	for m: SimPlayer in players[team]:
		if m.is_front():
			front.append(m)
	front.sort_custom(func(a: SimPlayer, b: SimPlayer) -> bool: return absf(a.pos.y - zr) < absf(b.pos.y - zr))
	if q == front[0]:
		return zr
	if front.size() > 1 and q == front[1]:
		var off := -signf(zr) * 0.9 if absf(zr) > 0.9 else 0.9
		return zr + off
	return _anchor(team, q.zone).y


func _move(q: SimPlayer, to: Vector2, dt: float) -> void:
	var d := to - q.pos
	var dist := d.length()
	var desired := Vector2.ZERO
	if dist >= 0.03:
		var sp := minf(q.profile.max_speed, dist / 0.12)
		desired = Vector2(d.x / dist * sp, d.y / dist * sp * q.profile.lateral_factor)
	_accelerate(q, desired, dt)


func _move_manual(q: SimPlayer, input: Vector2, dt: float) -> void:
	var desired := input.limit_length(1.0) * q.profile.max_speed
	desired.y *= q.profile.lateral_factor
	_accelerate(q, desired, dt)


func _accelerate(q: SimPlayer, desired: Vector2, dt: float) -> void:
	q.vel = q.vel.move_toward(desired, q.profile.acceleration * dt)
	q.pos += q.vel * dt
	var s := _side(q.team)
	var x_lo := -12.0 if s < 0.0 else 0.2
	var x_hi := -0.2 if s < 0.0 else 12.0
	q.pos = Vector2(clampf(q.pos.x, x_lo, x_hi), clampf(q.pos.y, -7.5, 7.5))


# ------------------------------------------------------------------ main step
func step(dt: float = 1.0 / 60.0) -> void:
	if phase == "match_over":
		return
	t += dt
	phase_t += dt
	if phase == "pre_serve":
		if serving != user_team and phase_t >= 0.5:
			serve()
		return
	if phase == "point":
		if phase_t >= POINT_PAUSE:
			_new_rally()
		return
	for team in 2:
		var tg := compute_targets(team)
		if team == user_team and assist and team_mode(team) != "defending":
			var pl: Dictionary = plan[team]
			if not pl.is_empty():
				_set_controlled(pl["who"])
		for q: SimPlayer in players[team]:
			if t >= q.react_until:
				q.target = tg[q]
			if q == controlled and (input_vec.length() > 0.15 or not assist):
				_move_manual(q, input_vec, dt)
			else:
				_move(q, q.target, dt)
	for i in 2:
		_ball_substep(dt / 2.0)
		if phase != "rally":
			break


func _ball_substep(dt: float) -> void:
	var prev := ball_p
	ball_v += BallPhysics.accel(ball_v) * dt
	ball_p += ball_v * dt
	if prev.x * ball_p.x < 0.0 and absf(ball_p.z) <= Court.HALF_WIDTH + 0.5:
		if _net_crossing(prev):
			return
	if ball_p.y <= BallPhysics.RADIUS and ball_v.y < 0.0:
		var f := (prev.y - BallPhysics.RADIUS) / maxf(prev.y - ball_p.y, 0.000001)
		ball_p = prev.lerp(ball_p, f)
		_landed()
		return
	if ball_v.y < 0.0:
		_try_contact(0 if ball_p.x < 0.0 else 1)


func _net_crossing(prev: Vector3) -> bool:
	var defenders := 1 if prev.x < 0.0 else 0
	if last_team != defenders:
		var best: SimPlayer = null
		var best_dz := INF
		for q: SimPlayer in players[defenders]:
			if q.block_until < t or not q.is_front():
				continue
			var dz := absf(ball_p.z - q.pos.y)
			if dz <= 0.6 and ball_p.y <= q.block_reach() and absf(q.pos.x) < 1.2 and ball_p.y >= Court.NET_HEIGHT - 0.6:
				if dz < best_dz:
					best_dz = dz
					best = q
		if best != null:
			var qb: float = best.skills.block * (1.0 - best_dz / 0.75) * (1.0 - 0.25 * clampf((ball_p.y - Court.NET_HEIGHT) / 0.9, 0.0, 1.0))
			var sg := 1.0 if ball_v.x > 0.0 else -1.0
			var spd := ball_v.length()
			var nv: Vector3
			if qb >= 0.3 and spd > 8.0:
				nv = Vector3(-sg * absf(ball_v.x) * 0.25, -(absf(ball_v.y) * 0.4 + 4.0), ball_v.z * 0.3)
				_count("block_stuffs")
			else:
				nv = Vector3(-sg * maxf(absf(ball_v.x) * 0.3, 2.0), 4.0, ball_v.z * 0.3)
				_count("block_soft")
			var pos := Vector3(-sg * BallPhysics.RADIUS, ball_p.y, ball_p.z)
			_set_ball(pos, nv, defenders, null, "block")
			contacts = [0, 0]
			set_target_player = null
			block_touched.emit()
			return true
	if ball_p.y < Court.NET_HEIGHT + BallPhysics.RADIUS and ball_p.y > NET_BOTTOM - BallPhysics.RADIUS and last_team == 1 - defenders:
		var sg2 := 1.0 if ball_v.x > 0.0 else -1.0
		ball_p.x = -sg2 * BallPhysics.RADIUS
		ball_v = Vector3(-ball_v.x * 0.15, ball_v.y * 0.6, ball_v.z * 0.8)
		traj_id += 1
		_count("net_hits")
		net_touched.emit()
		return true
	return false


# ------------------------------------------------------------------ contacts
func _try_contact(team: int) -> void:
	var n := next_n(team)
	if n >= 3:
		return
	var best: SimPlayer = null
	var best_d := INF
	var best_dive := false
	for q: SimPlayer in players[team]:
		if q == last_player and last_team == team and last_kind != "block":
			continue
		var w := contact_window(n, q)
		if ball_p.y < w.x or ball_p.y > w.y:
			continue
		var d := Vector2(q.pos.x - ball_p.x, q.pos.y - ball_p.z).length()
		var reach := 1.0 if n == 0 else 1.25
		var dive := false
		if n == 0 and d > reach and d <= 1.8 and ball_p.y <= 1.1:
			dive = true
		elif d > reach:
			continue
		if d < best_d:
			best_d = d
			best = q
			best_dive = dive
	if best == null:
		return
	if best == controlled and not assist and t > attempt_until:
		return  # user must press the action button in time
	if best == controlled and best_dive and not assist and not attempt_dive:
		return
	_do_contact(team, n, best, best_dive, best_d)


func _quality(skill: float, d: float, dive: bool, hdelta: float = 0.0) -> float:
	var speed_factor := 1.0 - 0.35 * clampf((ball_v.length() - 8.0) / 25.0, 0.0, 1.0)
	var qv := skill * (1.0 - 0.3 * minf(d, 1.7) / 0.9) * speed_factor
	qv *= (1.0 - 0.4 * maxf(0.0, hdelta))
	if dive:
		qv *= 0.45
	return clampf(qv, 0.03, 1.0)


func _do_contact(team: int, n: int, q: SimPlayer, dive: bool, d: float) -> void:
	if last_team != team:
		contacts = [0, 0]
	contacts[team] += 1
	rally_contacts += 1
	var pos := ball_p
	var opp := 1 - team
	if n == 0:
		var kind := "dig" if (last_kind in ["attack", "block"] or ball_v.length() > 14.0) else "pass"
		var skill: float = q.skills.dig if kind == "dig" else q.skills.reception
		var qq := _quality(skill, d, dive)
		var sig := 0.25 + (1.0 - qq) * 2.0
		var tgt := _mirror(team, SETTER_SPOT) + Vector2(_noise(sig), _noise(sig))
		var vel := _loft_velocity(pos, tgt, 4.0)
		vel = _perturb(vel, maxf(skill, 0.3), 0.03)
		set_q = qq
		set_target_player = null
		_set_ball(pos, vel, team, q, kind)
		_count(kind + "s")
		stats["recv_q_sum_x100"] = int(stats.get("recv_q_sum_x100", 0)) + int(qq * 100.0)
	elif n == 1:
		var choice := _choose_set(team)
		if choice.is_empty():
			var tgt_free := _free_target(opp)
			_set_ball(pos, _over(pos, tgt_free, opp), team, q, "free")
			_count("frees")
			return
		var hitter: SimPlayer = choice["hitter"]
		var axz: Vector2 = choice["xz"]
		var qq2 := _quality(q.skills.setting, d, dive) * (0.5 + 0.5 * set_q)
		var sig2 := 0.15 + (1.0 - qq2) * 1.1
		var tgt2 := axz + Vector2(_noise(sig2), _noise(sig2))
		var vel2 := _loft_velocity(pos, tgt2, 3.6 if hitter.zone == 3 else 4.0)
		vel2 = _perturb(vel2, maxf(q.skills.setting, 0.3), 0.02)
		set_target_team = team
		set_target_player = hitter
		set_target_xz = axz
		set_q = qq2
		_set_ball(pos, vel2, team, q, "set")
		_count("sets")
		_count("set_" + hitter.role)
	else:
		if q.is_hitter() and pos.y >= Court.NET_HEIGHT + 0.35:
			_attack(team, q, pos, d)
		else:
			_set_ball(pos, _over(pos, _free_target(opp), opp), team, q, "free")
			_count("frees")


func _loft_velocity(pos: Vector3, tgt: Vector2, apex: float) -> Vector3:
	var sol := BallPhysics.solve_loft(pos, tgt, apex)
	if sol.is_empty():
		return Vector3(0.0, 8.0, 0.0)
	return sol["velocity"]


func _choose_set(team: int) -> Dictionary:
	var opp := 1 - team
	var blockers: Array = []
	for m: SimPlayer in players[opp]:
		if m.is_front():
			blockers.append(m)
	var weights := {"Outside": 0.9, "Outside2": 0.9, "Opposite": 0.85, "Middle": 0.6, "Middle2": 0.6}
	var best: SimPlayer = null
	var best_w := -INF
	var best_xz := Vector2.ZERO
	for h: SimPlayer in players[team]:
		if not h.is_hitter() or h == last_player:
			continue
		var axz := _anchor(team, h.zone)
		var w: float = float(weights.get(h.role, 0.5)) * (0.45 + 0.55 * (h.skills.spike_power + h.skills.spike_acc) / 2.0)
		var near := 0
		for b: SimPlayer in blockers:
			if absf(b.pos.y - axz.y) < 1.0:
				near += 1
		w *= (1.0 - 0.3 * near)
		if h.zone == 3 and set_q < 0.55:
			w *= 0.3  # no quick set off a bad pass
		if w > best_w:
			best_w = w
			best = h
			best_xz = axz
	if best == null:
		return {}
	return {"hitter": best, "xz": best_xz}


func _free_target(opp: int) -> Vector2:
	var best_d := -INF
	var best := Vector2.ZERO
	for c in [Vector2(-4.5, 0.0), Vector2(-6.0, 2.5), Vector2(-6.0, -2.5), Vector2(-3.5, 3.0), Vector2(-3.5, -3.0)]:
		var cm := _mirror(opp, c)
		var md := INF
		for m: SimPlayer in players[opp]:
			md = minf(md, m.pos.distance_to(cm))
		if md > best_d:
			best_d = md
			best = cm
	return best


## Free ball over the net: guaranteed to return a velocity (steeper arcs, then a high lob).
func _over(pos: Vector3, tgt: Vector2, opp: int) -> Vector3:
	var sol := BallPhysics.solve_clearing(pos, tgt)
	if sol.is_empty():
		sol = BallPhysics.solve_clearing(pos, _mirror(opp, Vector2(-4.5, 0.0)), 0.0)
	if sol.is_empty():
		sol = BallPhysics.solve_speed(pos, 82.0, _mirror(opp, Vector2(-3.0, 0.0)))
	if sol.is_empty():
		return Vector3(_side(opp) * 4.0, 9.0, 0.0)
	return sol["velocity"]


func _attack(team: int, q: SimPlayer, pos: Vector3, d: float) -> void:
	var opp := 1 - team
	var is_user := (q == controlled)
	var qq := _quality(q.skills.spike_acc, d, false) * (0.55 + 0.45 * set_q)
	var sig := 0.2 + (1.0 - qq) * 1.9
	var blockers: Array = []
	var floor_def: Array = []
	for m: SimPlayer in players[opp]:
		if m.is_front():
			blockers.append(m)
		else:
			floor_def.append(m)
	var cands := _attack_candidates(opp)
	if is_user:
		if user_target_zone != -1:
			var zc := Court.zone_center(int(_side(opp)), user_target_zone)
			var tgt_user := Vector2(zc.x, zc.z)
			if want_tip:
				tgt_user.x = 2.0 * _side(opp)
			cands = [[tgt_user, "tip" if want_tip else "spike"]]
		elif want_tip:
			cands = cands.filter(func(c: Array) -> bool: return c[1] == "tip")
	var best_sc := -INF
	var best_tgt := Vector2.ZERO
	var best_kind := "spike"
	for c in cands:
		var tgt: Vector2 = c[0]
		var kind: String = c[1]
		var zc2 := pos.z + (tgt.y - pos.z) * absf(pos.x) / (absf(pos.x) + absf(tgt.x) + 0.000001)
		var sc := INF
		if kind == "spike":
			for m: SimPlayer in floor_def:
				sc = minf(sc, m.pos.distance_to(tgt))
			for b: SimPlayer in blockers.slice(0, 3):
				if absf(b.pos.y - zc2) < 0.7:
					sc -= 1.6
					break
		else:
			for m: SimPlayer in players[opp]:
				sc = minf(sc, m.pos.distance_to(tgt))
		var margin := minf(Court.HALF_LENGTH - absf(tgt.x), Court.HALF_WIDTH - absf(tgt.y))
		sc -= maxf(0.0, 1.2 * sig - margin) * 2.0
		if kind == "tip":
			sc -= 1.3 + 1.0 * (1.0 - q.skills.tip)
		if sc > best_sc:
			best_sc = sc
			best_tgt = tgt
			best_kind = kind
	var noisy := Vector2(best_tgt.x + _noise(sig), best_tgt.y + _noise(sig))
	var sol: Dictionary
	if best_kind == "tip":
		sol = BallPhysics.solve_clearing(pos, noisy, 0.12, -12.0)
	else:
		sol = BallPhysics.solve_attack(pos, noisy, 22.0 + 12.0 * q.skills.spike_power)
		if sol.is_empty():
			sol = BallPhysics.solve_clearing(pos, noisy)
	var vel: Vector3
	if sol.is_empty():
		vel = _over(pos, _mirror(opp, Vector2(-5.0, 0.0)), opp)
	else:
		vel = sol["velocity"]
	vel = _perturb(vel, q.skills.spike_acc, 0.05 if best_kind == "spike" else 0.03)
	_set_ball(pos, vel, team, q, "attack")
	_count("attacks")
	_count("attack_" + best_kind)
	set_target_player = null
	want_tip = false
	for m: SimPlayer in players[opp]:
		if m == controlled and not assist:
			continue  # user blocker must press BLOCK
		m.block_until = t + 0.8


func _attack_candidates(opp: int) -> Array:
	var out: Array = []
	var s := _side(opp)
	for c in [Vector2(7.5, 3.8), Vector2(7.5, -3.8), Vector2(7.5, 0.0), Vector2(5.0, 3.8), Vector2(5.0, -3.8),
			Vector2(5.0, 0.0), Vector2(3.4, 2.0), Vector2(3.4, -2.0)]:
		out.append([Vector2(c.x * s, c.y), "spike"])
	for c in [Vector2(2.0, 3.0), Vector2(2.0, -3.0), Vector2(2.0, 0.0)]:
		out.append([Vector2(c.x * s, c.y), "tip"])
	return out


# ------------------------------------------------------------------ rally end
func _landed() -> void:
	var x := ball_p.x
	var z := ball_p.z
	var L := last_team
	var K := last_kind
	var inside := Court.is_in(ball_p)
	var owner := 0 if x < 0.0 else 1
	var winner: int
	var reason: String
	if inside:
		winner = 1 - owner
		if K == "serve":
			reason = "ace" if owner != L else "serve_error"
		elif K == "attack":
			reason = "kill" if owner != L else "attack_error"
		elif K == "block":
			reason = "block_point" if owner != L else "block_error"
		else:
			reason = "free_ball_won" if owner != L else "dropped"
	else:
		winner = 1 - L
		reason = "out_" + K
	_count("pt_" + reason)
	in_play = false
	score[winner] += 1
	phase = "point"
	phase_t = 0.0
	last_point_reason = reason
	if winner != serving:  # side-out: serve changes, the new serving team rotates
		serving = winner
		for q: SimPlayer in players[winner]:
			q.zone = q.zone - 1 if q.zone > 1 else 6
	if maxi(score[0], score[1]) >= POINTS_TO_WIN and absi(score[0] - score[1]) >= 2:
		phase = "match_over"
	point_scored.emit(winner, reason)


# ------------------------------------------------------------------ user actions (hybrid control)
## Label for the main context button, plus which secondary buttons make sense right now.
func context_action() -> Dictionary:
	var out := {"label": "", "tip": false, "dive": false}
	if user_team < 0 or controlled == null or phase == "match_over":
		return out
	if phase == "pre_serve":
		if serving == user_team:
			out["label"] = "SERVE"
		return out
	if phase != "rally":
		return out
	var mode := team_mode(user_team)
	if mode == "defending":
		if controlled.is_front():
			out["label"] = "BLOCK"
		return out
	var n := next_n(user_team)
	if n == 0:
		out["label"] = "DIG" if (last_kind in ["attack", "block"] or ball_v.length() > 14.0) else "PASS"
		out["dive"] = true
	elif n == 1:
		out["label"] = "SET"
	else:
		out["label"] = "SPIKE" if controlled.is_hitter() else "FREE BALL"
		out["tip"] = controlled.is_hitter()
	return out


func press_action(dive: bool = false) -> void:
	if phase == "pre_serve":
		if serving == user_team:
			var tgt: Variant = null
			if user_target_zone != -1:
				var zc := Court.zone_center(int(_side(1 - user_team)), user_target_zone)
				tgt = Vector2(zc.x, zc.z)
			serve(tgt, user_jump_serve)
		return
	if phase != "rally" or controlled == null:
		return
	if team_mode(user_team) == "defending" and controlled.is_front():
		controlled.block_until = t + 0.8
		return
	attempt_until = t + 0.4
	attempt_dive = dive
