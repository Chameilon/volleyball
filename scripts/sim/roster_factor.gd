class_name RosterFactory
extends RefCounted
## Default 6-player 5-1 rosters for Stage 2 (no libero until Stage 3 libero rules). Mirrors default_roster() in
## tools/rally_ref.py. Players differ in body, movement and independent skills, not just a single rating.


## team: 0 home / 1 away. boost shifts all skills (for strong-vs-weak tests).
static func build(team: int, boost: float = 0.0) -> Array:
	var out: Array = []
	# role, zone, height, speed, accel, lateral, reaction, vertical, skill overrides
	var rows := [
		["Setter", 1, 1.88, 5.4, 9.5, 0.95, 0.22, 0.55, {"setting": 0.85, "reception": 0.5, "serve_power": 0.45}],
		["Opposite", 2, 1.98, 5.2, 8.8, 0.85, 0.25, 0.70, {"spike_power": 0.75, "block": 0.55, "reception": 0.35}],
		["Middle", 3, 2.05, 4.9, 8.0, 0.75, 0.27, 0.65, {"block": 0.75, "spike_acc": 0.65, "reception": 0.3, "serve_power": 0.55}],
		["Outside", 4, 1.93, 5.5, 9.0, 0.90, 0.24, 0.72, {"reception": 0.7, "dig": 0.6, "spike_power": 0.65}],
		["Outside2", 5, 1.91, 5.5, 9.2, 0.92, 0.23, 0.68, {"reception": 0.75, "dig": 0.7, "spike_power": 0.6, "serve_power": 0.65}],
		["Middle2", 6, 2.03, 4.9, 8.0, 0.75, 0.27, 0.65, {"block": 0.7, "spike_acc": 0.6, "reception": 0.3}],
	]
	for r in rows:
		var p := SimPlayer.new()
		p.team = team
		p.role = r[0]
		p.zone = r[1]
		p.profile = PhysicalProfile.make(r[2], r[3], r[4], r[5], r[7], r[6])
		p.skills = SkillSet.make(r[8], boost)
		out.append(p)
	return out
