class_name PlayerActor
extends Node3D
## Player VIEW (Stage 2): mirrors a SimPlayer. Movement, jumping state and decisions live in MatchSim.
## Placeholder capsule body; real animation is Stage 9.

var sim_player: SimPlayer

var _ring: MeshInstance3D
var _body: MeshInstance3D


func setup(p: SimPlayer, color: Color) -> void:
	sim_player = p
	rotation.y = deg_to_rad(-90.0 if p.team == 0 else 90.0)  # local -Z faces the net
	_build_visuals(color)
	sync_from_sim(0.0)


func set_controlled(on: bool) -> void:
	_ring.visible = on


func sync_from_sim(sim_time: float) -> void:
	var jump := 0.0
	if sim_player.block_until > sim_time:
		jump = 0.35  # blocking jump pose until real animation exists
	position = Vector3(sim_player.pos.x, jump, sim_player.pos.y)


func _build_visuals(color: Color) -> void:
	var h := sim_player.profile.height_m
	_body = MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.24
	cap.height = h
	cap.radial_segments = 10
	cap.rings = 4
	_body.mesh = cap
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	_body.material_override = mat
	_body.position.y = h * 0.5
	add_child(_body)

	# Chest marker so facing direction is readable.
	var nose := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.18, 0.12, 0.12)
	nose.mesh = box
	var nmat := StandardMaterial3D.new()
	nmat.albedo_color = Color.WHITE
	nose.material_override = nmat
	nose.position = Vector3(0.0, h * 0.78, -0.22)
	add_child(nose)

	# Setter gets a gold marker on the head so roles are distinguishable at a glance.
	if sim_player.role == "Setter":
		var hat := MeshInstance3D.new()
		var sph := SphereMesh.new()
		sph.radius = 0.13
		sph.height = 0.26
		hat.mesh = sph
		var hmat := StandardMaterial3D.new()
		hmat.albedo_color = Color(1.0, 0.8, 0.1)
		hat.material_override = hmat
		hat.position = Vector3(0.0, h + 0.1, 0.0)
		add_child(hat)

	var shadow := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.42
	cyl.bottom_radius = 0.42
	cyl.height = 0.005
	cyl.radial_segments = 14
	shadow.mesh = cyl
	var smat := StandardMaterial3D.new()
	smat.albedo_color = Color(0, 0, 0, 0.4)
	smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shadow.material_override = smat
	shadow.top_level = true
	shadow.position.y = 0.015
	add_child(shadow)
	_shadow_node = shadow

	_ring = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.5
	torus.outer_radius = 0.6
	torus.rings = 16
	torus.ring_segments = 6
	_ring.mesh = torus
	var rmat := StandardMaterial3D.new()
	rmat.albedo_color = Color(1.0, 0.85, 0.1)
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring.material_override = rmat
	_ring.position.y = 0.03
	_ring.scale = Vector3(1.0, 0.3, 1.0)
	_ring.visible = false
	add_child(_ring)


var _shadow_node: MeshInstance3D


func _process(_delta: float) -> void:
	# Shadow stays on the floor while the body jumps.
	if _shadow_node != null:
		_shadow_node.global_position = Vector3(global_position.x, 0.015, global_position.z)
