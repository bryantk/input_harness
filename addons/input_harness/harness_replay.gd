class_name HarnessReplay
extends Node
## Plays a [HarnessRecording] back in place of live input. Made by
## [method InputHarness.play_recording].
##
## Each input goes through Godot again on the physics tick it was recorded on, so
## controls and other nodes see it too. This node sits last in the tree, where it
## stops live input before any other node gets it.

## True while a recorded event is passing through Godot.
var sending := false
var finished := false

var _entries: Array[Array] = []
var _next := 0
var _start_tick := Engine.get_physics_frames()
## Recorded time of the last entry, and the tick it belongs to.
var _time_usec := 0
var _time_tick := 0
## The release event of everything held, by input.
var _held := {}


func _init(entries: Array[Array]) -> void:
	_entries = entries
	process_mode = Node.PROCESS_MODE_ALWAYS


func _input(_event: InputEvent) -> void:
	if not sending:
		get_viewport().set_input_as_handled()


## Must be last in the tree to get events first.
func stay_last() -> void:
	if get_index() != get_parent().get_child_count() - 1:
		get_parent().move_child(self, -1)


## Recorded time. It follows physics ticks, and never passes the next entry.
func now_usec() -> int:
	var ticks := Engine.get_physics_frames() - _start_tick - _time_tick
	var now := _time_usec + int(ticks * 1e6 / Engine.physics_ticks_per_second)
	return mini(now, int(_entries[_next][2])) if _next < _entries.size() else now


## The next entry that is due, or an empty array.
func take() -> Array:
	if _next >= _entries.size():
		finished = true
		return []
	var entry := _entries[_next]
	if entry[0] > Engine.get_physics_frames() - _start_tick:
		return []
	_next += 1
	_time_tick = int(entry[0])
	_time_usec = int(entry[2])
	return entry.slice(3)


func send(event: InputEvent) -> void:
	_track(event)
	sending = true
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	sending = false


func release_all() -> void:
	for event: InputEvent in _held.values():
		send(event)


func is_key_held(code: int, physical: bool) -> bool:
	return _held.values().any(func(event: InputEvent) -> bool:
		return event is InputEventKey and (event.physical_keycode if physical else event.keycode) == code)


func is_button_held(device: int, button: int) -> bool:
	return _held.has(["button", device, button])


func _track(event: InputEvent) -> void:
	var id := []
	if event is InputEventKey:
		id = ["key", event.device, event.physical_keycode, event.keycode]
	elif event is InputEventMouseButton:
		id = ["click", event.device, event.button_index]
	elif event is InputEventJoypadButton:
		id = ["button", event.device, event.button_index]
	elif event is InputEventScreenTouch:
		id = ["touch", event.device, event.index]
	elif event is InputEventJoypadMotion:
		id = ["axis", event.device, event.axis]
	else:
		return
	var release := event.duplicate()
	var held: bool
	if event is InputEventJoypadMotion:
		held = event.axis_value != 0.0
		release.axis_value = 0.0
	else:
		held = event.is_pressed()
		release.pressed = false
	if held:
		_held[id] = release
	else:
		_held.erase(id)
