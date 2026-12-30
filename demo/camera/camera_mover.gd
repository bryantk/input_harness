extends Node3D
## Walks relative to the camera. A camera cut does not bend the path while input is held.

const SPEED := 4.0
const EDGE := 9.0

@export var hold_lock: HoldLock


func _ready() -> void:
	hold_lock.resolver = func(_action: StringName, _vector: Vector2) -> Basis:
		return ViewBasis.from_camera(get_viewport().get_camera_3d())


func _physics_process(delta: float) -> void:
	if not hold_lock.is_held(&"move"):
		return
	var input := InputHarness.get_vector(&"move")
	var view: Basis = hold_lock.get_output(&"move")
	var direction := view * Vector3(input.x, 0.0, input.y)
	if direction.is_zero_approx():
		return
	look_at(global_position + direction)
	position += direction * SPEED * delta
	position.x = wrapf(position.x, -EDGE, EDGE)
	position.z = wrapf(position.z, -EDGE, EDGE)
