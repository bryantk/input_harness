class_name RadialSelector
extends RefCounted
## Works out which way a dial turns when the player presses up, down, left or right.
##
## Ask [method get_turn_toward] once per press, then [method turn] that way for as long as
## the input is held. The dial carries on past the pressed side and around.

## Number of evenly spaced stops. Position 0 is North and they run clockwise.
var positions := 4
var position := 0

var _last_turn := 1


## The shorter way to a side of the dial, such as [constant Vector2.RIGHT] for East.
## Returns 1 for clockwise, -1 for counterclockwise, or 0 if no move brings it closer.
func get_turn_toward(direction: Vector2) -> int:
	if direction.is_zero_approx():
		return 0
	var target := fposmod(rad_to_deg(direction.angle()) + 90.0, 360.0)
	var here := _distance(position, target)
	var clockwise := _distance(position + 1, target)
	var counterclockwise := _distance(position - 1, target)
	if minf(clockwise, counterclockwise) > here - 0.001:
		return 0
	if is_equal_approx(clockwise, counterclockwise):
		return _last_turn
	return 1 if clockwise < counterclockwise else -1


## Moves one position: 1 clockwise, -1 counterclockwise.
func turn(way: int) -> void:
	if way != 0:
		_last_turn = way
		position = posmod(position + way, positions)


func get_step_angle() -> float:
	return 360.0 / positions


func _distance(from: int, target: float) -> float:
	return absf(angle_difference(deg_to_rad(from * get_step_angle()), deg_to_rad(target)))
