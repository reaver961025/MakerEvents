@tool
class_name MECallCommonEventCommand
extends MECommand
## Calls a common event by name and waits for its command list to finish.
## Self switches inside the common event belong to the *calling* event
## (its context is reused), as in RPG Maker MV.
##
## v2.0.0: the call may pass [member arguments] (readable inside the common
## event as `ctx.vars["arg0"]`, `ctx.vars["args"]`, through Set Local Var's
## Global Variable source, or any custom command) and capture a return value
## into [member return_variable] (the called page writes `ctx.vars["return"]`,
## e.g. with the method command or a custom command).

## Name of the common event page (see the Common Events editor in the dock's
## header menu, stored in `res://maker_events_common_events.tres` by default).
@export var common_event_name: String = ""

## Arguments passed to the common event (JSON-shaped values).
@export var arguments: Array = []

## Global variable that receives the common event's return value (the called
## page sets `ctx.vars["return"]`). "" = no return captured.
@export var return_variable: String = ""


func command_name() -> String:
	return "Call Common Event"


static func category() -> String:
	return "Logic"


func summary() -> String:
	var base := "Call Common Event: %s" % (common_event_name if common_event_name != "" else "?")
	if arguments.size() > 0:
		base += " (%d arg%s)" % [arguments.size(), "s" if arguments.size() > 1 else ""]
	if return_variable != "":
		base += " → [%s]" % return_variable
	return base


func execute(_ctx: MEContext) -> void:
	if common_event_name == "" or _ctx.runtime == null:
		return
	var page: MEEventPage = _ctx.runtime.find_common_event(common_event_name)
	if page == null:
		push_warning("MakerEvents: common event '%s' not found — skipped." % common_event_name)
		return
	if page.commands.is_empty():
		return
	# Expose arguments to the called page (arg0..argN plus the whole array).
	for i in arguments.size():
		_ctx.vars["arg%d" % i] = arguments[i]
	if not arguments.is_empty():
		_ctx.vars["args"] = arguments
	await _ctx.runtime.run_command_list(page.commands, _ctx)
	# The called page may leave a return value in ctx.vars["return"].
	if return_variable != "" and _ctx.vars.has("return"):
		_ctx.runtime.set_variable(return_variable, _ctx.vars["return"])
