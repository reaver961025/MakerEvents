@tool
class_name MECommentCommand
extends MECommand
## A comment: does nothing at runtime, keeps your events readable.

@export_multiline var text: String = ""


func command_name() -> String:
	return "Comment"


static func category() -> String:
	return "Logic"


func summary() -> String:
	var first_line := text.split("\n")[0] if text != "" else "(empty)"
	return "Comment: %s" % first_line


func execute(_ctx: MEContext) -> void:
	pass
