@tool
class_name MEProjectIndex
extends RefCounted
## Project-wide usage index over MakerEvents data — the "find references"
## layer that v1.2.x (and RPG Maker) never had.
##
## It answers two questions safely:
##   1. *Where is this switch / variable / common event used?* → find_usages()
##   2. *Rename it everywhere, or tell me who would break if I delete it.*
##      → rename() / delete_check()
##
## It scans every `.tscn` scene holding MEEvent nodes plus the common-events
## `.tres`, working on *loaded copies* (never the live editor scenes), and
## knows the exact exported property that references each kind of entry:
##   switch  → "switch_name" (MESwitchCommand, MESwitchCondition,
##              MEEventPage.on_finish_switch)
##   variable→ "variable_name" (MEVariableCommand, MEVariableCondition)
##   common  → "common_event_name" (MECallCommonEventCommand)
##
## All results are plain Dictionaries (JSON-friendly for the Agent API).

const EVENT_SCRIPT_PATH := "res://addons/maker_events/runtime/maker_event.gd"
const COMMON_SCRIPT_NAME := "MECommonEvents"
const GLOBALS_SCRIPT_NAME := "MEGlobals"

## Property that references a switch, by command/condition class.
const SWITCH_REFS := {
	"MESwitchCommand": ["switch_name"],
	"MESwitchCondition": ["switch_name"],
}
const VARIABLE_REFS := {
	"MEVariableCommand": ["variable_name", "operand_variable"],
	"MEVariableCondition": ["variable_name", "other_variable"],
}
const COMMON_REFS := {
	"MECallCommonEventCommand": ["common_event_name"],
}

## Scope kind: which collection we are searching / renaming.
##   "switch" | "variable" | "common"
const KINDS := ["switch", "variable", "common"]


# === Scanning ================================================================

## Every scene in the project containing MEEvent nodes (paths only).
static func event_scene_paths() -> PackedStringArray:
	var out := PackedStringArray()
	_scan_dir("res://", "tscn", out)
	return out


static func _scan_dir(dir_path: String, extension: String, out: PackedStringArray) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if entry.begins_with(".") or entry == "addons":
			entry = dir.get_next()
			continue
		var full := dir_path.path_join(entry)
		if dir.current_is_dir():
			_scan_dir(full, extension, out)
		elif entry.ends_with("." + extension):
			out.append(full)
		entry = dir.get_next()


## True when a node is an MEEvent (by class or by script path fallback —
## scenes saved before the class existed carry the script path only).
static func _is_event_node(node: Node) -> bool:
	if node is MEEvent:
		return true
	var script := node.get_script()
	return script is GDScript and script.resource_path == EVENT_SCRIPT_PATH


## Collects every command/condition of a page, recursing into If branches.
static func _walk_commands(page: MEEventPage) -> Array:
	var out: Array = []
	if page == null:
		return out
	for condition in page.conditions:
		if condition != null:
			out.append(condition)
	for cmd in page.commands:
		if cmd == null:
			continue
		out.append(cmd)
		if cmd is MEIfCommand:
			out.append_array(_walk_command_array(cmd.then_commands))
			out.append_array(_walk_command_array(cmd.else_commands))
	return out


static func _walk_command_array(cmds: Array) -> Array:
	var out: Array = []
	for cmd in cmds:
		if cmd == null:
			continue
		out.append(cmd)
		if cmd is MEIfCommand:
			out.append_array(_walk_command_array(cmd.then_commands))
			out.append_array(_walk_command_array(cmd.else_commands))
	return out


## The reference properties one command/condition exposes for `kind`.
static func _ref_props(item: Resource, kind: String) -> Array:
	var class_name_key: String = item.get_script().get_global_name()
	var table: Dictionary = {}
	match kind:
		"switch":
			table = SWITCH_REFS
		"variable":
			table = VARIABLE_REFS
		"common":
			table = COMMON_REFS
	return table.get(class_name_key, [])


