extends Node
## Receives Godot's raw input, maps it to named actions and hands components
## consistent events, whatever device the input came from. Runs as the autoload
## [code]InputHarness[/code] and reads everything from a [HarnessConfig].
##
## Every event and state is keyed to its source, such as [code]&"keyboard_1"[/code].
## Two gamepads pressing the same action are two separate holds.
##
## The harness works in [code]_process[/code], in real time, and keeps working while the
## tree is paused. Components decide how to handle physics ticks, pausing and
## [member Engine.time_scale].

## The player pressed something after [method start_rebind].
## Pass [param result] to [method apply_rebind], or ignore it. Null means cancelled.
signal rebind_captured(result: HarnessRebind)
## The recording ran out, or [method stop_replay] was called. Live input works again.
signal replay_finished

const CONFIG_SETTING := "input_harness/config_path"
const DEFAULT_CONFIG := "res://addons/input_harness/default_config.tres"
const DEFAULT_SAVE_PATH := "user://input_bindings.json"
## After a stall, at most this much time is caught up.
const MAX_STEP := 0.25
const PHYSICS := 0
const PROCESS := 1

var config: HarnessConfig

var _actions: Dictionary[StringName, HarnessAction] = {}
var _listeners: Dictionary[StringName, HarnessListener] = {}
var _states: Dictionary[StringName, Dictionary] = {}
var _look_states: Array[State] = []
var _sources: Dictionary[StringName, Source] = {}
var _device_sources: Dictionary[int, Source] = {}
## Latest raw value of every gamepad axis, per source.
var _axes: Dictionary[StringName, PackedFloat32Array] = {}

var _scheme := HarnessConfig.Scheme.BOTH
var _contexts: Dictionary[StringName, Array] = {}
var _active_contexts: Array[StringName] = []
var _by_physical: Dictionary[int, Array] = {}
var _by_keycode: Dictionary[int, Array] = {}
var _by_mouse: Dictionary[int, Array] = {}
var _by_joy_button: Dictionary[int, Array] = {}
var _by_joy_axis: Dictionary[int, Array] = {}
var _by_stick: Array[Array] = [[], []]
var _by_motion: Array = []

## Real seconds since the harness started, minus long stalls.
var _seconds := 0.0
var _last_usec := 0
var _lane_seconds: PackedFloat64Array = [0.0, 0.0]
var _last_process_usec := 0
var _last_process_frame := -1

## Every InputFocus that wants input, newest last. Only the last one hears anything.
## Typed as Node, because naming InputFocus here makes a load cycle that fails while the plugin
## is first being enabled, before the autoload exists.
var _focus_stack: Array[Node] = []
## Focus moved since the current raw event arrived, so that event must not press anything else.
var _focus_moved := false

## Pairs of an event and the focus listeners it belongs to.
var _outbox: Array[Array] = []
var _dispatching := false
var _lanes: Array[Array] = [[], []]
var _rebinding: HarnessBinding
var _rebind_context: StringName

## Null unless recording or replaying. Never both.
var _recording: HarnessRecording
var _replay: HarnessReplay

## Replaced by tests to control time.
var _clock: Callable = Time.get_ticks_usec


class Source:
	var name: StringName
	var kind: HarnessEvent.SourceKind
	var index: int
	var device: int


## One action on one source.
class State:
	var action: HarnessAction
	var source: Source
	## Current value per HarnessBinding, plus one entry for injected input.
	var inputs := {}
	var value := Vector2.ZERO
	var strength := 0.0
	var down := false
	## Pressed, but not accepted. Ignored until released.
	var rejected := false
	## Listeners of everyone who had focus at the press. The UP goes there too.
	var receivers: Array[Dictionary] = []
	var started := 0.0
	var last_press := -INF
	var down_frame := 0
	var consumable := false
	## Who has used this press already.
	var consumers := {}
	var press_physics := -1
	var press_process := -1
	var look_pending: PackedVector2Array = [Vector2.ZERO, Vector2.ZERO]
	var look_ready: PackedVector2Array = [Vector2.ZERO, Vector2.ZERO]


# --- Listening -------------------------------------------------------------

## Returns the listener for an action. It stays valid when the config changes.
func action(action_name: StringName) -> HarnessListener:
	return _listener_in(_listeners, action_name)


func _listener_in(listeners: Dictionary[StringName, HarnessListener], action_name: StringName) -> HarnessListener:
	if not _actions.has(action_name):
		push_error("InputHarness: unknown action '%s'." % action_name)
	var listener: HarnessListener = listeners.get(action_name)
	if listener == null:
		listener = HarnessListener.new(action_name)
		listeners[action_name] = listener
	return listener


# --- Reading state ---------------------------------------------------------
# With no source, these look at every source together.

func is_down(action_name: StringName, source: StringName = &"") -> bool:
	for state: State in _find(action_name, source):
		if state.down:
			return true
	return false


## 0 to 1.
func get_strength(action_name: StringName, source: StringName = &"") -> float:
	return minf(get_vector(action_name, source).length(), 1.0)


## -1 to 1.
func get_axis(action_name: StringName, source: StringName = &"") -> float:
	return get_vector(action_name, source).x


