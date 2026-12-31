class_name RadialStepper
extends Node
## Turns a dial in steps and gives a smoothly changing [member angle].
##
## Works from plain method calls, so input can come from the input harness, Godot's own
## input or AI. Steps run in the physics tick and take [member step_time] each. Input
## that arrives during a step waits in a [StepGate].

signal step_started(position: int, turning: int)
signal step_finished(position: int)

@export_range(2, 72) var positions := 4:
	set(value):
		positions = value
		_selector.positions = value
		_selector.position = mini(_selector.position, value - 1)
## Seconds to turn one position.
@export_range(0.0, 2.0, 0.01, "or_greater", "suffix:s") var step_time := 0.2
## Seconds a press may wait for the current step to end. 0 waits as long as it takes.
@export_range(0.0, 2.0, 0.01, "or_greater", "suffix:s") var max_wait := 0.0:
	set(value):
		max_wait = value
		_gate.max_wait = value

## Degrees clockwise from North. Keeps counting past 360, so an animation never spins back.
var angle := 0.0

var _selector := RadialSelector.new()
var _gate := StepGate.new()
var _from := 0.0
var _to := 0.0
var _elapsed := 0.0
var _busy := false


## Which way to turn for a direction, from where the dial is or is about to land:
## 1 clockwise, -1 counterclockwise, 0 if it is already there.
func get_turn_toward(direction: Vector2) -> int:
	return _selector.get_turn_toward(direction)


## Turns one position. [param key] names the input, such as its action, so that
## [method repeat] and [method release] can refer to it.
## Input that starts while this node is paused is ignored. Releases always count.
func press(turn: int, key: Variant) -> void:
	if can_process():
		_gate.press(turn, key)


## Keeps turning the way the press did.
func repeat(key: Variant) -> void:
	if can_process():
		_gate.repeat(key)


func release(key: Variant) -> void:
	_gate.release(key)


func is_busy() -> bool:
	return _busy


func is_waiting() -> bool:
	return _gate.is_waiting()


func get_position() -> int:
	return _selector.position


func _physics_process(delta: float) -> void:
	_gate.advance(delta)
	# Time left over from one step goes into the next, so holding turns at an even speed.
	var left := delta
	while _busy or _start_next():
		var used := minf(left, step_time - _elapsed)
		_elapsed += used
		left -= used
		if _elapsed < step_time - 0.000001:
			angle = lerpf(_from, _to, smoothstep(0.0, step_time, _elapsed))
			return
		angle = _to
		_busy = false
		step_finished.emit(_selector.position)


func _start_next() -> bool:
	if _gate.take() == StepGate.Step.NONE or _gate.value == 0:
		return false
	var turned: int = _gate.value
	_selector.turn(turned)
	_from = _to
	_to += turned * _selector.get_step_angle()
	_elapsed = 0.0
	_busy = true
	step_started.emit(_selector.position, turned)
	return true
