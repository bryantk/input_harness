class_name InputFocus
extends Node
## Gives a menu or character its own share of the input. Only one InputFocus at a time,
## the last to [method grab], hears anything.
##
## Add one as a child of whatever takes input, then listen and read state through it
## instead of through [code]InputHarness[/code]. Losing focus ends every held action with
## a cancelled UP. A button that is still held needs a fresh press to count for the next
## focus, while held movement (axis and vector actions) carries over with a new DOWN.

signal gained
signal lost

## Harness contexts that are active while this has focus. Leave these out of the config's
## starting contexts, which stay on whoever has focus.
@export var contexts: Array[StringName] = []

var _listeners: Dictionary[StringName, HarnessListener] = {}


func _exit_tree() -> void:
	release()


## Takes the focus. Whoever had it gets it back after [method release].
func grab() -> void:
	if not is_inside_tree():
		push_error("InputFocus: add '%s' to the scene tree before it grabs focus." % name)
		return
	InputHarness._grab_focus(self)


## Gives the focus up, or leaves the queue for it. Leaving the scene tree does this too.
func release() -> void:
	InputHarness._release_focus(self)


func has_focus() -> bool:
	return InputHarness._get_focus() == self


## Like [code]InputHarness.action()[/code], but only hears events that happen while this
## has focus.
func action(action_name: StringName) -> HarnessListener:
	return InputHarness._listener_in(_listeners, action_name)


# --- Reading state. Nothing is held while this does not have focus. --------

func is_down(action_name: StringName, source: StringName = &"") -> bool:
	return has_focus() and InputHarness.is_down(action_name, source)


func consume(action_name: StringName, source: StringName = &"") -> bool:
	return has_focus() and InputHarness.consume(action_name, source)


func get_strength(action_name: StringName, source: StringName = &"") -> float:
	return InputHarness.get_strength(action_name, source) if has_focus() else 0.0


func get_axis(action_name: StringName, source: StringName = &"") -> float:
	return InputHarness.get_axis(action_name, source) if has_focus() else 0.0


func get_vector(action_name: StringName, source: StringName = &"") -> Vector2:
	return InputHarness.get_vector(action_name, source) if has_focus() else Vector2.ZERO


func get_look(action_name: StringName, source: StringName = &"") -> Vector2:
	return InputHarness.get_look(action_name, source) if has_focus() else Vector2.ZERO