## Length is at most 1. With several sources, the strongest wins.
func get_vector(action_name: StringName, source: StringName = &"") -> Vector2:
	var best := Vector2.ZERO
	for state: State in _find(action_name, source):
		if state.value.length_squared() > best.length_squared():
			best = state.value
	return best


## Degrees to turn during the current tick, in real time. Mouse, stick and keys are added together.
func get_look(action_name: StringName, source: StringName = &"") -> Vector2:
	var lane := PHYSICS if Engine.is_in_physics_frame() else PROCESS
	var total := Vector2.ZERO
	for state: State in _find(action_name, source):
		var rate := Vector2.ZERO
		for key: Variant in state.inputs:
			if key is HarnessBinding:
				rate += state.inputs[key] * key.turn_speed
		total += state.look_ready[lane] + rate * _lane_seconds[lane]
	return total


## True once per press: during the tick that first sees it, or within the action's buffer_time.
func consume(action_name: StringName, source: StringName = &"") -> bool:
	return _consume(action_name, source, self)


func _consume(action_name: StringName, source: StringName, consumer: Node) -> bool:
	for state: State in _find(action_name, source):
		if not state.consumable or state.consumers.has(consumer):
			continue
		var fresh := state.press_physics == Engine.get_physics_frames() \
			if Engine.is_in_physics_frame() else state.press_process == Engine.get_process_frames()
		if fresh or _seconds - state.last_press <= state.action.buffer_time:
			state.consumers[consumer] = true
			return true
	return false


## Every source that has sent input so far.
func get_sources() -> Array[StringName]:
	return _sources.keys()


# --- Injecting -------------------------------------------------------------

## Sets an action from code: touch buttons, AI, replays, tests or the network.
## [param value] is a bool, a float or a [Vector2]. Send 0 or false to release.
## Any source name works, including a real one such as [code]&"gamepad_2"[/code].
func inject(action_name: StringName, value: Variant, source: StringName = &"injected_1") -> void:
	var state := _state(action_name, _named_source(source))
	if state == null:
		return
	_advance()
	var vector := Vector2.ZERO
	if value is Vector2:
		vector = value
	elif value is float or value is int or value is bool:
		vector.x = float(value)
	else:
		push_error("InputHarness: cannot inject a %s." % type_string(typeof(value)))
		return
	_set_input(state, &"injected", vector)
	_flush()


## Adds degrees of look, as a mouse would.
func inject_look(action_name: StringName, degrees: Vector2, source: StringName = &"injected_1") -> void:
	var state := _state(action_name, _named_source(source))
	if state != null:
		_add_look(state, degrees)


# --- Contexts, scheme and config -------------------------------------------

## Contexts switched on here stay on whichever [InputFocus] has focus.
func set_context(context_name: StringName, active: bool) -> void:
	if not _contexts.has(context_name):
		push_error("InputHarness: unknown context '%s'." % context_name)
		return
	if active == _active_contexts.has(context_name):
		return
	if active:
		_active_contexts.append(context_name)
	else:
		_active_contexts.erase(context_name)
	_advance()
	_rebuild()
	_flush()


func is_context_active(context_name: StringName) -> bool:
	return _live_contexts().has(context_name)


func _live_contexts() -> Array[StringName]:
	var result := _active_contexts.duplicate()
	for focus in _get_focused():
		for context_name in focus.contexts:
			if not result.has(context_name):
				result.append(context_name)
	return result


# --- Focus. Used through InputFocus ----------------------------------------

## Everyone who hears input now: the top of the stack, and its members if it is a group.
func _get_focused() -> Array[Node]:
	var result: Array[Node] = []
	if not _focus_stack.is_empty():
		_focus_stack[-1]._collect(result)
	return result


## Runs [param change], then hands input over if it changed who has focus.
func _change_focus(change: Callable) -> void:
	var before := _get_focused()
	change.call()
	var after := _get_focused()
	if before == after:
		return
	_advance()
	_focus_moved = true
	# Actions of always-on contexts are left alone, so a global key is not interrupted.
	var affected := {}
	for focus: Node in before + after:
		for context_name in focus.contexts:
			for binding: HarnessBinding in _contexts.get(context_name, []):
				affected[binding.action] = true
	var states: Array[State] = []
	for action_name: StringName in affected:
		states.append_array(_states.get(action_name, {}).values())
	for state in states:
		state.consumable = false
		if state.down:
			_end(state, true)
		if state.action.kind == HarnessAction.Kind.BUTTON:
			state.rejected = not state.inputs.is_empty()
	_rebuild()
	for state in states:
		_evaluate(state, false)
	_flush()
	# These may move focus again, so each one checks that it is still true.
	for focus: Variant in before:
		if is_instance_valid(focus) and focus._entered and not focus.has_focus():
			focus._entered = false
			focus.lost.emit()
	for focus: Variant in after:
		if is_instance_valid(focus) and not focus._entered and focus.has_focus():
			focus._entered = true
			focus.gained.emit()


func set_scheme(scheme: HarnessConfig.Scheme) -> void:
	_scheme = scheme
	_advance()
	_cancel_where(func(state: State) -> bool: return not _in_scheme(state.source.kind))
	_flush()


