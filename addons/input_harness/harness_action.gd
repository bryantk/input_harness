class_name HarnessAction
extends Resource
## A named action and its settings.

enum Kind { BUTTON, AXIS, VECTOR }

@export var name: StringName
@export var kind := Kind.BUTTON

@export_group("Press")
## Strength that counts as down.
@export_range(0.0, 1.0, 0.01) var press_threshold := 0.5
## Strength that counts as up. Keep it below [member press_threshold] to stop flicker.
@export_range(0.0, 1.0, 0.01) var release_threshold := 0.4
## Minimum seconds between accepted presses, per source.
@export_range(0.0, 5.0, 0.01, "or_greater", "suffix:s") var cooldown := 0.0
## Seconds a press stays available to [code]consume()[/code].
@export_range(0.0, 1.0, 0.01, "or_greater", "suffix:s") var buffer_time := 0.0

@export_group("Behaviour")
## Fire even when a UI control already used the input.
@export var ignore_ui := false
