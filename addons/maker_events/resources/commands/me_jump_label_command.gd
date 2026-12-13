@tool
class_name MEJumpLabelCommand
extends MECommand
## Jumps to a `MELabelCommand` earlier or later in the same command list.
## Jumping only works within the list it appears in (a page, or a block).
## Labels are searched in the *current* list; to jump across pages, finish
## and let conditions route to the other page, as in MV.

@export var label_name: String = ""


func command_name() -> String:
	return "Jump to Label"


static func category() -> String:
	return "Logic"


func summary() -> String:
	return "Jump to Label: %s" % (label_name if label_name != "" else "(unnamed)")


func execute(_ctx: MEContext) -> void:
	if label_name == "":
		return
	# The interpreter picks this up after the command returns.
	_ctx.jump_request = label_name