## Switches to another config. Held actions get a cancelled UP first.
## Returns false and changes nothing if the config has problems.
func load_config(new_config: HarnessConfig, bindings_path := DEFAULT_SAVE_PATH) -> bool:
	var problems := new_config.validate() if new_config != null \
		else PackedStringArray(["The config is missing or is not a HarnessConfig."])
	if not problems.is_empty():
		push_error("InputHarness: config not loaded.\n  " + "\n  ".join(problems))
		return false
	_advance()
	_cancel_where(func(_state: State) -> bool: return true)
	_flush()
	config = new_config
	_actions.clear()
	_states.clear()
	_look_states.clear()
	_rebinding = null
	for item in config.actions:
		_actions[item.name] = item
	_scheme = config.scheme
	_active_contexts = config.starting_contexts.duplicate()
	_copy_bindings()
	if not bindings_path.is_empty():
		load_bindings(bindings_path)
	_rebuild()
	_flush()
	return true


# --- Recording and replay --------------------------------------------------

## Writes all raw input to a file from now on, until [method stop_recording] or 5 MB.
## With no path, the file gets a dated name in [code]user://input_recordings[/code]. A file
## already at [param path] is replaced. This includes any text typed, such as passwords.
func start_recording(path := "") -> bool:
	if is_recording() or is_replaying():
		push_warning("InputHarness: cannot start recording while already recording or replaying.")
		return false
	var recording := HarnessRecording.new(_now())
	if not recording.open(path):
		return false
	_recording = recording
	_record_held_movement()
	return true


## Returns the path of the finished file, or an empty string if nothing was recorded.
func stop_recording() -> String:
	if _recording == null:
		return ""
	var recording := _recording
	_recording = null
	recording.stop(_now())
	return recording.path


## Also false once the file has reached its limit.
func is_recording() -> bool:
	return _recording != null and _recording.is_open()


## Plays a recording in place of live input, or the newest one in
## [code]user://input_recordings[/code] if no path is given. The game must be in the same
## state as when the recording started. Ends any recording or replay already running.
func start_replay(path := "") -> bool:
	stop_recording()
	stop_replay()
	if path.is_empty():
		path = HarnessRecording.latest()
	if path.is_empty():
		push_error("InputHarness: there is no recording to play.")
		return false
	var entries := HarnessRecording.read(path)
	if entries.is_empty():
		return false
	_advance()
	_let_go()
	_replay = HarnessReplay.new(entries)
	_restart_clock()
	# The root cannot take children while the main scene is still being added.
	get_tree().root.add_child.call_deferred(_replay)
	_play_due.call_deferred(_replay)
	return true


func is_replaying() -> bool:
	return _replay != null


func stop_replay() -> void:
	if _replay == null:
		return
	var replay := _replay
	if replay.is_inside_tree():
		replay.release_all()
	if _replay != replay:
		return  # A release made the game stop it already.
	_advance()
	_let_go()
	_replay = null
	_restart_clock()
	replay.set_process_input(false)
	replay.queue_free()
	replay_finished.emit()


## Runs after everything else in a tick, which is when live input for the next one arrives.
func _play_due(replay: HarnessReplay) -> void:
	while replay == _replay and replay.is_inside_tree():
		var values := replay.take()
		if values.is_empty():
			break
		match values[0]:
			HarnessRecording.END:
				pass
			HarnessRecording.FOCUS_LOST:
				_on_focus_lost()
			HarnessRecording.PAD_LOST:
				_on_pad_lost(int(values[1]))
			_:
				replay.send(HarnessRecording.decode(values))
	if replay == _replay and replay.finished:
		stop_replay()


## A player who is already moving sends nothing new, so the file starts with what they hold.
## Buttons are left out: pressing them again in the replay could click something.
func _record_held_movement() -> void:
	for source: Source in _sources.values():
		var axes: PackedFloat32Array = _axes.get(source.name, PackedFloat32Array())
		for axis in axes.size():
			if axes[axis] != 0.0:
				var event := InputEventJoypadMotion.new()
				event.device = source.device
				event.axis = axis as JoyAxis
				event.axis_value = axes[axis]
				_recording.add_event(event, _now())
	var held := {}
	for by_source: Dictionary in _states.values():
		for state: State in by_source.values():
			if state.action.kind == HarnessAction.Kind.BUTTON:
				continue
			for binding: Variant in state.inputs:
				if binding is HarnessBinding and (binding.event is InputEventKey or binding.event is InputEventJoypadButton):
					var event: InputEvent = binding.event.duplicate()
					event.device = state.source.device
					event.pressed = true
					held[HarnessRecording.encode(event)] = event
	for event: InputEvent in held.values():
		_recording.add_event(event, _now())


## Ends everything held by a device.
func _let_go() -> void:
	_axes.clear()
	_cancel_where(func(state: State) -> bool: return state.source.kind != HarnessEvent.SourceKind.INJECTED)
	_flush()


func _now() -> int:
	return _replay.now_usec() if _replay != null else _clock.call()


func _restart_clock() -> void:
	_last_usec = _now()
	_last_process_usec = _last_usec


func _is_key_held(code: int, physical: bool) -> bool:
	if _replay != null:
		return _replay.is_key_held(code, physical)
	return Input.is_physical_key_pressed(code as Key) if physical else Input.is_key_pressed(code as Key)


