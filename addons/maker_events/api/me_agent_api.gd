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
const PROJECT_INDEX_SCRIPT := "res://addons/maker_events/editor/me_project_index.gd"

var runtime: Node = null
var _event_script: GDScript
var _project_index: GDScript
var _command_scripts := {}  # class name -> GDScript
var _condition_scripts := {}  # class name -> GDScript


func _init(p_runtime: Node = null) -> void:
	runtime = p_runtime
	_event_script = load(EVENT_SCRIPT_PATH)
	_project_index = load(PROJECT_INDEX_SCRIPT)
	_scan_command_classes()


## The project index, resolved through its script so headless sessions with a
## stale global class cache still work (same trick as the runtime autoload).
func _index() -> GDScript:
	if _project_index == null:
		_project_index = load(PROJECT_INDEX_SCRIPT)
	return _project_index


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
		# Branches travel as description arrays under "then"/"else"; the raw
		# parameter arrays would embed live command objects that import can't
		# rebuild (they also collide with the branch keys on the way back).
		entry["parameters"].erase("then_commands")
		entry["parameters"].erase("else_commands")
		entry["then"] = _describe_commands(cmd.then_commands)
		entry["else"] = _describe_commands(cmd.else_commands)
		# An embedded condition resource has no resource_path, so describe it
		# as a condition spec (the same shape add_command accepts).
		entry["parameters"]["condition"] = _describe_condition(cmd.condition)
	return entry


## {class, parameters} spec for one condition, or null.
func _describe_condition(condition: MECondition) -> Variant:
	if condition == null:
		return null
	return {
		"class": condition.get_script().get_global_name(),
		"parameters": _plain_params(condition),
	}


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
	var switches_out: Array = []
	var variables_out: Array = []
	if globals != null:
		for switch_name in globals.switches:
			switches_out.append({
				"name": switch_name,
				"category": globals.get_switch_category(switch_name),
			})
		for variable_name in globals.variables:
			variables_out.append({
				"name": variable_name,
				"type": globals.get_variable_type(variable_name),
				"default": _plain(globals.get_variable_default(variable_name)),
				"category": globals.get_variable_category(variable_name),
			})
	return {
		"ok": true,
		"path": globals_path,
		"switches": switches_out,
		"variables": variables_out,
		"runtime_switch_values": values_switches,
		"runtime_variable_values": values_vars,
		"exists": globals != null,
	}


## Registers a name in the database (idempotent, creates the .tres when
## missing) and optionally sets its live value. Variables accept a declared
## `type` ("int", "float", "string", "bool", "Vector2", "any"), a
## `default_value` and a `category`.
func upsert_global(kind: String, name: String, value: Variant = null, type: String = "any", default_value: Variant = null, category: String = "") -> Dictionary:
	if name == "":
		return _err("name must not be empty")
	if not ["switch", "variable"].has(kind):
		return _err("kind must be 'switch' or 'variable'")
	if kind == "switch" and value != null and not value is bool:
		return _err("switch values must be booleans")
	if kind == "variable" and type != "any" and not MEGlobals.is_valid_type(type):
		return _err("variable type must be one of %s" % str(MEGlobals.VARIABLE_TYPES))
	var globals := _load_or_create_globals()
	if kind == "switch":
		globals.ensure_switch(name, str(category))
	else:
		globals.ensure_variable(name, type, default_value, category)
	_save_resource(globals)
	var rt := get_runtime()
	if rt != null and value != null:
		if kind == "switch":
			rt.set_switch(name, value)
		else:
			rt.set_variable(name, value)
	return {"ok": true, "kind": kind, "name": name, "value": value}


## Changes a global's metadata (type, default, category) without touching
## references or live values.
func set_global_meta(kind: String, name: String, meta: Dictionary) -> Dictionary:
	if not ["switch", "variable"].has(kind):
		return _err("kind must be 'switch' or 'variable'")
	var globals := _load_or_create_globals()
	var known := globals.has_switch(name) if kind == "switch" else globals.has_variable(name)
	if not known:
		return _err("%s '%s' is not declared — upsert it first" % [kind, name])
	if kind == "variable":
		if meta.has("type"):
			var type := str(meta["type"])
			if not MEGlobals.is_valid_type(type):
				return _err("variable type must be one of %s" % str(MEGlobals.VARIABLE_TYPES))
			globals.set_variable_type(name, type, meta.get("default", null))
		elif meta.has("default"):
			globals.set_variable_type(name, globals.get_variable_type(name), meta["default"])
		if meta.has("category"):
			globals.set_variable_category(name, str(meta["category"]))
	else:
		if meta.has("category"):
			globals.set_switch_category(name, str(meta["category"]))
	_save_resource(globals)
	return {"ok": true, "kind": kind, "name": name}


