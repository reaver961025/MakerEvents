# Changelog

## 2.1.1 — 2026-12-17

Hotfix release for the Agent API, plus real editor screenshots for the 2.1.0
UI. 340 headless checks pass (98 compile + 71 runtime + 137 agent API +
28 visual timeline + 6 panel smoke) on Godot 4.7.2 — the agent battery now
runs **complete**: a silent runtime crash had been aborting its common-events
section in every earlier run, hiding two real bugs.

### Fixed — Agent API

- **`export_event`/`import_event` round-trip with If commands**: the export
  embedded live command objects for `then_commands`/`else_commands` (import
  rejected them: "command spec must be a Dictionary") and described an
  embedded condition as its `resource_path`, which is empty for sub-resources.
  Branches now travel as `then`/`else` description arrays and the condition
  as a `{class, parameters}` spec — the same shape `add_command` accepts.
- **`import_event` silent data loss**: the imported node reused the source
  node's name; a name collision made `PackedScene.pack` silently drop the
  duplicate and the save "succeeded" without the event. Names are now
  uniquified (`Chest_2`, `Chest_3`, …), mirroring `create_event`.
- Editor screenshots regenerated (`me_screenshot_hook.gd` updated to the
  2.1.0 visual timeline API); the demo chest now ends with an embedded If
  that opens the gate, so the demo is completable end-to-end.

### Agent API contract, now documented

- Command indices are **top-level** (`update_command(..., 1)` addresses the
  second top-level command; branch depth does not count).
- Branch content is edited by rewriting the If's `then`/`else` arrays through
  `update_command`/`update_common_command` — verified by a new battery check.

## 2.1.0 — 2026-12-17

The **Dialogic 2 UI release**: the command list becomes a visual timeline of
reorderable widget cards, with If/Else branches rendered as embedded blocks —
the same editing experience Dialogic 2 gives its timelines, applied to RPG
Maker events. 325 headless checks pass (98 compile + 71 runtime + 122 agent
API + 28 visual timeline + 6 panel smoke) on Godot 4.7.2.

### Visual command timeline (Dialogic 2 style)

- **`MECommandBlock`** — every command is a card: category-tinted icon square,
  live `summary()` header, and a foldable parameter body built lazily on
  first unfold (double-click or the fold arrow). The body hosts the same
  property editors as the Parameters panel.
