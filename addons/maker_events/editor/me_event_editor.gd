@tool
class_name MEEventEditor
extends VBoxContainer
## The RPG Maker MV style event editor — one view of the MakerEvents section.
##
## Two modes:
## - EVENT: an event browser on top (every MEEvent in the edited scene), then
##   pages → conditions → command list → parameter form + integrated Dialogic
##   timeline editor.
## - COMMON: the project's shared events list on the left instead, reusing the
##   same command editing machinery.
##
## Every structural change goes through the editor's undo/redo history.

enum Mode { EVENT, COMMON }

var undo: EditorUndoRedoManager = null
var editor_plugin: EditorPlugin = null

var _mode: int = Mode.EVENT
var _event: MEEvent = null
var _page_index: int = -1
var _common_events: MECommonEvents = null
var _common_index: int = -1

# --- Browser (EVENT mode) ---
var _browser_box: PanelContainer
var _browser_row: HBoxContainer

# --- Left column ---
var _event_ui: VBoxContainer
var _pages_row: HBoxContainer
var _trigger_combo: OptionButton
var _through_check: CheckBox
var _conditions_list: VBoxContainer
var _condition_add_type: OptionButton
var _condition_params: MEParamsPanel
var _on_finish_box: VBoxContainer

var _common_ui: VBoxContainer
var _common_search: LineEdit
var _common_list: ItemList
var _common_name_edit: LineEdit

# --- Center column ---
var _commands_header: Label
var _commands_tree: Tree
var _params_header: Label
var _params: MEParamsPanel
var _dialogic_editor: MEDialogicTimelineEditor
var _picker: MECommandPicker
var _context_menu: PopupMenu

# --- Status bar ---
var _status_target: Label
var _status_warning: Label
var _status_dialogic: Label

# Selection within the command tree: {owner: Resource, prop: String, index: int}
var _selected_ref: Dictionary = {}
var _selected_condition_index: int = -1

var _rebuilding := false


func _init(mode: int = Mode.EVENT) -> void:
	_mode = mode
	name = "EventEditor" if mode == Mode.EVENT else "CommonEventsEditor"
	add_theme_constant_override("separation", 8)

	if mode == Mode.EVENT:
		_build_browser()
	_build_body()
	_build_status_bar()
	_build_picker()
	# This view is fixed to one mode: show only the matching left column.
	_event_ui.visible = _mode == Mode.EVENT
	_common_ui.visible = _mode == Mode.COMMON
	if mode == Mode.COMMON:
		_load_common_events()


# ========================================================================
# UI CONSTRUCTION
# ========================================================================

func _build_browser() -> void:
	_browser_box = PanelContainer.new()
	_browser_box.theme_type_variation = "MEPanelSoft"
	add_child(_browser_box)
	_browser_row = HBoxContainer.new()
	_browser_row.add_theme_constant_override("separation", 6)
	_browser_box.add_child(_browser_row)
	_rebuild_browser()


func _build_body() -> void:
	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 10)
	add_child(split)

	# --- Left column ---
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(300, 0)
	left.add_theme_constant_override("separation", 8)
	split.add_child(left)

	_event_ui = VBoxContainer.new()
	_event_ui.add_theme_constant_override("separation", 8)
	_event_ui.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(_event_ui)
	_build_pages_ui(_event_ui)
	_build_conditions_ui(_event_ui)

	_common_ui = VBoxContainer.new()
	_common_ui.add_theme_constant_override("separation", 8)
	_common_ui.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_common_ui.visible = false
	left.add_child(_common_ui)
	_build_common_ui(_common_ui)

	# --- Center column: command list ---
	var center := VBoxContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.add_theme_constant_override("separation", 6)
	split.add_child(center)
	_commands_header = Label.new()
	_commands_header.text = "Event Commands"
	_commands_header.modulate = METheme.ACCENT
	center.add_child(_commands_header)
	_commands_tree = Tree.new()
	_commands_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_commands_tree.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_commands_tree.hide_root = true
	_commands_tree.allow_reselect = true
	_commands_tree.item_selected.connect(_on_command_row_selected)
	_commands_tree.item_activated.connect(_on_command_row_selected)
	_commands_tree.gui_input.connect(_on_commands_gui_input)
	_commands_tree.set_column_expand(0, true)
	var commands_card := PanelContainer.new()
	commands_card.theme_type_variation = "MEPanel"
	commands_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	commands_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.add_child(commands_card)
	commands_card.add_child(_commands_tree)
	var command_buttons := HBoxContainer.new()
	command_buttons.add_theme_constant_override("separation", 4)
	center.add_child(command_buttons)
	var add_btn := Button.new()
	add_btn.text = "+  Add Command…"
	add_btn.tooltip_text = "Insert a command (RPG Maker MV style picker)"
	add_btn.focus_mode = Control.FOCUS_NONE
	add_btn.pressed.connect(_open_command_picker)
	command_buttons.add_child(add_btn)
	command_buttons.add_child(METheme.icon_button("⧉", "Duplicate selected command", _duplicate_command))
	command_buttons.add_child(METheme.icon_button("🗑", "Delete selected command", _delete_command))
	command_buttons.add_child(METheme.icon_button("▲", "Move up", _move_command.bind(-1)))
	command_buttons.add_child(METheme.icon_button("▼", "Move down", _move_command.bind(1)))

	# --- Right column: parameters + Dialogic editor ---
	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(320, 0)
	right.add_theme_constant_override("separation", 6)
	split.add_child(right)
	_params_header = Label.new()
	_params_header.text = "Parameters"
	_params_header.modulate = METheme.ACCENT
	right.add_child(_params_header)
	_params = MEParamsPanel.new()
	_params.empty_hint = "Select a command to edit its parameters."
	_params.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_params.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_params.edited_changed.connect(_on_params_edited_changed)
	_params.value_changed.connect(_on_param_edited)
	var params_card := PanelContainer.new()
	params_card.theme_type_variation = "MEPanel"
	params_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	params_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	params_card.add_child(_params)
	right.add_child(params_card)
	_dialogic_editor = MEDialogicTimelineEditor.new()
	_dialogic_editor.visible = false
	_dialogic_editor.timeline_saved.connect(_on_timeline_saved)
	right.add_child(_dialogic_editor)
	_params.dialogic_editor = _dialogic_editor


