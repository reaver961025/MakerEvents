@tool
class_name MEWaitInputCommand
extends MECommand
## Waits until the player presses the accept/interact button (MV
## "Wait for Input"). Delegates to the `"wait_input"` handler; the default
## implementation is the same edge-detected release the built-in dialogue
## box uses.

## Also accept ui_cancel (Esc/Backspace) when true.
@export var also_cancel: bool = false


func command_name() -> String:
	return "Wait for Input"


static func category() -> String:
	return "Logic"


func summary() -> String:
	return "Wait for player input%s" % " (accept/cancel)" if also_cancel else "Wait for player input"


func execute(_ctx: MEContext) -> void:
	if _ctx.runtime == null:
		return
	await _ctx.runtime.call_handler("wait_input", _ctx, self)
