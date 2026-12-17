extends Node
## MEAgentAPI test battery (headless).
## Run: godot --headless --path . res://tests/agent_api_test.tscn
## Exercises the full project-editing surface an external MCP integration
## would call: schema, scene/event/page/command/condition CRUD, common
## events, globals, dialogue files, live state. Exits 1 on failure.

var _checks := 0
var _failures := 0
var _api: MEAgentAPI
var _globals_path_backup: Variant = null
var _common_path_backup: Variant = null


func _ready() -> void:
	_api = MEAgentAPI.new()
	await _test_status_and_schema()
	await _test_scene_reading()
	await _test_globals()
	await _test_common_events()
	await _test_scene_editing()
	await _test_timelines()
	await _test_state()
	await _test_live_event()
	await _test_v2_refactor()
	_restore_paths()
	print("agent_api_test: %d checks, %d failures" % [_checks, _failures])
	get_tree().quit(1 if _failures > 0 else 0)


func _check(condition: bool, label: String) -> void:
	_checks += 1
	if condition:
		print("  PASS: ", label)
	else:
		_failures += 1
		print("  FAIL: ", label)


func _check_env(envelope: Dictionary, label: String) -> bool:
	_check(envelope.get("ok", false), label)
	return envelope.get("ok", false)


# --- 1. Status & schema ------------------------------------------------------

func _test_status_and_schema() -> void:
	print("[status + schema]")
	var status := _api.get_status()
	_check_env(status, "get_status ok")
	_check(status.get("godot_version", "").begins_with("4.7"), "godot version reported")
	_check(status.get("default_handlers_enabled") == true, "default handlers enabled")

	var commands := _api.list_commands()
	_check_env(commands, "list_commands ok")
	var classes: Array = commands.get("commands", []).map(func(c): return c["class"])
	_check(classes.size() == 28, "28 command classes (got %d)" % classes.size())
	_check(classes.has("MEShowChoicesCommand") and classes.has("METintScreenCommand") and classes.has("MESetLocalVarCommand"), "v2 commands registered")
	_check(classes.has("MEShowTimelineCommand"), "MEShowTimelineCommand in schema")
	_check(classes.has("MESwitchCommand"), "MESwitchCommand in schema")
	var timeline: Dictionary = commands["commands"].filter(func(c): return c["class"] == "MEShowTimelineCommand")[0]
	var param_names: Array = timeline["parameters"].map(func(p): return p["name"])
	_check(param_names.has("timeline_path") and param_names.has("wait_for_end"),
			"command schema exposes timeline_path + wait_for_end")

	var conditions := _api.list_conditions()
	_check_env(conditions, "list_conditions ok")
	_check(conditions.get("conditions", []).size() == 4, "4 condition classes")


# --- 2. Scene reading --------------------------------------------------------

func _test_scene_reading() -> void:
	print("[scene reading]")
	var scenes := _api.list_scenes()
	_check_env(scenes, "list_scenes ok")
	var paths: Array = scenes.get("scenes", []).map(func(s): return s["path"])
	_check(paths.has("res://examples/main.tscn"), "demo scene listed")

	var scene := _api.get_scene("res://examples/main.tscn")
	_check_env(scene, "get_scene ok")
	_check(scene.get("events", []).size() >= 3, "demo scene has events")

	var event := _api.get_event("res://examples/main.tscn", "ev_chest")
	_check_env(event, "get_event by event_id")
	_check(event.get("event", {}).get("page_count", 0) >= 1, "event has pages")

	var by_node := _api.get_event("res://examples/main.tscn", "Chest")
	_check_env(by_node, "get_event by node name")

	var missing := _api.get_event("res://examples/main.tscn", "ev_nope")
	_check(not missing.get("ok", true), "unknown event_id errors cleanly")

	var validation := _api.validate_scene("res://examples/main.tscn")
	_check_env(validation, "validate_scene ok")
	_check(validation.get("events", 0) >= 3, "validation counted events")


# --- 3. Globals --------------------------------------------------------------

