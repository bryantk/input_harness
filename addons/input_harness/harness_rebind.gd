class_name HarnessRebind
extends RefCounted
## A captured input waiting for the game to accept it.

var context: StringName
## The binding that will change.
var binding: HarnessBinding
## The input the player pressed.
var event: InputEvent
## Other bindings in the same context that already use that input.
var conflicts: Array[HarnessBinding] = []
