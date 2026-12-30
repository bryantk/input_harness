extends Control
## Shows every event as it happens. Move, look, jump, fire and pause to try it.

const LINES := 14

@onready var _state: Label = %State
@onready var _log: Label = %Log
var _lines: Array[String] = []


func _ready() -> void:
	for item in InputHarness.config.actions:
		InputHarness.action(item.name).triggered.connect(_on_event)


func _on_event(event: HarnessEvent) -> void:
	_lines.push_front("%-10s %-10s count %-3d %-12s held %.2f s   physics %d   frame %d%s" % [
		event.action, HarnessEvent.Phase.keys()[event.phase], event.count, event.source,
		event.held_time, event.physics_frame, event.process_frame,
		"   cancelled" if event.cancelled else ""])
	_lines.resize(mini(_lines.size(), LINES))
	_log.text = "\n".join(_lines)


func _process(_delta: float) -> void:
	var move := InputHarness.get_vector(&"move")
	_state.text = "move (%.2f, %.2f)    fire %s    sources: %s" % [
		move.x, move.y, "down" if InputHarness.is_down(&"fire") else "up",
		", ".join(InputHarness.get_sources())]
