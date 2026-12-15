# MakerEvents — MCP server (AI agent integration)

MakerEvents ships a **Model Context Protocol (MCP) server** so an AI agent
(Claude, Cursor, or any MCP client) can read and edit your project's events
directly: inspect scenes, create events and common events, manage switches
and variables, write dialogue files and validate scenes — without you
transcribing anything by hand.

```
┌──────────────┐  JSON-RPC 2.0   ┌────────────────┐  JSON-lines   ┌───────────────┐
│  MCP client  │ ◄─────────────► │ mcp_server.py  │ ◄───────────► │ godot headless │
│  (AI agent)  │    (stdio)      │  (stdlib only)  │  (stdin/out)  │  + MEAgentAPI │
└──────────────┘                 └────────────────┘                └───────────────┘
```

- `addons/maker_events/api/mcp_server.py` — the MCP server. **Zero
  dependencies** (Python 3.10+ standard library only). Speaks JSON-RPC 2.0
  over stdio, as the MCP specification requires.
- `addons/maker_events/api/me_mcp_bridge.gd` — runs inside
  `godot --headless`, executes one JSON request per stdin line and prints
  one JSON response line.
- `addons/maker_events/api/me_agent_api.gd` (`MEAgentAPI`) — the typed
  facade over the project: scanning, CRUD, validation. Also usable directly
  from GDScript (tests, tooling).

Every tool call spawns a fresh headless Godot with the bridge, serves the
one request and exits — stateless per call, like a CLI. No daemon, no port,
no project file locking; you can keep the editor open.

## Setup

### Claude Desktop / Claude Code

`claude_desktop_config.json` (or `.mcp.json` for Claude Code):

```json
{
  "mcpServers": {
    "makerevents": {
      "command": "python3",
      "args": [
        "/absolute/path/to/addons/maker_events/api/mcp_server.py",
        "--project", "/absolute/path/to/your/godot/project"
      ]
    }
  }
}
```

### Cursor / any MCP client

Same shape; add `"env": {}` if your client requires the key. Point `--godot`
at the binary when it is not on `PATH`:

```json
{
  "mcpServers": {
    "makerevents": {
      "command": "python3",
      "args": [
        "/abs/path/addons/maker_events/api/mcp_server.py",
        "--project", "/abs/godot/project",
        "--godot", "/usr/local/bin/godot"
      ]
    }
  }
}
```

### From the terminal (no MCP client)

The bridge is directly scriptable — handy for CI checks:

```bash
printf '{"id":"1","method":"validate_scene","params":{"path":"res://levels/forest.tscn"}}\n{"id":"bye","method":"shutdown"}\n' \
  | godot --headless --path . --script res://addons/maker_events/api/me_mcp_bridge.gd
```

## Tools

| Tool | What it does |
| --- | --- |
| `get_status` | Snapshot: addon/Godot versions, which dialogue addons are installed, resolved dialogue provider, default handlers flag, key paths. |
| `list_scenes` | All scenes containing `MEEvent` nodes (node name, event_id, page count). |
| `get_scene` | One scene in depth: every event's pages with triggers, conditions and per-command summaries. |
| `list_commands` | The 20 installed command classes with parameters and defaults — call before building command specs. |
| `list_conditions` | The 4 condition classes with parameters. |
| `list_globals` | The switch/variable database + current runtime values. |
| `upsert_global` | Register (idempotent) and optionally set a switch or variable. |
| `delete_global` | Remove a name from the database. |
| `list_common_events` | Common events with command summaries. |
| `create_common_event` | Create one from a command spec list. |
| `create_event` | Add an `MEEvent` node to a scene file and save it. |
| `list_timelines` | Dialogue files under `res://dialogic/timelines/`. |
| `read_timeline` / `write_timeline` | Read/write `.dtl` (Dialogic), `.txt` (built-in box) or `.dialogue` (Dialogue Manager) files. |
| `validate_scene` | Lint: empty event_ids, null pages/commands, autorun pages without an escape switch. |
| `get_state` | Live switch/variable values of the bridge session. |

### Example: agent builds a chest event

The agent would chain calls like this:

```json
{"name": "write_timeline", "arguments": {"path": "res://dialogic/timelines/chest_2.dtl",
 "text": "join default\nNarrator: The lid creaks open…\n"}}
{"name": "upsert_global", "arguments": {"kind": "switch", "name": "chest_2_open"}}
{"name": "create_event", "arguments": {"scene_path": "res://levels/ruins.tscn",
 "event_id": "ev_chest_2", "position": {"x": 320, "y": 180}}}
```

…then fill the event's page by hand in the editor, or through
`create_common_event` + the `Call Common Event` command.

### Error model

Tool failures (missing scene, duplicate name, unknown command class) come
back as normal tool results with `isError: true` and a human-readable
reason — the agent can read them and correct itself. Protocol-level errors
(unknown tool, malformed JSON) are JSON-RPC errors.

## Testing

- `tests/test_mcp_e2e.py` drives the whole stack exactly like a real MCP
  client (initialize → tools/list → 16 tool round-trips → error paths)
  against a live headless Godot — 52 checks, 0 failures expected:

  ```bash
  ME_GODOT=/path/to/godot python3 tests/test_mcp_e2e.py
  # (ME_PROJECT overrides the project dir; defaults to the repo root)
  ```
- `godot --headless --path . --script res://tests/compile_check.gd` and
  `godot --headless --path . res://tests/runtime_test.tscn` cover the
  runtime itself.

## Data safety

- Every mutating call goes through Godot's own serializers
  (`ResourceSaver`, `PackedScene.pack`), the same code paths the editor
  uses — never regex surgery on `.tscn` text.
- Calls never touch your `project.godot`, save files or user data.
- The server only accepts the methods listed above; it runs no shell
  commands and evaluates no game code beyond MakerEvents' own resources.

## Recipes

**"Which events does the forest map have?"** → `get_scene`
`{"path": "res://levels/forest.tscn"}` — pages, conditions and command
summaries come back as JSON.

**"Lint my events before commit"** → `validate_scene` on each scene; a
non-zero `issue_count` fails the CI step.

**"Create a quest flag both my game and dialogues can read"** →
`upsert_global {"kind": "switch", "name": "met_elder", "value": false}`;
Dialogic timelines then branch on `{me_met_elder}` and Dialogue Manager
conditions can call `MakerEvents.get_switch("met_elder")`.
