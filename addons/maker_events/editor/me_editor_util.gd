@tool
class_name MEEditorUtil
extends RefCounted
## Editor-side helpers shared by the editor section, inspector and resources.
## All functions are editor-only; safe no-ops at runtime.

const DEFAULT_GLOBALS_PATH := "res://maker_events_globals.tres"
const DEFAULT_COMMON_PATH := "res://maker_events_common_events.tres"
const TIMELINES_DIR := "res://dialogic/timelines"


# === GLOBALS DATABASE ======================================================

## Loads (or creates) the project-wide MEGlobals resource.
static func load_globals() -> MEGlobals:
	var path: String = ProjectSettings.get_setting("maker_events/globals_path", DEFAULT_GLOBALS_PATH)
	if ResourceLoader.exists(path):
		return load(path) as MEGlobals
	return null


static func ensure_globals_file() -> MEGlobals:
	var globals := load_globals()
	if globals == null:
		globals = MEGlobals.new()
		var path: String = ProjectSettings.get_setting("maker_events/globals_path", DEFAULT_GLOBALS_PATH)
		var err := ResourceSaver.save(globals, path)
		if err != OK:
			push_warning("MakerEvents: could not create globals database at %s (%s)." % [path, error_string(err)])
			return globals
	return globals


## Adds a switch name to the database and saves it (used by the auto-complete
## fields: typing a new name registers it, exactly like MV's switch picker).
static func ensure_global_switch(switch_name: String) -> void:
	if switch_name == "":
		return
	var globals := load_globals()
	if globals == null:
		globals = ensure_globals_file()
	if globals != null and not globals.switches.has(switch_name):
		globals.ensure_switch(switch_name)
		save_resource(globals)


static func ensure_global_variable(variable_name: String) -> void:
	if variable_name == "":
		return
	var globals := load_globals()
	if globals == null:
		globals = ensure_globals_file()
	if globals != null and not globals.variables.has(variable_name):
		globals.ensure_variable(variable_name)
		save_resource(globals)


static func save_resource(res: Resource) -> void:
	if res == null or res.resource_path == "":
		return
	ResourceSaver.save(res, res.resource_path)


# === COMMON EVENTS =========================================================

static func load_common_events() -> MECommonEvents:
	var path: String = ProjectSettings.get_setting("maker_events/common_events_path", DEFAULT_COMMON_PATH)
	if ResourceLoader.exists(path):
		return load(path) as MECommonEvents
	return null


static func ensure_common_events_file() -> MECommonEvents:
	var common := load_common_events()
	if common == null:
		common = MECommonEvents.new()
		var path: String = ProjectSettings.get_setting("maker_events/common_events_path", DEFAULT_COMMON_PATH)
		var err := ResourceSaver.save(common, path)
		if err != OK:
			push_warning("MakerEvents: could not create common events at %s (%s)." % [path, error_string(err)])
	return common


# === DIALOGIC INTEGRATION (editor side) ====================================

## True when the Dialogic 2 plugin is present in the project.
static func dialogic_installed() -> bool:
	return ProjectSettings.has_setting("autoload/Dialogic")


## identifier -> path map of all timelines Dialogic knows about.
static func timeline_directory() -> Dictionary:
	if not dialogic_installed():
		return {}
	var util := load("res://addons/dialogic/Core/DialogicResourceUtil.gd")
	if util == null:
		return {}
	return util.get_timeline_directory()


## identifier -> path map of all Dialogic characters.
static func character_directory() -> Dictionary:
	if not dialogic_installed():
		return {}
	var util := load("res://addons/dialogic/Core/DialogicResourceUtil.gd")
	if util == null:
		return {}
	return util.get_character_directory()


## List of timeline identifiers (short names) for dropdowns.
static func timeline_identifiers() -> PackedStringArray:
	var out := PackedStringArray()
	for id in timeline_directory().keys():
		out.append(str(id))
	out.sort()
	return out


## List of character display names for autocomplete.
static func character_names() -> PackedStringArray:
	var out := PackedStringArray()
	for id in character_directory().keys():
		out.append(str(id))
	out.sort()
	return out


