extends Node
## MakerEvents runtime autoload.
##
## Owns the game-wide event state (global switches, variables, self
## switches, run counters), the command interpreter and the action-handler
## registry.
##
## Out of the box it ships **default handlers** (see `MEDefaultHandlers`) so
## sounds, music, movement, transfers and screen effects just work; your game
## can replace any of them with `register_handler()` — a registered handler
## always wins over the default one. Turn them all off with
## `use_default_handlers(false)` for a 100 % hand-rolled setup.
##
## Dialogue goes through a small provider layer: Dialogic 2 and Nathan
## Hoad's Dialogue Manager are detected automatically (project setting
## `maker_events/dialogue/provider` pins one), and `register_dialogue_runner()`
## still lets you plug anything else.
##
## Signals you will use most:
## - `state_changed`                — any switch/variable/self switch changed
## - `event_started(event)`         — a blocking event started running
## - `event_finished(event, done)`  — a blocking event ended
## - `custom_signal(name, args)`    — fired by the Emit Signal command
## - `text_started` / `text_finished` — the built-in dialogue box opened/closed
## - `choice_made(variable, index)` — a choice made in the built-in box

signal state_changed
signal event_started(event: Node)
signal event_finished(event: Node, completed: bool)
signal page_changed(event: Node, page: Resource)
signal custom_signal(signal_name: String, args: Array)
signal text_started(text: String, speaker: String)
signal text_finished(text: String, speaker: String)
signal choice_made(variable_name: String, index: int)

const SAVE_SCHEMA := 2
const SELF_SWITCH_LETTERS := ["A", "B", "C", "D"]
const DIALOGUE_PROVIDERS := ["auto", "dialogic", "dialogue_manager", "builtin"]
const FIRST_MIGRABLE_SCHEMA := 1

# --- Event state -----------------------------------------------------------

## Global switches: name -> bool.
var switches: Dictionary = {}

## Global variables: name -> int.
var variables: Dictionary = {}

## Self switches: "<scene>::<event key>" -> { "A": true, ... }.
var _self_switches: Dictionary = {}

## Page run counters: "<scene>::<event key>::<page name>" -> int.
var _run_counts: Dictionary = {}

## Event-scoped variables: "<scene>::<event key>" -> { name: value }.
## Set with Set Local Var, read anywhere through the same event's context.
var _local_vars: Dictionary = {}

# --- Plug & play handlers --------------------------------------------------

## name -> Callable(ctx: MEContext, cmd: MECommand). Last registration wins.
var _handlers: Dictionary = {}

## Optional custom dialogue runner: Callable(timeline_path: String).
var _dialogue_runner: Callable = Callable()

## Cached Dialogic availability check.
var _dialogic_ok: int = -1  # -1 unknown, 1 yes, 0 no

## Cached Dialogue Manager availability check.
var _dm_ok: int = -1

## Default handlers module, instantiated in _ready() (null when disabled).
## Held as a plain Node and loaded from its script path so this autoload
## never depends on the global class cache being fresh.
var _defaults: Node = null

const DEFAULT_HANDLERS_SCRIPT := "res://addons/maker_events/runtime/me_default_handlers.gd"

## Number of currently running blocking events.
var _blocking_runs: int = 0


func _ready() -> void:
	randomize()
	register_migration(1, _migrate_1_to_2)
	if use_default_handlers():
		install_default_handlers()
	get_agent()


# === DEFAULT HANDLERS ======================================================

## True when default world-facing handlers are enabled (project setting
## `maker_events/runtime/default_handlers`, default true).
func use_default_handlers() -> bool:
	return bool(ProjectSettings.get_setting("maker_events/runtime/default_handlers", true))


## Replaces the default implementation of one action with your own, or pass
## an invalid Callable to restore the default. The change is instant and
## runtime-wide.
func set_default_handler(action_name: String, handler: Callable) -> void:
	if handler.is_valid():
		register_handler(action_name, handler)
	elif _defaults != null:
		register_handler(action_name, _defaults.get_handler(action_name))


## Instantiates the default handlers module and installs every default not
## already overridden. No-op when defaults are disabled or already installed.
func install_default_handlers() -> void:
	if not use_default_handlers() or _defaults != null:
		return
	var script: GDScript = load(DEFAULT_HANDLERS_SCRIPT)
	if script == null:
		return
	_defaults = script.new()
	_defaults.name = "MEDefaultHandlers"
	add_child(_defaults)
	_defaults.install(self)


