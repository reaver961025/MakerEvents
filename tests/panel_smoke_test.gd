extends SceneTree
## Full editor panel instantiation smoke test (headless).
## Builds the real MEEditorPanel the plugin registers — tabs, event editor,
## timeline, sidebar, globals tab — so layout regressions surface here
## instead of inside Godot's editor.

func _init() -> void:
	var checks := 0
	var failures := 0

	var panel := MEEditorPanel.new()
	root.add_child(panel)
	checks += 1
	print("  PASS: MEEditorPanel instantiated") if panel != null else (print("  FAIL: panel"))

	# The event editor hosts the visual timeline + sidebar.
	var editor: MEEventEditor = null
	for child in _walk(panel):
		if child is MEEventEditor:
			editor = child
			break
	if editor != null:
		checks += 1
		print("  PASS: MEEventEditor child found")
		if editor._timeline is MEVisualTimeline:
			checks += 1
			print("  PASS: visual timeline integrated")
		else:
			failures += 1
			print("  FAIL: visual timeline integrated")
		if editor._sidebar is MECommandSidebar:
			checks += 1
			print("  PASS: command sidebar integrated")
		else:
			failures += 1
			print("  FAIL: command sidebar integrated")
	else:
		failures += 2
		print("  FAIL: MEEventEditor child found")

	# The full refill path runs against a real event without errors.
	if editor != null:
		var event := MEEvent.new()
		event.name = "PanelSmoke"
		event.event_id = "ev_smoke"
		var page := MEEventPage.new()
		var switch_cmd := MESwitchCommand.new()
		switch_cmd.switch_name = "smoke_switch"
		page.commands = [switch_cmd]
		event.pages = [page]
		root.add_child(event)
		editor.open_event(event)
		editor._rebuild_commands()
		checks += 1
		print("  PASS: open_event + rebuild ran")
		var block_count := 0
		for child in _walk(editor._timeline):
			if child is MECommandBlock:
				block_count += 1
		if block_count >= 1:
			checks += 1
			print("  PASS: command block rendered (%d)" % block_count)
		else:
			failures += 1
			print("  FAIL: command block rendered")
		event.queue_free()

	panel.queue_free()
	print("panel_smoke_test: %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)


func _walk(node: Node) -> Array:
	var out: Array = [node]
	for child in node.get_children():
		out.append_array(_walk(child))
	return out
