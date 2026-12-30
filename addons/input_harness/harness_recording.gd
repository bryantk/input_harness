class_name HarnessRecording
extends RefCounted
## Writes raw input to a file and reads it back. Used by [code]InputHarness[/code].
##
## The file is text, with one JSON value per line. The first describes the recording and
## the game, and the last sums it up. Each line between is
## [code][tick, frame, usec, type, values...][/code], where the first three count from the
## start of the recording. Nothing in it can run code, so a file from a player is safe to load.

const FOLDER := "user://input_recordings"
const VERSION := 1
const MAX_BYTES := 5_000_000
## Kept free for the last line.
const RESERVED := 300
## Entries that are not input events.
const END := "end"
const FOCUS_LOST := "focus_lost"
const PAD_LOST := "pad_lost"

const _MODIFIERS: Array[StringName] = [&"shift_pressed", &"alt_pressed", &"ctrl_pressed", &"meta_pressed"]
## Values of each event type, in file order. Vectors take two places.
const _FIELDS := {
	"key": [&"device", &"pressed", &"echo", &"physical_keycode", &"keycode", &"key_label", &"unicode", &"location"],
	"click": [&"device", &"pressed", &"button_index", &"position", &"button_mask", &"double_click", &"canceled", &"factor"],
	"mouse": [&"device", &"position", &"relative", &"screen_relative", &"velocity", &"button_mask", &"pressure"],
	"button": [&"device", &"pressed", &"button_index", &"pressure"],
	"axis": [&"device", &"axis", &"axis_value"],
	"touch": [&"device", &"pressed", &"index", &"position", &"double_tap", &"canceled"],
	"drag": [&"device", &"index", &"position", &"relative", &"screen_relative", &"velocity", &"pressure"],
}

## Empty until [method open] succeeds.
var path := ""

var _file: FileAccess
var _bytes := 0
var _inputs := 0
var _start_tick := Engine.get_physics_frames()
var _start_frame := Engine.get_process_frames()
var _start_usec := 0


func _init(now_usec := 0) -> void:
	_start_usec = now_usec


## Adds an input event. Types that cannot be replayed are left out.
func add_event(event: InputEvent, now_usec: int) -> void:
	# Godot makes these from other events, and will do so again in a replay.
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	var values := encode(event)
	if not values.is_empty():
		add(values, now_usec)


func add(values: Array, now_usec: int) -> void:
	if _file == null:
		return
	var line := _line(values, now_usec)
	if _bytes + line.length() > MAX_BYTES - RESERVED:
		push_warning("InputHarness: recording stopped at its %d MB limit: %s" % [MAX_BYTES / 1_000_000, path])
		stop(now_usec)
		return
	_write(line)
	_inputs += 1


## Hands written lines to the operating system, so a crash does not lose them.
func flush() -> void:
	if _file != null:
		_file.flush()


func stop(now_usec: int) -> void:
	if _file != null:
		var seconds := (now_usec - _start_usec) / 1e6
		var frames := Engine.get_process_frames() - _start_frame
		_write(_line([END, {
			"seconds": snappedf(seconds, 0.001),
			"average_fps": snappedf(frames / seconds, 0.1) if seconds > 0.0 else 0.0,
			"inputs": _inputs,
		}], now_usec))
		_file.close()
		_file = null


## Starts a new file, replacing any at [param to]. With no path, it gets a dated name in
## [constant FOLDER].
func open(to := "") -> bool:
	if to.is_empty():
		to = "%s/%s_%03d.jsonl" % [FOLDER, Time.get_datetime_string_from_system().replace(":", "-"),
			int(Time.get_unix_time_from_system() * 1000.0) % 1000]
	DirAccess.make_dir_recursive_absolute(to.get_base_dir())
	_file = FileAccess.open(to, FileAccess.WRITE)
	if _file == null:
		push_error("InputHarness: cannot record to %s: %s." % [to, error_string(FileAccess.get_open_error())])
		return false
	path = to
	_write(JSON.stringify(_describe(), "", false) + "\n")
	return true


## What someone needs to know to replay the file, or to make sense of it later.
func _describe() -> Dictionary:
	var root := (Engine.get_main_loop() as SceneTree).root
	var scene := root.get_tree().current_scene
	return {
		"input_harness": VERSION,
		"date_utc": Time.get_datetime_string_from_system(true) + "Z",
		"game": ProjectSettings.get_setting("application/config/name", ""),
		"game_version": ProjectSettings.get_setting("application/config/version", ""),
		"debug_build": OS.is_debug_build(),
		"godot": Engine.get_version_info().string,
		"os": OS.get_name(),
		"scene": scene.scene_file_path if scene != null else "",
		"window": [root.size.x, root.size.y],
		"ticks_per_second": Engine.physics_ticks_per_second,
		"max_fps": Engine.max_fps,
		"vsync": DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED,
		"screen_hz": snappedf(DisplayServer.screen_get_refresh_rate(), 0.01),
		"time_scale": Engine.time_scale,
	}


func is_open() -> bool:
	return _file != null


func _line(values: Array, now_usec: int) -> String:
	return JSON.stringify([Engine.get_physics_frames() - _start_tick,
		Engine.get_process_frames() - _start_frame, now_usec - _start_usec] + values, "", true, true) + "\n"


