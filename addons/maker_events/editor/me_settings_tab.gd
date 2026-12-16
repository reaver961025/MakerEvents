@tool
class_name MESettingsTab
extends VBoxContainer
## Settings view of the MakerEvents section: the plugin's project settings,
## the dialogue provider selection, the default-handlers switch, the
## integration status (Dialogic 2 / Dialogue Manager / built-in) and plugin
## info — everything that used to be scattered in one dedicated place.

const PROVIDERS := ["auto", "dialogic", "dialogue_manager", "builtin"]

var _interact_edit: LineEdit
var _common_path_edit: LineEdit
var _globals_path_edit: LineEdit
var _mirror_check: CheckBox
var _defaults_check: CheckBox
var _provider_option: OptionButton
var _choice_var_edit: LineEdit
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

	# --- Dialogue provider ---
	left.add_child(_make_hint("Dialogue provider — which system runs dialogue:"))
	_provider_option = OptionButton.new()
	_provider_option.focus_mode = Control.FOCUS_NONE
	var current_provider: int = PROVIDERS.find(_setting("maker_events/dialogue/provider", "auto"))
	var resolved := _resolved_provider_label()
	for i in PROVIDERS.size():
		var label: String = PROVIDERS[i]
		if i == 0:
			label = "auto  (→ %s)" % resolved
		_provider_option.add_item(label, i)
	_provider_option.selected = current_provider if current_provider >= 0 else 0
	_provider_option.item_selected.connect(_save_provider)
	left.add_child(_provider_option)

	left.add_child(_make_hint("Built-in choices store the picked index in this variable:"))
	_choice_var_edit = LineEdit.new()
	_choice_var_edit.text = _setting("maker_events/dialogue/choice_variable", "choice")
	_choice_var_edit.text_submitted.connect(_save_setting.bind("maker_events/dialogue/choice_variable"))
	left.add_child(_choice_var_edit)

	left.add_child(_make_hint("Mirror switches/variables into Dialogic's VAR subsystem:"))
	_mirror_check = CheckBox.new()
	_mirror_check.text = "enabled  (Dialogic sees {me_switch_name} variables)"
	_mirror_check.button_pressed = bool(ProjectSettings.get_setting("maker_events/dialogic/mirror_state", true))
	_mirror_check.toggled.connect(_save_mirror)
	left.add_child(_mirror_check)

	# --- Default handlers ---
	left.add_child(_make_hint("Ready-made handlers for sounds, music, movement, transfers and screen effects:"))
	_defaults_check = CheckBox.new()
	_defaults_check.text = "enabled  (your own registered handlers always win)"
	_defaults_check.button_pressed = bool(ProjectSettings.get_setting("maker_events/runtime/default_handlers", true))
	_defaults_check.toggled.connect(_save_defaults)
	left.add_child(_defaults_check)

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


func _save_defaults(on: bool) -> void:
	ProjectSettings.set_setting("maker_events/runtime/default_handlers", on)
	ProjectSettings.save()


func _save_provider(index: int) -> void:
	ProjectSettings.set_setting("maker_events/dialogue/provider", PROVIDERS[index])
	ProjectSettings.save()
	_refresh_status()


## What the runtime would use right now, following the same order it does.
func _resolved_provider_label() -> String:
	if ProjectSettings.has_setting("autoload/Dialogic"):
		return "Dialogic 2"
	if ProjectSettings.has_setting("autoload/DialogueManager"):
		return "Dialogue Manager"
	return "built-in text box"


func _refresh_status() -> void:
	_clear_children(_status_box)
	var dialogic := ProjectSettings.has_setting("autoload/Dialogic")
	var dm := ProjectSettings.has_setting("autoload/DialogueManager")
	_status_row(_status_box, "Dialogic 2", "installed" if dialogic else "not installed (optional)", dialogic)
	_status_row(_status_box, "Dialogue Manager", "installed" if dm else "not installed (optional)", dm)
	_status_row(_status_box, "Built-in text box", "always available", true)
	var resolved: String = _resolved_provider_label()
	_status_row(_status_box, "Active dialogue provider", resolved, true)
	var timelines := MEEditorUtil.timeline_identifiers().size() if dialogic else 0
	_status_row(_status_box, "Dialogic timelines", str(timelines), timelines > 0)
	var characters := MEEditorUtil.character_names().size() if dialogic else 0
	_status_row(_status_box, "Dialogic characters", str(characters), characters > 0)
	var globals := MEEditorUtil.load_globals()
	var switches: int = globals.switches.size() if globals != null else 0
	var variables: int = globals.variables.size() if globals != null else 0
	_status_row(_status_box, "Global switches / variables", "%d / %d" % [switches, variables], switches + variables > 0)
	var common := MEEditorUtil.load_common_events()
	var commons: int = common.events.size() if common != null else 0
	_status_row(_status_box, "Common events", str(commons), commons > 0)
	var defaults_on := bool(ProjectSettings.get_setting("maker_events/runtime/default_handlers", true))
	_status_row(_status_box, "Default handlers", "enabled (overridable)" if defaults_on else "disabled — your game owns every action", defaults_on)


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
	version.text = "MakerEvents 1.2.1 — RPG Maker MV-style events for Godot 4.7+"
	version.modulate = Color(1, 1, 1, 0.7)
	version.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(version)
	var body := Label.new()
	body.text = "100 % resource-based: events with pages, conditions, switches, variables and a command list. Works out of the box with default handlers (overridable), talks to Dialogic 2, Dialogue Manager or its built-in text box, and exposes MEAgentAPI so external tools and AI agents can build events."
	body.modulate = Color(1, 1, 1, 0.5)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(body)
	var repo := LinkButton.new()
	repo.text = "github.com/reaver961025/MakerEvents"
	repo.uri = "https://github.com/reaver961025/MakerEvents"
	parent.add_child(repo)
	var docs := LinkButton.new()
	docs.text = "docs/ — ARCHITECTURE.md · AGENT_API.md (AI agent integration)"
	docs.uri = "https://github.com/reaver961025/MakerEvents/blob/main/docs/AGENT_API.md"
	parent.add_child(docs)


func _clear_children(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()
