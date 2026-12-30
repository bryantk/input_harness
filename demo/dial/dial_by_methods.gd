extends Node
## Drives a dial by asking the harness for its state on every physics tick.

const DIRECTIONS: Dictionary[StringName, Vector2] = {
	&"dial_up": Vector2.UP, &"dial_right": Vector2.RIGHT,
	&"dial_down": Vector2.DOWN, &"dial_left": Vector2.LEFT,
}

@export var stepper: RadialStepper

var _repeat := HoldRepeat.new()


func _physics_process(delta: float) -> void:
	for action_name in DIRECTIONS:
		# consume() also catches a tap that was released before this tick.
		if InputHarness.consume(action_name):
			stepper.press(stepper.get_turn_toward(DIRECTIONS[action_name]), action_name)
			_repeat.press(action_name)
		if not InputHarness.is_down(action_name):
			stepper.release(action_name)
			_repeat.release(action_name)
	if _repeat.tick(delta) > 0:
		stepper.repeat(_repeat.action)
