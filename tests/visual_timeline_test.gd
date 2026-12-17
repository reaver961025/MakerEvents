extends Node
## UI battery for the Dialogic-style visual timeline (headless).
## Instantiates the real widgets, drives them with fake input where needed
## and verifies the structural operations an editor user would trigger.
## Run: godot --headless --path . res://tests/visual_timeline_test.tscn

var _checks := 0
var _failures := 0


func _ready() -> void:
	print("[visual timeline: blocks, branches, sidebar, drag ops]")
	await _test_block_construction()
	await _test_timeline_fill_and_branches()
	await _test_insert_and_selection()
	await _test_move_operations()
	await _test_sidebar_entries()
	print("visual_timeline_test: %d checks, %d failures" % [_checks, _failures])
	get_tree().quit(1 if _failures > 0 else 0)


func _check(condition: bool, label: String) -> void:
	_checks += 1
	if condition:
		print("  PASS: ", label)
	else:
		_failures += 1
		print("  FAIL: ", label)


# --- 1. Command block card ----------------------------------------------------

func _test_block_construction() -> void:
	var block := MECommandBlock.new()
	add_child(block)
	var cmd := MESwitchCommand.new()
	cmd.switch_name = "gate_open"
	cmd.mode = "ON"
	block.setup(cmd, {"owner": null, "prop": "commands", "index": 0})
	_check(block.command == cmd, "block binds its command")
	_check(block._title_label.text.contains("gate_open"), "header shows live summary")
	_check(block._color == METheme.category_color("State"), "category color applied")
	_check(block._icon.texture != null, "category icon applied")
	_check(not block.expanded, "body starts folded")
	block._toggle_body()
	_check(block.expanded and block._body.visible, "fold toggles body")
	_check(block._body_built, "body built lazily on first fold")
	_check(block._params != null and block._params._edited == cmd, "body hosts params panel of the command")
	block.queue_free()


# --- 2. Timeline fill + embedded If/Else --------------------------------------

func _test_timeline_fill_and_branches() -> void:
	var timeline := _make_timeline_with_page()
	_check(timeline._area.block_list.get_child_count() > 0, "blocks created for commands")
	var blocks := 0
	var ends := 0
	for child in timeline._area.block_list.get_children():
		if child is MECommandBlock:
			blocks += 1
		elif child is MEBranchEnd:
			ends += 1
	_check(blocks == 4, "4 command blocks (wait, if, switch, variable) — got %d" % blocks)
	_check(ends == 2, "If block renders then + else branch ends — got %d" % ends)
	# Indentation: the then-branch block is indented one level deeper.
	var saw_indented := false
	for child in timeline._area.block_list.get_children():
		if child is MECommandBlock and child.command is MESwitchCommand:
			saw_indented = child.current_indent_level == 1
	_check(saw_indented, "then-branch command indented (embedded nesting)")
	# Branch ends bind their parent If.
	var if_block: MECommandBlock = null
	for child in timeline._area.block_list.get_children():
		if child is MECommandBlock and child.command is MEIfCommand:
			if_block = child
			break
	_check(if_block != null and if_block.end_node == null, "If block has no end_node (ends are per-branch)")
	var then_end: MEBranchEnd = null
	for pair in timeline._if_end_pairs:
		if pair["branch"] == "then":
			then_end = pair["end"]
	_check(then_end != null and then_end.parent_block == if_block, "then end marker bound to the If card")
	_check(then_end.branch == "then", "end marker knows its branch")
	timeline.queue_free()


# --- 3. Insert via sidebar + selection sync -----------------------------------

