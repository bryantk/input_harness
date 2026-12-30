# Hold Lock

Locks what a held input means. Godot 4.8, GDScript only. Needs the `input_harness` addon; there is no plugin to enable.

Add a `HoldLock` node, list the harness `actions` it follows, and give it a `resolver`. The resolver is asked once, when the input is pressed. Its answer stays locked until release and is forwarded with every event.

```gdscript
# A dial: lock the way it turns.
hold_lock.resolver = func(action: StringName, _vector: Vector2) -> int:
	return stepper.get_turn_toward(DIRECTIONS[action])
hold_lock.triggered.connect(func(event: HarnessEvent, turn: int) -> void: ...)

# Movement: lock the camera's view, so a camera cut does not bend the path.
hold_lock.resolver = func(_action: StringName, _vector: Vector2) -> Basis:
	return ViewBasis.from_camera(get_viewport().get_camera_3d())

func _physics_process(_delta: float) -> void:
	var input := InputHarness.get_vector(&"move")
	var view: Basis = hold_lock.get_output(&"move", &"", Basis.IDENTITY)
	var direction := view * Vector3(input.x, 0.0, input.y)
```

- Each action on each source is its own hold. `get_output()` returns the newest one that matches.
- A held stick or key pair that clearly changes direction is worked out again. See `change_angle` and `change_delay`.
- With `lock_on_press` off, the output stays live while held until you call `lock()`. Use this when the camera also orbits: call `lock()` when it cuts.
- Set `focus` to an `InputFocus` to follow input only while that has focus.
- While this node is paused, new presses are not forwarded. Releases always are.
- For movement, give the harness action a low `press_threshold`, such as 0.05, so a gentle tilt counts as held.
