# Changelog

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