## Removes the default handlers (only those not replaced by the game).
func remove_default_handlers() -> void:
	if _defaults == null:
		return
	_defaults.uninstall(self)
	_defaults.queue_free()
	_defaults = null


# === AGENT API =============================================================

const AGENT_API_SCRIPT := "res://addons/maker_events/api/me_agent_api.gd"

## Stable MEAgentAPI instance — the project-editing surface external tools
## and AI agents call (see addons/maker_events/api/me_agent_api.gd).
## Usage: `MakerEvents.agent.create_event(...)` or `MEAgentAPI.new()`.
var agent: RefCounted = null


## The agent API, created on first use when not initialized in _ready().
func get_agent() -> RefCounted:
	if agent == null:
		agent = load(AGENT_API_SCRIPT).new(self)
	return agent


# === STATE ==================================================================

## Stable identity of an event, used for self switches and run counters.
## Renaming the node or moving it loses progress — set `event_id` on the node
## for events whose local state must survive renames.
func event_key(event: Node) -> String:
	var scene_path: String = ""
	if event != null and event.get_tree() != null and event.get_tree().current_scene != null:
		scene_path = event.get_tree().current_scene.scene_file_path
	var identity: String = event.event_id if event.get("event_id") != null and str(event.get("event_id")) != "" else event.name
	return "%s::%s" % [scene_path, identity]


func set_switch(switch_name: String, value: bool) -> void:
	if switch_name == "":
		return
	switches[switch_name] = value
	_mirror_to_dialogic(switch_name, value)
	state_changed.emit()


func get_switch(switch_name: String) -> bool:
	return switches.get(switch_name, false)


func set_variable(variable_name: String, value: Variant) -> void:
	if variable_name == "":
		return
	variables[variable_name] = _coerce_to_declared_type(variable_name, value)
	_mirror_to_dialogic(variable_name, variables[variable_name])
	state_changed.emit()


func get_variable(variable_name: String) -> Variant:
	if not variables.has(variable_name):
		return _declared_default(variable_name)
	return variables[variable_name]


## Coerces `value` to the variable's declared type (from MEGlobals). Unknown
## names and `any`-typed variables pass through untouched — v1.2.x projects
## keep full Variant freedom until they declare types.
func _coerce_to_declared_type(variable_name: String, value: Variant) -> Variant:
	var globals := _load_globals_resource()
	if globals == null or not globals.has_variable(variable_name):
		return value
	var declared_type: String = globals.get_variable_type(variable_name)
	if declared_type == "" or declared_type == "any":
		return value
	return MEGlobals.coerce_default(declared_type, value)


## The declared default for a variable (MEGlobals), else 0 — v1.2.x behaviour.
func _declared_default(variable_name: String) -> Variant:
	var globals := _load_globals_resource()
	if globals != null and globals.has_variable(variable_name):
		var default_value: Variant = globals.get_variable_effective_default(variable_name)
		if default_value != null:
			return default_value
	return 0

## The globals resource, loaded fresh (cheap: ResourceLoader caches) or null.
func _load_globals_resource() -> MEGlobals:
	var path: String = ProjectSettings.get_setting("maker_events/globals_path", "res://maker_events_globals.tres")
	return load(path) as MEGlobals if ResourceLoader.exists(path) else null


func set_self_switch(key: String, letter: String, value: bool) -> void:
	if key == "" or not SELF_SWITCH_LETTERS.has(letter):
		return
	if not _self_switches.has(key):
		_self_switches[key] = {}
	_self_switches[key][letter] = value
	state_changed.emit()


func get_self_switch(key: String, letter: String) -> bool:
	if not _self_switches.has(key):
		return false
	return _self_switches[key].get(letter, false)


# --- Local variables (event-scoped) -------------------------------------------

## Sets an event-scoped variable (does not touch the global store).
func set_local_var(key: String, local_name: String, value: Variant) -> void:
	if key == "" or local_name == "":
		return
	if not _local_vars.has(key):
		_local_vars[key] = {}
	_local_vars[key][local_name] = value
	state_changed.emit()


## Reads an event-scoped variable (`fallback` when never set).
func get_local_var(key: String, local_name: String, fallback: Variant = null) -> Variant:
	if not _local_vars.has(key):
		return fallback
	return (_local_vars[key] as Dictionary).get(local_name, fallback)


## Clears every local variable of one event (used when its state is reset).
func clear_local_vars(key: String) -> void:
	if _local_vars.has(key):
		_local_vars.erase(key)
		state_changed.emit()


