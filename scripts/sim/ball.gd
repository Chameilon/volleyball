class_name Ball
extends Node3D
## Ball VIEW (Stage 2): physics now lives in MatchSim. This node draws the ball and its ground shadow only.

var _shadow: MeshInstance3D


func _ready() -> void:
	var mi := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = BallPhysics.RADIUS
	mesh.height = BallPhysics.RADIUS * 2.0
	mesh.radial_segments = 16
	mesh.rings = 8
	mi.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.98, 0.9, 0.35)
	mi.material_override = mat
	add_child(mi)

	# Ground shadow: the main depth cue for a 2.5D camera, so it is always drawn, even on Low.
	_shadow = MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.16
	cyl.bottom_radius = 0.16
	cyl.height = 0.005
	cyl.radial_segments = 12
	_shadow.mesh = cyl
	var smat := StandardMaterial3D.new()
	smat.albedo_color = Color(0, 0, 0, 0.45)
	smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_shadow.material_override = smat
	_shadow.top_level = true
	add_child(_shadow)


func show_at(p: Vector3) -> void:
	position = p
	var h := maxf(p.y - BallPhysics.RADIUS, 0.0)
	_shadow.global_position = Vector3(p.x, 0.02, p.z)
	var s := clampf(1.0 - h * 0.07, 0.4, 1.0)
	_shadow.scale = Vector3(s, 1.0, s)
