@tool
class_name MEMovePlayerCommand
extends MECommand
## Moves the player. Delegates to the `"move_player"` handler — your game
## implements the movement itself (pathfinding, tween, cutscene walk…), so
## the event system never fights your controller.

## Map-local destination in pixels.
@export var target_position: Vector2 = Vector2.ZERO

## Facing applied when the walk ends (down/left/right/up, MV style).
@export_enum("Keep", "Down", "Left", "Right", "Up") var facing: String = "Keep"

## Teleport instantly instead of walking (still through your handler).
@export var teleport: bool = false

## When false the event continues without waiting for the walk to finish.
@export var wait_for_end: bool = true


func command_name() -> String:
	return "Move Player"


static func category() -> String:
	return "Movement"


func summary() -> String:
	var verb := "Teleport" if teleport else "Move"
	var suffix := "" if wait_for_end else " [no wait]"
	return "%s Player → %s%s%s" % [verb, target_position, "" if facing == "Keep" else " facing %s" % facing, suffix]


func execute(_ctx: MEContext) -> void:
	if wait_for_end:
		await _ctx.runtime.call_handler("move_player", _ctx, self)
	else:
		_ctx.runtime.call_handler("move_player", _ctx, self)
