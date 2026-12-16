class_name MEAgentAPI
extends RefCounted
## Project-editing API for external tools and AI agents.
##
## One object exposing everything needed to inspect and modify a project's
## MakerEvents data directly — events, pages, commands (including nested
## If branches), conditions, the switches/variables database, common events,
## dialogue files and the live runtime state — with validation and
## machine-readable results. This is the integration point for external
## MCP servers, level editors and CI scripts: call these methods from
## GDScript (in-game, in-editor or headless) and JSON-encode the envelopes.
##
## Usage:
##   var api := MEAgentAPI.new()          # standalone (resolves the autoload)
##   var api := MakerEvents.agent         # stable instance on the runtime
##   var res := api.create_event("res://levels/forest.tscn", "ev_chest")
##
## Every method returns a Dictionary envelope:
##   { "ok": true,  ...result fields }
##   { "ok": false, "error": "human readable reason" }
## so callers never need to catch exceptions. Parameters accept plain
## JSON-shaped values (dicts for Vector2/Color, strings for resources and
## node paths, ints for enums) — see _coerce_param for the conversions.
##
## Command / condition specs used by the authoring methods:
##   { "class": "MESwitchCommand", "parameters": { "switch_name": "x", "mode": "ON" } }
## Nested If branches use "then" / "else" arrays of specs; MEIfCommand's
## condition is itself a condition spec. Class lists come from
## list_commands() / list_conditions().

const RUNTIME_PATH := "res://addons/maker_events/runtime/maker_runtime.gd"
const EVENT_SCRIPT_PATH := "res://addons/maker_events/runtime/maker_event.gd"
const DIALOGUE_DIR_HINT := "res://dialogic/timelines"

var runtime: Node = null
var _event_script: GDScript
var _command_scripts := {}  # class name -> GDScript
var _condition_scripts := {}  # class name -> GDScript


func _init(p_runtime: Node = null) -> void:
	runtime = p_runtime
	_event_script = load(EVENT_SCRIPT_PATH)
	_scan_command_classes()


## Runtime autoload resolved on demand (headless `--script` sessions never
## load autoloads; state methods then return a clear error instead).
func get_runtime() -> Node:
	if runtime != null and is_instance_valid(runtime):
		return runtime
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		var tree_root: Node = (loop as SceneTree).root
		if tree_root != null and tree_root.has_node("MakerEvents"):
			runtime = tree_root.get_node("MakerEvents")
	return runtime


# === STATUS & SCHEMA =======================================================

## MakerEvents and integration status in one snapshot.
func get_status() -> Dictionary:
	var rt := get_runtime()
	var has_defaults := false
	if rt != null and rt.has_method("use_default_handlers"):
		has_defaults = rt.use_default_handlers()
	var pinned: String = ProjectSettings.get_setting("maker_events/dialogue/provider", "auto")
	return {
		"ok": true,
		"version": ProjectSettings.get_setting("application/config/version", "unknown"),
		"godot_version": Engine.get_version_info().get("string", ""),
		"dialogic_installed": ProjectSettings.has_setting("autoload/Dialogic"),
		"dialogue_manager_installed": ProjectSettings.has_setting("autoload/DialogueManager"),
		"dialogue_provider_setting": pinned,
		"resolved_dialogue_provider": rt.resolve_dialogue_provider() if rt != null and rt.has_method("resolve_dialogue_provider") else "unknown",
		"default_handlers_enabled": has_defaults,
		"interact_action": ProjectSettings.get_setting("maker_events/input/interact_action", "interact"),
		"globals_path": ProjectSettings.get_setting("maker_events/globals_path", "res://maker_events_globals.tres"),
		"common_events_path": ProjectSettings.get_setting("maker_events/common_events_path", "res://maker_events_common_events.tres"),
	}


## Installed command types with parameters and defaults — the schema an
## agent needs before building specs.
func list_commands() -> Dictionary:
	var out := []
	for class_name_key in _command_scripts:
		var script: GDScript = _command_scripts[class_name_key]
		var instance: MECommand = script.new()
		out.append({
			"class": class_name_key,
			"command_name": instance.command_name(),
			"category": script.category(),
			"parameters": _param_schema(instance),
		})
	out.sort_custom(func(a, b) -> bool: return str(a["command_name"]) < str(b["command_name"]))
	return {"ok": true, "commands": out}


## Installed condition types (same shape as list_commands).
func list_conditions() -> Dictionary:
	var out := []
	for class_name_key in _condition_scripts:
		var script: GDScript = _condition_scripts[class_name_key]
		var instance: MECondition = script.new()
		out.append({
			"class": class_name_key,
			"condition_name": instance.condition_name(),
			"parameters": _param_schema(instance),
		})
	out.sort_custom(func(a, b) -> bool: return str(a["condition_name"]) < str(b["condition_name"]))
	return {"ok": true, "conditions": out}


# === SCENES & EVENTS (read) ================================================

## Every scene in the project that contains MEEvent nodes.
func list_scenes() -> Dictionary:
	var scenes := []
	for path in _scan_dir("res://", "tscn"):
		var scene_info := _describe_scene(path)
		if not scene_info.is_empty():
			scenes.append(scene_info)
	return {"ok": true, "scenes": scenes}


## One scene in depth: events with pages, triggers, conditions and full
## command parameters (recursively for If branches).
func get_scene(path: String) -> Dictionary:
	var packed: PackedScene = load(path) if ResourceLoader.exists(path) else null
	if packed == null:
		return _err("scene not found or not a PackedScene: %s" % path)
	var scene := packed.instantiate()
	var events := []
	for node in _iter_tree(scene):
		if node is MEEvent or _script_path_of(node) == EVENT_SCRIPT_PATH:
			events.append(describe_event(node))
	var descriptions := {"ok": true, "path": path, "events": events}
	scene.free()
	return descriptions


