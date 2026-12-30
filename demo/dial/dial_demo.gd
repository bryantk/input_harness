extends Control
## Loads the dial controls before the dials below it look for their actions.

const CONFIG := preload("res://demo/dial/dial_config.tres")


func _enter_tree() -> void:
	InputHarness.load_config(CONFIG, "")