func _build_pages_ui(parent: VBoxContainer) -> void:
	var section := METheme.make_section(parent, "PAGES  ·  top page has priority", METheme.ACCENT)
	_pages_row = HBoxContainer.new()
	_pages_row.add_theme_constant_override("separation", 3)
	section.add_child(_pages_row)
	var page_buttons := HBoxContainer.new()
	page_buttons.add_theme_constant_override("separation", 3)
	section.add_child(page_buttons)
	page_buttons.add_child(METheme.icon_button("+ Page", "Add a new page", _add_page, METheme.ACCENT))
	page_buttons.add_child(METheme.icon_button("⧉", "Duplicate current page", _duplicate_page))
	page_buttons.add_child(METheme.icon_button("🗑", "Delete current page", _delete_page))
	page_buttons.add_child(METheme.icon_button("◀", "Move page up (higher priority)", _move_page.bind(-1)))
	page_buttons.add_child(METheme.icon_button("▶", "Move page down", _move_page.bind(1)))
	var meta_row := HBoxContainer.new()
	meta_row.add_theme_constant_override("separation", 6)
	section.add_child(meta_row)
	_trigger_combo = OptionButton.new()
	_trigger_combo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_trigger_combo.tooltip_text = "When this page's commands run (MV trigger)"
	for t in MEEventPage.TRIGGER_NAMES.values():
		_trigger_combo.add_item(t)
	_trigger_combo.item_selected.connect(func(idx: int) -> void: _commit_page_edit("trigger", idx))
	meta_row.add_child(_trigger_combo)
	_through_check = CheckBox.new()
	_through_check.text = "Through"
	_through_check.tooltip_text = "The player can walk over the event while this page is active"
	_through_check.toggled.connect(func(on: bool) -> void: _commit_page_edit("through", on))
	meta_row.add_child(_through_check)


func _build_conditions_ui(parent: VBoxContainer) -> void:
	var section := METheme.make_section(parent, "CONDITIONS  ·  all must match", METheme.ACCENT, true)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	section.add_child(scroll)
	_conditions_list = VBoxContainer.new()
	_conditions_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_conditions_list.add_theme_constant_override("separation", 2)
	scroll.add_child(_conditions_list)
	var add_row := HBoxContainer.new()
	add_row.add_theme_constant_override("separation", 4)
	section.add_child(add_row)
	_condition_add_type = OptionButton.new()
	_condition_add_type.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for c in [["Switch", MESwitchCondition], ["Self Switch", MESelfSwitchCondition], ["Variable", MEVariableCondition], ["Method (custom code)", MEMethodCondition]]:
		_condition_add_type.add_item(c[0])
		_condition_add_type.set_item_metadata(_condition_add_type.item_count - 1, c[1])
	add_row.add_child(_condition_add_type)
	add_row.add_child(METheme.icon_button("+", "Add condition", _add_condition, METheme.ACCENT))
	var cond_card := PanelContainer.new()
	cond_card.theme_type_variation = "MEPanelSoft"
	cond_card.custom_minimum_size = Vector2(0, 130)
	section.add_child(cond_card)
	_condition_params = MEParamsPanel.new()
	_condition_params.empty_hint = "Select a condition to edit it."
	_condition_params.value_changed.connect(_on_param_edited)
	cond_card.add_child(_condition_params)
	var finish_section := METheme.make_section(_event_ui, "ON FINISH  ·  applied when the page ends", METheme.HIGHLIGHT)
	_on_finish_box = finish_section


