@tool
class_name MEShowTimelineCommand
extends MECommand
## Runs a Dialogic 2 timeline and waits for it to finish.
##
## This is MakerEvents' dialogue command: the timeline is a real `.dtl` file
## in your project (by default under `res://dialogic/timelines/`), edited
## inline from the MakerEvents dock. It runs through `Dialogic.start()` and
## the interpreter awaits `Dialogic.timeline_ended`.
##
## If Dialogic is not installed the command falls back to whatever handler
## you registered under `"show_timeline"` — and if none exists, it is skipped
## with a clear warning instead of crashing.

## Path of the timeline file. Use the dock's timeline browser / inline editor
## to create it, or point it at an existing Dialogic timeline.
@export_file("*.dtl") var timeline_path: String = ""

## When false, the timeline starts but the event does not wait for it to end
## (useful from Parallel Process pages: "ambient" dialogue).
@export var wait_for_end: bool = true


func command_name() -> String:
	return "Show Timeline"


static func category() -> String:
	return "Message"


func summary() -> String:
	if timeline_path == "":
		return "Show Timeline (no timeline selected)"
	return "Show Timeline: %s" % timeline_path.get_file().trim_suffix(".dtl")


func execute(_ctx: MEContext) -> void:
	if timeline_path == "":
		push_warning("MakerEvents: Show Timeline command has no timeline assigned — skipped.")
		return
	if wait_for_end:
		await _ctx.runtime.run_timeline(timeline_path)
	else:
		_ctx.runtime.run_timeline(timeline_path)
