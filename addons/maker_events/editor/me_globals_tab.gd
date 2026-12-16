@tool
class_name MEGlobalsTab
extends VBoxContainer
## The project-wide switch/variable database as a tab of the MakerEvents
## section (the MV equivalent of System > Switches/Variables).
##
## v2.0.0:
## - Renaming an entry refactors every reference across the project through
##   MEProjectIndex (the v1.2.x rename silently broke commands).
## - Deleting asks first when commands/conditions still reference the entry.
## - Variables show their declared type; categories group rows like folders.

const INDEX_SCRIPT := "res://addons/maker_events/editor/me_project_index.gd"

var _globals: MEGlobals = null
var _switch_rows: VBoxContainer
var _variable_rows: VBoxContainer
var _switch_search: LineEdit
var _variable_search: LineEdit
var _switch_count: Label
var _variable_count: Label
var _save_timer: Timer
var _index: Object = null
var _renaming := {}  # "s12"/"v3" -> original name, while a rename is pending


func _init() -> void:
	name = "GlobalsTab"
	add_theme_constant_override("separation", 8)

	_save_timer = Timer.new()
	_save_timer.one_shot = true
	_save_timer.wait_time = 0.6
	_save_timer.timeout.connect(_save)
	add_child(_save_timer)

	var columns := HBoxContainer.new()
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	columns.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 10)
	add_child(columns)

	var switches := METheme.make_section(columns, "GLOBAL SWITCHES  ·  booleans", METheme.ACCENT)
	switches.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	switches.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_fill_column(switches, true)

	var variables := METheme.make_section(columns, "GLOBAL VARIABLES  ·  typed", METheme.HIGHLIGHT)
	variables.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	variables.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_fill_column(variables, false)

	var hint := Label.new()
	hint.text = "Renaming an entry updates every command, condition and page that references it. Deleting checks references first."
	hint.modulate = Color(1, 1, 1, 0.45)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(hint)


## The project index, loaded by path (class cache may be stale headless).
func _project_index() -> Object:
	if _index == null:
		_index = load(INDEX_SCRIPT)
	return _index


func _fill_column(section: VBoxContainer, is_switches: bool) -> void:
	var search := LineEdit.new()
	search.placeholder_text = "Search…"
	search.clear_button_enabled = true
	section.add_child(search)
	var card := PanelContainer.new()
	card.theme_type_variation = "MEPanel"
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	section.add_child(card)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	card.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 3)
	scroll.add_child(list)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 4)
	section.add_child(buttons)
	var count := Label.new()
	count.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	section.add_child(count)
	if is_switches:
		_switch_search = search
		_switch_rows = list
		_switch_count = count
		search.text_changed.connect(func(_t: String) -> void: _refresh_lists())
		buttons.add_child(METheme.icon_button("+ Add switch", "Register a new global switch", _add_switch.bind(""), METheme.ACCENT))
	else:
		_variable_search = search
		_variable_rows = list
		_variable_count = count
		search.text_changed.connect(func(_t: String) -> void: _refresh_lists())
		buttons.add_child(METheme.icon_button("+ Add variable", "Register a new global variable", _add_variable.bind(""), METheme.HIGHLIGHT))


## Reloads the .tres and rebuilds both lists.
func refresh() -> void:
	_globals = MEEditorUtil.ensure_globals_file()
	_renaming = {}
	_refresh_lists()


func _refresh_lists() -> void:
	if _globals == null:
		return
	_fill_list(_switch_rows, _globals.switch_names(), _switch_search.text, true)
	_fill_list(_variable_rows, _globals.variable_names(), _variable_search.text, false)
	_switch_count.text = "%d switch(es)" % _globals.switches.size()
	_variable_count.text = "%d variable(s)" % _globals.variables.size()


func _fill_list(list: VBoxContainer, names: PackedStringArray, filter: String, is_switches: bool) -> void:
	if list == null:
		return
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()
	filter = filter.to_lower()
	var last_category := ""
	for i in names.size():
		if filter != "" and not names[i].to_lower().contains(filter):
			continue
		var category := _globals.get_variable_category(names[i]) if not is_switches else _globals.get_switch_category(names[i])
		if category != "" and category != last_category:
			last_category = category
			var header := Label.new()
			header.text = "▸ %s" % category.to_upper()
			header.modulate = Color(1, 1, 1, 0.55)
			header.add_theme_font_size_override("font_size", 11)
			list.add_child(header)
		list.add_child(_make_row(i, names[i], is_switches))
	if filter == "" and names.is_empty():
		var empty := Label.new()
		empty.text = "No entries yet — add one below."
		empty.modulate = Color(1, 1, 1, 0.35)
		list.add_child(empty)


