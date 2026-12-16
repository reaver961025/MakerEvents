@tool
class_name MEShowPictureCommand
extends MECommand
## Shows a picture on screen (MV "Show Picture"). Delegates to the
## `"show_picture"` handler; the default implementation keeps a small
## picture registry on a CanvasLayer (z = 80) with origin-center placement,
## scale and opacity. Hide with MEShowPictureCommand's `hide` mode or the
## Hide Picture command.

## Picture number slot (MV style): showing another picture with the same
## number replaces it.
@export_range(1, 100) var number: int = 1

## The image to show. Hide mode ignores this.
@export var texture: Texture2D = null

## Screen-center position in pixels.
@export var position: Vector2 = Vector2(160, 90)

## Scale multiplier (1 = original size).
@export_range(0.01, 16.0, 0.01) var scale: float = 1.0

## Opacity (0-1).
@export_range(0.0, 1.0, 0.01) var opacity: float = 1.0


func command_name() -> String:
	return "Show Picture"


static func category() -> String:
	return "Scene"


func summary() -> String:
	return "Show Picture #%d at %s ×%.2f %d%%" % [number, position, scale, int(opacity * 100)]


func execute(_ctx: MEContext) -> void:
	if _ctx.runtime == null:
		return
	_ctx.runtime.call_handler("show_picture", _ctx, self)