## Moves all saved state of one event (self switches, run counters, local
## variables) from the `old_key` identity to `new_key`. Called by
## `MEAgentAPI.rename_event_id()` so renaming an event no longer wipes the
## player's progress — the v1.2.x caveat. Keys follow event_key() format
## `"<scene path>::<identity>"`; when only the identity part is given, the
## current scene's path is prepended.
func migrate_event_state(old_key: String, new_key: String) -> void:
	if old_key == "" or new_key == "" or old_key == new_key:
		return
	var from := old_key
	var to := new_key
	if not from.contains("::") and get_tree() != null and get_tree().current_scene != null:
		var scene_path: String = get_tree().current_scene.scene_file_path
		from = "%s::%s" % [scene_path, old_key]
		to = "%s::%s" % [scene_path, new_key]
	if _self_switches.has(from):
		_self_switches[to] = _self_switches[from]
		_self_switches.erase(from)
	if _local_vars.has(from):
		_local_vars[to] = _local_vars[from]
		_local_vars.erase(from)
	var stale_keys: Array = []
	for key in _run_counts:
		if str(key).begins_with(from + "::"):
			var suffix: String = str(key).substr(from.length())
			_run_counts[to + suffix] = _run_counts[key]
			stale_keys.append(key)
	for key in stale_keys:
		_run_counts.erase(key)
	state_changed.emit()


## How many times a page has finished running (useful for "first visit" logic).
func get_run_count(event_node: Node, page: Resource) -> int:
	var key := "%s::%s" % [event_key(event_node), page.page_name if page != null else ""]
	return int(_run_counts.get(key, 0))


func _count_run(event_node: Node, page: Resource) -> void:
	if page == null:
		return
	var key := "%s::%s" % [event_key(event_node), page.page_name]
	_run_counts[key] = int(_run_counts.get(key, 0)) + 1


## JSON-safe snapshot of all event state. Your game owns the file I/O.
func save_data() -> Dictionary:
	var self_on := {}
	for key in _self_switches:
		var letters: Array = []
		for letter in _self_switches[key]:
			if _self_switches[key][letter]:
				letters.append(letter)
		if not letters.is_empty():
			self_on[key] = letters
	return {
		"schema": SAVE_SCHEMA,
		"switches": switches,
		"variables": variables,
		"self_switches": self_on,
		"run_counts": _run_counts,
		"local_vars": _local_vars,
	}


# --- Save migrations ---------------------------------------------------------

## Registered migrations: from_version -> [Callable(data) -> data].
## Games and addons can add their own with register_migration().
var _migrations: Dictionary = {}


## Registers a save-data migration. `migration` receives the save Dictionary
## (already migrated up to `from_version - 1`) and returns the upgraded one.
## Example — v1 data that stored a quest stage on a switch:
##   register_migration(1, func(data: Dictionary) -> Dictionary:
##       data["switches"]["quest_stage"] = data["switches"].get("quest_on", false)
##       return data)
func register_migration(from_version: int, migration: Callable) -> void:
	if not _migrations.has(from_version):
		_migrations[from_version] = []
	_migrations[from_version].append(migration)


## Built-in migration 1 → 2: v2 adds `local_vars` (event-scoped variables).
## v1 saves simply load with an empty local store.
func _migrate_1_to_2(data: Dictionary) -> Dictionary:
	if not data.has("local_vars") or not data["local_vars"] is Dictionary:
		data["local_vars"] = {}
	return data


## Applies every registered migration step needed to reach SAVE_SCHEMA.
## Returns the migrated dictionary, or an empty Dictionary when the data is
## too old / malformed to migrate.
func _migrate_save_data(data: Dictionary) -> Dictionary:
	var version := int(data.get("schema", 0))
	if version <= 0:
		return {}
	if version > SAVE_SCHEMA:
		return {}  # saved by a newer runtime — refuse rather than corrupt
	if version == SAVE_SCHEMA:
		return data
	while version < SAVE_SCHEMA:
		if version < FIRST_MIGRABLE_SCHEMA:
			return {}
		for migration: Callable in _migrations.get(version, []):
			data = migration.call(data)
		if not data is Dictionary:
			return {}
		version += 1
		data["schema"] = version
	if not data.has("local_vars"):
		data["local_vars"] = {}
	return data


