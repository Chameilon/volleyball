class_name VirtualJoystick
extends Control
## Fixed-position on-screen joystick. Multi-touch safe: tracks its own finger index so other buttons keep working.
## `output` is a Vector2 in [-1, 1]; up on the stick is negative y.

@export var stick_radius := 110.0

var output := Vector2.ZERO

var _touch_index := -1


func _ready() -> void:
	custom_minimum_size = Vector2.ONE * stick_radius * 2.4
	mouse_filter = Control.MOUSE_FILTER_STOP


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed and _touch_index == -1:
			_touch_index = t.index
			_update(t.position)
		elif not t.pressed and t.index == _touch_index:
			_release()
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		if d.index == _touch_index:
			_update(d.position)


func _update(local_pos: Vector2) -> void:
	output = ((local_pos - size * 0.5) / stick_radius).limit_length(1.0)
	queue_redraw()


func _release() -> void:
	_touch_index = -1
	output = Vector2.ZERO
	queue_redraw()


func _draw() -> void:
	var c := size * 0.5
	draw_circle(c, stick_radius, Color(1, 1, 1, 0.10))
	draw_arc(c, stick_radius, 0.0, TAU, 48, Color(1, 1, 1, 0.35), 3.0)
	draw_circle(c + output * stick_radius, stick_radius * 0.4, Color(1, 1, 1, 0.45))