func _test_globals() -> void:
	print("[globals]")
	_globals_path_backup = ProjectSettings.get_setting("maker_events/globals_path")
	ProjectSettings.set_setting("maker_events/globals_path", "user://agent_globals.tres")

	_check_env(_api.upsert_global("switch", "agent_test_switch", true), "upsert switch")
	_check_env(_api.upsert_global("variable", "agent_test_var", 42), "upsert variable")
	var bad := _api.upsert_global("switch", "agent_bad", "not-a-bool")
	_check(not bad.get("ok", true), "non-bool switch value rejected")

	var listed := _api.list_globals()
	_check_env(listed, "list_globals ok")
	var switch_names := []
	for entry in listed.get("switches", []):
		switch_names.append(entry.get("name"))
	var variable_names := []
	for entry in listed.get("variables", []):
		variable_names.append(entry.get("name"))
	_check(switch_names.has("agent_test_switch"), "switch in database")
	_check(variable_names.has("agent_test_var"), "variable in database")
	_check(listed.get("runtime_switch_values", {}).get("agent_test_switch") == true,
			"runtime switch value reported")

	_check_env(_api.delete_global("switch", "agent_test_switch"), "delete switch")
	var after := _api.list_globals()
	var switch_names_after := []
	for entry in after.get("switches", []):
		switch_names_after.append(entry.get("name"))
	_check(not switch_names_after.has("agent_test_switch"), "switch removed from database")


# --- 4. Common events --------------------------------------------------------

func _test_common_events() -> void:
	print("[common events]")
	_common_path_backup = ProjectSettings.get_setting("maker_events/common_events_path")
	ProjectSettings.set_setting("maker_events/common_events_path", "user://agent_commons.tres")
	# A previously interrupted run leaves the commons file behind; clear the
	# fixtures so counts below stay deterministic.
	_api.delete_common_event("agent_ce", true)
	_api.delete_common_event("agent_ce_renamed", true)

	var created := _api.create_common_event("agent_ce", [
		{"class": "MESwitchCommand", "parameters": {"switch_name": "agent_ce_switch", "mode": "ON"}},
		{"class": "MEIfCommand", "parameters": {
			"condition": {"class": "MESwitchCondition", "parameters": {"switch_name": "agent_ce_switch", "expected": true}},
			"then": [{"class": "MEShowTimelineCommand", "parameters": {"timeline_path": "res://dialogic/timelines/elder_intro.dtl"}}],
		}},
		{"class": "MEWaitCommand", "parameters": {"seconds": 0.5}},
	])
	_check_env(created, "create_common_event with nested If spec")
	_check(created.get("command_count", 0) == 3, "3 commands created")

	var dup := _api.create_common_event("agent_ce")
	_check(not dup.get("ok", true), "duplicate name rejected")

	var unknown := _api.create_common_event("agent_ce2", [{"class": "MENopeCommand"}])
	_check(not unknown.get("ok", true), "unknown command class rejected")

	var detail := _api.get_common_event("agent_ce")
	_check_env(detail, "get_common_event")
	var cmds: Array = detail.get("event", {}).get("commands", [])
	_check(cmds.size() == 3, "detail lists commands")
	if cmds.size() == 3:
		_check(cmds[1].get("class") == "MEIfCommand", "If command described")
		_check(cmds[1].get("then", []).size() == 1, "nested then branch described")
		_check(str(cmds[1].get("parameters", {}).get("condition", {}).get("class")) == "MESwitchCondition",
				"condition spec stored")

	var inserted := _api.add_common_command("agent_ce",
			{"class": "MECommentCommand", "parameters": {"text": "inserted"}}, 1)
	_check_env(inserted, "add_common_command at position 1")
	_check(inserted.get("index", -1) == 1, "inserted at requested index")

	var updated := _api.update_common_command("agent_ce", 3, {"seconds": 1.5})
	_check_env(updated, "update_common_command")
	_check(float(updated.get("command", {}).get("parameters", {}).get("seconds", 0.0)) == 1.5,
			"parameter persisted")

	var moved := _api.move_common_command("agent_ce", 0, 2)
	_check_env(moved, "move_common_command")
	_check(moved.get("summaries", []).size() == 4, "summaries after move")

	var removed := _api.remove_common_command("agent_ce", 3)
	_check_env(removed, "remove_common_command")

	var renamed := _api.rename_common_event("agent_ce", "agent_ce_renamed")
	_check_env(renamed, "rename_common_event")
	_check(_api.get_common_event("agent_ce").get("ok", true) == false, "old name gone")
	_check_env(_api.get_common_event("agent_ce_renamed"), "new name resolves")

	_check_env(_api.delete_common_event("agent_ce_renamed"), "delete_common_event")
	_check(_api.get_common_event("agent_ce_renamed").get("ok", true) == false, "deleted event gone")