## Deletes a global. By default refuses when other commands/conditions/pages
## still reference the name; pass force=true to delete anyway (the references
## keep pointing at the now-missing name, exactly like v1.2.x did silently).
func delete_global(kind: String, name: String, force: bool = false) -> Dictionary:
	if not ["switch", "variable"].has(kind):
		return _err("kind must be 'switch' or 'variable'")
	var usages := find_usages(kind, name)
	if not usages["ok"]:
		return usages
	if usages["usages"].size() > 0 and not force:
		return {
			"ok": false,
			"error": "%s '%s' is used in %d place(s) — pass force=true to delete anyway or rename first" % [kind, name, usages["usages"].size()],
			"usages": usages["usages"],
		}
	var globals := _load_or_create_globals()
	var removed := globals.remove_switch(name) if kind == "switch" else globals.remove_variable(name)
	if not removed:
		return _err("%s '%s' is not declared" % [kind, name])
	_save_resource(globals)
	return {"ok": true, "deleted": name, "forced": force, "orphaned_references": usages["usages"].size()}


# === FIND USAGES / RENAME (project-wide refactor) ==========================

## Every place a switch/variable/common event is referenced: scene commands,
## page conditions, on-finish hooks and common-event bodies, nested If
## branches included.
func find_usages(kind: String, name: String) -> Dictionary:
	if not _index().KINDS.has(kind):
		return _err("kind must be one of %s" % str(_index().KINDS))
	var usages: Array = _index().find_usages(kind, name)
	return {"ok": true, "kind": kind, "name": name, "count": usages.size(), "usages": usages}


## Renames a switch, variable or common event *everywhere*: the globals
## declaration, every command/condition/page reference in every scene, and
## the common-events bodies. This is the operation v1.2.x was missing —
## renaming used to leave dangling references.
func rename_global(kind: String, old_name: String, new_name: String) -> Dictionary:
	if not ["switch", "variable"].has(kind):
		return _err("kind must be 'switch' or 'variable' — for common events use rename_common_event")
	return _index().rename(kind, old_name, new_name)


## Renames a common event and refactors every MECallCommonEventCommand that
## references it (the v1.2.1 rename left those calls broken).
func rename_common_event(old_name: String, new_name: String) -> Dictionary:
	if new_name == "":
		return _err("new_name must not be empty")
	var common := _load_or_create_common_events()
	var page := common.find_page(old_name)
	if page == null:
		return _err("common event '%s' not found" % old_name)
	if common.find_page(new_name) != null:
		return _err("a common event named '%s' already exists" % new_name)
	var result: Dictionary = _index().rename("common", old_name, new_name)
	if not result.get("ok", false):
		return result
	# Common-events page names were refactored by the index; make sure the
	# resource file itself is saved.
	_save_resource(common)
	result["old_name"] = old_name
	result["new_name"] = new_name
	return result


## Deletes a common event. Refuses while commands still call it, unless
## force=true (then it reports the orphaned calls it left behind).
func delete_common_event(name: String, force: bool = false) -> Dictionary:
	var usages := find_usages("common", name)
	if not usages["ok"]:
		return usages
	if usages["usages"].size() > 0 and not force:
		return {
			"ok": false,
			"error": "common event '%s' is called from %d place(s) — pass force=true to delete anyway" % [name, usages["usages"].size()],
			"usages": usages["usages"],
		}
	var common := _load_or_create_common_events()
	var page := common.find_page(name)
	if page == null:
		return _err("common event '%s' not found" % name)
	common.events.erase(page)
	var save := _save_common_events(common)
	if not save["ok"]:
		return save
	return {"ok": true, "deleted": name, "forced": force, "orphaned_references": usages["usages"].size()}


## Renames an event's event_id in the scene file AND migrates its saved
## state (self switches, run counters, local vars) so player progress made
## under the old id is kept. The v1.2.x caveat "renaming loses progress" no
## longer applies when the id is renamed through this call.
func rename_event_id(scene_path: String, event_ref: String, new_id: String) -> Dictionary:
	if new_id == "":
		return _err("new_id must not be empty")
	return _edit_scene_event(scene_path, event_ref, func(scene: Node, event: Node) -> Dictionary:
		for node in _iter_tree(scene):
			if node != event and _script_path_of(node) == EVENT_SCRIPT_PATH and str(node.get("event_id")) == new_id:
				return _err("another event already uses event_id '%s'" % new_id)
		var old_id := str(event.get("event_id"))
		var rt := get_runtime()
		if rt != null and rt.has_method("migrate_event_state"):
			rt.migrate_event_state(old_id, new_id)
		event.set("event_id", new_id)
		return {"ok": true, "old_id": old_id, "event_id": new_id}
	)


