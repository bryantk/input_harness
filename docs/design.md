# Input harness design

Dec 26, 2026

The harness is a Godot 4.8 addon that sits between Godot’s raw input and game components. Every source, from keyboard to scripted input, becomes the same event with the same timing rules, so components never need to know what the player is holding. Version 0.6.0 is built and tested in Godot 4.8.

## How input flows

1. **Receive.** Godot hands raw events to one autoload, `InputHarness`. Operating system key repeats are dropped, because their rate depends on the player’s system settings.
2. **Map.** The harness looks up which actions the key, button or axis is bound to in the active contexts, such as `gameplay` or `menu`.
3. **Record.** Each change becomes one event, with its time and frame numbers, in arrival order.
4. **Deliver.** Every listener gets the same events in the same order, at the moment that listener chose.

The harness does all of its work in `_process`, in real time, so input stays quick at any physics rate or game speed. It also reads input as normal while the game is paused. Physics ticks, slow motion and pausing are for components to handle. Godot still calls signal methods on paused nodes, so a component that should stop checks can\_process() first.

Touch buttons, AI, replays and tests enter at step 3 through `InputHarness.inject()`, so they get the same behaviour as hardware.

## How components listen

The component decides when it hears about input. The harness offers every option for every action and has no setting for it.

| The component chooses | It hears about input | Good for |
| --- | --- | --- |
| Signal: `triggered.connect(method)` | As soon as the event happens | Menus, sounds, anything not tied to a tick |
| Physics tick: `on_physics(method)` | At the start of the next physics tick | Movement, combat |
| Normal tick: `on_process(method)` | At the start of the next rendered frame | Cameras, visual effects |
| Reading state: `is_down()`, `get_vector()` | Whenever it asks, in either tick | Continuous movement and aiming |

One action can have listeners of every kind at once. They all see the same phases; only the moment of delivery differs. The frame numbers on an event say when it was triggered, so a component can tell if it was delivered later.

If several events happen between two ticks, a tick listener receives all of them in order. For physics listeners, the harness only holds each event until the next physics tick. It does no input work there.

### Repeats

The harness does not repeat a held input, because most listeners do not want it. A component that does creates its own `HoldRepeat` with its own delay and interval, passes it every event and asks it once per tick how many repeats fell due. It follows that component’s delta, so pausing and slow motion apply. After a stall, at most 0.25 s of repeats are caught up.

## Who hears input

A context decides which actions a key means. An `InputFocus` node decides who hears them. Each menu or character has one, and they form a single stack: the last to call `grab()` is the only one that hears anything, and its contexts are active on top of the always-on ones. When it releases or is freed, the one below takes over.

- **The receiver is fixed when the event happens**, even if a physics listener hears it later. An up always goes where its down went.
- **Losing focus cancels** every held action of the contexts involved. Always-on actions are not interrupted.
- **One press does one thing.** The press that moves focus is never seen by the next holder.
- **Movement carries over, buttons do not.** A held stick or movement key starts again with a new down. A held button is ignored until it is pressed again.

A `FocusGroup` is a focus that passes input on to several members, which can themselves be groups. All of them have focus while the group is on top.

Focus has two states, on and off, with `gained` and `lost` as the ways in and out. It is deliberately not a larger state machine: input moves in a single step, so there is never a moment when two receivers, or neither, have it. Opening animations and similar steps belong to the menu, which can call `grab()` when it is ready.

Components that listen to `InputHarness` directly are not affected by focus. Separate focus for each player is not supported.

## What each event carries

| Field | Meaning |
| --- | --- |
| `action` | Name of the action, such as `jump` |
| `phase` | `DOWN` or `UP` |
| `physics_frame`, `process_frame` | Frame on which the event was triggered |
| `down_frame` | Physics frame of the original press |
| `held_time` | Seconds since the press |
| `time_usec` | When the harness triggered the event; Godot 4.8 events carry no timestamp of their own |
| `strength` | 0 to 1; always 1 for keys and buttons |
| `source`, `device_id` | Which device it came from, such as keyboard\_1 or gamepad\_5, and Godot’s own ID for it |
| `vector` | Current value of an axis or vector action |
| `cancelled` | True when the up was forced by lost focus, a disconnected gamepad or a context change |

### Every event is keyed to its source

Each device holds an action separately. Two gamepads pressing `jump` are two holds. For each source, a listener always sees one down, then exactly one up.

The harness has no idea of players. A separate component can map sources to players for local multiplayer. State calls take an optional source, such as `is_down(&"jump", &"gamepad_2")`.

