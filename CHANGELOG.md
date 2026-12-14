# Changelog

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
