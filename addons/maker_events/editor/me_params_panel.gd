@tool
class_name MEParamsPanel
extends ScrollContainer
## Generic parameter form for commands and conditions.
##
## Builds one control per exported property of the edited resource — the same
## idea as MV's per-command dialog, but generated straight from the resource's
## properties so custom commands get their editor UI for free.
##
## Special cases:
## - enum-hinted ints/Strings -> OptionButton
## - Resource properties      -> EditorResourcePicker
## - multiline strings        -> TextEdit
## - Arrays                   -> small list editor with per-row LineEdits
## - MEShowTimelineCommand    -> delegates to the integrated Dialogic editor

signal value_changed
## Emitted whenever a different resource starts being edited (so hosts can
## update their "Parameters · <command>" headers).
signal edited_changed(edited: Resource)

const DIALOGIC_COMMAND_PATH := "res://addons/maker_events/resources/commands/me_show_timeline_command.gd"

var _edited: Resource = null
var _grid: GridContainer
var _form: VBoxContainer
var _updating := false

## First-edit snapshots per property, taken by the editor to build undoable
## actions (see take_property_snapshot()).
var _old_cache: Dictionary = {}

## When editing a timeline command, the editor injects its Dialogic editor here.
var dialogic_editor: Control = null

## For nice "New timeline" names.
var timeline_name_hint: String = ""

## Shown when nothing is edited (hosts customize it per context).
var empty_hint: String = "Select a command to edit it."


func _init() -> void:
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_form = VBoxContainer.new()
	_form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_form)


func edit(res: Resource) -> void:
	var changed := res != _edited
	_edited = res
	_old_cache.clear()
	_rebuild()
	if changed:
		edited_changed.emit(_edited)


## Returns {prop: first_value_before_edits} for every property touched since
## the last call, so the editor can wrap edits into one merged undo step.
func take_property_snapshot() -> Dictionary:
	if _old_cache.is_empty():
		return {}
	var snap := _old_cache.duplicate()
	_old_cache.clear()
	return snap


func _rebuild() -> void:
	_updating = true
	for child in _form.get_children():
		child.queue_free()
	_grid = GridContainer.new()
	_grid.columns = 2
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 8)
	_grid.add_theme_constant_override("v_separation", 6)
	_form.add_child(_grid)
	if dialogic_editor != null:
		dialogic_editor.visible = false
	if _edited == null:
		var hint := Label.new()
		hint.text = empty_hint
		hint.modulate = Color(1, 1, 1, 0.55)
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_form.add_child(hint)
		_updating = false
		return
	for prop in _edited.get_property_list():
		var name: String = prop["name"]
		if not (name.begins_with("metadata/") or prop["usage"] & PROPERTY_USAGE_EDITOR):
			continue
		if not prop["usage"] & PROPERTY_USAGE_STORAGE:
			continue
		if name == "resource_name" or name == "resource_local_to_scene" or name == "note":
			continue
		if name == "script" or name.begins_with("resource_"):
			continue
		_add_property_row(prop)
	_add_note_row()
	# Timeline commands get the embedded Dialogic editor tab.
	if dialogic_editor != null and _edited is MEShowTimelineCommand:
		dialogic_editor.show_timeline(_edited)
	_updating = false


func _add_property_row(prop: Dictionary) -> void:
	var prop_name: String = prop["name"]
	var label_text := prop_name.capitalize()
	var hint: String = prop["hint_string"] if prop.get("hint_string") != null else ""
	var editor := _make_editor(prop_name, prop["type"], prop["hint"], hint)
	if editor == null:
		return
	var label := Label.new()
	label.text = label_text
	label.tooltip_text = _edited.get("note") if false else ""
	_grid.add_child(label)
	var wrap := HBoxContainer.new()
	wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrap.add_child(editor)
	if editor.has_meta("expand"):
		editor.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_child(wrap)


func _add_note_row() -> void:
	var label := Label.new()
	label.text = "Note"
	_grid.add_child(label)
	var edit := LineEdit.new()
	edit.text = _edited.note
	edit.placeholder_text = "optional, shown in the command list"
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit.text_changed.connect(func(t: String) -> void:
		_edited.note = t
		value_changed.emit())
	_grid.add_child(edit)


