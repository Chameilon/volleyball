class_name MatchHud
extends CanvasLayer
## Stage 2 match interface. Every button is wired to real behaviour in match_scene.gd / MatchSim.
## Context buttons (ACT, TIP, DIVE) are hidden when the action is not legal, never shown disabled.

signal act_pressed
signal tip_pressed
signal dive_pressed
signal switch_pressed
signal target_pressed
signal serve_type_pressed
signal assist_pressed
signal gfx_pressed
signal reset_pressed

var joystick: VirtualJoystick

var _score: Label
var _info: Label
var _fps: Label
var _act: Button
var _tip: Button
var _dive: Button
var _btn_target: Button
var _btn_type: Button
var _btn_assist: Button
var _btn_gfx: Button


func _ready() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	joystick = VirtualJoystick.new()
	_anchor(joystick, 0.0, 1.0, 40, -304, 304, -40)
	root.add_child(joystick)

	_act = _make_button("", act_pressed, 1.0, 1.0, -230, -210, -40, -40, 34)
	_tip = _make_button("TIP", tip_pressed, 1.0, 1.0, -440, -270, -250, -170, 26)
	_dive = _make_button("DIVE", dive_pressed, 1.0, 1.0, -440, -150, -250, -40, 26)
	root.add_child(_act)
	root.add_child(_tip)
	root.add_child(_dive)

	_btn_target = _make_button("", target_pressed, 1.0, 0.0, -230, 16, -16, 76, 22)
	_btn_type = _make_button("", serve_type_pressed, 1.0, 0.0, -230, 84, -16, 144, 22)
	_btn_assist = _make_button("", assist_pressed, 1.0, 0.0, -230, 152, -16, 212, 22)
	_btn_gfx = _make_button("", gfx_pressed, 1.0, 0.0, -230, 220, -16, 280, 22)
	root.add_child(_btn_target)
	root.add_child(_btn_type)
	root.add_child(_btn_assist)
	root.add_child(_btn_gfx)
	root.add_child(_make_button("SWITCH PLAYER", switch_pressed, 1.0, 0.0, -230, 288, -16, 348, 22))
	root.add_child(_make_button("NEW MATCH", reset_pressed, 1.0, 0.0, -230, 356, -16, 416, 22))

	_score = Label.new()
	_score.add_theme_font_size_override("font_size", 44)
	_score.add_theme_color_override("font_outline_color", Color.BLACK)
	_score.add_theme_constant_override("outline_size", 8)
	_score.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_anchor(_score, 0.5, 0.0, -220, 8, 220, 70)
	root.add_child(_score)

	_info = Label.new()
	_info.add_theme_font_size_override("font_size", 24)
	_info.add_theme_color_override("font_outline_color", Color.BLACK)
	_info.add_theme_constant_override("outline_size", 6)
	_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_anchor(_info, 0.5, 0.0, -360, 74, 360, 130)
	root.add_child(_info)

	_fps = Label.new()
	_fps.add_theme_font_size_override("font_size", 18)
	_fps.add_theme_color_override("font_outline_color", Color.BLACK)
	_fps.add_theme_constant_override("outline_size", 4)
	_anchor(_fps, 0.0, 0.0, 20, 10, 300, 40)
	root.add_child(_fps)

	set_context("", false, false)


func set_score(text: String) -> void:
	_score.text = text


func set_info(text: String) -> void:
	_info.text = text


func set_fps(fps: int) -> void:
	_fps.text = "%d FPS" % fps


func set_context(label: String, tip_ok: bool, dive_ok: bool) -> void:
	_act.visible = label != ""
	_act.text = label
	_tip.visible = tip_ok
	_dive.visible = dive_ok


func set_target_label(text: String) -> void:
	_btn_target.text = text


func set_type_label(text: String) -> void:
	_btn_type.text = text


func set_assist_label(text: String) -> void:
	_btn_assist.text = text


func set_gfx_label(text: String) -> void:
	_btn_gfx.text = text


func _make_button(label: String, sig: Signal, ax: float, ay: float, l: float, t: float, r: float, b: float, font: int) -> Button:
	var btn := Button.new()
	btn.text = label
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", font)
	_anchor(btn, ax, ay, l, t, r, b)
	btn.pressed.connect(func() -> void: sig.emit())
	return btn


func _anchor(c: Control, ax: float, ay: float, l: float, t: float, r: float, b: float) -> void:
	c.anchor_left = ax
	c.anchor_right = ax
	c.anchor_top = ay
	c.anchor_bottom = ay
	c.offset_left = l
	c.offset_top = t
	c.offset_right = r
	c.offset_bottom = b
