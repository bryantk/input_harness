extends Node
## Drives a dial by asking the harness for its state on every physics tick.

const DIRECTIONS: Dictionary[StringName, Vector2] = {
	&"dial_up": Vector2.UP, &"dial_right": Vector2.RIGHT,
	&"dial_down": Vector2.DOWN, &"dial_left": Vector2.LEFT,
}

@export var stepper: RadialStepper

var _counts: Dictionary[StringName, int] = {}


func _physics_process(_delta: float) -> void:
	for action_name in DIRECTIONS:
		# consume() also catches a tap that was released before this tick.
		if InputHarness.consume(action_name):
			stepper.press(stepper.get_turn_toward(DIRECTIONS[action_name]), action_name)
			_counts[action_name] = 0
		if not InputHarness.is_down(action_name):
			stepper.release(action_name)
			continue
		var count := InputHarness.get_retrigger_count(action_name)
		if count > _counts.get(action_name, 0):
			stepper.repeat(action_name)
		_counts[action_name] = count
