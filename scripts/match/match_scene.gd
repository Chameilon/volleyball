extends Node3D
## Stage 2 playable match: HOME (you, blue) vs AWAY (AI, red). First to 25, win by 2.
## Scene assembly and input only; all rules/physics/AI live in MatchSim.

const ZONE_CYCLE := [-1, 5, 6, 1, 4, 3, 2]  # -1 = AUTO
const GFX_NAMES := ["Low", "Medium", "High"]
const HOME_COLOR := Color(0.15, 0.45, 0.95)
const AWAY_COLOR := Color(0.9, 0.25, 0.25)
const REASON_TEXT := {
	"ace": "ACE", "serve_error": "SERVE ERROR", "kill": "KILL", "attack_error": "ATTACK ERROR",
	"block_point": "BLOCK POINT", "block_error": "BLOCK ERROR", "free_ball_won": "FREE BALL",
	"dropped": "BALL DROPPED",
}

var sim := MatchSim.new()
var _ball: Ball
var _cam: BroadcastCamera
var _hud: MatchHud
var _light: DirectionalLight3D
var _actors: Dictionary = {}  # SimPlayer -> PlayerActor
var _target_idx := 0
var _gfx := 1
var _fps_timer := 0.0
var _seed := 1


func _ready() -> void:
	_setup_environment()
	CourtBuilder.build(self)
	_ball = Ball.new()
	add_child(_ball)
	_cam = BroadcastCamera.new()
	_cam.target = _ball
	add_child(_cam)
	_hud = MatchHud.new()
	add_child(_hud)
	_hud.act_pressed.connect(func() -> void: sim.press_action(false))
	_hud.dive_pressed.connect(func() -> void: sim.press_action(true))
	_hud.tip_pressed.connect(func() -> void: sim.want_tip = true)
	_hud.switch_pressed.connect(func() -> void: sim.cycle_controlled())
	_hud.target_pressed.connect(_on_target)
	_hud.serve_type_pressed.connect(func() -> void:
		sim.user_jump_serve = not sim.user_jump_serve
		_refresh_labels())
	_hud.assist_pressed.connect(func() -> void:
		sim.assist = not sim.assist
		_refresh_labels())
	_hud.gfx_pressed.connect(_on_gfx)
	_hud.reset_pressed.connect(_new_match)
	_new_match()


func _setup_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.1, 0.12, 0.18)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.85, 0.88, 1.0)
	env.ambient_light_energy = 0.6
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	_light = DirectionalLight3D.new()
	_light.rotation_degrees = Vector3(-55.0, -30.0, 0.0)
	_light.light_energy = 0.9
	add_child(_light)


func _new_match() -> void:
	for a: PlayerActor in _actors.values():
		a.queue_free()
	_actors.clear()
	_seed += 1
	sim = MatchSim.new()
	sim.user_team = 0
	sim.assist = true
	sim.setup(RosterFactory.build(0), RosterFactory.build(1), _seed, 0)
	sim.point_scored.connect(_on_point)
	sim.control_changed.connect(_on_control_changed)
	sim.block_touched.connect(func() -> void: _hud.set_info("BLOCK TOUCH"))
	sim.net_touched.connect(func() -> void: _hud.set_info("Net"))
	sim.serve_fired.connect(func(team: int) -> void: _hud.set_info("Serve" if team == 0 else "Incoming serve"))
	for team in 2:
		for p: SimPlayer in sim.players[team]:
			var a := PlayerActor.new()
			a.setup(p, HOME_COLOR if team == 0 else AWAY_COLOR)
			add_child(a)
			_actors[p] = a
	_on_control_changed(sim.controlled)
	_refresh_labels()
	_apply_gfx()
	_hud.set_info("You are blue. Serve with the action button.")


func _physics_process(delta: float) -> void:
	var keys := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	sim.input_vec = (_hud.joystick.output + keys).limit_length(1.0)
	sim.step(delta)


func _process(delta: float) -> void:
	for p: SimPlayer in _actors:
		(_actors[p] as PlayerActor).sync_from_sim(sim.t)
	_ball.show_at(sim.ball_p)
	_hud.set_score("%d : %d" % [sim.score[0], sim.score[1]])
	var ctx := sim.context_action()
	_hud.set_context(ctx["label"], ctx["tip"], ctx["dive"])
	_fps_timer += delta
	if _fps_timer >= 0.5:
		_fps_timer = 0.0
		_hud.set_fps(Engine.get_frames_per_second())


func _on_control_changed(p: SimPlayer) -> void:
	for sp: SimPlayer in _actors:
		(_actors[sp] as PlayerActor).set_controlled(sp == p)


func _on_point(winner: int, reason: String) -> void:
	var who := "You" if winner == 0 else "Opponent"
	var text: String = REASON_TEXT.get(reason, reason.replace("_", " ").to_upper())
	if sim.phase == "match_over":
		_hud.set_info("%s WIN THE MATCH %d-%d  (NEW MATCH to play again)" % ["YOU" if winner == 0 else "OPPONENT", sim.score[0], sim.score[1]])
	else:
		_hud.set_info("%s: %s point" % [who, text])


func _on_target() -> void:
	_target_idx = (_target_idx + 1) % ZONE_CYCLE.size()
	sim.user_target_zone = ZONE_CYCLE[_target_idx]
	_refresh_labels()


func _refresh_labels() -> void:
	var z: int = ZONE_CYCLE[_target_idx]
	_hud.set_target_label("TARGET: %s" % ("AUTO" if z == -1 else "Z%d" % z))
	_hud.set_type_label("SERVE: %s" % ("JUMP" if sim.user_jump_serve else "FLOAT"))
	_hud.set_assist_label("ASSIST: %s" % ("ON" if sim.assist else "OFF"))
	_hud.set_gfx_label("GFX: %s" % GFX_NAMES[_gfx])


func _on_gfx() -> void:
	_gfx = (_gfx + 1) % GFX_NAMES.size()
	_apply_gfx()
	_refresh_labels()


func _apply_gfx() -> void:
	var vp := get_viewport()
	match _gfx:
		0:
			vp.scaling_3d_scale = 0.6
			vp.msaa_3d = Viewport.MSAA_DISABLED
			_light.shadow_enabled = false
		1:
			vp.scaling_3d_scale = 0.85
			vp.msaa_3d = Viewport.MSAA_DISABLED
			_light.shadow_enabled = true
		2:
			vp.scaling_3d_scale = 1.0
			vp.msaa_3d = Viewport.MSAA_2X
			_light.shadow_enabled = true
