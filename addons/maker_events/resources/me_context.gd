@tool
class_name MEContext
extends RefCounted
## Execution context passed to every command while an event page runs.
##
## Commands and handlers receive this object; it exposes the running event,
## the active page, the player node and shortcuts to the runtime state.
## Games may also stash temporary values in [member vars] for the duration
## of the event (cleared when the event ends).

## The event node that started this run.
var event: Node = null

## The page whose command list is running.
var page: Resource = null

## The `MakerEvents` runtime autoload instance.
var runtime: Node = null

## The player node, resolved through the runtime (the `player` group by default).
var player: Node = null

## Temporary scratch space shared by all commands of this run.
var vars: Dictionary = {}

## Set by a `MEJumpLabelCommand`; the interpreter consumes and clears it.
var jump_request: String = ""


func _init(p_event: Node = null, p_page: Resource = null, p_runtime: Node = null) -> void:
	event = p_event
	page = p_page
	runtime = p_runtime


## The scene the event belongs to.
func scene_root() -> Node:
	if event == null:
		return null
	return event.get_tree().current_scene


# --- State shortcuts -------------------------------------------------------

func get_switch(switch_name: String) -> bool:
	return runtime.get_switch(switch_name)


func set_switch(switch_name: String, value: bool) -> void:
	runtime.set_switch(switch_name, value)


func get_self_switch(letter: String) -> bool:
	return runtime.get_self_switch(event_key(), letter)


func set_self_switch(letter: String, value: bool) -> void:
	runtime.set_self_switch(event_key(), letter, value)


func get_variable(variable_name: String) -> Variant:
	return runtime.get_variable(variable_name)


func set_variable(variable_name: String, value: Variant) -> void:
	runtime.set_variable(variable_name, value)


## Event-scoped ("local") variable of *this* event. Falls back to `fallback`
## when never set; mirrors the runtime's local-var store.
func get_local_var(local_name: String, fallback: Variant = null) -> Variant:
	return runtime.get_local_var(event_key(), local_name, fallback)


func set_local_var(local_name: String, value: Variant) -> void:
	runtime.set_local_var(event_key(), local_name, value)


## Stable key identifying this event (scene path + event id / node name),
## used for self switches and run counters.
func event_key() -> String:
	if event != null and runtime != null:
		return runtime.event_key(event)
	return ""
