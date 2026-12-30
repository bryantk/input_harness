class_name HoldRepeat
extends RefCounted
## Repeats a held input, for a component that wants it. The harness itself only reports
## DOWN and UP.
##
## Pass every event to [method feed], then act on each repeat that [method tick] reports.
## The newest press repeats, and its release stops it. The component's own delta drives
## it, so repeats follow that component's pausing and [member Engine.time_scale].

## At most this many seconds are caught up in one tick, so a stall does not cause a burst.
const MAX_STEP := 0.25

## Seconds before the first repeat.
var delay: float
## Seconds between repeats.
var interval: float
## The action being held. Empty when nothing is.
var action := &""

var _source := &""
var _wait := 0.0


func _init(first_delay := 0.4, repeat_interval := 0.1) -> void:
	delay = first_delay
	interval = repeat_interval


func feed(event: HarnessEvent) -> void:
	if event.phase == HarnessEvent.Phase.DOWN:
		press(event.action, event.source)
	else:
		release(event.action, event.source)


## For components that read state instead of listening.
func press(new_action: StringName, source := &"") -> void:
	action = new_action
	_source = source
	_wait = delay


## Ignored unless it matches the newest press.
func release(old_action: StringName, source := &"") -> void:
	if action == old_action and _source == source:
		action = &""


## Call once per tick. Returns how many repeats fell due.
func tick(delta: float) -> int:
	if action.is_empty():
		return 0
	_wait -= minf(delta, MAX_STEP)
	var due := 0
	while _wait <= 1e-6:
		due += 1
		_wait += maxf(interval, 0.01)
	return due
