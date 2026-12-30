extends Node
## Run with: godot --headless --path . res://tests/benchmark.tscn
## 64 actions on 4 gamepads. Reports the harness's own cost per rendered frame.

const FRAMES := 2000


func _ready() -> void:
	var config := HarnessConfig.new()
	var context := HarnessContext.new()
	context.name = &"all"
	for i in 64:
		var item := HarnessAction.new()
		item.name = StringName("action_%d" % i)
		item.retrigger_enabled = true
		config.actions.append(item)
	config.contexts = [context]
	config.starting_contexts = [&"all"]
	InputHarness.load_config(config, "")
	for item in config.actions:
		InputHarness.action(item.name).on_process(func(_event: HarnessEvent) -> void: pass)
	set_process(false)
	InputHarness.set_process(false)
	InputHarness.set_physics_process(false)
	var now := [1_000_000]
	InputHarness._clock = func() -> int: return now[0]
	InputHarness._last_usec = now[0]
	for held: int in [256, 16, 4, 0]:
		for i in 256:
			InputHarness.inject(config.actions[i % 64].name, i < held, StringName("gamepad_%d" % (i / 64 + 1)))
		InputHarness._process(0.0)
		var times: Array[int] = []
		for i in FRAMES:
			now[0] += 16_667
			var start := Time.get_ticks_usec()
			InputHarness._process(0.0)
			times.append(Time.get_ticks_usec() - start)
		times.sort()
		print("%d held: average %.3f ms, worst 1%% %.3f ms" % [held,
			times.reduce(func(a: int, b: int) -> int: return a + b) / float(FRAMES) / 1000.0,
			times[int(FRAMES * 0.99)] / 1000.0])
	get_tree().quit()
