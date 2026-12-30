class_name HarnessEvent
extends RefCounted
## One thing that happened to one action on one source.
##
## The same object is handed to every listener, so treat it as read-only.

enum Phase { DOWN, RETRIGGER, UP }
enum SourceKind { KEYBOARD, MOUSE, GAMEPAD, TOUCH, INJECTED }

var action: StringName
var phase: Phase
## 0 on DOWN, then 1, 2, 3... for each RETRIGGER. UP carries the final total.
var count: int

## Which device this came from, such as [code]&"keyboard_1"[/code] or [code]&"gamepad_5"[/code].
var source: StringName
var source_kind: SourceKind
## The number in [member source], starting at 1.
var source_index: int
## Godot's own device ID, for calls such as [method Input.start_joy_vibration].
var device_id: int

## Engine frame counters at the moment the event was triggered, not delivered.
var physics_frame: int
var process_frame: int
## Physics frame of the original press.
var down_frame: int
## Real seconds since the press. Not affected by [member Engine.time_scale].
var held_time: float
## [method Time.get_ticks_usec] when the harness triggered the event.
var time_usec: int

## 0 to 1. Always 1 for a held key or button, and 0 on UP.
var strength: float
## Value of an axis (in x) or vector action. For UP this is the value after release.
var vector: Vector2
## True when the UP was forced: focus lost, device gone, context or config changed.
var cancelled: bool


func _to_string() -> String:
	return "%s %s #%d from %s%s" % [
		action, Phase.keys()[phase], count, source, " (cancelled)" if cancelled else ""]