## Reads the raw text of a `.dtl` timeline (empty string when missing).
static func load_timeline_text(path: String) -> String:
	if path == "" or not FileAccess.file_exists(path):
		return ""
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	return f.get_as_text()


## Saves `.dtl` text and refreshes Dialogic's directory so new timelines are
## immediately usable. Returns true on success.
static func save_timeline_text(path: String, text: String) -> bool:
	if path == "":
		return false
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_warning("MakerEvents: could not write %s (%s)." % [path, error_string(FileAccess.get_open_error())])
		return false
	f.store_string(text)
	f.close()
	refresh_dialogic_directories()
	return true


## Creates a new `.dtl` timeline with `text` as content under
## res://dialogic/timelines/ and returns its path ("" on failure).
static func create_timeline(suggested_name: String, text: String) -> String:
	var safe := _sanitize_timeline_name(suggested_name)
	if safe == "":
		safe = "timeline"
	var path := "%s/%s.dtl" % [TIMELINES_DIR, safe]
	var attempt := 0
	while FileAccess.file_exists(path):
		attempt += 1
		path = "%s/%s_%d.dtl" % [TIMELINES_DIR, safe, attempt]
	if not save_timeline_text(path, text):
		return ""
	return path


## Refreshes Dialogic's timeline/character lookups after file changes.
static func refresh_dialogic_directories() -> void:
	if not dialogic_installed():
		return
	var util := load("res://addons/dialogic/Core/DialogicResourceUtil.gd")
	if util != null:
		util.update_directory(".dtl")
		util.update_directory(".dch")


## Lists timeline files under res://dialogic/timelines (and any folder) for
## the timeline browser.
static func all_timeline_files() -> PackedStringArray:
	var out := PackedStringArray()
	if not DirAccess.dir_exists_absolute(TIMELINES_DIR):
		return out
	_scan_dtl(TIMELINES_DIR, out)
	out.sort()
	return out


static func _scan_dtl(dir_path: String, out: PackedStringArray) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		var full := dir_path.path_join(entry)
		if dir.current_is_dir():
			if not entry.begins_with("."):
				_scan_dtl(full, out)
		elif entry.ends_with(".dtl"):
			out.append(full)
		entry = dir.get_next()
	dir.list_dir_end()


static func _sanitize_timeline_name(name: String) -> String:
	var out := ""
	for ch in name.to_lower():
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") or ch == "_" or ch == "-":
			out += ch
		elif ch == " ":
			out += "_"
	return out.trim_prefix("_").trim_suffix("_")


# === UI FEEDBACK (v2.0.0) ==================================================

## Shows a non-blocking notification in the editor (bottom-right toast,
## the standard EditorInterface toast when available).
static func notify(message: String) -> void:
	if not Engine.is_editor_hint():
		return
	var dialog := AcceptDialog.new()
	dialog.title = "MakerEvents"
	dialog.dialog_text = message
	dialog.ok_button_text = "OK"
	var tree := Engine.get_main_loop()
	if tree is SceneTree:
		var window: Window = (tree as SceneTree).root
		window.add_child(dialog)
		dialog.confirmed.connect(func() -> void: dialog.queue_free())
		dialog.popup_centered()


## Blocking confirm with a callback (used for reference-checked deletes).
static func confirm_dialog(message: String, on_ok: Callable, ok_text: String = "OK") -> void:
	if not Engine.is_editor_hint():
		return
	var dialog := ConfirmationDialog.new()
	dialog.title = "MakerEvents"
	dialog.dialog_text = message
	dialog.ok_button_text = ok_text
	dialog.cancel_button_text = "Cancel"
	var tree := Engine.get_main_loop()
	if tree is SceneTree:
		(tree as SceneTree).root.add_child(dialog)
		dialog.confirmed.connect(func() -> void:
			on_ok.call()
			dialog.queue_free()
		)
		dialog.canceled.connect(func() -> void: dialog.queue_free())
		dialog.popup_centered()
