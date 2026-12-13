@tool
class_name MEEventDock
extends VBoxContainer
## The RPG Maker MV style event editor, as an editor dock.
##
## Layout (when an MEEvent is selected):
## - Top: numbered page buttons (MV style) with add/duplicate/delete/move.
## - Left: the page's conditions (all must match) + "on finish" changes.
## - Center: the command list, indented for If/Else blocks, with the command
##   picker popup (grouped by category, searchable).
## - Right: parameter form for the selected item + the integrated Dialogic
##   timeline editor for Show Timeline commands.
##
## In "Common Events" mode the left column lists shared pages instead; the
## command editor reuses the same machinery.
##
## Every structural change goes through the editor's undo/redo history.

enum Mode { EVENT, COMMON }

signal event_open_requested  # header menu wants the common events list

const DOCK_SCENE := null  # built programmatically

var undo: EditorUndoRedoManager = null
var editor_plugin: EditorPlugin = null

var _mode: int = Mode.EVENT
var _event: MEEvent = null
var _page_index: int = -1
var _common_events: MECommonEvents = null
var _common_index: int = -1

# UI
var _target_label: Label
var _pages_row: HBoxContainer
var _event_ui: VBoxContainer
var _common_ui: VBoxContainer
var _common_list: ItemList
var _common_name_edit: LineEdit
var _conditions_box: VBoxContainer
var _conditions_list: VBoxContainer
var _condition_add_type: OptionButton
var _condition_params: MEParamsPanel
var _on_finish_box: VBoxContainer
var _commands_tree: Tree
var _commands_label: Label
var _params: MEParamsPanel
var _dialogic_editor: MEDialogicTimelineEditor
var _picker: MECommandPicker
var _auto_follow: CheckButton

# Selection within the command tree: {owner: Resource, prop: String, index: int}
var _selected_ref: Dictionary = {}
# Same for conditions
var _selected_condition_index: int = -1

var _rebuilding := false


func _init() -> void:
	name = "MakerEvents"
	custom_minimum_size = Vector2(720, 320)
	_build_header()
	_build_body()
	_build_picker()


# ========================================================================
# UI CONSTRUCTION
# ========================================================================

func _build_header() -> void:
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	add_child(header)

	var icon := TextureRect.new()
	if ResourceLoader.exists("res://addons/maker_events/icons/event.svg"):
		icon.texture = load("res://addons/maker_events/icons/event.svg")
	icon.custom_minimum_size = Vector2(24, 24)
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	header.add_child(icon)

	var title := Label.new()
	title.text = "MakerEvents"
	title.add_theme_font_size_override("font_size", 15)
	header.add_child(title)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)

	_auto_follow = CheckButton.new()
	_auto_follow.text = "Follow selection"
	_auto_follow.tooltip_text = "Open the editor whenever an MEEvent node is selected"
	_auto_follow.button_pressed = true
	_auto_follow.toggled.connect(func(_on: bool) -> void: pass)
	header.add_child(_auto_follow)

	var globals_btn := Button.new()
	globals_btn.text = "Switches & Variables…"
	globals_btn.pressed.connect(_open_globals_editor)
	header.add_child(globals_btn)