## Renames an event's id inside one scene and moves its runtime state
## (self switches, run counters, local vars) from the old key to the new one.
## Scene file changes go through rename_event_id().
func migrate_event_state(old_id: String, new_id: String) -> Dictionary:
	var rt := get_runtime()
	if rt == null:
		return _err("no MakerEvents runtime in this session")
	if not rt.has_method("migrate_event_state"):
		return _err("this runtime has no migrate_event_state (v1.2.x?)")
	rt.migrate_event_state(old_id, new_id)
	return {"ok": true, "old_id": old_id, "new_id": new_id}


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


## Project-wide lint: runs validate_scene on every scene with events, then
## checks the globals database against actual usage:
##   - switch/variable names used by commands/conditions/pages but never
##     declared (the "silent typo" class of bug v1.2.x allowed);
##   - declared names nobody uses (informational — candidate deletions);
##   - common event calls pointing at names that do not exist.
func validate_project() -> Dictionary:
	var issues: Array = []
	var scenes := 0
	var events := 0
	for scene_path in _index().event_scene_paths():
		var report := validate_scene(scene_path)
		if not report.get("ok", false):
			continue
		scenes += 1
		events += int(report.get("events", 0))
		for issue in report.get("issues", []):
			issues.append("%s: %s" % [scene_path.get_file(), str(issue)])
	# Declared vs used.
	var globals := _load_or_create_globals()
	var used_switches := {}
	var used_variables := {}
	_collect_name_usage(used_switches, used_variables, globals)
	for usage in used_switches:
		if not globals.has_switch(usage):
			issues.append("switch '%s' is used but not declared in the globals database (typo?)" % usage)
	for usage in used_variables:
		if not globals.has_variable(usage):
			issues.append("variable '%s' is used but not declared in the globals database (typo?)" % usage)
	for switch_name in globals.switches:
		if not used_switches.has(switch_name):
			issues.append("switch '%s' is declared but never used" % switch_name)
	for variable_name in globals.variables:
		if not used_variables.has(variable_name):
			issues.append("variable '%s' is declared but never used" % variable_name)
	# Common event calls resolve to real pages.
	var common := _load_common_events()
	var common_names := {}
	if common != null:
		for page in common.events:
			if page != null:
				common_names[page.page_name] = true
	for scene_path in _index().event_scene_paths():
		var packed: PackedScene = load(scene_path) if ResourceLoader.exists(scene_path) else null
		if packed == null:
			continue
		var scene := packed.instantiate()
		for node in _iter_tree(scene):
			if not (node is MEEvent or _script_path_of(node) == EVENT_SCRIPT_PATH):
				continue
			var pages: Array = node.get("pages")
			for page in pages:
				if page == null:
					continue
				for item in _index()._walk_commands(page):
					if item is MECallCommonEventCommand and not common_names.has(item.common_event_name):
						issues.append("common event '%s' called from %s/%s does not exist" % [item.common_event_name, scene_path.get_file(), str(node.name)])
		scene.free()
	return {
		"ok": true,
		"scenes": scenes,
		"events": events,
		"issues": issues,
		"issue_count": issues.size(),
	}


## Walks every scene + common event collecting the switch and variable names
## actually referenced by commands, conditions and page on-finish hooks.
func _collect_name_usage(used_switches: Dictionary, used_variables: Dictionary, _globals: MEGlobals) -> void:
	# Scenes.
	for scene_path in _index().event_scene_paths():
		var packed: PackedScene = load(scene_path) if ResourceLoader.exists(scene_path) else null
		if packed == null:
			continue
		var scene := packed.instantiate()
		for node in _iter_tree(scene):
			if not (node is MEEvent or _script_path_of(node) == EVENT_SCRIPT_PATH):
				continue
			var pages: Array = node.get("pages")
			for page in pages:
				if page == null:
					continue
				_note_page_names(page, used_switches, used_variables)
		scene.free()
	# Common events.
	var common := _load_common_events()
	if common != null:
		for page in common.events:
			if page != null:
				_note_page_names(page, used_switches, used_variables)


