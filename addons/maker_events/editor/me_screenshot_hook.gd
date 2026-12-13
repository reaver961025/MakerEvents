@tool
class_name MEScreenshotHook
extends RefCounted
## Documentation screenshot automation (developer utility).
##
## When the editor starts with `ME_SHOTS=1`, this hook drives the dock
## through its main views and saves real editor screenshots:
##
##   ME_SHOTS=1 ME_SHOTS_DIR=/tmp/shots ME_SHOTS_SCENE=res://examples/main.tscn \
##   godot --path . --editor
##
## Views captured: 01_dock_event, 02_command_picker, 03_dialogic_editor,
## 04_globals_database.

static func run(plugin: EditorPlugin, dock: MEEventDock) -> void:
	var dir := OS.get_environment("ME_SHOTS_DIR")
	if dir == "" or dock == null:
		return
	DirAccess.make_dir_recursive_absolute(dir)
	await plugin.get_tree().create_timer(2.0).timeout
	# Xvfb has no window manager: set size/position explicitly (twice, the
	# editor may restore its saved size during boot).
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	DisplayServer.window_set_position(Vector2i(0, 0))

	var scene_path := OS.get_environment("ME_SHOTS_SCENE")
	if scene_path != "":
		printerr("ME_SHOTS: opening scene " + scene_path)
		EditorInterface.open_scene_from_path(scene_path)
		# Wait until the scene is actually open (poll, max ~15 s).
		for i in 60:
			await plugin.get_tree().create_timer(0.25).timeout
			var current := EditorInterface.get_edited_scene_root()
			printerr("ME_SHOTS: edited scene = " + str(current))
			if current != null and current.get_node_or_null("Chest") != null:
				printerr("ME_SHOTS: scene ready")
				break
		EditorInterface.set_main_screen_editor("2D")
		await plugin.get_tree().create_timer(1.0).timeout

	var event := _find_event(EditorInterface.get_edited_scene_root())
	if event == null:
		push_warning("ME_SHOTS: no MEEvent found in the edited scene")
		plugin.get_tree().quit(1)
		return
	printerr("ME_SHOTS: event found: " + str(event))
	dock.open_event(event)
	# The dock shares a dock-slot TabContainer with the Inspector; bring our
	# tab forward (walk up: docks may be wrapped in containers).
	var parent := dock.get_parent()
	while parent != null and not (parent is TabContainer):
		parent = parent.get_parent()
	if parent is TabContainer:
		var tabs: TabContainer = parent
		for i in tabs.get_tab_count():
			var tab_control := tabs.get_tab_control(i)
			if tab_control == dock or tab_control.is_ancestor_of(dock):
				tabs.current_tab = i
				break
	printerr("ME_SHOTS: event opened in dock")
	# Select the first command so the Parameters panel shows real content.
	var tree_root := dock._commands_tree.get_root()
	if tree_root != null and tree_root.get_child_count() > 0:
		tree_root.get_child(0).select(0)
	for i in 8:
		await plugin.get_tree().process_frame
		printerr("ME_SHOTS: frame %d alive" % i)
	await plugin.get_tree().create_timer(1.0).timeout
	await _shot(dock, dir, "01_dock_event")
	printerr("ME_SHOTS: shot 1 done")
	# Command picker popup.
	dock._open_command_picker()
	await plugin.get_tree().create_timer(0.6).timeout
	await _shot(dock, dir, "02_command_picker")
	dock._picker.hide()
	printerr("ME_SHOTS: shot 2 done")

	# Timeline command selected → integrated Dialogic editor.
	var row := _find_command_row(dock._commands_tree, MEShowTimelineCommand)
	if row != null:
		row.select(0)
		await plugin.get_tree().create_timer(0.8).timeout
		await _shot(dock, dir, "03_dialogic_editor")
	printerr("ME_SHOTS: shot 3 done")

	# Globals database dialog.
	dock._open_globals_editor()
	await plugin.get_tree().create_timer(0.6).timeout
	await _shot(dock, dir, "04_globals_database")
	for child in dock.get_children():
		if child is MEGlobalsEditor:
			child.hide()
	printerr("ME_SHOTS: shot 4 done")

	printerr("ME_SHOTS: saved to " + dir)
	plugin.get_tree().quit(0)


static func _shot(_dock: Control, dir: String, shot_name: String) -> void:
	# ffmpeg x11grab: robust under Xvfb (Godot's GL readback can stall there).
	# The editor window is maximized, so a full-screen frame is the whole UI.
	var out := dir.path_join(shot_name + ".png")
	var display := OS.get_environment("DISPLAY")
	if display == "":
		printerr("ME_SHOTS: %s -> no DISPLAY" % shot_name)
		return
	var exit_code := OS.execute("ffmpeg", [
		"-y", "-loglevel", "error",
		"-f", "x11grab", "-video_size", "1920x1080", "-i", display,
		"-frames:v", "1", out,
	])
	if exit_code != 0:
		printerr("ME_SHOTS: %s -> ffmpeg exit %d" % [shot_name, exit_code])
	else:
		printerr("ME_SHOTS: %s -> saved" % shot_name)


static func _find_event(node: Node) -> MEEvent:
	if node == null:
		return null
	if node is MEEvent:
		return node
	for child in node.get_children():
		var found := _find_event(child)
		if found != null:
			return found
	return null


static func _find_command_row(tree: Tree, type: Variant) -> TreeItem:
	var root := tree.get_root()
	return _search_rows(root, type)


static func _search_rows(item: TreeItem, type: Variant) -> TreeItem:
	if item == null:
		return null
	var meta: Variant = item.get_metadata(0)
	if meta is Dictionary and not (meta as Dictionary).is_empty():
		var owner_res: Resource = meta.get("owner")
		var prop: String = meta.get("prop", "")
		var index: int = meta.get("index", -1)
		if owner_res != null and prop != "" and index >= 0:
			var list: Array = owner_res.get(prop)
			if index < list.size() and is_instance_of(list[index], type):
				return item
	for child in item.get_children():
		var found := _search_rows(child, type)
		if found != null:
			return found
	return null