## One event from a scene file, matched by event_id or node name.
func get_event(scene_path: String, event_ref: String) -> Dictionary:
	return _read_scene_event(scene_path, event_ref, func(scene: Node, event: Node) -> Dictionary:
		return {"ok": true, "event": describe_event(event)})


## Full description of a live event node.
func describe_event(event: Node) -> Dictionary:
	var pages := []
	for page in event.pages:
		pages.append(describe_page(page))
	return {
		"node": event.name,
		"event_id": event.event_id,
		"page_count": event.pages.size(),
		"pages": pages,
	}


func describe_page(page: MEEventPage) -> Dictionary:
	var conditions := []
	for condition in page.conditions:
		if condition == null:
			conditions.append({"class": "(null)"})
			continue
		conditions.append({
			"class": condition.get_script().get_global_name(),
			"summary": condition.summary(),
			"parameters": _plain_params(condition),
		})
	var commands := []
	for cmd in page.commands:
		commands.append(describe_command(cmd))
	return {
		"name": page.page_name,
		"trigger": page.trigger_name(),
		"through": page.through,
		"conditions": conditions,
		"commands": commands,
		"on_finish_self_switch": page.on_finish_self_switch,
		"on_finish_switch": page.on_finish_switch,
		"on_finish_switch_mode": page.on_finish_switch_mode,
	}


## Full description of one command, nested branches included.
func describe_command(cmd: MECommand) -> Dictionary:
	if cmd == null:
		return {"class": "(null)"}
	var entry := {
		"class": cmd.get_script().get_global_name(),
		"summary": cmd.summary(),
		"parameters": _plain_params(cmd),
	}
	if cmd is MEIfCommand:
		entry["then"] = _describe_commands(cmd.then_commands)
		entry["else"] = _describe_commands(cmd.else_commands)
	return entry


# === SCENES & EVENTS (write) ===============================================

## Adds an MEEvent node to a scene file and saves it. event_id is generated
## when omitted. The scene is repacked through PackedScene — verify diffs
## before committing.
func create_event(scene_path: String, event_id: String = "", position: Variant = null) -> Dictionary:
	if not ResourceLoader.exists(scene_path):
		return _err("scene not found: %s" % scene_path)
	if event_id == "":
		event_id = "ev_%d" % (Time.get_unix_time_from_system() as int)
	if _event_exists(scene_path, event_id):
		return _err("an event with event_id '%s' already exists in %s" % [event_id, scene_path])
	var packed: PackedScene = load(scene_path)
	if packed == null:
		return _err("scene not found or not a PackedScene: %s" % scene_path)
	var scene := packed.instantiate()
	var taken := {}
	for node in _iter_tree(scene):
		taken[str(node.name)] = true
	var node_name := "NewEvent"
	var counter := 2
	while taken.has(node_name):
		node_name = "NewEvent%d" % counter
		counter += 1
	var event: Area2D = _event_script.new()
	event.name = node_name
	if position is Dictionary:
		event.position = Vector2(float(position.get("x", 0.0)), float(position.get("y", 0.0)))
	elif position is Vector2:
		event.position = position
	scene.add_child(event)
	event.owner = scene
	event.set("event_id", event_id)
	var save := _save_scene_file(scene, scene_path)
	scene.free()
	if not save["ok"]:
		return save
	return {"ok": true, "scene": scene_path, "node": node_name, "event_id": event_id}


## Deletes an event node from a scene file.
func delete_event(scene_path: String, event_ref: String) -> Dictionary:
	return _edit_scene_event(scene_path, event_ref, func(_scene: Node, event: Node) -> Dictionary:
		event.free()
		return {"ok": true, "deleted": event_ref})


## Edits an event's properties. Accepted props: event_id, position {x, y}.
func set_event(scene_path: String, event_ref: String, props: Dictionary) -> Dictionary:
	return _edit_scene_event(scene_path, event_ref, func(scene: Node, event: Node) -> Dictionary:
		if props.has("event_id"):
			var new_id := str(props["event_id"])
			for node in _iter_tree(scene):
				if node != event and _script_path_of(node) == EVENT_SCRIPT_PATH and str(node.get("event_id")) == new_id:
					return _err("another event already uses event_id '%s'" % new_id)
			event.set("event_id", new_id)
		if props.has("position"):
			var pos: Variant = props["position"]
			if pos is Dictionary:
				event.position = Vector2(float(pos.get("x", 0.0)), float(pos.get("y", 0.0)))
			elif pos is Vector2:
				event.position = pos
			else:
				return _err("position must be {x, y} or Vector2")
		return {"ok": true, "event_id": str(event.get("event_id")), "position": _plain(event.position)})


## Adds a page. props: page_name, trigger, through, on_finish_self_switch,
## on_finish_switch, on_finish_switch_mode. Returns the new page index.
func add_page(scene_path: String, event_ref: String, props: Dictionary = {}) -> Dictionary:
	return _edit_scene_event(scene_path, event_ref, func(_scene: Node, event: Node) -> Dictionary:
		var page := MEEventPage.new()
		var applied := _apply_page_props(page, props)
		if not applied.get("ok", false):
			return applied
		event.pages.append(page)
		return {"ok": true, "page_index": event.pages.size() - 1})


## Removes a page by index.
func remove_page(scene_path: String, event_ref: String, page_index: int) -> Dictionary:
	return _edit_scene_event(scene_path, event_ref, func(_scene: Node, event: Node) -> Dictionary:
		var check := _index_ok(page_index, event.pages.size(), "page_index")
		if check != "":
			return _err(check)
		event.pages.remove_at(page_index)
		return {"ok": true, "page_count": event.pages.size()})