func _build_common_ui(parent: VBoxContainer) -> void:
	var section := METheme.make_section(parent, "COMMON EVENTS", METheme.ACCENT, true)
	_common_search = LineEdit.new()
	_common_search.placeholder_text = "Search…"
	_common_search.clear_button_enabled = true
	_common_search.text_changed.connect(func(_t: String) -> void: _rebuild_common_list())
	section.add_child(_common_search)
	_common_list = ItemList.new()
	_common_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_common_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_common_list.allow_reselect = true
	_common_list.item_selected.connect(_on_common_selected)
	section.add_child(_common_list)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 3)
	section.add_child(buttons)
	buttons.add_child(METheme.icon_button("+", "Add common event", _add_common, METheme.ACCENT))
	buttons.add_child(METheme.icon_button("⧉", "Duplicate selected common event", _duplicate_common))
	buttons.add_child(METheme.icon_button("🗑", "Delete selected common event", _delete_common))
	buttons.add_child(METheme.icon_button("▲", "Move up", _move_common.bind(-1)))
	buttons.add_child(METheme.icon_button("▼", "Move down", _move_common.bind(1)))
	buttons.add_child(METheme.icon_button("↻", "Reload from disk", _reload_common))
	var rename_row := HBoxContainer.new()
	rename_row.add_theme_constant_override("separation", 6)
	section.add_child(rename_row)
	var name_label := Label.new()
	name_label.text = "Name:"
	name_label.modulate = Color(1, 1, 1, 0.6)
	rename_row.add_child(name_label)
	_common_name_edit = LineEdit.new()
	_common_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_common_name_edit.placeholder_text = "snake_case name (used by Call Common Event)"
	_common_name_edit.text_changed.connect(_on_common_renamed)
	rename_row.add_child(_common_name_edit)


func _build_status_bar() -> void:
	var bar := PanelContainer.new()
	bar.theme_type_variation = "MEStatusBar"
	add_child(bar)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	bar.add_child(row)
	_status_target = Label.new()
	_status_target.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_target.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(_status_target)
	_status_warning = Label.new()
	_status_warning.modulate = METheme.HIGHLIGHT
	_status_warning.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(_status_warning)
	_status_dialogic = Label.new()
	_status_dialogic.modulate = METheme.SUCCESS if MEEditorUtil.dialogic_installed() else Color(1, 1, 1, 0.4)
	_status_dialogic.text = "● Dialogic 2 connected" if MEEditorUtil.dialogic_installed() else "● Dialogic 2 not installed"
	row.add_child(_status_dialogic)


func _build_picker() -> void:
	_picker = MECommandPicker.new()
	_picker.command_selected.connect(_on_command_picked)
	add_child(_picker)


# ========================================================================
# PUBLIC API
# ========================================================================

## Opens an event node (EVENT mode, called by the panel / inspector button).
func open_event(event: MEEvent) -> void:
	if _mode != Mode.EVENT:
		return
	_event = event
	_page_index = 0 if event.pages.size() > 0 else -1
	_rebuild_all()
	_rebuild_browser()


## Shows the common events list (COMMON mode).
func open_common() -> void:
	if _mode != Mode.COMMON:
		return
	_load_common_events()


## Called when the edited scene changes or a node disappears.
func handle_scene_changed() -> void:
	if _event != null and not is_instance_valid(_event):
		_event = null
		_page_index = -1
		_rebuild_all()
	if _mode == Mode.EVENT:
		_rebuild_browser()


func wants_auto_follow() -> bool:
	var panel := _find_panel()
	return panel.wants_auto_follow() if panel != null else true


# ========================================================================
# EVENT BROWSER (EVENT mode)
# ========================================================================

## Rebuilds the row of event chips from the MEEvent nodes of the edited scene.
func _rebuild_browser() -> void:
	if _mode != Mode.EVENT or _browser_row == null:
		return
	for child in _browser_row.get_children():
		_browser_row.remove_child(child)
		child.queue_free()
	var pin := Label.new()
	pin.text = "Events in scene:"
	pin.modulate = Color(1, 1, 1, 0.6)
	_browser_row.add_child(pin)
	var events := _scan_scene_events()
	if events.is_empty():
		var hint := Label.new()
		hint.text = "none — add an MEEvent node (create node → MEEvent) and select it"
		hint.modulate = Color(1, 1, 1, 0.4)
		_browser_row.add_child(hint)
	var group := ButtonGroup.new()
	for event in events:
		var chip := Button.new()
		chip.toggle_mode = true
		chip.button_group = group
		chip.focus_mode = Control.FOCUS_NONE
		chip.text = event.name
		chip.icon = load("res://addons/maker_events/icons/event.svg") if ResourceLoader.exists("res://addons/maker_events/icons/event.svg") else null
		chip.tooltip_text = "%s\n%d page(s)" % [event.scene_file_path.get_file(), event.pages.size()]
		chip.button_pressed = event == _event and is_instance_valid(_event)
		chip.pressed.connect(_open_event_chip.bind(event))
		_browser_row.add_child(chip)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_browser_row.add_child(spacer)
	var refresh := METheme.icon_button("↻ Refresh", "Re-scan the scene for MEEvent nodes", _rebuild_browser)
	refresh.text = "↻"
	_browser_row.add_child(refresh)


