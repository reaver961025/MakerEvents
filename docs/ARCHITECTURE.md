# MakerEvents — Architecture

MakerEvents is a Godot 4.7+ addon that brings the RPG Maker MV event system to Godot.
It is **100 % resource-based** and **plug & play**: the runtime only stores state and
orchestrates commands; *your game* decides how every action actually executes
(how a sound plays, how the player moves, how dialogue is displayed).

## Layers

```
┌──────────────────────────────────────────────────────────────┐
│  EDITOR (addons/maker_events/editor)                         │
│  Dedicated bottom-panel section (Dialogic 2 style), tabs:    │
│  Event Editor (browser → pages → conditions → command list   │
│  → parameter form) · Common Events · Switches & Variables    │
│  · Settings, on a shared theme (me_theme.gd)                 │
│  + embedded dialogue editor (.dtl/.dialogue/.txt)            │
├──────────────────────────────────────────────────────────────┤
│  RESOURCES (addons/maker_events/resources)                   │
│  MEEventPage · MECondition (+ subclasses) · MECommand (+ sub) │
│  Plain Godot Resources → serialized inside the scene         │
│  (.tscn) or shared .tres files, git-friendly                 │
├──────────────────────────────────────────────────────────────┤
│  RUNTIME (addons/maker_events/runtime)                       │
│  MakerEvents autoload: state (switches / self switches /     │
│  variables / counters), page resolver, command interpreter,  │
│  action-handler registry + MEDefaultHandlers (ready-made     │
│  implementations, overridable), dialogue provider layer      │
│  (custom runner → Dialogic 2 → Dialogue Manager → built-in    │
│  text box), save_data()                                      │
├──────────────────────────────────────────────────────────────┤
│  AGENT API (addons/maker_events/api)                         │
│  MEAgentAPI — one GDScript object exposing the project-      │
│  editing surface (events, pages, commands, conditions,       │
│  common events, globals, dialogue files, validation)         │
│  External MCP servers / tools call these methods directly    │
├──────────────────────────────────────────────────────────────┤
│  YOUR GAME (plug & play layer)                               │
│  Registers handlers: play_sound, move_player, transfer, ...  │
│  (each one replaces the matching default)                    │
│  Subclasses MECommand / MECondition for custom commands      │
└──────────────────────────────────────────────────────────────┘
```

## Data model

- **`MEEvent`** (`Area2D`): the event node. Holds `pages: Array[MEEventPage]` and a
  stable `event_id`. Owns trigger detection (action button / player touch / autorun).
- **`MEEventPage`** (`Resource`): `trigger`, `conditions: Array[MECondition]`,
  `commands: Array[MECommand]`, `through` (walk-through), optional `on_finish`
  switch changes applied when the page's command list completes.
- **`MECondition`** (`Resource`): `matches(ctx) -> bool`. Built-ins:
  `MESwitchCondition`, `MESelfSwitchCondition`, `MEVariableCondition`,
  `MEMethodCondition` (calls any Callable you point it to — full plug & play).
- **`MECommand`** (`Resource`): one step of a page. `execute(ctx) -> void` is
  `async`; the interpreter awaits it, so any command can take as long as it
  needs. Data-only: commands carry *what* to do; *how* is delegated to a
  registered action handler.

**Active page rule (RPG Maker MV semantics):** pages are evaluated from the
highest position in the list downwards; the first page whose conditions all
match becomes the active page.

## The action-handler registry (works out of the box, still plug & play)

Every built-in command that touches the world delegates to a **named
handler**. Since 1.2.0 the runtime installs **default implementations**
(`MEDefaultHandlers`) for all of them at startup, so events run without any
setup — and your own registration still has the final say:

```gdscript
# Your game (any script, e.g. an autoload):
MakerEvents.register_handler("play_sound", func(ctx, cmd):
    AudioServer.play(cmd.stream)   # your rules, your buses
)
# ^ replaces the default for play_sound — game code always wins.
MakerEvents.set_default_handler("play_sound", Callable())  # restore default
MakerEvents.remove_default_handlers()   # opt out entirely
```

Registered handlers receive the `MEContext` and the command resource, and may
be `async`. If a slot ends up with no handler at all (defaults disabled and
nothing registered), the interpreter logs a clear warning and skips the
command — events never crash your game. Handlers can be inspected with
`MakerEvents.has_handler(name)` / `get_handler(name)` and replaced at any
time (the last registered wins).

The defaults are deliberately simple and dependency-free: one-shot
`AudioStreamPlayer`s, a dedicated music player with fades, straight-line
movement tweens at `default_move_speed`, rotation-based facing, scene
transfers with fade + spawn markers, and a full-screen `CanvasLayer` for
fades/flashes/camera shake. Games with real systems replace exactly the
slots they care about.

Commands that need no world-facing behaviour run out of the box:
switches, variables, self switches, waits, labels, common events,
conditionals and dialogue.

## Dialogue provider layer

`run_timeline()` (the `Show Timeline` command) dispatches to the resolved
provider — the first that applies:

1. a **custom runner** registered with `register_dialogue_runner()`;
2. **Dialogic 2**, when its autoload is present — `Dialogic.start()` +
   await `timeline_ended`, with switches/variables mirrored as `me_*`;
3. **Dialogue Manager** (Nathan Hoad), when its autoload is present —
   `show_dialogue_balloon()` + await `dialogue_ended`; the runtime registers
   itself as the `MakerEvents` state context so conditions/mutations can
   call `get_switch("…")` / `set_switch("…")` directly;
4. the **built-in text box** — plain `.txt` with `Speaker: line`,
   `[choice prompt]` and `( A ) ( B )` options; picks land in the
   `choice` variable and emit `choice_made`.