func _make_row(index: int, entry_name: String, is_switches: bool) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	var num := Label.new()
	num.text = "%03d" % (index + 1)
	num.modulate = Color(1, 1, 1, 0.35)
	row.add_child(num)
	row.set_meta("entry_name", entry_name)
	var line := LineEdit.new()
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.text = entry_name
	line.placeholder_text = "snake_case_name"
	line.text_changed.connect(func(_t: String) -> void: _renaming[_column_key(index, is_switches)] = entry_name)
	line.focus_exited.connect(_commit_rename.bind(index, entry_name, is_switches))
	line.text_submitted.connect(func(_t: String) -> void: _commit_rename(index, entry_name, is_switches))
	row.add_child(line)
	if not is_switches:
		var type_label := Label.new()
		type_label.text = _globals.get_variable_type(entry_name)
		type_label.modulate = Color(1, 1, 1, 0.5)
		type_label.custom_minimum_size = Vector2(46, 0)
		row.add_child(type_label)
	row.add_child(METheme.icon_button("🔍", "Find usages across the project", _find_usages.bind(entry_name, is_switches)))
	row.add_child(METheme.icon_button("×", "Remove entry (checks references)", _remove.bind(index, entry_name, is_switches)))
	return row


func _column_key(index: int, is_switches: bool) -> String:
	return ("s" if is_switches else "v") + str(index)


## Commits a rename on submit/focus-loss: declaration + every reference in
## scenes and common events, through MEProjectIndex (one pass, one save).
func _commit_rename(index: int, old_name: String, is_switches: bool) -> void:
	var names := _globals.switch_names() if is_switches else _globals.variable_names()
	if index < 0 or index >= names.size() or names[index] != old_name:
		# The list was rebuilt under us; nothing to commit.
		return
	var row: HBoxContainer = _row_of(index, old_name, is_switches)
	if row == null:
		return
	var line: LineEdit = null
	for child in row.get_children():
		if child is LineEdit:
			line = child
			break
	if line == null:
		return
	var new_name := line.text.strip_edges()
	if new_name == "" or new_name == old_name:
		line.text = old_name
		return
	var kind := "switch" if is_switches else "variable"
	var result: Dictionary = _project_index().rename(kind, old_name, new_name)
	if not result.get("ok", false):
		MEEditorUtil.notify(str(result.get("error", "rename failed")))
		line.text = old_name
		return
	MEEditorUtil.notify("Renamed %s '%s' → '%s' (%d reference(s) updated)" % [kind, old_name, new_name, int(result.get("usages_updated", 0))])
	refresh()


## Finds the visible row widget whose LineEdit holds `entry_name` (the
## edited text differs while a rename is pending, so match on the tracked
## original name stored in the row metadata instead).
func _row_of(index: int, entry_name: String, is_switches: bool) -> HBoxContainer:
	var list: VBoxContainer = _switch_rows if is_switches else _variable_rows
	for child in list.get_children():
		if child is HBoxContainer and str(child.get_meta("entry_name", "")) == entry_name:
			return child
	return null


## Find-usages popup: lists every command/condition/page referencing the
## entry, scene by scene.
func _find_usages(entry_name: String, is_switches: bool) -> void:
	var kind := "switch" if is_switches else "variable"
	var usages: Array = _project_index().find_usages(kind, entry_name)
	var lines := PackedStringArray()
	for usage in usages:
		lines.append("%s · %s · %s" % [str(usage.get("scene", "")), str(usage.get("event", "")), str(usage.get("label", ""))])
	MEEditorUtil.notify("%s '%s' — %d usage(s)\n%s" % [kind.capitalize(), entry_name, usages.size(), "\n".join(lines)])


## Deleting checks references first and asks; confirmed deletes proceed.
func _remove(index: int, entry_name: String, is_switches: bool) -> void:
	if _globals == null:
		return
	var kind := "switch" if is_switches else "variable"
	var usages: Array = _project_index().find_usages(kind, entry_name)
	if usages.size() > 0:
		MEEditorUtil.confirm_dialog(
			"'%s' is referenced in %d place(s).\nDelete it anyway? Those references will point at a missing name." % [entry_name, usages.size()],
			_do_remove.bind(entry_name, is_switches),
			"Delete anyway")
		return
	_do_remove(entry_name, is_switches)


func _do_remove(entry_name: String, is_switches: bool) -> void:
	if is_switches:
		_globals.remove_switch(entry_name)
	else:
		_globals.remove_variable(entry_name)
	_refresh_lists()
	_save()


func _add_switch(name_text: String) -> void:
	_globals.ensure_switch(name_text)
	_refresh_lists()
	_save()


func _add_variable(name_text: String) -> void:
	_globals.ensure_variable(name_text)
	_refresh_lists()
	_save()


func _schedule_save() -> void:
	_save_timer.start()


func _save() -> void:
	if _globals == null:
		return
	MEEditorUtil.save_resource(_globals)