## Restores state saved by `save_data()`. Old saves are migrated through the
## registered chain instead of being rejected. Returns false (keeping current
## state) when the dictionary is not valid MakerEvents save data or comes
## from an unmigratable version.
func load_data(data: Dictionary) -> bool:
	if not data.has("schema"):
		return false
	for field in ["switches", "variables", "self_switches", "run_counts"]:
		if not data.has(field) or not data[field] is Dictionary:
			return false
	var migrated := _migrate_save_data(data.duplicate(true))
	if migrated.is_empty():
		return false
	switches = migrated["switches"].duplicate()
	variables = migrated["variables"].duplicate()
	_run_counts = migrated["run_counts"].duplicate()
	_self_switches = {}
	for key in migrated["self_switches"]:
		var letters: Variant = migrated["self_switches"][key]
		if letters is Array:
			_self_switches[key] = {}
			for letter in letters:
				if SELF_SWITCH_LETTERS.has(str(letter)):
					_self_switches[key][str(letter)] = true
	_local_vars = (migrated.get("local_vars", {}) as Dictionary).duplicate()
	_sync_all_to_dialogic()
	state_changed.emit()
	return true


## Which migrations a given save dictionary would need (0 = none, -1 = none
## possible). Useful for "save from v1.2.1 detected, will migrate" UIs.
func save_migration_steps(data: Dictionary) -> int:
	var version := int(data.get("schema", 0))
	if version <= 0 or version > SAVE_SCHEMA or version < FIRST_MIGRABLE_SCHEMA:
		return -1
	return SAVE_SCHEMA - version


## Fresh game: switches and variables reset to their *declared defaults*
## (MEGlobals), or false/empty when nothing is declared.
func reset() -> void:
	switches = {}
	variables = {}
	_self_switches = {}
	_run_counts = {}
	_local_vars = {}
	var globals := _load_globals_resource()
	if globals != null:
		for switch_name in globals.switches:
			switches[switch_name] = globals.get_switch_effective_default(switch_name)
		for variable_name in globals.variables:
			variables[variable_name] = globals.get_variable_effective_default(variable_name)
	state_changed.emit()


# === ACTIVE PAGE (RPG Maker MV rule) =======================================

## The first page from the *end* of the list whose conditions all match is
## active — same priority rule as RPG Maker MV (higher page wins).
## Returns { "page": MEEventPage, "index": int } or an empty Dictionary.
func resolve_active_page(pages: Array, event: Node) -> Dictionary:
	var ctx := MEContext.new(event, null, self)
	ctx.player = get_player()
	for i in range(pages.size() - 1, -1, -1):
		var page: MEEventPage = pages[i]
		if page == null:
			continue
		var all_match := true
		for condition in page.conditions:
			if condition == null:
				continue
			ctx.page = page
			if not condition.matches(ctx):
				all_match = false
				break
		if all_match:
			return {"page": page, "index": i}
	return {}


# === HANDLERS (plug & play) ================================================

## Register the implementation of a world-facing action. Signature:
## `func handler(ctx: MEContext, cmd: MECommand) -> void` (may be async).
## Built-in handler names: play_sound, play_music, stop_music, move_player,
## set_direction, move_event, transfer_player, screen_effect.
## Registering replaces any previous handler for that name.
func register_handler(action_name: String, handler: Callable) -> void:
	_handlers[action_name] = handler


func unregister_handler(action_name: String) -> void:
	_handlers.erase(action_name)


func has_handler(action_name: String) -> bool:
	return _handlers.has(action_name)


## The Callable currently registered for an action (invalid when none).
func get_handler(action_name: String) -> Callable:
	return _handlers.get(action_name, Callable())


## Called by handler-delegating commands. Skips with a clear warning when no
## handler is registered — events never crash the game.
func call_handler(action_name: String, ctx: MEContext, cmd: MECommand) -> Variant:
	var handler: Callable = _handlers.get(action_name, Callable())
	if not handler.is_valid():
		push_warning("MakerEvents: no handler registered for '%s' (%s) — skipped. Register one with MakerEvents.register_handler(\"%s\", func(ctx, cmd): ...)." % [action_name, cmd.command_name(), action_name])
		return null
	if handler.get_argument_count() < 2:
		push_warning("MakerEvents: handler '%s' must accept (ctx, cmd)." % action_name)
		return null
	return await handler.call(ctx, cmd)


# === DIALOGUE ==============================================================

## Register a custom dialogue runner: `func(timeline_path: String) -> void`
## (may be async). Overrides every built-in provider (Dialogic, Dialogue
## Manager, the built-in box) — highest priority of all.
func register_dialogue_runner(runner: Callable) -> void:
	_dialogue_runner = runner


func get_dialogue_runner() -> Callable:
	return _dialogue_runner