# --- 5. Scene editing --------------------------------------------------------

func _test_scene_editing() -> void:
	print("[scene editing]")
	var scratch_path := "user://agent_scratch.tscn"
	var root := Node2D.new()
	root.name = "AgentScratch"
	var pack := PackedScene.new()
	var pack_err := pack.pack(root)
	root.free()
	_check(pack_err == OK, "scratch scene packed")
	var save_err := ResourceSaver.save(pack, scratch_path)
	_check(save_err == OK, "scratch scene saved")

	var created := _api.create_event(scratch_path, "ev_agent", {"x": 100.0, "y": 50.0})
	_check_env(created, "create_event")
	_check(created.get("node", "") == "NewEvent", "node created with generated name")

	var dup := _api.create_event(scratch_path, "ev_agent")
	_check(not dup.get("ok", true), "duplicate event_id rejected")

	var fetched := _api.get_event(scratch_path, "ev_agent")
	_check_env(fetched, "get_event on edited scene")

	var set_result := _api.set_event(scratch_path, "ev_agent", {
		"event_id": "ev_agent2",
		"position": {"x": 200.0, "y": 75.0},
	})
	_check_env(set_result, "set_event id + position")
	_check(set_result.get("event_id", "") == "ev_agent2", "event_id persisted")

	var page0 := _api.add_page(scratch_path, "ev_agent2", {"trigger": "Autorun", "on_finish_self_switch": "A"})
	_check_env(page0, "add_page Autorun with escape switch")
	_check(page0.get("page_index", -1) == 0, "first page index 0")
	var page1 := _api.add_page(scratch_path, "ev_agent2", {"trigger": "Action Button", "page_name": "Talk"})
	_check_env(page1, "add_page Action Button")

	var bad_page := _api.add_page(scratch_path, "ev_agent2", {"on_finish_self_switch": "Z"})
	_check(not bad_page.get("ok", true), "invalid on_finish letter rejected")

	var set_page := _api.set_page(scratch_path, "ev_agent2", 0, {"through": true})
	_check_env(set_page, "set_page through")

	var cmd_if := _api.add_command(scratch_path, "ev_agent2", 0, {
		"class": "MEIfCommand",
		"parameters": {
			"condition": {"class": "MESwitchCondition", "parameters": {"switch_name": "agent_switch", "expected": true}},
			"then": [{"class": "MEShowTimelineCommand", "parameters": {"timeline_path": "res://dialogic/timelines/elder_intro.dtl"}}],
		},
	})
	_check_env(cmd_if, "add_command nested If spec")
	_check(cmd_if.get("index", -1) == 0, "If inserted at 0")

	var cmd_switch := _api.add_command(scratch_path, "ev_agent2", 0,
			{"class": "MESwitchCommand", "parameters": {"switch_name": "agent_switch", "mode": "ON"}})
	_check_env(cmd_switch, "add_command switch")

	var updated := _api.update_command(scratch_path, "ev_agent2", 0, 1, {"mode": "OFF"})
	_check_env(updated, "update_command mode via enum-name string")
	_check(str(updated.get("command", {}).get("parameters", {}).get("mode")) == "OFF",
			"mode persisted as OFF")

	# Branch children are addressed by rewriting the If's then/else arrays.
	var branch_rewrite := _api.update_command(scratch_path, "ev_agent2", 0, 0, {
		"then": [{"class": "MECommentCommand", "parameters": {"text": "rewritten branch"}}],
	})
	_check_env(branch_rewrite, "update_command rewrites If then-branch")
	if branch_rewrite.get("ok", false):
		var then_arr: Array = branch_rewrite["command"].get("then", [])
		_check(then_arr.size() == 1 and str(then_arr[0].get("class")) == "MECommentCommand",
				"branch rewrite replaced then content")
	else:
		_check(false, "branch rewrite replaced then content")

	var moved := _api.move_command(scratch_path, "ev_agent2", 0, 1, 0)
	_check_env(moved, "move_command 1 -> 0")
	var detail := _api.get_event(scratch_path, "ev_agent2")
	if detail.get("ok", false):
		var cmds: Array = detail["event"]["pages"][0]["commands"]
		_check(cmds.size() == 2, "two commands after edits")
		if cmds.size() == 2:
			_check(cmds[0]["class"] == "MESwitchCommand", "switch moved to front")
			_check(str(cmds[0]["parameters"].get("mode")) == "OFF", "moved command keeps edit")

	var removed := _api.remove_command(scratch_path, "ev_agent2", 0, 1)
	_check_env(removed, "remove_command")
	_check(removed.get("command_count", -1) == 1, "one command left")

	var cond := _api.add_condition(scratch_path, "ev_agent2", 0,
			{"class": "MESwitchCondition", "parameters": {"switch_name": "agent_switch", "expected": false}})
	_check_env(cond, "add_condition")
	var cond_removed := _api.remove_condition(scratch_path, "ev_agent2", 0, 0)
	_check_env(cond_removed, "remove_condition")

	var out_of_range := _api.remove_command(scratch_path, "ev_agent2", 0, 9)
	_check(not out_of_range.get("ok", true), "out-of-range index rejected")

	var validation := _api.validate_scene(scratch_path)
	_check_env(validation, "validate_scene on edited scene")
	_check(validation.get("issues", ["x"]).is_empty() or validation.get("issue_count", 1) == 0,
			"no validation issues in well-formed event")

	var deleted := _api.delete_event(scratch_path, "ev_agent2")
	_check_env(deleted, "delete_event")
	var final_check := _api.get_scene(scratch_path)
	_check(final_check.get("events", [1]).is_empty(), "scene empty after delete")

	DirAccess.remove_absolute(ProjectSettings.globalize_path(scratch_path))


