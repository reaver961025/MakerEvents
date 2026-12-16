@tool
class_name MEInputNameCommand
extends MECommand
## Asks the player to type a name (MV "Name Input") into a global string
## variable. Delegates to the `"input_name"` handler; the default
## implementation opens a LineEdit overlay and waits for Enter.

## Global variable (string) that receives the typed name.
@export var variable_name: String = "":
	set(value):
		variable_name = value
		if Engine.is_editor_hint() and value != "":
			MEEditorUtil.ensure_global_variable(value)

## Maximum characters accepted (1-16, MV default 8).
@export_range(1, 16) var max_length: int = 8

## Pre-filled text the player can edit.
@export var initial_text: String = ""


func command_name() -> String:
	return "Input Name"


static func category() -> String:
	return "Message"


func summary() -> String:
	return "Input name (≤%d chars) → [%s]%s" % [max_length, variable_name if variable_name != "" else "?", " \"%s\"" % initial_text if initial_text != "" else ""]


func execute(_ctx: MEContext) -> void:
	if _ctx.runtime == null:
		return
	await _ctx.runtime.call_handler("input_name", _ctx, self)
