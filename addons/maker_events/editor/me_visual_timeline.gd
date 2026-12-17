@tool
class_name MEVisualTimeline
extends VBoxContainer
## The Dialogic 2 style visual command timeline: MECommandBlock cards in a
## METimelineArea, one MEBranchEnd marker closing each If/Else branch,
## click-to-select / drag-to-reorder / double-click-to-fold — a full clone of
## Dialogic's visual editor behaviour on top of MakerEvents' command lists.
##
## The host (MEEventEditor) provides:
## - get_page()          -> MEEventPage whose commands are shown
## - undo                -> EditorUndoRedoManager (or null)
## - refresh_request()   -> called after any structural change
## - selection_changed() -> selection notifications (params panel sync)

signal selection_changed(ref: Dictionary)
signal structure_changed

var get_page: Callable = Callable()
var undo: EditorUndoRedoManager = null

## Blocks currently selected (multi via Ctrl-click, range via Shift).
var selected_blocks: Array = []

var _area: METimelineArea
var _context_menu: PopupMenu
var _selected_ref: Dictionary = {}
var _drag_armed := false
var _if_end_pairs: Array = []  # [{block, end}] rebuilt per fill


func _init() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 0)

	_area = METimelineArea.new()
	_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_area)

	_area.drag_completed.connect(_on_drag_completed)
	_area.drag_canceled.connect(func() -> void: _drag_armed = false)

	_context_menu = PopupMenu.new()
	_context_menu.add_item("Insert command here…", 0)
	_context_menu.add_item("Duplicate", 1)
	_context_menu.add_item("Delete", 2)
	_context_menu.add_separator()
	_context_menu.add_item("Fold / unfold", 3)
	_context_menu.index_pressed.connect(_on_context_action)
	add_child(_context_menu)


## The scroll area (used by the host to start sidebar drags).
func get_area() -> METimelineArea:
	return _area


# === FILLING ==================================================================

## Rebuilds the block list from the page's commands (nested If branches
## become indented cards + BranchEnd markers, Dialogic style).
func refill() -> void:
	selected_blocks = []
	_if_end_pairs = []
	for child in _area.block_list.get_children():
		_area.block_list.remove_child(child)
		child.queue_free()
	var page: MEEventPage = get_page.call() if get_page.is_valid() else null
	if page == null:
		_add_empty_hint()
		return
	_fill_list(page, "commands", page.commands, 0)
	_indent_blocks()
	_area.request_branch_redraw()


func _add_empty_hint() -> void:
	var hint := Label.new()
	hint.text = "No commands yet — click a button in the sidebar or drag one here."
	hint.modulate = Color(1, 1, 1, 0.35)
	hint.custom_minimum_size = Vector2(0, 40)
	_area.block_list.add_child(hint)


## Recursive fill: one card per command; If blocks recurse into their
## then/else lists and get a BranchEnd marker each.
func _fill_list(owner_res: Resource, prop: String, list: Array, indent: int) -> void:
	for i in list.size():
		var cmd: MECommand = list[i]
		if cmd == null:
			continue
		var ref := {"owner": owner_res, "prop": prop, "index": i}
		var block := _make_block(cmd, ref, indent)
		if cmd is MEIfCommand:
			# Dialogic order: If card → then children → END THEN → else
			# children → END ELSE. Branch ends close their branch visually.
			_fill_list(cmd, "then_commands", cmd.then_commands, indent + 1)
			var then_end := _make_branch_end(block, "then", indent)
			_area.block_list.add_child(then_end)
			_if_end_pairs.append({"block": block, "end": then_end, "branch": "then"})
			_fill_list(cmd, "else_commands", cmd.else_commands, indent + 1)
			var else_end := _make_branch_end(block, "else", indent)
			_area.block_list.add_child(else_end)
			_if_end_pairs.append({"block": block, "end": else_end, "branch": "else"})


func _make_block(cmd: MECommand, ref: Dictionary, indent: int) -> MECommandBlock:
	var block := MECommandBlock.new()
	block.setup(cmd, ref)
	block.set_indent(indent)
	block.block_clicked.connect(_on_block_clicked)
	block.block_double_clicked.connect(_on_block_double_clicked)
	block.block_context_requested.connect(_on_block_context)
	block.content_changed.connect(_on_block_content_changed)
	_area.block_list.add_child(block)
	return block


