class_name PhysicalProfile
extends Resource
## Physical individuality (design section 2A). In Stage 1 only max_speed, acceleration and lateral_factor
## drive gameplay (movement). The remaining fields are stored now so saves stay stable, and become
## active in Stage 2 (reach, jump, reaction) and Stage 4 (stamina, strength, agility).

@export var height_m := 1.95
@export var weight_kg := 85.0
@export var standing_reach_m := 2.55
@export var arm_span_m := 1.98
@export var vertical_jump_m := 0.70
## m/s, straight-line top speed
@export var max_speed := 5.5
## m/s^2
@export var acceleration := 9.0
## Multiplier on movement across the court (along the net). >1 = quick sidestepping.
@export var lateral_factor := 0.85
@export var agility := 0.5
@export var reaction_time_s := 0.25


func jump_reach_m() -> float:
	return standing_reach_m + vertical_jump_m


static func make(height: float, speed: float, accel_: float, lateral: float, vertical: float = 0.65, reaction: float = 0.24) -> PhysicalProfile:
	var p := PhysicalProfile.new()
	p.height_m = height
	p.standing_reach_m = height * 1.31
	p.arm_span_m = height * 1.01
	p.max_speed = speed
	p.acceleration = accel_
	p.lateral_factor = lateral
	p.vertical_jump_m = vertical
	p.reaction_time_s = reaction
	return p
