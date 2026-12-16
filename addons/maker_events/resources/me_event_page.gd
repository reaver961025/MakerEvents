@tool
class_name MEEventPage
extends Resource
## One page of an event: trigger + conditions + command list (+ on finish changes).
##
## RPG Maker MV semantics:
## - The event's **active page** is the first page (from the top of the list)
##   whose conditions all match.
## - The page's [member trigger] decides *when* its commands run:
##   Action Button (player interacts), Player Touch (player steps on it),
##   Autorun (runs as soon as it becomes active, blocking, repeats), or
##   Parallel Process (loops in the background without blocking).
## - Guard autorun/parallel pages with a condition or a self switch so they
##   stop when they are done, exactly like in MV.

enum Trigger { ACTION_BUTTON, PLAYER_TOUCH, AUTORUN, PARALLEL_PROCESS, NONE }

const TRIGGER_NAMES := {
	Trigger.ACTION_BUTTON: "Action Button",
	Trigger.PLAYER_TOUCH: "Player Touch",
	Trigger.AUTORUN: "Autorun",
	Trigger.PARALLEL_PROCESS: "Parallel Process",
	Trigger.NONE: "None",
}

@export_group("Page")

## Display name of the page, shown in the editor page list.
@export var page_name: String = ""

## When this page's commands start running.
@export_enum("Action Button", "Player Touch", "Autorun", "Parallel Process", "None")
var trigger: int = Trigger.ACTION_BUTTON

@export_group("Conditions")

## All of these must match for this page to become active.
@export var conditions: Array[MECondition] = []

@export_group("Contents")

## The command list executed while the page runs. Indentation for If/Else
## blocks is derived from nesting at display time — no manual indentation.
@export var commands: Array[MECommand] = []

## The event does not block the player's path while this page is active
## (MV's "Through" option).
@export var through: bool = false

@export_group("Inheritance")

## Optional name of another page of the same event (or of a common event,
## prefixed "common:<name>") whose commands this page inherits and *extends*:
## at run time the inherited list executes first, then this page's own
## commands — like a mixin. Rename the inherited page and the link follows
## (the Agent API's find_usages reports page-inheritance links).
## "" = no inheritance (default).
@export var inherits_from: String = ""

## When true and the page inherits, the parent's commands run AFTER this
## page's own commands instead of before.
@export var parent_runs_last: bool = false

@export_group("On Finish")

## Local switch set to ON when the page's command list finishes ("None" = none).
@export_enum("None", "A", "B", "C", "D") var on_finish_self_switch: String = "None"

## Global switch changed when the page finishes ("" = none).
@export var on_finish_switch: String = ""

## Value applied to [member on_finish_switch]. "toggle" flips it.
@export_enum("ON", "OFF", "Toggle") var on_finish_switch_mode: String = "ON"


func page_label(index: int) -> String:
	if page_name != "":
		return page_name
	return "Page %03d" % (index + 1)


func trigger_name() -> String:
	return TRIGGER_NAMES.get(trigger, "Action Button")


## True for triggers that start on their own (no player input).
func is_automatic() -> bool:
	return trigger == Trigger.AUTORUN or trigger == Trigger.PARALLEL_PROCESS