# --- 6. Timelines ------------------------------------------------------------

func _test_timelines() -> void:
	print("[timelines]")
	var path := "res://dialogic/timelines/agent_tmp.dtl"
	var written := _api.write_timeline(path, "join default\nElder: Written by the agent API.\n")
	_check_env(written, "write_timeline")
	var read := _api.read_timeline(path)
	_check_env(read, "read_timeline")
	_check(read.get("text", "").contains("agent API"), "text round-trips")
	var listed := _api.list_timelines()
	var names: Array = listed.get("timelines", []).map(func(t): return t["path"])
	_check(names.has(path), "list_timelines includes new file")

	var bad_ext := _api.write_timeline("res://dialogic/timelines/agent_tmp.gd", "nope")
	_check(not bad_ext.get("ok", true), "non-dialogue extension rejected")
	var bad_root := _api.write_timeline("user://agent_tmp.dtl", "nope")
	_check(not bad_root.get("ok", true), "user:// rejected (res:// only)")

	DirAccess.remove_absolute(path)


# --- 7. Runtime state --------------------------------------------------------

func _test_state() -> void:
	print("[runtime state]")
	var rt: Node = MakerEvents
	rt.reset()
	_check_env(_api.set_switch("agent_state_switch", true), "set_switch")
	_check(_api.get_switch("agent_state_switch").get("value") == true, "get_switch round-trip")
	_check_env(_api.set_variable("agent_state_var", 7), "set_variable")
	_check(_api.get_variable("agent_state_var").get("value") == 7, "get_variable round-trip")

	var state := _api.get_state()
	_check_env(state, "get_state")
	_check(state.get("state", {}).get("switches", {}).has("agent_state_switch"),
			"state snapshot includes switches")

	var saved: Dictionary = rt.save_data()
	rt.reset()
	_check(rt.get_switch("agent_state_switch") == false, "reset cleared switch")
	_check(rt.load_data(saved), "load_state accepts own save")
	_check(rt.get_switch("agent_state_switch") == true, "state restored via API save/load")
	rt.reset()


# --- 8. Live event -----------------------------------------------------------

