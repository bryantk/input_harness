extends Node
## Run with: godot --headless --path . res://tests/run_tests.tscn
## Sends real InputEvents through Godot and controls time with a fake clock.

const PAD_A := 0
const PAD_B := 4

var now := 1_000_000
var log_: Array[HarnessEvent] = []
var failures := 0
var checks := 0
var current := ""


func _ready() -> void:
	InputHarness._clock = func() -> int: return now
	InputHarness._last_usec = now
	for method in get_method_list():
		if String(method.name).begins_with("test_"):
			current = method.name
			await _reset()
			await call(method.name)
	print("%d checks, %d failed" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _reset() -> void:
	get_tree().paused = false
	Engine.time_scale = 1.0
	Engine.max_fps = 0
	InputHarness._listeners.clear()
	InputHarness._focus_stack.clear()
	InputHarness.load_config(_config(), "")
	wait(10.0)
	log_.clear()
	for name_ in [&"move", &"look", &"jump", &"fire", &"hold", &"cool", &"save", &"plain_s", &"next", &"ui"]:
		InputHarness.action(name_).triggered.connect(func(e: HarnessEvent) -> void: log_.append(e))
	await get_tree().process_frame


func _config() -> HarnessConfig:
	var c := HarnessConfig.new()
	c.actions = [_action(&"move", 2), _action(&"look", 2), _action(&"jump"), _action(&"fire"),
		_action(&"hold"), _action(&"cool"), _action(&"save"), _action(&"plain_s"),
		_action(&"next"), _action(&"ui"), _action(&"menu")]
	c.actions[2].buffer_time = 0.1
	c.actions[5].cooldown = 0.5
	c.actions[9].ignore_ui = true
	var g := HarnessContext.new()
	g.name = &"gameplay"
	g.bindings = [
		_bind(&"move", key(KEY_W), 3), _bind(&"move", key(KEY_D), 2), _bind(&"move", null, 0, 1),
		_bind(&"look", null, 0, 3), _bind(&"look", null, 0, 2),
		_bind(&"jump", key(KEY_SPACE)), _bind(&"jump", pad(JOY_BUTTON_A)), _bind(&"jump", key(KEY_J)),
		_bind(&"fire", mouse(MOUSE_BUTTON_LEFT)), _bind(&"fire", axis(JOY_AXIS_TRIGGER_RIGHT)),
		_bind(&"hold", key(KEY_H)), _bind(&"cool", key(KEY_C)),
		_bind(&"save", key(KEY_S, true)), _bind(&"plain_s", key(KEY_S)),
		_bind(&"next", mouse(MOUSE_BUTTON_WHEEL_DOWN)), _bind(&"ui", key(KEY_U))]
	var m := HarnessContext.new()
	m.name = &"menu"
	m.bindings = [_bind(&"menu", key(KEY_ENTER)), _bind(&"menu", key(KEY_SPACE))]
	c.contexts = [g, m]
	c.starting_contexts = [&"gameplay"]
	return c


func _action(n: StringName, kind := 0) -> HarnessAction:
	var a := HarnessAction.new()
	a.name = n
	a.kind = kind as HarnessAction.Kind
	return a


func _bind(n: StringName, e: InputEvent, part := 0, type := 0) -> HarnessBinding:
	var b := HarnessBinding.new()
	b.action = n
	b.event = e
	b.part = part as HarnessBinding.Part
	b.type = type as HarnessBinding.InputType
	return b


func key(k: Key, ctrl := false) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = k
	e.keycode = k
	e.ctrl_pressed = ctrl
	return e


func mouse(b: MouseButton) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = b
	return e


func pad(b: JoyButton, device := PAD_A) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.button_index = b
	e.device = device
	return e


func axis(a: JoyAxis, value := 1.0, device := PAD_A) -> InputEventJoypadMotion:
	var e := InputEventJoypadMotion.new()
	e.axis = a
	e.axis_value = value
	e.device = device
	return e


func send(e: InputEvent) -> void:
	Input.parse_input_event(e)
	Input.flush_buffered_events()


func press(e: InputEvent) -> void:
	e.pressed = true
	send(e)


func release(e: InputEvent) -> void:
	e = e.duplicate()
	e.pressed = false
	send(e)


func wait(seconds: float, step := 0.1) -> void:
	while seconds > 1e-9:
		now += roundi(minf(step, seconds) * 1e6)
		seconds -= step
		InputHarness._advance()
		InputHarness._flush()


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("FAIL %s: %s | %s" % [current, message, log_])


func phases(n: StringName) -> String:
	var text := ""
	for e in log_:
		if e.action == n:
			text += "DU"[e.phase]
	return text


func test_same_events_from_every_source() -> void:
	var runs := []
	for kind in 4:
		log_.clear()
		match kind:
			0: press(mouse(MOUSE_BUTTON_LEFT))
			1: send(axis(JOY_AXIS_TRIGGER_RIGHT, 1.0))
			2: InputHarness.inject(&"fire", true)
			3: InputHarness.inject(&"fire", 1.0, &"keyboard_2")
		wait(0.65)
		match kind:
			0: release(mouse(MOUSE_BUTTON_LEFT))
			1: send(axis(JOY_AXIS_TRIGGER_RIGHT, 0.0))
			2: InputHarness.inject(&"fire", false)
			3: InputHarness.inject(&"fire", 0.0, &"keyboard_2")
		runs.append(log_.map(func(e: HarnessEvent) -> Array:
			return [e.phase, snappedf(e.held_time, 0.001), e.strength, e.cancelled]))
	check(runs[0] == [[0, 0.0, 1.0, false], [1, 0.65, 0.0, false]], "timeline %s" % [runs[0]])
	for i in range(1, 4):
		check(runs[i] == runs[0], "source %d differs: %s" % [i, runs[i]])


func test_hold_repeat() -> void:
	for step: float in [1.0 / 240.0, 1.0 / 60.0, 1.0 / 30.0, 0.2]:
		var repeat := HoldRepeat.new(0.4, 0.1)
		press_into(repeat, &"a", &"pad")
		var total := 0
		for i in roundi(1.0 / step):
			total += repeat.tick(step)
		check(total == 7, "step %.4f gave %d" % [step, total])
	var held := HoldRepeat.new(0.4, 0.1)
	check(held.tick(1.0) == 0, "nothing held")
	press_into(held, &"a", &"pad")
	held.tick(0.2)
	held.tick(0.19)
	check(held.tick(5.0) <= 3, "a stall is capped")
	press_into(held, &"b", &"pad")
	check(held.tick(0.2) == 0 and held.action == &"b", "a new press waits again")
	held.release(&"a", &"pad")
	held.release(&"b", &"other")
	check(held.action == &"b", "only its own release stops it")
	held.release(&"b", &"pad")
	check(held.tick(0.25) == 0 and held.action.is_empty(), "released")


func press_into(repeat: HoldRepeat, action: StringName, source: StringName) -> void:
	var event := HarnessEvent.new()
	event.action = action
	event.source = source
	repeat.feed(event)


func test_sources_are_separate() -> void:
	press(pad(JOY_BUTTON_A, PAD_A))
	press(pad(JOY_BUTTON_A, PAD_B))
	press(key(KEY_SPACE))
	check(log_.map(func(e: HarnessEvent) -> StringName: return e.source)
		== [&"gamepad_1", &"gamepad_5", &"keyboard_1"], "sources")
	check(log_[1].device_id == 4 and log_[1].source_index == 5, "device id")
	release(pad(JOY_BUTTON_A, PAD_A))
	check(not InputHarness.is_down(&"jump", &"gamepad_1"), "pad 1 up")
	check(InputHarness.is_down(&"jump", &"gamepad_5") and InputHarness.is_down(&"jump"), "pad 5 still down")
	release(pad(JOY_BUTTON_A, PAD_B))
	release(key(KEY_SPACE))
	check(phases(&"jump") == "DDDUUU", phases(&"jump"))


func test_two_keys_one_action() -> void:
	press(key(KEY_SPACE))
	press(key(KEY_J))
	release(key(KEY_SPACE))
	check(phases(&"jump") == "D", "still held by J")
	release(key(KEY_J))
	check(phases(&"jump") == "DU", "one up")


func test_os_echo_is_ignored() -> void:
	press(key(KEY_SPACE))
	var echo := key(KEY_SPACE)
	echo.echo = true
	press(echo)
	release(key(KEY_SPACE))
	check(phases(&"jump") == "DU", phases(&"jump"))


func test_modifiers() -> void:
	press(key(KEY_S, true))
	release(key(KEY_S))  # Ctrl let go first.
	press(key(KEY_S))
	release(key(KEY_S))
	check(phases(&"save") == "DU" and phases(&"plain_s") == "DU", "ctrl+s beats s")
	check(log_[0].action == &"save", "order")
	press(key(KEY_H, true))
	check(phases(&"hold") == "D", "plain key works with a modifier held")
	release(key(KEY_H))


func test_wheel_is_a_tap() -> void:
	press(mouse(MOUSE_BUTTON_WHEEL_DOWN))
	release(mouse(MOUSE_BUTTON_WHEEL_DOWN))
	press(mouse(MOUSE_BUTTON_WHEEL_DOWN))
	check(phases(&"next") == "DUDU", phases(&"next"))


func test_analog_hysteresis_and_dead_zone() -> void:
	send(axis(JOY_AXIS_TRIGGER_RIGHT, 0.6))
	send(axis(JOY_AXIS_TRIGGER_RIGHT, 0.47))
	send(axis(JOY_AXIS_TRIGGER_RIGHT, 0.6))
	check(phases(&"fire") == "D", "no flicker")
	send(axis(JOY_AXIS_TRIGGER_RIGHT, 0.3))
	check(phases(&"fire") == "DU", "released")
	send(axis(JOY_AXIS_TRIGGER_RIGHT, 0.0))
	send(axis(JOY_AXIS_LEFT_X, 0.15))
	check(InputHarness.get_vector(&"move") == Vector2.ZERO, "dead zone")
	send(axis(JOY_AXIS_LEFT_X, 1.0))
	check(InputHarness.get_vector(&"move").is_equal_approx(Vector2.RIGHT), "full tilt")
	press(key(KEY_D))
	check(is_equal_approx(InputHarness.get_vector(&"move").length(), 1.0), "key and stick do not add up")
	press(key(KEY_W))
	check(is_equal_approx(InputHarness.get_vector(&"move", &"keyboard_1").length(), 1.0), "diagonal is not faster")
	release(key(KEY_D))
	release(key(KEY_W))
	send(axis(JOY_AXIS_LEFT_X, 0.0))


func test_delivery_choices() -> void:
	var got := {"signal": [], "physics": [], "process": []}
	var listener := InputHarness.action(&"jump")
	listener.triggered.connect(func(e: HarnessEvent) -> void: got.signal.append(e))
	listener.on_physics(func(e: HarnessEvent) -> void:
		got.physics.append(e)
		check(Engine.is_in_physics_frame(), "physics listener runs in the physics tick"))
	listener.on_process(func(e: HarnessEvent) -> void:
		got.process.append(e)
		check(not Engine.is_in_physics_frame(), "process listener runs in the normal tick"))
	press(key(KEY_SPACE))
	release(key(KEY_SPACE))
	check(got.signal.size() == 2 and got.physics.is_empty() and got.process.is_empty(), "only the signal is immediate")
	for i in 4:
		await get_tree().physics_frame
		await get_tree().process_frame
	check(got.physics == got.signal and got.process == got.signal, "all three get the same events")


func test_freed_listener() -> void:
	var node := Node.new()
	InputHarness.action(&"jump").on_physics(node.set_meta.bind(1))
	node.free()
	press(key(KEY_SPACE))
	release(key(KEY_SPACE))
	for i in 3:
		await get_tree().physics_frame
	check(not InputHarness.action(&"jump")._physics.has_connections(), "dropped")


func test_node_freed_before_delivery() -> void:
	var got: Array[HarnessEvent] = []
	var node := Catcher.new()
	node.got = got
	InputHarness.action(&"jump").on_physics(node.catch)
	InputHarness.action(&"jump").on_physics(func(e: HarnessEvent) -> void: got.append(e))
	press(key(KEY_SPACE))
	node.free()
	release(key(KEY_SPACE))
	for i in 3:
		await get_tree().physics_frame
	check(got.size() == 2, "only the living listener hears: %d" % got.size())


class Catcher extends Node:
	var got: Array[HarnessEvent]
	func catch(e: HarnessEvent) -> void:
		got.append(e)
	func no_event() -> void:
		pass


func test_methods_are_checked_when_wired() -> void:
	var node := Catcher.new()
	var listener := InputHarness.action(&"jump")
	listener.on_physics(Callable(node, "missing"))
	listener.on_physics(node.no_event)
	check(not listener._physics.has_connections(), "bad methods are refused")
	listener.on_physics(node.catch)
	listener.on_physics(node.catch)
	check(listener._physics.get_connections().size() == 1, "wired once")
	listener.remove(node.catch)
	check(not listener._physics.has_connections(), "removed")
	node.free()


func test_consume_in_each_tick() -> void:
	InputHarness.action(&"fire")
	press(mouse(MOUSE_BUTTON_LEFT))  # fire has no buffer.
	release(mouse(MOUSE_BUTTON_LEFT))
	var seen := 0
	for i in 4:
		await get_tree().physics_frame
		if InputHarness.consume(&"fire"):
			seen += 1
	check(seen == 1, "physics saw %d" % seen)
	press(mouse(MOUSE_BUTTON_LEFT))
	release(mouse(MOUSE_BUTTON_LEFT))
	seen = 0
	for i in 4:
		await get_tree().process_frame
		if InputHarness.consume(&"fire"):
			seen += 1
	check(seen == 1, "process saw %d" % seen)


func test_buffer() -> void:
	press(key(KEY_SPACE))
	wait(0.08)
	await get_tree().physics_frame
	await get_tree().physics_frame
	check(InputHarness.consume(&"jump"), "inside the buffer")
	check(not InputHarness.consume(&"jump"), "only once")
	release(key(KEY_SPACE))
	press(key(KEY_SPACE))
	wait(0.2)
	for i in 3:
		await get_tree().physics_frame
	check(not InputHarness.consume(&"jump"), "expired")
	release(key(KEY_SPACE))


func test_cooldown() -> void:
	press(key(KEY_C))
	release(key(KEY_C))
	press(key(KEY_C))
	release(key(KEY_C))
	check(phases(&"cool") == "DU", "second press ignored: " + phases(&"cool"))
	wait(0.6)
	press(key(KEY_C))
	release(key(KEY_C))
	check(phases(&"cool") == "DUDU", "accepted later")


func test_time_scale_is_ignored() -> void:
	for time_scale: float in [0.0, 0.5, 3.0]:
		log_.clear()
		Engine.time_scale = time_scale
		press(key(KEY_H))
		wait(1.05)
		release(key(KEY_H))
		check(phases(&"hold") == "DU", "scale %s: %s" % [time_scale, phases(&"hold")])
		check(is_equal_approx(log_[-1].held_time, 1.05), "held time is real")


func test_pause_changes_nothing() -> void:
	var physics := [0]
	InputHarness.action(&"hold").on_physics(func(_e: HarnessEvent) -> void: physics[0] += 1)
	press(key(KEY_H))
	get_tree().paused = true
	wait(0.55)
	release(key(KEY_H))
	check(phases(&"hold") == "DU", "held into a pause: " + phases(&"hold"))
	press(key(KEY_SPACE))
	wait(0.05)
	check(InputHarness.is_down(&"jump") and InputHarness.consume(&"jump"), "pressed while paused")
	release(key(KEY_SPACE))
	send(axis(JOY_AXIS_LEFT_X, 1.0))
	check(InputHarness.get_vector(&"move").is_equal_approx(Vector2.RIGHT), "stick while paused")
	send(axis(JOY_AXIS_LEFT_X, 0.0))
	for i in 3:
		await get_tree().physics_frame
	check(physics[0] == 2, "physics listeners still hear: %d" % physics[0])


func test_nothing_sticks() -> void:
	press(key(KEY_H))
	press(pad(JOY_BUTTON_A))
	InputHarness.notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(phases(&"hold") == "DU" and log_[-1].cancelled, "focus lost")
	release(key(KEY_H))
	release(pad(JOY_BUTTON_A))
	log_.clear()
	press(pad(JOY_BUTTON_A, PAD_B))
	Input.joy_connection_changed.emit(PAD_B, false)
	check(phases(&"jump") == "DU" and log_[-1].cancelled, "unplugged")
	log_.clear()
	press(key(KEY_H))
	InputHarness.set_context(&"gameplay", false)
	check(phases(&"hold") == "DU" and log_[-1].cancelled, "context off")
	InputHarness.set_context(&"gameplay", true)
	release(key(KEY_H))
	check(phases(&"hold") == "DU", "exactly one up")
	log_.clear()
	press(key(KEY_H))
	InputHarness.load_config(_config(), "")
	check(phases(&"hold") == "DU" and log_[-1].cancelled, "config changed")
	press(key(KEY_H))
	check(phases(&"hold") == "DUD", "listeners survive a new config")
	release(key(KEY_H))


func test_consumed_release_does_not_stick() -> void:
	var eater := Eater.new()
	add_child(eater)
	press(key(KEY_H))
	eater.eat = true
	release(key(KEY_H))
	check(phases(&"hold") == "DU", "release seen: " + phases(&"hold"))
	press(key(KEY_H))
	check(phases(&"hold") == "DU", "a press used by something else is ignored")
	press(key(KEY_U))
	check(phases(&"ui") == "D", "ignore_ui")
	release(key(KEY_H))
	release(key(KEY_U))
	eater.free()


class Eater extends Node:
	var eat := false
	func _input(_event: InputEvent) -> void:
		if eat:
			get_viewport().set_input_as_handled()


func test_scheme() -> void:
	InputHarness.set_scheme(HarnessConfig.Scheme.GAMEPAD)
	press(key(KEY_SPACE))
	press(pad(JOY_BUTTON_A))
	check(log_.size() == 1 and log_[0].source == &"gamepad_1", "keyboard ignored")
	release(key(KEY_SPACE))
	release(pad(JOY_BUTTON_A))


func test_look_matches() -> void:
	var probe := LookProbe.new()
	add_child(probe)
	for i in 2:
		var motion := InputEventMouseMotion.new()
		motion.screen_relative = Vector2(30, 0)
		send(motion)
	for i in 6:
		await get_tree().physics_frame
		await get_tree().process_frame
	check(probe.physics.is_equal_approx(Vector2(6, 0)), "mouse in physics %s" % probe.physics)
	check(probe.process.is_equal_approx(Vector2(6, 0)), "mouse in process %s" % probe.process)
	probe.free()
	send(axis(JOY_AXIS_RIGHT_X, 1.0))
	await get_tree().physics_frame
	check(is_equal_approx(InputHarness.get_look(&"look").x, 180.0 / Engine.physics_ticks_per_second), "stick rate")
	send(axis(JOY_AXIS_RIGHT_X, 0.0))


class LookProbe extends Node:
	var physics := Vector2.ZERO
	var process := Vector2.ZERO
	func _physics_process(_delta: float) -> void:
		physics += InputHarness.get_look(&"look")
	func _process(_delta: float) -> void:
		process += InputHarness.get_look(&"look")


func test_reentrant_listener_keeps_order() -> void:
	InputHarness.action(&"jump").triggered.connect(func(e: HarnessEvent) -> void:
		if e.phase == HarnessEvent.Phase.DOWN:
			InputHarness.inject(&"cool", true)
			InputHarness.inject(&"cool", false))
	press(key(KEY_SPACE))
	release(key(KEY_SPACE))
	check(log_.map(func(e: HarnessEvent) -> String: return String(e.action) + "DU"[e.phase])
		== ["jumpD", "coolD", "coolU", "jumpU"], "order")


func test_rebind_save_and_load() -> void:
	var path := "user://test_bindings.json"
	var got: Array[HarnessRebind] = []
	var on_capture := func(r: HarnessRebind) -> void: got.append(r)
	InputHarness.rebind_captured.connect(on_capture)
	var jump := InputHarness.get_bindings(&"gameplay")[5]
	InputHarness.start_rebind(&"gameplay", jump)
	press(key(KEY_H))
	check(got.size() == 1 and got[0].conflicts.size() == 1, "conflict found")
	check(log_.is_empty(), "the captured press does nothing else")
	release(key(KEY_H))
	InputHarness.apply_rebind(got[0])
	press(key(KEY_H))
	release(key(KEY_H))
	press(key(KEY_SPACE))
	release(key(KEY_SPACE))
	check(phases(&"jump") == "DU" and phases(&"hold") == "DU", "swapped")
	check(log_[0].action == &"jump", "H now jumps")
	check(InputHarness.save_bindings(path) == OK, "saved")
	InputHarness.reset_bindings()
	log_.clear()
	press(key(KEY_SPACE))
	release(key(KEY_SPACE))
	check(phases(&"jump") == "DU", "reset")
	check(InputHarness.load_config(_config(), path), "loaded")
	log_.clear()
	press(key(KEY_H))
	release(key(KEY_H))
	check(phases(&"jump") == "DU", "saved binding applied")
	InputHarness.start_rebind(&"gameplay", InputHarness.get_bindings(&"gameplay")[5])
	press(key(KEY_ESCAPE))
	check(got.size() == 2 and got[1] == null, "escape cancels")
	for junk: String in ["{", "[]", '{"bindings":[1,{"context":"gameplay","binding":"jump/whole/keyboard_mouse/1","input":{"type":"key","physical":"x"}}]}']:
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_string(junk)
		file.close()
		check(InputHarness.load_config(_config(), path), "survives a damaged file")
	DirAccess.remove_absolute(path)
	InputHarness.rebind_captured.disconnect(on_capture)


func test_bad_config_is_refused() -> void:
	var bad := _config()
	bad.contexts[0].bindings[0].action = &"nope"
	bad.starting_contexts = [&"missing"]
	check(bad.validate().size() == 2, "problems %s" % [bad.validate()])
	var before := InputHarness.config
	check(not InputHarness.load_config(bad, "") and InputHarness.config == before, "kept the old config")


func test_default_config() -> void:
	var c: HarnessConfig = load("res://addons/input_harness/default_config.tres")
	check(c.validate().is_empty(), "valid")


# --- Focus -----------------------------------------------------------------

## A focus that logs what it hears as text, such as "jumpD jumpU* ". * is cancelled.
class Listener extends InputFocus:
	var heard := ""
	func _init(context: StringName) -> void:
		contexts = [context]
	func listen(names: Array[StringName]) -> Listener:
		for name_ in names:
			action(name_).triggered.connect(hear)
		return self
	func hear(e: HarnessEvent) -> void:
		heard += "%s%s%s " % [e.action, "DU"[e.phase], "*" if e.cancelled else ""]


func _focus(context: StringName, names: Array[StringName]) -> Listener:
	var focus := Listener.new(context)
	add_child(focus)
	return focus.listen(names)


func test_focus_goes_to_the_top_only() -> void:
	InputHarness.set_context(&"gameplay", false)
	var hero := _focus(&"gameplay", [&"jump", &"menu"])
	var menu := _focus(&"menu", [&"jump", &"menu"])
	var popup := _focus(&"menu", [&"menu"])
	press(key(KEY_J))
	check(hero.heard == "" and not InputHarness.is_down(&"jump"), "nobody has focus yet")
	release(key(KEY_J))
	hero.grab()
	press(key(KEY_J))
	check(hero.is_down(&"jump") and not menu.is_down(&"jump"), "state follows focus")
	menu.grab()
	check(hero.heard == "jumpD jumpU* " and not hero.is_down(&"jump"), "cancelled: " + hero.heard)
	release(key(KEY_J))
	press(key(KEY_ENTER))
	popup.grab()
	check(menu.heard == "menuD menuU* " and popup.heard == "", "same context, new focus: " + menu.heard)
	check(not popup.is_down(&"menu") and not popup.consume(&"menu"), "the opening press is spent")
	release(key(KEY_ENTER))
	check(popup.heard == "", "no up without a down: " + popup.heard)
	press(key(KEY_ENTER))
	release(key(KEY_ENTER))
	check(popup.heard == "menuD menuU " and menu.heard == "menuD menuU* ", "only the top hears")
	press(key(KEY_ENTER))
	release(key(KEY_ENTER))
	popup.free()
	check(menu.has_focus(), "a freed focus hands back")
	check(not menu.consume(&"menu"), "a finished tap is spent too")
	hero.grab()
	hero.release()
	check(menu.has_focus(), "grabbing again moves it, not copies it")
	menu.release()
	check(not menu.has_focus() and InputHarness._focus_stack.is_empty(), "empty")
	for focus: Node in [hero, menu]:
		focus.free()


func test_focus_change_does_not_reuse_the_press() -> void:
	InputHarness.set_context(&"gameplay", false)
	var hero := _focus(&"gameplay", [&"jump", &"ui"])
	var menu := _focus(&"menu", [&"menu"])
	hero.grab()
	menu.grab()
	var close := func(_e: HarnessEvent) -> void: menu.release()
	menu.action(&"menu").triggered.connect(close)
	press(key(KEY_SPACE))  # Space is also jump.
	check(hero.has_focus() and hero.heard == "" and not hero.consume(&"jump"), "closing does not jump")
	release(key(KEY_SPACE))
	check(hero.heard == "", "nor does the release: " + hero.heard)
	press(key(KEY_SPACE))
	release(key(KEY_SPACE))
	check(hero.heard == "jumpD jumpU ", "a fresh press does")
	menu.action(&"menu").triggered.disconnect(close)
	# ignore_ui actions fire before the event has finished its way through the game.
	hero.action(&"ui").triggered.connect(func(e: HarnessEvent) -> void:
		if e.phase == HarnessEvent.Phase.DOWN:
			menu.grab())
	InputHarness.get_bindings(&"menu")[0].event = key(KEY_U)
	menu.heard = ""
	press(key(KEY_U))
	check(menu.has_focus() and menu.heard == "", "opening does not press in the menu: " + menu.heard)
	release(key(KEY_U))
	hero.free()
	menu.free()


func test_focus_carries_movement_not_buttons() -> void:
	InputHarness.set_context(&"gameplay", false)
	var hero := _focus(&"gameplay", [&"move", &"fire"])
	var lock := HoldLock.new()
	lock.timing = HoldLock.Timing.IMMEDIATE
	lock.actions = [&"move"]
	lock.focus = hero
	add_child(lock)
	var menu := _focus(&"menu", [])
	hero.grab()
	send(axis(JOY_AXIS_LEFT_X, 1.0))
	send(axis(JOY_AXIS_TRIGGER_RIGHT, 1.0))
	menu.grab()
	check(hero.get_vector(&"move") == Vector2.ZERO and not lock.is_held(), "still while the menu is open")
	hero.heard = ""
	menu.release()
	check(hero.get_vector(&"move").is_equal_approx(Vector2.RIGHT) and lock.is_held(), "the stick carries on")
	send(axis(JOY_AXIS_TRIGGER_RIGHT, 0.98))
	check(hero.heard == "moveD " and not hero.is_down(&"fire"), "the trigger does not: " + hero.heard)
	send(axis(JOY_AXIS_TRIGGER_RIGHT, 0.0))
	send(axis(JOY_AXIS_TRIGGER_RIGHT, 1.0))
	check(hero.is_down(&"fire"), "until it is pulled again")
	send(axis(JOY_AXIS_TRIGGER_RIGHT, 0.0))
	send(axis(JOY_AXIS_LEFT_X, 0.0))
	press(key(KEY_W))
	menu.grab()
	hero.heard = ""
	menu.release()
	check(hero.heard == "moveD ", "a held movement key carries on: " + hero.heard)
	release(key(KEY_W))
	check(hero.heard == "moveD moveU " and hero.get_vector(&"move") == Vector2.ZERO, "and lets go")
	for node: Node in [hero, menu, lock]:
		node.free()


func test_focus_is_decided_when_the_event_happens() -> void:
	InputHarness.set_context(&"gameplay", false)
	var hero := _focus(&"gameplay", [])
	var menu := _focus(&"gameplay", [])
	hero.action(&"jump").on_physics(hero.hear)
	menu.action(&"jump").on_physics(menu.hear)
	hero.grab()
	press(key(KEY_J))
	menu.grab()
	for i in 3:
		await get_tree().physics_frame
	check(hero.heard == "jumpD jumpU* " and menu.heard == "", "%s / %s" % [hero.heard, menu.heard])
	release(key(KEY_J))
	hero.free()
	menu.free()


func test_focus_leaves_global_actions_alone() -> void:
	InputHarness.set_context(&"gameplay", true)
	var menu := _focus(&"menu", [&"hold"])
	press(key(KEY_H))
	menu.grab()
	check(phases(&"hold") == "D" and InputHarness.is_down(&"hold"), "still held")
	release(key(KEY_H))
	check(phases(&"hold") == "DU" and menu.heard == "", "up goes where the down went")
	menu.free()


func test_focus_with_a_control_menu() -> void:
	InputHarness.set_context(&"gameplay", false)
	var hero := _focus(&"gameplay", [&"jump"])
	var menu := InputFocus.new()
	var button := Button.new()
	add_child(menu)
	add_child(button)
	var order := []
	menu.gained.connect(func() -> void: order.append("gained"); button.grab_focus())
	menu.lost.connect(func() -> void: order.append("lost"); button.hide())
	button.pressed.connect(menu.release)
	hero.grab()
	menu.grab()
	press(key(KEY_SPACE))  # ui_accept, and jump.
	release(key(KEY_SPACE))
	check(order == ["gained", "lost"] and hero.has_focus(), "the button closed the menu: %s" % [order])
	check(hero.heard == "", "without a jump: " + hero.heard)
	press(key(KEY_SPACE))
	release(key(KEY_SPACE))
	check(hero.heard == "jumpD jumpU ", "back in the game: " + hero.heard)
	for node: Node in [hero, menu, button]:
		node.free()


func _group(members: Array[InputFocus]) -> FocusGroup:
	var group := FocusGroup.new()
	group.members = members
	add_child(group)
	return group


func test_group_shares_input() -> void:
	InputHarness.set_context(&"gameplay", false)
	var a := _focus(&"gameplay", [&"jump", &"menu"])
	var b := _focus(&"gameplay", [&"jump", &"menu"])
	var c := _focus(&"menu", [&"menu"])
	var outsider := _focus(&"gameplay", [&"jump"])
	var inner := _group([c])
	var group := _group([a, b, inner, a])
	inner.members = [c, group]  # A loop must not hang.
	group.grab()
	press(key(KEY_J))
	check(a.heard == "jumpD " and b.heard == "jumpD " and outsider.heard == "", "both hear it once")
	check(a.has_focus() and c.has_focus() and group.is_down(&"jump") and b.is_down(&"jump"), "all have focus")
	check(a.consume(&"jump") and not a.consume(&"jump") and b.consume(&"jump"), "each consumes for itself")
	check(not outsider.consume(&"jump"), "but not an outsider")
	press(key(KEY_ENTER))
	check(c.heard == "menuD ", "contexts of all members are active")
	release(key(KEY_ENTER))
	outsider.grab()
	check(a.heard.ends_with("jumpU* ") and b.heard.ends_with("jumpU* ") and not a.has_focus(), "all let go")
	release(key(KEY_J))
	outsider.free()
	check(a.has_focus() and b.has_focus(), "and all come back")
	for node: Node in [a, b, c, inner, group]:
		node.free()


func test_group_members_can_change() -> void:
	InputHarness.set_context(&"gameplay", false)
	var a := _focus(&"gameplay", [&"jump"])
	var b := _focus(&"gameplay", [&"jump"])
	var group := _group([a])
	var order := []
	for pair in [["a", a], ["b", b]]:
		pair[1].gained.connect(func() -> void: order.append(pair[0] + "+"))
		pair[1].lost.connect(func() -> void: order.append(pair[0] + "-"))
	group.grab()
	press(key(KEY_J))
	group.members = [b]
	check(order == ["a+", "a-", "b+"] and a.heard == "jumpD jumpU* " and b.heard == "", "%s" % [order])
	release(key(KEY_J))
	check(b.heard == "", "no up without a down")
	group.members = [a, b]
	check(order == ["a+", "a-", "b+", "a+"], "b keeps its focus: %s" % [order])
	remove_child(a)
	check(not a.has_focus() and b.has_focus(), "a member out of the tree is skipped")
	add_child(a)
	check(a.has_focus(), "and rejoins")
	b.free()
	press(key(KEY_J))
	release(key(KEY_J))
	check(a.heard.ends_with("jumpD jumpU "), "a freed member is no trouble: " + a.heard)
	a.free()
	group.free()


func test_focus_signals_alternate() -> void:
	var a := _focus(&"menu", [])
	var b := _focus(&"menu", [])
	var c := _focus(&"menu", [])
	var order := []
	for pair in [["a", a], ["b", b], ["c", c]]:
		pair[1].gained.connect(func() -> void: order.append(pair[0] + "+"))
		pair[1].lost.connect(func() -> void: order.append(pair[0] + "-"))
	a.lost.connect(c.grab, CONNECT_ONE_SHOT)  # Takes over before b ever starts.
	a.grab()
	b.grab()
	check(order == ["a+", "a-", "c+"] and c.has_focus(), "%s" % [order])
	c.release()
	check(order == ["a+", "a-", "c+", "c-", "b+"], "%s" % [order])
	for node: Node in [a, b, c]:
		node.free()


# --- Recording and replay --------------------------------------------------

## Logs the tick on which each thing happens, counted from [member start].
class Witness extends Node:
	var start := Engine.get_physics_frames()
	var seen := []
	func _init() -> void:
		InputHarness.action(&"jump").on_physics(hear.bind("physics"))
		InputHarness.action(&"move").triggered.connect(hear.bind("signal"))
	func note(what: Variant) -> void:
		seen.append([Engine.get_physics_frames() - start, what])
	func hear(e: HarnessEvent, lane: String) -> void:
		note([lane, e.action, e.phase, e.source, e.cancelled, e.vector, snappedf(e.held_time, 0.001)])
	func _physics_process(_delta: float) -> void:
		if InputHarness.consume(&"jump"):
			note("consumed")
		if InputHarness.get_vector(&"move") != Vector2.ZERO:
			note(InputHarness.get_vector(&"move"))
		if InputHarness.get_look(&"look") != Vector2.ZERO:
			note("look")


func _ticks(count: int) -> void:
	for i in count:
		await get_tree().physics_frame
		now += 1_000_000 / Engine.physics_ticks_per_second
	await get_tree().process_frame


func test_replay_matches_the_recording() -> void:
	var edit := LineEdit.new()
	add_child(edit)
	edit.grab_focus()
	await get_tree().process_frame
	check(InputHarness.start_recording(), "starts")
	var live := Witness.new()
	add_child(live)
	var typed := key(KEY_X)
	typed.unicode = 120
	press(typed)
	release(typed)
	edit.release_focus()
	press(key(KEY_J))
	await _ticks(3)
	release(key(KEY_J))
	send(axis(JOY_AXIS_LEFT_X, 0.7301))
	press(key(KEY_J))  # A tap between two ticks.
	release(key(KEY_J))
	await _ticks(4)
	var motion := InputEventMouseMotion.new()
	motion.screen_relative = Vector2(5, 0)
	motion.relative = Vector2(5, 0)
	send(motion)
	InputHarness.notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	await _ticks(2)
	Input.joy_connection_changed.emit(PAD_A, false)
	press(key(KEY_W))  # Still held at the end.
	await _ticks(3)
	var expected := live.seen.duplicate()
	var path: String = InputHarness.stop_recording()
	live.free()
	check(edit.text == "x" and expected.size() > 10, "recorded something: %s" % [expected])
	release(key(KEY_W))
	send(axis(JOY_AXIS_LEFT_X, 0.0))  # A LineEdit does not start editing while a direction is held.
	await _ticks(1)

	edit.text = ""
	edit.grab_focus()
	await get_tree().process_frame
	var replayed := Witness.new()
	add_child(replayed)
	var done := [false]
	InputHarness.replay_finished.connect(func() -> void: done[0] = true, CONNECT_ONE_SHOT)
	check(InputHarness.start_replay(path), "plays")
	await get_tree().process_frame
	edit.release_focus()
	press(key(KEY_D))  # Live input must change nothing.
	send(axis(JOY_AXIS_LEFT_Y, 1.0))
	for i in 60:
		if done[0]:
			break
		await _ticks(1)
	# The replay then lets go of W, which the recording had no release for.
	var got := replayed.seen.slice(0, expected.size())
	check(replayed.seen.size() == got.size() + 1, "one release at the end")
	replayed.free()
	check(done[0] and not InputHarness.is_replaying(), "finished")
	check(edit.text == "x", "controls get recorded text: '%s'" % edit.text)
	check(got == expected, "same on every tick\n  live   %s\n  replay %s" % [expected, got])
	check(not InputHarness.is_down(&"move") and not Input.is_physical_key_pressed(KEY_W), "nothing stays held")
	release(key(KEY_D))
	press(key(KEY_J))
	check(InputHarness.is_down(&"jump"), "live input is back")
	release(key(KEY_J))
	edit.free()
	DirAccess.remove_absolute(path)


func test_replay_blocks_live_input_everywhere() -> void:
	check(InputHarness.start_recording(), "starts")
	press(key(KEY_J))
	await _ticks(20)
	release(key(KEY_J))
	var path: String = InputHarness.stop_recording()
	InputHarness.start_replay(path)
	await _ticks(2)
	log_.clear()
	var button := Button.new()  # Joins the tree after the replay does.
	get_tree().root.add_child(button)
	button.grab_focus()
	var pressed := [0]
	button.pressed.connect(func() -> void: pressed[0] += 1)
	press(key(KEY_ENTER))
	release(key(KEY_ENTER))
	press(key(KEY_H))
	check(pressed[0] == 0 and log_.is_empty(), "controls and actions are both blocked")
	release(key(KEY_H))
	press(key(KEY_W))
	InputHarness.set_context(&"gameplay", false)
	InputHarness.set_context(&"gameplay", true)
	check(not InputHarness.is_down(&"move"), "a live key does not carry over into a new context")
	release(key(KEY_W))
	InputHarness.stop_replay()
	press(key(KEY_ENTER))
	release(key(KEY_ENTER))
	check(pressed[0] == 1, "and work again after")
	button.free()
	DirAccess.remove_absolute(path)


func test_recording_events_survive_the_file() -> void:
	var click := mouse(MOUSE_BUTTON_RIGHT)
	click.position = Vector2(12.25, 7)
	click.double_click = true
	click.shift_pressed = true
	var touch := InputEventScreenTouch.new()
	touch.index = 2
	touch.pressed = true
	touch.position = Vector2(3, 4)
	var drag := InputEventScreenDrag.new()
	drag.relative = Vector2(-1, 2)
	var typed := key(KEY_Q, true)
	typed.unicode = 233
	typed.location = KEY_LOCATION_RIGHT
	for event: InputEvent in [click, touch, drag, typed, pad(JOY_BUTTON_X), axis(JOY_AXIS_LEFT_X, -0.123456)]:
		var values := HarnessRecording.encode(event)
		var text := JSON.stringify(values, "", true, true)
		var back := HarnessRecording.decode(JSON.parse_string(text))
		check(back != null and back.get_class() == event.get_class() \
			and HarnessRecording.encode(back) == values, text)


func test_recording_stops_at_its_limit() -> void:
	var recording := HarnessRecording.new()
	recording.open()
	var motion := InputEventMouseMotion.new()
	motion.position = Vector2(1234, 567)
	motion.relative = Vector2(-3, 2)
	motion.screen_relative = Vector2(-3, 2)
	motion.velocity = Vector2(-180.123, 120.456)
	var count := 0
	while recording.is_open() and count < 200_000:
		recording.add_event(motion, count * 16_667)
		count += 1
	var size := FileAccess.get_file_as_bytes(recording.path).size()
	print("  %d mouse moves in %d bytes" % [count, size])
	check(size <= 5_000_000 and size > 4_999_000, "%d bytes" % size)
	check(HarnessRecording.read(recording.path)[-1][3] == "end", "and still reads to the end")
	DirAccess.remove_absolute(recording.path)


func test_recording_calls() -> void:
	check(not InputHarness.is_recording() and InputHarness.stop_recording() == "", "off to begin with")
	var path := "user://recording_test/named.jsonl"
	check(InputHarness.start_recording(path) and InputHarness.is_recording(), "starts at a path")
	check(not InputHarness.start_recording(), "one at a time")
	press(key(KEY_J))
	release(key(KEY_J))
	for i in 5:
		await get_tree().process_frame
		now += 100_000
	check(InputHarness.stop_recording() == path and not InputHarness.is_recording(), "stop gives the path")
	press(key(KEY_J))
	release(key(KEY_J))
	check(HarnessRecording.read(path).size() == 3, "press, release and end")
	var lines := FileAccess.get_file_as_string(path).strip_edges().split("\n")
	print("  ", lines[0], "\n  ", lines[-1])
	var about: Dictionary = JSON.parse_string(lines[0])
	check(about.date_utc.begins_with(Time.get_date_string_from_system(true)) and about.godot != "" \
		and about.ticks_per_second == Engine.physics_ticks_per_second and about.has_all(["max_fps", "window", "scene"]), "header")
	var summary: Dictionary = JSON.parse_string(lines[-1])[4]
	check(summary.inputs == 2 and summary.seconds > 0.0 and is_equal_approx(summary.average_fps, 10.0), "summary %s" % summary)
	check(InputHarness.start_replay(path) and not InputHarness.start_recording(), "not while replaying")
	InputHarness.stop_replay()
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(path.get_base_dir())


func test_recording_started_mid_walk() -> void:
	press(key(KEY_W))
	press(key(KEY_H))
	send(axis(JOY_AXIS_RIGHT_X, 1.0))
	InputHarness.start_recording()
	await _ticks(3)
	release(key(KEY_W))
	await _ticks(2)
	var path: String = InputHarness.stop_recording()
	send(axis(JOY_AXIS_RIGHT_X, 0.0))
	release(key(KEY_H))
	log_.clear()
	InputHarness.start_replay(path)
	await _ticks(2)
	check(InputHarness.get_vector(&"move") == Vector2.UP, "walks from the start")
	await get_tree().physics_frame
	check(InputHarness.get_look(&"look").x > 0.0, "and turns")
	check(phases(&"hold") == "", "a held button is not pressed again")
	await _ticks(2)
	check(InputHarness.get_vector(&"move") == Vector2.ZERO, "and stops on time")
	InputHarness.stop_replay()
	DirAccess.remove_absolute(path)


func test_replay_rejects_bad_files() -> void:
	var path := "user://bad.jsonl"
	var header := '{"input_harness":1,"ticks_per_second":%d}\n' % Engine.physics_ticks_per_second
	var good := '[0,0,0,"axis",0,0,1.0]\n'
	for bad: String in ["", "junk", '{"input_harness":9}\n' + good, header, header + "[1,2]\n",
			header + '[0,0,0,"key",1]\n', header + '[0,0,0,"what",1]\n', header + '[0,0,"x","axis",0,0,1]\n']:
		_write_file(path, bad)
		check(not InputHarness.start_replay(path) and not InputHarness.is_replaying(), "refused: " + bad)
	check(not InputHarness.start_replay("user://missing.jsonl"), "missing")
	_write_file(path, header + good + '[1,1,16667,"axi')
	check(HarnessRecording.read(path).size() == 1, "a cut last line is dropped")
	DirAccess.remove_absolute(path)


func _write_file(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()
