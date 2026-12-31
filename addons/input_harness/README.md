# Input Harness

Turns raw Godot input into named action events that look the same whatever device they came from. Godot 4.8, GDScript only.

## Install

1. Copy `addons/input_harness/` into your project.
2. Turn on **Input Harness** in Project Settings > Plugins. This adds the `InputHarness` autoload.
3. Copy `default_config.tres` into your own folders, such as `res://input/harness_config.tres`, and edit it in the inspector.
4. Set **Project Settings > Input Harness > Config Path** to your copy. With no path set, the default config is used.

## Listen

The component chooses when it hears about input.

```gdscript
func _ready() -> void:
	InputHarness.action(&"pause").triggered.connect(_on_pause)  # As soon as it happens
	InputHarness.action(&"fire").on_physics(_on_fire)           # Next physics tick
	InputHarness.action(&"zoom").on_process(_on_zoom)           # Next rendered frame

func _on_fire(event: HarnessEvent) -> void:
	match event.phase:
		HarnessEvent.Phase.DOWN: start_charge()
		HarnessEvent.Phase.UP: release_charge(event.held_time)
```

The harness does all its work in `_process`, in real time. `on_physics` only holds an event until the next physics tick. Held time and look ignore `Engine.time_scale`, so a component that should slow down applies the time scale itself.

Or read state in either tick: `is_down()`, `get_strength()`, `get_axis()`, `get_vector()`, `get_look()` and `consume()`.

## Repeat while held

The harness only reports down and up. A component that wants repeats adds its own `HoldRepeat`, with its own timing:

```gdscript
var _repeat := HoldRepeat.new(0.4, 0.1)  # First repeat after 0.4 s, then every 0.1 s

func _on_direction(event: HarnessEvent) -> void:
	_repeat.feed(event)
	if event.phase == HarnessEvent.Phase.DOWN:
		move_cursor(event.action)

func _physics_process(delta: float) -> void:
	for i in _repeat.tick(delta):
		move_cursor(_repeat.action)
```

The newest press repeats. Repeats run on the component's own delta, so they stop when it is paused and slow down with `Engine.time_scale`.

## Lock while held

A `HoldLock` node locks what a held input means. List the harness `actions` it follows and give it a `resolver`. The resolver is asked once, when the input is pressed. Its answer stays locked until release and is forwarded with every event.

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

