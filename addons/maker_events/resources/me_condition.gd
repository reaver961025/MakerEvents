@tool
class_name MECondition
extends Resource
## Base class for all event page conditions.
##
## A condition is a small, serializable rule object. When all conditions of a
## page return `true`, that page can become the event's active page
## (RPG Maker MV semantics: the first page — from the top of the list — whose
## conditions all match wins).
##
## Extend this class and override [method matches] (and the two display
## helpers) to add your own conditions. They will appear in the editor
## automatically.

## Optional note shown in the editor. Purely cosmetic.
@export var note: String = ""


## Human readable name shown in the editor lists.
func condition_name() -> String:
	return "Condition"


## One-line description shown under the page, e.g. `Switch [gate_open] is ON`.
func summary() -> String:
	return condition_name()


## Return `true` when the condition holds for the running event context.
func matches(_ctx: MEContext) -> bool:
	return true