## One usage location, fully described for editors and agents.
## shape: {scene, event, event_id, page, page_index, item_index, class,
##         property, value, label}
static func _usage(scene_path: String, event: Node, event_id: String, page: MEEventPage, page_index: int, item_index: int, item: Resource, prop: String, value: String) -> Dictionary:
	var label := ""
	if item is MECommand:
		label = item.summary()
	elif item is MECondition:
		label = item.summary()
	return {
		"scene": scene_path,
		"event": str(event.name) if event != null else "",
		"event_id": event_id,
		"page": page.page_name,
		"page_index": page_index,
		"item_index": item_index,
		"class": item.get_script().get_global_name(),
		"property": prop,
		"value": value,
		"label": label,
	}


# === Find usages ==============================================================

## Every use of `name` of the given kind across the project.
## Usage: MEProjectIndex.find_usages("switch", "gate_open")
static func find_usages(kind: String, name: String) -> Array:
	if not KINDS.has(kind) or name == "":
		return []
	var usages: Array = []
	for scene_path in event_scene_paths():
		if not ResourceLoader.exists(scene_path):
			continue
		var packed: PackedScene = load(scene_path)
		if packed == null:
			continue
		var scene := packed.instantiate()
		for node in _iter_tree(scene):
			if not _is_event_node(node):
				continue
			_index_event(node, func(item: Resource, prop: String, page: MEEventPage, page_index: int, item_index: int) -> void:
				if str(item.get(prop)) == name:
					usages.append(_usage(scene_path, node, str(node.get("event_id")), page, page_index, item_index, item, prop, name))
			, kind)
		scene.free()
	# Common events reference switches/variables/other common events too.
	var common := _load_common_events()
	if common != null:
		for page in common.events:
			if page == null:
				continue
			_walk_items(page, func(item: Resource, prop: String, _p: MEEventPage, _pi: int, item_index: int) -> void:
				if str(item.get(prop)) == name:
					usages.append({
						"scene": "(common events)",
						"event": page.page_name,
						"event_id": "",
						"page": page.page_name,
						"page_index": -1,
						"item_index": item_index,
						"class": item.get_script().get_global_name(),
						"property": prop,
						"value": name,
						"label": item.summary(),
					})
			, kind)
	return usages


## Visits every referencing property of every command/condition in one event.
static func _index_event(event: Node, visitor: Callable, kind: String) -> void:
	var pages: Array = event.get("pages")
	for page_index in pages.size():
		var page: MEEventPage = pages[page_index]
		if page == null:
			continue
		_walk_items(page, func(item: Resource, prop: String, _p: MEEventPage, _pi: int, item_index: int) -> void:
			visitor.call(item, prop, page, page_index, item_index)
		, kind)
		# on_finish_switch is a page-level switch reference.
		if kind == "switch" and page.on_finish_switch != "":
			visitor.call(page, "on_finish_switch", page, page_index, -1)


static func _walk_items(page: MEEventPage, visitor: Callable, kind: String) -> void:
	var item_index := 0
	for item in _walk_commands(page):
		for prop in _ref_props(item, kind):
			visitor.call(item, prop, page, -1, item_index)
		item_index += 1


# === Rename (refactor) ========================================================

