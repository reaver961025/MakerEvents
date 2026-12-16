@tool
class_name METintScreenCommand
extends MECommand
## Persistent screen tint (MV "Tint Screen"). Unlike the fade/flash of
## MEScreenCommand, the tint stays until another tint (or `clear`) replaces
## it. Delegates to the `"tint_screen"` handler; the default implementation
## multiplies a full-screen ColorRect (night, sunset, poison…).

enum Mode { TINT, CLEAR }

@export var mode: Mode = Mode.TINT

## Tint color (mode TINT). White = no tint.
@export_color_no_alpha var color: Color = Color(1.0, 0.82, 0.62)

## Blend duration in seconds (0 = instant).
@export_range(0.0, 10.0, 0.05) var duration: float = 0.8


func command_name() -> String:
	return "Tint Screen"


static func category() -> String:
	return "Scene"


func summary() -> String:
	if mode == Mode.CLEAR:
		return "Tint Screen: clear%s" % (" (%.2fs)" % duration if duration > 0.0 else "")
	return "Tint Screen %s%s" % [color.to_html(false), " (%.2fs)" % duration if duration > 0.0 else ""]


func execute(_ctx: MEContext) -> void:
	if _ctx.runtime == null:
		return
	_ctx.runtime.call_handler("tint_screen", _ctx, self)
