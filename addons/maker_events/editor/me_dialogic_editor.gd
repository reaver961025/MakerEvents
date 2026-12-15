@tool
class_name MEDialogicTimelineEditor
extends VBoxContainer
## Embedded Dialogic 2 timeline editor inside the MakerEvents section.
##
## Edits the *actual* `.dtl` file in the project — no copies, no proprietary
## format. Round-trips with Dialogic's own editor. Character names are
## autocompleted from Dialogic's character directory and quick-insert buttons
## cover the timeline events you use most (join, conditions, choices,
## jumps, signals, waits).

signal timeline_saved(path: String)

const DtlHighlighter := preload("res://addons/maker_events/editor/me_dtl_highlighter.gd")

var _command: MEShowTimelineCommand = null
var _code: CodeEdit
var _path_edit: LineEdit
var _save_button: Button
var _status: Label
var _provider_badge: Label
var _dirty := false
var _updating := false

## Suggested file name when creating a brand new timeline (usually derived
## from the event/page name by the event editor).
var timeline_name_hint: String = ""

# Editor accent colors (adapted to dark/light by the editor theme below).
var _char_color := Color("7fb2e5")
var _tag_color := Color("e5b07f")
var _comment_color := Color(1, 1, 1, 0.45)
var _choice_color := Color("a9dc76")


func _init() -> void:
	custom_minimum_size = Vector2(0, 220)
	size_flags_vertical = Control.SIZE_EXPAND_FILL

	# --- Path row ---
	var path_row := HBoxContainer.new()
	path_row.add_theme_constant_override("separation", 6)
	add_child(path_row)

	var title := Label.new()
	title.text = "Dialogue"
	path_row.add_child(title)

	# Which system will run this file at runtime (Dialogic 2 / Dialogue
	# Manager / built-in box), so the author writes the right syntax.
	_provider_badge = Label.new()
	_provider_badge.add_theme_font_size_override("font_size", 11)
	path_row.add_child(_provider_badge)
	_update_provider_badge("")

	_path_edit = LineEdit.new()
	_path_edit.placeholder_text = "res://dialogic/timelines/….dtl  ·  .txt for the built-in box  ·  .dialogue for Dialogue Manager"
	_path_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_path_edit.text_changed.connect(_on_path_edited)
	path_row.add_child(_path_edit)

	var browse := MenuButton.new()
	browse.text = "Existing…"
	browse.tooltip_text = "Pick an existing timeline"
	browse.about_to_popup.connect(_fill_browse_menu)
	browse.get_popup().index_pressed.connect(_on_browse_selected)
	path_row.add_child(browse)

	var open_d := Button.new()
	open_d.text = "Open in Dialogic"
	open_d.tooltip_text = "Opens this timeline with Dialogic's editor (when Dialogic is installed)"
	open_d.pressed.connect(_open_in_dialogic)
	path_row.add_child(open_d)

	# --- Quick insert row ---
	var insert_row := HBoxContainer.new()
	insert_row.add_theme_constant_override("separation", 4)
	add_child(insert_row)
	_insert_button(insert_row, "Join", "join  character_name")
	_insert_button(insert_row, "Leave", "leave  character_name")
	_insert_button(insert_row, "If", "if {me_switch}:\n\tResponse when true\n")
	_insert_button(insert_row, "Else", "else:\n\tResponse when false\n")
	_insert_button(insert_row, "Choice", "- Option text\n\tResponse text\n")
	_insert_button(insert_row, "Jump", "jump timeline_name/label_name")
	_insert_button(insert_row, "Label", "label label_name")
	_insert_button(insert_row, "Signal", '[signal arg="my_signal"]')
	_insert_button(insert_row, "Wait", '[wait time="1.0"]')

	# --- Code editor ---
	_code = CodeEdit.new()
	_code.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_code.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_code.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_code.syntax_highlighter = DtlHighlighter.new()
	_code.code_completion_enabled = true
	_code.code_completion_requested.connect(_fill_completions)
	_code.text_changed.connect(_on_text_changed)
	add_child(_code)

	# --- Save row ---
	var save_row := HBoxContainer.new()
	save_row.add_theme_constant_override("separation", 6)
	add_child(save_row)
	_save_button = Button.new()
	_save_button.text = "Save timeline"
	_save_button.pressed.connect(save)
	save_row.add_child(_save_button)
	var reload := Button.new()
	reload.text = "Reload from disk"
	reload.tooltip_text = "Discard edits and re-read the file"
	reload.pressed.connect(reload_from_disk)
	save_row.add_child(reload)
	_status = Label.new()
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.modulate = Color(1, 1, 1, 0.6)
	save_row.add_child(_status)


func show_timeline(command: MEShowTimelineCommand) -> void:
	_command = command
	visible = true
	_path_edit.text = command.timeline_path
	_update_provider_badge(command.timeline_path)
	reload_from_disk()


## Which runtime provider would run this file right now: pinned by project
## setting, or inferred from the file extension when set to "auto".
func _update_provider_badge(path: String) -> void:
	var pinned: String = ProjectSettings.get_setting("maker_events/dialogue/provider", "auto")
	var label := "auto"
	if path.ends_with(".dtl"):
		label = "Dialogic 2"
	elif path.ends_with(".dialogue"):
		label = "Dialogue Manager"
	elif path.ends_with(".txt"):
		label = "built-in text box"
	if pinned != "auto":
		label = "%s (pinned: %s)" % [label, pinned]
	_provider_badge.text = "· runs via %s" % label
	_provider_badge.modulate = Color(1, 1, 1, 0.55)


func reload_from_disk() -> void:
	_updating = true
	if _command == null:
		_code.text = ""
		_status.text = "No timeline command selected."
		_updating = false
		return
	_code.text = MEEditorUtil.load_timeline_text(_command.timeline_path)
	_dirty = false
	_update_status()
	if MEEditorUtil.dialogic_installed():
		MEEditorUtil.refresh_dialogic_directories()
	_updating = false


func save() -> void:
	if _command == null:
		return
	var text := _code.text
	if _command.timeline_path == "":
		var suggested: String = timeline_name_hint
		if suggested == "":
			suggested = "timeline"
		var new_path := MEEditorUtil.create_timeline(suggested, text)
		if new_path == "":
			_status.text = "Could not create timeline."
			return
		_command.timeline_path = new_path
		_path_edit.text = new_path
	else:
		if not MEEditorUtil.save_timeline_text(_command.timeline_path, text):
			_status.text = "Could not save timeline."
			return
	_dirty = false
	_update_status()
	timeline_saved.emit(_command.timeline_path)


# --- internals ---------------------------------------------------------

func _on_path_edited(text: String) -> void:
	if _updating or _command == null:
		return
	if _dirty and _command.timeline_path != "" and _command.timeline_path != text:
		# Flush pending edits to the previous file before switching.
		MEEditorUtil.save_timeline_text(_command.timeline_path, _code.text)
	_command.timeline_path = text
	_dirty = false
	_update_provider_badge(text)
	reload_from_disk()


func _on_text_changed() -> void:
	if _updating:
		return
	_dirty = true
	_update_status()
	# Optional newline auto-indent: keep 1 tab when the line opens a choice.
	var caret := _code.get_caret_line()
	if caret > 0:
		var prev := _code.get_line(caret - 1)
		if prev.begins_with("- ") and _code.get_line(caret).strip_edges() == "":
			_code.insert_text_at_caret("\t")


func _update_status() -> void:
	if _command == null:
		_status.text = ""
		return
	var path_text := _command.timeline_path if _command.timeline_path != "" else "(new)"
	_status.text = "%s%s" % [path_text.get_file(), "  •  unsaved changes" if _dirty else "  •  saved"]


func _fill_browse_menu() -> void:
	# MenuButton popup is filled through the signal; rebuild entries here.
	var menu: PopupMenu = _find_browse_popup()
	if menu == null:
		return
	menu.clear()
	var identifiers := MEEditorUtil.timeline_identifiers()
	if identifiers.is_empty() and not MEEditorUtil.dialogic_installed():
		menu.add_item("Dialogic is not installed")
		menu.set_item_disabled(0, true)
		return
	if identifiers.is_empty():
		menu.add_item("(no timelines yet)")
		menu.set_item_disabled(0, true)
		return
	for id in identifiers:
		menu.add_item(id)


func _find_browse_popup() -> PopupMenu:
	# The MenuButton created in _init; look it up among children.
	for child in get_children():
		if child is HBoxContainer:
			for sub in child.get_children():
				if sub is MenuButton and sub.text == "Existing…":
					return sub.get_popup()
	return null


func _on_browse_selected(index: int) -> void:
	var menu := _find_browse_popup()
	if menu == null:
		return
	var id := menu.get_item_text(index)
	if _command != null:
		var path: String = MEEditorUtil.timeline_directory().get(id, "")
		if path != "":
			if _dirty and _command.timeline_path != "":
				MEEditorUtil.save_timeline_text(_command.timeline_path, _code.text)
			_command.timeline_path = path
			_path_edit.text = path
			reload_from_disk()


func _open_in_dialogic() -> void:
	if _command == null or _command.timeline_path == "":
		_status.text = "Save the timeline first."
		return
	if not MEEditorUtil.dialogic_installed():
		_status.text = "Dialogic 2 is not installed in this project."
		return
	if _dirty:
		save()
	var editor_interface = Engine.get_singleton("EditorInterface")
	editor_interface.select_file(_command.timeline_path)
	# Let the editor open the file with its default (Dialogic) editor.
	editor_interface.edit_resource(load(_command.timeline_path))


func _insert_button(row: HBoxContainer, label: String, snippet: String) -> void:
	var b := Button.new()
	b.text = label
	b.tooltip_text = "Insert: %s" % snippet.replace("\n", "\\n")
	b.pressed.connect(func() -> void:
		if _code == null:
			return
		_code.insert_text_at_caret(snippet)
		_code.grab_focus())
	b.focus_mode = Control.FOCUS_NONE
	row.add_child(b)


func _fill_completions() -> void:
	var line := _code.get_line(_code.get_caret_line())
	var caret_col := _code.get_caret_column()
	var prefix := line.substr(0, caret_col)
	# Suggest character names at the start of a line (Dialogue/Join/Leave).
	var stripped := prefix.strip_edges()
	var token := stripped.split(" ")[0] if stripped != "" else ""
	var lower_token := token.to_lower()
	for char_name in MEEditorUtil.character_names():
		if lower_token == "" or char_name.to_lower().begins_with(lower_token):
			_code.add_code_completion_option(CodeEdit.KIND_CLASS, char_name, char_name, _char_color, null)
	_code.update_code_completion_options(true)