func _scan_scene_events() -> Array:
	var out: Array = []
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		return out
	_collect_events(root, out)
	return out


func _collect_events(node: Node, out: Array) -> void:
	if node is MEEvent:
		out.append(node)
	for child in node.get_children():
		_collect_events(child, out)


func _open_event_chip(event: MEEvent) -> void:
	_event = event
	_page_index = 0 if event.pages.size() > 0 else -1
	_rebuild_all()
	_rebuild_browser()


func _find_panel() -> MEEditorPanel:
	var parent := get_parent()
	while parent != null and not (parent is MEEditorPanel):
		parent = parent.get_parent()
	return parent as MEEditorPanel


# ========================================================================
# MODE / DATA SOURCES
# ========================================================================

func _load_common_events() -> void:
	_common_events = MEEditorUtil.ensure_common_events_file()
	_common_index = clampi(_common_index, -1, _common_events.events.size() - 1)
	if _common_index == -1 and _common_events.events.size() > 0:
		_common_index = 0
	_rebuild_all()


func _current_page() -> MEEventPage:
	if _mode != Mode.EVENT or _event == null or not is_instance_valid(_event):
		return null
	if _page_index < 0 or _page_index >= _event.pages.size():
		return null
	return _event.pages[_page_index]


func _current_common() -> MEEventPage:
	if _mode != Mode.COMMON or _common_events == null:
		return null
	if _common_index < 0 or _common_index >= _common_events.events.size():
		return null
	return _common_events.events[_common_index]


## The page being edited in this mode (event page or common event page).
func _active_page() -> MEEventPage:
	return _current_page() if _mode == Mode.EVENT else _current_common()


# ========================================================================
# REBUILDING
# ========================================================================

func _rebuild_all() -> void:
	if _rebuilding:
		return
	_rebuilding = true
	_rebuild_pages()
	_rebuild_conditions()
	_rebuild_on_finish()
	_rebuild_common_list()
	_rebuild_commands()
	_params.edit(null)
	_condition_params.edit(null)
	_selected_ref = {}
	_selected_condition_index = -1
	_update_status_bar()
	_rebuilding = false


func _rebuild_pages() -> void:
	if _mode != Mode.EVENT:
		return
	_clear_children(_pages_row)
	var event := _event
	if event == null or not is_instance_valid(event):
		return
	var group := ButtonGroup.new()
	for i in event.pages.size():
		var idx := i
		var page: MEEventPage = event.pages[i]
		var btn := Button.new()
		btn.text = str(i + 1)
		btn.toggle_mode = true
		btn.button_group = group
		btn.tooltip_text = "%s — trigger: %s" % [page.page_label(i), page.trigger_name()]
		btn.button_pressed = i == _page_index
		btn.custom_minimum_size = Vector2(34, 0)
		if page.is_automatic():
			# Automatic pages are the ones that run without player input:
			# tint them so the priority rule is visible at a glance.
			btn.modulate = METheme.HIGHLIGHT
		btn.pressed.connect(func() -> void:
			_page_index = idx
			_selected_condition_index = -1
			_selected_ref = {}
			_rebuild_all())
		_pages_row.add_child(btn)


func _rebuild_conditions() -> void:
	if _mode != Mode.EVENT:
		return
	_clear_children(_conditions_list)
	var page := _current_page()
	if page == null:
		var hint := Label.new()
		hint.text = "Add a page to edit its conditions."
		hint.modulate = Color(1, 1, 1, 0.4)
		_conditions_list.add_child(hint)
		return
	for i in page.conditions.size():
		var idx := i
		var condition: MECondition = page.conditions[i]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 2)
		var btn := Button.new()
		btn.text = "%d. %s" % [i + 1, condition.summary()]
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.clip_text = true
		btn.flat = i != _selected_condition_index
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(func() -> void:
			_selected_condition_index = idx
			_condition_params.edit(condition)
			_rebuild_conditions())
		row.add_child(btn)
		row.add_child(METheme.icon_button("×", "Remove condition", _delete_condition.bind(idx)))
		_conditions_list.add_child(row)


