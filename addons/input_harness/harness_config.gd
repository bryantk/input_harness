class_name HarnessConfig
extends Resource
## Everything the harness needs to know: actions, bindings and starting state.
##
## The harness never changes this resource while the game runs.

enum Scheme { KEYBOARD_MOUSE = 1, GAMEPAD = 2, BOTH = 3 }

@export var actions: Array[HarnessAction] = []
@export var contexts: Array[HarnessContext] = []
@export var starting_contexts: Array[StringName] = []
@export var scheme := Scheme.BOTH
## Write all input to a file in [code]user://input_recordings[/code], up to 5 MB, for
## [code]InputHarness.play_recording()[/code]. This includes any text the player types,
## such as passwords.
@export var record_input := false


## Returns one message per problem. An empty result means the config is valid.
func validate() -> PackedStringArray:
	var problems := PackedStringArray()
	var kinds := {}
	for i in actions.size():
		var action := actions[i]
		if action == null or action.name.is_empty():
			problems.append("Action %d has no name." % i)
			continue
		if kinds.has(action.name):
			problems.append("Action '%s' is defined twice." % action.name)
		kinds[action.name] = action.kind
		if action.release_threshold > action.press_threshold:
			problems.append("Action '%s': release_threshold is above press_threshold." % action.name)
	var names := {}
	for i in contexts.size():
		var context := contexts[i]
		if context == null or context.name.is_empty():
			problems.append("Context %d has no name." % i)
			continue
		if names.has(context.name):
			problems.append("Context '%s' is defined twice." % context.name)
		names[context.name] = true
		for j in context.bindings.size():
			var binding := context.bindings[j]
			var label := "Context '%s', binding %d" % [context.name, j]
			if binding == null:
				problems.append("%s is empty." % label)
				continue
			label += " (%s)" % binding.action
			if not kinds.has(binding.action):
				problems.append("%s uses an unknown action." % label)
				continue
			if binding.type == HarnessBinding.InputType.EVENT:
				if HarnessBinding.event_to_dict(binding.event).is_empty():
					problems.append("%s has no usable input event." % label)
				elif kinds[binding.action] != HarnessAction.Kind.BUTTON \
						and binding.part == HarnessBinding.Part.WHOLE \
						and not binding.event is InputEventJoypadMotion:
					problems.append("%s needs a part, such as Up or Positive." % label)
			elif kinds[binding.action] != HarnessAction.Kind.VECTOR:
				problems.append("%s: sticks and mouse motion need a vector action." % label)
	for context_name in starting_contexts:
		if not names.has(context_name):
			problems.append("Starting context '%s' does not exist." % context_name)
	return problems
