@tool
class_name MEMethodCondition
extends MECondition
## Page condition backed by your own code — the plug & play escape hatch.
##
## The condition calls a method on any node in your scene (relative to the
## event, or absolute) and uses its return value as the result. The method
## receives the [MEContext] as its only argument, so you can read switches,
## variables or anything else from your game.

enum Target { EVENT, PLAYER, CUSTOM }

## Which node the method is called on. `Custom` uses [member target_path].
@export var target: Target = Target.EVENT

## NodePath relative to the event (e.g. `../HUD`). Used when target is Custom.
@export var target_path: NodePath = ""

## Method name. It should return bool (or any Variant; truthy = match).
## It receives the MEContext as its only parameter.
@export var method: String = ""

## Extra arguments appended after the context argument.
@export var arguments: Array = []

## Inverts the result, like `!` in front of your method.
@export var invert: bool = false


func condition_name() -> String:
	return "Method"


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


func summary() -> String:
	if method == "":
		return "Method (not configured)"
	var target_name: String = ["Event", "Player", str(target_path) if str(target_path) != "" else "Custom"][target]
	return "%s call %s(%s)%s" % [target_name, method, "ctx, ..." if arguments.size() > 0 else "ctx", " [!]" if invert else ""]


func matches(_ctx: MEContext) -> bool:
	if method == "" or _ctx == null:
		return false
	var node := _resolve_node(_ctx)
	if node == null or not node.has_method(method):
		return false
	var args: Array = [_ctx] + arguments
	var result: Variant = node.callv(method, args)
	if invert:
		return not (result if result is bool else (result != null and result != 0 and result != ""))
	return result if result is bool else (result != null and result != 0 and result != "")
