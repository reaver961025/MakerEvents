@tool
extends EditorPlugin
## MakerEvents editor plugin.
##
## Registers:
## - the `MakerEvents` autoload (runtime state + interpreter)
## - the `MEEvent` custom node type
## - the MakerEvents section: a full bottom-panel editor (Dialogic 2 style)
##   with tabs for the event editor, common events, the switches/variables
##   database and settings
## - the inspector button on MEEvent nodes
## - the MakerEvents project settings
## - tool menu entries (open the section, switches & variables database)

const ADDON_DIR := "res://addons/maker_events"
const RUNTIME_PATH := ADDON_DIR + "/runtime/maker_runtime.gd"
const EVENT_SCRIPT_PATH := ADDON_DIR + "/runtime/maker_event.gd"
const EVENT_ICON_PATH := ADDON_DIR + "/icons/event.svg"

var _panel: MEEditorPanel
var _inspector: MEInspectorPlugin
var _open_menu_item: String = ""
var _globals_menu_item: String = ""


func _enable_plugin() -> void:
	if not ProjectSettings.has_setting("autoload/MakerEvents"):
		add_autoload_singleton("MakerEvents", RUNTIME_PATH)


func _disable_plugin() -> void:
	if ProjectSettings.has_setting("autoload/MakerEvents"):
		remove_autoload_singleton("MakerEvents")


func _enter_tree() -> void:
	_register_project_settings()

	# The event node type, creatable from the "Create Node" dialog.
	var event_script := load(EVENT_SCRIPT_PATH)
	var icon := load(EVENT_ICON_PATH) if ResourceLoader.exists(EVENT_ICON_PATH) else null
	add_custom_type("MEEvent", "Area2D", event_script, icon)

	# The MakerEvents section: a dedicated, themed bottom panel editor
	# (Dialogic 2 style) instead of a dock — everything lives in one place.
	_panel = MEEditorPanel.new()
	_panel.setup(get_undo_redo(), self)
	add_control_to_bottom_panel(_panel, "MakerEvents")

	# The inspector button.
	_inspector = MEInspectorPlugin.new()
	_inspector.open_requested.connect(_on_open_requested)
	add_inspector_plugin(_inspector)

	# Tool menu.
	_open_menu_item = "MakerEvents: Open Editor"
	add_tool_menu_item(_open_menu_item, _open_editor)
	_globals_menu_item = "MakerEvents: Switches & Variables…"
	add_tool_menu_item(_globals_menu_item, _open_globals)

	# Documentation screenshot automation (see me_screenshot_hook.gd).
	if OS.get_environment("ME_SHOTS") != "":
		var hook := load(ADDON_DIR + "/editor/me_screenshot_hook.gd")
		if hook != null:
			hook.run(self, _panel)


func _exit_tree() -> void:
	if _open_menu_item != "":
		remove_tool_menu_item(_open_menu_item)
		_open_menu_item = ""
	if _globals_menu_item != "":
		remove_tool_menu_item(_globals_menu_item)
		_globals_menu_item = ""
	if _inspector != null:
		remove_inspector_plugin(_inspector)
		_inspector = null
	if _panel != null:
		remove_control_from_bottom_panel(_panel)
		_panel.queue_free()
		_panel = null
	remove_custom_type("MEEvent")


func _handles(object: Object) -> bool:
	return object is MEEvent


func _edit(object: Object) -> void:
	# Scene selection changed: follow MEEvents while "Follow selection" is on.
	if object is MEEvent and _panel != null and _panel.wants_auto_follow():
		_panel.open_event(object)


func _make_visible(visible: bool) -> void:
	if not visible and _panel != null:
		_panel.handle_scene_changed()


