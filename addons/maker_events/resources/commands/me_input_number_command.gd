@tool
class_name MEInputNumberCommand
extends MECommand
## Asks the player for a number (MV "Input Number") and stores it in a global
## variable. Delegates to the `"input_number"` handler; the default
## implementation types digits into a small on-screen pad with 0-9 keys and
## backspace.

## Global variable (int) that receives the typed number.
@export var variable_name: String = "":
	set(value):
		variable_name = value
		if Engine.is_editor_hint() and value != "":
			MEEditorUtil.ensure_global_variable(value)

## How many digits the player may type (1-8).
@export_range(1, 8) var digits: int = 3


func command_name() -> String:
	return "Input Number"


static func category() -> String:
	return "Message"


func summary() -> String:
	return "Input %d-digit number → [%s]" % [digits, variable_name if variable_name != "" else "?"]


func execute(_ctx: MEContext) -> void:
	if _ctx.runtime == null:
		return
	await _ctx.runtime.call_handler("input_number", _ctx, self)
