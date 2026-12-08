class_name BroadcastCamera
extends Camera3D
## Side-on elevated broadcast camera. Looks across the court from the +z side so the net runs left-right and
## the 18 m length uses the full landscape width; depth (front/back row) reads vertically.
##
## KEEP_WIDTH guarantees the whole court length stays visible on any aspect ratio. fov is the horizontal fov.
## NOTE: framing numbers are first-pass geometry (unverified on device); tune in Stage 9.

@export var base_position := Vector3(0.0, 8.5, 15.5)
@export var look_target := Vector3(0.0, 0.8, 0.0)
## Fraction of the followed node's x offset applied to the camera, and the clamp on that shift.
@export var follow_factor := 0.2
@export var max_shift := 1.8
@export var smoothing := 4.0

var target: Node3D


func _ready() -> void:
	keep_aspect = Camera3D.KEEP_WIDTH
	fov = 68.0
	position = base_position
	look_at(look_target, Vector3.UP)


func _process(delta: float) -> void:
	var shift := 0.0
	if target != null:
		shift = clampf(target.position.x * follow_factor, -max_shift, max_shift)
	var k := 1.0 - exp(-smoothing * delta)
	position.x = lerpf(position.x, base_position.x + shift, k)
	look_at(Vector3(position.x * 0.6, look_target.y, look_target.z), Vector3.UP)
