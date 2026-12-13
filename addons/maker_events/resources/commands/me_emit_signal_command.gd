@tool
class_name MEEmitSignalCommand
extends MECommand
## Emits `MakerEvents.custom_signal(name, args)` so the rest of your game can
## react to event progress without being coupled to the event node.
## Fire-and-forget: the event continues immediately.

@export var signal_name: String = ""

@export var arguments: Array = []


func command_name() -> String:
	return "Emit Signal"


static func category() -> String:
	return "Advanced"


func summary() -> String:
	return "Emit Signal: \"%s\" (%d args)" % [signal_name if signal_name != "" else "?", arguments.size()]


func execute(_ctx: MEContext) -> void:
	if signal_name == "" or _ctx.runtime == null:
		return
	_ctx.runtime.custom_signal.emit(signal_name, arguments)
