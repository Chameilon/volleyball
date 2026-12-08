class_name CourtBuilder
extends RefCounted
## Builds the court, lines, net and surrounding floor procedurally from primitive meshes: zero texture memory,
## a handful of draw calls. Front-row zones are tinted lighter than back-row zones so rows read at a glance.

const FLOOR_COLOR := Color(0.16, 0.2, 0.3)
const FREE_ZONE_COLOR := Color(0.24, 0.42, 0.62)
const BACK_ROW_COLOR := Color(0.86, 0.52, 0.22)
const FRONT_ROW_COLOR := Color(0.93, 0.63, 0.32)
const LINE_COLOR := Color(1, 1, 1)


static func build(parent: Node3D) -> void:
	_box(parent, Vector3(60, 0.1, 40), Vector3(0, -0.06, 0), FLOOR_COLOR)
	_box(parent, Vector3(Court.LENGTH + Court.FREE_ZONE * 2.0, 0.02, Court.WIDTH + Court.FREE_ZONE * 2.0), Vector3(0, -0.005, 0), FREE_ZONE_COLOR)
	_box(parent, Vector3(Court.LENGTH, 0.02, Court.WIDTH), Vector3(0, 0.0, 0), BACK_ROW_COLOR)
	for s in [-1.0, 1.0]:
		var cx: float = s * Court.ATTACK_LINE * 0.5
		_box(parent, Vector3(Court.ATTACK_LINE, 0.021, Court.WIDTH), Vector3(cx, 0.0, 0), FRONT_ROW_COLOR)

	var y := 0.012
	var w := 0.05
	# Boundary
	_box(parent, Vector3(Court.LENGTH, 0.01, w), Vector3(0, y, Court.HALF_WIDTH), LINE_COLOR)
	_box(parent, Vector3(Court.LENGTH, 0.01, w), Vector3(0, y, -Court.HALF_WIDTH), LINE_COLOR)
	_box(parent, Vector3(w, 0.01, Court.WIDTH), Vector3(Court.HALF_LENGTH, y, 0), LINE_COLOR)
	_box(parent, Vector3(w, 0.01, Court.WIDTH), Vector3(-Court.HALF_LENGTH, y, 0), LINE_COLOR)
	# Centre line and attack lines
	_box(parent, Vector3(w, 0.01, Court.WIDTH), Vector3(0, y, 0), LINE_COLOR)
	_box(parent, Vector3(w, 0.01, Court.WIDTH), Vector3(Court.ATTACK_LINE, y, 0), LINE_COLOR)
	_box(parent, Vector3(w, 0.01, Court.WIDTH), Vector3(-Court.ATTACK_LINE, y, 0), LINE_COLOR)

	_build_net(parent)


static func _build_net(parent: Node3D) -> void:
	var post_z := Court.HALF_WIDTH + 0.5
	for s in [-1.0, 1.0]:
		var post := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.05
		cyl.bottom_radius = 0.05
		cyl.height = Court.POST_HEIGHT
		cyl.radial_segments = 8
		post.mesh = cyl
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.7, 0.7, 0.75)
		post.material_override = m
		post.position = Vector3(0, Court.POST_HEIGHT * 0.5, s * post_z)
		parent.add_child(post)
	var net_len := post_z * 2.0
	_box(parent, Vector3(0.02, 1.0, net_len), Vector3(0, Court.NET_HEIGHT - 0.5, 0), Color(0.05, 0.05, 0.05), 0.55)
	_box(parent, Vector3(0.04, 0.08, net_len), Vector3(0, Court.NET_HEIGHT - 0.04, 0), Color.WHITE)


static func _box(parent: Node3D, size: Vector3, pos: Vector3, color: Color, alpha: float = 1.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(color, alpha)
	if alpha < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi
