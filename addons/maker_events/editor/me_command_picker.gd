@tool
class_name MECommandPicker
extends ConfirmationDialog
## The "Event Commands" insertion window, RPG Maker MV style:
## every registered command type grouped by category, searchable.

signal command_selected(command: MECommand)

var _tree: Tree
var _search: LineEdit
var _classes: Array = []  # of {"script": GDScript, "name": String, "category": String}
var _filtered_classes: Array = []


func _init() -> void:
	title = "Insert Command  ·  MakerEvents"
	ok_button_text = "Insert"
	get_ok_button().disabled = true
	min_size = Vector2(460, 540)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	add_child(box)

	_search = LineEdit.new()
	_search.placeholder_text = "Search commands…"
	_search.clear_button_enabled = true
	_search.text_changed.connect(func(_t: String) -> void: _fill_tree())
	box.add_child(_search)

	_tree = Tree.new()
	_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tree.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tree.hide_root = true
	_tree.item_activated.connect(_on_activated)
	_tree.item_selected.connect(func() -> void: get_ok_button().disabled = false)
	box.add_child(_tree)

	confirmed.connect(_emit_selection)


func _popup() -> void:
	_collect_classes()
	_search.text = ""
	_fill_tree()
	popup_centered()


func _collect_classes() -> void:
	if not _classes.is_empty():
		return
	var builtins := ProjectSettings.get_global_class_list()
	for entry in builtins:
		var script = load(entry["path"])
		if script == null:
			continue
		var walk = script
		var is_command := false
		while walk != null:
			if walk.resource_path == "res://addons/maker_events/resources/me_command.gd":
				is_command = true
				break
			walk = walk.get_base_script()
		if not is_command:
			continue
		var instance: MECommand = script.new()
		if instance == null:
			continue
		_classes.append({
			"script": script,
			"name": instance.command_name(),
			"category": script.category(),
			"path": entry["path"],
		})
	_classes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["category"] != b["category"]:
			return a["category"] < b["category"]
		return a["name"] < b["name"])


func _fill_tree() -> void:
	_tree.clear()
	var root := _tree.create_item()
	var filter := _search.text.to_lower()
	var current_category := ""
	var category_item: TreeItem = null
	_filtered_classes.clear()
	for entry in _classes:
		if filter != "" and not entry["name"].to_lower().contains(filter) \
				and not entry["category"].to_lower().contains(filter):
			continue
		if entry["category"] != current_category or category_item == null:
			current_category = entry["category"]
			category_item = _tree.create_item(root)
			category_item.set_text(0, current_category.to_upper())
			category_item.set_selectable(0, false)
			category_item.set_custom_color(0, METheme.category_color(current_category))
			var cat_icon := METheme.category_icon(current_category)
			if cat_icon != null:
				category_item.set_icon(0, cat_icon)
				category_item.set_icon_modulate(0, METheme.category_color(current_category))
		var item := _tree.create_item(category_item)
		item.set_text(0, entry["name"])
		var icon := METheme.category_icon(entry["category"])
		if icon != null:
			item.set_icon(0, icon)
			item.set_icon_modulate(0, METheme.category_color(entry["category"]))
		item.set_metadata(0, entry)
		_filtered_classes.append(entry)
	get_ok_button().disabled = true


func _on_activated() -> void:
	_emit_selection()


func _emit_selection() -> void:
	var selected := _tree.get_selected()
	if selected == null:
		return
	var entry: Dictionary = selected.get_metadata(0)
	if entry.is_empty():
		return
	var instance: MECommand = entry["script"].new()
	command_selected.emit(instance)
	hide()
