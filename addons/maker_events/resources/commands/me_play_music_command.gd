@tool
class_name MEPlayMusicCommand
extends MECommand
## Starts (or crossfades to) event music. Delegates to the `"play_music"`
## handler — your game decides what "playing music" means.

@export var stream: AudioStream = null

@export var volume_db: float = 0.0

## Fade-in duration in seconds (informational: your handler implements it).
@export var fade: float = 0.0

## Tells the handler whether it may pause/reduck the game's own music.
@export var pause_game_music: bool = true

## When true the event waits until the music finishes (short jingles).
@export var wait_for_end: bool = false


func command_name() -> String:
	return "Play Music"


static func category() -> String:
	return "Audio"


func summary() -> String:
	var name := stream.resource_path.get_file() if stream != null else "(no stream)"
	return "Play Music: %s%s" % [name, " [wait]" if wait_for_end else ""]


func execute(_ctx: MEContext) -> void:
	if stream == null:
		return
	if wait_for_end:
		await _ctx.runtime.call_handler("play_music", _ctx, self)
	else:
		_ctx.runtime.call_handler("play_music", _ctx, self)