func _build_body() -> void:
	_target_label = Label.new()
	_target_label.text = "Select an MEEvent node to edit it."
	_target_label.modulate = Color(1, 1, 1, 0.7)
	_target_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	add_child(_target_label)

	var mode_row := HBoxContainer.new()
	mode_row.add_theme_constant_override("separation", 4)
	add_child(mode_row)
	var event_tab := Button.new()
	event_tab.text = "Event Pages"
	event_tab.toggle_mode = true
	event_tab.button_pressed = true
	event_tab.focus_mode = Control.FOCUS_NONE
	var common_tab := Button.new()
	common_tab.text = "Common Events"
	common_tab.toggle_mode = true
	common_tab.focus_mode = Control.FOCUS_NONE
	var tab_group := ButtonGroup.new()
	event_tab.button_group = tab_group
	common_tab.button_group = tab_group
	event_tab.pressed.connect(func() -> void: _set_mode(Mode.EVENT))
	common_tab.pressed.connect(func() -> void: _set_mode(Mode.COMMON))
	mode_row.add_child(event_tab)
	mode_row.add_child(common_tab)

	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 10)
	add_child(split)

	# --- Left column: pages + conditions (event mode) ---
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(280, 0)
	left.add_theme_constant_override("separation", 6)
	split.add_child(left)

	_event_ui = VBoxContainer.new()
	_event_ui.add_theme_constant_override("separation", 6)
	left.add_child(_event_ui)
	_build_pages_ui(_event_ui)

	_conditions_box = VBoxContainer.new()
	_conditions_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_conditions_box.add_theme_constant_override("separation", 4)
	_event_ui.add_child(_conditions_box)
	_build_conditions_ui(_conditions_box)

	# --- Left column: common events list (common mode) ---
	_common_ui = VBoxContainer.new()
	_common_ui.add_theme_constant_override("separation", 6)
	_common_ui.visible = false
	left.add_child(_common_ui)
	var common_label := Label.new()
	common_label.text = "Common Events"
	common_label.modulate = Color(1, 1, 1, 0.7)
	_common_ui.add_child(common_label)
	_common_list = ItemList.new()
	_common_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_common_list.item_selected.connect(_on_common_selected)
	_common_ui.add_child(_common_list)
	var common_buttons := HBoxContainer.new()
	_common_ui.add_child(common_buttons)
	_add_icon_button(common_buttons, "+", "Add common event", _add_common)
	_add_icon_button(common_buttons, "🗑", "Delete selected common event", _delete_common)
	_add_icon_button(common_buttons, "▲", "Move up", _move_common.bind(-1))
	_add_icon_button(common_buttons, "▼", "Move down", _move_common.bind(1))
	var reload_common := Button.new()
	reload_common.text = "Reload"
	reload_common.tooltip_text = "Reload the common events file"
	reload_common.pressed.connect(_load_common_events)
	_common_ui.add_child(reload_common)

	# --- Center column: command list ---
	var center := VBoxContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.add_theme_constant_override("separation", 4)
	split.add_child(center)
	_commands_label = Label.new()
	_commands_label.text = "Event Commands"
	_commands_label.modulate = Color(1, 1, 1, 0.7)
	center.add_child(_commands_label)
	_commands_tree = Tree.new()
	_commands_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_commands_tree.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_commands_tree.hide_root = true
	_commands_tree.allow_reselect = true
	_commands_tree.item_selected.connect(_on_command_row_selected)
	_commands_tree.item_activated.connect(_on_command_row_selected)
	_commands_tree.set_column_expand(0, true)
	center.add_child(_commands_tree)
	var command_buttons := HBoxContainer.new()
	command_buttons.add_theme_constant_override("separation", 4)
	center.add_child(command_buttons)
	var add_btn := Button.new()
	add_btn.text = "+ Add Command…"
	add_btn.tooltip_text = "Insert a command (RPG Maker MV style picker)"
	add_btn.pressed.connect(_open_command_picker)
	command_buttons.add_child(add_btn)
	_add_icon_button(command_buttons, "⧉", "Duplicate selected command", _duplicate_command)
	_add_icon_button(command_buttons, "🗑", "Delete selected command", _delete_command)
	_add_icon_button(command_buttons, "▲", "Move up", _move_command.bind(-1))
	_add_icon_button(command_buttons, "▼", "Move down", _move_command.bind(1))

	# --- Right column: parameters + Dialogic editor ---
	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(300, 0)
	right.add_theme_constant_override("separation", 6)
	split.add_child(right)
	var params_label := Label.new()
	params_label.text = "Parameters"
	params_label.modulate = Color(1, 1, 1, 0.7)
	right.add_child(params_label)
	_params = MEParamsPanel.new()
	_params.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_params.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_params.value_changed.connect(_on_param_edited)
	right.add_child(_params)
	_dialogic_editor = MEDialogicTimelineEditor.new()
	_dialogic_editor.visible = false
	_dialogic_editor.timeline_saved.connect(_on_timeline_saved)
	right.add_child(_dialogic_editor)
	_params.dialogic_editor = _dialogic_editor

	# Condition params use a second small panel inside the conditions box.
	_condition_params = MEParamsPanel.new()
	_condition_params.custom_minimum_size = Vector2(0, 120)