func _test_live_event() -> void:
	print("[live event]")
	var rt: Node = MakerEvents
	rt.reset()
	var event := MEEvent.new()
	event.name = "AgentLive"
	event.event_id = "ev_live"
	var page := MEEventPage.new()
	var wait := MEWaitCommand.new()
	wait.seconds = 0.15
	var cmd := MESwitchCommand.new()
	cmd.switch_name = "agent_live_switch"
	cmd.mode = "ON"
	page.commands = [wait, cmd]
	# Assign pages BEFORE add_child so _ready() resolves the active page;
	# start() refuses to run while _active_page is null.
	event.pages = [page]
	add_child(event)

	var started := _api.start_event("ev_live")
	_check_env(started, "start_event by event_id")
	_check(started.get("busy") == true, "runtime busy after start")

	for i in 600:
		if not rt.is_busy():
			break
		await get_tree().process_frame
	_check(not rt.is_busy(), "event finished")
	_check(rt.get_switch("agent_live_switch") == true, "live event applied its command")

	var missing := _api.start_event("ev_nope")
	_check(not missing.get("ok", true), "unknown event rejected")
	event.queue_free()
	rt.reset()

	# MakerEvents.agent is the stable shared instance.
	_check(MakerEvents.get_agent() != null, "MakerEvents.get_agent() available")
	var via_runtime: Dictionary = MakerEvents.agent.get_switch("agent_live_switch")
	_check_env(via_runtime, "calls through MakerEvents.agent work")


# --- 9. v2.0.0 refactor: find_usages / rename / validate / batch -------------

