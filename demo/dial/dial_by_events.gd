extends Node
## Drives a dial from harness events. The harness holds each event until the physics tick.

const DIRECTIONS: Dictionary[StringName, Vector2] = {
	&"dial_up": Vector2.UP, &"dial_right": Vector2.RIGHT,
	&"dial_down": Vector2.DOWN, &"dial_left": Vector2.LEFT,
}

@export var stepper: RadialStepper

var _repeat := HoldRepeat.new()


func _ready() -> void:
	for action_name in DIRECTIONS:
		InputHarness.action(action_name).on_physics(_on_direction)


func _on_direction(event: HarnessEvent) -> void:
	_repeat.feed(event)
	match event.phase:
		HarnessEvent.Phase.DOWN:
			stepper.press(stepper.get_turn_toward(DIRECTIONS[event.action]), event.action)
		HarnessEvent.Phase.UP:
			stepper.release(event.action)


func _physics_process(delta: float) -> void:
	if _repeat.tick(delta) > 0:
		stepper.repeat(_repeat.action)