func _rebuild_on_finish() -> void:
	if _mode != Mode.EVENT:
		return
	_clear_children(_on_finish_box)
	var page := _current_page()
	if page == null:
		return
	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 6)
	row1.add_child(_make_label("Self Switch"))
	var self_combo := OptionButton.new()
	for letter in ["None", "A", "B", "C", "D"]:
		self_combo.add_item(letter)
	self_combo.selected = ["None", "A", "B", "C", "D"].find(page.on_finish_self_switch)
	self_combo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	self_combo.item_selected.connect(func(idx: int) -> void:
		_commit_page_edit("on_finish_self_switch", ["None", "A", "B", "C", "D"][idx]))
	row1.add_child(self_combo)
	_on_finish_box.add_child(row1)
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 6)
	row2.add_child(_make_label("Switch"))
	var switch_edit := LineEdit.new()
	switch_edit.text = page.on_finish_switch
	switch_edit.placeholder_text = "switch name (empty = none)"
	switch_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	switch_edit.text_changed.connect(func(t: String) -> void:
		_commit_page_edit("on_finish_switch", t)
		if t != "":
			MEEditorUtil.ensure_global_switch(t))
	row2.add_child(switch_edit)
	var mode_combo := OptionButton.new()
	for mode in ["ON", "OFF", "Toggle"]:
		mode_combo.add_item(mode)
	mode_combo.selected = ["ON", "OFF", "Toggle"].find(page.on_finish_switch_mode)
	mode_combo.item_selected.connect(func(idx: int) -> void:
		_commit_page_edit("on_finish_switch_mode", ["ON", "OFF", "Toggle"][idx]))
	row2.add_child(mode_combo)
	_on_finish_box.add_child(row2)


func _rebuild_common_list() -> void:
	if _mode != Mode.COMMON:
		return
	_common_list.clear()
	if _common_events == null:
		return
	var filter := _common_search.text.to_lower()
	for i in _common_events.events.size():
		var page := _common_events.events[i]
		var label := page.page_label(i) if page != null else "(empty)"
		if filter != "" and not label.to_lower().contains(filter):
			continue
		var idx := _common_list.add_item(label)
		_common_list.set_item_icon(idx, METheme.category_icon("Logic"))
		_common_list.set_item_tooltip(idx, "callable via Call Common Event")
		if i == _common_index:
			_common_list.select(idx, false)
	if _current_common() != null and _common_name_edit != null:
		if not _common_name_edit.has_focus():
			_common_name_edit.text = _current_common().page_name


func _rebuild_commands() -> void:
	_commands_tree.clear()
	var page := _active_page()
	if page == null:
		var root := _commands_tree.create_item()
		root.set_text(0, "No page selected — create one on the left.")
		root.set_selectable(0, false)
		_commands_header.text = "Event Commands" if _mode == Mode.EVENT else "Common Event Commands"
		return
	if _mode == Mode.EVENT:
		_commands_header.text = "EVENT COMMANDS  ·  page %d  ·  %s" % [_page_index + 1, page.trigger_name()]
	else:
		_commands_header.text = "COMMON EVENT COMMANDS  ·  %s" % page.page_label(_common_index)
	var root := _commands_tree.create_item()
	_append_command_rows(root, page.commands, page, "commands", 0)
	_update_status_bar()


func _append_command_rows(parent_item: TreeItem, list: Array, owner_res: Resource, prop: String, depth: int) -> void:
	for i in list.size():
		var idx := i
		var cmd: MECommand = list[i]
		if cmd == null:
			continue
		var item := _commands_tree.create_item(parent_item)
		var is_selected: bool = _selected_ref.get("owner") == owner_res \
				and _selected_ref.get("prop") == prop \
				and _selected_ref.get("index") == idx
		item.set_text(0, "%s◆ %s" % ["  ".repeat(depth + 1), cmd.summary()])
		item.set_tooltip_text(0, cmd.command_name())
		item.set_metadata(0, {"owner": owner_res, "prop": prop, "index": idx})
		var script: GDScript = cmd.get_script()
		if script != null:
			var category: String = script.category()
			var icon := METheme.category_icon(category)
			if icon != null:
				item.set_icon(0, icon)
			item.set_icon_modulate(0, METheme.category_color(category))
		if is_selected:
			item.select(0)
		if cmd is MEIfCommand:
			_append_command_rows(item, cmd.then_commands, cmd, "then_commands", depth + 1)
			if cmd.else_commands.size() > 0:
				var else_item := _commands_tree.create_item(parent_item)
				else_item.set_text(0, "%s◇ Else" % "  ".repeat(depth + 1))
				else_item.set_selectable(0, false)
				else_item.set_custom_color(0, Color(1, 1, 1, 0.45))
				_append_command_rows(else_item, cmd.else_commands, cmd, "else_commands", depth + 1)
			var end_item := _commands_tree.create_item(parent_item)
			end_item.set_text(0, "%s◇ End If" % "  ".repeat(depth + 1))
			end_item.set_selectable(0, false)
			end_item.set_custom_color(0, Color(1, 1, 1, 0.45))


