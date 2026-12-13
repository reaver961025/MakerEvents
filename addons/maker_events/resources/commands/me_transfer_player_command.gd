@tool
class_name METransferPlayerCommand
extends MECommand
## Sends the player to another location — same map or another scene.
## Delegates to the `"transfer_player"` handler; the handler also decides
## how the fade looks and ends the event once the player arrives.

## Target scene (`res://…`). Empty string = current scene.
@export_file("*.tscn") var scene_path: String = ""

## Name of the arrival marker node inside the target scene (e.g. `SpawnForest`).
@export var spawn_point: String = ""

@export_enum("Keep", "Down", "Left", "Right", "Up") var facing: String = "Keep"

## Hint for your handler: apply a fade during the transfer.
@export var use_fade: bool = true

## Fade duration in seconds (informational for your handler).
@export var fade_time: float = 0.3


func command_name() -> String:
	return "Transfer Player"


static func category() -> String:
	return "Scene"


func summary() -> String:
	var where := "same map" if scene_path == "" else scene_path.get_file()
	var spawn_suffix := " @ %s" % spawn_point if spawn_point != "" else ""
	return "Transfer Player → %s%s%s" % [where, spawn_suffix, " (fade)" if use_fade else ""]


func execute(_ctx: MEContext) -> void:
	await _ctx.runtime.call_handler("transfer_player", _ctx, self)
