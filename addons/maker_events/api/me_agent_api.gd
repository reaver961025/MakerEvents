class_name MEAgentAPI
extends RefCounted
## High-level, agent-friendly API over the MakerEvents runtime.
##
## Everything an external tool (an AI agent through the MCP server, a level
## editor, a test suite) needs to inspect and edit a project's events:
## project scanning, event/page/command/condition CRUD, switches and
## variables, common events and timeline files — with validation and
## detailed, machine-readable results.
##
## Every mutating method returns a Dictionary envelope:
##   { "ok": bool, "error": String, "warnings": [String], …result fields }
## so callers never need to catch exceptions.
##
## This class is designed to run inside `godot --headless` sessions driven
## through `me_mcp_bridge.gd`; it also works in the editor and at runtime.

const RUNTIME_PATH := "res://addons/maker_events/runtime/maker_runtime.gd"
const EVENT_SCRIPT_PATH := "res://addons/maker_events/runtime/maker_event.gd"
const DIALOGUE_DIR_HINT := "res://dialogic/timelines"
const EDITOR_UTIL_SCRIPT := "res://addons/maker_events/editor/me_editor_util.gd"

var runtime: Node = null
var _event_script: GDScript
var _page_class: GDScript
var _command_scripts := {}  # class_name string -> GDScript
var _condition_scripts := {}  # class_name string -> GDScript


func _init(p_runtime: Node = null) -> void:
	runtime = p_runtime
	_event_script = load(EVENT_SCRIPT_PATH)
	_page_class = load("res://addons/maker_events/resources/me_event_page.gd")
	_scan_command_classes()


## Runtime autoload resolved on demand (headless tool sessions may never
## have it in a tree; code paths that need live state check for null).
func get_runtime() -> Node:
	if runtime != null and is_instance_valid(runtime):
		return runtime
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		var tree_root: Node = (loop as SceneTree).root
		if tree_root != null and tree_root.has_node("MakerEvents"):
			runtime = tree_root.get_node("MakerEvents")
	return runtime


# === PROJECT INSPECTION ====================================================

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


## Every scene in the project plus, for each, its MEEvent nodes.
func list_scenes() -> Dictionary:
	var scenes := []
	for path in _scan_dir("res://", "tscn"):
		var scene_info := _describe_scene(path)
		if not scene_info.is_empty():
			scenes.append(scene_info)
	return {"ok": true, "scenes": scenes}


## One scene in depth: events with id, pages and their summaries.
func get_scene(path: String) -> Dictionary:
	var packed: PackedScene = load(path)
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


## Installed command types with their parameters, so an agent knows what it
## can insert and how to fill each one.
func list_commands() -> Dictionary:
	var out := []
	for class_name_key in _command_scripts:
		var script: GDScript = _command_scripts[class_name_key]
		var instance: MECommand = script.new()
		var params := []
		for prop in instance.get_property_list():
			var pname: String = prop["name"]
			if pname == "script" or pname.begins_with("resource_") or pname == "note":
				continue
			if not (prop["usage"] & PROPERTY_USAGE_EDITOR and prop["usage"] & PROPERTY_USAGE_STORAGE):
				continue
			var value: Variant = instance.get(pname)
			var entry := {
				"name": pname,
				"type": type_string(prop["type"]),
				"default": _plain(value),
			}
			if prop["hint_string"] != "":
				entry["hint"] = prop["hint_string"]
			params.append(entry)
		out.append({
			"class": class_name_key,
			"command_name": instance.command_name(),
			"category": script.category(),
			"parameters": params,
		})
	out.sort_custom(func(a, b) -> bool: return str(a["command_name"]) < str(b["command_name"]))
	return {"ok": true, "commands": out}


## Installed condition types (same shape as list_commands).
func list_conditions() -> Dictionary:
	var out := []
	for class_name_key in _condition_scripts:
		var script: GDScript = _condition_scripts[class_name_key]
		var instance: MECondition = script.new()
		var params := []
		for prop in instance.get_property_list():
			var pname: String = prop["name"]
			if pname == "script" or pname.begins_with("resource_") or pname == "note":
				continue
			if not (prop["usage"] & PROPERTY_USAGE_EDITOR and prop["usage"] & PROPERTY_USAGE_STORAGE):
				continue
			params.append({
				"name": pname,
				"type": type_string(prop["type"]),
				"default": _plain(instance.get(pname)),
			})
		out.append({
			"class": class_name_key,
			"condition_name": instance.condition_name(),
			"parameters": params,
		})
	out.sort_custom(func(a, b) -> bool: return str(a["condition_name"]) < str(b["condition_name"]))
	return {"ok": true, "conditions": out}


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