## Which system executes dialogue. Order under "auto": custom runner →
## Dialogic 2 → Dialogue Manager → built-in text box.
func get_dialogue_provider() -> String:
	var pinned: String = ProjectSettings.get_setting("maker_events/dialogue/provider", "auto")
	if DIALOGUE_PROVIDERS.has(pinned):
		return pinned
	return "auto"


## Human-readable name of the system that would run dialogue right now
## (useful for settings UIs and tests).
func resolve_dialogue_provider() -> String:
	if _dialogue_runner.is_valid():
		return "custom"
	match get_dialogue_provider():
		"dialogic":
			return "dialogic" if dialogic_available() else "builtin"
		"dialogue_manager":
			return "dialogue_manager" if dialogue_manager_available() else "builtin"
		_:
			if dialogic_available():
				return "dialogic"
			if dialogue_manager_available():
				return "dialogue_manager"
			return "builtin"


## True when Dialogic 2 is installed in this project.
func dialogic_available() -> bool:
	if _dialogic_ok == -1:
		_dialogic_ok = 1 if ProjectSettings.has_setting("autoload/Dialogic") else 0
	return _dialogic_ok == 1


## True when Nathan Hoad's Dialogue Manager is installed in this project.
func dialogue_manager_available() -> bool:
	if _dm_ok == -1:
		_dm_ok = 1 if ProjectSettings.has_setting("autoload/DialogueManager") else 0
	return _dm_ok == 1


## Runs a dialogue resource and waits until it finishes. Dispatches to the
## resolved provider: a registered custom runner first, then Dialogic 2,
## then Dialogue Manager, then the built-in text box (which treats the path
## as plain text). Everything is accessed dynamically, so the addon parses
## with or without either dialogue addon installed.
func run_timeline(timeline_path: String) -> void:
	if timeline_path == "":
		return
	match resolve_dialogue_provider():
		"custom":
			await _dialogue_runner.call(timeline_path)
		"dialogic":
			await _run_dialogic_timeline(timeline_path)
		"dialogue_manager":
			await _run_dm_dialogue(timeline_path)
		_:
			await _run_builtin_text(timeline_path)


# --- Provider: Dialogic 2 --------------------------------------------------

func _run_dialogic_timeline(timeline_path: String) -> void:
	var dialogic := _dialogic_node()
	if dialogic == null:
		push_warning("MakerEvents: Dialogic 2 was the resolved dialogue provider but its autoload is missing — dialogue skipped.")
		return
	_sync_all_to_dialogic(dialogic)
	dialogic.start(timeline_path)
	await dialogic.timeline_ended


func _dialogic_node() -> Node:
	if _dialogic_ok == -1:
		_dialogic_ok = 1 if get_tree().root.has_node("Dialogic") else 0
	return get_node_or_null("/root/Dialogic") if _dialogic_ok == 1 else null


# --- Provider: Dialogue Manager (Nathan Hoad) ------------------------------

func _dm_node() -> Node:
	if _dm_ok == -1:
		_dm_ok = 1 if get_tree().root.has_node("DialogueManager") else 0
	return get_node_or_null("/root/DialogueManager") if _dm_ok == 1 else null


## Runs a `.dialogue` resource through Dialogue Manager's balloon and waits
## for `dialogue_ended`. The runtime itself is passed as an extra game state,
## so dialogue conditions and mutations can call `get_switch("…")`,
## `set_switch("…")`, `get_variable("…")`, `set_variable("…")` directly:
## [codeblock]
## ~ greeting
## Elder: Welcome, traveler.
## - when get_switch("met_elder") == false
##     Elder: First time here?
## - do set_switch("met_elder", true)
## Elder: Farewell.
## [/codeblock]
func _run_dm_dialogue(resource_path: String) -> void:
	var dm := _dm_node()
	if dm == null:
		push_warning("MakerEvents: Dialogue Manager was the resolved dialogue provider but its autoload is missing — dialogue skipped.")
		return
	if not ResourceLoader.exists(resource_path):
		push_warning("MakerEvents: dialogue resource '%s' not found — skipped." % resource_path)
		return
	var resource: Resource = load(resource_path)
	var states: Array = [self]
	if ProjectSettings.get_setting("maker_events/dialogue/dm_register_context", true) and dm.has_method("register_state_context"):
		# Dialogue Manager 4: also reachable as `MakerEvents.get_switch(…)`.
		dm.register_state_context("MakerEvents", self)
	var balloon: Variant = null
	if dm.has_method("show_dialogue_balloon"):
		balloon = dm.show_dialogue_balloon(resource, "", states)
	elif dm.has_method("show_example_dialogue_balloon"):
		balloon = dm.show_example_dialogue_balloon(resource, "", states)
	else:
		push_warning("MakerEvents: this Dialogue Manager version has no balloon API — dialogue skipped.")
		return
	await dm.dialogue_ended


