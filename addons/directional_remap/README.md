# Directional Remap

Turns up, down, left and right into the turning of a dial. Godot 4.8, GDScript only. Copy `addons/directional_remap/` into your project; there is no plugin to enable, and it does not need the input harness.

- `RadialStepper`: the node to add. Call `press`, `repeat` and `release`, and read `angle`.
- `StepGate`: keeps the newest press while something is mid-step. Use it for anything that moves in steps, such as grid movement.
- `RadialSelector`: the turning rules on their own.
- `ViewBasis`: turns a camera's view into directions on the ground.

## Wire a dial to harness events

```gdscript
func _on_right(event: HarnessEvent) -> void:
	match event.phase:
		HarnessEvent.Phase.DOWN:
			stepper.press(stepper.get_turn_toward(Vector2.RIGHT), event.action)
		HarnessEvent.Phase.RETRIGGER:
			stepper.repeat(event.action)
		HarnessEvent.Phase.UP:
			stepper.release(event.action)
```

See `demo/dial/` in the lab project for this, for method calls, and for the `hold_lock` addon.