## Registers a name in the database (idempotent) and optionally sets its
## runtime value.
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
	var globals := _load_or_create_globals()
	if kind == "switch":
		globals.remove_switch(name)
	elif kind == "variable":
		globals.remove_variable(name)
	else:
		return _err("kind must be 'switch' or 'variable'")
	_save_resource(globals)
	return {"ok": true}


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
			"summary": _summarize_commands(page.commands),
		})
	return {"ok": true, "events": out, "exists": true}


func create_common_event(name: String, commands: Array = [], trigger: String = "Action Button") -> Dictionary:
	if name == "":
		return _err("name must not be empty")
	var path: String = ProjectSettings.get_setting("maker_events/common_events_path", "res://maker_events_common_events.tres")
	var common: MECommonEvents
	if ResourceLoader.exists(path):
		common = load(path)
	else:
		common = MECommonEvents.new()
		common.resource_path = path
	if common.find_page(name) != null:
		return _err("a common event named '%s' already exists" % name)
	var page := MEEventPage.new()
	page.page_name = name
	page.trigger = _trigger_from_name(trigger)
	var build := _build_command_list(commands)
	if not build["ok"]:
		return build
	# page.commands is typed (Array[MECommand]): assign element by element.
	for cmd in build["commands"]:
		page.commands.append(cmd)
	common.events.append(page)
	var save_error := ResourceSaver.save(common, path)
	if save_error != OK:
		return _err("could not save %s (%s)" % [path, error_string(save_error)])
	return {"ok": true, "name": name, "command_count": page.commands.size()}


# === EVENTS (scene editing) ===============================================

## Creates an MEEvent node in a scene file and saves it.
## scene_path must exist; event_id is generated when omitted.
func create_event(scene_path: String, event_id: String = "", position: Variant = null) -> Dictionary:
	if not ResourceLoader.exists(scene_path):
		return _err("scene not found: %s" % scene_path)
	if event_id == "":
		event_id = "ev_%d" % (Time.get_unix_time_from_system() as int)
	return _append_event_to_scene(scene_path, event_id, position)


## Full description of one event: pages with trigger, conditions, commands.
func describe_event(event: Node) -> Dictionary:
	var pages := []
	for page in event.pages:
		pages.append(describe_page(page))
	return {
		"node": event.name,
		"event_id": event.event_id,
		"scene": event.scene_file_path if event.scene_file_path != "" else "",
		"page_count": event.pages.size(),
		"pages": pages,
	}


func describe_page(page: MEEventPage) -> Dictionary:
	var conditions := []
	for condition in page.conditions:
		conditions.append({
			"class": condition.get_script().get_global_name() if condition != null else "",
			"summary": condition.summary() if condition != null else "(null)",
		})
	return {
		"name": page.page_name,
		"trigger": page.trigger_name(),
		"through": page.through,
		"conditions": conditions,
		"commands": _summarize_commands(page.commands),
		"on_finish_self_switch": page.on_finish_self_switch,
		"on_finish_switch": page.on_finish_switch,
		"on_finish_switch_mode": page.on_finish_switch_mode,
	}


# === TIMELINES / DIALOGUE FILES ===========================================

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


func write_timeline(path: String, text: String) -> Dictionary:
	if path == "" or not path.begins_with("res://"):
		return _err("path must start with res://")
	if not path.ends_with(".dtl") and not path.ends_with(".txt") and not path.ends_with(".dialogue"):
		return _err("path must end with .dtl (Dialogic), .txt (built-in) or .dialogue (Dialogue Manager)")
	var dir := path.get_base_dir()
	DirAccess.make_dir_recursive_absolute(dir)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return _err("cannot open file for writing: %s" % path)
	file.store_string(text)
	file.close()
	return {"ok": true, "path": path, "bytes": text.length()}


# === VALIDATION ============================================================

## Structural lint of a scene's events (null pages/commands, empty ids,
## autorun pages without an escape condition, …).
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
		var has_autorun := false
		for i in pages.size():
			var page: MEEventPage = pages[i]
			if page == null:
				issues.append("%s page %d: null page" % [node.name, i])
				continue
			if page.is_automatic() and page.on_finish_self_switch == "None":
				has_autorun = true
			for cmd in page.commands:
				if cmd == null:
					issues.append("%s page %d: null command" % [node.name, i])
			for condition in page.conditions:
				if condition == null:
					issues.append("%s page %d: null condition" % [node.name, i])
		if has_autorun:
			issues.append("%s: automatic page without On Finish self switch may loop forever" % node.name)
	scene.free()
	return {"ok": true, "scene": path, "events": event_count, "issues": issues, "issue_count": issues.size()}


# === INTERNAL ==============================================================

func _err(message: String) -> Dictionary:
	return {"ok": false, "error": message}


