# MakerEvents — Agent API reference (GDScript)

`MEAgentAPI` (`addons/maker_events/api/me_agent_api.gd`) is the typed facade
external tools use to inspect and edit a project. The MCP server and the
JSON-lines bridge are thin wrappers around it; you can also call it
straight from GDScript (CI checks, custom tooling, editor plugins).

All mutating methods return the same envelope, so callers never need
try/catch:

```gdscript
{ "ok": bool, "error": String /* only when ok == false */, ...result }
```

## Construction

```gdscript
var api := MEAgentAPI.new()          # finds the MakerEvents autoload lazily
var api := MEAgentAPI.new(my_node)   # or pass the runtime explicitly
```

In `godot --headless --script` sessions there is no autoload; the API still
works for everything that reads project files (runtime state calls simply
report empty values).

## Methods

### Inspection

- `get_status() -> Dictionary` — versions, dialogue addon availability,
  resolved dialogue provider, default handlers flag, key paths.
- `list_scenes() -> Dictionary` — every scene with MEEvent nodes.
- `get_scene(path: String) -> Dictionary` — full event/page/command description.
- `describe_event(event: Node) -> Dictionary` — same, for a live node.
- `describe_page(page: MEEventPage) -> Dictionary` — trigger, conditions,
  command summaries, on-finish settings.
- `list_commands() -> Dictionary` — the installed command classes with
  `parameters` (name, type, default, enum hints) for building specs.
- `list_conditions() -> Dictionary` — the condition classes, same shape.
- `validate_scene(path: String) -> Dictionary` — structural lint; returns
  `issues: Array[String]` and `issue_count`.

### Switches & variables

- `list_globals() -> Dictionary` — database names + runtime values.
- `upsert_global(kind: String, name: String, value: Variant = null) -> Dictionary`
  — `kind` is `"switch"` (bool) or `"variable"`; registers idempotently,
  creates the `.tres` when missing, optionally sets the value.
- `delete_global(kind: String, name: String) -> Dictionary`

### Common events

- `list_common_events() -> Dictionary`
- `create_common_event(name: String, commands: Array = [], trigger: String = "Action Button") -> Dictionary`
  — `commands` is an array of specs:
  `{ "class": "MEShowTimelineCommand", "parameters": { "timeline_path": "res://dialogic/timelines/x.dtl" } }`

### Scene editing

- `create_event(scene_path: String, event_id: String = "", position: Variant = null) -> Dictionary`
  — adds an `MEEvent` node (position `{x, y}` or `Vector2`) and saves the
  scene through `PackedScene.pack()` + `ResourceSaver`. Repacking keeps
  every other node intact; review the diff before committing, as node
  property order may be normalized.

### Dialogue files

- `list_timelines() -> Dictionary`
- `read_timeline(path: String) -> Dictionary` — `{ ok, path, text }`
- `write_timeline(path: String, text: String) -> Dictionary` — accepts
  `.dtl` (Dialogic 2), `.txt` (built-in text box) and `.dialogue`
  (Dialogue Manager); creates directories as needed.

### Runtime state

- `get_runtime() -> Node` — the autoload, when one is in the tree.
- Directly through the runtime once you have it:
  `get_switch/set_switch/get_variable/set_variable/run_page_once/...`
  (see the class docs on the `MakerEvents` autoload).

## Command spec parameters (quick table)

Classes and their most useful `parameters` keys — full list with types and
defaults via `list_commands()`:

| Class | Parameters |
| --- | --- |
| `MEShowTimelineCommand` | `timeline_path`, `wait_for_end` |
| `MESwitchCommand` | `switch_name`, `mode` (ON/OFF/Toggle) |
| `MESelfSwitchCommand` | `self_switch` (A–D), `mode` |
| `MEVariableCommand` | `variable_name`, `op` (= += -= *= /= %=), `source` (Value/Variable/Random), `value`, `operand_variable`, `random_min/max` |
| `MEIfCommand` | `condition` (nested spec), `then_commands`, `else_commands` |
| `MELabelCommand` / `MEJumpLabelCommand` | `label_name` |
| `MEWaitCommand` | `seconds` |
| `MEPlaySoundCommand` | `stream` (path), `volume_db`, `pitch`, `bus`, `wait_for_end` |
| `MEPlayMusicCommand` / `MEStopMusicCommand` | `stream`, `fade`, `wait_for_end` |
| `MEMovePlayerCommand` / `MEMoveEventCommand` | `target_position` `{x,y}`, `teleport`, `facing`, `target_path` (event only), `wait_for_end` |
| `MESetDirectionCommand` | `target`, `target_path`, `direction` |
| `METransferPlayerCommand` | `scene_path`, `spawn_point`, `facing`, `use_fade`, `fade_time` |
| `MEScreenCommand` | `effect` (0–3), `color`, `duration`, `strength`, `wait_for_end` |
| `MECallCommonEventCommand` | `common_event` (name) |
| `MECallMethodCommand` | `target`, `target_path`, `method`, `arguments` |
| `MEEmitSignalCommand` | `signal_name`, `arguments` |
| `MECommentCommand` | `text` |

Enum-typed int parameters (`op`, `effect`, `target`…) match the enums in
each command's source file.

## JSON-lines bridge protocol

`me_mcp_bridge.gd` reads one JSON object per stdin line and answers with
one JSON line on stdout (engine noise goes to stderr):

```json
{"id": "1", "method": "get_status", "params": {}}
{"id": "1", "ok": true, "result": {"ok": true, "version": "1.2.0", …}}
```

Methods mirror the API 1:1; `list_methods` enumerates them and
`{"method": "shutdown"}` exits the process. The bridge prints
`{"bridge_ready": true}` first — wait for it before pipelining requests.

## Testing

- `tests/compile_check.gd` — every script parses and instantiates.
- `tests/runtime_test.tscn` — runtime behaviour, including default
  handlers and the built-in dialogue box.
- The MCP layer is exercised end-to-end by driving `mcp_server.py` over
  stdio (handshake, 16 tools, error paths) against a real headless Godot.