Godot 4.8 tells gamepads apart, but reports all keyboards as one device and all mice as one device. They arrive as `keyboard_1` and `mouse_1`. Godot has [reserved device numbers](https://raw.githubusercontent.com/godotengine/godot/4.8-stable/core/input/input_event.h) for several keyboards in future, and the harness already reads them as `keyboard_2` and up.

## Settings per action

Each action is a named resource with its own settings, editable in the inspector.

| Setting | What it does | Proposed default |
| --- | --- | --- |
| `press_threshold` | Analog strength that counts as down | 0.5 |
| `release_threshold` | Analog strength that counts as up; the gap stops flicker | 0.4 |
| `cooldown` | Minimum time between accepted presses | 0 s |
| `buffer_time` | How long a press stays available to be consumed, for example a jump just before landing | 0 s |
| `ignore_ui` | Fire even when a UI control used the input | Off |

If an action has several bindings on one source, it goes down with the first one pressed and up with the last one released.

## The resource file

The `InputHarness` autoload holds no mappings of its own. It reads everything from one Godot resource file, `HarnessConfig`, which is edited in the inspector.

| In the file | What it holds |
| --- | --- |
| `actions` | Every action, its kind (button, axis or vector) and its settings |
| `contexts` | Named groups such as `gameplay` and `menu`, each with its bindings |
| `starting_contexts` | Which contexts are active at launch |
| `scheme` | Keyboard and mouse, gamepad, or both |

### Loading

1. The autoload reads the file’s path from a project setting, `input_harness/config_path`.
2. It loads the file and checks it for duplicate names, unknown actions and invalid values. Each problem is reported with the name of the action or binding.
3. It builds fast lookup tables, so the file is not searched during play.
4. It applies the player’s saved rebindings on top.

A game can switch files while running with `InputHarness.load_config(config)`. Held actions get a cancelled up first, so nothing sticks.

### Where files live

- **The config** sits in the game’s own folders, such as `res://input/harness_config.tres`. Updating the addon never overwrites it, and it can be copied to another project.
- **A default config** ships with the addon and is used when no path is set.
- **Player rebindings** are saved as JSON in `user://`. The config is never changed during play. JSON is used because a Godot resource file can carry scripts, which is unsafe in a file players can edit or share.

If the path is set but the file is missing or broken, the harness reports an error and uses the default config.

## Recording and replay

With `record_input` on in the config, every raw input is written to a text file with its physics tick, rendered frame and time, up to 5 MB. `play_recording()` puts the same input back in place of live input.

- **Raw input is recorded, not actions,** so Godot controls replay too, and a recording still works after the actions change.
- **Replay follows physics ticks.** Input enters at the end of the tick it was recorded on, which is when live input for the next tick arrives. Held time, cooldown and buffering use the recorded times.
- **Recording stops at the limit** instead of dropping the oldest input, because a replay needs the beginning.

## Devices and mapping

The game picks a control scheme at startup: keyboard and mouse, gamepad, or both. The harness ignores devices outside the scheme.

### Three kinds of action

| Kind | Example | How a component uses it |
| --- | --- | --- |
| Button | `jump`, `fire` | Events with a phase, or current state |
| Axis | `throttle`, `zoom` | A value from -1 to 1 |
| Vector | `move`, `look` | A 2D value |

An axis or vector can also emit down and up when it crosses its press and release thresholds. That lets a stick step through a menu like an arrow key.

### How each input is handled

| Input | Handling |
| --- | --- |
| Keys | Bound by physical position, so WASD stays in the same place on every layout. Rebinding screens show the letter on the player’s own keyboard. |
| Modifier combinations | `Ctrl+S` wins over `S` when both are bound. A plain `W` still works while Shift is held. |
| Mouse buttons | Same as keys. |
| Mouse wheel | Each notch is a complete tap: one down and one up. It cannot be held. |
| Mouse movement | Summed separately for each physics tick and each normal tick, using Godot’s unscaled `screen_relative`, so sensitivity does not change with resolution. |
| Gamepad buttons | Bound by position, so the bottom button is Cross on PlayStation, A on Xbox and B on Nintendo. |
| Triggers | An axis from 0 to 1 that can also act as a button through the thresholds. |
| Sticks | Circular dead zone, then rescaled so movement starts smoothly from 0. |

### Making mouse and stick look match

A mouse reports distance moved, while a stick reports how far it is tilted. The harness converts both to degrees turned, so a camera adds the result and needs no device checks:

- **Mouse:** pixels moved × degrees per pixel.
- **Stick:** tilt after the response curve × degrees per second × elapsed time.

A camera that reads this in the normal tick stays smooth when the frame rate is above the physics rate.

### Settings per binding

These belong to one binding, because a stick and a mouse on the same action need different values.

| Setting | Applies to | Proposed default |
| --- | --- | --- |
| `dead_zone` | Sticks, triggers | 0.2 sticks, 0.05 triggers |
| `response_curve` | Sticks, triggers | Linear |
| `sensitivity` | Mouse look | 0.1 degrees per pixel |
| `turn_speed` | Stick look | 180 degrees per second |
| `invert_x`, `invert_y` | Any axis or vector | Off |

### Example map

| Action | Keyboard and mouse | Gamepad |
| --- | --- | --- |
| `move` | W, A, S, D | Left stick |
| `look` | Mouse movement | Right stick |
| `jump` | Space | Bottom face button |
| `fire` | Left mouse button | Right trigger |
| `next_item` | Wheel down | Right shoulder |
| `pause` | Escape | Start |

### When the scheme is both

- **Buttons:** the keyboard, the mouse and each gamepad hold the action separately.
- **Movement:** the stronger input wins, so holding W and the stick does not double the speed.
- **Look:** mouse and stick turns add together.

### Rebinding

The game asks the harness to listen for one action, and the next input from the current scheme becomes its binding. Escape cancels. If another action in the same context already uses that input, the harness reports the conflict and the game chooses to swap, replace or cancel. Player changes are saved separately from the defaults, so a reset is always possible.

### Out of scope: hotswapping

The harness does not detect which device the player last touched, change schemes by itself or swap button prompts. A gamepad connected mid-game appears as one more source. If the active gamepad disconnects, held actions still get a cancelled up so nothing sticks.

## Using it from a component

```gdscript
func _ready() -> void:
    InputHarness.action(&"fire").on_physics(_on_fire)
    InputHarness.action(&"pause").triggered.connect(_on_pause)

func _on_fire(event: HarnessEvent) -> void:
    match event.phase:
        HarnessEvent.Phase.DOWN: start_charge(event.physics_frame)
        HarnessEvent.Phase.UP: release_charge(event.held_time)

func _on_pause(event: HarnessEvent) -> void:
    if event.phase == HarnessEvent.Phase.DOWN:
        toggle_pause()

func _physics_process(_delta: float) -> void:
    var move := InputHarness.get_vector(&"move")
    if is_on_floor() and InputHarness.consume(&"jump"):
        jump()
```

Continuous values such as sticks and mouse motion are read as state, in whichever tick the component uses. They do not send an event for every small change.

## What it guarantees

Each guarantee gets an automated test that feeds the same scenario through every source type and compares the results.

- **Same behaviour.** The same input timeline gives the same events from every source.
- **No lost taps.** Fast press and release pairs arrive in order, even when both happen between two ticks.
- **No stuck inputs.** Losing focus or a device always produces an up.
- **Frame rate independence.** `HoldRepeat` follows elapsed time, so 30 fps and 240 fps repeat at the same rate.
- **Known cost.** With 64 actions on 4 gamepads, a rendered frame averaged 0.001 ms however many were held, measured with `tests/benchmark.tscn`.

The harness cannot remove delay from the hardware, the operating system or Godot itself. It guarantees what happens after Godot hands the event over.

## Status

- **Built:** events, sources, the config resource, contexts, focus, recording and replay, all delivery choices, `HoldRepeat`, buffering, cooldown, injection, and rebinding with saving.
- **Included:** a demo scene that lists live events, automated tests and a benchmark.
- **Not yet done:** trying it with physical gamepads and on Windows and macOS.

Double tap, multi-button chords and combo sequences are left out of the first version. They can be added later on top of the same events.

Remapping a direction, such as turning a dial or adjusting to a camera change, is not the job of the harness. A separate component does that.

## Working assumptions

- It is written in typed GDScript, so it imports without a C# or native build.
- Local multiplayer is handled by a separate component, using the source on each event.

## Sources

Godot behaviour was checked in the 4.8 stable source: [Input](https://raw.githubusercontent.com/godotengine/godot/4.8-stable/doc/classes/Input.xml), [InputEventKey](https://raw.githubusercontent.com/godotengine/godot/4.8-stable/doc/classes/InputEventKey.xml), [Node](https://raw.githubusercontent.com/godotengine/godot/4.8-stable/doc/classes/Node.xml) and the [main loop](https://raw.githubusercontent.com/godotengine/godot/4.8-stable/main/main.cpp).