## Edits page properties (same keys as add_page; conditions/commands are
## managed through their own methods).
func set_page(scene_path: String, event_ref: String, page_index: int, props: Dictionary) -> Dictionary:
	return _edit_scene_event(scene_path, event_ref, func(_scene: Node, event: Node) -> Dictionary:
		var check := _index_ok(page_index, event.pages.size(), "page_index")
		if check != "":
			return _err(check)
		var applied := _apply_page_props(event.pages[page_index], props)
		if not applied.get("ok", false):
			return applied
		return {"ok": true, "page_index": page_index})


## Inserts a command built from a spec. position -1 appends.
func add_command(scene_path: String, event_ref: String, page_index: int, spec: Dictionary, position: int = -1) -> Dictionary:
	return _edit_scene_event(scene_path, event_ref, func(_scene: Node, event: Node) -> Dictionary:
		var check := _index_ok(page_index, event.pages.size(), "page_index")
		if check != "":
			return _err(check)
		var built := _build_command(spec)
		if not built.get("ok", false):
			return built
		var commands: Array = event.pages[page_index].commands
		var at := commands.size() if position < 0 else clampi(position, 0, commands.size())
		commands.insert(at, built["command"])
		return {"ok": true, "index": at, "command": describe_command(built["command"])})


## Edits an existing command's parameters (partial update; nested "then"/
## "else" spec arrays replace the whole branch).
func update_command(scene_path: String, event_ref: String, page_index: int, command_index: int, params: Dictionary) -> Dictionary:
	return _edit_scene_event(scene_path, event_ref, func(_scene: Node, event: Node) -> Dictionary:
		var check := _index_ok(page_index, event.pages.size(), "page_index")
		if check != "":
			return _err(check)
		var commands: Array = event.pages[page_index].commands
		check = _index_ok(command_index, commands.size(), "command_index")
		if check != "":
			return _err(check)
		var applied := _apply_resource_params(commands[command_index], params)
		if not applied.get("ok", false):
			return applied
		return {"ok": true, "command": describe_command(commands[command_index])})


func remove_command(scene_path: String, event_ref: String, page_index: int, command_index: int) -> Dictionary:
	return _edit_scene_event(scene_path, event_ref, func(_scene: Node, event: Node) -> Dictionary:
		var check := _index_ok(page_index, event.pages.size(), "page_index")
		if check != "":
			return _err(check)
		var commands: Array = event.pages[page_index].commands
		check = _index_ok(command_index, commands.size(), "command_index")
		if check != "":
			return _err(check)
		commands.remove_at(command_index)
		return {"ok": true, "command_count": commands.size()})


func move_command(scene_path: String, event_ref: String, page_index: int, from_index: int, to_index: int) -> Dictionary:
	return _edit_scene_event(scene_path, event_ref, func(_scene: Node, event: Node) -> Dictionary:
		var check := _index_ok(page_index, event.pages.size(), "page_index")
		if check != "":
			return _err(check)
		var commands: Array = event.pages[page_index].commands
		check = _index_ok(from_index, commands.size(), "from_index")
		if check != "":
			return _err(check)
		var cmd: MECommand = commands[from_index]
		commands.remove_at(from_index)
		commands.insert(clampi(to_index, 0, commands.size()), cmd)
		return {"ok": true, "summaries": _command_summaries(commands)})


## Inserts a condition built from a spec. position -1 appends.
func add_condition(scene_path: String, event_ref: String, page_index: int, spec: Dictionary, position: int = -1) -> Dictionary:
	return _edit_scene_event(scene_path, event_ref, func(_scene: Node, event: Node) -> Dictionary:
		var check := _index_ok(page_index, event.pages.size(), "page_index")
		if check != "":
			return _err(check)
		var built := _build_condition(spec)
		if not built.get("ok", false):
			return built
		var conditions: Array = event.pages[page_index].conditions
		var at := conditions.size() if position < 0 else clampi(position, 0, conditions.size())
		conditions.insert(at, built["condition"])
		return {"ok": true, "index": at, "summary": built["condition"].summary()})


func remove_condition(scene_path: String, event_ref: String, page_index: int, condition_index: int) -> Dictionary:
	return _edit_scene_event(scene_path, event_ref, func(_scene: Node, event: Node) -> Dictionary:
		var check := _index_ok(page_index, event.pages.size(), "page_index")
		if check != "":
			return _err(check)
		var conditions: Array = event.pages[page_index].conditions
		check = _index_ok(condition_index, conditions.size(), "condition_index")
		if check != "":
			return _err(check)
		conditions.remove_at(condition_index)
		return {"ok": true, "condition_count": conditions.size()})


# === COMMON EVENTS =========================================================

func list_common_events() -> Dictionary:
	var common := _load_common_events()
	if common == null:
		return {"ok": true, "events": [], "exists": false, "note": "no common events file yet — create one with create_common_event"}
	var out := []
	for page in common.events:
		out.append({
			"name": page.page_name,
			"trigger": page.trigger_name(),
			"command_count": page.commands.size(),
		})
	return {"ok": true, "events": out, "exists": true}


## One common event in full detail (commands with parameters).
func get_common_event(name: String) -> Dictionary:
	var page := _find_common_page(name)
	if page == null:
		return _err("common event '%s' not found — see list_common_events" % name)
	return {"ok": true, "event": describe_page(page)}


