@tool
class_name MEGlobalsEditor
extends ConfirmationDialog
## Edits the project-wide switch/variable database (MEGlobals .tres).
## The MV equivalent of System > Switches/Variables, side by side.

var _switch_list: VBoxContainer
var _variable_list: VBoxContainer
var _globals: MEGlobals = null


func _init() -> void:
	title = "MakerEvents — Switches & Variables"
	ok_button_text = "Save"
	min_size = Vector2(560, 420)
	confirmed.connect(save)

	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 16)
	add_child(columns)

	_switch_list = _make_column(columns, "Switches (global booleans)")
	_variable_list = _make_column(columns, "Variables (global values)")


func open_editor() -> void:
	_globals = MEEditorUtil.ensure_globals_file()
	refresh_lists()
	popup_centered()


func refresh_lists() -> void:
	_fill_list(_switch_list, _globals.switches)
	_fill_list(_variable_list, _globals.variables)


func _make_column(parent: Control, title_text: String) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(column)
	var label := Label.new()
	label.text = title_text
	label.modulate = Color(1, 1, 1, 0.7)
	column.add_child(label)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 3)
	scroll.add_child(list)
	return list


func _fill_list(list: VBoxContainer, names: PackedStringArray) -> void:
	for child in list.get_children():
		child.queue_free()
	for i in names.size():
		list.add_child(_make_row(list, names, i))
	var add := Button.new()
	add.text = "+ Add"
	add.focus_mode = Control.FOCUS_NONE
	var container_ref := list
	add.pressed.connect(func() -> void:
		container_ref.add_child(_make_row(container_ref, names, -1)))
	list.add_child(add)


func _make_row(list: VBoxContainer, names: PackedStringArray, index: int) -> HBoxContainer:
	var row := HBoxContainer.new()
	var line := LineEdit.new()
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if index >= 0:
		line.text = names[index]
	line.placeholder_text = "snake_case_name"
	# Edits go straight into the backing PackedStringArray.
	line.text_changed.connect(func(t: String) -> void:
		if index >= 0:
			names[index] = t)
	row.add_child(line)
	var del := Button.new()
	del.text = "×"
	del.focus_mode = Control.FOCUS_NONE
	del.pressed.connect(func() -> void:
		row.queue_free())
	row.add_child(del)
	return row


func _collect(list: VBoxContainer) -> PackedStringArray:
	var out := PackedStringArray()
	for row in list.get_children():
		if row is HBoxContainer:
			for child in row.get_children():
				if child is LineEdit and child.text.strip_edges() != "":
					if not out.has(child.text.strip_edges()):
						out.append(child.text.strip_edges())
	return out


func save() -> void:
	if _globals == null:
		return
	_globals.switches = _collect(_switch_list)
	_globals.variables = _collect(_variable_list)
	MEEditorUtil.save_resource(_globals)
