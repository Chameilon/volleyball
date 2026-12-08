class_name Court
extends RefCounted
## FIVB indoor court geometry and zone helpers. Net plane is x = 0.
## HOME side occupies x < 0 and faces +x; AWAY occupies x > 0 and faces -x.
## For a team facing +x, its right-hand side is +z (right = forward x up).

const LENGTH := 18.0
const WIDTH := 9.0
const HALF_LENGTH := 9.0
const HALF_WIDTH := 4.5
const ATTACK_LINE := 3.0
const FREE_ZONE := 3.0
const NET_HEIGHT := 2.43
const POST_HEIGHT := 2.55

const HOME := -1
const AWAY := 1

## Centre of each numbered zone in the HOME team's frame (zones 1-6, FIVB numbering). Used for targeting.
const _ZONE_CENTER_HOME := {
	1: Vector2(-6.0, 3.0),
	2: Vector2(-1.5, 3.0),
	3: Vector2(-1.5, 0.0),
	4: Vector2(-1.5, -3.0),
	5: Vector2(-6.0, -3.0),
	6: Vector2(-6.0, 0.0),
}

## Where a player stands in zone N on defence/reception, HOME frame (placeholder until Stage 3 formations).
const _FORMATION_HOME := {
	1: Vector2(-6.5, 3.2),
	2: Vector2(-2.2, 3.2),
	3: Vector2(-2.2, 0.0),
	4: Vector2(-2.2, -3.2),
	5: Vector2(-6.5, -3.2),
	6: Vector2(-6.5, 0.0),
}


static func zone_center(side: int, zone: int) -> Vector3:
	return _mirror(_ZONE_CENTER_HOME[zone], side)


static func formation_pos(side: int, zone: int) -> Vector3:
	return _mirror(_FORMATION_HOME[zone], side)


static func _mirror(v: Vector2, side: int) -> Vector3:
	# AWAY is HOME rotated 180 degrees about the vertical axis through the court centre.
	if side == HOME:
		return Vector3(v.x, 0.0, v.y)
	return Vector3(-v.x, 0.0, -v.y)


## A landing is IN if any part of the ball touches the court (line is in), i.e. centre within radius of the lines.
static func is_in(pos: Vector3) -> bool:
	return absf(pos.x) <= HALF_LENGTH + BallPhysics.RADIUS and absf(pos.z) <= HALF_WIDTH + BallPhysics.RADIUS