func _test_v2_refactor() -> void:
	print("[v2 refactor: rename, find_usages, validate, batch]")
	# Point globals + common events at throwaway user:// copies so the real
	# project files are never touched.
	_globals_path_backup = ProjectSettings.get_setting("maker_events/globals_path")
	_common_path_backup = ProjectSettings.get_setting("maker_events/common_events_path")
	ProjectSettings.set_setting("maker_events/globals_path", "user://agent_v2_globals.tres")
	ProjectSettings.set_setting("maker_events/common_events_path", "user://agent_v2_commons.tres")

	# A switch used in one common event and a variable used in another.
	var up1 := _api.upsert_global("switch", "v2_chest", false)
	_check_env(up1, "upsert switch v2_chest")
	var up2 := _api.upsert_global("variable", "v2_gems", 0, "int", 0)
	_check_env(up2, "upsert typed variable v2_gems")
	var listed := _api.list_globals()
	var var_types := {}
	for entry in listed.get("variables", []):
		var_types[entry.get("name")] = entry.get("type")
	_check(var_types.get("v2_gems", "") == "int", "declared type reported")

	# Common event bodies referencing both names.
	var ce1 := _api.create_common_event("v2_ce", [
		{"class": "MESwitchCommand", "parameters": {"switch_name": "v2_chest", "mode": "ON"}},
	])
	_check_env(ce1, "common event created with switch use")

	# find_usages BEFORE rename.
	var usages_before: Dictionary = _api.find_usages("switch", "v2_chest")
	_check_env(usages_before, "find_usages ok")
	_check(usages_before.get("count", 0) == 1, "find_usages counts the common-event use")
	var usage_rows: Array = usages_before.get("usages", [])
	if usage_rows.size() > 0:
		_check(str(usage_rows[0].get("scene", "")).contains("(common events)"), "usage located in common events")
		_check(str(usage_rows[0].get("class", "")) == "MESwitchCommand", "usage names the command class")

	# rename_global: declaration + common-body reference must both move.
	var ren: Dictionary = _api.rename_global("switch", "v2_chest", "v2_chest_open")
	_check_env(ren, "rename_global ok")
	_check(int(ren.get("usages_updated", -1)) == 1, "rename reports 1 reference updated")
	var after := _api.list_globals()
	var switch_names_after := []
	for entry in after.get("switches", []):
		switch_names_after.append(entry.get("name"))
	_check(not switch_names_after.has("v2_chest"), "old switch name gone from database")
	_check(switch_names_after.has("v2_chest_open"), "new switch name declared")
	var detail: Dictionary = _api.get_common_event("v2_ce")
	var cmds: Array = detail.get("event", {}).get("commands", [])
	_check(cmds.size() > 0 and str(cmds[0].get("parameters", {}).get("switch_name", "")) == "v2_chest_open",
			"command inside common event refactored")

	# A call to the common event gets refactored by rename_common_event too.
	var call_cmd: Dictionary = _api.create_common_event("v2_caller", [
		{"class": "MECallCommonEventCommand", "parameters": {"common_event_name": "v2_ce"}},
	])
	_check_env(call_cmd, "caller common event created")
	var ren_ce: Dictionary = _api.rename_common_event("v2_ce", "v2_ce_renamed")
	_check_env(ren_ce, "rename_common_event ok")
	var caller: Dictionary = _api.get_common_event("v2_caller")
	var caller_cmds: Array = caller.get("event", {}).get("commands", [])
	_check(caller_cmds.size() > 0 and str(caller_cmds[0].get("parameters", {}).get("common_event_name", "")) == "v2_ce_renamed",
			"Call Common Event refactored (the 1.2.1 bug is fixed)")

	# delete_global: v2_gems is declared but never used, so it deletes
	# directly; the referenced switch is refused unless forced.
	var del_ok: Dictionary = _api.delete_global("variable", "v2_gems")
	_check_env(del_ok, "delete unused variable succeeds")
	var del_used: Dictionary = _api.delete_global("switch", "v2_chest_open")
	_check(not del_used.get("ok", true), "delete referenced switch refused")
	var del_force: Dictionary = _api.delete_global("switch", "v2_chest_open", true)
	_check_env(del_force, "delete referenced switch forced")
	_check(int(del_force.get("orphaned_references", -1)) >= 1, "forced delete reports orphans")

	# validate_project runs on the whole project without erroring.
	var report := _api.validate_project()
	_check_env(report, "validate_project ok")
	_check(report.has("issues") and report.has("issue_count"), "validate_project envelope shape")

	# batch: two good ops apply; a bad op rolls the whole thing back.
	var batch_ok: Dictionary = _api.batch([
		{"op": "create_common_event", "args": ["v2_batch_ce", [{"class": "MECommentCommand", "parameters": {"text": "b"}}]]},
		{"op": "rename_common_event", "args": ["v2_batch_ce", "v2_batch_ce2"]},
	])
	_check_env(batch_ok, "batch applies valid operations")
	_check(int(batch_ok.get("applied", 0)) == 2, "both batch ops applied")
	_check(_api.get_common_event("v2_batch_ce2").get("ok", false), "batch result visible")

	var batch_bad: Dictionary = _api.batch([
		{"op": "create_common_event", "args": ["v2_batch_ok", []]},
		{"op": "nope_not_a_method", "args": []},
	])
	_check(not batch_bad.get("ok", true), "batch fails on unknown op")
	_check("error" in batch_bad, "batch failure explains itself")

	# export/import round-trip: same payload, fresh event_id (collision guard).
	var exported: Dictionary = _api.export_event("res://examples/main.tscn", "ev_chest") if _scene_has_event("res://examples/main.tscn", "ev_chest") else {"ok": false}
	if exported.get("ok", false):
		var payload: Dictionary = exported.duplicate(true)
		payload["event"]["event_id"] = "ev_chest_imported"
		var imported: Dictionary = _api.import_event("res://examples/main.tscn", payload, {"x": 999, "y": 999})
		_check_env(imported, "import_event round-trip")
		if imported.get("ok", false):
			var round_trip: Dictionary = _api.get_event("res://examples/main.tscn", "ev_chest_imported")
			_check_env(round_trip, "imported event readable")
			_check(str(round_trip.get("event", {}).get("event_id", "")) == "ev_chest_imported", "imported event_id preserved")
			_api.delete_event("res://examples/main.tscn", "ev_chest_imported")
		var dup: Dictionary = _api.import_event("res://examples/main.tscn", exported, {"x": 1, "y": 1})
		_check(not dup.get("ok", true), "import with existing event_id refused")
	else:
		_check(true, "export_event skipped (no ev_chest in demo scene)")

	# Clean the throwaway common events.
	_api.delete_common_event("v2_ce_renamed", true)
	_api.delete_common_event("v2_caller", true)
	_api.delete_common_event("v2_batch_ce2", true)


func _scene_has_event(scene_path: String, event_ref: String) -> bool:
	var packed: PackedScene = load(scene_path) if ResourceLoader.exists(scene_path) else null
	if packed == null:
		return false
	var scene := packed.instantiate()
	var found := false
	for node in _api._iter_tree(scene):
		if str(node.get("event_id")) == event_ref or str(node.name) == event_ref:
			found = true
	scene.free()
	return found


func _restore_paths() -> void:
	if _globals_path_backup != null:
		ProjectSettings.set_setting("maker_events/globals_path", _globals_path_backup)
	else:
		ProjectSettings.set_setting("maker_events/globals_path", "res://maker_events_globals.tres")
	if _common_path_backup != null:
		ProjectSettings.set_setting("maker_events/common_events_path", _common_path_backup)
	else:
		ProjectSettings.set_setting("maker_events/common_events_path", "res://maker_events_common_events.tres")
