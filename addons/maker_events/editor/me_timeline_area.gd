@tool
class_name METimelineArea
extends ScrollContainer
## The visual command timeline (Dialogic 2's TimelineArea clone).
##
## Owns the vertical list of MECommandBlocks plus the EndBranch markers of
## If blocks, and implements Dialogic's manual drag & drop:
## - `_input` watches for the left button release anywhere (drops work even
##   outside the area);
## - `_process` computes the drop index from the mouse Y against each
##   block's midpoint;
## - `_draw` renders (a) the accent drop indicator line and (b) the branch
##   connector lines: a vertical line tinted with the Logic category color
##   from an If block's icon down to its End Branch marker, exactly like
##   Dialogic connects condition events to their end nodes.

signal drag_completed(drag_type: int, drop_index: int, data: Variant)
signal drag_canceled

enum DragType { NOTHING, NEW_COMMAND, EXISTING_BLOCKS }

const DROP_LINE_COLOR := METheme.ACCENT
const BRANCH_LINE_WIDTH := 4.0
const GROUP_LINE_ALPHA := 0.30
const SELECTED_LINE_ALPHA := 0.85

var drag_type: int = DragType.NOTHING
var drag_data: Variant = null
var dragging := false
var drag_to_index := -1
var _drag_index_valid := false

## The VBox holding the blocks (public: the editor fills and reads it).
var block_list: VBoxContainer = null


func _init() -> void:
	vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	block_list = VBoxContainer.new()
	block_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	block_list.add_theme_constant_override("separation", 2)
	add_child(block_list)
	resized.connect(_schedule_extra_scroll_space)
	block_list.child_entered_tree.connect(_schedule_extra_scroll_space)


## Keeps ~200px of empty space under the last block so long lists can drop
## at the very end comfortably (Dialogic's add_extra_scroll_area_to_timeline).
func _schedule_extra_scroll_space(_a: Variant = null) -> void:
	_extra_scroll_space.call_deferred()


func _extra_scroll_space() -> void:
	if block_list.get_child_count() > 4:
		block_list.custom_minimum_size.y = 0
		if block_list.size.y + 200 > size.y:
			block_list.custom_minimum_size = Vector2(0, block_list.size.y + 200)


# --- Drag & drop (Dialogic pattern) -----------------------------------------

## Starts a manual drag: `data` is the block array (EXISTING_BLOCKS) or the
## command spec/script (NEW_COMMAND). The area tracks the mouse itself.
func start_dragging(type: DragType, data: Variant) -> void:
	dragging = true
	drag_type = type
	drag_data = data
	drag_to_index = -1
	_drag_index_valid = false


func _input(event: InputEvent) -> void:
	if not dragging:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.is_pressed():
		_finish_dragging()


func _process(_delta: float) -> void:
	if not dragging:
		return
	var mouse := get_global_mouse_position()
	var drop := -1
	var index := 0
	for child in block_list.get_children():
		if not child is Control or not child.visible:
			continue
		var rect := (child as Control).get_global_rect()
		if mouse.y < rect.position.y + rect.size.y * 0.5:
			drop = index
			break
		index += 1
	if drop < 0:
		drop = _visible_count()
	if drop != drag_to_index:
		drag_to_index = drop
		_drag_index_valid = true
	queue_redraw()


func _finish_dragging() -> void:
	dragging = false
	var drop := drag_to_index
	var valid := _drag_index_valid and _drop_is_inside(get_global_mouse_position())
	drag_to_index = -1
	_drag_index_valid = false
	queue_redraw()
	if valid:
		drag_completed.emit(drag_type, drop, drag_data)
	else:
		drag_canceled.emit()


func _drop_is_inside(mouse: Vector2) -> bool:
	var rect := get_global_rect()
	# Allow a generous margin below the list (the extra scroll space).
	return rect.has_point(mouse) or (mouse.x >= rect.position.x and mouse.x <= rect.end.x and mouse.y <= rect.end.y + 400.0)


func _visible_count() -> int:
	var count := 0
	for child in block_list.get_children():
		if child is Control and child.visible:
			count += 1
	# EndBranch markers don't count as drop slots for "append at end".
	return count


# --- Branch drawing -----------------------------------------------------------

## Public draw pass entry: the editor calls this after any relayout.
func request_branch_redraw() -> void:
	queue_redraw()


func _draw() -> void:
	_draw_branch_lines()
	_draw_drop_line()


## Vertical connector from every If block down to its End Branch marker,
## tinted with the block's category color (Logic purple), brighter while
## selected — Dialogic's condition-to-end-branch line.
func _draw_branch_lines() -> void:
	var line_width := BRANCH_LINE_WIDTH
	var horizontal_length := 46.0
	for child in block_list.get_children():
		if not child is MECommandBlock:
			continue
		var block: MECommandBlock = child
		if not block.visible or block.end_node == null or not is_instance_valid(block.end_node):
			continue
		var color: Color = block._color * Color(1, 1, 1, GROUP_LINE_ALPHA)
		if block.selected:
			color = block._color * Color(1, 1, 1, SELECTED_LINE_ALPHA)
		var icon: Control = block.get_icon_anchor()
		var start: Vector2 = icon.global_position + Vector2(icon.size.x * 0.5, icon.size.y) - global_position
		var end: Control = block.end_node
		var v_length: float = end.global_position.y + end.size.y * 0.5 - start.y - 2.0
		# Vertical line from the icon down to the end marker.
		draw_rect(Rect2(start + Vector2(line_width * 0.5 - 2.0, 0), Vector2(line_width, v_length)), color)
		# Horizontal stub into the end marker.
		draw_rect(Rect2(
			start.x + line_width * 0.5 - 2.0,
			start.y + v_length - line_width,
			horizontal_length,
			line_width), color)


## The accent line showing where a drag would land.
func _draw_drop_line() -> void:
	if not dragging or drag_to_index < 0:
		return
	var height := 0.0
	var visible_index := 0
	var placed := false
	if drag_to_index >= _visible_count():
		var last: Control = null
		for child in block_list.get_children():
			if child is Control and child.visible:
				last = child
		if last != null:
			height = last.global_position.y + last.size.y - global_position.y + 1.0
		placed = true
	else:
		for child in block_list.get_children():
			if not child is Control or not child.visible:
				continue
			if visible_index == drag_to_index:
				height = (child as Control).global_position.y - global_position.y - 1.0
				placed = true
				break
			visible_index += 1
	if placed:
		draw_line(Vector2(2, height), Vector2(size.x * 0.95, height), DROP_LINE_COLOR, 2.5)
