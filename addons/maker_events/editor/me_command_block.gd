@tool
class_name MECommandBlock
extends MarginContainer
## One command as a Dialogic 2 style event card in the visual timeline.
##
## Layout (mirrors Dialogic's EventBlock):
##   ┌────────────────────────────────────────────┐
##   │ [icon] Summary text …            [fold ▾]  │  ← header (always visible)
##   │   parameter editors …                       │  ← body (foldable, built on demand)
##   └────────────────────────────────────────────┘
## The icon square is tinted with the command's category color, the header
## shows the live `summary()`, and the body lazily builds the same property
## editors the Parameters panel uses. Blocks that open a branch (If) carry an
## `end_node` and can collapse their children.

signal block_clicked(block: MECommandBlock)
signal block_double_clicked(block: MECommandBlock)
signal block_context_requested(block: MECommandBlock, position: Vector2)
signal content_changed(block: MECommandBlock)

const ICON_SIZE := 26
const INDENT_SIZE := 20
const BLOCK_MARGIN := 2

## The command this card shows (may be an MEIfCommand with branches).
var command: MECommand = null

## Where this command lives: the list owner + property + index. Kept as a
## Dictionary so it serializes through rebuilds (same shape as the editor's
## _selected_ref).
var ref: Dictionary = {}

## The visual end-of-branch node when this command opens a block (If).
var end_node: Control = null

## Set by the timeline editor: selection state, drawn by stylebox swap.
var selected := false

## Whether the parameter body is visible (double-click or fold button).
var expanded := false

## Whether contained events (If branches) are visible — set by the parent
## If block when collapsing; hidden blocks keep their index in the timeline.
var collapsed_child := false

## If block's children are collapsed: drawn as mini icons on the card.
var contained_blocks: Array = []

var current_indent_level := 0

var _panel: PanelContainer
var _header: HBoxContainer
var _icon_panel: PanelContainer
var _icon: TextureRect
var _title_label: RichTextLabel
var _fold_button: Button
var _body: VBoxContainer
var _body_built := false
var _color: Color = Color.WHITE
var _params: MEParamsPanel = null


func _init() -> void:
	add_theme_constant_override("margin_left", 4)
	add_theme_constant_override("margin_right", 4)
	add_theme_constant_override("margin_top", BLOCK_MARGIN)
	add_theme_constant_override("margin_bottom", BLOCK_MARGIN)
	mouse_filter = Control.MOUSE_FILTER_PASS

	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	_panel.add_child(v)

	_header = HBoxContainer.new()
	_header.add_theme_constant_override("separation", 6)
	v.add_child(_header)

	_icon_panel = PanelContainer.new()
	_icon_panel.custom_minimum_size = Vector2(ICON_SIZE, ICON_SIZE)
	_icon_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var icon_style := StyleBoxFlat.new()
	icon_style.bg_color = Color(1, 1, 1, 0.06)
	icon_style.set_corner_radius_all(5)
	icon_style.content_margin_left = 3
	icon_style.content_margin_right = 3
	icon_style.content_margin_top = 3
	icon_style.content_margin_bottom = 3
	_icon_panel.add_theme_stylebox_override("panel", icon_style)
	_header.add_child(_icon_panel)

	_icon = TextureRect.new()
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon.custom_minimum_size = Vector2(ICON_SIZE - 8, ICON_SIZE - 8)
	_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_icon_panel.add_child(_icon)

	_title_label = RichTextLabel.new()
	_title_label.bbcode_enabled = true
	_title_label.fit_content = true
	_title_label.scroll_active = false
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_header.add_child(_title_label)

	_fold_button = Button.new()
	_fold_button.flat = true
	_fold_button.focus_mode = Control.FOCUS_NONE
	_fold_button.custom_minimum_size = Vector2(20, 20)
	_fold_button.tooltip_text = "Toggle parameters (double-click)"
	_fold_button.pressed.connect(_toggle_body)
	_header.add_child(_fold_button)

	_body = VBoxContainer.new()
	_body.visible = false
	_body.add_theme_constant_override("separation", 4)
	_body.add_theme_constant_override("margin_left", ICON_SIZE)
	_panel.add_child(_body)

	gui_input.connect(_on_gui_input)
	visual_deselect()


