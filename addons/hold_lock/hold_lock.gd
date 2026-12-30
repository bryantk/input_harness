class_name HoldLock
extends Node
## Listens to harness actions, works out an output when one is pressed, and keeps that
## output locked until the input is released. Every harness event is forwarded with it.
##
## Set [member resolver] to anything that answers "what does this input mean right now?":
## which way to turn a dial, which way the camera faces, which menu item is under the
## cursor. The answer is asked for once, so later changes do not affect a hold.
## Needs the input_harness addon.

## The harness event, forwarded with the output it was locked to. Each hold gives one
## DOWN, then one UP, both with the same output unless [signal relocked].
signal triggered(event: HarnessEvent, output: Variant)
## A held axis or vector clearly changed direction, so its output was worked out again.
signal relocked(action: StringName, source: StringName, output: Variant)

enum Timing { PHYSICS, PROCESS, IMMEDIATE }

@export var actions: Array[StringName] = []
## When events are taken from the harness and forwarded.
@export var timing := Timing.PHYSICS
## Listen through this instead of directly to the harness, so nothing is held without focus.
@export var focus: InputFocus
## Only follow one source, such as [code]&"gamepad_2"[/code]. Empty follows all of them.
@export var source := &""
## Lock as soon as the input is pressed. When off, a held output stays live until
## [method lock] is called, for example when the camera cuts.
@export var lock_on_press := true

@export_group("Changing direction", "change_")
## Degrees a held axis or vector must turn before it counts as a new input.
@export_range(0.0, 180.0, 1.0, "suffix:°") var change_angle := 20.0
## Seconds the new direction must last. Hides keys released a moment apart.
@export_range(0.0, 0.5, 0.01, "suffix:s") var change_delay := 0.08

## Called as [code]resolver(action: StringName, vector: Vector2) -> Variant[/code].
## Without one, the output is the input's own vector.
var resolver: Callable

## Oldest first.
var _holds: Array[Hold] = []


class Hold:
	var action: StringName
	var source: StringName
	var output: Variant
	var locked := true
	## Direction the output was locked for.
	var reference := Vector2.ZERO
	var changed_for := 0.0


func _init() -> void:
	# After the harness, before components that read the output.
	process_priority = -1000
	process_physics_priority = -1000


func _ready() -> void:
	for action in actions:
		var listener := focus.action(action) if focus != null else InputHarness.action(action)
		match timing:
			Timing.PHYSICS:
				listener.on_physics(_on_event)
			Timing.PROCESS:
				listener.on_process(_on_event)
			Timing.IMMEDIATE:
				listener.triggered.connect(_on_event)
	set_physics_process(timing == Timing.PHYSICS)
	set_process(timing != Timing.PHYSICS)


## True while any matching input is held. Leave both empty to match everything.
func is_held(action: StringName = &"", from: StringName = &"") -> bool:
	return _find(action, from) != null


## The output of the newest matching hold, or [param default] when nothing is held.
func get_output(action: StringName = &"", from: StringName = &"", default: Variant = null) -> Variant:
	var hold := _find(action, from)
	return hold.output if hold != null else default


## Freezes every current hold at its latest output. Only needed when
## [member lock_on_press] is off.
func lock() -> void:
	for hold in _holds:
		if not hold.locked:
			hold.locked = true
			hold.reference = InputHarness.get_vector(hold.action, hold.source)
			hold.changed_for = 0.0


func _on_event(event: HarnessEvent) -> void:
	if not source.is_empty() and event.source != source:
		return
	var hold := _find(event.action, event.source)
	match event.phase:
		HarnessEvent.Phase.DOWN:
			if not can_process() or hold != null:
				return
			hold = Hold.new()
			hold.action = event.action
			hold.source = event.source
			hold.locked = lock_on_press
			hold.reference = event.vector
			hold.output = _resolve(event.action, event.vector)
			_holds.append(hold)
		HarnessEvent.Phase.UP:
			_holds.erase(hold)
	if hold != null:
		triggered.emit(event, hold.output)


func _physics_process(delta: float) -> void:
	_update(delta)


func _process(delta: float) -> void:
	_update(delta)


func _update(delta: float) -> void:
	for hold: Hold in _holds.duplicate():
		var vector := InputHarness.get_vector(hold.action, hold.source)
		if vector.is_zero_approx():
			continue
		if not hold.locked:
			hold.output = _resolve(hold.action, vector)
		elif absf(rad_to_deg(hold.reference.angle_to(vector))) <= change_angle:
			hold.changed_for = 0.0
		else:
			hold.changed_for += delta
			if hold.changed_for >= change_delay:
				hold.locked = lock_on_press
				hold.reference = vector
				hold.changed_for = 0.0
				hold.output = _resolve(hold.action, vector)
				relocked.emit(hold.action, hold.source, hold.output)


func _resolve(action: StringName, vector: Vector2) -> Variant:
	return resolver.call(action, vector) if resolver.is_valid() else vector


func _find(action: StringName, from: StringName) -> Hold:
	for i in range(_holds.size() - 1, -1, -1):
		var hold := _holds[i]
		if (action.is_empty() or hold.action == action) and (from.is_empty() or hold.source == from):
			return hold
	return null
