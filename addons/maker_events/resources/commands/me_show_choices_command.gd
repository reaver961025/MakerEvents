@tool
class_name MEShowChoicesCommand
extends MECommand
## Shows a row of choices (MV "Show Choices") and stores the picked index in
## a global variable. A Cancel branch is supported through the cancel_index.
##
## Delegates to the `"show_choices"` handler; the default implementation
## draws a button row on a CanvasLayer, stores the picked index and emits
## `MakerEvents.choice_made`.

## Up to six options, one per line, shown in order.
@export_multiline var choices: String = "Yes
No"

## Global variable that receives the picked index (0-based).
@export var variable_name: String = "":
	set(value):
		variable_name = value
		if Engine.is_editor_hint() and value != "":
			MEEditorUtil.ensure_global_variable(value)

## Treat the last choice as "Cancel": picking it stores [member cancel_value]
## instead of the index (MV stores -1 for cancel by default).
@export var has_cancel: bool = false

## Value stored when the cancel branch is picked (default -1, MV style).
@export var cancel_value: int = -1

## Optional prompt line shown above the choices ("" = none).
@export var prompt: String = ""


func command_name() -> String:
	return "Show Choices"


static func category() -> String:
	return "Message"


func summary() -> String:
	var count := choices.split("\n", false).size()
	var target: String = variable_name if variable_name != "" else "?"
	var cancel := " + Cancel" if has_cancel else ""
	return "Show %d choice(s) → [%s]%s" % [count, target, cancel]


func execute(_ctx: MEContext) -> void:
	if _ctx.runtime == null:
		return
	await _ctx.runtime.call_handler("show_choices", _ctx, self)