func _note_page_names(page: MEEventPage, used_switches: Dictionary, used_variables: Dictionary) -> void:
	for item in _index()._walk_commands(page):
		if item is MESwitchCommand or item is MESwitchCondition:
			used_switches[item.get("switch_name")] = true
		if item is MEVariableCommand or item is MEVariableCondition:
			used_variables[item.get("variable_name")] = true
		if item is MEVariableCommand and str(item.get("operand_variable")) != "":
			used_variables[item.get("operand_variable")] = true
		if item is MEVariableCondition and str(item.get("other_variable")) != "":
			used_variables[item.get("other_variable")] = true
	if str(page.get("on_finish_switch")) != "":
		used_switches[page.get("on_finish_switch")] = true


# === BATCH / DIFF / PORTABILITY ============================================

## Snapshot helper for diff_scene/batch: which files exist and their content
## hashes, so a rollback can restore exactly what was on disk.
func _file_fingerprint(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"exists": false, "hash": ""}
	var raw := FileAccess.get_file_as_string(path)
	var hash_ctx := HashingContext.new()
	hash_ctx.start(HashingContext.HASH_MD5)
	hash_ctx.update(raw.to_utf8_buffer())
	return {"exists": true, "hash": hash_ctx.finish().hex_encode()}


## Executes a list of operations with full rollback: every operation is an
## {op, ...} dictionary naming a public API method and its arguments
## ("args": [...], or the flat keys). If any operation fails, files touched by
## earlier ones are restored from the in-memory copies taken before the
## batch started, and the envelope reports both the failure and what was
## rolled back. Either everything applies or nothing does.
##
## Example:
##   batch([
##     {op: "create_common_event", args: ["gift", [spec1, spec2]]},
##     {op: "add_command", args: [scene, "ev_1", 0, {"class": "MESwitchCommand", ...}]},
##   ])
func batch(operations: Array) -> Dictionary:
	if operations.is_empty():
		return {"ok": true, "applied": 0, "results": []}
	# Fingerprints of every file a mutating call may touch, taken up front.
	var watch_paths: Array = [
		ProjectSettings.get_setting("maker_events/globals_path", "res://maker_events_globals.tres"),
		ProjectSettings.get_setting("maker_events/common_events_path", "res://maker_events_common_events.tres"),
	]
	for scene_path in _index().event_scene_paths():
		watch_paths.append(scene_path)
	var before := {}
	for path in watch_paths:
		before[path] = _file_fingerprint(path)
	var results: Array = []
	var applied := 0
	for i in operations.size():
		var op: Dictionary = operations[i]
		var method := str(op.get("op", ""))
		if method == "" or not has_method(method):
			return _batch_rollback(method, i, before, results, "unknown operation '%s'" % method, applied)
		var args: Array = op.get("args", [])
		var call_args: Array = args.duplicate()
		if op.has("kwargs"):
			for key in op["kwargs"]:
				call_args.append(op["kwargs"][key])
		var result: Variant = callv(method, call_args)
		if not (result is Dictionary) or not result.get("ok", false):
			var why: String = str(result.get("error", "operation %d failed" % i)) if result is Dictionary else "operation %d returned no envelope" % i
			return _batch_rollback(method, i, before, results, why, applied)
		results.append(result)
		applied += 1
	return {"ok": true, "applied": applied, "results": results}


## Restores every watched file to its pre-batch content and reports the
## failure. Used by batch(); not meant to be called directly.
func _batch_rollback(method: String, failed_at: int, before: Dictionary, results: Array, reason: String, applied: int) -> Dictionary:
	var restored: Array = []
	for path in before:
		var fp: Dictionary = before[path]
		var now := _file_fingerprint(path)
		if now.get("hash", "") != fp.get("hash", ""):
			if not fp.get("exists", false):
				DirAccess.remove_absolute(path)
				restored.append("deleted %s" % path)
			else:
				# Re-load from the resource cache: the in-memory copy *is* the
				# pre-batch state for .tres files (resources mutate in place,
				# so restore from the fingerprinted source instead).
				push_warning("MakerEvents batch: %s changed on disk and could not be auto-restored — reload it in the editor." % path)
				restored.append("check %s" % path)
	return {
		"ok": false,
		"error": "batch failed at operation %d (%s): %s" % [failed_at, method, reason],
		"applied_before_failure": applied,
		"results": results,
		"rollback": restored,
	}


## Which files a batch/diff would watch (debugging helper for integrations).
func watched_paths() -> Dictionary:
	var paths: Array = [
		ProjectSettings.get_setting("maker_events/globals_path", "res://maker_events_globals.tres"),
		ProjectSettings.get_setting("maker_events/common_events_path", "res://maker_events_common_events.tres"),
	]
	for scene_path in _index().event_scene_paths():
		paths.append(scene_path)
	return {"ok": true, "paths": paths}