func _is_button_held(device: int, button: int) -> bool:
	if _replay != null:
		return _replay.is_button_held(device, button)
	return Input.is_joy_button_pressed(device, button as JoyButton)


# --- Rebinding -------------------------------------------------------------

## The live bindings of a context, for a settings menu. Change them through
## [method start_rebind] and [method apply_rebind].
func get_bindings(context_name: StringName) -> Array[HarnessBinding]:
	var result: Array[HarnessBinding] = []
	result.assign(_contexts.get(context_name, []))
	return result


## Waits for the next key, button or trigger from the same kind of device, then
## emits [signal rebind_captured]. Escape cancels.
func start_rebind(context_name: StringName, binding: HarnessBinding) -> void:
	if binding == null or binding.type != HarnessBinding.InputType.EVENT \
			or not _contexts.get(context_name, []).has(binding):
		push_error("InputHarness: that binding cannot be rebound.")
		return
	_rebinding = binding
	_rebind_context = context_name


func cancel_rebind() -> void:
	if _rebinding != null:
		_rebinding = null
		rebind_captured.emit(null)


## Applies a captured input. Conflicting bindings take the old input when
## [param swap] is true, and are left unbound otherwise.
func apply_rebind(result: HarnessRebind, swap := true) -> void:
	var old_event := result.binding.event
	_advance()
	for conflict in result.conflicts:
		conflict.event = old_event if swap else null
		_drop_input(conflict)
	result.binding.event = result.event
	_drop_input(result.binding)
	_rebuild()
	_flush()


func reset_bindings() -> void:
	_advance()
	_copy_bindings()
	_rebuild()
	_flush()


## Writes only the bindings that differ from the config.
func save_bindings(path := DEFAULT_SAVE_PATH) -> Error:
	var rows: Array[Dictionary] = []
	for context in config.contexts:
		var live: Array = _contexts[context.name]
		var ids := _binding_ids(context.bindings)
		for i in live.size():
			var before := HarnessBinding.event_key(context.bindings[i].event)
			if before != HarnessBinding.event_key(live[i].event):
				rows.append({"context": context.name, "binding": ids[i],
					"input": HarnessBinding.event_to_dict(live[i].event)})
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify({"version": 1, "bindings": rows}, "\t"))
	return OK


## Applies saved bindings on top of the current ones. Bad entries are skipped with a warning.
func load_bindings(path := DEFAULT_SAVE_PATH) -> void:
	if not FileAccess.file_exists(path):
		return
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary or not data.get("bindings") is Array:
		push_warning("InputHarness: '%s' is not a bindings file. Using defaults." % path)
		return
	_advance()
	for row: Variant in data["bindings"]:
		if not _apply_saved(row):
			push_warning("InputHarness: skipped a saved binding: %s" % [row])
	_rebuild()
	_flush()


# --- Engine callbacks ------------------------------------------------------

func _enter_tree() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = -1_000_000
	process_physics_priority = -1_000_000
	_last_usec = _now()
	_last_process_usec = _last_usec
	get_window().window_input.connect(_on_window_input)
	Input.joy_connection_changed.connect(_on_joy_connection_changed)
	if config == null:
		_load_first_config()


func _exit_tree() -> void:
	stop_recording()
	get_window().window_input.disconnect(_on_window_input)
	Input.joy_connection_changed.disconnect(_on_joy_connection_changed)


func _notification(what: int) -> void:
	# A replay keeps going while the player looks at another window.
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and _replay == null:
		if _recording != null:
			_recording.add([HarnessRecording.FOCUS_LOST], _now())
		_on_focus_lost()


func _on_focus_lost() -> void:
	_advance()
	_cancel_where(func(state: State) -> bool:
		match state.source.kind:
			HarnessEvent.SourceKind.INJECTED:
				return false
			HarnessEvent.SourceKind.GAMEPAD:
				return Input.ignore_joypad_on_unfocused_application
		return true)
	_flush()


## First look at every event, before any node or control can consume it. Releases
## are always seen here, so an action cannot stick.
func _on_window_input(event: InputEvent) -> void:
	if _replay != null and not _replay.sending:
		if _replay.is_inside_tree():
			_replay.stay_last()
		return
	if _recording != null:
		_recording.add_event(event, _now())
	_focus_moved = false
	_feed(event, true)


func _input(event: InputEvent) -> void:
	if _rebinding != null and (_replay == null or _replay.sending) and _capture(event):
		get_viewport().set_input_as_handled()


## Second look, only for events that no control used. New presses start here.
func _unhandled_input(event: InputEvent) -> void:
	if not _focus_moved and (_replay == null or _replay.sending):
		_feed(event, false)


## Only hands over what is waiting for physics listeners. No input work happens here.
func _physics_process(_delta: float) -> void:
	_lane_seconds[PHYSICS] = 1.0 / Engine.physics_ticks_per_second
	_run_lane(PHYSICS)
	if _replay != null:
		# Deferred twice, to come after what other nodes defer in this tick.
		(func() -> void: _play_due.call_deferred(_replay)).call_deferred()


