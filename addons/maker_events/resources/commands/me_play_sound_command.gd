@tool
class_name MEPlaySoundCommand
extends MECommand
## Plays a sound effect once. Delegates to the `"play_sound"` handler —
## your game decides how sounds are played (buses, pooling, positional…).

## Register it once in your game:
## [codeblock]
## MakerEvents.register_handler("play_sound", func(ctx, cmd):
##     var p := AudioStreamPlayer.new()
##     p.stream = cmd.stream
##     p.volume_db = cmd.volume_db
##     ctx.event.add_child(p)
##     p.play()
##     if cmd.wait_for_end:
##         await p.finished
##         p.queue_free())
## [/codeblock]

@export var stream: AudioStream = null

@export var volume_db: float = 0.0

@export_range(-4.0, 4.0) var pitch: float = 1.0

@export var bus: String = "Master"

## When true the event waits until the sound finishes playing.
@export var wait_for_end: bool = false


func command_name() -> String:
	return "Play Sound"


static func category() -> String:
	return "Audio"


func summary() -> String:
	var name := stream.resource_path.get_file() if stream != null else "(no stream)"
	var suffix := " [wait]" if wait_for_end else ""
	return "Play Sound: %s%s" % [name, suffix]


func execute(_ctx: MEContext) -> void:
	if stream == null:
		return
	if wait_for_end:
		await _ctx.runtime.call_handler("play_sound", _ctx, self)
	else:
		_ctx.runtime.call_handler("play_sound", _ctx, self)