func _on_open_requested(event: Node) -> void:
	if event.event_id == "" and not event.scene_file_path.is_empty():
		var generated := "ev_%08x" % (randi() << 16 | randi() & 0xFFFF)
		if _panel.undo != null:
			_panel.undo.create_action("MakerEvents: assign event id")
			_panel.undo.add_do_property(event, "event_id", generated)
			_panel.undo.add_undo_property(event, "event_id", event.event_id)
			_panel.undo.commit_action()
		else:
			event.event_id = generated
	_panel.open_event(event)
	make_bottom_panel_item_visible(_panel)


func _open_editor() -> void:
	make_bottom_panel_item_visible(_panel)


func _open_globals() -> void:
	_panel.open_tab(MEEditorPanel.TAB_GLOBALS)
	make_bottom_panel_item_visible(_panel)


## Registers the addon's project settings with sensible defaults and nice
## editor hints so they show up in Project Settings > MakerEvents.
func _register_project_settings() -> void:
	if not ProjectSettings.has_setting("maker_events/input/interact_action"):
		ProjectSettings.set_setting("maker_events/input/interact_action", "interact")
		ProjectSettings.add_property_info({
			"name": "maker_events/input/interact_action",
			"type": TYPE_STRING,
			"hint": PROPERTY_HINT_NONE,
			"hint_string": "",
		})
	if not ProjectSettings.has_setting("maker_events/common_events_path"):
		ProjectSettings.set_setting("maker_events/common_events_path", "res://maker_events_common_events.tres")
		ProjectSettings.add_property_info({
			"name": "maker_events/common_events_path",
			"type": TYPE_STRING,
			"hint": PROPERTY_HINT_FILE,
			"hint_string": "*.tres",
		})
	if not ProjectSettings.has_setting("maker_events/globals_path"):
		ProjectSettings.set_setting("maker_events/globals_path", "res://maker_events_globals.tres")
		ProjectSettings.add_property_info({
			"name": "maker_events/globals_path",
			"type": TYPE_STRING,
			"hint": PROPERTY_HINT_FILE,
			"hint_string": "*.tres",
		})
	if not ProjectSettings.has_setting("maker_events/dialogic/mirror_state"):
		ProjectSettings.set_setting("maker_events/dialogic/mirror_state", true)
		ProjectSettings.add_property_info({
			"name": "maker_events/dialogic/mirror_state",
			"type": TYPE_BOOL,
			"hint": PROPERTY_HINT_NONE,
			"hint_string": "",
		})
	if not ProjectSettings.has_setting("maker_events/dialogue/provider"):
		ProjectSettings.set_setting("maker_events/dialogue/provider", "auto")
		ProjectSettings.add_property_info({
			"name": "maker_events/dialogue/provider",
			"type": TYPE_STRING,
			"hint": PROPERTY_HINT_ENUM,
			"hint_string": "auto,dialogic,dialogue_manager,builtin",
		})
	if not ProjectSettings.has_setting("maker_events/runtime/default_handlers"):
		ProjectSettings.set_setting("maker_events/runtime/default_handlers", true)
		ProjectSettings.add_property_info({
			"name": "maker_events/runtime/default_handlers",
			"type": TYPE_BOOL,
			"hint": PROPERTY_HINT_NONE,
			"hint_string": "",
		})
	if not ProjectSettings.has_setting("maker_events/dialogue/choice_variable"):
		ProjectSettings.set_setting("maker_events/dialogue/choice_variable", "choice")
		ProjectSettings.add_property_info({
			"name": "maker_events/dialogue/choice_variable",
			"type": TYPE_STRING,
			"hint": PROPERTY_HINT_NONE,
			"hint_string": "",
		})
	if not ProjectSettings.has_setting("maker_events/dialogue/dm_register_context"):
		ProjectSettings.set_setting("maker_events/dialogue/dm_register_context", true)
		ProjectSettings.add_property_info({
			"name": "maker_events/dialogue/dm_register_context",
			"type": TYPE_BOOL,
			"hint": PROPERTY_HINT_NONE,
			"hint_string": "",
		})