func create_common_event(name: String, commands: Array = [], trigger: String = "Action Button") -> Dictionary:
	if name == "":
		return _err("name must not be empty")
	var common := _load_or_create_common_events()
	if common.find_page(name) != null:
		return _err("a common event named '%s' already exists" % name)
	var page := MEEventPage.new()
	page.page_name = name
	page.trigger = _trigger_from_name(trigger)
	for spec in commands:
		var built := _build_command(spec)
		if not built.get("ok", false):
			return built
		page.commands.append(built["command"])
	common.events.append(page)
	var save := _save_common_events(common)
	if not save["ok"]:
		return save
	return {"ok": true, "name": name, "command_count": page.commands.size()}


func delete_common_event(name: String) -> Dictionary:
	var common := _load_or_create_common_events()
	var page := common.find_page(name)
	if page == null:
		return _err("common event '%s' not found" % name)
	common.events.erase(page)
	var save := _save_common_events(common)
	if not save["ok"]:
		return save
	return {"ok": true}


func rename_common_event(old_name: String, new_name: String) -> Dictionary:
	if new_name == "":
		return _err("new_name must not be empty")
	var common := _load_or_create_common_events()
	var page := common.find_page(old_name)
	if page == null:
		return _err("common event '%s' not found" % old_name)
	if common.find_page(new_name) != null:
		return _err("a common event named '%s' already exists" % new_name)
	page.page_name = new_name
	var save := _save_common_events(common)
	if not save["ok"]:
		return save
	return {"ok": true, "old_name": old_name, "new_name": new_name}


func add_common_command(name: String, spec: Dictionary, position: int = -1) -> Dictionary:
	var common := _load_or_create_common_events()
	var page := common.find_page(name)
	if page == null:
		return _err("common event '%s' not found" % name)
	var built := _build_command(spec)
	if not built.get("ok", false):
		return built
	var at := page.commands.size() if position < 0 else clampi(position, 0, page.commands.size())
	page.commands.insert(at, built["command"])
	var save := _save_common_events(common)
	if not save["ok"]:
		return save
	return {"ok": true, "index": at, "command": describe_command(built["command"])}


func update_common_command(name: String, command_index: int, params: Dictionary) -> Dictionary:
	var common := _load_or_create_common_events()
	var page := common.find_page(name)
	if page == null:
		return _err("common event '%s' not found" % name)
	var check := _index_ok(command_index, page.commands.size(), "command_index")
	if check != "":
		return _err(check)
	var applied := _apply_resource_params(page.commands[command_index], params)
	if not applied.get("ok", false):
		return applied
	var save := _save_common_events(common)
	if not save["ok"]:
		return save
	return {"ok": true, "command": describe_command(page.commands[command_index])}


func remove_common_command(name: String, command_index: int) -> Dictionary:
	var common := _load_or_create_common_events()
	var page := common.find_page(name)
	if page == null:
		return _err("common event '%s' not found" % name)
	var check := _index_ok(command_index, page.commands.size(), "command_index")
	if check != "":
		return _err(check)
	page.commands.remove_at(command_index)
	var save := _save_common_events(common)
	if not save["ok"]:
		return save
	return {"ok": true, "command_count": page.commands.size()}


func move_common_command(name: String, from_index: int, to_index: int) -> Dictionary:
	var common := _load_or_create_common_events()
	var page := common.find_page(name)
	if page == null:
		return _err("common event '%s' not found" % name)
	var check := _index_ok(from_index, page.commands.size(), "from_index")
	if check != "":
		return _err(check)
	var cmd: MECommand = page.commands[from_index]
	page.commands.remove_at(from_index)
	page.commands.insert(clampi(to_index, 0, page.commands.size()), cmd)
	var save := _save_common_events(common)
	if not save["ok"]:
		return save
	return {"ok": true, "summaries": _command_summaries(page.commands)}


# === SWITCHES & VARIABLES ==================================================

func list_globals() -> Dictionary:
	var globals_path: String = ProjectSettings.get_setting("maker_events/globals_path", "res://maker_events_globals.tres")
	var globals: MEGlobals = load(globals_path) if ResourceLoader.exists(globals_path) else null
	var values_switches := {}
	var values_vars := {}
	var rt := get_runtime()
	if rt != null:
		for name_key in rt.switches:
			values_switches[name_key] = rt.get_switch(name_key)
		for name_key in rt.variables:
			values_vars[name_key] = rt.get_variable(name_key)
	return {
		"ok": true,
		"path": globals_path,
		"switches": globals.switches if globals != null else [],
		"variables": globals.variables if globals != null else [],
		"runtime_switch_values": values_switches,
		"runtime_variable_values": values_vars,
		"exists": globals != null,
	}


## Registers a name in the database (idempotent, creates the .tres when
## missing) and optionally sets its live value.
func upsert_global(kind: String, name: String, value: Variant = null) -> Dictionary:
	if name == "":
		return _err("name must not be empty")
	if not ["switch", "variable"].has(kind):
		return _err("kind must be 'switch' or 'variable'")
	if kind == "switch" and value != null and not value is bool:
		return _err("switch values must be booleans")
	var globals := _load_or_create_globals()
	if kind == "switch":
		globals.ensure_switch(name)
	else:
		globals.ensure_variable(name)
	_save_resource(globals)
	var rt := get_runtime()
	if rt != null and value != null:
		if kind == "switch":
			rt.set_switch(name, value)
		else:
			rt.set_variable(name, value)
	return {"ok": true, "kind": kind, "name": name, "value": value}


func delete_global(kind: String, name: String) -> Dictionary:
	if not ["switch", "variable"].has(kind):
		return _err("kind must be 'switch' or 'variable'")
	var globals := _load_or_create_globals()
	if kind == "switch":
		globals.remove_switch(name)
	else:
		globals.remove_variable(name)
	_save_resource(globals)
	return {"ok": true}


