# MakerEvents — Agent API reference (`MEAgentAPI`)

`addons/maker_events/api/me_agent_api.gd` (`class_name MEAgentAPI`) is the
single object external tools use to inspect and edit a project's MakerEvents
data: events, pages, commands (nested If branches included), conditions,
common events, the switches/variables database, dialogue files, scene
validation and the live runtime state.

It is designed to be the integration point for **any** external MCP server
or tool: drive it from GDScript and JSON-encode the results — no bridge or
server ships with the addon.

## Construction

```gdscript
var api := MakerEvents.agent       # stable instance on the autoload
var api := MEAgentAPI.new()        # standalone (resolves the autoload lazily)
var api := MEAgentAPI.new(my_node) # explicit runtime reference
```

In `godot --headless` runs started with `--script` the autoload is **not**
loaded: every file-based method (scenes, common events, globals database,
dialogue files, validation) still works, while live-state methods
(`get_state`, `start_event`, …) return a clear `ok: false` envelope. Run a
scene instead when you need live state.

## Envelope

Every mutating/reading method returns:

```gdscript
{ "ok": true,  ...result fields }
{ "ok": false, "error": "human readable reason" }
```

## Command & condition specs

Authoring methods take specs — plain dictionaries discoverable through
`list_commands()` / `list_conditions()`:

```gdscript
{"class": "MESwitchCommand", "parameters": {"switch_name": "chest_opened", "mode": "ON"}}
```

- Nested branches: `MEIfCommand` accepts `"then"` / `"else"` arrays of
  command specs, and its `"condition"` is a condition spec:
  ```gdscript
  {"class": "MEIfCommand", "parameters": {
      "condition": {"class": "MESwitchCondition", "parameters": {"switch_name": "met_elder", "expected": true}},
      "then": [{"class": "MEShowTimelineCommand", "parameters": {"timeline_path": "res://dialogic/timelines/hello.dtl"}}],
  }}
  ```
- Values are coerced from JSON shapes: `{x, y}` → `Vector2`,
  `"#rrggbb"` → `Color`, strings → resources/`NodePath`s, enum **names**
  (`"OFF"`) or ints for hinted enums, booleans from `"true"/"false"`.
  Unknown parameters are rejected with a clear error.

## Methods

### Status & schema
- `get_status() -> Dictionary` — versions, dialogue addon availability,
  resolved dialogue provider, default handlers flag, key paths.
- `list_commands() -> Dictionary` — every command class with `parameters`
  (name, type, default, enum hints).
- `list_conditions() -> Dictionary` — every condition class, same shape.

### Scenes & events (read)
- `list_scenes()` — scenes containing `MEEvent` nodes.
- `get_scene(path)` — full description of every event in the scene.
- `get_event(scene_path, event_ref)` — one event by `event_id` **or** node
  name; pages include triggers, conditions and full command parameters.
- `describe_event(event)` / `describe_page(page)` / `describe_command(cmd)`
  — the same shapes for live nodes.

