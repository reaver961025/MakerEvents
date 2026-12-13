extends Node
## MakerEvents runtime autoload.
##
## Owns the game-wide event state (global switches, variables, self
## switches, run counters), the command interpreter and the action-handler
## registry. It deliberately ships **no gameplay implementations**: every
## world-facing behaviour (sounds, movement, transfers, fades) is delegated
## to handlers your game registers, so MakerEvents never fights your code.
##
## Signals you will use most:
## - `state_changed`                — any switch/variable/self switch changed
## - `event_started(event)`         — a blocking event started running
## - `event_finished(event, done)`  — a blocking event ended
## - `custom_signal(name, args)`    — fired by the Emit Signal command
##
## Dialogue runs through Dialogic 2 when it is installed (see `run_timeline`).

signal state_changed
signal event_started(event: Node)
signal event_finished(event: Node, completed: bool)
signal page_changed(event: Node, page: Resource)
signal custom_signal(signal_name: String, args: Array)

const SAVE_SCHEMA := 1
const SELF_SWITCH_LETTERS := ["A", "B", "C", "D"]

# --- Event state -----------------------------------------------------------

## Global switches: name -> bool.
var switches: Dictionary = {}

## Global variables: name -> int.
var variables: Dictionary = {}

## Self switches: "<scene>::<event key>" -> { "A": true, ... }.
var _self_switches: Dictionary = {}

## Page run counters: "<scene>::<event key>::<page name>" -> int.
var _run_counts: Dictionary = {}

# --- Plug & play handlers --------------------------------------------------

## name -> Callable(ctx: MEContext, cmd: MECommand). Last registration wins.
var _handlers: Dictionary = {}

## Optional custom dialogue runner: Callable(timeline_path: String).
var _dialogue_runner: Callable = Callable()

## Cached Dialogic availability check.
var _dialogic_ok: int = -1  # -1 unknown, 1 yes, 0 no

## Number of currently running blocking events.
var _blocking_runs: int = 0


func _ready() -> void:
	randomize()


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
	variables[variable_name] = value
	_mirror_to_dialogic(variable_name, value)
	state_changed.emit()


func get_variable(variable_name: String) -> Variant:
	return variables.get(variable_name, 0)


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
	}


## Restores state saved by `save_data()`. Returns false (keeping current
## state) when the dictionary is not valid MakerEvents save data.
func load_data(data: Dictionary) -> bool:
	if not data.has("schema") or int(data["schema"]) != SAVE_SCHEMA:
		return false
	for field in ["switches", "variables", "self_switches", "run_counts"]:
		if not data.has(field) or not data[field] is Dictionary:
			return false
	switches = data["switches"].duplicate()
	variables = data["variables"].duplicate()
	_run_counts = data["run_counts"].duplicate()
	_self_switches = {}
	for key in data["self_switches"]:
		var letters: Variant = data["self_switches"][key]
		if letters is Array:
			_self_switches[key] = {}
			for letter in letters:
				if SELF_SWITCH_LETTERS.has(str(letter)):
					_self_switches[key][str(letter)] = true
	_sync_all_to_dialogic()
	state_changed.emit()
	return true


## Fresh game: clears all switches, variables, self switches and counters.
func reset() -> void:
	switches = {}
	variables = {}
	_self_switches = {}
	_run_counts = {}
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
## (may be async). Overrides the built-in Dialogic integration.
func register_dialogue_runner(runner: Callable) -> void:
	_dialogue_runner = runner


## Runs a Dialogic timeline and waits for `Dialogic.timeline_ended`.
## Falls back to a registered dialogue runner first (plug & play), then to
## the built-in Dialogic 2 integration, then warns and returns.
## Dialogic is accessed dynamically so the addon parses with or without it.
func run_timeline(timeline_path: String) -> void:
	if timeline_path == "":
		return
	if _dialogue_runner.is_valid():
		await _dialogue_runner.call(timeline_path)
		return
	var dialogic := _dialogic_node()
	if dialogic != null:
		_sync_all_to_dialogic(dialogic)
		dialogic.start(timeline_path)
		await dialogic.timeline_ended
		return
	push_warning("MakerEvents: dialogue requested (%s) but neither Dialogic 2 nor a custom dialogue runner is available — skipped." % timeline_path)


func _dialogic_node() -> Node:
	if _dialogic_ok == -1:
		_dialogic_ok = 1 if get_tree().root.has_node("Dialogic") else 0
	return get_node_or_null("/root/Dialogic") if _dialogic_ok == 1 else null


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
func run_page_once(event: Node, page: MEEventPage, blocking := true) -> void:
	if event == null or page == null:
		return
	var ctx := MEContext.new(event, page, self)
	ctx.player = get_player()
	if blocking:
		_blocking_runs += 1
		_running_event = event
		event_started.emit(event)
	await run_command_list(page.commands, ctx)
	_apply_on_finish(ctx, page)
	_count_run(event, page)
	if blocking:
		_blocking_runs -= 1
		_running_event = null
		event_finished.emit(event, true)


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