`stepper` is a `RadialStepper`. See [Turn a dial](#turn-a-dial).

- Each action on each source is its own hold. `get_output()` returns the newest one that matches.
- A held stick or key pair that clearly changes direction is worked out again. See `change_angle` and `change_delay`.
- With `lock_on_press` off, the output stays live while held until you call `lock()`. Use this when the camera also orbits: call `lock()` when it cuts.
- Set `focus` to an `InputFocus` to follow input only while that has focus.
- While this node is paused, new presses are not forwarded. Releases always are.
- For movement, give the harness action a low `press_threshold`, such as 0.05, so a gentle tilt counts as held.

## Turn a dial

These turn up, down, left and right into the turning of a dial. They also work without the harness.

- `RadialStepper`: the node to add. Call `press`, `repeat` and `release`, and read `angle`.
- `StepGate`: keeps the newest press while something is mid-step. Use it for anything that moves in steps, such as grid movement.
- `RadialSelector`: the turning rules on their own.
- `ViewBasis`: turns a camera's view into directions on the ground.

To drive a dial from harness events:

```gdscript
var _repeat := HoldRepeat.new()

func _on_right(event: HarnessEvent) -> void:
	_repeat.feed(event)
	match event.phase:
		HarnessEvent.Phase.DOWN:
			stepper.press(stepper.get_turn_toward(Vector2.RIGHT), event.action)
		HarnessEvent.Phase.UP:
			stepper.release(event.action)

func _physics_process(delta: float) -> void:
	if _repeat.tick(delta) > 0:
		stepper.repeat(_repeat.action)
```

## Focus

When one menu or character should have the input to itself, add an `InputFocus` node as its child, list its `contexts`, and listen and read through that node instead of `InputHarness`:

```gdscript
@onready var focus: InputFocus = $InputFocus

func _ready() -> void:
	focus.action(&"jump").on_physics(_on_jump)
	focus.grab()

func _physics_process(_delta: float) -> void:
	velocity = speed * focus.get_vector(&"move")  # Zero without focus
```

- `grab()` takes the focus. `release()`, or leaving the scene tree, gives it back to whoever had it before.
- Losing focus ends held actions with a cancelled up. The press that moves focus never counts for the next holder.
- When focus comes back, held movement (axis and vector actions) carries on with a new down. Buttons need a fresh press.
- Remove these contexts from the config's `starting_contexts`. What stays there is always on, for things like pause or a debug key; listen for those on `InputHarness`.
- Menus made of Godot controls can leave `contexts` empty, because Godot moves between the buttons itself. Call `grab_focus()` on a button when `gained` is emitted.

- `gained` and `lost` always alternate, so they work as enter and exit. In between, `has_focus()` is true.

To give several nodes the input together, add a `FocusGroup`, list their `InputFocus` nodes as its `members`, and call `grab()` on the group. Every member hears every event and can `consume()` each press for itself. Assign a new `members` array to change who shares it, even while the group has focus.

There is one focus for the whole game, not one per player.

## Sources

Every event has a `source`, such as `&"keyboard_1"`, `&"mouse_1"` or `&"gamepad_5"`. Each source holds an action separately, with its own down and up. State calls take an optional source: `InputHarness.is_down(&"jump", &"gamepad_2")`.

Godot 4.8 reports every keyboard as one device and every mouse as one device, so they arrive as `keyboard_1` and `mouse_1`. Gamepads are told apart.

## Inject

```gdscript
InputHarness.inject(&"jump", true)                          # Press
InputHarness.inject(&"jump", false)                         # Release
InputHarness.inject(&"move", Vector2.RIGHT, &"injected_2")  # Any source name
```

## Record and replay

```gdscript
InputHarness.start_recording()              # Or pass a path
var path := InputHarness.stop_recording()   # Returns the file's path

InputHarness.start_replay()                 # The newest, or pass a path
await InputHarness.replay_finished          # Also after stop_replay()
```

`is_recording()` and `is_replaying()` say what is going on. With no path, files get a dated name in `user://input_recordings/`.

- Start the replay with the game in the state it was in when recording started. The simplest way is to call both at the same point, such as the start of a level.
- Movement that is already held when recording starts is included. A held button is not, until it is pressed again.
- The first line describes the recording: date (UTC), game and Godot version, operating system, scene, window size, physics tick rate, FPS limit, vsync, screen refresh rate and time scale. The last gives its length, average FPS and number of inputs.
- Each line between holds the physics tick, rendered frame and time in microseconds, counted from the start, then the raw input.
- A different tick rate or window size gives a warning when replaying.
- A file stops at 5 MB. That is about 63,000 mouse moves, or 17 minutes of constant movement at 60 fps. Keys and buttons alone last far longer. Old files are not deleted, but recording to a path that exists replaces that file.
- Input goes back in on the physics tick it was recorded on, at any frame rate, and passes through Godot as normal, so menus and text fields replay too. Live input is blocked until the end, or until `stop_replay()`.
- The game itself must repeat as well: seed random numbers, and keep gameplay in `_physics_process`. Use the same config, bindings, window size and physics tick rate.
- Not covered: `inject()` calls, trackpad gestures, separate native windows, and the real mouse still causing hover effects during a replay.

**Recordings contain everything typed, including passwords.** Do not record players unless they have agreed to it.

## Contexts, pausing and rebinding

- `set_context(&"menu", true)` switches a group of bindings on or off. All active contexts work together.
- Input is read as normal while the scene tree is paused. Godot still calls signal methods on paused nodes, so a component that should stop starts its method with `if not can_process(): return`.
- For a settings menu, call `start_rebind(context, binding)` with a binding from `get_bindings(context)`, wait for `rebind_captured`, then call `apply_rebind(result)` and `save_bindings()`.

Treat events as read-only: every listener gets the same object.