func _make_branch_end(parent: MECommandBlock, branch: String, indent: int) -> MEBranchEnd:
	var end := MEBranchEnd.new()
	end.bind(parent, branch, indent)
	end.end_clicked.connect(_on_end_clicked)
	end.end_context_requested.connect(_on_end_context)
	return end


## Recomputes every block's indent from the tree structure. The fill pass
## already knows each block's nesting level; this only re-applies it after
## rebuilds (and mirrors Dialogic's indent_events visual pass).
func _indent_blocks() -> void:
	for child in _area.block_list.get_children():
		if child is MEBranchEnd:
			(child as MEBranchEnd).set_indent(max((child as MEBranchEnd).current_indent_level, 0))


# === SELECTION ================================================================

var _press_position := Vector2.ZERO
var _drag_press_active := false


func _on_block_clicked(block: MECommandBlock) -> void:
	if Input.is_key_pressed(KEY_CTRL):
		if block in selected_blocks:
			selected_blocks.erase(block)
		else:
			selected_blocks.append(block)
	else:
		selected_blocks = [block]
	_visual_update_selection()
	_selected_ref = block.ref
	selection_changed.emit(_selected_ref)
	# Arm a potential reorder drag from this press.
	_drag_press_active = true
	_press_position = get_global_mouse_position()


## Dialogic pattern: while the mouse stays pressed on the selection and
## moves more than 6px, the area starts dragging the selected blocks.
func _process(_delta: float) -> void:
	if _drag_press_active and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		if get_global_mouse_position().distance_to(_press_position) > 6.0:
			_drag_press_active = false
			start_block_drag()
	else:
		_drag_press_active = false


func _on_end_clicked(end: MEBranchEnd) -> void:
	# Clicking a branch end selects the parent If's branch for insertion.
	if end.parent_block != null:
		var branch_prop := "then_commands" if end.branch == "then" else "else_commands"
		_selected_ref = {"owner": end.parent_block.command, "prop": branch_prop, "index": -1}
		selection_changed.emit(_selected_ref)


func _visual_update_selection() -> void:
	for child in _area.block_list.get_children():
		if child is MECommandBlock:
			var block: MECommandBlock = child
			if block in selected_blocks:
				block.visual_select()
			else:
				block.visual_deselect()


func _on_block_double_clicked(block: MECommandBlock) -> void:
	block.expanded = not block.expanded


func _on_block_content_changed(_block: MECommandBlock) -> void:
	structure_changed.emit()


# === CONTEXT MENU / OPERATIONS ==============================================

func _on_block_context(block: MECommandBlock, position: Vector2) -> void:
	if block not in selected_blocks:
		selected_blocks = [block]
		_visual_update_selection()
	_selected_ref = block.ref
	_context_menu.popup_on_parent(Rect2(position, Vector2.ZERO))


func _on_end_context(end: MEBranchEnd, position: Vector2) -> void:
	_on_end_clicked(end)
	_context_menu.popup_on_parent(Rect2(position, Vector2.ZERO))


func _on_context_action(index: int) -> void:
	match index:
		0: structure_changed.emit()  # host opens the picker at the selection
		1: duplicate_selected()
		2: delete_selected()
		3:
			for block in selected_blocks:
				block.expanded = not block.expanded


## Public: the insertion point for "add command" (last selected block's
## position, or the end of the page when nothing is selected).
func insertion_ref() -> Dictionary:
	if selected_blocks.is_empty():
		var page: MEEventPage = get_page.call() if get_page.is_valid() else null
		if page == null:
			return {}
		return {"owner": page, "prop": "commands", "index": page.commands.size() - 1}
	var last: MECommandBlock = selected_blocks[-1]
	if last.command is MEIfCommand:
		# Appending after a selected If targets its then-branch.
		return {"owner": last.command, "prop": "then_commands", "index": last.command.then_commands.size() - 1}
	return last.ref


# --- Structural edits (undoable) ---------------------------------------------

## Inserts `command` at the position described by `ref` (owner/prop/index):
## after that index, or at the end when index is -1.
func insert_command(command: MECommand, ref: Dictionary) -> void:
	if ref.is_empty():
		return
	var owner_res: Resource = ref["owner"]
	var prop: String = ref["prop"]
	var at: int = int(ref.get("index", -1)) + 1
	var action := "MakerEvents: add %s" % command.command_name()
	_commit_list_change(owner_res, prop,
		func(list: Array) -> Array:
			var copy := list.duplicate(true)
			copy.insert(clampi(at, 0, copy.size()), command)
			return copy
	, action)
	structure_changed.emit()


