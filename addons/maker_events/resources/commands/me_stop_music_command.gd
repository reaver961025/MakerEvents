@tool
class_name MEStopMusicCommand
extends MECommand
## Stops event music. Delegates to the `"stop_music"` handler.

@export var fade: float = 0.5

## When true the event waits until the fade completes.
@export var wait_for_end: bool = false


func command_name() -> String:
	return "Stop Music"


static func category() -> String:
	return "Audio"


func summary() -> String:
	return "Stop Music (%.1f s)%s" % [fade, " [wait]" if wait_for_end else ""]


func execute(_ctx: MEContext) -> void:
	if wait_for_end:
		await _ctx.runtime.call_handler("stop_music", _ctx, self)
	else:
		_ctx.runtime.call_handler("stop_music", _ctx, self)