- **`MEBranchEnd`** — each If branch closes with an "end" marker bound to
  its parent card (Dialogic's BranchEnd), and branch children are indented
  one level: If → then children → END THEN → else children → END ELSE.
- **`METimelineArea`** — Dialogic's manual drag & drop, cloned: press a
  card to arm, move >6px to drag, and the area tracks the drop index from
  the mouse Y against card midpoints while drawing the accent drop line and
  the category-colored branch connectors (from an If card's icon down to
  its end marker). Extra scroll space is appended below long lists so
  dropping at the very end is always possible.
- **`MECommandSidebar`** — the Dialogic event-button sidebar: one button
  per command class, grouped into collapsible category sections, tinted
  with the category color on the left border. Click inserts after the
  selection; dragging a button onto the timeline inserts at the drop
  position (the area resolves which list — page / then / else — the drop
  lands in).
- **`MEVisualTimeline`** — the orchestrator: multi-select (Ctrl-click),
  drag-to-reorder with whole-If-subtree integrity (selected children of a
  selected If travel inside it), duplicate/delete/move-up/move-down all
  undoable through the editor's EditorUndoRedoManager.

### Editor integration

- The event editor's center column is now the visual timeline; the classic
  command picker stays available as "+ Add Command…" for MV die-hards, and
  the sidebar can be collapsed with the new "»" toolbar toggle.
- The legacy Tree-based command list (and its custom drawing) is gone —
  one code path, one look.
- Structural operations (add/duplicate/delete/move/drop) run through the
  timeline's single `_commit_list_change` undoable path.

### Tests

New `tests/visual_timeline_test.tscn` (28 checks) exercises the widgets
headlessly: card construction and folding, embedded branch fill order and
indentation, branch-end binding, insert-after-selection, duplicate/delete,
visual-to-list index translation for moves, drop-target resolution into
branches, and the sidebar's class discovery/grouping. New
`tests/panel_smoke_test.gd` (6 checks) instantiates the full editor panel
and opens a real event through it.

```bash
godot --headless --path . --script res://tests/compile_check.gd      # 98
godot --headless --path . res://tests/runtime_test.tscn              # 71
godot --headless --path . res://tests/agent_api_test.tscn            # 122
godot --headless --path . res://tests/visual_timeline_test.tscn       # 28
godot --headless --path . --script res://tests/panel_smoke_test.gd    # 6
```

## 2.0.0 — 2026-12-16

The **anti-RPG-Maker release**: every silent foot-gun the 1.x series (and
RPG Maker MV/MZ itself) allowed is now guarded, typed or refactored, in one
breaking-free upgrade. 286 headless checks (93 compile + 71 runtime + 122
agent API) pass on Godot 4.7.

### The two headline fixes

- **Renaming no longer breaks anything.** v1.2.x identified switches,
  variables and common events by name but had no rename operation —
  renaming a common event from the editor silently broke every
  `MECallCommonEventCommand` pointing at it. v2.0.0 ships
  `MEProjectIndex`, a project-wide reference index:
  - `find_usages(kind, name)` — every command, condition, page on-finish
    hook and common-event body referencing a switch, variable or common
    event, nested If branches included;
  - `rename_global` / `rename_common_event` — one-call refactor that
    updates the declaration **and** every reference in every scene and
    common event (used by both the Agent API and the editor UI);
  - `delete_global` / `delete_common_event` — refuse while references
    exist (force=true overrides and reports the orphans);
  - `rename_event_id(scene, ref, new_id)` — renames the event **and
    migrates its saved state** (self switches, run counters, local vars),
    so renaming no longer wipes player progress.
- **Variables are typed.** The database declares `int` / `float` /
  `string` / `bool` / `Vector2` / `any` per variable, plus a default value
  and a category. `reset()` restores declared defaults, writes coerce to
  the declared type, and undeclared names keep exact v1.2.x semantics
  (`any`, default 0) — nothing breaks, everything becomes checkable.
  `validate_project()` reports used-but-undeclared names (typos),
  declared-but-unused names and calls to missing common events.

### New commands (28 total)

`Show Choices` (with cancel branch), `Input Number`, `Input Name`,
`Show Picture`, `Hide Picture`, `Tint Screen` (persistent, with clear),
`Wait for Input`, `Set Local Var`. All ship with default handlers
(overridable via `register_handler` like the rest).

### Composition

- **Event-scoped local variables** — per-NPC state without polluting the
  global database; saved with the runtime state.
- **Page inheritance** — a page can `inherits_from` another page of the
  event (or `common:<name>`) and run its list before/after its own
  commands (`parent_runs_last`); chains up to 8 deep, same context.
- **Parametrized common events** — `Call Common Event` takes `arguments`
  (readable as `ctx.vars["arg0"]`, `ctx.vars["args"]`) and a
  `return_variable` that captures `ctx.vars["return"]`.
- **Localization hook** — built-in dialogue lines wrapped in `{KEY}`
  resolve through `tr()` (prompts and options included).

### Save system

Schema 2 with **registered migrations**: v1.2.x saves load through the
chain instead of being rejected (`register_migration(from, fn)` for
game-specific steps); saves from newer schemas are refused, never
corrupted.

### Agent API (MEAgentAPI)

- `find_usages`, `rename_global`, `rename_common_event` (refactor),
  `rename_event_id`, `migrate_event_state`, `set_global_meta`,
  `validate_project`;
- **`batch(ops)`** — atomic multi-operation edits with rollback on
  failure and per-file fingerprints (`snapshot_files()`, `watched_paths()`);
- **`export_event` / `import_event`** — JSON round-trip of whole events
  between projects (duplicate event_ids are refused);
- `upsert_global` now takes `type` / `default_value` / `category`;
  `list_globals` reports per-entry metadata.

### Editor

The globals tab rebuilds on v2: renames refactor the project (with a
report of how many references moved), deletions confirm against real
usage counts, variables show their type, and categories render as folder
headers. Common-event renames in the event editor refactor callers too.
`MEEditorUtil.notify()` / `confirm_dialog()` provide the feedback UI.

### Compatibility

- `.tres` files from 1.2.x load as-is (name arrays unchanged); metadata
  is additive.
- Saves from 1.2.x migrate automatically; `save_data()["schema"]` is 2.
- The runtime's undeclared-variable default stays 0 (1.2.x semantics);
  `null` defaults only apply to declared types that have them.
- `delete_global` gained a `force` parameter (default false) — the only
  behavioral change to an existing signature.

## 1.2.1 — 2026-12-16

The agent integration becomes **one GDScript object**: `MEAgentAPI` now
exposes the full project-editing surface directly, and the addon ships no
server of its own — external MCP servers call these methods.

- **`MEAgentAPI` expanded to full CRUD** (same `{ok, error, …}` envelopes):
  - scenes/events: `get_event`, `set_event`, `delete_event`, `add_page`,
    `remove_page`, `set_page`, `add_command`, `update_command`,
    `remove_command`, `move_command`, `add_condition`, `remove_condition`;
  - common events: `get_common_event`, `delete_common_event`,
    `rename_common_event`, `add/update/remove/move_common_command`;
  - runtime state: `get_state`, `set/get_switch`, `set/get_variable`,
    `reset_state`, `start_event` (runs an event of the current scene);
  - specs accept nested `then`/`else` command arrays and condition specs,
    with JSON-friendly coercion (`{x,y}` → Vector2, `"#rrggbb"` → Color,
    enum names like `"OFF"`, resource paths); unknown parameters are
    rejected with clear errors.
- **`MakerEvents.agent`**: the runtime exposes a stable `MEAgentAPI`
  instance (`get_agent()`), so tools and MCP servers have one entry point:
  `MakerEvents.agent.create_event(...)`.
- **Removed** `me_mcp_bridge.gd` and `mcp_server.py` — use any external MCP
  integration on top of the API (see `docs/AGENT_API.md`).
- **New test battery** `tests/agent_api_test.tscn` (90 checks, headless):
  schema discovery, full scene/event/page/command/condition CRUD against
  real files, common-event round-trips, globals, dialogue files, live state
  and an event run through `start_event`.
- Docs: `docs/AGENT_API.md` is now the single reference; README and
  architecture updated.

## 1.2.0 — 2026-12-15

MakerEvents now **works out of the box and stays plug & play**, talks to
three dialogue systems, and ships an **MCP server** so AI agents can build
events for you.

- **Default handlers (new module `MEDefaultHandlers`)**: sounds, music,
  movement, transfers and screen effects execute without a single line of
  setup. Both worlds at once:
  - your own `register_handler()` call still **replaces** the default
    (game code always wins);
  - `MakerEvents.set_default_handler(action, Callable())` restores one;
  - `remove_default_handlers()` / `install_default_handlers()` opt out/in
    at runtime; project setting `maker_events/runtime/default_handlers`
    disables them globally.
- **Dialogue provider layer**: `Show Timeline` now dispatches to a
  provider, resolved in this order — custom runner
  (`register_dialogue_runner`) → **Dialogic 2** → **Nathan Hoad's
  Dialogue Manager** → **built-in text box**. Pin one with
  `maker_events/dialogue/provider` (`auto` by default).
  - Dialogue Manager runs `.dialogue` resources through its balloon and
    awaits `dialogue_ended`; the runtime registers itself as the
    `MakerEvents` state context, so conditions/mutations can call
    `get_switch("…")` / `set_switch("…")` directly.
  - New **built-in text box**: plain `.txt` files with
    `Speaker: line`, `[choice prompt]` and `( Yes ) ( No )` options; picked
    index lands in a variable (default `choice`) and the new
    `text_started` / `text_finished` / `choice_made` signals fire.
  - Settings tab and the timeline editor badge show which system will run
    each file (`.dtl` / `.dialogue` / `.txt`).
- **Agent API + MCP server** (`addons/maker_events/api/`):
  - `MEAgentAPI` — typed facade: project scanning, event/common-event
    creation, globals CRUD, dialogue file I/O, scene validation; every
    method returns an `{ok, error, …}` envelope.
  - `me_mcp_bridge.gd` — JSON-lines over stdin/stdout inside
    `godot --headless`.
  - `mcp_server.py` — **Model Context Protocol server** (JSON-RPC 2.0,
    stdio, Python 3.10+ standard library only) exposing **16 tools**
    (`get_status`, `list_scenes`, `get_scene`, `list_commands`,
    `list_conditions`, `list_globals`, `upsert_global`, `delete_global`,
    `list_common_events`, `create_common_event`, `create_event`,
    `list_timelines`, `read_timeline`, `write_timeline`, `validate_scene`,
    `get_state`). Each call spawns a fresh headless Godot and exits — no
    daemon, no ports. See `docs/MCP.md` for Claude/Cursor setup.
- **New runtime API surface**: `use_default_handlers()`,
  `install_default_handlers()`, `remove_default_handlers()`,
  `set_default_handler()`, `get_handler()`, `get_dialogue_runner()`,
  `get_dialogue_provider()`, `resolve_dialogue_provider()`,
  `dialogic_available()`, `dialogue_manager_available()`.
- **Editor**: Settings tab gains the dialogue provider picker, default
  handlers switch, integration status for all three dialogue systems; the
  timeline editor shows a "runs via …" badge and accepts `.txt` / `.dialogue`
  paths; version strings updated.
- **Tests**: runtime suite grew from 27 to **51 checks** (default handler
  override/restore/opt-out, built-in dialogue box incl. simulated input and
  choices); the MCP layer is verified end-to-end (52 checks: handshake,
  tools/list, real create/read/write against headless Godot, error paths).

## 1.1.0 — 2026-12-14

The editor moves out of a side dock into **its own dedicated section**, in the
spirit of Dialogic 2: a full bottom-panel editor with its own theme, tabs and
status bar.

- **Editor section (bottom panel)**: a themed "MakerEvents" tab next to
  Output/Debugger replaces the right-side dock. Everything the plugin offers
  now lives in one place:
  - **Event Editor** — in-scene event browser (chips for every `MEEvent` in
    the edited scene), numbered MV pages with trigger + Through, conditions,
    auto-indented command list with per-category icons and colors, right-click
    context menu, parameter forms and the integrated Dialogic timeline editor.
  - **Common Events** — searchable list, duplicate/move/reload and inline
    renaming (new), same command machinery.
  - **Switches & Variables** — the global database as a searchable, numbered
    tab with debounced autosave (replaces the floating dialog).
  - **Settings** — plugin project settings, Dialogic integration status
    (timelines/characters/databases) and links, all in one view.
- **Theme** (`me_theme.gd`): accent palette derived from the plugin icon,
  styled header/panel/section/status variations, shared section headers and
  icon buttons, friendly empty states.
- **Command picker**: category-colored icons and bigger layout.
- **Editor quality of life**: "Follow selection" moved to the section header,
  tool menu entries ("Open Editor", "Switches & Variables…") raise the section,
  the inspector button now opens and raises it, contextual empty-state hints,
  automatic pages tinted in the page row.
- **Internals**: `me_dock.gd` → `me_event_editor.gd` (mode-based view),
  `me_globals_editor.gd` → `me_globals_tab.gd`; new `me_editor_panel.gd`,
  `me_settings_tab.gd`, `me_theme.gd`; screenshot automation rewritten for the
  six section views.

## 1.0.0 — 2026-12-13

First release.

- **Runtime**: `MEEvent` node (Area2D) with RPG Maker MV page semantics
  (highest-priority matching page wins), triggers: Action Button, Player
  Touch, Autorun, Parallel Process; global switches, variables, self switches
  (A–D), page run counters; JSON-safe `save_data()` / `load_data()` / `reset()`.
- **Interpreter**: async command execution, nested If/Else blocks, Label +
  Jump to Label, common events, on-finish changes (self switch / global switch).
- **Plug & play handler registry**: `register_handler()` for play_sound,
  play_music, stop_music, move_player, set_direction, move_event,
  transfer_player, screen_effect; custom dialogue runners via
  `register_dialogue_runner()`.
- **Dialogic 2 integration** (optional): `MEShowTimelineCommand` runs real
  `.dtl` timelines via `Dialogic.start()` and awaits `timeline_ended`;
  switches/variables mirrored into Dialogic's VAR subsystem with a `me_`
  prefix; graceful degradation without Dialogic.
- **Editor**: RPG Maker MV-style dock (numbered pages, conditions panel,
  on-finish options, indented command tree, categorized + searchable command
  picker, parameter forms generated from exported properties), integrated
  Dialogic timeline editor (.dtl syntax highlighting, character
  autocompletion, quick-insert snippets, file round-trips), global
  switches/variables database editor, common events editor, inspector button,
  follow-selection, full undo/redo.
- **20 built-in commands**, 4 built-in conditions (switch, self switch,
  variable, method).
- **Tests**: headless compile check (71 checks) and runtime smoke test
  (27 checks); Dialogic end-to-end test project validated against
  Dialogic 2.0-alpha-20 on Godot 4.7.2.
