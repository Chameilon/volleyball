class_name BallPhysics
extends RefCounted
## Pure ball flight model. No Node dependencies, so it is unit-testable headlessly.
##
## Coordinates (metres): x along court length (net at x = 0), z across width, y up.
## Model: gravity + quadratic air drag, semi-implicit Euler at TICK (120 Hz).
## Constants and solver strategy were verified in tools/physics_check.py (Python reference);
## this GDScript port has NOT been executed yet (no Godot binary in the dev environment).

const GRAVITY := 9.81
const RADIUS := 0.105
const MASS := 0.27
const AIR_DENSITY := 1.2
const DRAG_CD := 0.45
## 1/m. Acceleration from drag = -DRAG_K * |v| * v
const DRAG_K := 0.5 * AIR_DENSITY * DRAG_CD * PI * RADIUS * RADIUS / MASS
const NET_HEIGHT := 2.43
const NET_X := 0.0
const FLOOR_RESTITUTION := 0.75
const TICK := 1.0 / 120.0

const SOLVER_ITERATIONS := 14
const SOLVER_ANGLE_STEP_DEG := 2.0


static func accel(v: Vector3) -> Vector3:
	var sp := v.length()
	return Vector3(-DRAG_K * sp * v.x, -GRAVITY - DRAG_K * sp * v.y, -DRAG_K * sp * v.z)


## Simulate until floor contact. Returns {pos, net_y, time}; net_y is NAN if the net plane was never crossed.
static func trace(p0: Vector3, v0: Vector3, dt: float = TICK, t_max: float = 6.0) -> Dictionary:
	var p := p0
	var v := v0
	var t := 0.0
	var net_y := NAN
	while t < t_max:
		var prev := p
		v += accel(v) * dt
		p += v * dt
		t += dt
		if is_nan(net_y) and (prev.x - NET_X) * (p.x - NET_X) <= 0.0 and prev.x != p.x:
			var f := (NET_X - prev.x) / (p.x - prev.x)
			net_y = prev.y + f * (p.y - prev.y)
		if p.y <= RADIUS:
			var ff := (prev.y - RADIUS) / (prev.y - p.y)
			p = prev.lerp(p, ff)
			return {"pos": p, "net_y": net_y, "time": t}
	return {"pos": p, "net_y": net_y, "time": t}


static func launch_velocity(speed: float, angle_rad: float, dir: Vector2) -> Vector3:
	return Vector3(speed * cos(angle_rad) * dir.x, speed * sin(angle_rad), speed * cos(angle_rad) * dir.y)


## Bisect launch speed so the ball lands on `target` (x, z) for a fixed launch angle (degrees; negative = downward).
## Returns {} if impossible, else {speed, velocity, trace, angle}.
static func solve_speed(p0: Vector3, angle_deg: float, target: Vector2, v_max: float = 45.0) -> Dictionary:
	var to_target := Vector2(target.x - p0.x, target.y - p0.z)
	var d := to_target.length()
	if d < 0.01:
		return {}
	var dir := to_target / d
	var ang := deg_to_rad(angle_deg)
	var lo := 3.0
	var hi := v_max
	for i in SOLVER_ITERATIONS:
		var mid := 0.5 * (lo + hi)
		var res := trace(p0, launch_velocity(mid, ang, dir))
		var land: Vector3 = res["pos"]
		var travelled := Vector2(land.x - p0.x, land.z - p0.z).length()
		if travelled < d:
			lo = mid
		else:
			hi = mid
	var v0 := launch_velocity(hi, ang, dir)
	return {"speed": hi, "velocity": v0, "trace": trace(p0, v0), "angle": angle_deg}


## Serves/free balls: flattest arc that still clears the net by `margin`. Returns {} if none.
static func solve_clearing(p0: Vector3, target: Vector2, margin: float = 0.12, lo_deg: float = -25.0, hi_deg: float = 75.0) -> Dictionary:
	var ang := lo_deg
	while ang <= hi_deg:
		var sol := solve_speed(p0, ang, target)
		if not sol.is_empty():
			var tr: Dictionary = sol["trace"]
			var ny: float = tr["net_y"]
			if not is_nan(ny) and ny >= NET_HEIGHT + RADIUS + margin:
				return sol
		ang += SOLVER_ANGLE_STEP_DEG
	return {}


## Spikes: steepest downward arc that clears the net, lands on target, and stays under max_speed (m/s).
static func solve_attack(p0: Vector3, target: Vector2, max_speed: float = 32.0, margin: float = 0.05) -> Dictionary:
	var ang := -45.0
	while ang <= 5.0:
		var sol := solve_speed(p0, ang, target)
		if not sol.is_empty():
			var tr: Dictionary = sol["trace"]
			var ny: float = tr["net_y"]
			var land: Vector3 = tr["pos"]
			var err := Vector2(land.x - target.x, land.z - target.y).length()
			var spd: float = sol["speed"]
			if not is_nan(ny) and ny >= NET_HEIGHT + RADIUS + margin and spd <= max_speed and err < 0.15:
				return sol
		ang += SOLVER_ANGLE_STEP_DEG
	return {}


## Passes and sets: lowest steep arc whose apex (approx., drag ignored) reaches min_apex metres. {} only if unsolvable.
static func solve_loft(p0: Vector3, target: Vector2, min_apex: float) -> Dictionary:
	for a in [55.0, 60.0, 65.0, 70.0, 75.0, 80.0]:
		var sol := solve_speed(p0, a, target)
		if not sol.is_empty():
			var spd: float = sol["speed"]
			var vy := spd * sin(deg_to_rad(a))
			if p0.y + vy * vy / (2.0 * GRAVITY) >= min_apex:
				return sol
	return solve_speed(p0, 80.0, target)


## Where (x, z) and when the ball is next at height h while descending (or where it lands if that comes first).
## Returns {pos: Vector2, time: float}. Used by AI to choose an intercept point.
static func trace_to_height(p0: Vector3, v0: Vector3, h: float, t_max: float = 5.0) -> Dictionary:
	var p := p0
	var v := v0
	var t := 0.0
	if p.y <= h and v.y < 0.0:
		return {"pos": Vector2(p.x, p.z), "time": 0.0}
	while t < t_max:
		v += accel(v) * TICK
		p += v * TICK
		t += TICK
		if v.y < 0.0 and p.y <= maxf(h, RADIUS):
			return {"pos": Vector2(p.x, p.z), "time": t}
	return {"pos": Vector2(p.x, p.z), "time": t}