# === RUNTIME STATE =========================================================

## Full live state of the MakerEvents autoload (switches, variables, self
## switches, run counters) — needs a session with the autoload (game run,
## editor, or a scene-based headless test).
func get_state() -> Dictionary:
	var rt := get_runtime()
	if rt == null:
		return _err("no MakerEvents runtime in this session — state calls need the autoload (run a scene, or pass the runtime to MEAgentAPI.new())")
	return {"ok": true, "state": rt.save_data(), "busy": rt.is_busy()}


func set_switch(switch_name: String, value: bool) -> Dictionary:
	var rt := get_runtime()
	if rt == null:
		return _err("no MakerEvents runtime in this session")
	rt.set_switch(switch_name, value)
	return {"ok": true, "name": switch_name, "value": rt.get_switch(switch_name)}


func get_switch(switch_name: String) -> Dictionary:
	var rt := get_runtime()
	if rt == null:
		return _err("no MakerEvents runtime in this session")
	return {"ok": true, "name": switch_name, "value": rt.get_switch(switch_name)}


func set_variable(variable_name: String, value: Variant) -> Dictionary:
	var rt := get_runtime()
	if rt == null:
		return _err("no MakerEvents runtime in this session")
	rt.set_variable(variable_name, value)
	return {"ok": true, "name": variable_name, "value": rt.get_variable(variable_name)}


func get_variable(variable_name: String) -> Dictionary:
	var rt := get_runtime()
	if rt == null:
		return _err("no MakerEvents runtime in this session")
	return {"ok": true, "name": variable_name, "value": rt.get_variable(variable_name)}


func reset_state() -> Dictionary:
	var rt := get_runtime()
	if rt == null:
		return _err("no MakerEvents runtime in this session")
	rt.reset()
	return {"ok": true}


## Starts an event of the current scene (by event_id or node name) like an
## Action Button press. Poll `get_state().busy` until it finishes.
func start_event(event_ref: String) -> Dictionary:
	var rt := get_runtime()
	if rt == null:
		return _err("no MakerEvents runtime in this session")
	var tree := rt.get_tree()
	if tree == null or tree.current_scene == null:
		return _err("no current scene running")
	var event := _find_event_node(tree.current_scene, event_ref)
	if event == null:
		return _err("event '%s' not found in the current scene" % event_ref)
	event.call("start")
	return {"ok": true, "event": str(event.name), "busy": rt.is_busy()}


# === TIMELINES / DIALOGUE FILES ============================================

func list_timelines() -> Dictionary:
	var files := []
	for path in _scan_dir(DIALOGUE_DIR_HINT, "dtl"):
		files.append({
			"path": path,
			"identifier": path.get_file().trim_suffix(".dtl"),
		})
	return {"ok": true, "timelines": files}