## Binds a command to this card. `ref` identifies the list it lives in.
func setup(p_command: MECommand, p_ref: Dictionary) -> void:
	command = p_command
	ref = p_ref
	var script: GDScript = command.get_script()
	var category: String = script.category()
	_color = METheme.category_color(category)
	_icon.texture = METheme.category_icon(category)
	_icon.modulate = _color if not selected else Color.WHITE
	_icon_panel.get_theme_stylebox("panel").bg_color = _color * Color(1, 1, 1, 0.25)
	_refresh_title()
	_fold_button.icon = _fold_icon()
	_fold_button.visible = true


func _fold_icon() -> Texture2D:
	var gui := ThemeDB.get_default_theme()
	if expanded:
		return gui.get_icon("CodeFoldDownArrow", "EditorIcons")
	return gui.get_icon("CodeFoldedRightArrow", "EditorIcons")


func _refresh_title() -> void:
	if command == null:
		return
	var summary: String = command.summary()
	# Escape so summaries with [ ] don't become BBCode.
	_title_label.text = "[color=#%s]%s[/color]" % [
		_color.to_html(false) if not selected else "ffffff",
		summary.replace("[", "&bl;").replace("]", "&br;"),
	]


func _toggle_body() -> void:
	expanded = not expanded
	_body.visible = expanded
	if expanded and not _body_built:
		_build_body()
		_body_built = true
	_fold_button.icon = _fold_icon()
	_refresh_title()


## Body: one property editor per exported property, reusing the exact
## generators of MEParamsPanel via a private embedded instance (the params
## panel is a ScrollContainer; we host its form-building directly).
func _build_body() -> void:
	if command == null:
		return
	_params = MEParamsPanel.new()
	_params.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_params.empty_hint = ""
	_body.add_child(_params)
	_params.edit(command)


# --- Visual state ------------------------------------------------------------


func visual_select() -> void:
	selected = true
	var sb := StyleBoxFlat.new()
	sb.bg_color = METheme.ACCENT_DARK * Color(1, 1, 1, 0.35)
	sb.set_corner_radius_all(5)
	sb.border_width_left = 3
	sb.border_color = METheme.ACCENT
	_panel.add_theme_stylebox_override("panel", sb)
	_icon.modulate = Color.WHITE
	_refresh_title()


func visual_deselect() -> void:
	selected = false
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1, 1, 1, 0.035)
	sb.set_corner_radius_all(5)
	sb.content_margin_left = 6
	sb.content_margin_right = 6
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	_panel.add_theme_stylebox_override("panel", sb)
	if command != null:
		_icon.modulate = _color
	_refresh_title()


func set_indent(level: int) -> void:
	current_indent_level = level
	add_theme_constant_override("margin_left", 4 + INDENT_SIZE * level)


func set_warning(text: String = "") -> void:
	_fold_button.modulate = Color(1, 0.85, 0.4) if text != "" else Color.WHITE


## The summary text as the tooltip (full command name + note).
func _make_tooltip() -> void:
	if command == null:
		return
	tooltip_text = command.command_name() if command.note == "" else "%s\n\n%s" % [command.command_name(), command.note]


## Anchor used by the timeline area to start drawing the branch connector.
func get_icon_anchor() -> Control:
	return _icon_panel


func _on_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			block_clicked.emit(self)
			if event.double_click:
				block_double_clicked.emit(self)
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			block_context_requested.emit(self, get_global_mouse_position())
	_make_tooltip()


## Property edits inside the body mark the scene dirty through the host.
func _on_params_value_changed() -> void:
	content_changed.emit(self)


func _exit_tree() -> void:
	if _params != null:
		_params.queue_free()