### Scenes & events (write)
All write methods save the scene through `PackedScene.pack()` +
`ResourceSaver` (the editor's own serializers — never text surgery). Review
diffs before committing; property order may be normalized.
- `create_event(scene_path, event_id := "", position := null)` — adds an
  `MEEvent` node; duplicate ids are rejected.
- `delete_event(scene_path, event_ref)`
- `set_event(scene_path, event_ref, props)` — `event_id`, `position {x, y}`.
- `add_page(scene_path, event_ref, props)` — `page_name`, `trigger`
  (name or int), `through`, `on_finish_self_switch` (None/A–D),
  `on_finish_switch`, `on_finish_switch_mode` (ON/OFF/Toggle). Returns
  `page_index`.
- `remove_page(scene_path, event_ref, page_index)`
- `set_page(scene_path, event_ref, page_index, props)`
- `add_command(scene_path, event_ref, page_index, spec, position := -1)`
  — returns the insert `index`.
- `update_command(scene_path, event_ref, page_index, command_index, params)`
  — partial update; `"then"`/`"else"` spec arrays replace whole branches.
- `remove_command(...)`, `move_command(..., from_index, to_index)`
- `add_condition(scene_path, event_ref, page_index, spec, position := -1)`,
  `remove_condition(..., condition_index)`

Out-of-range indices and invalid enum values return `ok: false` errors.

**Command indexing contract** (v2.1.1): `command_index`, `position`,
`from_index`/`to_index` are **top-level** — branch depth does not count.
The contents of a branch are edited by rewriting the If's `"then"`/`"else"`
spec arrays through `update_command`/`update_common_command` (partial update:
any key you omit stays untouched), which `describe_command` reports back as
`then`/`else` description arrays. `import_event` reuses the source node's
name for the imported node, uniquified (`Chest_2`, `Chest_3`, …) so the
packed scene never drops a duplicate.

### Common events
- `list_common_events()`, `get_common_event(name)` (full detail)
- `create_common_event(name, commands := [], trigger := "Action Button")`
- `delete_common_event(name, force := false)` — **v2**: refuses while callers
  exist (returns the usage list), `force=true` orphans them deliberately.
- `rename_common_event(old_name, new_name)` — **v2**: also refactors every
  `MECallCommonEventCommand` in the project (the 1.2.x rename broke them).
- `add_common_command(name, spec, position := -1)`,
  `update_common_command(name, command_index, params)`,
  `remove_common_command(name, command_index)`,
  `move_common_command(name, from_index, to_index)`

The file is the project setting `maker_events/common_events_path`; it is
created on first write.

### Find usages / rename / event identity (v2.0.0)
- `find_usages(kind, name)` — every reference to a switch, variable or
  common event across scenes and common-event bodies (nested If branches
  and page on-finish hooks included). Shape per row:
  `{scene, event, event_id, page, page_index, item_index, class, property, value, label}`.
- `rename_global(kind, old_name, new_name)` — one-call project-wide refactor
  (declaration + every referencing command/condition/page).
- `rename_event_id(scene_path, event_ref, new_id)` — renames the id in the
  scene file **and migrates the saved state** (self switches, run counters,
  local vars) so player progress survives the rename.
- `migrate_event_state(old_id, new_id)` — state migration alone (runtime
  session required).

### Switches & variables (database)
- `list_globals()` — declared names with per-entry metadata (`type`,
  `default`, `category`) + current runtime values.
- `upsert_global(kind, name, value := null, type := "any",
  default_value := null, category := "")` — idempotent; creates the `.tres`
  when missing; variables accept a declared type
  (`int`/`float`/`string`/`bool`/`Vector2`/`any`).
- `set_global_meta(kind, name, {type?, default?, category?})` — metadata-only
  update (never touches references or live values).
- `delete_global(kind, name, force := false)` — **v2**: refuses while the name
  is referenced (returns the usage list); `force=true` deletes anyway and
  reports the orphaned references.

### Runtime state (needs the autoload)
- `get_state()` — full `save_data()` snapshot + `busy`.
- `set_switch` / `get_switch` / `set_variable` / `get_variable`
- `reset_state()`
- `start_event(event_ref)` — triggers an event of the **current scene** like
  an Action Button press; poll `get_state().busy` until it finishes.

### Dialogue files
- `list_timelines()` — `.dtl` files under `res://dialogic/timelines/`.
- `read_timeline(path)` — `{ok, path, text}`.
- `write_timeline(path, text)` — `.dtl` (Dialogic 2), `.txt` (built-in text
  box) or `.dialogue` (Dialogue Manager); `res://` only, directories created.

### Validation
- `validate_scene(path)` — structural lint: empty `event_id`s, null
  pages/commands/conditions, automatic pages without an escape switch.
  Returns `issues: Array[String]` + `issue_count`.
- `validate_project()` — **v2**: whole-project lint — every scene's structural
  issues plus database-vs-usage mismatches: used-but-undeclared names
  (typos), declared-but-unused names and calls to missing common events.

### Batch / diff / portability (v2.0.0)
- `batch(operations)` — atomic multi-edit: `[{op, args | kwargs}, …]` run in
  order; a failure rolls back (file fingerprints taken up front) and the
  envelope reports the failing op and what was restored.
- `watched_paths()`, `snapshot_files()` — the files a batch watches and
  `{path, exists, hash}` snapshots for before/after diffs.
- `export_event(scene_path, event_ref)` — full event (pages, commands,
  conditions, nested branches) as a JSON-friendly dictionary.
- `import_event(scene_path, payload, position := null)` — adds it as a new
  event; duplicate `event_id`s are refused.

## Testing

```bash
godot --headless --path . --script res://tests/compile_check.gd   # 93 checks
godot --headless --path . res://tests/runtime_test.tscn           # 71 checks
godot --headless --path . res://tests/agent_api_test.tscn         # 137 checks
```

`tests/agent_api_test.gd` exercises the whole surface against real files in
`user://` (schema discovery, scene/event/page/command/condition CRUD,
common events incl. nested If specs, globals, dialogue round-trips, state
and a live event run).
