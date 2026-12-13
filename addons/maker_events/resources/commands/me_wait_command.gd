@tool
class_name MEWaitCommand
extends MECommand
## Pauses the event for a number of seconds (the world keeps running unless
## your game pauses it differently).

@export var seconds: float = 1.0


func command_name() -> String:
	return "Wait"


static func category() -> String:
	return "Logic"


func summary() -> String:
	return "Wait %.2f s" % seconds


func execute(_ctx: MEContext) -> void:
	if _ctx.event == null or seconds <= 0.0:
		return
	await _ctx.event.get_tree().create_timer(seconds).timeout