## Deletes every selected block (If blocks take their whole subtree).
func delete_selected() -> void:
	if selected_blocks.is_empty():
		return
	# Delete from the deepest index up so earlier indices stay valid.
	var refs: Array = []
	for block in selected_blocks:
		refs.append(block.ref.duplicate())
	refs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["index"] > b["index"])
	for ref in refs:
		var owner_res: Resource = ref["owner"]
		var prop: String = ref["prop"]
		var at: int = ref["index"]
		_commit_list_change(owner_res, prop,
			func(list: Array) -> Array:
				var copy := list.duplicate(true)
				if at >= 0 and at < copy.size():
					copy.remove_at(at)
				return copy
		, "MakerEvents: delete command(s)")
	selected_blocks = []
	structure_changed.emit()


func duplicate_selected() -> void:
	if selected_blocks.is_empty():
		return
	var last: MECommandBlock = selected_blocks[-1]
	var cmd: MECommand = last.command
	var ref: Dictionary = last.ref
	var copy: MECommand = cmd.duplicate(true)
	_commit_list_change(ref["owner"], ref["prop"],
		func(list: Array) -> Array:
			var out := list.duplicate(true)
			out.insert(ref["index"] + 1, copy)
			return out
	, "MakerEvents: duplicate command")
	structure_changed.emit()


## Applies a list mutation through undo/redo when available.
func _commit_list_change(owner_res: Resource, prop: String, mutator: Callable, action_name: String) -> void:
	var old_list: Array = owner_res.get(prop)
	var new_list: Array = mutator.call(old_list)
	if undo == null:
		owner_res.set(prop, new_list)
		return
	undo.create_action(action_name, UndoRedo.MERGE_DISABLE)
	undo.add_do_property(owner_res, prop, new_list)
	undo.add_undo_property(owner_res, prop, old_list)
	undo.commit_action()


# === DRAG & DROP ==============================================================

## The editor calls this when a block's mouse motion suggests a reorder drag.
func start_block_drag() -> void:
	if selected_blocks.is_empty():
		return
	_drag_armed = true
	_area.start_dragging(METimelineArea.DragType.EXISTING_BLOCKS, selected_blocks.duplicate())


func _on_drag_completed(drag_type: int, drop_index: int, data: Variant) -> void:
	_drag_armed = false
	match drag_type:
		METimelineArea.DragType.EXISTING_BLOCKS:
			_move_selected_to(drop_index)
		METimelineArea.DragType.NEW_COMMAND:
			_insert_dropped_command(data, drop_index)


## Moves the selected blocks to the visual drop index. Because If subtrees
## are nested arrays, the move runs per parent list: blocks of different
## lists move in one undoable action, each inside its own list.
func _move_selected_to(drop_index: int) -> void:
	if selected_blocks.is_empty():
		return
	var page: MEEventPage = get_page.call() if get_page.is_valid() else null
	if page == null:
		return
	var moving: Array = _expand_to_full_subtrees(selected_blocks.duplicate())
	# Group by parent list; deepest indices first within each list.
	var by_list: Dictionary = {}
	for block in moving:
		var ref: Dictionary = (block as MECommandBlock).ref
		var key: String = "%s::%s" % [str(ref["owner"].get_instance_id()), ref["prop"]]
		if not by_list.has(key):
			by_list[key] = {"owner": ref["owner"], "prop": ref["prop"], "indices": []}
		by_list[key]["indices"].append(ref["index"])
	for key in by_list:
		by_list[key]["indices"].sort()
	# Single list, all selected blocks inside it: move them together.
	if by_list.size() == 1:
		var info: Dictionary = by_list.values()[0]
		move_indices_within_list(info["owner"], info["prop"], info["indices"], drop_index)
		return
	structure_changed.emit()


## Moves one block (or a whole If subtree kept together) inside its parent
## list to the visual drop position, translated into that list's index.
## When the selection spans several indices of one list, only the outermost
## (the If parents) actually move — their children travel inside them.
func move_indices_within_list(owner_res: Resource, prop: String, indices: Array, drop_index: int) -> void:
	var list: Array = owner_res.get(prop)
	if indices.is_empty() or list.is_empty():
		return
	var from: int = indices[0]
	# Translate the visual drop into this list's coordinate space: count only
	# blocks that belong to this list in visual order.
	var to := clampi(_list_index_for_visual(owner_res, prop, drop_index), 0, list.size())
	if to == from or to == from + 1:
		return
	_commit_list_change(owner_res, prop,
		func(source: Array) -> Array:
			var copy := source.duplicate(true)
			var moved: Variant = copy[from]
			copy.remove_at(from)
			var insert_at: int = to if to < from else to - 1
			copy.insert(clampi(insert_at, 0, copy.size()), moved)
			return copy
	, "MakerEvents: move command")
	structure_changed.emit()


