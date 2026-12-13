@tool
class_name MESwitchCondition
extends MECondition
## Page condition on a global switch (e.g. `gate_open is ON`).

@export var switch_name: String = "":
	set(value):
		switch_name = value
		if Engine.is_editor_hint() and value != "":
			MEEditorUtil.ensure_global_switch(value)

## Expected switch state.
@export var expected: bool = true


func condition_name() -> String:
	return "Switch"


func summary() -> String:
	return "Switch [%s] is %s" % [switch_name if switch_name != "" else "?" , "ON" if expected else "OFF"]


func matches(_ctx: MEContext) -> bool:
	if switch_name == "" or _ctx == null or _ctx.runtime == null:
		return false
	return _ctx.runtime.get_switch(switch_name) == expected