# --- Provider: built-in text box -------------------------------------------

## Format of a built-in dialogue file (plain text):
##   speaker: text …
##   [Do you want to open it?]
##   ( Yes ) ( No )
## Text lines show the box and wait for the accept action; a line in
## brackets starts a choice, the "( … )" lines under it list the options and
## the picked index lands in `choice_variable`.
##
## v2.0.0 localization: a line wrapped in braces — `{GREETING_KEY}` — is a
## translation key: it shows `tr(key)` (the key itself when no translation
## exists), so projects keep one dialogue file per language via Godot's
## gettext/CSV system. Applies to lines, choice prompts and options.
func _run_builtin_text(timeline_path: String) -> void:
	var raw := _builtin_text_of(timeline_path)
	if raw.strip_edges() == "":
		push_warning("MakerEvents: built-in dialogue '%s' is empty — skipped." % timeline_path)
		return
	var lines := raw.split("\n", false)
	var i := 0
	while i < lines.size():
		var trimmed: String = lines[i].strip_edges()
		if trimmed == "":
			i += 1
			continue
		if trimmed.begins_with("[") and trimmed.ends_with("]"):
			var prompt := trimmed.substr(1, trimmed.length() - 2)
			var options: Array = []
			# Each following "( … )" line adds one option; a line may also
			# pack several, e.g. "( Yes ) ( No )".
			i += 1
			while i < lines.size():
				var opt_line: String = lines[i].strip_edges()
				if opt_line.begins_with("(") and opt_line.contains(")"):
					options.append_array(_parse_option_line(opt_line))
					i += 1
				else:
					break
			await _show_builtin_choice(_maybe_tr(prompt), _maybe_tr_each(options))
			continue
		var speaker := ""
		var text := trimmed
		var colon := trimmed.find(":")
		if colon > 0:
			var head := trimmed.substr(0, colon).strip_edges()
			if head.is_valid_identifier() or head.length() <= 24:
				speaker = head
				text = trimmed.substr(colon + 1).strip_edges()
		await _show_builtin_line(_maybe_tr(text), speaker)
		i += 1


## `{KEY}` → tr(KEY); anything else returns unchanged. The key shows as-is
## when the project has no translation for it (standard Godot tr fallback).
func _maybe_tr(text: String) -> String:
	if text.begins_with("{") and text.ends_with("}") and text.length() > 2:
		return tr(text.substr(1, text.length() - 2))
	return text


func _maybe_tr_each(options: Array) -> Array:
	var out: Array = []
	for option in options:
		out.append(_maybe_tr(str(option)))
	return out


func _builtin_text_of(path: String) -> String:
	# Plain text file (.txt / raw) or a Dialogic-style resource with a "text"
	# property — everything else is read as an empty dialogue.
	if FileAccess.file_exists(path):
		return FileAccess.get_file_as_string(path)
	if ResourceLoader.exists(path):
		var res: Resource = load(path)
		if res != null and "text" in res:
			return str(res.get("text"))
	return ""


func _show_builtin_line(text: String, speaker: String) -> void:
	var layer := CanvasLayer.new()
	layer.layer = 90
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	panel.offset_left = 16.0
	panel.offset_right = -16.0
	panel.offset_bottom = -16.0
	panel.offset_top = -96.0
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	panel.add_child(margin)
	var v := VBoxContainer.new()
	margin.add_child(v)
	if speaker != "":
		var name_label := Label.new()
		name_label.text = speaker
		name_label.add_theme_font_size_override("font_size", 13)
		name_label.modulate = Color(1, 1, 1, 0.7)
		v.add_child(name_label)
	var body := Label.new()
	body.text = text
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(0, 34)
	v.add_child(body)
	var hint := Label.new()
	hint.text = "▶ %s" % get_interact_action()
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hint.modulate = Color(1, 1, 1, 0.45)
	v.add_child(hint)
	layer.add_child(panel)
	add_child(layer)
	text_started.emit(text, speaker)
	await _wait_for_accept()
	text_finished.emit(text, speaker)
	layer.queue_free()


