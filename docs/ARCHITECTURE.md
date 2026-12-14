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
│  + embedded Dialogic timeline (.dtl) editor                  │
├──────────────────────────────────────────────────────────────┤
│  RESOURCES (addons/maker_events/resources)                   │
│  MEEventPage · MECondition (+ subclasses) · MECommand (+ sub) │
│  Plain Godot Resources → serialized inside the scene         │
│  (.tscn) or shared .tres files, git-friendly                 │
├──────────────────────────────────────────────────────────────┤
│  RUNTIME (addons/maker_events/runtime)                       │
│  MakerEvents autoload: state (switches / self switches /     │
│  variables / counters), page resolver, command interpreter,  │
│  action-handler registry, Dialogic bridge, save_data()       │
├──────────────────────────────────────────────────────────────┤
│  YOUR GAME (plug & play layer)                               │
│  Registers handlers: play_sound, move_player, transfer, ...  │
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

## The action-handler registry (plug & play)

The runtime ships *no* gameplay implementations. Instead, every built-in
command that touches the world delegates to a named handler:

```gdscript
# Your game (any script, e.g. an autoload):
MakerEvents.register_handler("play_sound", func(ctx, cmd):
    AudioServer.play(cmd.stream)   # your rules, your buses
)
MakerEvents.register_handler("move_player", func(ctx, cmd):
    await ctx.player.custom_walk_to(cmd.target)  # your controller
)
```

Registered handlers receive the `MEContext` and the command resource, and may
be `async`. If no handler is registered for a command, the interpreter logs a
clear warning and skips it — events never crash your game. Handlers can be
inspected with `MakerEvents.has_handler(name)` and replaced at any time
(the last registered wins, so game code always has the final say).

Commands that need no game-specific behaviour run out of the box:
switches, variables, self switches, waits, labels, common events,
conditionals, and (if Dialogic 2 is installed) dialogue timelines.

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
- Without Dialogic installed, dialogue commands degrade gracefully: the
  command is skipped with a warning, or runs through a custom dialogue runner
  you register with `MakerEvents.register_handler("show_timeline", ...)`.

## Editor UI (RPG Maker MV style)

The editor is a **dedicated bottom-panel section** (like Dialogic 2's own
section), registered by the plugin and raised from the tool menu or from the
**Edit Event…** button in the inspector of every `MEEvent` node. It has four
tabs on a shared theme (`me_theme.gd`):

- **Event Editor**: an in-scene event browser (a chip per `MEEvent` in the
  edited scene), then the MV layout — **left column**: page list
  (`Page 001`, `Page 002`, …) with add/duplicate/delete/reorder plus the
  trigger and *Through* options, and below it the conditions form; **center
  column**: the command list (indented tree for If/Else blocks) with a
  right-click context menu; **right column**: parameter form for the selected
  command (generated from its exported properties), switching to the embedded
  Dialogic editor when a timeline command is selected. The **command picker**
  popup groups every registered command type by category (Message, Logic,
  State, Audio, Movement, Scene, Advanced) like MV's tabbed command window.
- **Common Events**: the shared `MECommonEvents` `.tres` — searchable list,
  inline renaming, same command machinery; callable from any page via
  `MECallCommonEventCommand`.
- **Switches & Variables**: a project-wide `MEGlobals` `.tres` lists named
  global switches and variables; every condition/command editor shows them as
  dropdowns, exactly like MV's switch/variable pickers.
- **Settings**: plugin project settings, Dialogic integration status and
  links.

Everything you build is stored in your scene files and `.tres` resources —
no JSON, no proprietary formats, plain Godot resources all the way down.

## Save / load

`MakerEvents.save_data()` returns a JSON-safe `Dictionary` (switches, self
switches keyed by scene + event id, variables, run counters);
`MakerEvents.load_data(data)` restores it. Your game owns the file I/O.

## Godot compatibility

Tested with Godot **4.7.x**. No GDExtension, no external dependencies;
Dialogic 2 (2.0-alpha releases, Godot 4.5+) is an optional integration.