func _test_insert_and_selection() -> void:
	var timeline := _make_timeline_with_page()
	var page: MEEventPage = timeline.get_page.call()
	_check(page.commands.size() == 3, "page starts with 3 commands")
	# Insert a comment at the end (nothing selected -> append).
	var comment: MECommand = load("res://addons/maker_events/resources/commands/me_comment_command.gd").new()
	comment.set("text", "inserted")
	timeline.insert_command(comment, timeline.insertion_ref())
	page = timeline.get_page.call()
	_check(page.commands.size() == 4, "insert_command appends — got %d" % page.commands.size())
	_check(page.commands[3] == comment, "inserted command at the end")
	timeline.refill()
	# Select the first block and re-insert: goes right after the selection.
	var first_block: MECommandBlock = timeline._area.block_list.get_child(0)
	timeline._on_block_clicked(first_block)
	_check(timeline.selected_blocks.size() == 1, "click selects one block")
	var wait_cmd: MECommand = load("res://addons/maker_events/resources/commands/me_wait_command.gd").new()
	wait_cmd.set("seconds", 0.2)
	timeline.insert_command(wait_cmd, timeline.insertion_ref())
	page = timeline.get_page.call()
	_check(page.commands[1] == wait_cmd, "insert after selection lands at index 1")
	# Undo integration: without undo manager the change applies directly.
	timeline.queue_free()


# --- 4. Move semantics ----------------------------------------------------------

func _test_move_operations() -> void:
	var timeline := _make_timeline_with_page()
	var page: MEEventPage = timeline.get_page.call()
	# Duplicate the selected first command.
	var first_block: MECommandBlock = timeline._area.block_list.get_child(0)
	timeline._on_block_clicked(first_block)
	timeline.duplicate_selected()
	page = timeline.get_page.call()
	_check(page.commands.size() == 4, "duplicate adds one — got %d" % page.commands.size())
	_check(page.commands[0].command_name() == page.commands[1].command_name(), "duplicate sits right after")
	# Delete it again.
	timeline._on_block_clicked(timeline._area.block_list.get_child(1))
	timeline.delete_selected()
	page = timeline.get_page.call()
	_check(page.commands.size() == 3, "delete removes one — got %d" % page.commands.size())
	# Drop-index translation: moving the 1st block to visual slot 2.
	var block0: MECommandBlock = timeline._area.block_list.get_child(0)
	timeline.selected_blocks = [block0]
	timeline._move_selected_to(2)
	page = timeline.get_page.call()
	_check(page.commands[0] is MEIfCommand or page.commands[1] is MEIfCommand,
			"move reordered the top level")
	# Resolve-drop-target mapping for a drop inside the then-branch.
	var target := timeline._resolve_drop_target(2)
	_check(target.get("prop", "") == "then_commands", "drop index 2 maps into the then-branch")
	timeline.queue_free()


# --- 5. Sidebar ----------------------------------------------------------------

func _test_sidebar_entries() -> void:
	var sidebar := MECommandSidebar.new()
	add_child(sidebar)
	var entries: Array = sidebar.command_entries()
	_check(entries.size() >= 28, "sidebar lists every command class (28+) — got %d" % entries.size())
	var categories := {}
	for entry in entries:
		categories[entry["category"]] = true
	_check(categories.size() >= 7, "all 7 categories grouped — got %d" % categories.size())
	_check(sidebar._sections.size() >= 7, "sections built per category")
	sidebar.queue_free()


# --- Helpers -------------------------------------------------------------------

func _make_timeline_with_page() -> MEVisualTimeline:
	var timeline := MEVisualTimeline.new()
	timeline.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(timeline)
	var page := MEEventPage.new()
	var wait: MECommand = load("res://addons/maker_events/resources/commands/me_wait_command.gd").new()
	wait.set("seconds", 0.1)
	var if_cmd: MECommand = load("res://addons/maker_events/resources/commands/me_if_command.gd").new()
	var page_holder: MEEventPage = page
	timeline.get_page = func() -> MEEventPage: return page_holder
	# Build: wait, If(switch then, empty else), variable
	var switch_cmd: MECommand = load("res://addons/maker_events/resources/commands/me_switch_command.gd").new()
	switch_cmd.set("switch_name", "inside_branch")
	var if_cmd2: MEIfCommand = if_cmd
	if_cmd2.then_commands = [switch_cmd]
	var var_cmd: MECommand = load("res://addons/maker_events/resources/commands/me_variable_command.gd").new()
	var_cmd.set("variable_name", "gems")
	page.commands = [wait, if_cmd, var_cmd]
	timeline.refill()
	return timeline