func _process(_delta: float) -> void:
	_focus_moved = false
	var now: int = _now()
	_lane_seconds[PROCESS] = minf((now - _last_process_usec) / 1e6, MAX_STEP)
	_last_process_usec = now
	_last_process_frame = Engine.get_process_frames()
	_advance()
	_flush()
	_run_lane(PROCESS)
	if _recording != null:
		_recording.flush()


func _on_joy_connection_changed(device: int, connected: bool) -> void:
	if connected or _replay != null:
		return
	if _recording != null:
		_recording.add([HarnessRecording.PAD_LOST, device], _now())
	_on_pad_lost(device)


func _on_pad_lost(device: int) -> void:
	var source := _device_source(HarnessEvent.SourceKind.GAMEPAD, device, device + 1)
	_axes.erase(source.name)
	_advance()
	_cancel_where(func(state: State) -> bool: return state.source == source)
	_flush()


# --- Raw input to action values --------------------------------------------

func _feed(event: InputEvent, first_look: bool) -> void:
	var source := _event_source(event)
	if source == null or not _in_scheme(source.kind):
		return
	if first_look:
		_advance()
	if event is InputEventKey:
		if not event.echo:
			var bindings: Array = _by_physical.get(event.physical_keycode, [])
			if event.physical_keycode == KEY_NONE or bindings.is_empty():
				bindings = _by_keycode.get(event.keycode, [])
			_feed_button(event, bindings, source, first_look)
	elif event is InputEventMouseButton:
		_feed_button(event, _by_mouse.get(event.button_index, []), source, first_look)
	elif event is InputEventJoypadButton:
		_feed_button(event, _by_joy_button.get(event.button_index, []), source, first_look)
	elif event is InputEventJoypadMotion:
		_feed_axis(event, source, first_look)
	elif event is InputEventMouseMotion:
		for binding: HarnessBinding in _by_motion:
			var state := _state(binding.action, source)
			if state.action.ignore_ui == first_look:
				_add_look(state, binding.apply_invert(event.screen_relative) * binding.sensitivity)
	_flush()


func _feed_button(event: InputEvent, bindings: Array, source: Source, first_look: bool) -> void:
	if bindings.is_empty():
		return
	var is_wheel: bool = event is InputEventMouseButton \
		and event.button_index >= MOUSE_BUTTON_WHEEL_UP and event.button_index <= MOUSE_BUTTON_WHEEL_RIGHT
	var pressed := event.is_pressed()
	if is_wheel and not pressed:
		return
	var best := _best_modifiers(event, bindings) if pressed else 0
	for binding: HarnessBinding in bindings:
		var state := _state(binding.action, source)
		if not pressed:
			if state.inputs.has(binding):
				_set_input(state, binding, Vector2.ZERO)
			continue
		if state.action.ignore_ui != first_look or not _matches(event, binding, best):
			continue
		_set_input(state, binding, HarnessBinding.PART_VECTORS[binding.part])
		if is_wheel:
			_set_input(state, binding, Vector2.ZERO)


func _feed_axis(event: InputEventJoypadMotion, source: Source, first_look: bool) -> void:
	if event.axis < 0 or event.axis >= JOY_AXIS_MAX:
		return
	if not _axes.has(source.name):
		var axes := PackedFloat32Array()
		axes.resize(JOY_AXIS_MAX)
		_axes[source.name] = axes
	_axes[source.name][event.axis] = event.axis_value
	for binding: HarnessBinding in _by_joy_axis.get(event.axis, []):
		_set_analog(_state(binding.action, source), binding,
			_axis_value(binding, event.axis_value), first_look)
	if event.axis > JOY_AXIS_RIGHT_Y:
		return
	var side := 0 if event.axis <= JOY_AXIS_LEFT_Y else 1
	for binding: HarnessBinding in _by_stick[side]:
		_set_analog(_state(binding.action, source), binding,
			binding.shape_stick(_stick(source.name, side)), first_look)


func _axis_value(binding: HarnessBinding, raw: float) -> Vector2:
	var is_button := _actions[binding.action].kind == HarnessAction.Kind.BUTTON
	if binding.part != HarnessBinding.Part.WHOLE or is_button:
		raw = maxf(raw * (-1.0 if binding.event.axis_value < 0.0 else 1.0), 0.0)
	var value := HarnessBinding.PART_VECTORS[binding.part] * binding.shape_axis(absf(raw)) * signf(raw)
	return value if is_button else binding.apply_invert(value)


func _stick(source_name: StringName, side: int) -> Vector2:
	var axes := _axes[source_name]
	return Vector2(axes[side * 2], axes[side * 2 + 1])


## An input that is already in use keeps updating even if a control takes the event.
func _set_analog(state: State, binding: HarnessBinding, value: Vector2, first_look: bool) -> void:
	if not first_look or state.action.ignore_ui or state.inputs.has(binding):
		_set_input(state, binding, value)


## The modifier count of the most specific match, so Ctrl+S beats S.
func _best_modifiers(event: InputEvent, bindings: Array) -> int:
	var best := 0
	for binding: HarnessBinding in bindings:
		if _matches(event, binding, 0):
			best = maxi(best, _modifier_count(binding.event))
	return best


