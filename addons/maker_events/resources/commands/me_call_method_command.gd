@tool
class_name MECallMethodCommand
extends MECommand
## Calls a method on any node — the plug & play escape hatch for commands.
##
## The method receives the [MEContext] as its first argument plus any extra
## [member arguments]. If the method is a coroutine (contains `await`), the
## interpreter waits for it, so your gameplay code can take as long as it
## needs: walk the player somewhere, animate, play your own cutscenes…

enum Target { EVENT, PLAYER, CUSTOM }

## Which node the method is called on. `Custom` resolves [member target_path]
## relative to the event node.
@export var target: Target = Target.EVENT

## NodePath relative to the event (e.g. `../Door`). Used when target is Custom.
@export var target_path: NodePath = ""

## Method name. It receives (ctx, …arguments).
@export var method: String = ""

## Extra arguments passed after the context.
@export var arguments: Array = []


func command_name() -> String:
	return "Call Method"


static func category() -> String:
	return "Advanced"


func summary() -> String:
	if method == "":
		return "Call Method (not configured)"
	var target_name: String = ["Event", "Player", str(target_path) if str(target_path) != "" else "Custom"][target]
	return "Call %s.%s(%s)" % [target_name, method, "ctx, ..." if arguments.size() > 0 else "ctx"]


func _resolve_node(_ctx: MEContext) -> Node:
	match target:
		Target.EVENT:
			return _ctx.event
		Target.PLAYER:
			return _ctx.player
		Target.CUSTOM:
			if _ctx.event != null and str(target_path) != "":
				return _ctx.event.get_node_or_null(target_path)
	return null


func execute(_ctx: MEContext) -> void:
	if method == "":
		return
	var node := _resolve_node(_ctx)
	if node == null:
		push_warning("MakerEvents: Call Method '%s' — target node not found — skipped." % method)
		return
	if not node.has_method(method):
		push_warning("MakerEvents: %s has no method '%s' — command skipped." % [node.name, method])
		return
	var args: Array = [_ctx] + arguments
	await node.callv(method, args)
