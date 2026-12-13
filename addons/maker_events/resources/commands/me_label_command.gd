@tool
class_name MELabelCommand
extends MECommand
## Marks a jump destination inside the same command list (MV "Label").
## Does nothing by itself; pair it with `MEJumpLabelCommand`.

@export var label_name: String = ""


func command_name() -> String:
	return "Label"


static func category() -> String:
	return "Logic"


func summary() -> String:
	return "Label: %s" % (label_name if label_name != "" else "(unnamed)")


func execute(_ctx: MEContext) -> void:
	pass