## Renames `old` → `new` everywhere: the MEGlobals declaration (when the
## kind is switch/variable), every referencing command/condition property in
## every scene, and every common-event command. Loaded editor resources are
## reloaded so open editors stay in sync.
##
## Returns {ok, renamed, usages_updated, scenes_touched, error}.
static func rename(kind: String, old: String, new: String) -> Dictionary:
	if not KINDS.has(kind):
		return {"ok": false, "error": "kind must be one of %s" % str(KINDS)}
	if old == "" or new == "":
		return {"ok": false, "error": "old and new names must not be empty"}
	if old == new:
		return {"ok": true, "renamed": 0, "usages_updated": 0, "scenes_touched": 0, "note": "names identical — nothing to do"}

	# 1. The declaration (switch/variable) — common events are declarations
	# themselves, renamed further down.
	var usages_updated := 0
	var scenes_touched := 0
	if kind == "switch" or kind == "variable":
		var globals := _load_globals()
		if globals != null:
			var renamed_decl := globals.rename_switch(old, new) if kind == "switch" else globals.rename_variable(old, new)
			if not renamed_decl:
				return {"ok": false, "error": "%s '%s' is not declared in the globals database" % [kind, old]}
			_save_resource(globals)

	# 2. Common events: the page name itself + inner references.
	var common_counter := [0]
	var common := _load_common_events()
	if common != null:
		if _rename_in_common(common, kind, old, new, common_counter):
			_save_resource(common)
		usages_updated += common_counter[0]

	# 3. Scene files.
	for scene_path in event_scene_paths():
		if not ResourceLoader.exists(scene_path):
			continue
		var packed: PackedScene = load(scene_path)
		if packed == null:
			continue
		var scene := packed.instantiate()
		var scene_changed := false
		var renamed_here := [0]
		for node in _iter_tree(scene):
			if not _is_event_node(node):
				continue
			var pages: Array = node.get("pages")
			for page_index in pages.size():
				var page: MEEventPage = pages[page_index]
				if page == null:
					continue
				# Commands + conditions (nested If branches included).
				_rename_in_page(page, kind, old, new, renamed_here)
				# Page-level switch reference.
				if kind == "switch" and page.on_finish_switch == old:
					page.on_finish_switch = new
					renamed_here[0] += 1
		scene_changed = renamed_here[0] > 0
		usages_updated += renamed_here[0]
		if scene_changed:
			var pack := PackedScene.new()
			var err := pack.pack(scene)
			scene.free()
			if err == OK:
				err = ResourceSaver.save(pack, scene_path)
				if err == OK:
					scenes_touched += 1
				else:
					push_warning("MakerEvents: could not save %s after rename (%s)" % [scene_path, error_string(err)])
			else:
				push_warning("MakerEvents: could not pack %s after rename (%s)" % [scene_path, error_string(err)])
		else:
			scene.free()

	return {
		"ok": true,
		"renamed": 1,
		"usages_updated": usages_updated,
		"scenes_touched": scenes_touched,
	}


## Rewrites references inside one page. `counter` is [n] (GDScript lambdas
## capture by value; the array trick keeps the count mutable).
static func _rename_in_page(page: MEEventPage, kind: String, old: String, new: String, counter: Array) -> void:
	for item in _walk_commands(page):
		for prop in _ref_props(item, kind):
			if str(item.get(prop)) == old:
				item.set(prop, new)
				counter[0] += 1


## Rewrites references inside the common-events resource. Returns true when
## the resource changed (and counts updates in `counter` when given).
static func _rename_in_common(common: MECommonEvents, kind: String, old: String, new: String, counter: Array = [0]) -> bool:
	var changed := false
	for page in common.events:
		if page == null:
			continue
		var before: int = counter[0]
		_rename_in_page(page, kind, old, new, counter)
		if counter[0] > before:
			changed = true
		if kind == "common" and page.page_name == old:
			page.page_name = new
			changed = true
		if kind == "switch" and page.on_finish_switch == old:
			page.on_finish_switch = new
			changed = true
			counter[0] += 1
	return changed


# === Delete safety ===========================================================

## Who would break if `name` were deleted? The same shape as find_usages.
static func delete_check(kind: String, name: String) -> Array:
	return find_usages(kind, name)


# === Resource access =========================================================

static func _load_globals() -> MEGlobals:
	var path: String = ProjectSettings.get_setting("maker_events/globals_path", "res://maker_events_globals.tres")
	return load(path) as MEGlobals if ResourceLoader.exists(path) else null


static func _load_common_events() -> MECommonEvents:
	var path: String = ProjectSettings.get_setting("maker_events/common_events_path", "res://maker_events_common_events.tres")
	return load(path) as MECommonEvents if ResourceLoader.exists(path) else null


static func _save_resource(res: Resource) -> void:
	if res == null or res.resource_path == "":
		return
	var err := ResourceSaver.save(res, res.resource_path)
	if err != OK:
		push_warning("MakerEvents: could not save %s (%s)" % [res.resource_path, error_string(err)])


static func _iter_tree(root: Node) -> Array:
	var out: Array = [root]
	for child in root.get_children():
		out.append_array(_iter_tree(child))
	return out
