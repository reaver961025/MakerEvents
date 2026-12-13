@tool
class_name MEInspectorPlugin
extends EditorInspectorPlugin
## Adds an "Open in MakerEvents Editor" button to every MEEvent node.

signal open_requested(event: Node)

const EVENT_ICON_PATH := "res://addons/maker_events/icons/event.svg"


func _can_handle(object: Object) -> bool:
	return object is MEEvent


func _parse_begin(_object: Object) -> void:
	var button := Button.new()
	button.text = "Open in MakerEvents Editor"
	button.icon = load(EVENT_ICON_PATH) if ResourceLoader.exists(EVENT_ICON_PATH) else null
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(_on_open_pressed.bind(_object))
	add_custom_control(button)


func _on_open_pressed(event: Node) -> void:
	open_requested.emit(event)