func _write(line: String) -> void:
	_file.store_string(line)
	_bytes = _file.get_position()


# --- Reading ---------------------------------------------------------------

## The newest recording, or an empty string.
static func latest() -> String:
	if not DirAccess.dir_exists_absolute(FOLDER):
		return ""
	var newest := ""
	for file in DirAccess.get_files_at(FOLDER):
		if file.get_extension() == "jsonl" and file > newest:
			newest = file
	return "" if newest.is_empty() else FOLDER.path_join(newest)


## Returns the lines after the header, or an empty array if the file is unusable.
## A last line cut short by a crash is dropped.
static func read(from: String) -> Array[Array]:
	var none: Array[Array] = []
	var file := FileAccess.open(from, FileAccess.READ)
	if file == null:
		push_error("InputHarness: cannot open recording '%s'." % from)
		return none
	if file.get_length() > MAX_BYTES:
		push_error("InputHarness: '%s' is larger than any recording." % from)
		return none
	var header: Variant = _parse(file.get_line())
	if not header is Dictionary or header.get("input_harness") != float(VERSION):
		push_error("InputHarness: '%s' is not a version %d recording." % [from, VERSION])
		return none
	if header.get("ticks_per_second") != float(Engine.physics_ticks_per_second):
		push_warning("InputHarness: '%s' was made at %s physics ticks per second, so it will not replay exactly." \
			% [from, header.get("ticks_per_second")])
	var window := (Engine.get_main_loop() as SceneTree).root.size
	if header.has("window") and header.window != [float(window.x), float(window.y)]:
		push_warning("InputHarness: '%s' was made in a window of %s, not %s, so clicks may land elsewhere." \
			% [from, header.window, window])
	var entries: Array[Array] = []
	var line_number := 1
	while file.get_position() < file.get_length():
		line_number += 1
		var entry: Variant = _parse(file.get_line())
		if not _is_valid(entry, entries):
			push_warning("InputHarness: '%s' is damaged at line %d. Using what comes before it." % [from, line_number])
			break
		entries.append(entry)
	return entries


static func _parse(text: String) -> Variant:
	var json := JSON.new()
	return json.data if json.parse(text) == OK else null


static func _is_valid(entry: Variant, before: Array[Array]) -> bool:
	if not entry is Array or entry.size() < 4 or not entry[3] is String:
		return false
	if entry[3] == END and entry.size() == 5 and entry[4] is Dictionary:
		entry.resize(4)  # The summary is for people.
	for i in entry.size():
		if i != 3 and (not entry[i] is float or not is_finite(entry[i])):
			return false
	var previous: Array = [0.0, 0.0, 0.0] if before.is_empty() else before[-1]
	if entry[0] < previous[0] or entry[2] < previous[2]:
		return false
	match entry[3]:
		END, FOCUS_LOST:
			return entry.size() == 4
		PAD_LOST:
			return entry.size() == 5
	return decode(entry.slice(3)) != null


# --- Events ----------------------------------------------------------------

static func encode(event: InputEvent) -> Array:
	var type := _type_of(event)
	if type.is_empty():
		return []
	var values: Array = [type]
	for field: StringName in _FIELDS[type]:
		var value: Variant = event.get(field)
		if value is Vector2:
			# Velocity is an estimate with long decimals, which would fill the file.
			if field == &"velocity":
				value = value.round()
			values.append_array([value.x, value.y])
		else:
			values.append(int(value) if value is bool else value)
	if event is InputEventWithModifiers:
		var mask := 0
		for i in _MODIFIERS.size():
			mask |= int(event.get(_MODIFIERS[i])) << i
		values.append(mask)
	return values


## Returns null if the values do not make up an event.
static func decode(values: Array) -> InputEvent:
	var event := _new_event(values[0])
	if event == null:
		return null
	var at := 1
	for field: StringName in _FIELDS[values[0]]:
		var kind := typeof(event.get(field))
		var width := 2 if kind == TYPE_VECTOR2 else 1
		if at + width > values.size():
			return null
		event.set(field, Vector2(values[at], values[at + 1]) if width == 2 else type_convert(values[at], kind))
		at += width
	if event is InputEventWithModifiers:
		if at >= values.size():
			return null
		for i in _MODIFIERS.size():
			event.set(_MODIFIERS[i], int(values[at]) & (1 << i) != 0)
		at += 1
	if event is InputEventMouse:
		event.global_position = event.position
	return event if at == values.size() else null


static func _type_of(event: InputEvent) -> String:
	if event is InputEventKey:
		return "key"
	if event is InputEventMouseButton:
		return "click"
	if event is InputEventMouseMotion:
		return "mouse"
	if event is InputEventJoypadButton:
		return "button"
	if event is InputEventJoypadMotion:
		return "axis"
	if event is InputEventScreenTouch:
		return "touch"
	if event is InputEventScreenDrag:
		return "drag"
	return ""


static func _new_event(type: String) -> InputEvent:
	match type:
		"key": return InputEventKey.new()
		"click": return InputEventMouseButton.new()
		"mouse": return InputEventMouseMotion.new()
		"button": return InputEventJoypadButton.new()
		"axis": return InputEventJoypadMotion.new()
		"touch": return InputEventScreenTouch.new()
		"drag": return InputEventScreenDrag.new()
	return null
