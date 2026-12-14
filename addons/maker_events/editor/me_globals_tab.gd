@tool
class_name MEGlobalsTab
extends VBoxContainer
## The project-wide switch/variable database as a tab of the MakerEvents
## section (the MV equivalent of System > Switches/Variables).
##
## Two searchable columns: global switches (booleans) and global variables.
## Edits write straight into the MEGlobals .tres with a short debounce, and
## new names are usable immediately in conditions/commands (auto-complete).

var _globals: MEGlobals = null
var _switch_rows: VBoxContainer
var _variable_rows: VBoxContainer
var _switch_search: LineEdit
var _variable_search: LineEdit
var _switch_count: Label
var _variable_count: Label
var _save_timer: Timer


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

	var variables := METheme.make_section(columns, "GLOBAL VARIABLES  ·  values", METheme.HIGHLIGHT)
	variables.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	variables.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_fill_column(variables, false)

	var hint := Label.new()
	hint.text = "Names are snake_case. Switches/variables used by conditions, commands and On Finish are registered here automatically."
	hint.modulate = Color(1, 1, 1, 0.45)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(hint)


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
	_refresh_lists()


func _refresh_lists() -> void:
	if _globals == null:
		return
	_fill_list(_switch_rows, _globals.switches, _switch_search.text, true)
	_fill_list(_variable_rows, _globals.variables, _variable_search.text, false)
	_switch_count.text = "%d switch(es)" % _globals.switches.size()
	_variable_count.text = "%d variable(s)" % _globals.variables.size()


func _fill_list(list: VBoxContainer, names: PackedStringArray, filter: String, is_switches: bool) -> void:
	if list == null:
		return
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()
	filter = filter.to_lower()
	for i in names.size():
		if filter != "" and not names[i].to_lower().contains(filter):
			continue
		list.add_child(_make_row(i, is_switches))
	if filter == "" and names.is_empty():
		var empty := Label.new()
		empty.text = "No entries yet — add one below."
		empty.modulate = Color(1, 1, 1, 0.35)
		list.add_child(empty)


func _make_row(index: int, is_switches: bool) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	var num := Label.new()
	num.text = "%03d" % (index + 1)
	num.modulate = Color(1, 1, 1, 0.35)
	row.add_child(num)
	var line := LineEdit.new()
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.text = _names(is_switches)[index]
	line.placeholder_text = "snake_case_name"
	line.text_changed.connect(func(t: String) -> void: _rename(index, t, is_switches))
	line.text_submitted.connect(func(_t: String) -> void: _save())
	row.add_child(line)
	row.add_child(METheme.icon_button("×", "Remove entry", _remove.bind(index, is_switches)))
	return row


func _names(is_switches: bool) -> PackedStringArray:
	return _globals.switches if is_switches else _globals.variables


## PackedStringArray is passed by value, so edits go through the resource:
## copy, mutate, write the whole array back.
func _rename(index: int, value: String, is_switches: bool) -> void:
	if _globals == null or index < 0 or index >= _names(is_switches).size():
		return
	var arr := _names(is_switches)
	arr[index] = value.strip_edges()
	if is_switches:
		_globals.switches = arr
	else:
		_globals.variables = arr
	_schedule_save()


func _remove(index: int, is_switches: bool) -> void:
	if _globals == null or index < 0 or index >= _names(is_switches).size():
		return
	var arr := _names(is_switches)
	arr.remove_at(index)
	if is_switches:
		_globals.switches = arr
	else:
		_globals.variables = arr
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