func read_timeline(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return _err("file not found: %s" % path)
	return {"ok": true, "path": path, "text": FileAccess.get_file_as_string(path)}


## Writes a dialogue file: .dtl (Dialogic 2), .txt (built-in text box) or
## .dialogue (Dialogue Manager). res:// only; directories are created.
func write_timeline(path: String, text: String) -> Dictionary:
	if path == "" or not path.begins_with("res://"):
		return _err("path must start with res://")
	if not path.ends_with(".dtl") and not path.ends_with(".txt") and not path.ends_with(".dialogue"):
		return _err("path must end with .dtl (Dialogic), .txt (built-in) or .dialogue (Dialogue Manager)")
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return _err("cannot open file for writing: %s" % path)
	file.store_string(text)
	file.close()
	return {"ok": true, "path": path, "bytes": text.length()}


# === VALIDATION ============================================================

## Structural lint of a scene's events (null pages/commands, empty ids,
## automatic pages without an escape switch, …).
func validate_scene(path: String) -> Dictionary:
	var scene := (load(path) as PackedScene).instantiate() if ResourceLoader.exists(path) else null
	if scene == null:
		return _err("scene not found: %s" % path)
	var issues: Array = []
	var event_count := 0
	for node in _iter_tree(scene):
		if not (node is MEEvent or _script_path_of(node) == EVENT_SCRIPT_PATH):
			continue
		event_count += 1
		if str(node.get("event_id")) == "":
			issues.append("%s: empty event_id (self switches reset if the node is renamed)" % node.name)
		var pages: Array = node.get("pages")
		if pages.is_empty():
			issues.append("%s: no pages" % node.name)
		var has_automatic := false
		for i in pages.size():
			var page: MEEventPage = pages[i]
			if page == null:
				issues.append("%s page %d: null page" % [node.name, i])
				continue
			if page.is_automatic() and page.on_finish_self_switch == "None":
				has_automatic = true
			for cmd in page.commands:
				if cmd == null:
					issues.append("%s page %d: null command" % [node.name, i])
			for condition in page.conditions:
				if condition == null:
					issues.append("%s page %d: null condition" % [node.name, i])
		if has_automatic:
			issues.append("%s: automatic page without On Finish self switch may loop forever" % node.name)
	scene.free()
	return {"ok": true, "scene": path, "events": event_count, "issues": issues, "issue_count": issues.size()}


# === INTERNAL ==============================================================

func _err(message: String) -> Dictionary:
	return {"ok": false, "error": message}


func _index_ok(index: int, size: int, what: String) -> String:
	if index < 0 or index >= size:
		return "%s %d out of range (size %d)" % [what, index, size]
	return ""


# --- spec building ----------------------------------------------------------

## Builds one MECommand from a spec; recurses into "then"/"else" branches.
func _build_command(spec: Variant) -> Dictionary:
	if not spec is Dictionary:
		return _err("command spec must be a Dictionary {class, parameters}, got %s" % type_string(typeof(spec)))
	var class_name_key := str(spec.get("class", ""))
	if not _command_scripts.has(class_name_key):
		return _err("unknown command class '%s' — see list_commands" % class_name_key)
	var cmd: MECommand = _command_scripts[class_name_key].new()
	var applied := _apply_resource_params(cmd, spec.get("parameters", {}))
	if not applied.get("ok", false):
		return applied
	if cmd is MEIfCommand and cmd.condition == null:
		return _err("MEIfCommand needs a 'condition' condition-spec in parameters")
	return {"ok": true, "command": cmd}


func _build_condition(spec: Variant) -> Dictionary:
	if not spec is Dictionary:
		return _err("condition spec must be a Dictionary {class, parameters}, got %s" % type_string(typeof(spec)))
	var class_name_key := str(spec.get("class", ""))
	if not _condition_scripts.has(class_name_key):
		return _err("unknown condition class '%s' — see list_conditions" % class_name_key)
	var condition: MECondition = _condition_scripts[class_name_key].new()
	var applied := _apply_resource_params(condition, spec.get("parameters", {}))
	if not applied.get("ok", false):
		return applied
	return {"ok": true, "condition": condition}


## Sets parameters on a resource instance from JSON-shaped values.
## "then"/"then_commands" and "else"/"else_commands" replace whole branches
## with arrays of command specs (MEIfCommand only).
func _apply_resource_params(res: Resource, params: Dictionary) -> Dictionary:
	var meta := {}
	for prop in res.get_property_list():
		meta[prop["name"]] = prop
	var working: Dictionary = params.duplicate()
	var script_name: String = str(res.get_script().get_global_name())
	for key in ["then", "then_commands", "else", "else_commands"]:
		if not working.has(key):
			continue
		var canonical := "then_commands" if key.begins_with("then") else "else_commands"
		var branch_value: Variant = working[key]
		working.erase(key)
		if not meta.has(canonical):
			return _err("%s has no parameter '%s'" % [script_name, canonical])
		if not branch_value is Array:
			return _err("'%s' expects an array of command specs" % canonical)
		var branch: Array = res.get(canonical)
		if branch == null:
			return _err("'%s' is not an Array on %s" % [canonical, script_name])
		branch.clear()
		for sub in branch_value:
			var built := _build_command(sub)
			if not built.get("ok", false):
				return built
			branch.append(built["command"])
	for pname in working:
		if not meta.has(pname):
			return _err("%s has no parameter '%s' — see list_commands" % [script_name, pname])
		var coerced := _coerce_param(res, meta[pname], working[pname])
		if not coerced.get("ok", false):
			return _err(str(coerced.get("error")))
		res.set(pname, coerced["value"])
	return {"ok": true}


## Converts a JSON-shaped value to the property's type (by its default
## value). Accepts dicts for Vector2/Color, strings for resources & paths,
## enum names for hinted ints, and condition specs for MECondition slots.
func _coerce_param(res: Resource, meta: Dictionary, value: Variant) -> Dictionary:
	var pname: String = meta["name"]
	var current: Variant = res.get(pname)
	var ptype := typeof(current)
	if ptype == TYPE_NIL:
		# Object-typed slot (MECondition, AudioStream, …) or untyped.
		if value == null:
			return {"ok": true, "value": null}
		if value is Dictionary and value.has("class"):
			var built := _build_condition(value)
			if built.get("ok", false):
				return {"ok": true, "value": built["condition"]}
			return _err("parameter '%s' expects a condition spec: %s" % [pname, str(built.get("error"))])
		if value is String and ResourceLoader.exists(str(value)):
			return {"ok": true, "value": load(str(value))}
		return {"ok": true, "value": value}
	match ptype:
		TYPE_BOOL:
			if value is bool:
				return {"ok": true, "value": value}
			if value is int or value is float:
				return {"ok": true, "value": value != 0}
			if value is String:
				return {"ok": true, "value": value.to_lower() in ["true", "1", "yes", "on"]}
			return _err("parameter '%s' expects a bool" % pname)
		TYPE_INT:
			if value is int:
				return {"ok": true, "value": value}
			if value is float:
				return {"ok": true, "value": int(value)}
			if value is bool:
				return {"ok": true, "value": int(value)}
			if value is String:
				if str(value).is_valid_int():
					return {"ok": true, "value": int(value)}
				var hint := str(meta.get("hint_string", ""))
				if hint != "":
					var items := hint.split(",")
					for i in items.size():
						if items[i].strip_edges() == str(value):
							return {"ok": true, "value": i}
				return _err("parameter '%s' expects an int or one of: %s" % [pname, hint])
			return _err("parameter '%s' expects an int" % pname)
		TYPE_FLOAT:
			if value is int or value is float:
				return {"ok": true, "value": float(value)}
			if value is String and str(value).is_valid_float():
				return {"ok": true, "value": float(value)}
			return _err("parameter '%s' expects a number" % pname)
		TYPE_STRING:
			return {"ok": true, "value": str(value)}
		TYPE_NODE_PATH:
			return {"ok": true, "value": NodePath(str(value))}
		TYPE_VECTOR2, TYPE_VECTOR2I:
			if value is Vector2 or value is Vector2i:
				return {"ok": true, "value": value}
			if value is Dictionary:
				return {"ok": true, "value": Vector2(float(value.get("x", 0.0)), float(value.get("y", 0.0)))}
			if value is Array and (value as Array).size() == 2:
				return {"ok": true, "value": Vector2(float(value[0]), float(value[1]))}
			return _err("parameter '%s' expects {x, y} or [x, y]" % pname)
		TYPE_COLOR:
			if value is Color:
				return {"ok": true, "value": value}
			if value is String:
				return {"ok": true, "value": Color(str(value))}
			if value is Dictionary:
				return {"ok": true, "value": Color(float(value.get("r", 0.0)), float(value.get("g", 0.0)), float(value.get("b", 0.0)), float(value.get("a", 1.0)))}
			if value is Array and (value as Array).size() >= 3:
				return {"ok": true, "value": Color(float(value[0]), float(value[1]), float(value[2]), float(value[3]) if (value as Array).size() > 3 else 1.0)}
			return _err("parameter '%s' expects \"#rrggbb\", {r,g,b,a} or [r,g,b,a]" % pname)
		TYPE_ARRAY:
			if value is Array:
				return {"ok": true, "value": value}
			return _err("parameter '%s' expects an array" % pname)
		TYPE_OBJECT:
			if value is String and ResourceLoader.exists(str(value)):
				return {"ok": true, "value": load(str(value))}
			if value is Dictionary and value.has("class"):
				var built := _build_condition(value)
				if built.get("ok", false):
					return {"ok": true, "value": built["condition"]}
			return _err("parameter '%s' expects a resource path or a condition spec" % pname)
		_:
			if typeof(value) == ptype:
				return {"ok": true, "value": value}
			return _err("parameter '%s' expects %s" % [pname, type_string(ptype)])


func _apply_page_props(page: MEEventPage, props: Dictionary) -> Dictionary:
	if props.has("page_name"):
		page.page_name = str(props["page_name"])
	if props.has("trigger"):
		var trigger: Variant = props["trigger"]
		if trigger is int:
			page.trigger = trigger
		else:
			page.trigger = _trigger_from_name(str(trigger))
	if props.has("through"):
		page.through = bool(props["through"])
	if props.has("on_finish_self_switch"):
		var letter := str(props["on_finish_self_switch"])
		if not ["None", "A", "B", "C", "D"].has(letter):
			return _err("on_finish_self_switch must be None/A/B/C/D")
		page.on_finish_self_switch = letter
	if props.has("on_finish_switch"):
		page.on_finish_switch = str(props["on_finish_switch"])
	if props.has("on_finish_switch_mode"):
		var mode := str(props["on_finish_switch_mode"])
		if not ["ON", "OFF", "Toggle"].has(mode):
			return _err("on_finish_switch_mode must be ON/OFF/Toggle")
		page.on_finish_switch_mode = mode
	return {"ok": true}


# --- scene file editing ------------------------------------------------------

## True when a scene file already contains an event with this event_id.
func _event_exists(scene_path: String, event_ref: String) -> bool:
	var packed: PackedScene = load(scene_path) if ResourceLoader.exists(scene_path) else null
	if packed == null:
		return false
	var scene := packed.instantiate()
	var exists := _find_event_node(scene, event_ref) != null  # evaluate BEFORE free()
	scene.free()
	return exists


## Read-only visit: loads the scene, passes the found event to the visitor
## and frees the instance (no save).
func _read_scene_event(scene_path: String, event_ref: String, visitor: Callable) -> Dictionary:
	var packed: PackedScene = load(scene_path) if ResourceLoader.exists(scene_path) else null
	if packed == null:
		return _err("scene not found or not a PackedScene: %s" % scene_path)
	var scene := packed.instantiate()
	var event := _find_event_node(scene, event_ref)
	if event == null:
		scene.free()
		return _err("event '%s' not found in %s (node name or event_id — see get_scene)" % [event_ref, scene_path])
	var result: Dictionary = visitor.call(scene, event)
	scene.free()
	if result.get("ok", false):
		result["scene"] = scene_path
	return result


## Edit visit: like _read_scene_event, plus packing the scene back to disk
## when the mutator succeeds.
func _edit_scene_event(scene_path: String, event_ref: String, mutator: Callable) -> Dictionary:
	var packed: PackedScene = load(scene_path) if ResourceLoader.exists(scene_path) else null
	if packed == null:
		return _err("scene not found or not a PackedScene: %s" % scene_path)
	var scene := packed.instantiate()
	var event := _find_event_node(scene, event_ref)
	if event == null:
		scene.free()
		return _err("event '%s' not found in %s (node name or event_id — see get_scene)" % [event_ref, scene_path])
	var result: Dictionary = mutator.call(scene, event)
	if not result.get("ok", false):
		scene.free()
		return result
	var save := _save_scene_file(scene, scene_path)
	scene.free()
	if not save["ok"]:
		return save
	result["scene"] = scene_path
	return result


func _find_event_node(root: Node, event_ref: String) -> Node:
	for node in _iter_tree(root):
		if not (node is MEEvent or _script_path_of(node) == EVENT_SCRIPT_PATH):
			continue
		if str(node.get("event_id")) == event_ref or str(node.name) == event_ref:
			return node
	return null


func _save_scene_file(scene: Node, scene_path: String) -> Dictionary:
	var pack := PackedScene.new()
	var err := pack.pack(scene)
	if err != OK:
		return _err("could not pack scene (%s)" % error_string(err))
	err = ResourceSaver.save(pack, scene_path)
	if err != OK:
		return _err("could not save scene %s (%s)" % [scene_path, error_string(err)])
	return {"ok": true}


# --- databases ---------------------------------------------------------------

func _load_or_create_globals() -> MEGlobals:
	var path: String = ProjectSettings.get_setting("maker_events/globals_path", "res://maker_events_globals.tres")
	if ResourceLoader.exists(path):
		return load(path)
	var globals := MEGlobals.new()
	globals.resource_path = path
	return globals


func _load_or_create_common_events() -> MECommonEvents:
	var path: String = ProjectSettings.get_setting("maker_events/common_events_path", "res://maker_events_common_events.tres")
	if ResourceLoader.exists(path):
		return load(path)
	var common := MECommonEvents.new()
	common.resource_path = path
	return common


func _load_common_events() -> MECommonEvents:
	return _load_or_create_common_events() if ResourceLoader.exists(
			str(ProjectSettings.get_setting("maker_events/common_events_path", "res://maker_events_common_events.tres"))) else null


func _find_common_page(name: String) -> MEEventPage:
	var common := _load_common_events()
	if common == null:
		return null
	var page := common.find_page(name)
	return page


func _save_common_events(common: MECommonEvents) -> Dictionary:
	var path: String = common.resource_path if common.resource_path != "" else str(ProjectSettings.get_setting("maker_events/common_events_path", "res://maker_events_common_events.tres"))
	common.resource_path = path
	var err := ResourceSaver.save(common, path)
	if err != OK:
		return _err("could not save %s (%s)" % [path, error_string(err)])
	return {"ok": true}


func _save_resource(res: Resource) -> void:
	var err := ResourceSaver.save(res)
	if err != OK:
		push_warning("MakerEvents API: could not save %s (%s)" % [res.resource_path, error_string(err)])


# --- description helpers ------------------------------------------------------

func _param_schema(instance: Resource) -> Array:
	var params := []
	for prop in instance.get_property_list():
		var pname: String = prop["name"]
		if pname == "script" or pname.begins_with("resource_") or pname == "note":
			continue
		if not (prop["usage"] & PROPERTY_USAGE_EDITOR and prop["usage"] & PROPERTY_USAGE_STORAGE):
			continue
		var entry := {
			"name": pname,
			"type": type_string(prop["type"]),
			"default": _plain(instance.get(pname)),
		}
		if str(prop["hint_string"]) != "":
			entry["hint"] = prop["hint_string"]
		params.append(entry)
	return params


func _plain_params(res: Resource) -> Dictionary:
	var params := {}
	for prop in res.get_property_list():
		var pname: String = prop["name"]
		if pname == "script" or pname.begins_with("resource_") or pname == "note":
			continue
		if not (prop["usage"] & PROPERTY_USAGE_EDITOR and prop["usage"] & PROPERTY_USAGE_STORAGE):
			continue
		params[pname] = _plain(res.get(pname))
	return params


func _describe_commands(commands: Array) -> Array:
	var out := []
	for cmd in commands:
		out.append(describe_command(cmd))
	return out


func _command_summaries(commands: Array) -> Array:
	var out := []
	for cmd in commands:
		out.append(cmd.summary() if cmd != null else "(null)")
	return out


func _scan_command_classes() -> void:
	for entry in ProjectSettings.get_global_class_list():
		var path: String = entry["path"]
		if not path.begins_with("res://addons/maker_events/"):
			continue
		var base: String = entry["base"]
		if base == "MECommand":
			_command_scripts[entry["class"]] = load(path)
		elif base == "MECondition":
			_condition_scripts[entry["class"]] = load(path)


func _trigger_from_name(trigger_name: String) -> int:
	var names := {
		"Action Button": MEEventPage.Trigger.ACTION_BUTTON,
		"Player Touch": MEEventPage.Trigger.PLAYER_TOUCH,
		"Autorun": MEEventPage.Trigger.AUTORUN,
		"Parallel Process": MEEventPage.Trigger.PARALLEL_PROCESS,
		"None": MEEventPage.Trigger.NONE,
	}
	return names.get(trigger_name, MEEventPage.Trigger.ACTION_BUTTON)


func _scan_dir(dir_path: String, extension: String) -> PackedStringArray:
	var out := PackedStringArray()
	_scan_dir_recursive(dir_path, extension, out)
	return out


func _scan_dir_recursive(dir_path: String, extension: String, out: PackedStringArray) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if entry.begins_with("."):
			entry = dir.get_next()
			continue
		var full := dir_path.path_join(entry)
		if dir.current_is_dir():
			_scan_dir_recursive(full, extension, out)
		elif entry.ends_with("." + extension):
			out.append(full)
		entry = dir.get_next()


func _iter_tree(root: Node) -> Array:
	var out := [root]
	for child in root.get_children():
		out.append_array(_iter_tree(child))
	return out


func _script_path_of(node: Node) -> String:
	var script := node.get_script()
	if script is GDScript:
		return script.resource_path
	return ""


func _describe_scene(path: String) -> Dictionary:
	var packed: PackedScene = load(path) if ResourceLoader.exists(path) else null
	if packed == null:
		return {}
	var scene := packed.instantiate()
	var events := []
	for node in _iter_tree(scene):
		if node is MEEvent or _script_path_of(node) == EVENT_SCRIPT_PATH:
			events.append({
				"node": str(node.name),
				"event_id": str(node.get("event_id")),
				"pages": node.get("pages").size(),
			})
	scene.free()
	if events.is_empty():
		return {}
	return {"path": path, "events": events}


func _plain(value: Variant) -> Variant:
	match typeof(value):
		TYPE_VECTOR2, TYPE_VECTOR2I:
			return {"x": value.x, "y": value.y}
		TYPE_COLOR:
			return {"r": value.r, "g": value.g, "b": value.b, "a": value.a}
		TYPE_NODE_PATH:
			return str(value)
		TYPE_OBJECT:
			if value == null:
				return null
			if value is Resource:
				return value.resource_path
			return str(value)
		_:
			return value
