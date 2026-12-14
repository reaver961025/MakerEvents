@tool
class_name MESettingsTab
extends VBoxContainer
## Settings view of the MakerEvents section: the plugin's project settings,
## the Dialogic 2 integration status and plugin info — everything that used to
## be scattered (Project Settings, tool menu dialogs) in one dedicated place.

var _interact_edit: LineEdit
var _common_path_edit: LineEdit
var _globals_path_edit: LineEdit
var _mirror_check: CheckBox
var _status_box: VBoxContainer


func _init() -> void:
	name = "SettingsTab"
	add_theme_constant_override("separation", 8)

	var columns := HBoxContainer.new()
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	columns.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 10)
	add_child(columns)

	# --- Left: project settings ---
	var left := METheme.make_section(columns, "PROJECT SETTINGS", METheme.ACCENT)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_vertical = Control.SIZE_EXPAND_FILL

	left.add_child(_make_hint("Input action fired when the player interacts with an event:"))
	_interact_edit = LineEdit.new()
	_interact_edit.text = _setting("maker_events/input/interact_action", "interact")
	_interact_edit.text_submitted.connect(_save_setting.bind("maker_events/input/interact_action"))
	left.add_child(_interact_edit)

	left.add_child(_make_hint("Common events resource (.tres):"))
	_common_path_edit = LineEdit.new()
	_common_path_edit.text = _setting("maker_events/common_events_path", MEEditorUtil.DEFAULT_COMMON_PATH)
	_common_path_edit.text_submitted.connect(_save_setting.bind("maker_events/common_events_path"))
	left.add_child(_common_path_edit)

	left.add_child(_make_hint("Globals database resource (.tres):"))
	_globals_path_edit = LineEdit.new()
	_globals_path_edit.text = _setting("maker_events/globals_path", MEEditorUtil.DEFAULT_GLOBALS_PATH)
	_globals_path_edit.text_submitted.connect(_save_setting.bind("maker_events/globals_path"))
	left.add_child(_globals_path_edit)

	left.add_child(_make_hint("Mirror switches/variables into Dialogic's VAR subsystem:"))
	_mirror_check = CheckBox.new()
	_mirror_check.text = "enabled  (Dialogic sees {me_switch_name} variables)"
	_mirror_check.button_pressed = bool(ProjectSettings.get_setting("maker_events/dialogic/mirror_state", true))
	_mirror_check.toggled.connect(_save_mirror)
	left.add_child(_mirror_check)

	var open_row := HBoxContainer.new()
	open_row.add_theme_constant_override("separation", 6)
	var open_btn := Button.new()
	open_btn.text = "Open Project Settings"
	open_btn.tooltip_text = "Project → Project Settings → MakerEvents"
	open_btn.focus_mode = Control.FOCUS_NONE
	open_btn.pressed.connect(func() -> void:
		EditorInterface.set_main_screen_editor("2D")
		EditorInterface.get_base_control().get_window().request_attention())
	open_row.add_child(open_btn)
	left.add_child(open_row)

	# --- Right: integration status + about ---
	var right := METheme.make_section(columns, "INTEGRATION STATUS", METheme.SUCCESS)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_status_box = right
	var about := METheme.make_section(columns, "ABOUT", METheme.HIGHLIGHT)
	about.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_build_about(about)
	_refresh_status()


func _make_hint(text: String) -> Label:
	var hint := Label.new()
	hint.text = text
	hint.modulate = Color(1, 1, 1, 0.55)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return hint


func _setting(key: String, fallback: Variant) -> Variant:
	return ProjectSettings.get_setting(key, fallback)


func _save_setting(value: String, key: String) -> void:
	ProjectSettings.set_setting(key, value)
	ProjectSettings.save()


func _save_mirror(on: bool) -> void:
	ProjectSettings.set_setting("maker_events/dialogic/mirror_state", on)
	ProjectSettings.save()


func _refresh_status() -> void:
	_clear_children(_status_box)
	_status_row(_status_box, "Dialogic 2", "installed — timelines & characters available" if MEEditorUtil.dialogic_installed() else "not installed (optional)", MEEditorUtil.dialogic_installed())
	var timelines := MEEditorUtil.timeline_identifiers().size() if MEEditorUtil.dialogic_installed() else 0
	_status_row(_status_box, "Timelines", str(timelines), timelines > 0)
	var characters := MEEditorUtil.character_names().size() if MEEditorUtil.dialogic_installed() else 0
	_status_row(_status_box, "Dialogic characters", str(characters), characters > 0)
	var globals := MEEditorUtil.load_globals()
	var switches: int = globals.switches.size() if globals != null else 0
	var variables: int = globals.variables.size() if globals != null else 0
	_status_row(_status_box, "Global switches / variables", "%d / %d" % [switches, variables], switches + variables > 0)
	var common := MEEditorUtil.load_common_events()
	var commons: int = common.events.size() if common != null else 0
	_status_row(_status_box, "Common events", str(commons), commons > 0)


func _status_row(parent: Control, label_text: String, value: String, ok: bool) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var dot := Label.new()
	dot.text = "●"
	dot.modulate = METheme.SUCCESS if ok else Color(1, 1, 1, 0.35)
	row.add_child(dot)
	var label := Label.new()
	label.text = label_text
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var value_label := Label.new()
	value_label.text = value
	value_label.modulate = Color(1, 1, 1, 0.7)
	row.add_child(value_label)
	parent.add_child(row)


func _build_about(parent: VBoxContainer) -> void:
	var version := Label.new()
	version.text = "MakerEvents 1.1.0 — RPG Maker MV-style events for Godot 4.7+"
	version.modulate = Color(1, 1, 1, 0.7)
	version.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(version)
	var body := Label.new()
	body.text = "100 % resource-based and plug & play: events with pages, conditions, switches, variables and a command list, with deep Dialogic 2 integration. Your game decides how every action executes via registered handlers."
	body.modulate = Color(1, 1, 1, 0.5)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(body)
	var repo := LinkButton.new()
	repo.text = "github.com/reaver961025/MakerEvents"
	repo.uri = "https://github.com/reaver961025/MakerEvents"
	parent.add_child(repo)
	var docs := LinkButton.new()
	docs.text = "docs/ARCHITECTURE.md — how the layers fit together"
	docs.uri = "https://github.com/reaver961025/MakerEvents/blob/main/docs/ARCHITECTURE.md"
	parent.add_child(docs)


func _clear_children(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()
