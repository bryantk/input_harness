class_name ViewBasis
## Turns a camera's view into directions on the ground.


## A basis where -Z is up the screen and X is right, both flat on the ground.
static func from_camera(camera: Camera3D) -> Basis:
	var forward := -camera.global_basis.z
	forward.y = 0.0
	if forward.length() < 0.1:
		# Looking straight down or up: use the top of the screen.
		forward = camera.global_basis.y
		forward.y = 0.0
	return Basis.looking_at(forward.normalized(), Vector3.UP)
