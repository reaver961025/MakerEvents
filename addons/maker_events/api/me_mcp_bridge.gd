extends SceneTree
## JSON-lines bridge for external tools: reads one request per line on stdin,
## executes it against MEAgentAPI and answers with one JSON line on stdout.
##
## Usage (headless, from the project root):
##   godot --headless --path <project> --script res://addons/maker_events/api/me_mcp_bridge.gd
##
## Protocol — request:  {"id": "1", "method": "get_status", "params": {}}
##           response: {"id": "1", "ok": true, "result": {...}}
##           error:    {"id": "1", "ok": false, "error": "..."}
##
## The first line printed is {"bridge_ready": true} so clients can wait for
## readiness before sending. Engine noise goes to stderr via print_err;
## stdout stays pure JSON-lines. {"method": "shutdown"} quits cleanly.

const API_SCRIPT := preload("res://addons/maker_events/api/me_agent_api.gd")

var _api: RefCounted = null
var _commands := {}  # method name -> Callable(params: Dictionary) -> Dictionary
var _stop := false


func _init() -> void:
	# The autoload is not in the tree yet during _init; MEAgentAPI resolves
	# it lazily, so pass null and let it look things up on demand.
	_api = API_SCRIPT.new(null)
	_register_methods()
	_emit({"bridge_ready": true})


func _process(_delta: float) -> bool:
	# OS.read_string_from_stdin blocks until a full line arrives, which is
	# exactly the request/response cadence the bridge needs.
	var line: String = OS.read_string_from_stdin()
	if line.strip_edges() != "":
		_handle_line(line)
	return _stop


func _handle_line(line: String) -> void:
	var request: Variant = JSON.parse_string(line)
	if not request is Dictionary:
		_emit({"id": null, "ok": false, "error": "request must be a JSON object"})
		return
	var id: Variant = request.get("id", null)
	var method: String = str(request.get("method", ""))
	var params: Dictionary = request.get("params", {})
	if method == "shutdown":
		_emit({"id": id, "ok": true, "result": {"bye": true}})
		_stop = true
		return
	if not _commands.has(method):
		_emit({"id": id, "ok": false, "error": "unknown method '%s' — see list_methods" % method})
		return
	var result: Variant = null
	var failed := false
	var error_text := ""
	# Errors inside the API never kill the bridge; they become responses.
	var callable: Callable = _commands[method]
	var returned: Variant = callable.call(params)
	if returned is Dictionary and returned.get("ok", true) == false:
		failed = true
		error_text = str(returned.get("error", "unknown error"))
	result = returned
	_emit({"id": id, "ok": not failed, "result": result, "error": error_text if failed else ""})


func _emit(payload: Dictionary) -> void:
	# Keep stdout pure: strip Godot's print prefix by using OS stdout.
	var text := JSON.stringify(payload)
	print(text)


func _register_methods() -> void:
	# Inspection
	_commands["get_status"] = func(_p): return _api.get_status()
	_commands["list_methods"] = func(_p): return {"ok": true, "methods": _commands.keys()}
	_commands["list_scenes"] = func(_p): return _api.list_scenes()
	_commands["get_scene"] = func(p): return _api.get_scene(str(p.get("path", "")))
	_commands["list_commands"] = func(_p): return _api.list_commands()
	_commands["list_conditions"] = func(_p): return _api.list_conditions()
	# Switches & variables
	_commands["list_globals"] = func(_p): return _api.list_globals()
	_commands["upsert_global"] = func(p): return _api.upsert_global(
			str(p.get("kind", "")), str(p.get("name", "")), p.get("value", null))
	_commands["delete_global"] = func(p): return _api.delete_global(
			str(p.get("kind", "")), str(p.get("name", "")))
	# Common events
	_commands["list_common_events"] = func(_p): return _api.list_common_events()
	_commands["create_common_event"] = func(p): return _api.create_common_event(
			str(p.get("name", "")), p.get("commands", []), str(p.get("trigger", "Action Button")))
	# Events
	_commands["create_event"] = func(p): return _api.create_event(
			str(p.get("scene_path", "")), str(p.get("event_id", "")), p.get("position", null))
	# Timelines / dialogue files
	_commands["list_timelines"] = func(_p): return _api.list_timelines()
	_commands["read_timeline"] = func(p): return _api.read_timeline(str(p.get("path", "")))
	_commands["write_timeline"] = func(p): return _api.write_timeline(
			str(p.get("path", "")), str(p.get("text", "")))
	# Validation
	_commands["validate_scene"] = func(p): return _api.validate_scene(str(p.get("path", "")))
	# Runtime state (test-oriented)
	_commands["get_state"] = func(_p): return {"ok": true,
			"switches": _api.runtime.switches if _api.runtime != null else {},
			"variables": _api.runtime.variables if _api.runtime != null else {}}