func _update_status_bar() -> void:
	if _mode == Mode.EVENT:
		if _event == null or not is_instance_valid(_event):
			_status_target.text = "No event selected."
			_status_warning.text = ""
			return
		var scene_name := ""
		if _event.get_tree() != null and _event.get_tree().edited_scene_root != null:
			scene_name = _event.get_tree().edited_scene_root.scene_file_path.get_file()
		var shapes := 0
		for child in _event.get_children():
			if child is CollisionShape2D:
				shapes += 1
		_status_target.text = "Editing: %s (%s)  ·  %d page(s)" % [_event.name, scene_name, _event.pages.size()]
		_status_warning.text = "⚠ add a CollisionShape2D child so triggers work" if shapes == 0 else ""
	else:
		var count := _common_events.events.size() if _common_events != null else 0
		_status_target.text = "Common events · %d shared page(s) · %s" % [count, MEEditorUtil.DEFAULT_COMMON_PATH]
		_status_warning.text = ""


func _on_params_edited_changed(res: Resource) -> void:
	if res == null:
		_params_header.text = "Parameters"
		return
	var what: String = res.command_name() if res is MECommand else res.condition_name()
	var category: String = res.get_script().category() if res is MECommand else ""
	_params_header.text = "PARAMETERS  ·  %s" % what
	_params_header.modulate = METheme.category_color(category) if category != "" else METheme.ACCENT


# ========================================================================
# SMALL HELPERS
# ========================================================================

