class_name SkillSet
extends Resource
## Technical skills, each independent (0..1). Stage 2 uses this reduced set; Stage 4 expands it to the full
## list in the design brief (approach timing, roll shots, float/jump technique, ball control, ...).

@export var reception := 0.55
@export var dig := 0.55
@export var setting := 0.35
@export var spike_power := 0.55
@export var spike_acc := 0.55
@export var serve_acc := 0.6
@export var serve_power := 0.5
@export var block := 0.5
@export var tip := 0.5


## overrides: skill name -> value. boost shifts every skill (used for strong/weak team tests). Values clamp to 0.05..1.
static func make(overrides: Dictionary = {}, boost: float = 0.0) -> SkillSet:
	var s := SkillSet.new()
	for k in overrides:
		s.set(k, overrides[k])
	for name in ["reception", "dig", "setting", "spike_power", "spike_acc", "serve_acc", "serve_power", "block", "tip"]:
		var v: float = s.get(name)
		s.set(name, clampf(v + boost, 0.05, 1.0))
	return s