func _make_editor(prop_name: String, type: int, hint: int, hint_string: String) -> Control:
	var get_value := func() -> Variant: return _edited.get(prop_name)
	var set_value := func(v: Variant) -> void:
		if _updating:
			return
		if not _old_cache.has(prop_name):
			_old_cache[prop_name] = _edited.get(prop_name)
		_edited.set(prop_name, v)
		value_changed.emit()

	match type:
		TYPE_BOOL:
			var box := CheckBox.new()
			box.button_pressed = get_value.call()
			box.toggled.connect(func(v: bool) -> void: set_value.call(v))
			return box
		TYPE_INT:
			if hint == PROPERTY_HINT_ENUM:
				return _make_enum_editor(prop_name, hint_string, get_value, set_value, false)
			var spin := SpinBox.new()
			spin.min_value = -2147483647
			spin.max_value = 2147483647
			spin.value = int(get_value.call())
			spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			spin.value_changed.connect(func(v: float) -> void: set_value.call(int(v)))
			spin.set_meta("expand", true)
			return spin
		TYPE_FLOAT:
			var spin := SpinBox.new()
			spin.step = 0.05
			spin.min_value = -100000
			spin.max_value = 100000
			spin.value = float(get_value.call())
			spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			spin.value_changed.connect(func(v: float) -> void: set_value.call(v))
			spin.set_meta("expand", true)
			return spin
		TYPE_STRING:
			if hint == PROPERTY_HINT_ENUM or (hint == PROPERTY_HINT_NONE and hint_string != "" and _looks_like_enum(hint_string)):
				return _make_enum_editor(prop_name, hint_string, get_value, set_value, true)
			if hint == PROPERTY_HINT_MULTILINE_TEXT:
				var box := TextEdit.new()
				box.text = str(get_value.call())
				box.custom_minimum_size = Vector2(0, 72)
				box.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
				box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				box.text_changed.connect(func() -> void: set_value.call(box.text))
				box.set_meta("expand", true)
				return box
			if hint == PROPERTY_HINT_FILE or hint == PROPERTY_HINT_GLOBAL_FILE:
				var picker := LineEdit.new()
				picker.text = str(get_value.call())
				picker.placeholder_text = "res://..."
				picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				picker.text_changed.connect(func(t: String) -> void: set_value.call(t))
				picker.set_meta("expand", true)
				return picker
			var line := LineEdit.new()
			line.text = str(get_value.call())
			line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			line.text_changed.connect(func(t: String) -> void: set_value.call(t))
			line.set_meta("expand", true)
			return line
		TYPE_COLOR:
			var pick := ColorPickerButton.new()
			pick.color = get_value.call()
			pick.color_changed.connect(func(c: Color) -> void: set_value.call(c))
			return pick
		TYPE_VECTOR2:
			var vec := _make_vector2_editor(get_value, set_value)
			return vec
		TYPE_NODE_PATH:
			var line := LineEdit.new()
			line.text = str(get_value.call())
			line.placeholder_text = "NodePath relative to the event"
			line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			line.text_changed.connect(func(t: String) -> void: set_value.call(NodePath(t)))
			line.set_meta("expand", true)
			return line
		TYPE_OBJECT:
			var pick := EditorResourcePicker.new()
			var current: Variant = get_value.call()
			if current is Resource:
				pick.edited_resource = current
			var base_type := hint_string.split("/")[0].strip_edges() if hint_string != "" else "Resource"
			pick.base_type = base_type
			pick.resource_changed.connect(func(r: Resource) -> void: set_value.call(r))
			pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			pick.set_meta("expand", true)
			return pick
		TYPE_ARRAY:
			return _make_array_editor(get_value, set_value)
		_:
			return null


func _looks_like_enum(hint_string: String) -> bool:
	# @export_enum on a String stores comma separated options.
	return hint_string.find(",") >= 0 and hint_string.find(":") == -1 or hint_string.find(",") >= 0


func _make_enum_editor(prop_name: String, hint_string: String, get_value: Callable, set_value: Callable, is_string: bool) -> Control:
	var box := OptionButton.new()
	var options := hint_string.split(",")
	var current: Variant = get_value.call()
	var current_index := 0
	for i in options.size():
		var option_text: String = options[i]
		var option_value := i
		var colon := option_text.find(":")
		if colon >= 0:
			option_value = int(option_text.substr(colon + 1))
			option_text = option_text.substr(0, colon)
		box.add_item(option_text.strip_edges(), i)
		var matches := (str(current) == option_text) if is_string else (int(current) == option_value)
		if matches:
			current_index = i
	box.selected = current_index
	box.item_selected.connect(func(idx: int) -> void:
		var option_text: String = options[idx]
		var colon := option_text.find(":")
		if is_string:
			set_value.call(option_text.substr(0, colon).strip_edges() if colon >= 0 else option_text.strip_edges())
		else:
			set_value.call(int(option_text.substr(colon + 1)) if colon >= 0 else idx))
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.set_meta("expand", true)
	return box


func _make_vector2_editor(get_value: Callable, set_value: Callable) -> Control:
	var wrap := HBoxContainer.new()
	var v: Vector2 = get_value.call()
	for axis in 2:
		var spin := SpinBox.new()
		spin.min_value = -100000
		spin.max_value = 100000
		spin.step = 1.0
		spin.value = v[axis]
		spin.custom_minimum_size = Vector2(90, 0)
		var axis_capture := axis
		spin.value_changed.connect(func(val: float) -> void:
			var cur: Vector2 = get_value.call()
			cur[axis_capture] = val
			set_value.call(cur))
		wrap.add_child(spin)
	return wrap


func _make_array_editor(get_value: Callable, set_value: Callable) -> Control:
	var wrap := VBoxContainer.new()
	wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 3)
	wrap.add_child(list)

	var add := Button.new()
	add.text = "+ Add argument"
	add.pressed.connect(func() -> void:
		var cur: Array = get_value.call()
		cur.append("")
		set_value.call(cur)
		_refresh_array_rows(list, get_value, set_value))
	wrap.add_child(add)
	_refresh_array_rows(list, get_value, set_value)
	return wrap


## Rebuilds the rows of an untyped-array editor (method instead of closure:
## lambdas cannot capture themselves while being defined).
func _refresh_array_rows(list: VBoxContainer, get_value: Callable, set_value: Callable) -> void:
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()
	var arr: Array = get_value.call()
	for i in arr.size():
		var row := HBoxContainer.new()
		var idx := i
		var line := LineEdit.new()
		line.text = str(arr[i])
		line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.text_changed.connect(func(t: String) -> void:
			var cur: Array = get_value.call()
			cur[idx] = _coerce(t)
			set_value.call(cur))
		row.add_child(line)
		var del := Button.new()
		del.text = "×"
		del.tooltip_text = "Remove"
		del.pressed.connect(func() -> void:
			var cur: Array = get_value.call()
			cur.remove_at(idx)
			set_value.call(cur)
			_refresh_array_rows(list, get_value, set_value))
		row.add_child(del)
		list.add_child(row)


func _coerce(text: String) -> Variant:
	if text.is_valid_int():
		return text.to_int()
	if text.is_valid_float():
		return text.to_float()
	if text == "true":
		return true
	if text == "false":
		return false
	return text
