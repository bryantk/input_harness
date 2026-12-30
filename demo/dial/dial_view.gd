class_name DialView
extends Control
## Draws a [RadialStepper]. Display only.

@export var stepper: RadialStepper
@export var title := ""


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	var font := get_theme_default_font()
	var centre := size / 2.0
	var radius := minf(size.x, size.y) * 0.32
	draw_string(font, Vector2(0, 28), title, HORIZONTAL_ALIGNMENT_CENTER, size.x, 22)
	draw_circle(centre, radius, Color("#26313d"))
	draw_arc(centre, radius, 0.0, TAU, 96, Color("#8fa3b8"), 3.0, true)
	for i in stepper.positions:
		var way := Vector2.UP.rotated(TAU * i / stepper.positions)
		var here := i == stepper.get_position()
		draw_circle(centre + way * radius * 1.14, 9.0 if here else 5.0,
			Color("#ffc857") if here else Color("#8fa3b8"))
	var needle := Vector2.UP.rotated(deg_to_rad(stepper.angle))
	draw_line(centre, centre + needle * radius * 0.86, Color("#ffc857"), 8.0, true)
	draw_circle(centre, 12.0, Color("#ffc857"))
	var state := "turning" if stepper.is_busy() else "ready"
	if stepper.is_waiting():
		state += ", 1 press waiting"
	draw_string(font, Vector2(0, size.y - 34), "angle %d°" % roundi(stepper.angle), HORIZONTAL_ALIGNMENT_CENTER, size.x, 18)
	draw_string(font, Vector2(0, size.y - 10), state, HORIZONTAL_ALIGNMENT_CENTER, size.x, 16, Color("#8fa3b8"))