func _matches(event: InputEvent, binding: HarnessBinding, least_modifiers: int) -> bool:
	if not event is InputEventWithModifiers:
		return true
	var needed := HarnessBinding.modifiers_of(binding.event)
	if HarnessBinding.modifiers_of(event) & needed != needed:
		return false
	if event is InputEventKey and binding.event.location != KEY_LOCATION_UNSPECIFIED \
			and binding.event.location != event.location:
		return false
	return _modifier_count(binding.event) >= least_modifiers


func _modifier_count(event: InputEvent) -> int:
	if not event is InputEventWithModifiers:
		return 0
	var mask := HarnessBinding.modifiers_of(event)
	return (mask & 1) + (mask >> 1 & 1) + (mask >> 2 & 1) + (mask >> 3 & 1)


func _add_look(state: State, degrees: Vector2) -> void:
	state.look_pending[PHYSICS] += degrees
	state.look_pending[PROCESS] += degrees


# --- Action state ----------------------------------------------------------

func _set_input(state: State, key: Variant, value: Vector2) -> void:
	if value.is_zero_approx():
		if not state.inputs.erase(key):
			return
	elif state.inputs.get(key) == value:
		return
	else:
		state.inputs[key] = value
	_evaluate(state, false)


func _evaluate(state: State, cancelled: bool) -> void:
	var total := Vector2.ZERO
	if state.action.kind == HarnessAction.Kind.BUTTON:
		for key: Variant in state.inputs:
			total.x = maxf(total.x, state.inputs[key].length())
		total.x = minf(total.x, 1.0)
	else:
		for key: Variant in state.inputs:
			total += state.inputs[key]
		if state.action.kind == HarnessAction.Kind.AXIS:
			total = Vector2(clampf(total.x, -1.0, 1.0), 0.0)
		else:
			total = total.limit_length(1.0)
	state.value = total
	state.strength = total.length()
	var released := state.strength <= 0.0 or state.strength < state.action.release_threshold
	if state.down:
		if released:
			_end(state, cancelled)
	elif state.rejected:
		state.rejected = not released
	elif not released and state.strength >= state.action.press_threshold:
		_begin(state)


func _begin(state: State) -> void:
	var now := _seconds
	if now - state.last_press < state.action.cooldown:
		state.rejected = true
		return
	state.down = true
	state.receivers.assign(_get_focused().map(func(focus: Node) -> Dictionary: return focus._listeners))
	state.started = now
	state.last_press = now
	state.down_frame = Engine.get_physics_frames()
	state.consumable = true
	state.consumers.clear()
	# Counters move on before each physics tick and after each rendered frame.
	state.press_physics = Engine.get_physics_frames() + 1
	state.press_process = Engine.get_process_frames()
	if _last_process_frame == state.press_process:
		state.press_process += 1
	_queue(state, HarnessEvent.Phase.DOWN, false)


func _end(state: State, cancelled: bool) -> void:
	state.down = false
	if cancelled:
		state.consumable = false
	_queue(state, HarnessEvent.Phase.UP, cancelled)


## Moves the clock forward.
func _advance() -> void:
	var now: int = _now()
	_seconds += clampf((now - _last_usec) / 1e6, 0.0, MAX_STEP)
	_last_usec = now


func _cancel_where(test: Callable) -> void:
	for by_source: Dictionary in _states.values():
		for state: State in by_source.values():
			if test.call(state):
				state.inputs.clear()
				state.look_pending.fill(Vector2.ZERO)
				_evaluate(state, true)


func _drop_input(binding: HarnessBinding) -> void:
	for by_source: Dictionary in _states.values():
		for state: State in by_source.values():
			if state.inputs.erase(binding):
				_evaluate(state, true)


# --- Events ----------------------------------------------------------------

func _queue(state: State, phase: HarnessEvent.Phase, cancelled: bool) -> void:
	var event := HarnessEvent.new()
	event.action = state.action.name
	event.phase = phase
	event.source = state.source.name
	event.source_kind = state.source.kind
	event.source_index = state.source.index
	event.device_id = state.source.device
	event.physics_frame = Engine.get_physics_frames()
	event.process_frame = Engine.get_process_frames()
	event.down_frame = state.down_frame
	event.held_time = _seconds - state.started
	event.time_usec = _last_usec
	event.strength = 0.0 if phase == HarnessEvent.Phase.UP else state.strength
	event.vector = state.value
	event.cancelled = cancelled
	_outbox.append([event, state.receivers.duplicate()])


## Sends queued events. Listeners may call back into the harness: anything they
## cause joins the end of the queue, so everyone sees the same order.
func _flush() -> void:
	if _dispatching:
		return
	_dispatching = true
	while not _outbox.is_empty():
		var batch := _outbox
		_outbox = []
		for entry in batch:
			var event: HarnessEvent = entry[0]
			for listeners: Dictionary in [_listeners] + entry[1]:
				var listener: HarnessListener = listeners.get(event.action)
				if listener == null:
					continue
				if listener._physics.has_connections():
					_lanes[PHYSICS].append([event, listener])
				if listener._process.has_connections():
					_lanes[PROCESS].append([event, listener])
				listener.triggered.emit(event)
	_dispatching = false