func _clear_children(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()


func _make_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.modulate = Color(1, 1, 1, 0.6)
	return label


# ========================================================================
# UNDO HELPERS
# ========================================================================

func _commit_property(object: Object, prop: String, new_value: Variant, action_name: String) -> void:
	if undo == null:
		object.set(prop, new_value)
		return
	var old_value: Variant = object.get(prop)
	undo.create_action(action_name, UndoRedo.MERGE_ALL)
	undo.add_do_property(object, prop, new_value)
	undo.add_undo_property(object, prop, old_value)
	undo.commit_action()


func _commit_page_edit(prop: String, new_value: Variant) -> void:
	var page := _active_page()
	if page == null:
		return
	_commit_property(page, prop, new_value, "MakerEvents: edit page")


## The params panel edits resources directly; this wraps each burst of edits
## into one merged undoable action so the scene is marked modified and
## Ctrl+Z works. No rebuild here: rebuilding would steal focus mid-typing —
## summaries refresh on the next selection or structural change.
func _on_param_edited() -> void:
	var edited = _params._edited
	if edited == null or undo == null:
		return
	var snapshot: Dictionary = _params.take_property_snapshot()
	if snapshot.is_empty():
		return
	undo.create_action("MakerEvents: edit parameters", UndoRedo.MERGE_ALL)
	for prop in snapshot:
		undo.add_do_property(edited, prop, edited.get(prop))
		undo.add_undo_property(edited, prop, snapshot[prop])
	undo.commit_action()


func _selected_command() -> MECommand:
	if _selected_ref.is_empty():
		return null
	var owner_res: Resource = _selected_ref.get("owner")
	var prop: String = _selected_ref.get("prop", "")
	var index: int = _selected_ref.get("index", -1)
	if owner_res == null or prop == "" or index < 0:
		return null
	var list: Array = owner_res.get(prop)
	if index >= list.size():
		return null
	return list[index]


# ========================================================================
# PAGE OPERATIONS
# ========================================================================

func _set_pages(new_pages: Array, action_name: String) -> void:
	if _event == null or not is_instance_valid(_event):
		return
	if undo == null:
		_event.pages = new_pages
	else:
		undo.create_action(action_name)
		undo.add_do_property(_event, "pages", new_pages)
		undo.add_undo_property(_event, "pages", _event.pages.duplicate(true))
		undo.commit_action()
	_rebuild_all()


func _add_page() -> void:
	if _event == null:
		return
	var page := MEEventPage.new()
	page.page_name = ""
	var new_pages := _event.pages.duplicate(true)
	new_pages.append(page)
	_page_index = new_pages.size() - 1
	_set_pages(new_pages, "MakerEvents: add page")


func _duplicate_page() -> void:
	var page := _current_page()
	if page == null:
		return
	var copy: MEEventPage = page.duplicate(true)
	var new_pages := _event.pages.duplicate(true)
	new_pages.insert(_page_index + 1, copy)
	_page_index = _page_index + 1
	_set_pages(new_pages, "MakerEvents: duplicate page")


func _delete_page() -> void:
	var page := _current_page()
	if page == null:
		return
	var new_pages := _event.pages.duplicate(true)
	new_pages.remove_at(_page_index)
	_page_index = clampi(_page_index - 1, -1, new_pages.size() - 1)
	_set_pages(new_pages, "MakerEvents: delete page")


func _move_page(direction: int) -> void:
	if _current_page() == null:
		return
	var target := _page_index + direction
	if target < 0 or target >= _event.pages.size():
		return
	var new_pages := _event.pages.duplicate(true)
	var moved = new_pages[_page_index]
	new_pages.remove_at(_page_index)
	new_pages.insert(target, moved)
	_page_index = target
	_set_pages(new_pages, "MakerEvents: move page")


# ========================================================================
# CONDITION OPERATIONS
# ========================================================================

func _add_condition() -> void:
	var page := _current_page()
	if page == null:
		return
	var script: GDScript = _condition_add_type.get_selected_metadata()
	if script == null:
		return
	var condition: MECondition = script.new()
	var new_conditions: Array[MECondition] = page.conditions.duplicate(true)
	new_conditions.append(condition)
	_commit_property(page, "conditions", new_conditions, "MakerEvents: add condition")
	_selected_condition_index = new_conditions.size() - 1
	_rebuild_conditions()
	_condition_params.edit(condition)


func _delete_condition(index: int) -> void:
	var page := _current_page()
	if page == null or index < 0 or index >= page.conditions.size():
		return
	var new_conditions: Array[MECondition] = page.conditions.duplicate(true)
	new_conditions.remove_at(index)
	_commit_property(page, "conditions", new_conditions, "MakerEvents: delete condition")
	_selected_condition_index = -1
	_rebuild_conditions()


# ========================================================================
# COMMAND OPERATIONS
# ========================================================================

func _open_command_picker() -> void:
	if _active_page() == null:
		return
	_picker._popup()


func _on_command_picked(command: MECommand) -> void:
	var page := _active_page()
	if page == null:
		return
	var ref := _insertion_ref()
	var list: Array = ref["owner"].get(ref["prop"])
	var new_list := list.duplicate(true)
	new_list.insert(clampi(ref["index"] + 1, 0, new_list.size()), command)
	_commit_property(ref["owner"], ref["prop"], new_list, "MakerEvents: add %s" % command.command_name())
	_selected_ref = {"owner": ref["owner"], "prop": ref["prop"], "index": clampi(ref["index"] + 1, 0, new_list.size() - 1)}
	_rebuild_commands()
	_params.edit(command)


## Where a newly picked command goes: inside the selected list, after the
## selected index (ends of nested lists are natural insertion points).
func _insertion_ref() -> Dictionary:
	if _selected_ref.is_empty():
		var page := _active_page()
		return {"owner": page, "prop": "commands", "index": page.commands.size() - 1}
	var owner_res: Resource = _selected_ref.get("owner")
	var prop: String = _selected_ref.get("prop")
	var index: int = _selected_ref.get("index")
	# Picking an If command as target list means appending into its then-block.
	var cmd := _selected_command()
	if cmd is MEIfCommand:
		return {"owner": cmd, "prop": "then_commands", "index": cmd.then_commands.size() - 1}
	return {"owner": owner_res, "prop": prop, "index": index}


func _on_command_row_selected() -> void:
	var item := _commands_tree.get_selected()
	if item == null:
		return
	var meta: Dictionary = item.get_metadata(0)
	if meta.is_empty():
		return
	_selected_ref = meta
	var cmd: MECommand = _selected_command()
	_params.edit(cmd)


## Right-click context menu on the command list (same actions as the toolbar).
func _on_commands_gui_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton) or not event.pressed or event.button_index != MOUSE_BUTTON_RIGHT:
		return
	var item := _commands_tree.get_item_at_position(_commands_tree.get_local_mouse_position())
	if item == null:
		return
	var meta: Dictionary = item.get_metadata(0)
	if meta.is_empty():
		return
	_selected_ref = meta
	var cmd: MECommand = _selected_command()
	_params.edit(cmd)
	if _context_menu == null:
		_context_menu = PopupMenu.new()
		_context_menu.add_item("Insert command…", 0)
		_context_menu.add_item("Duplicate", 1)
		_context_menu.add_item("Delete", 2)
		_context_menu.add_item("Move up", 3)
		_context_menu.add_item("Move down", 4)
		_context_menu.index_pressed.connect(_on_context_action)
		add_child(_context_menu)
	_context_menu.popup_on_parent(Rect2(get_global_mouse_position(), Vector2.ZERO))


func _on_context_action(index: int) -> void:
	match index:
		0: _open_command_picker()
		1: _duplicate_command()
		2: _delete_command()
		3: _move_command(-1)
		4: _move_command(1)


func _duplicate_command() -> void:
	var cmd := _selected_command()
	if cmd == null:
		return
	var ref: Dictionary = _selected_ref
	var list: Array = ref["owner"].get(ref["prop"])
	var copy: MECommand = cmd.duplicate(true)
	var new_list := list.duplicate(true)
	new_list.insert(ref["index"] + 1, copy)
	_commit_property(ref["owner"], ref["prop"], new_list, "MakerEvents: duplicate command")
	_selected_ref = {"owner": ref["owner"], "prop": ref["prop"], "index": ref["index"] + 1}
	_rebuild_commands()