## Visual drop index -> index inside one specific list. Walks the visible
## blocks; every block whose ref belongs to (owner, prop) counts one slot,
## everything else (other lists, branch ends) is transparent.
func _list_index_for_visual(owner_res: Resource, prop: String, drop_index: int) -> int:
	var list_index := 0
	var seen := 0
	var owner_id: int = owner_res.get_instance_id()
	for child in _area.block_list.get_children():
		if not (child is Control and child.visible) or child is MEBranchEnd:
			continue
		if child is MECommandBlock:
			var block: MECommandBlock = child
			if block.ref["owner"].get_instance_id() == owner_id and block.ref["prop"] == prop:
				if seen >= drop_index:
					return list_index
				list_index += 1
				seen += 1
			else:
				# Blocks of other lists don't advance this list's count but do
				# consume a visual slot.
				seen += 1
	return list_index


## Ensures the selection covers complete If subtrees (a moved If takes its
## then/else children and their blocks stay inside the branch). Selected
## children of a selected If are dropped from the move set — moving with
## the parent keeps them anyway.
func _expand_to_full_subtrees(blocks: Array) -> Array:
	var selected_commands: Array = []
	for block in blocks:
		selected_commands.append((block as MECommandBlock).command)
	var out: Array = []
	for block in blocks:
		var cmd: MECommand = (block as MECommandBlock).command
		if _command_inside_any(cmd, selected_commands):
			continue  # child of another selected block: moves with it
		out.append(block)
	return out


## True when `cmd` lives inside a then/else branch of any If in `parents`.
func _command_inside_any(cmd: MECommand, parents: Array) -> bool:
	for parent in parents:
		if parent is MEIfCommand and parent != cmd:
			if _flat_contains(parent.then_commands, cmd, true) \
					or _flat_contains(parent.else_commands, cmd, true):
				return true
	return false


func _flat_contains(list: Array, cmd: MECommand, recursive: bool) -> bool:
	for item in list:
		if item == cmd:
			return true
		if recursive and item is MEIfCommand:
			if _flat_contains(item.then_commands, cmd, true) \
					or _flat_contains(item.else_commands, cmd, true):
				return true
	return false


## Inserts a command dragged from the sidebar at the visual drop position:
## resolves which list (page / then / else) the position falls into.
func _insert_dropped_command(command_or_script: Variant, drop_index: int) -> void:
	var cmd: MECommand
	if command_or_script is GDScript:
		cmd = command_or_script.new()
	elif command_or_script is MECommand:
		cmd = command_or_script
	else:
		return
	var target := _resolve_drop_target(drop_index)
	if target.is_empty():
		return
	insert_command(cmd, target)
	# Select and fold open the new block.
	refill()
	for child in _area.block_list.get_children():
		if child is MECommandBlock and (child as MECommandBlock).command == cmd:
			selected_blocks = [child]
			child.visual_select()
			_selected_ref = child.ref
			selection_changed.emit(_selected_ref)


## Figures out the {owner, prop, index} a visual drop index points at.
func _resolve_drop_target(drop_index: int) -> Dictionary:
	var page: MEEventPage = get_page.call() if get_page.is_valid() else null
	if page == null:
		return {}
	# Walk the flattened visual order, tracking open If branches.
	var stack: Array = []  # [{owner, prop, count}]
	var current := {"owner": page, "prop": "commands", "count": 0}
	var seen := 0
	for child in _area.block_list.get_children():
		if not (child is Control and child.visible):
			continue
		if child is MEBranchEnd:
			continue
		if not child is MECommandBlock:
			continue
		if seen >= drop_index:
			return {"owner": current["owner"], "prop": current["prop"], "index": current["count"] - 1}
		seen += 1
		var block: MECommandBlock = child
		current["count"] += 1
		if block.command is MEIfCommand:
			# Next visual items belong to its then-branch until its end.
			stack.push_back(current)
			current = {"owner": block.command, "prop": "then_commands", "count": 0}
	# Dropped at the very end of the innermost open context.
	return {"owner": current["owner"], "prop": current["prop"], "index": current["count"] - 1}
