extends Node
## Drives a dial through a [HoldLock], which decides the turn once and keeps it while held.

const DIRECTIONS: Dictionary[StringName, Vector2] = {
	&"dial_up": Vector2.UP, &"dial_right": Vector2.RIGHT,
	&"dial_down": Vector2.DOWN, &"dial_left": Vector2.LEFT,
}

@export var stepper: RadialStepper
@export var hold_lock: HoldLock


func _ready() -> void:
	hold_lock.resolver = func(action: StringName, _vector: Vector2) -> int:
		return stepper.get_turn_toward(DIRECTIONS[action])
	hold_lock.triggered.connect(_on_triggered)


func _on_triggered(event: HarnessEvent, turn: int) -> void:
	match event.phase:
		HarnessEvent.Phase.DOWN:
			stepper.press(turn, event.action)
		HarnessEvent.Phase.RETRIGGER:
			stepper.repeat(event.action)
		HarnessEvent.Phase.UP:
			stepper.release(event.action)