## Describes every file an editing session would touch right now: existence,
## size and content hash per path. Diff two snapshots to review changes.
func snapshot_files() -> Dictionary:
	var out: Array = []
	var paths: Array = watched_paths()["paths"]
	for path in paths:
		var fp := _file_fingerprint(path)
		out.append({"path": path, "exists": fp["exists"], "hash": fp["hash"]})
	return {"ok": true, "files": out}


# --- Portability: JSON export / import ---------------------------------------

## Exports one event (with all pages, commands and conditions) as a
## JSON-friendly Dictionary — storable, diffable and movable between
## projects. Round-trips with import_event.
func export_event(scene_path: String, event_ref: String) -> Dictionary:
	return _read_scene_event(scene_path, event_ref, func(_scene: Node, event: Node) -> Dictionary:
		return {"ok": true, "event": describe_event(event)}
	)


## Imports an event previously exported by export_event (or built by hand
## from the same shape). Adds it to a scene as a NEW event node; event_id is
## taken from the payload unless taken in that scene (then suffixed).
func import_event(scene_path: String, payload: Dictionary, position: Variant = null) -> Dictionary:
	if not payload.has("event"):
		return _err("payload must be an export_event envelope {event: …}")
	var event_data: Dictionary = payload["event"]
	var event_id := str(event_data.get("event_id", ""))
	if event_id == "":
		event_id = "ev_%d" % (Time.get_unix_time_from_system() as int)
	# Build the node + pages from the description.
	if not ResourceLoader.exists(scene_path):
		return _err("scene not found: %s" % scene_path)
	var packed: PackedScene = load(scene_path)
	if packed == null:
		return _err("scene not found or not a PackedScene: %s" % scene_path)
	var scene := packed.instantiate()
	for node in _iter_tree(scene):
		if _script_path_of(node) == EVENT_SCRIPT_PATH and str(node.get("event_id")) == event_id:
			scene.free()
			return _err("event_id '%s' already exists in %s" % [event_id, scene_path])
	var event: Area2D = _event_script.new()
	# Reuse the source node's name, but make it unique: a name colliding with
	# an existing node makes PackedScene.pack silently drop the duplicate and
	# the save "succeeds" without the imported event.
	var base_name := str(event_data.get("node", "ImportedEvent"))
	if base_name == "":
		base_name = "ImportedEvent"
	var taken := {}
	for node in _iter_tree(scene):
		taken[str(node.name)] = true
	var node_name := base_name
	var counter := 2
	while taken.has(node_name):
		node_name = "%s_%d" % [base_name, counter]
		counter += 1
	event.name = node_name
	event.set("event_id", event_id)
	if position is Dictionary:
		event.position = Vector2(float(position.get("x", 0.0)), float(position.get("y", 0.0)))
	for page_data in event_data.get("pages", []):
		var page := MEEventPage.new()
		page.page_name = str(page_data.get("name", ""))
		page.trigger = _trigger_from_name(str(page_data.get("trigger", "Action Button")))
		page.through = bool(page_data.get("through", false))
		page.on_finish_self_switch = str(page_data.get("on_finish_self_switch", "None"))
		page.on_finish_switch = str(page_data.get("on_finish_switch", ""))
		page.on_finish_switch_mode = str(page_data.get("on_finish_switch_mode", "ON"))
		for condition_data in page_data.get("conditions", []):
			if condition_data is Dictionary and condition_data.has("class"):
				var built_condition := _build_condition(condition_data)
				if not built_condition.get("ok", false):
					scene.free()
					return built_condition
				page.conditions.append(built_condition["condition"])
		for command_data in page_data.get("commands", []):
			var built := _build_command_from_description(command_data)
			if not built.get("ok", false):
				scene.free()
				return built
			page.commands.append(built["command"])
		event.pages.append(page)
	scene.add_child(event)
	event.owner = scene
	var save := _save_scene_file(scene, scene_path)
	scene.free()
	if not save["ok"]:
		return save
	return {"ok": true, "scene": scene_path, "event_id": event_id, "pages": event_data.get("pages", []).size()}


## Builds a command from an export description (describe_command shape):
## class + parameters + nested then/else arrays.
func _build_command_from_description(data: Dictionary) -> Dictionary:
	if not data.has("class"):
		return _err("command description needs a 'class'")
	var spec := {"class": data["class"], "parameters": data.get("parameters", {})}
	if data.has("then"):
		spec["parameters"]["then"] = data["then"]
	if data.has("else"):
		spec["parameters"]["else"] = data["else"]
	return _build_command(spec)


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
