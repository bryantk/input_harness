extends Node
## Run with: godot --headless --path . --fixed-fps 60 res://tests/run_dial_tests.tscn
## Plays the same keys into both demo dials, one physics tick per frame.

const E := KEY_RIGHT
const W := KEY_LEFT
const N := KEY_UP
const S := KEY_DOWN

var now := 1_000_000
var checks := 0
var failures := 0
var events: RadialStepper
var methods: RadialStepper
var locked: RadialStepper
var trail := {}


func _ready() -> void:
	InputHarness._clock = func() -> int: return now
	InputHarness._last_usec = now
	_test_selector()
	_test_gate()
	# [frame, key, pressed], how long to run, expected positions visited (0 North, 1 East...).
	await play("tap right", [[0, E, 1], [3, E, 0]], 60, [1])
	await play("tap inside one tick", [[0, E, 1], [0, E, 0]], 60, [1])
	await play("hold right goes round", [[0, E, 1], [90, E, 0]], 150, [1, 2, 3, 0, 1, 2])
	await play("hold left goes round", [[0, W, 1], [90, W, 0]], 150, [3, 2, 1, 0, 3, 2])
	await play("short hold is one step", [[0, E, 1], [20, E, 0]], 60, [1])
	await play("press at target, hold does nothing", [[0, E, 1], [2, E, 0], [30, E, 1], [120, E, 0]], 160, [1])
	await play("tap mid-step is kept", [[0, E, 1], [2, E, 0], [5, S, 1], [6, S, 0]], 60, [1, 2])
	await play("only the newest mid-step tap", [[0, E, 1], [2, E, 0], [4, S, 1], [5, S, 0], [7, N, 1], [8, N, 0]], 60, [1, 0])
	await play("newest hold takes over", [[0, E, 1], [5, N, 1], [85, N, 0], [130, E, 0]], 180, [1, 0, 3, 2, 1, 0])
	await play("opposite side repeats the last turn", [[0, W, 1], [2, W, 0], [30, E, 1], [32, E, 0]], 80, [3, 2])
	await _test_pause()
	print("%d checks, %d failed" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("FAIL ", message)


func _setup() -> Node:
	var scene: Node = load("res://demo/dial/side_by_side_demo.tscn").instantiate()
	add_child(scene)
	events = scene.get_node("Box/Dials/DialByEvents/RadialStepper")
	methods = scene.get_node("Box/Dials/DialByMethods/RadialStepper")
	locked = scene.get_node("Box/Dials/DialByHoldLock/RadialStepper")
	trail = {events: [], methods: [], locked: []}
	for stepper: RadialStepper in trail:
		stepper.step_started.connect(func(position: int, _turning: int) -> void: trail[stepper].append(position))
	return scene


func play(title: String, keys: Array, frames: int, expected: Array) -> void:
	var scene := _setup()
	var angles_match := true
	for frame in frames:
		for row: Array in keys:
			if row[0] == frame:
				send(row[1], row[2] == 1)
		await get_tree().process_frame
		now += 16_667
		angles_match = angles_match and is_equal_approx(events.angle, methods.angle) \
			and is_equal_approx(events.angle, locked.angle)
	check(trail[events] == expected, "%s, events: %s" % [title, trail[events]])
	check(trail[methods] == expected, "%s, methods: %s" % [title, trail[methods]])
	check(trail[locked] == expected, "%s, hold lock: %s" % [title, trail[locked]])
	check(angles_match, "%s: the dials turned differently" % title)
	check(not events.is_busy() and is_equal_approx(fposmod(events.angle, 360.0), events.get_position() * 90.0),
		"%s: settled at %s" % [title, events.angle])
	scene.free()


func send(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _test_pause() -> void:
	var scene := _setup()
	get_tree().paused = true
	send(E, true)
	for i in 5:
		await get_tree().process_frame
		now += 16_667
	send(E, false)
	get_tree().paused = false
	for i in 30:
		await get_tree().process_frame
		now += 16_667
	check(trail[events] == [], "a press during a pause is ignored by the dial: %s" % [trail[events]])
	check(trail[locked] == [], "same for the hold lock: %s" % [trail[locked]])
	check(trail[methods] == [], "same for method calls: %s" % [trail[methods]])
	scene.free()


func _test_selector() -> void:
	var good := true
	for count in range(3, 73):
		for start in count:
			for direction: Vector2 in [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT]:
				var dial := RadialSelector.new()
				dial.positions = count
				dial.position = start
				var taps := 0
				while dial.get_turn_toward(direction) != 0 and taps <= count:
					dial.turn(dial.get_turn_toward(direction))
					taps += 1
				good = good and taps <= count / 2 + 1
	check(good, "taps always settle, for 3 to 72 positions")


func _test_gate() -> void:
	var gate := StepGate.new()
	gate.max_wait = 0.2
	gate.press(1, &"right")
	gate.advance(0.3)
	check(gate.take() == StepGate.Step.NONE, "a press expires")
	for i in 5:
		gate.repeat(&"right")
	check(gate.take() == StepGate.Step.CONTINUE and gate.take() == StepGate.Step.NONE, "repeats merge")
	gate.repeat(&"right")
	gate.release(&"right")
	check(gate.take() == StepGate.Step.NONE, "release stops a hold")
