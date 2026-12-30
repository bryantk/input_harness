class_name HarnessBinding
extends Resource
## Connects one physical input to one action.

enum InputType { EVENT, LEFT_STICK, RIGHT_STICK, MOUSE_MOTION }
## Which part of an axis or vector action this input drives.
enum Part { WHOLE, LEFT, RIGHT, UP, DOWN, NEGATIVE, POSITIVE }
enum Device { KEYBOARD_MOUSE, GAMEPAD }

const PART_VECTORS: Array[Vector2] = [
	Vector2.RIGHT, Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]

@export var action: StringName
@export var type := InputType.EVENT
## The key, mouse button, gamepad button or gamepad axis. Used when [member type] is Event.
@export var event: InputEvent
@export var part := Part.WHOLE

@export_group("Tuning")
## Below this, sticks and triggers read as 0. -1 uses 0.2 for sticks and 0.05 for triggers.
@export_range(-1.0, 1.0, 0.01) var dead_zone := -1.0
## 1 is linear. Higher values give finer control near the centre.
@export_range(0.1, 5.0, 0.1) var response_exponent := 1.0
## Mouse look, in degrees per pixel.
@export var sensitivity := 0.1
## Stick look, in degrees per second at full tilt.
@export var turn_speed := 180.0
@export var invert_x := false
@export var invert_y := false


func get_device() -> Device:
	if type == InputType.LEFT_STICK or type == InputType.RIGHT_STICK \
			or event is InputEventJoypadButton or event is InputEventJoypadMotion:
		return Device.GAMEPAD
	return Device.KEYBOARD_MOUSE


## The scalar strength of a trigger or single stick axis, after dead zone and curve.
func shape_axis(raw: float) -> float:
	var is_trigger: bool = event is InputEventJoypadMotion and event.axis >= JOY_AXIS_TRIGGER_LEFT
	return _shape(raw, 0.05 if is_trigger else 0.2)


func shape_stick(raw: Vector2) -> Vector2:
	var length := raw.length()
	if length <= 0.0:
		return Vector2.ZERO
	return apply_invert(raw / length * _shape(length, 0.2))


func apply_invert(value: Vector2) -> Vector2:
	return Vector2(-value.x if invert_x else value.x, -value.y if invert_y else value.y)


func _shape(length: float, default_dead_zone: float) -> float:
	var zone := dead_zone if dead_zone >= 0.0 else default_dead_zone
	if length <= zone or zone >= 1.0:
		return 0.0
	return pow(minf((length - zone) / (1.0 - zone), 1.0), response_exponent)


## True when both bindings are driven by the same physical input.
func same_input(other: HarnessBinding) -> bool:
	if type != other.type:
		return false
	if type != InputType.EVENT:
		return true
	return event_key(event) != "" and event_key(event) == event_key(other.event)


## A text identity for an input event, ignoring which device sent it.
static func event_key(value: InputEvent) -> String:
	var data := event_to_dict(value)
	return "" if data.is_empty() else JSON.stringify(data)


static func event_to_dict(value: InputEvent) -> Dictionary:
	var data := {}
	if value is InputEventKey:
		data = {"type": "key", "physical": value.physical_keycode, "location": value.location}
		if value.physical_keycode == KEY_NONE:
			data["keycode"] = value.keycode
	elif value is InputEventMouseButton:
		data = {"type": "mouse_button", "button": value.button_index}
	elif value is InputEventJoypadButton:
		data = {"type": "joy_button", "button": value.button_index}
	elif value is InputEventJoypadMotion:
		data = {"type": "joy_axis", "axis": value.axis, "sign": -1 if value.axis_value < 0.0 else 1}
	if value is InputEventWithModifiers:
		data["modifiers"] = modifiers_of(value)
	return data


## The reverse of [method event_to_dict]. Returns null for anything malformed.
static func event_from_dict(data: Dictionary) -> InputEvent:
	for key: String in data:
		if key != "type" and not (data[key] is float or data[key] is int):
			return null
	var result: InputEvent
	match data.get("type"):
		"key":
			result = InputEventKey.new()
			result.physical_keycode = int(data.get("physical", 0)) as Key
			result.keycode = int(data.get("keycode", 0)) as Key
			result.location = clampi(int(data.get("location", 0)), 0, 2) as KeyLocation
			if result.physical_keycode == KEY_NONE and result.keycode == KEY_NONE:
				return null
		"mouse_button":
			result = InputEventMouseButton.new()
			result.button_index = clampi(int(data.get("button", 0)), 0, 9) as MouseButton
		"joy_button":
			result = InputEventJoypadButton.new()
			result.button_index = clampi(int(data.get("button", 0)), 0, JOY_BUTTON_MAX - 1) as JoyButton
		"joy_axis":
			result = InputEventJoypadMotion.new()
			result.axis = clampi(int(data.get("axis", 0)), 0, JOY_AXIS_MAX - 1) as JoyAxis
			result.axis_value = -1.0 if float(data.get("sign", 1)) < 0.0 else 1.0
		_:
			return null
	if result is InputEventWithModifiers:
		var mask := int(data.get("modifiers", 0))
		result.shift_pressed = mask & 1 != 0
		result.ctrl_pressed = mask & 2 != 0
		result.alt_pressed = mask & 4 != 0
		result.meta_pressed = mask & 8 != 0
	return result


static func modifiers_of(value: InputEventWithModifiers) -> int:
	return (1 if value.shift_pressed else 0) | (2 if value.ctrl_pressed else 0) \
		| (4 if value.alt_pressed else 0) | (8 if value.meta_pressed else 0)