func _build_pages_ui(parent: VBoxContainer) -> void:
	var pages_label := Label.new()
	pages_label.text = "Pages  (top has priority, MV rule)"
	pages_label.modulate = Color(1, 1, 1, 0.7)
	parent.add_child(pages_label)
	_pages_row = HBoxContainer.new()
	_pages_row.add_theme_constant_override("separation", 3)
	parent.add_child(_pages_row)
	var page_buttons := HBoxContainer.new()
	page_buttons.add_theme_constant_override("separation", 3)
	parent.add_child(page_buttons)
	_add_icon_button(page_buttons, "+ Page", "Add a new page", _add_page)
	_add_icon_button(page_buttons, "⧉", "Duplicate current page", _duplicate_page)
	_add_icon_button(page_buttons, "🗑", "Delete current page", _delete_page)
	_add_icon_button(page_buttons, "◀", "Move page up (higher priority)", _move_page.bind(-1))
	_add_icon_button(page_buttons, "▶", "Move page down", _move_page.bind(1))


func _build_conditions_ui(parent: VBoxContainer) -> void:
	var label := Label.new()
	label.text = "Conditions  (all must match)"
	label.modulate = Color(1, 1, 1, 0.7)
	parent.add_child(label)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	parent.add_child(scroll)
	_conditions_list = VBoxContainer.new()
	_conditions_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_conditions_list.add_theme_constant_override("separation", 2)
	scroll.add_child(_conditions_list)
	var add_row := HBoxContainer.new()
	add_row.add_theme_constant_override("separation", 4)
	parent.add_child(add_row)
	_condition_add_type = OptionButton.new()
	_condition_add_type.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for c in [["Switch", MESwitchCondition], ["Self Switch", MESelfSwitchCondition], ["Variable", MEVariableCondition], ["Method (custom code)", MEMethodCondition]]:
		_condition_add_type.add_item(c[0])
		_condition_add_type.set_item_metadata(_condition_add_type.item_count - 1, c[1])
	add_row.add_child(_condition_add_type)
	var add_cond := Button.new()
	add_cond.text = "+"
	add_cond.pressed.connect(_add_condition)
	add_row.add_child(add_cond)
	parent.add_child(HSeparator.new())
	var on_finish_label := Label.new()
	on_finish_label.text = "On Finish"
	on_finish_label.modulate = Color(1, 1, 1, 0.55)
	parent.add_child(on_finish_label)
	_on_finish_box = VBoxContainer.new()
	_on_finish_box.add_theme_constant_override("separation", 3)
	parent.add_child(_on_finish_box)
	parent.add_child(HSeparator.new())
	var cond_params_label := Label.new()
	cond_params_label.text = "Selected Condition"
	cond_params_label.modulate = Color(1, 1, 1, 0.55)
	parent.add_child(cond_params_label)
	parent.add_child(_condition_params)


func _build_picker() -> void:
	_picker = MECommandPicker.new()
	_picker.command_selected.connect(_on_command_picked)
	add_child(_picker)


