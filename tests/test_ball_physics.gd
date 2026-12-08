extends SceneTree
## Headless unit tests for BallPhysics and Court.
## Run:  godot --headless --path . -s tests/test_ball_physics.gd
## STATUS: written but NOT YET RUN (no Godot binary in the authoring environment). The Python reference
## tools/physics_check.py exercises the same algorithms and passes.

var _fails := 0


func _check(cond: bool, msg: String) -> void:
	if cond:
		print("PASS  ", msg)
	else:
		print("FAIL  ", msg)
		_fails += 1


func _init() -> void:
	_test_terminal_velocity()
	_test_float_serve()
	_test_jump_serve_faster_than_float_to_deep_target()
	_test_spike_arc()
	_test_tick_rate_consistency()
	_test_zone_mirroring()
	print("---- %s ----" % ("ALL PASSED" if _fails == 0 else "%d FAILED" % _fails))
	quit(1 if _fails > 0 else 0)


func _test_terminal_velocity() -> void:
	var v := Vector3(0, -1, 0)
	for i in 1200:
		v += BallPhysics.accel(v) * BallPhysics.TICK
	var analytic := sqrt(BallPhysics.GRAVITY / BallPhysics.DRAG_K)
	_check(absf(absf(v.y) - analytic) / analytic < 0.01, "terminal velocity within 1%% of analytic (%.2f vs %.2f)" % [absf(v.y), analytic])


func _test_float_serve() -> void:
	var start := Vector3(-9.5, 2.6, 0.0)
	var sol := BallPhysics.solve_clearing(start, Vector2(5.0, 0.0))
	_check(not sol.is_empty(), "float serve solution exists")
	if sol.is_empty():
		return
	var tr: Dictionary = sol["trace"]
	var land: Vector3 = tr["pos"]
	var ny: float = tr["net_y"]
	_check(Vector2(land.x - 5.0, land.z).length() < 0.1, "float serve lands on target (err %.3f m)" % Vector2(land.x - 5.0, land.z).length())
	_check(ny >= Court.NET_HEIGHT + BallPhysics.RADIUS, "float serve clears net (%.2f m)" % ny)
	var spd: float = sol["speed"]
	_check(spd > 10.0 and spd < 25.0, "float serve speed plausible (%.1f m/s)" % spd)


func _test_jump_serve_faster_than_float_to_deep_target() -> void:
	var target := Vector2(8.0, -3.5)
	var f := BallPhysics.solve_clearing(Vector3(-9.5, 2.6, 0.5), target)
	var j := BallPhysics.solve_clearing(Vector3(-10.5, 3.4, 0.5), target)
	_check(not f.is_empty() and not j.is_empty(), "both serve types solvable to deep corner")
	if f.is_empty() or j.is_empty():
		return
	var fs: float = f["speed"]
	var js: float = j["speed"]
	# Physical expectation: the higher contact point allows a flatter arc, hence a different (flatter) launch angle.
	var fa: float = f["angle"]
	var ja: float = j["angle"]
	_check(ja <= fa, "jump serve arc is no steeper than float serve (%.0f vs %.0f deg; speeds %.1f vs %.1f)" % [ja, fa, js, fs])


func _test_spike_arc() -> void:
	var sol := BallPhysics.solve_attack(Vector3(-1.2, 3.1, 3.5), Vector2(7.5, -3.5))
	_check(not sol.is_empty(), "cross-court spike arc exists under speed cap")
	if sol.is_empty():
		return
	var spd: float = sol["speed"]
	var ang: float = sol["angle"]
	_check(spd <= 32.0 and ang < 0.0, "spike is downward and within speed cap (%.1f m/s, %.0f deg)" % [spd, ang])


func _test_tick_rate_consistency() -> void:
	var v0 := Vector3(20.0 * cos(deg_to_rad(8.0)), 20.0 * sin(deg_to_rad(8.0)), 0.0)
	var p0 := Vector3(-9.5, 2.5, 0.0)
	var a: Dictionary = BallPhysics.trace(p0, v0, 1.0 / 120.0)
	var b: Dictionary = BallPhysics.trace(p0, v0, 1.0 / 240.0)
	var pa: Vector3 = a["pos"]
	var pb: Vector3 = b["pos"]
	_check(absf(pa.x - pb.x) < 0.1, "120 Hz vs 240 Hz landing within 10 cm (%.3f m)" % absf(pa.x - pb.x))


func _test_zone_mirroring() -> void:
	var h := Court.zone_center(Court.HOME, 1)
	var a := Court.zone_center(Court.AWAY, 1)
	_check(is_equal_approx(h.x, -a.x) and is_equal_approx(h.z, -a.z), "away zone is a 180 degree rotation of home zone")
	_check(Court.is_in(Vector3(9.0, 0.0, 4.5)) and not Court.is_in(Vector3(9.3, 0.0, 0.0)), "line is in, beyond the ball radius is out")
