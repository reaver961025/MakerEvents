@tool
class_name MEBranchEnd
extends Control
## Visual "End Branch" marker after an If block's children (Dialogic 2's
## BranchEnd clone). Not a command: purely visual, it closes the branch the
## parent MECommandBlock opened and hosts a click target for "add command
## here" right at the end of a branch.

signal end_clicked(end: MEBranchEnd)
signal end_context_requested(end: MEBranchEnd, position: Vector2)

const INDENT_SIZE := 20
const SPACER_WIDTH := 64

var parent_block: MECommandBlock = null
## Which branch of the parent this marker closes: "then" or "else".
var branch: String = "then"
var current_indent_level := 0
var selected := false

var _icon: TextureRect
var _spacer: Control
var _hint: Label


func _init() -> void:
	custom_minimum_size = Vector2(0, 22)
	mouse_filter = Control.MOUSE_FILTER_PASS

	_icon = TextureRect.new()
	_icon.texture = ThemeDB.get_default_theme().get_icon("GuiSpinboxUpdown", "EditorIcons")
	_icon.custom_minimum_size = Vector2(14, 14)
	_icon.position = Vector2(2, 4)
	_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_icon)

	_spacer = Control.new()
	_spacer.custom_minimum_size = Vector2(SPACER_WIDTH, 22)
	add_child(_spacer)

	_hint = Label.new()
	_hint.text = "— end"
	_hint.position = Vector2(SPACER_WIDTH + 6, 2)
	_hint.modulate = Color(1, 1, 1, 0.35)
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hint)

	gui_input.connect(_on_gui_input)


func bind(parent: MECommandBlock, p_branch: String, indent: int) -> void:
	parent_block = parent
	branch = p_branch
	set_indent(indent)
	_recolor()


func _recolor() -> void:
	if parent_block == null:
		return
	if selected:
		modulate = Color.WHITE
	else:
		var c: Color = parent_block._color
		modulate = Color(c.r * 0.75 + 0.25, c.g * 0.75 + 0.25, c.b * 0.75 + 0.25)


func visual_select() -> void:
	selected = true
	_recolor()


func visual_deselect() -> void:
	selected = false
	_recolor()


func set_indent(level: int) -> void:
	current_indent_level = level
	_icon.position = Vector2(2 + INDENT_SIZE * level, 4)
	_hint.position = Vector2(SPACER_WIDTH + 6 + INDENT_SIZE * level, 2)


func _on_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			end_clicked.emit(self)
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			end_context_requested.emit(self, get_global_mouse_position())
