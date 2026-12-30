extends Node3D
## Cuts between fixed cameras. Hold a direction while cutting: the character keeps its path.

const CONFIG := preload("res://demo/camera/camera_config.tres")

@onready var _cameras: Array[Node] = $Cameras.get_children()
@onready var _status: Label = %Status
@onready var _hold_lock: HoldLock = $Character/HoldLock
var _current := 0


func _enter_tree() -> void:
	InputHarness.load_config(CONFIG, "")


func _ready() -> void:
	InputHarness.action(&"cut").triggered.connect(_on_cut)
	_cameras[0].make_current()


func _on_cut(event: HarnessEvent) -> void:
	if event.phase == HarnessEvent.Phase.DOWN:
		cut_to((_current + 1) % _cameras.size())


func cut_to(index: int) -> void:
	_current = index
	_cameras[index].make_current()


func _process(_delta: float) -> void:
	_status.text = "Camera: %s    %s" % [_cameras[_current].name,
		"Direction locked" if _hold_lock.is_held(&"move") else "Ready"]