func _add_icon_button(row: HBoxContainer, text: String, tip: String, handler: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(handler)
	row.add_child(b)


# ========================================================================
# PUBLIC API
# ========================================================================

## Opens an event node in the dock (called by the inspector button).
func open_event(event: MEEvent) -> void:
	_set_mode(Mode.EVENT)
	_event = event
	_page_index = 0 if event.pages.size() > 0 else -1
	_rebuild_all()


## Opens the common events list.
func open_common() -> void:
	_set_mode(Mode.COMMON)


## Called when the edited scene changes or a node disappears.
func handle_scene_changed() -> void:
	if _event != null and not is_instance_valid(_event):
		_event = null
		_page_index = -1
		_rebuild_all()


func wants_auto_follow() -> bool:
	return _auto_follow.button_pressed


# ========================================================================
# MODE / DATA SOURCES
# ========================================================================

func _set_mode(mode: int) -> void:
	if _mode != mode:
		_mode = mode
		if _mode == Mode.COMMON:
			_load_common_events()
	_event_ui.visible = _mode == Mode.EVENT
	_common_ui.visible = _mode == Mode.COMMON
	_rebuild_all()


func _load_common_events() -> void:
	_common_events = MEEditorUtil.ensure_common_events_file()
	_common_index = clampi(_common_index, -1, _common_events.events.size() - 1)
	_rebuild_all()


func _current_page() -> MEEventPage:
	if _mode != Mode.EVENT or _event == null:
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
	_rebuild_target_label()
	_rebuild_pages()
	_rebuild_conditions()
	_rebuild_on_finish()
	_rebuild_common_list()
	_rebuild_commands()
	_params.edit(null)
	_condition_params.edit(null)
	_selected_ref = {}
	_selected_condition_index = -1
	_rebuilding = false


func _rebuild_target_label() -> void:
	if _mode == Mode.EVENT:
		if _event == null or not is_instance_valid(_event):
			_target_label.text = "Select an MEEvent node to edit it."
			_target_label.modulate = Color(1, 1, 1, 0.7)
			return
		var scene_name := ""
		if _event.get_tree() != null and _event.get_tree().edited_scene_root != null:
			scene_name = _event.get_tree().edited_scene_root.scene_file_path.get_file()
		var shapes := 0
		for child in _event.get_children():
			if child is CollisionShape2D:
				shapes += 1
		_target_label.text = "Editing: %s%s" % [_event.name, "  (%s)" % scene_name if scene_name != "" else ""]
		if shapes == 0:
			_target_label.text += "   ⚠ add a CollisionShape2D child so triggers work"
			_target_label.modulate = Color("ffd97d")
		else:
			_target_label.modulate = Color(1, 1, 1, 1)
	else:
		_target_label.text = "Common events: %s" % MEEditorUtil.DEFAULT_COMMON_PATH
		_target_label.modulate = Color(1, 1, 1, 0.7)


func _rebuild_pages() -> void:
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
		btn.pressed.connect(func() -> void:
			_page_index = idx
			_selected_condition_index = -1
			_selected_ref = {}
			_rebuild_all())
		_pages_row.add_child(btn)


func _rebuild_conditions() -> void:
	_clear_children(_conditions_list)
	var page := _current_page()
	if page == null:
		var hint := Label.new()
		hint.text = "Add a page to edit its conditions."
		hint.modulate = Color(1, 1, 1, 0.5)
		_conditions_list.add_child(hint)
		return
	for i in page.conditions.size():
		var idx := i
		var condition: MECondition = page.conditions[i]
		var row := HBoxContainer.new()
		var btn := Button.new()
		btn.text = "%d. %s" % [i + 1, condition.summary()]
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.clip_text = true
		btn.flat = i != _selected_condition_index
		btn.pressed.connect(func() -> void:
			_selected_condition_index = idx
			_condition_params.edit(condition)
			_rebuild_conditions())
		row.add_child(btn)
		var del := Button.new()
		del.text = "×"
		del.tooltip_text = "Remove condition"
		del.pressed.connect(func() -> void: _delete_condition(idx))
		row.add_child(del)
		_conditions_list.add_child(row)


func _rebuild_on_finish() -> void:
	_clear_children(_on_finish_box)
	var page := _current_page()
	if page == null:
		return
	var row1 := HBoxContainer.new()
	row1.add_child(_make_label("Self Switch"))
	var self_combo := OptionButton.new()
	for letter in ["None", "A", "B", "C", "D"]:
		self_combo.add_item(letter)
	self_combo.selected = ["None", "A", "B", "C", "D"].find(page.on_finish_self_switch)
	self_combo.item_selected.connect(func(idx: int) -> void:
		_commit_page_edit("on_finish_self_switch", ["None", "A", "B", "C", "D"][idx]))
	row1.add_child(self_combo)
	_on_finish_box.add_child(row1)
	var row2 := HBoxContainer.new()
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
	_on_finish_box.add_child(row2)
	var row3 := HBoxContainer.new()
	row3.add_child(_make_label("Value"))
	var mode_combo := OptionButton.new()
	for mode in ["ON", "OFF", "Toggle"]:
		mode_combo.add_item(mode)
	mode_combo.selected = ["ON", "OFF", "Toggle"].find(page.on_finish_switch_mode)
	mode_combo.item_selected.connect(func(idx: int) -> void:
		_commit_page_edit("on_finish_switch_mode", ["ON", "OFF", "Toggle"][idx]))
	row3.add_child(mode_combo)
	row3.add_child(_make_label("  Trigger:"))
	var trigger_combo := OptionButton.new()
	for t in MEEventPage.TRIGGER_NAMES.values():
		trigger_combo.add_item(t)
	trigger_combo.selected = page.trigger
	trigger_combo.item_selected.connect(func(idx: int) -> void:
		_commit_page_edit("trigger", idx))
	row3.add_child(trigger_combo)
	_on_finish_box.add_child(row3)


func _rebuild_common_list() -> void:
	if _mode != Mode.COMMON:
		return
	_common_list.clear()
	if _common_events == null:
		return
	for i in _common_events.events.size():
		var page := _common_events.events[i]
		_common_list.add_item(page.page_label(i) if page != null else "(empty)")
		_common_list.select(i, false) if i == _common_index else null
	if _current_common() != null:
		_common_name_edit = null
	# Name editor lives above the command list label:
	_common_name_edit = null


func _rebuild_commands() -> void:
	_commands_tree.clear()
	var page := _active_page()
	if page == null:
		var root := _commands_tree.create_item()
		root.set_text(0, "No page selected.")
		root.set_selectable(0, false)
		_commands_label.text = "Event Commands" if _mode == Mode.EVENT else "Common Event Commands"
		return
	if _mode == Mode.COMMON:
		_commands_label.text = "Commands of: %s" % _current_common().page_label(_common_index)
	var root := _commands_tree.create_item()
	_append_command_rows(root, page.commands, page, "commands", 0)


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
		item.set_text(0, "%s◆ %s" % ["    ".repeat(depth + 1), cmd.summary()])
		item.set_tooltip(0, cmd.command_name())
		item.set_metadata(0, {"owner": owner_res, "prop": prop, "index": idx})
		if is_selected:
			item.select(0)
		if cmd is MEIfCommand:
			_append_command_rows(item, cmd.then_commands, cmd, "then_commands", depth + 1)
			if cmd.else_commands.size() > 0:
				var else_item := _commands_tree.create_item(parent_item)
				else_item.set_text(0, "%s◇ Else" % "    ".repeat(depth + 1))
				else_item.set_selectable(0, false)
				else_item.set_custom_color(0, Color(1, 1, 1, 0.45))
				_append_command_rows(else_item, cmd.else_commands, cmd, "else_commands", depth + 1)
			var end_item := _commands_tree.create_item(parent_item)
			end_item.set_text(0, "%s◇ End If" % "    ".repeat(depth + 1))
			end_item.set_selectable(0, false)
			end_item.set_custom_color(0, Color(1, 1, 1, 0.45))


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
	label.modulate = Color(1, 1, 1, 0.65)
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
	_common_index = index
	_selected_ref = {}
	_rebuild_commands()
	_params.edit(null)


func _add_common() -> void:
	if _common_events == null:
		return
	var page := MEEventPage.new()
	page.page_name = "Common %d" % (_common_events.events.size() + 1)
	var new_events := _common_events.events.duplicate(true)
	new_events.append(page)
	_commit_property(_common_events, "events", new_events, "MakerEvents: add common event")
	_common_index = new_events.size() - 1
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


# ========================================================================
# MISC
# ========================================================================

func _open_globals_editor() -> void:
	var editor := MEGlobalsEditor.new()
	add_child(editor)
	editor.open_editor()
	editor.visibility_changed.connect(func() -> void:
		if not editor.visible:
			editor.queue_free())