func _run_lane(lane: int) -> void:
	for state in _look_states:
		state.look_ready[lane] = state.look_pending[lane]
		state.look_pending[lane] = Vector2.ZERO
	if _lanes[lane].is_empty():
		return
	var events := _lanes[lane]
	_lanes[lane] = []
	for entry: Array in events:
		var event: HarnessEvent = entry[0]
		var listener: HarnessListener = entry[1]
		if lane == PHYSICS:
			listener._physics.emit(event)
		else:
			listener._process.emit(event)


# --- Sources ---------------------------------------------------------------

func _event_source(event: InputEvent) -> Source:
	var device := event.device
	if event is InputEventKey:
		return _device_source(HarnessEvent.SourceKind.KEYBOARD, device,
			maxi(device - InputEvent.DEVICE_ID_KEYBOARD, 0) + 1)
	if event is InputEventMouse:
		if device == InputEvent.DEVICE_ID_EMULATION:
			return _device_source(HarnessEvent.SourceKind.TOUCH, device, 1)
		return _device_source(HarnessEvent.SourceKind.MOUSE, device,
			maxi(device - InputEvent.DEVICE_ID_MOUSE, 0) + 1)
	if event is InputEventJoypadButton or event is InputEventJoypadMotion:
		return _device_source(HarnessEvent.SourceKind.GAMEPAD, device, device + 1)
	return null


func _device_source(kind: HarnessEvent.SourceKind, device: int, index: int) -> Source:
	var key := kind * 100_000 + device
	var source: Source = _device_sources.get(key)
	if source == null:
		var prefix: String = HarnessEvent.SourceKind.keys()[kind].to_lower()
		source = _named_source(StringName("%s_%d" % [prefix, index]))
		source.device = device
		_device_sources[key] = source
	return source


func _named_source(source_name: StringName) -> Source:
	var source: Source = _sources.get(source_name)
	if source != null:
		return source
	source = Source.new()
	source.name = source_name
	source.kind = HarnessEvent.SourceKind.INJECTED
	source.index = 1
	source.device = -1
	var text := String(source_name)
	var split := text.rfind("_")
	if split > 0 and text.substr(split + 1).is_valid_int():
		source.index = text.substr(split + 1).to_int()
		var kind: int = HarnessEvent.SourceKind.keys().find(text.left(split).to_upper())
		if kind >= 0:
			source.kind = kind as HarnessEvent.SourceKind
			if source.kind == HarnessEvent.SourceKind.GAMEPAD:
				source.device = source.index - 1
	_sources[source_name] = source
	return source


func _in_scheme(kind: HarnessEvent.SourceKind) -> bool:
	match kind:
		HarnessEvent.SourceKind.INJECTED:
			return true
		HarnessEvent.SourceKind.GAMEPAD:
			return _scheme & HarnessConfig.Scheme.GAMEPAD != 0
	return _scheme & HarnessConfig.Scheme.KEYBOARD_MOUSE != 0


func _state(action_name: StringName, source: Source) -> State:
	var by_source: Dictionary = _states.get_or_add(action_name, {})
	var state: State = by_source.get(source.name)
	if state == null:
		var settings: HarnessAction = _actions.get(action_name)
		if settings == null:
			push_error("InputHarness: unknown action '%s'." % action_name)
			return null
		state = State.new()
		state.action = settings
		state.source = source
		by_source[source.name] = state
		if settings.kind == HarnessAction.Kind.VECTOR:
			_look_states.append(state)
	return state


func _find(action_name: StringName, source: StringName) -> Array:
	var by_source: Dictionary = _states.get(action_name, {})
	if source.is_empty():
		if by_source.is_empty() and not _actions.has(action_name):
			push_error("InputHarness: unknown action '%s'." % action_name)
		return by_source.values()
	return [by_source[source]] if by_source.has(source) else []


# --- Bindings --------------------------------------------------------------

func _load_first_config() -> void:
	var path: String = ProjectSettings.get_setting(CONFIG_SETTING, "")
	if not path.is_empty() and load_config(load(path) as HarnessConfig):
		return
	load_config(load(DEFAULT_CONFIG) as HarnessConfig)


func _copy_bindings() -> void:
	_contexts.clear()
	for context in config.contexts:
		var copies := []
		for binding in context.bindings:
			copies.append(binding.duplicate())
		_contexts[context.name] = copies


## Rebuilds the lookup tables and lets go of anything no longer bound.
func _rebuild() -> void:
	for table: Dictionary in [_by_physical, _by_keycode, _by_mouse, _by_joy_button, _by_joy_axis]:
		table.clear()
	_by_stick = [[], []]
	_by_motion = []
	var live := {}
	for context_name in _live_contexts():
		for binding: HarnessBinding in _contexts.get(context_name, []):
			live[binding] = true
			_index(binding)
	for by_source: Dictionary in _states.values():
		for state: State in by_source.values():
			var changed := false
			for key: Variant in state.inputs.keys():
				if key is HarnessBinding and not live.has(key):
					state.inputs.erase(key)
					changed = true
			if changed:
				_evaluate(state, true)
	_carry_over()