func _delete_command() -> void:
	var cmd := _selected_command()
	if cmd == null:
		return
	var ref: Dictionary = _selected_ref
	var list: Array = ref["owner"].get(ref["prop"])
	var new_list := list.duplicate(true)
	new_list.remove_at(ref["index"])
	_commit_property(ref["owner"], ref["prop"], new_list, "MakerEvents: delete command")
	_selected_ref = {}
	_rebuild_commands()
	_params.edit(null)


func _move_command(direction: int) -> void:
	var cmd := _selected_command()
	if cmd == null:
		return
	var ref: Dictionary = _selected_ref
	var target: int = ref["index"] + direction
	var list: Array = ref["owner"].get(ref["prop"])
	if target < 0 or target >= list.size():
		return
	var new_list := list.duplicate(true)
	var moved = new_list[ref["index"]]
	new_list.remove_at(ref["index"])
	new_list.insert(target, moved)
	_commit_property(ref["owner"], ref["prop"], new_list, "MakerEvents: move command")
	_selected_ref = {"owner": ref["owner"], "prop": ref["prop"], "index": target}
	_rebuild_commands()


func _on_timeline_saved(_path: String) -> void:
	_rebuild_commands()


# ========================================================================
# COMMON EVENT OPERATIONS
# ========================================================================

func _on_common_selected(index: int) -> void:
	_common_index = _resolve_visible_index(index)
	_selected_ref = {}
	_rebuild_commands()
	_rebuild_common_list()
	_params.edit(null)
	_update_status_bar()


## Maps an ItemList row (filtered view) back to the events array index.
func _resolve_visible_index(row: int) -> int:
	var filter := _common_search.text.to_lower()
	if filter == "":
		return row
	var seen := -1
	for i in _common_events.events.size():
		var page := _common_events.events[i]
		var label := page.page_label(i) if page != null else "(empty)"
		if not label.to_lower().contains(filter):
			continue
		seen += 1
		if seen == row:
			return i
	return _common_index


func _on_common_renamed(text: String) -> void:
	var page := _current_common()
	if page == null or _common_events == null:
		return
	var clean := text.strip_edges()
	var old_name := page.page_name
	if clean == "" or clean == old_name:
		return
	# v2.0.0: the rename refactors every MECallCommonEventCommand in the
	# project (scenes + common bodies), not just the declaration — the
	# v1.2.x rename left the calls broken.
	var result: Dictionary = load("res://addons/maker_events/editor/me_project_index.gd").rename("common", old_name, clean)
	if not result.get("ok", false):
		MEEditorUtil.notify(str(result.get("error", "rename failed")))
		_common_name_edit.text = old_name
		return
	_commit_property(page, "page_name", clean, "MakerEvents: rename common event")
	MEEditorUtil.save_resource(_common_events)
	if int(result.get("usages_updated", 0)) > 0:
		MEEditorUtil.notify("Renamed '%s' → '%s' (%d call(s) updated)" % [old_name, clean, int(result.get("usages_updated", 0))])
	_rebuild_all()


func _add_common() -> void:
	if _common_events == null:
		return
	var page := MEEventPage.new()
	page.page_name = "common_%02d" % (_common_events.events.size() + 1)
	var new_events := _common_events.events.duplicate(true)
	new_events.append(page)
	_commit_property(_common_events, "events", new_events, "MakerEvents: add common event")
	_common_index = new_events.size() - 1
	MEEditorUtil.save_resource(_common_events)
	_rebuild_all()


func _duplicate_common() -> void:
	var page := _current_common()
	if page == null or _common_events == null:
		return
	var copy: MEEventPage = page.duplicate(true)
	copy.page_name = page.page_name + "_copy"
	var new_events := _common_events.events.duplicate(true)
	new_events.insert(_common_index + 1, copy)
	_commit_property(_common_events, "events", new_events, "MakerEvents: duplicate common event")
	_common_index = _common_index + 1
	MEEditorUtil.save_resource(_common_events)
	_rebuild_all()


func _delete_common() -> void:
	var page := _current_common()
	if page == null or _common_events == null:
		return
	var new_events := _common_events.events.duplicate(true)
	new_events.remove_at(_common_index)
	_commit_property(_common_events, "events", new_events, "MakerEvents: delete common event")
	_common_index = clampi(_common_index - 1, -1, new_events.size() - 1)
	MEEditorUtil.save_resource(_common_events)
	_rebuild_all()


func _move_common(direction: int) -> void:
	var page := _current_common()
	if page == null or _common_events == null:
		return
	var target := _common_index + direction
	if target < 0 or target >= _common_events.events.size():
		return
	var new_events := _common_events.events.duplicate(true)
	var moved = new_events[_common_index]
	new_events.remove_at(_common_index)
	new_events.insert(target, moved)
	_commit_property(_common_events, "events", new_events, "MakerEvents: move common event")
	_common_index = target
	MEEditorUtil.save_resource(_common_events)
	_rebuild_all()


func _reload_common() -> void:
	MEEditorUtil.load_common_events()
	_load_common_events()