## Shows the prompt plus a row of option buttons; stores the picked index in
## the global variable `choice_variable` (default "choice") and emits
## `choice_made`.
func _show_builtin_choice(prompt: String, options: Array) -> void:
	if options.is_empty():
		await _show_builtin_line(prompt, "")
		return
	var variable_name: String = ProjectSettings.get_setting("maker_events/dialogue/choice_variable", "choice")
	var layer := CanvasLayer.new()
	layer.layer = 90
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	panel.offset_left = 16.0
	panel.offset_right = -16.0
	panel.offset_bottom = -16.0
	panel.offset_top = -110.0
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	panel.add_child(margin)
	var v := VBoxContainer.new()
	margin.add_child(v)
	var label := Label.new()
	label.text = prompt
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(label)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	v.add_child(row)
	var picked := [ -1 ]
	for idx in options.size():
		var btn := Button.new()
		btn.text = str(options[idx])
		btn.pressed.connect(func() -> void: picked[0] = idx)
		row.add_child(btn)
	layer.add_child(panel)
	add_child(layer)
	text_started.emit(prompt, "")
	while picked[0] == -1 and is_inside_tree():
		await get_tree().process_frame
	set_variable(variable_name, picked[0])
	choice_made.emit(variable_name, picked[0])
	text_finished.emit(prompt, "")
	layer.queue_free()


func _wait_for_accept() -> void:
	# Edge-detect the pressed state ourselves: awaiting process_frame resumes
	# mid-frame, where is_action_just_pressed can already be consumed by the
	# input singleton's frame counter — held-state sampling is race-free.
	var was_down := false
	while is_inside_tree():
		await get_tree().process_frame
		var down: bool = Input.is_action_pressed("ui_accept") \
				or Input.is_action_pressed(get_interact_action()) \
				or Input.is_key_pressed(KEY_ENTER) or Input.is_key_pressed(KEY_SPACE)
		if was_down and not down:
			break  # released → accept
		was_down = down


## Splits "( Yes ) ( No )" into ["Yes", "No"] — one entry per parenthesis pair.
func _parse_option_line(line: String) -> Array:
	var out: Array = []
	var rest := line
	while rest.begins_with("(") or rest.strip_edges().begins_with("("):
		var trimmed := rest.strip_edges()
		if not trimmed.begins_with("("):
			break
		var close := trimmed.find(")")
		if close < 0:
			break
		out.append(trimmed.substr(1, close - 1).strip_edges())
		rest = trimmed.substr(close + 1)
	return out


## One-way mirror: MakerEvents state → Dialogic variables with `me_` prefix,
## so timelines can branch on `{me_gate_open}` etc. Dialogic refuses unknown
## variables, so the bridge creates them in `var_storage` on first use.
func _mirror_to_dialogic(state_name: String, value: Variant) -> void:
	if not ProjectSettings.get_setting("maker_events/dialogic/mirror_state", true):
		return
	var dialogic := _dialogic_node()
	if dialogic != null:
		_dialogic_set_var(dialogic, state_name, value)


## Pushes every switch and variable into Dialogic (called before timelines
## start and after loading a save).
func _sync_all_to_dialogic(dialogic: Node = null) -> void:
	if not ProjectSettings.get_setting("maker_events/dialogic/mirror_state", true):
		return
	if dialogic == null:
		dialogic = _dialogic_node()
	if dialogic == null:
		return
	for switch_name in switches:
		_dialogic_set_var(dialogic, str(switch_name), switches[switch_name])
	for variable_name in variables:
		_dialogic_set_var(dialogic, str(variable_name), variables[variable_name])


func _dialogic_set_var(dialogic: Node, state_name: String, value: Variant) -> void:
	var var_name := "me_" + state_name
	if dialogic.VAR.has(var_name):
		dialogic.VAR.set_variable(var_name, value)
	else:
		dialogic.VAR.var_storage[var_name] = value


# === COMMON EVENTS =========================================================

## Loads the project's common events resource (creates nothing on disk —
## returns null when the file does not exist).
func load_common_events() -> MECommonEvents:
	var path: String = ProjectSettings.get_setting("maker_events/common_events_path", "res://maker_events_common_events.tres")
	if not ResourceLoader.exists(path):
		return null
	return load(path) as MECommonEvents


func find_common_event(common_event_name: String) -> MEEventPage:
	var common := load_common_events()
	if common == null:
		return null
	return common.find_page(common_event_name)


# === PLAYER ================================================================

## Input action polled by Action Button triggers (project setting
## `maker_events/input/interact_action`, default "interact").
func get_interact_action() -> String:
	return ProjectSettings.get_setting("maker_events/input/interact_action", "interact")


var _player_override: Node = null

