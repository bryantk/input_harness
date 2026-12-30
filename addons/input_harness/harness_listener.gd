class_name HarnessListener
extends RefCounted
## Where a component subscribes to one action. Get it from [code]InputHarness.action()[/code].
##
## Every way of listening gets the same events in the same order. Only the moment differs.

## Emitted as soon as the event happens.
signal triggered(event: HarnessEvent)

# Godot drops a signal's connection when the listening object is freed, so
# delivery needs no checks of its own.
signal _physics(event: HarnessEvent)
signal _process(event: HarnessEvent)

var name: StringName


func _init(action_name: StringName) -> void:
	name = action_name


## Calls [param method] with each event at the start of the next physics tick.
## The harness still does all its work in [code]_process[/code]; this only holds the event until then.
func on_physics(method: Callable) -> void:
	_wire(_physics, method)


## Calls [param method] with each event at the start of the next rendered frame.
func on_process(method: Callable) -> void:
	_wire(_process, method)


## Stops a method added with [method on_physics] or [method on_process].
## Freed objects are dropped automatically.
func remove(method: Callable) -> void:
	for lane: Signal in [_physics, _process]:
		if lane.is_connected(method):
			lane.disconnect(method)


func _wire(lane: Signal, method: Callable) -> void:
	if not method.is_valid():
		push_error("InputHarness: '%s' was given a method that does not exist." % name)
	elif method.get_argument_count() == 0:
		push_error("InputHarness: '%s' was given %s, which must take a HarnessEvent." % [name, method])
	elif not lane.is_connected(method):
		lane.connect(method)