## Picks up inputs that were already held when their bindings became active. Movement
## carries on; a button stays up until it is pressed again.
func _carry_over() -> void:
	if _in_scheme(HarnessEvent.SourceKind.KEYBOARD):
		var keyboard := _device_source(HarnessEvent.SourceKind.KEYBOARD, InputEvent.DEVICE_ID_KEYBOARD, 1)
		for code in _by_physical:
			if _is_key_held(code, true):
				_carry_movement(_by_physical[code], keyboard)
		for code in _by_keycode:
			if _is_key_held(code, false):
				_carry_movement(_by_keycode[code], keyboard)
	for source: Source in _sources.values():
		if source.kind != HarnessEvent.SourceKind.GAMEPAD or not _in_scheme(source.kind):
			continue
		for button in _by_joy_button:
			if _is_button_held(source.device, button):
				_carry_movement(_by_joy_button[button], source)
		if not _axes.has(source.name):
			continue
		for side in 2:
			for binding: HarnessBinding in _by_stick[side]:
				_carry(binding, source, binding.shape_stick(_stick(source.name, side)))
		for axis in _by_joy_axis:
			for binding: HarnessBinding in _by_joy_axis[axis]:
				_carry(binding, source, _axis_value(binding, _axes[source.name][axis]))


## Keys and gamepad buttons send nothing while held, so only movement needs them.
func _carry_movement(bindings: Array, source: Source) -> void:
	for binding: HarnessBinding in bindings:
		var needs_modifier: bool = binding.event is InputEventWithModifiers \
			and binding.event.get_modifiers_mask() != 0
		if _actions[binding.action].kind != HarnessAction.Kind.BUTTON and not needs_modifier:
			_carry(binding, source, HarnessBinding.PART_VECTORS[binding.part])


func _carry(binding: HarnessBinding, source: Source, value: Vector2) -> void:
	var state := _state(binding.action, source)
	if state.inputs.has(binding) or value.is_zero_approx():
		return
	if state.action.kind == HarnessAction.Kind.BUTTON and not state.down:
		state.rejected = true
	_set_input(state, binding, value)


func _index(binding: HarnessBinding) -> void:
	match binding.type:
		HarnessBinding.InputType.LEFT_STICK:
			_by_stick[0].append(binding)
		HarnessBinding.InputType.RIGHT_STICK:
			_by_stick[1].append(binding)
		HarnessBinding.InputType.MOUSE_MOTION:
			_by_motion.append(binding)
		HarnessBinding.InputType.EVENT:
			var event := binding.event
			if event is InputEventKey:
				if event.physical_keycode != KEY_NONE:
					_by_physical.get_or_add(event.physical_keycode, []).append(binding)
				else:
					_by_keycode.get_or_add(event.keycode, []).append(binding)
			elif event is InputEventMouseButton:
				_by_mouse.get_or_add(event.button_index, []).append(binding)
			elif event is InputEventJoypadButton:
				_by_joy_button.get_or_add(event.button_index, []).append(binding)
			elif event is InputEventJoypadMotion:
				_by_joy_axis.get_or_add(event.axis, []).append(binding)


## Names each binding by what it does, so saves survive reordering the config.
func _binding_ids(bindings: Array[HarnessBinding]) -> PackedStringArray:
	var ids := PackedStringArray()
	var seen := {}
	for binding in bindings:
		var id := "%s/%s/%s" % [binding.action, HarnessBinding.Part.keys()[binding.part].to_lower(),
			HarnessBinding.Device.keys()[binding.get_device()].to_lower()]
		seen[id] = seen.get(id, 0) + 1
		ids.append("%s/%d" % [id, seen[id]])
	return ids


func _apply_saved(row: Variant) -> bool:
	if not row is Dictionary or not row.get("input") is Dictionary:
		return false
	for context in config.contexts:
		if context.name != StringName(str(row.get("context"))):
			continue
		var index := _binding_ids(context.bindings).find(str(row.get("binding")))
		if index < 0:
			return false
		var binding: HarnessBinding = _contexts[context.name][index]
		var event := HarnessBinding.event_from_dict(row["input"])
		if event == null and not row["input"].is_empty():
			return false
		_drop_input(binding)
		binding.event = event
		return true
	return false


func _capture(event: InputEvent) -> bool:
	if event is InputEventKey and event.keycode == KEY_ESCAPE and event.pressed:
		cancel_rebind()
		return true
	var captured: InputEvent
	if event is InputEventKey or event is InputEventMouseButton or event is InputEventJoypadButton:
		if event.is_pressed() and not event.is_echo():
			captured = event
	elif event is InputEventJoypadMotion and absf(event.axis_value) >= 0.6:
		captured = event
	if captured == null:
		return false
	var wants_gamepad := _rebinding.get_device() == HarnessBinding.Device.GAMEPAD
	if (captured is InputEventJoypadButton or captured is InputEventJoypadMotion) != wants_gamepad:
		return false
	var result := HarnessRebind.new()
	result.context = _rebind_context
	result.binding = _rebinding
	result.event = HarnessBinding.event_from_dict(HarnessBinding.event_to_dict(captured))
	var probe := HarnessBinding.new()
	probe.event = result.event
	for other: HarnessBinding in _contexts[_rebind_context]:
		if other != _rebinding and other.same_input(probe):
			result.conflicts.append(other)
	_rebinding = null
	rebind_captured.emit(result)
	return true