## Globals database, created on disk when missing (headless sessions cannot
## rely on the editor's ensure_* helpers).
func _load_or_create_globals() -> MEGlobals:
	var path: String = ProjectSettings.get_setting("maker_events/globals_path", "res://maker_events_globals.tres")
	if ResourceLoader.exists(path):
		return load(path)
	var globals := MEGlobals.new()
	globals.resource_path = path
	return globals


func _save_resource(res: Resource) -> void:
	var err := ResourceSaver.save(res)
	if err != OK:
		push_warning("MakerEvents API: could not save %s (%s)" % [res.resource_path, error_string(err)])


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


func _build_command_list(specs: Array) -> Dictionary:
	var commands := []
	var warnings: Array = []
	for spec in specs:
		if not spec is Dictionary:
			warnings.append("command spec must be a Dictionary, got %s — skipped" % typeof(spec))
			continue
		var class_name_key: String = spec.get("class", "")
		if not _command_scripts.has(class_name_key):
			return _err("unknown command class '%s' — see list_commands" % class_name_key)
		var script: GDScript = _command_scripts[class_name_key]
		var instance: MECommand = script.new()
		var params: Dictionary = spec.get("parameters", {})
		for pname in params:
			if instance.get(pname) == null and pname not in _prop_names(instance):
				warnings.append("command '%s' has no parameter '%s' — ignored" % [class_name_key, pname])
				continue
			instance.set(pname, params[pname])
		commands.append(instance)
	return {"ok": true, "commands": commands, "warnings": warnings}


func _prop_names(res: Resource) -> Array:
	var names := []
	for prop in res.get_property_list():
		names.append(prop["name"])
	return names


func _summarize_commands(commands: Array) -> Array:
	var out := []
	for cmd in commands:
		if cmd == null:
			out.append({"class": "(null)"})
			continue
		var entry := {
			"class": cmd.get_script().get_global_name(),
			"summary": cmd.summary(),
		}
		if cmd is MEIfCommand:
			entry["then"] = _summarize_commands(cmd.then_commands)
			entry["else"] = _summarize_commands(cmd.else_commands)
		out.append(entry)
	return out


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
	var packed: PackedScene = load(path)
	if packed == null:
		return {}
	var scene := packed.instantiate()
	var events := []
	for node in _iter_tree(scene):
		if node is MEEvent or _script_path_of(node) == EVENT_SCRIPT_PATH:
			events.append({
				"node": node.name,
				"event_id": str(node.get("event_id")),
				"pages": node.get("pages").size(),
			})
	scene.free()
	if events.is_empty():
		return {}
	return {"path": path, "events": events}


func _load_common_events() -> MECommonEvents:
	var path: String = ProjectSettings.get_setting("maker_events/common_events_path", "res://maker_events_common_events.tres")
	return load(path) if ResourceLoader.exists(path) else null


func _plain(value: Variant) -> Variant:
	match typeof(value):
		TYPE_VECTOR2:
			return {"x": value.x, "y": value.y}
		TYPE_COLOR:
			return {"r": value.r, "g": value.g, "b": value.b, "a": value.a}
		TYPE_OBJECT:
			return str(value)
		_:
			return value


# --- scene file editing (repack path, format-stable) ------------------------

func _append_event_to_scene(scene_path: String, event_id: String, position: Variant) -> Dictionary:
	# Robust path: instantiate → add node → repack the whole scene.
	var packed: PackedScene = load(scene_path)
	if packed == null:
		return _err("scene not found: %s" % scene_path)
	var scene := packed.instantiate()
	var taken := {}
	for node in _iter_tree(scene):
		taken[node.name] = true
	var base := "NewEvent"
	var node_name := base
	var counter := 2
	while taken.has(node_name):
		node_name = "%s%d" % [base, counter]
		counter += 1
	var event: Area2D = _event_script.new()
	event.name = node_name
	if position is Dictionary and event is Node2D:
		event.global_position = Vector2(float(position.get("x", 0)), float(position.get("y", 0)))
	elif position is Vector2:
		event.global_position = position
	scene.add_child(event)
	event.owner = scene
	# The event_id property is defined by the script; set it after add/owner.
	event.set("event_id", event_id)
	var pack := PackedScene.new()
	var err := pack.pack(scene)
	if err != OK:
		scene.free()
		return _err("could not pack scene (%s)" % error_string(err))
	err = ResourceSaver.save(pack, scene_path)
	scene.free()
	if err != OK:
		return _err("could not save scene (%s)" % error_string(err))
	return {
		"ok": true,
		"scene": scene_path,
		"node": node_name,
		"event_id": event_id,
		"note": "scene repacked; per-node edits keep uids — verify diffs before committing",
	}
