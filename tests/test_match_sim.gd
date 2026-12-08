extends SceneTree
## Headless tests for MatchSim (Stage 2).
## Run:  godot --headless --path . -s tests/test_match_sim.gd
## STATUS: written, NOT YET RUN (no Godot binary in the authoring environment). tools/rally_ref.py is the
## executed Python twin; its 960-rally results are in docs/DEVLOG.md.

var _fails := 0
var _run_len := [0, 0]
var _max_run := 0


func _check(cond: bool, msg: String) -> void:
	if cond:
		print("PASS  ", msg)
	else:
		print("FAIL  ", msg)
		_fails += 1


func _init() -> void:
	_test_rallies_finish_and_score()
	_test_contact_rule()
	_test_rotation()
	_test_quality_monotonic()
	_test_speed_attribute_changes_arrival()
	print("---- %s ----" % ("ALL PASSED" if _fails == 0 else "%d FAILED" % _fails))
	quit(1 if _fails > 0 else 0)


func _make(seed_value: int, boost_away: float = 0.0) -> MatchSim:
	var s := MatchSim.new()
	s.user_team = -1  # AI vs AI
	s.setup(RosterFactory.build(0), RosterFactory.build(1, boost_away), seed_value, 0)
	return s


func _play_rally(s: MatchSim) -> bool:
	var before: int = s.score[0] + s.score[1]
	for i in 60 * 150:
		s.step()
		if s.score[0] + s.score[1] > before:
			return true
	return false


func _test_rallies_finish_and_score() -> void:
	var s := _make(11)
	var ok := true
	var n := 20
	for i in n:
		if not _play_rally(s):
			ok = false
			break
	_check(ok, "%d AI-vs-AI rallies all terminate within 150 s of sim time" % n)
	_check(s.score[0] + s.score[1] == n, "every rally awards exactly one point (%d/%d)" % [s.score[0] + s.score[1], n])
	_check(int(s.stats.get("serves", 0)) == n, "one serve per rally")


func _on_contact(team: int, _p: SimPlayer, kind: String) -> void:
	if kind == "block":
		_run_len = [0, 0]
		return
	if kind == "serve":
		_run_len = [0, 0]
	var other := 1 - team
	_run_len[other] = 0
	_run_len[team] += 1
	_max_run = maxi(_max_run, _run_len[team])


func _test_contact_rule() -> void:
	var s := _make(23)
	_run_len = [0, 0]
	_max_run = 0
	s.contact_made.connect(_on_contact)
	for i in 15:
		_play_rally(s)
	_check(_max_run <= 3, "no team ever makes more than 3 consecutive contacts (max seen %d)" % _max_run)


func _test_rotation() -> void:
	var s := _make(5)
	var ok := true
	var side_outs := 0
	for i in 25:
		var prev_serving := s.serving
		if not _play_rally(s):
			ok = false
			break
		for team in 2:
			var zones: Array = []
			for p: SimPlayer in s.players[team]:
				zones.append(p.zone)
			zones.sort()
			if zones != [1, 2, 3, 4, 5, 6]:
				ok = false
		if s.serving != prev_serving:
			side_outs += 1
	_check(ok, "zones always remain a permutation of 1..6 after rotations")
	_check(side_outs > 0, "side-outs occurred and changed the serving team (%d)" % side_outs)


func _test_quality_monotonic() -> void:
	var s := _make(1)
	s.ball_v = Vector3(0.0, -5.0, 0.0)
	var hi := s._quality(0.8, 0.3, false)
	var lo := s._quality(0.4, 0.3, false)
	var far := s._quality(0.8, 1.2, false)
	var dive := s._quality(0.8, 0.3, true)
	s.ball_v = Vector3(0.0, -25.0, 20.0)
	var fast := s._quality(0.8, 0.3, false)
	_check(hi > lo, "higher skill gives higher contact quality")
	_check(hi > far, "contact farther from the body is worse")
	_check(hi > dive, "diving contacts are worse than set-position contacts")
	_check(hi > fast, "faster balls are harder to control")


func _test_speed_attribute_changes_arrival() -> void:
	var s := _make(1)
	var fast: SimPlayer = s.players[0][4]
	var slow: SimPlayer = s.players[0][2]
	fast.pos = Vector2(-8.0, 0.0)
	slow.pos = Vector2(-8.0, 1.0)
	fast.vel = Vector2.ZERO
	slow.vel = Vector2.ZERO
	var goal := Vector2(-3.0, 0.0)
	for i in 60:
		s._move(fast, goal, 1.0 / 60.0)
		s._move(slow, goal + Vector2(0.0, 1.0), 1.0 / 60.0)
	_check(fast.profile.max_speed > slow.profile.max_speed, "test setup: athletes have different speeds")
	_check(fast.pos.x > slow.pos.x, "faster athlete covers more ground in 1 s (%.2f vs %.2f)" % [fast.pos.x, slow.pos.x])
