@tool
class_name MESetDirectionCommand
extends MECommand
## Turns a character to face a direction. Delegates to the `"set_direction"`
## handler — your game knows its own sprite conventions.

enum Target { PLAYER, EVENT, CUSTOM }

## Which character turns. Custom resolves [member target_path] from the event.
@export var target: Target = Target.PLAYER

## NodePath relative to the event (e.g. `../Shopkeeper`). Used when Custom.
@export var target_path: NodePath = ""

@export_enum("Down", "Left", "Right", "Up") var direction: String = "Down"


func command_name() -> String:
	return "Set Direction"


static func category() -> String:
	return "Movement"


func summary() -> String:
	var target_name: String = ["Player", "Event", str(target_path) if str(target_path) != "" else "Custom"][target]
	return "Face %s → %s" % [target_name, direction]


func execute(_ctx: MEContext) -> void:
	_ctx.runtime.call_handler("set_direction", _ctx, self)