`Project Settings → maker_events/dialogue/provider` pins one
(`auto` default; resolution order above). `resolve_dialogue_provider()`
reports the live answer. The file extension drives the editor badge:
`.dtl` for Dialogic, `.dialogue` for Dialogue Manager, `.txt` for
the built-in box.

## Agent API

`addons/maker_events/api/me_agent_api.gd` (`MEAgentAPI`) is **one GDScript
object** exposing the project-editing surface external tools need: project
scanning, event/page/command/condition CRUD (nested If branches included),
common events, switches & variables, dialogue file I/O, scene linting and
the live runtime state. Every method returns an `{ok, error, …}` envelope,
so callers never need exception handling.

- In-game or in-editor: `MakerEvents.agent` (a stable instance created by
  the autoload) or `MEAgentAPI.new()`.
- Headless tooling: `MEAgentAPI.new()` works in `godot --headless` runs —
  file operations work without the autoload; state methods report a clear
  error when it is absent.
- Available classes and their parameters are discoverable at runtime via
  `list_commands()` / `list_conditions()`, which is how external agents
  build valid command specs.

External MCP servers simply wrap these calls; the addon ships no server of
its own. See [AGENT_API.md](AGENT_API.md) for the full reference.

## Dialogic 2 integration

Detected automatically (`ProjectSettings.has_setting("autoload/Dialogic")`).

- **`MEShowTimelineCommand`** references a real `.dtl` timeline and runs it via
  `Dialogic.start(path)`, awaiting `Dialogic.timeline_ended`.
- The event editor embeds a **Dialogic text editor** (CodeEdit with `.dtl`
  syntax highlighting, character-name autocompletion from
  `DialogicResourceUtil.get_character_directory()`, quick-insert buttons for
  character names, jumps and conditional events). It edits the actual timeline
  file in your project — round-trips with the Dialogic editor, never a copy.
- **Timeline creation from the event editor**: writing dialogue for a brand-new
  command creates `res://dialogic/timelines/<identifier>.dtl` via
  `DialogicTimeline.from_text()` + `ResourceSaver.save()`, then refreshes
  Dialogic's directory with `DialogicResourceUtil.update_directory(".dtl")`.
- **State mirroring** (optional, on by default): MakerEvents switches and
  variables are mirrored into Dialogic's `VAR` subsystem with an `me_` prefix
  on every change, so timelines can branch on `{me_gate_open}` and your game
  state stays the single source of truth.
- When Dialogic is not installed, the dialogue provider layer falls back to
  Dialogue Manager, the built-in text box, or your custom runner (see the
  section above) — the command is never skipped silently while a
  fallback exists.

## Editor UI (RPG Maker MV style)

The editor is a **dedicated bottom-panel section** (like Dialogic 2's own
section), registered by the plugin and raised from the tool menu or from the
**Edit Event…** button in the inspector of every `MEEvent` node. It has four
tabs on a shared theme (`me_theme.gd`):

- **Event Editor**: an in-scene event browser (a chip per `MEEvent` in the
  edited scene), then the MV layout — **left column**: page list
  (`Page 001`, `Page 002`, …) with add/duplicate/delete/reorder plus the
  trigger and *Through* options, and below it the conditions form; **center
  column**: the **visual command timeline** (v2.1.0, Dialogic 2 style) —
  every command is an `MECommandBlock` card (category-tinted icon, live
  summary, foldable parameter body) inside an `METimelineArea` with manual
  drag & drop; If/Else branches render as **embedded blocks** with indented
  children and `MEBranchEnd` markers closing each branch, drawn with
  category-colored connector lines like Dialogic's condition-to-End-Branch
  ties; **command sidebar** (`MECommandSidebar`): one button per command
  class in collapsible category sections, click-to-insert or drag onto the
  timeline (drop positions resolve into page/then/else lists); **right
  column**: parameter form for the selected command (generated from its
  exported properties), switching to the embedded Dialogic editor when a
  timeline command is selected. The classic **command picker** popup remains
  via "+ Add Command…" (MV's tabbed command window), and the sidebar
  collapses behind the "»" toolbar toggle.
- **Common Events**: the shared `MECommonEvents` `.tres` — searchable list,
  inline renaming, same command machinery; callable from any page via
  `MECallCommonEventCommand`.
- **Switches & Variables**: a project-wide `MEGlobals` `.tres` lists named
  global switches and variables; every condition/command editor shows them as
  dropdowns, exactly like MV's switch/variable pickers. **v2.0.0**: variables
  carry declared types (`int`/`float`/`string`/`bool`/`Vector2`/`any`),
  defaults and categories, and renames/deletes go through `MEProjectIndex`
  (`me_project_index.gd`) — a reference index that can find every usage of a
  switch/variable/common event and refactor them project-wide, so renaming
  never breaks a command (the bug class RPG Maker MV never solved).
- **Settings**: plugin project settings, Dialogic integration status and
  links.

Everything you build is stored in your scene files and `.tres` resources —
no JSON, no proprietary formats, plain Godot resources all the way down.

## Save / load

`MakerEvents.save_data()` returns a JSON-safe `Dictionary` (switches, self
switches keyed by scene + event id, variables, run counters, event-scoped
local vars) stamped with `schema` (currently **2**).
`MakerEvents.load_data(data)` restores it — and **migrates** older saves
instead of rejecting them: a registered migration chain
(`register_migration(from_version, fn)`, plus the built-in 1→2 step) walks
the data forward; saves from a *newer* schema are refused rather than
corrupted. Your game owns the file I/O. `rename_event_id()` (Agent API)
moves an event's saved state when its identity changes, so renaming no
longer wipes progress.

## Godot compatibility

Tested with Godot **4.7.x**. No GDExtension, no external dependencies;
Dialogic 2 (2.0-alpha releases, Godot 4.5+) is an optional integration.
