@tool
class_name MEScreenCommand
extends MECommand
## Screen effects: fade out / fade in / flash / shake. Delegates to the
## `"screen_effect"` handler — your game renders the effect however it wants
## (CanvasLayer, shader, your camera rig…).

enum Effect { FADE_OUT, FADE_IN, FLASH, SHAKE }

@export var effect: Effect = Effect.FADE_OUT

## Color for fades and flashes.
@export_color_no_alpha var color: Color = Color.BLACK

## Effect duration in seconds.
@export_range(0.0, 10.0, 0.05) var duration: float = 0.5

## Shake strength in pixels (SHAKE only).
@export var strength: float = 4.0

## When false the event continues while the effect plays.
@export var wait_for_end: bool = true


func command_name() -> String:
	return "Screen Effect"


static func category() -> String:
	return "Scene"


func summary() -> String:
	var effect_name: String = ["Fade Out", "Fade In", "Flash", "Shake"][effect]
	var suffix := "" if wait_for_end else " [no wait]"
	return "%s (%.2f s)%s" % [effect_name, duration, suffix]


func execute(_ctx: MEContext) -> void:
	if wait_for_end:
		await _ctx.runtime.call_handler("screen_effect", _ctx, self)
	else:
		_ctx.runtime.call_handler("screen_effect", _ctx, self)
