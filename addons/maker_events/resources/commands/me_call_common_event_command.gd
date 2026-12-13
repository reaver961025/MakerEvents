@tool
class_name MECallCommonEventCommand
extends MECommand
## Calls a common event by name and waits for its command list to finish.
## Self switches inside the common event belong to the *calling* event
## (its context is reused), as in RPG Maker MV.

## Name of the common event page (see the Common Events editor in the dock's
## header menu, stored in `res://maker_events_common_events.tres` by default).
@export var common_event_name: String = ""


func command_name() -> String:
	return "Call Common Event"


static func category() -> String:
	return "Logic"


func summary() -> String:
	return "Call Common Event: %s" % (common_event_name if common_event_name != "" else "?")


func execute(_ctx: MEContext) -> void:
	if common_event_name == "" or _ctx.runtime == null:
		return
	var page: MEEventPage = _ctx.runtime.find_common_event(common_event_name)
	if page == null:
		push_warning("MakerEvents: common event '%s' not found — skipped." % common_event_name)
		return
	if page.commands.is_empty():
		return
	await _ctx.runtime.run_command_list(page.commands, _ctx)
