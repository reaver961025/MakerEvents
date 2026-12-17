@tool
class_name MECommandSidebar
extends ScrollContainer
## Dialogic 2's right sidebar clone: one button per command class, grouped
## by category in collapsible sections, each tinted with its category color
## on the left border. Buttons either click-insert (into the selection) or
## drag onto the timeline (the area's manual drag starts on press+move).

signal command_picked(script: GDScript)
signal drag_command_started(script: GDScript)

var _sections: Dictionary = {}  # category -> FlowContainer
var _classes: Array = []
var _collapsed_sections: PackedStringArray = []
var _pressed_button_script: GDScript = null
var _drag_arm_index := 0


func _init() -> void:
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 2)
	add_child(v)
	_build_hint_label(v)
	_collect_classes()
	_build_buttons(v)


func _build_hint_label(parent: VBoxContainer) -> void:
	var hint := Label.new()
	hint.text = "Click to insert after selection · drag onto the timeline"
	hint.modulate = Color(1, 1, 1, 0.4)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 11)
	parent.add_child(hint)


## Same discovery as MECommandPicker (global class list → MECommand subclass).
func _collect_classes() -> void:
	if not _classes.is_empty():
		return
	var builtins := ProjectSettings.get_global_class_list()
	for entry in builtins:
		var script: GDScript = load(entry["path"])
		if script == null:
			continue
		var walk: GDScript = script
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
			"summary": instance.summary(),
		})
	_classes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["category"] != b["category"]:
			return a["category"] < b["category"]
		return a["name"] < b["name"]
	)


func _build_buttons(parent: VBoxContainer) -> void:
	var sections_vbox := VBoxContainer.new()
	sections_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(sections_vbox)
	for entry in _classes:
		var category: String = entry["category"]
		if not _sections.has(category):
			var section := VBoxContainer.new()
			section.name = category
			var header := Button.new()
			header.flat = true
			header.text = category.to_upper()
			header.modulate = METheme.category_color(category)
			header.focus_mode = Control.FOCUS_NONE
			header.pressed.connect(_toggle_section.bind(category, header))
			section.add_child(header)
			var flow := FlowContainer.new()
			flow.add_theme_constant_override("h_separation", 3)
			flow.add_theme_constant_override("v_separation", 3)
			flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			section.add_child(flow)
			_sections[category] = flow
			sections_vbox.add_child(section)
		var button := _make_button(entry)
		(_sections[category] as FlowContainer).add_child(button)


func _make_button(entry: Dictionary) -> Button:
	var script: GDScript = entry["script"]
	var category: String = entry["category"]
	var color: Color = METheme.category_color(category)
	var button := Button.new()
	button.text = str(entry["name"])
	button.tooltip_text = "%s\n%s" % [entry["name"], entry["summary"]]
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(0, 26)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_color_override("font_color", Color(1, 1, 1, 0.8))
	button.add_theme_color_override("font_color_hover", METheme.ACCENT)
	button.add_theme_color_override("font_color_pressed", METheme.ACCENT)
	# Dialogic's left color border on event buttons.
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(1, 1, 1, 0.04)
	normal.set_corner_radius_all(3)
	normal.border_width_left = 3
	normal.border_color = color * Color(1, 1, 1, 0.8)
	normal.content_margin_left = 8
	normal.content_margin_right = 4
	normal.content_margin_top = 2
	normal.content_margin_bottom = 2
	button.add_theme_stylebox_override("normal", normal)
	var hover := normal.duplicate()
	hover.bg_color = color * Color(1, 1, 1, 0.12)
	button.add_theme_stylebox_override("hover", hover)
	var pressed_style := normal.duplicate()
	pressed_style.bg_color = color * Color(1, 1, 1, 0.2)
	button.add_theme_stylebox_override("pressed", pressed_style)
	var icon := METheme.category_icon(category)
	if icon != null:
		button.icon = icon
		button.expand_icon = true
		button.add_theme_color_override("icon_normal_color", color)
		button.add_theme_color_override("icon_hover_color", color.lightened(0.2))
	button.pressed.connect(_on_button_pressed.bind(script))
	button.button_down.connect(_on_button_down.bind(script))
	button.button_up.connect(_on_button_up)
	return button


## Click-to-insert: fires immediately (the host inserts at the selection).
## Drag: armed on button_down; if the mouse moves > 6px before release,
## _process starts the timeline drag instead of inserting.
func _on_button_pressed(script: GDScript) -> void:
	# Only reached via a plain click (no drag threshold crossed).
	if _pressed_button_script == script:
		command_picked.emit(script)


func _on_button_down(script: GDScript) -> void:
	_pressed_button_script = script
	_drag_arm_index = 0
	set_meta("press_origin", get_global_mouse_position())


func _on_button_up() -> void:
	_pressed_button_script = null
	remove_meta("press_origin")


func _process(_delta: float) -> void:
	if _pressed_button_script == null:
		return
	_drag_arm_index += 1
	# After a couple of frames, only a real mouse move counts as drag intent.
	if _drag_arm_index > 2 and has_meta("press_origin") \
			and get_global_mouse_position().distance_to(get_meta("press_origin")) > 6.0:
		var script: GDScript = _pressed_button_script
		_pressed_button_script = null
		remove_meta("press_origin")
		drag_command_started.emit(script)


func _toggle_section(category: String, header: Button) -> void:
	var flow: FlowContainer = _sections.get(category)
	if flow == null:
		return
	flow.visible = not flow.visible
	if _collapsed_sections.has(category):
		_collapsed_sections.remove_at(_collapsed_sections.find(category))
	else:
		_collapsed_sections.append(category)
	header.icon = ThemeDB.get_default_theme().get_icon(
		"GuiTreeArrowDown" if flow.visible else "GuiTreeArrowRight", "EditorIcons")


## Command entries as (category, name, script) for tests.
func command_entries() -> Array:
	return _classes.duplicate()
