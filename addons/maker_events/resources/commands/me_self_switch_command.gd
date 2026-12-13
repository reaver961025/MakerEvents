@tool
class_name MESelfSwitchCommand
extends MECommand
## Changes this event's own local switch A–D (the RPG Maker chest pattern:
## page 1 finishes with `Self switch A = ON`, page 2 shows itself when
## `Self switch A` is ON).

enum Mode { ON, OFF, TOGGLE }

@export_enum("A", "B", "C", "D") var self_switch: String = "A"

@export_enum("ON", "OFF", "Toggle") var mode: String = "ON"


func command_name() -> String:
	return "Self Switch"


static func category() -> String:
	return "State"


func summary() -> String:
	return "Self switch %s = %s" % [self_switch, mode]


func execute(_ctx: MEContext) -> void:
	if _ctx.runtime == null or _ctx.event == null:
		return
	var key: String = _ctx.event_key()
	match mode:
		"ON":
			_ctx.runtime.set_self_switch(key, self_switch, true)
		"OFF":
			_ctx.runtime.set_self_switch(key, self_switch, false)
		"Toggle":
			var current: bool = _ctx.runtime.get_self_switch(key, self_switch)
			_ctx.runtime.set_self_switch(key, self_switch, not current)
