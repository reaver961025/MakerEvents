@tool
class_name MEEditorPanel
extends VBoxContainer
## The MakerEvents editor section — a full bottom-panel editor in the spirit
## of Dialogic 2: instead of a small dock, everything the plugin offers lives
## in its own dedicated, themed section with a header, tabs and status.
##
## Tabs:
##   1. Event Editor       — MEEvent pages/conditions/commands (MV style)
##   2. Common Events      — the project's shared event pages
##   3. Switches & Variables — the global database
##   4. Settings           — project settings, integration status, about
##
## Registered by plugin.gd through add_control_to_bottom_panel().

const TAB_EVENT := 0
const TAB_COMMON := 1
const TAB_GLOBALS := 2
const TAB_SETTINGS := 3

var undo: EditorUndoRedoManager = null
var editor_plugin: EditorPlugin = null

var _event_editor: MEEventEditor
var _common_editor: MEEventEditor
var _globals_tab: MEGlobalsTab
var _settings_tab: MESettingsTab
var _tab_bar: TabBar
var _pages: Array = []  # of Control
var _auto_follow: CheckButton
var _header_icon: TextureRect


func _init() -> void:
	name = "MakerEvents"
	custom_minimum_size = Vector2(0, 430)
	theme = METheme.build_theme()
	add_theme_constant_override("separation", 8)
	_build_header()
	_build_tab_bar()
	_build_pages()


# ========================================================================
# UI CONSTRUCTION
# ========================================================================

func _build_header() -> void:
	var header := PanelContainer.new()
	header.theme_type_variation = "MEHeader"
	add_child(header)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	header.add_child(row)

	_header_icon = TextureRect.new()
	if ResourceLoader.exists("res://addons/maker_events/icons/event.svg"):
		_header_icon.texture = load("res://addons/maker_events/icons/event.svg")
	_header_icon.custom_minimum_size = Vector2(28, 28)
	_header_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_header_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	row.add_child(_header_icon)

	var title_box := VBoxContainer.new()
	row.add_child(title_box)
	var title := Label.new()
	title.text = "MakerEvents"
	title.add_theme_font_size_override("font_size", 16)
	title_box.add_child(title)
	var subtitle := Label.new()
	subtitle.text = "RPG Maker MV–style events · pages · commands · Dialogic 2"
	subtitle.add_theme_font_size_override("font_size", 11)
	subtitle.modulate = Color(1, 1, 1, 0.55)
	title_box.add_child(subtitle)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	_auto_follow = CheckButton.new()
	_auto_follow.text = "Follow selection"
	_auto_follow.tooltip_text = "Open the editor whenever an MEEvent node is selected"
	_auto_follow.button_pressed = true
	_auto_follow.focus_mode = Control.FOCUS_NONE
	row.add_child(_auto_follow)

	var settings_btn := Button.new()
	settings_btn.text = "Settings"
	settings_btn.tooltip_text = "Project settings, integration status and about"
	settings_btn.focus_mode = Control.FOCUS_NONE
	settings_btn.pressed.connect(open_settings)
	row.add_child(settings_btn)


func _build_tab_bar() -> void:
	var bar_row := HBoxContainer.new()
	bar_row.add_theme_constant_override("separation", 8)
	add_child(bar_row)
	_tab_bar = TabBar.new()
	_tab_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tab_bar.focus_mode = Control.FOCUS_NONE
	_tab_bar.tab_changed.connect(_on_tab_changed)
	_add_tab("Event Editor", "res://addons/maker_events/icons/page.svg")
	_add_tab("Common Events", "res://addons/maker_events/icons/timeline.svg")
	_add_tab("Switches & Variables", "res://addons/maker_events/icons/condition.svg")
	_add_tab("Settings", "res://addons/maker_events/icons/command.svg")
	bar_row.add_child(_tab_bar)


func _add_tab(title: String, icon_path: String) -> void:
	_tab_bar.add_tab(title)
	if ResourceLoader.exists(icon_path):
		_tab_bar.set_tab_icon(_tab_bar.tab_count - 1, load(icon_path))


## Wired by plugin.gd right after construction: propagates the undo history
## and plugin reference to the sub-editors (they are built in _init, before
## the plugin had a chance to assign anything).
func setup(undo: EditorUndoRedoManager, editor_plugin: EditorPlugin) -> void:
	self.undo = undo
	self.editor_plugin = editor_plugin
	_event_editor.undo = undo
	_event_editor.editor_plugin = editor_plugin
	_common_editor.undo = undo
	_common_editor.editor_plugin = editor_plugin


func _build_pages() -> void:
	_event_editor = MEEventEditor.new(MEEventEditor.Mode.EVENT)
	_common_editor = MEEventEditor.new(MEEventEditor.Mode.COMMON)
	_globals_tab = MEGlobalsTab.new()
	_settings_tab = MESettingsTab.new()
	_pages = [_event_editor, _common_editor, _globals_tab, _settings_tab]
	for i in _pages.size():
		var page: Control = _pages[i]
		page.size_flags_vertical = Control.SIZE_EXPAND_FILL
		page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		page.visible = i == TAB_EVENT
		add_child(page)


# ========================================================================
# PUBLIC API (used by plugin.gd, inspector and the screenshot hook)
# ========================================================================

## Opens an event in the Event Editor tab (without raising the section).
func open_event(event: MEEvent) -> void:
	_event_editor.open_event(event)


## Opens the section and shows a given tab.
func open_tab(tab: int) -> void:
	_tab_bar.current_tab = tab
	_on_tab_changed(tab)
	refresh_dynamic_tabs()


func open_settings() -> void:
	open_tab(TAB_SETTINGS)


func wants_auto_follow() -> bool:
	return _auto_follow.button_pressed


## Scene changes / selection changes flow through here.
func handle_scene_changed() -> void:
	_event_editor.handle_scene_changed()


## Refreshes data-backed views (browser, database, status) when shown.
func refresh_dynamic_tabs() -> void:
	_globals_tab.refresh()
	_settings_tab._refresh_status()
	_event_editor._rebuild_browser()


func _on_tab_changed(tab: int) -> void:
	for i in _pages.size():
		_pages[i].visible = i == tab
	if tab == TAB_COMMON:
		_common_editor.open_common()
	elif tab == TAB_GLOBALS:
		_globals_tab.refresh()
	elif tab == TAB_SETTINGS:
		_settings_tab._refresh_status()
