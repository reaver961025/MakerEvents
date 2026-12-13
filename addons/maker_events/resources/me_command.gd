@tool
class_name MECommand
extends Resource
## Base class for all event commands.
##
## A command is a small serializable object representing one step of an event
## page. Commands only describe **what** to do; **how** it is done belongs to
## your game: commands that touch the world delegate to action handlers
## registered on the `MakerEvents` autoload (see `register_handler()`).
## That makes every command replaceable and every behaviour pluggable.
##
## To add your own command, extend this class, export the properties you need
## (the editor builds the parameter form from them) and override the display
## helpers plus [method execute]. `execute` may `await` — the interpreter
## waits for it, so your command can take as long as it needs.

## Optional note shown after the command summary in the editor.
@export var note: String = ""


## Human readable command name (shown in the command picker).
func command_name() -> String:
	return "Command"


## Picker grouping. Return one of: Message, Logic, State, Audio, Movement,
## Scene, Advanced. (Your own categories are also fine; they get a new group.)
static func category() -> String:
	return "Advanced"


## One-line description shown in the command list, e.g. `Switch [gate] = ON`.
func summary() -> String:
	return command_name()


## Execute this step. May be async: `await` inside and the interpreter waits.
## `ctx` gives access to the event, the page, the player and the runtime.
func execute(_ctx: MEContext) -> void:
	pass


## Commands that insert a block start (If, Loop, …) can implement these to
## make the editor render nested command lists. Built-in block commands handle
## it automatically via their nested arrays; only override these if you build
## your own block structure.
func indent_delta_in() -> int:
	return 0


func indent_delta_out() -> int:
	return 0