## Pin the player node explicitly (optional). Otherwise the first node in
## the `player` group is used.
func set_player(player: Node) -> void:
	_player_override = player


func get_player() -> Node:
	if _player_override != null and is_instance_valid(_player_override):
		return _player_override
	return get_tree().get_first_node_in_group("player")


# === INTERPRETER ===========================================================

## True while a blocking event runs (your player controller can use this to
## lock input, MV style).
func is_busy() -> bool:
	return _blocking_runs > 0


## The currently running blocking event, or null.
func get_running_event() -> Node:
	return _running_event


var _running_event: Node = null


## Runs `event`'s page once. `blocking` events lock (`is_busy()` true) and
## emit started/finished; parallel runs are silent. Returns when done.
## v2.0.0: pages with `inherits_from` run the parent page's command list
## around their own (see MEEventPage.inherits_from).
func run_page_once(event: Node, page: MEEventPage, blocking := true) -> void:
	if event == null or page == null:
		return
	var ctx := MEContext.new(event, page, self)
	ctx.player = get_player()
	if blocking:
		_blocking_runs += 1
		_running_event = event
		event_started.emit(event)
	await _run_page_with_inheritance(event, page, ctx)
	_apply_on_finish(ctx, page)
	_count_run(event, page)
	if blocking:
		_blocking_runs -= 1
		_running_event = null
		event_finished.emit(event, true)


## Runs a page honoring inheritance: the parent list first (recursively —
## chains are followed), then the page's own commands; `parent_runs_last`
## flips the order. Parent commands run in the SAME context, so self
## switches and local vars belong to the calling event.
func _run_page_with_inheritance(event: Node, page: MEEventPage, ctx: MEContext) -> void:
	var parent := _resolve_inherited_page(event, page)
	if parent != null and parent != page:
		if page.parent_runs_last:
			await run_command_list(page.commands, ctx)
			await _run_page_with_inheritance(event, parent, ctx)
		else:
			await _run_page_with_inheritance(event, parent, ctx)
			await run_command_list(page.commands, ctx)
	else:
		await run_command_list(page.commands, ctx)


## Resolves the page named by `inherits_from`: another page of the same
## event by page_name, or "common:<name>" for a common event page.
## Cycles are cut at depth 8 (a chain longer than that is a design error and
## logs once instead of hanging the game).
func _resolve_inherited_page(event: Node, page: MEEventPage, depth: int = 0) -> MEEventPage:
	if page == null or page.inherits_from == "" or depth > 8:
		if depth > 8:
			push_warning("MakerEvents: inheritance chain longer than 8 at page '%s' — cut to avoid infinite loop." % page.page_name)
		return null
	var target_name: String = page.inherits_from
	if target_name.begins_with("common:"):
		var common_page := find_common_event(target_name.substr("common:".length()))
		return common_page
	var pages: Array = event.get("pages")
	for candidate in pages:
		if candidate != null and candidate.page_name == target_name:
			return candidate
	return null


## Runs a list of commands to completion, handling label jumps inside it.
func run_command_list(cmds: Array, ctx: MEContext) -> void:
	var i := 0
	while i < cmds.size():
		var cmd: MECommand = cmds[i]
		if cmd == null:
			i += 1
			continue
		if not is_instance_valid(ctx.event) or not is_inside_tree():
			return
		ctx.jump_request = ""
		await _execute_command(cmd, ctx)
		if ctx.jump_request != "":
			var target := _find_label_index(cmds, ctx.jump_request)
			if target >= 0:
				i = target
			else:
				push_warning("MakerEvents: label '%s' not found in the current command list — jump ignored." % ctx.jump_request)
				i += 1
			continue
		i += 1


func _execute_command(cmd: MECommand, ctx: MEContext) -> void:
	await cmd.execute(ctx)


func _find_label_index(cmds: Array, label_name: String) -> int:
	for i in cmds.size():
		var cmd = cmds[i]
		if cmd is MELabelCommand and cmd.label_name == label_name:
			return i
	return -1


func _apply_on_finish(ctx: MEContext, page: MEEventPage) -> void:
	if page.on_finish_self_switch != "None" and page.on_finish_self_switch != "":
		set_self_switch(ctx.event_key(), page.on_finish_self_switch, true)
	if page.on_finish_switch != "":
		match page.on_finish_switch_mode:
			"ON":
				set_switch(page.on_finish_switch, true)
			"OFF":
				set_switch(page.on_finish_switch, false)
			"Toggle":
				set_switch(page.on_finish_switch, not get_switch(page.on_finish_switch))
