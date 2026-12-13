@tool
class_name MESelfSwitchCondition
extends MECondition
## Page condition on this event's own local switch A–D.
## Self switches belong to a single event (the classic RPG Maker chest pattern:
## page 1 has `Self switch A is OFF`, page 2 has `Self switch A is ON`).

## Local switch letter. A, B, C or D.
@export_enum("A", "B", "C", "D") var self_switch: String = "A"

## Expected local switch state.
@export var expected: bool = true


func condition_name() -> String:
	return "Self Switch"


func summary() -> String:
	return "Self switch %s is %s" % [self_switch, "ON" if expected else "OFF"]


func matches(_ctx: MEContext) -> bool:
	if _ctx == null or _ctx.runtime == null or _ctx.event == null:
		return false
	return _ctx.runtime.get_self_switch(_ctx.event_key(), self_switch) == expected
