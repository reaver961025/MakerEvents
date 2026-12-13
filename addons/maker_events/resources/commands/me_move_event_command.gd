@tool
class_name MEMoveEventCommand
extends MECommand
## Moves any node (another event, an NPC, a door…). Delegates to the
## `"move_event"` handler.

## NodePath of the node to move, relative to the event. Empty = this event.
@export var target_path: NodePath = ""

## Map-local destination in pixels.
@export var target_position: Vector2 = Vector2.ZERO

## Teleport instantly instead of walking (still through your handler).
@export var teleport: bool = false

## When false the event continues without waiting for the move to finish.
@export var wait_for_end: bool = true


func command_name() -> String:
	return "Move Event"


static func category() -> String:
	return "Movement"


func summary() -> String:
	var who := "This Event" if str(target_path) == "" else str(target_path)
	var verb := "Teleport" if teleport else "Move"
	var suffix := "" if wait_for_end else " [no wait]"
	return "%s %s → %s%s" % [verb, who, target_position, suffix]


func _resolve_node(_ctx: MEContext) -> Node:
	if str(target_path) == "":
		return _ctx.event
	return _ctx.event.get_node_or_null(target_path)


func execute(_ctx: MEContext) -> void:
	if _resolve_node(_ctx) == null:
		push_warning("MakerEvents: Move Event target '%s' not found — skipped." % str(target_path))
		return
	if wait_for_end:
		await _ctx.runtime.call_handler("move_event", _ctx, self)
	else:
		_ctx.runtime.call_handler("move_event", _ctx, self)
