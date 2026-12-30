class_name FocusGroup
extends InputFocus
## Gives several [InputFocus] nodes the input at the same time, such as a party that
## moves together. Grab and release the group like any other focus.
##
## Every member hears every event, has focus, and can [method InputFocus.consume] each
## press for itself. The contexts of all members are active together.

## Who shares this focus. Assign a new array to change it, also while the group has
## focus. Members can be groups too.
@export var members: Array[InputFocus] = []:
	set(value):
		# Filled in place, because assigning in here would call this setter again.
		var change := func() -> void: members.assign(value.duplicate())
		if is_inside_tree():
			InputHarness._change_focus(change)
		else:
			change.call()


func _collect(into: Array[InputFocus]) -> void:
	super(into)
	if not _in_tree:
		return
	for member in members:
		if is_instance_valid(member) and not into.has(member):
			member._collect(into)
