extends Node
## Run with: godot --headless --path . --fixed-fps 60 res://tests/run_hold_lock_tests.tscn

var now := 1_000_000
var checks := 0
var failures := 0
var scene: Node
var walker: Node3D
var hold: HoldLock


func _ready() -> void:
	InputHarness._clock = func() -> int: return now
	InputHarness._last_usec = now
	for test: Callable in [_test_cut, _test_change, _test_sloppy_stop, _test_wobble, _test_live, _test_top_down, _test_forwarding, _test_sources, _test_pause]:
		await _begin()
		await test.call()
		for code: Key in [KEY_W, KEY_D, KEY_S]:
			key(code, false)
		await run(2)
		scene.free()
	print("%d checks, %d failed" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _begin() -> void:
	scene = load("res://demo/camera/camera_demo.tscn").instantiate()
	add_child(scene)
	walker = scene.get_node("Character")
	hold = walker.get_node("HoldLock")
	await run(2)


func run(frames: int) -> void:
	for i in frames:
		await get_tree().process_frame
		now += 16_667


## Compass heading walked over a few frames, or -1 when standing still.
func heading(frames := 5) -> int:
	var before := walker.position
	await run(frames)
	var moved := walker.position - before
	return -1 if moved.length() < 0.01 else roundi(fposmod(rad_to_deg(atan2(moved.x, -moved.z)), 360.0)) % 360


func key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func stick(degrees: float, length := 1.0, device := 0) -> void:
	var value := Vector2.UP.rotated(deg_to_rad(degrees)) * length
	for axis in 2:
		var event := InputEventJoypadMotion.new()
		event.device = device
		event.axis = axis as JoyAxis
		event.axis_value = value[axis]
		Input.parse_input_event(event)
	Input.flush_buffered_events()


func check(got: Variant, expected: Variant, message: String) -> void:
	checks += 1
	if got != expected:
		failures += 1
		print("FAIL %s: got %s, expected %s" % [message, got, expected])


func _test_cut() -> void:
	key(KEY_W, true)
	key(KEY_D, true)
	await run(10)
	check(await heading(), 45, "north-east before the cut")
	scene.cut_to(1)
	check(await heading(60), 45, "same path after the cut")
	scene.cut_to(2)
	check(await heading(30), 45, "same path after a second cut")
	key(KEY_W, false)
	key(KEY_D, false)
	await run(3)
	check(await heading(), -1, "stops")
	scene.cut_to(1)
	key(KEY_W, true)
	key(KEY_D, true)
	await run(10)
	check(await heading(), 135, "a new press uses the new camera")


func _test_change() -> void:
	key(KEY_W, true)
	key(KEY_D, true)
	await run(10)
	scene.cut_to(1)
	await run(5)
	key(KEY_W, false)
	await run(10)
	check(await heading(), 180, "changed input uses the new camera")


func _test_sloppy_stop() -> void:
	key(KEY_W, true)
	key(KEY_D, true)
	await run(10)
	scene.cut_to(1)
	await run(5)
	key(KEY_W, false)
	await run(1)
	check(await heading(2), 90, "still the old view just after one key lifts")
	key(KEY_D, false)
	await run(2)
	check(await heading(), -1, "stops without a twitch")


func _test_wobble() -> void:
	stick(45)
	await run(5)
	scene.cut_to(1)
	stick(55)
	await run(20)
	check(await heading(), 55, "small stick changes steer in the old view")
	stick(80)
	await run(10)
	check(await heading(), 170, "a clear change uses the new view")
	stick(0, 0.0)


func _test_live() -> void:
	hold.lock_on_press = false
	key(KEY_W, true)
	await run(5)
	check(await heading(), 0, "north")
	scene.cut_to(1)
	await run(2)
	check(await heading(), 90, "live output follows the camera")
	scene.cut_to(2)
	hold.lock()
	check(await heading(30), 90, "lock() right after a cut keeps the old view")


func _test_top_down() -> void:
	scene.cut_to(3)
	key(KEY_W, true)
	await run(5)
	check(await heading(), 270, "up is the top of the screen when looking straight down")


func _test_forwarding() -> void:
	var probe := HoldLock.new()
	probe.actions = [&"cut"]
	var meaning := [1]
	var got := []
	probe.resolver = func(_action: StringName, _vector: Vector2) -> int: return meaning[0]
	probe.triggered.connect(func(event: HarnessEvent, output: int) -> void:
		got.append([event.phase, event.count, output]))
	InputHarness.config.actions[1].retrigger_enabled = true
	add_child(probe)
	key(KEY_C, true)
	await run(3)
	meaning[0] = 2
	await run(28)
	key(KEY_C, false)
	await run(2)
	check(got, [[0, 0, 1], [1, 1, 1], [1, 2, 1], [2, 2, 1]], "locked output on every phase")
	key(KEY_C, true)
	key(KEY_C, false)
	await run(3)
	check(got.slice(4), [[0, 0, 2], [2, 0, 2]], "a tap inside one tick gets the new meaning")
	check(probe.is_held(), false, "nothing left held")
	InputHarness.config.actions[1].retrigger_enabled = false
	probe.free()


func _test_sources() -> void:
	stick(0, 1.0, 0)
	await run(3)
	scene.cut_to(1)
	stick(0, 1.0, 4)
	await run(3)
	var north: Basis = hold.get_output(&"move", &"gamepad_1")
	var east: Basis = hold.get_output(&"move", &"gamepad_5")
	check(north.is_equal_approx(east), false, "each source has its own lock")
	check(hold.get_output() == east, true, "the newest hold is the default")
	stick(0, 0.0, 4)
	await run(3)
	check(hold.get_output() == north, true, "falls back to the one still held")
	stick(0, 0.0, 0)


func _test_pause() -> void:
	key(KEY_W, true)
	await run(3)
	get_tree().paused = true
	key(KEY_W, false)
	await run(3)
	check(hold.is_held(), false, "a release during a pause is not missed")
	key(KEY_W, true)
	await run(3)
	get_tree().paused = false
	await run(3)
	check(hold.is_held(), false, "a press during a pause is not forwarded")
