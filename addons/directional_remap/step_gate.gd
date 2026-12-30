class_name StepGate
extends RefCounted
## Holds input for something that moves in steps and may be busy when input arrives.
##
## Input calls [method press], [method repeat] and [method release] at any time. The
## target calls [method take] whenever it is free. Each input has a key, such as its action
## name, so the gate knows which release belongs to which press. Only the newest press is kept, and
## repeats that arrive during a step count once, so old input never piles up.

enum Step { NONE, PRESS, CONTINUE }

## Seconds a press may wait before it is dropped. 0 keeps it until it is taken.
var max_wait := 0.0
## What the current step is for: whatever was given to [method press].
var value: Variant

var _held: Variant
var _key: Variant
var _is_held := false
var _waiting := false
var _waited := 0.0
var _repeated := false


func press(new_value: Variant, key: Variant) -> void:
	_held = new_value
	_key = key
	_is_held = true
	_waiting = true
	_waited = 0.0
	_repeated = false


## A held input asks for another step. Ignored unless it is the newest press.
func repeat(key: Variant) -> void:
	if _is_held and key == _key:
		_repeated = true


## Stops a hold. A press that is still waiting is kept, so a quick tap is not lost.
func release(key: Variant) -> void:
	if _is_held and key == _key:
		_is_held = false
		_repeated = false


## Ages a waiting press. Call once per tick with the target's own delta.
func advance(delta: float) -> void:
	if _waiting and max_wait > 0.0:
		_waited += delta
		if _waited > max_wait:
			_waiting = false


## Call when free. Says what to do next and sets [member value].
func take() -> Step:
	if _waiting:
		_waiting = false
		value = _held
		return Step.PRESS
	if _repeated:
		_repeated = false
		value = _held
		return Step.CONTINUE
	return Step.NONE


func clear() -> void:
	_is_held = false
	_waiting = false
	_repeated = false


func is_waiting() -> bool:
	return _waiting


func is_held() -> bool:
	return _is_held
