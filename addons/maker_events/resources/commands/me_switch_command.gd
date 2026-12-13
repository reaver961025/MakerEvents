@tool
class_name MESwitchCommand
extends MECommand
## Changes a global switch: ON, OFF or Toggle (shared across the whole game).

enum Mode { ON, OFF, TOGGLE }

@export var switch_name: String = "":
	set(value):
		switch_name = value
		if Engine.is_editor_hint() and value != "":
			MEEditorUtil.ensure_global_switch(value)

@export_enum("ON", "OFF", "Toggle") var mode: String = "ON"


func command_name() -> String:
	return "Switch"


static func category() -> String:
	return "State"


func summary() -> String:
	return "Switch [%s] = %s" % [switch_name if switch_name != "" else "?", mode]


func execute(_ctx: MEContext) -> void:
	if switch_name == "" or _ctx.runtime == null:
		return
	match mode:
		"ON":
			_ctx.runtime.set_switch(switch_name, true)
		"OFF":
			_ctx.runtime.set_switch(switch_name, false)
		"Toggle":
			_ctx.runtime.set_switch(switch_name, not _ctx.runtime.get_switch(switch_name))
